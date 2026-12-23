-- STAGING ONLY; requires an existing active staff account. No lasting fixtures.
BEGIN;
DO $smoke$
DECLARE dt date := (now() AT TIME ZONE 'Asia/Jakarta')::date-10;
 workday date; nm text := 'TRACE38111-'||gen_random_uuid()::text; tid uuid; actor uuid; r jsonb; rid uuid; rid2 uuid; j jsonb; bad boolean; c uuid; m uuid;
BEGIN
 SELECT x.user_id INTO actor FROM public.user_roles x JOIN public.user_profiles p ON p.user_id=x.user_id
 WHERE x.role IN ('ADMIN','WAKASEK') AND p.is_active LIMIT 1;
 IF actor IS NULL THEN RAISE EXCEPTION 'Smoke requires active staff in staging'; END IF;
 INSERT INTO public.teachers(full_name) VALUES(nm) RETURNING id INTO tid;
 INSERT INTO public.academic_events(date_start,date_end,event_name,event_type,scope) VALUES(dt,dt+1,'TRACE Libur siswa','Libur','ALL');
 -- An ordinary workday with real teaching must still require the JP workflow.
 SELECT d::date INTO workday FROM generate_series(dt-7,dt-1,interval '1 day') d
 WHERE extract(isodow FROM d) BETWEEN 1 AND 5 AND NOT EXISTS(SELECT 1 FROM public.academic_events e WHERE e.status='ACTIVE' AND e.scope='ALL' AND d::date BETWEEN e.date_start AND e.date_end) LIMIT 1;
 IF workday IS NULL THEN RAISE EXCEPTION 'Choose staging fixture with an ordinary workday'; END IF;
 INSERT INTO public.classes(code,display_name) VALUES(nm,nm) RETURNING id INTO c;
 INSERT INTO public.schedule_master(class_id,day_of_week,period,subject) VALUES(c,extract(isodow FROM workday)::smallint,2,'TRACE') RETURNING id INTO m;
 INSERT INTO public.schedule_master_teachers(schedule_id,position,teacher_id,teacher_name_snapshot) VALUES(m,1,tid,nm);
 -- No JWT staff identity for public submission.
 PERFORM set_config('request.jwt.claim.sub','',true);
 PERFORM set_config('request.jwt.claims','{}',true);
 bad:=false;
 BEGIN
  PERFORM public.ejadwal_submit_attendance_leave_v1(nm,workday,'FULL_DAY','TRACE','Notes','[]','[]','[]','PERSONAL','NON_SICK','{}',false,false,NULL,false,NULL,NULL);
 EXCEPTION WHEN OTHERS THEN IF SQLERRM='ATTENDANCE_LEAVE_HAS_ACTIVE_JP' THEN bad:=true; ELSE RAISE; END IF; END;
 IF NOT bad THEN RAISE EXCEPTION 'FAIL active JP bypass'; END IF;
 r:=public.ejadwal_submit_attendance_leave_v1(nm,dt,'FULL_DAY','TRACE','Notes private','[]','[]','[]','PERSONAL','NON_SICK','{}',false,false,NULL,false,NULL,NULL);
 rid:=(r->>'request_id')::uuid;
 IF r->>'status'<>'SUBMITTED' OR (r->>'period_count')::int<>0 THEN RAISE EXCEPTION 'FAIL public receipt'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.leave_requests WHERE id=rid AND attendance_only AND detail IS NULL AND NOT evidence_required) THEN RAISE EXCEPTION 'FAIL attendance record'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.ejadwal_health_assessments WHERE regular_id=rid AND documentation_status='NOT_APPLICABLE' AND notes='Notes private') THEN RAISE EXCEPTION 'FAIL private record'; END IF;
 bad:=false;
 BEGIN
  PERFORM public.ejadwal_submit_attendance_leave_v1(nm,dt,'FULL_DAY','TRACE','Notes','[]','[]','[]','PERSONAL','NON_SICK','{}',false,false,NULL,false,NULL,NULL);
 EXCEPTION WHEN OTHERS THEN IF SQLERRM='DUPLICATE_ACTIVE_LEAVE_REQUEST' THEN bad:=true; ELSE RAISE; END IF; END;
 IF NOT bad THEN RAISE EXCEPTION 'FAIL duplicate accepted'; END IF;
 bad:=false;
 BEGIN
  PERFORM public.ejadwal_submit_attendance_leave_v1(nm,dt+1,'PARTIAL','TRACE','Notes','[]','[]','[]','PERSONAL','NON_SICK','{}',false,false,NULL,false,'12:00','08:00');
 EXCEPTION WHEN OTHERS THEN IF SQLERRM='ATTENDANCE_TIME_ORDER' THEN bad:=true; ELSE RAISE; END IF; END;
 IF NOT bad THEN RAISE EXCEPTION 'FAIL invalid time accepted'; END IF;
 bad:=false;
 BEGIN
  PERFORM public.ejadwal_submit_attendance_leave_v1(nm,dt+1,'FULL_DAY','TRACE','Notes','[]','[]','[]','PERSONAL','SICK','{}',false,false,NULL,false,NULL,NULL);
 EXCEPTION WHEN OTHERS THEN IF SQLERRM='HEALTH_ASSESSMENT_INCOMPLETE' THEN bad:=true; ELSE RAISE; END IF; END;
 IF NOT bad THEN RAISE EXCEPTION 'FAIL incomplete rubric accepted'; END IF;
 PERFORM set_config('request.jwt.claim.sub',actor::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',actor::text,'role','authenticated')::text,true);
 IF NOT public.current_user_is_staff() THEN RAISE EXCEPTION 'Staff claim setup failed'; END IF;
 j:=public.ejadwal_decide_leave_request(rid,'APPROVE','TRACE');
 IF j->>'status'<>'APPROVED' OR (j->>'waiting_count')::int<>0 THEN RAISE EXCEPTION 'FAIL approve'; END IF;
 r:=public.ejadwal_submit_attendance_leave_v1(nm,dt+1,'PARTIAL','Sakit','TRACE notes','[]','[]','[]','PERSONAL','SICK','{}',true,false,NULL,true,'08:00','11:00');
 rid2:=(r->>'request_id')::uuid;
 IF r->>'status'<>'APPROVED' OR NOT EXISTS(SELECT 1 FROM public.ejadwal_health_assessments WHERE regular_id=rid2 AND documentation_status='BYPASSED' AND answers='{}'::jsonb AND bypassed_by=actor) THEN RAISE EXCEPTION 'FAIL bypass'; END IF;
 IF EXISTS(SELECT 1 FROM public.leave_request_periods WHERE leave_request_id IN(rid,rid2)) OR EXISTS(SELECT 1 FROM public.leave_request_slots WHERE leave_request_id IN(rid,rid2)) OR EXISTS(SELECT 1 FROM public.coverage_slots WHERE leave_request_id IN(rid,rid2)) OR EXISTS(SELECT 1 FROM public.leave_request_tasks WHERE leave_request_id IN(rid,rid2)) THEN RAISE EXCEPTION 'FAIL phantom JP/Badal'; END IF;
 j:=public.ejadwal_leave_category_summary_v320(dt,dt+1,tid);
 IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(j) e WHERE e->>'category'='PERSONAL' AND (e->>'days')::int=2 AND (e->>'total_jp')::int=0) THEN RAISE EXCEPTION 'FAIL category day count'; END IF;
 j:=public.ejadwal_teacher_leave_profile_v320(tid,dt,dt+1);
 IF jsonb_array_length(j->'attendance_days')<>2 OR jsonb_array_length(j->'units')<>0 THEN RAISE EXCEPTION 'FAIL personal day count'; END IF;
 j:=public.ejadwal_teacher_effective_activity_v318_hf114(dt,dt+1,tid);
 IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(j) e WHERE e->>'teacher_id'=tid::text AND (e->>'leave_days')::int=2 AND (e->>'leave_jp')::int=0) THEN RAISE EXCEPTION 'FAIL effective activity'; END IF;
 j:=public.ejadwal_teacher_effective_activity_v318(dt,dt+1);
 IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(j) e WHERE e->>'teacher_id'=tid::text AND (e->>'leave_days')::int=2 AND (e->>'leave_jp')::int=0) THEN RAISE EXCEPTION 'FAIL fallback activity'; END IF;
 j:=public.ejadwal_management_leave_days_v320(dt,dt+1);
 IF (SELECT count(*) FROM jsonb_array_elements(j) e WHERE e->>'teacher_id'=tid::text AND e->>'category'='PERSONAL')<>2 THEN RAISE EXCEPTION 'FAIL management days'; END IF;
 RAISE NOTICE 'PASS public, duplicate, partial validation, rubric, approval, bypass, no JP, day analytics. Rolling back.';
END;
$smoke$;
SELECT set_config('request.jwt.claim.sub','',true),set_config('request.jwt.claims','{}',true);
SET LOCAL ROLE anon;
DO $$ BEGIN
 BEGIN
  PERFORM public.ejadwal_submit_attendance_leave_v1('TRACE',current_date,'FULL_DAY','Sakit','Notes','[]','[]','[]','PERSONAL','SICK','{}',true,true,NULL,true,NULL,NULL);
  RAISE EXCEPTION 'FAIL anonymous bypass';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
  PERFORM public.ejadwal_health_detail_v1(NULL,NULL,NULL);
  RAISE EXCEPTION 'FAIL anonymous medical detail';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
ROLLBACK;
