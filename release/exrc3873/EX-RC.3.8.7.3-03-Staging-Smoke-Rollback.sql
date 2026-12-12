-- STAGING ONLY. Synthetic class, rollback; no existing master rows changed.
BEGIN;
DO $$
DECLARE actor uuid; t uuid; d date; c uuid; label text:='TRACE TEMP '||gen_random_uuid()::text; payload jsonb; result jsonb; before_master text; snapshot jsonb; rejected boolean;
BEGIN
 SELECT user_id INTO actor FROM public.user_roles WHERE role='ADMIN' LIMIT 1;
 SELECT id INTO t FROM public.teachers WHERE is_active ORDER BY id LIMIT 1;
 IF actor IS NULL OR t IS NULL THEN RAISE EXCEPTION 'Staging fixtures missing'; END IF;
 PERFORM set_config('request.jwt.claim.sub',actor::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated')::text,true);
 d:=(now() at time zone 'Asia/Jakarta')::date+30;
 SELECT md5(coalesce(string_agg(to_jsonb(m)::text,',' ORDER BY m.id),'')) INTO before_master FROM public.schedule_master m;
 payload:=jsonb_build_array(
  jsonb_build_object('schedule_date',d,'period',1,'start_time','07:40','end_time','09:10','subject','Math','teacher_ids',jsonb_build_array(t)),
  jsonb_build_object('schedule_date',d+1,'period',4,'start_time','11:00','end_time','12:00','subject','English','teacher_ids',jsonb_build_array(t)));
 rejected:=false;
 BEGIN
  PERFORM public.ejadwal_create_temporary_class_v1(label,'IKHWAN',d,d+1,payload||jsonb_build_array(jsonb_build_object('schedule_date',d,'period',0,'start_time','07:00','end_time','07:40','subject','Homeroom','teacher_ids',jsonb_build_array(t))),public.ejadwal_schedule_read_versions_v1());
 EXCEPTION WHEN OTHERS THEN
  IF SQLERRM NOT LIKE '%INVALID_TEMPORARY_SLOT%' THEN RAISE; END IF;
  rejected:=true;
 END;
 IF NOT rejected THEN RAISE EXCEPTION 'JP0 was not rejected'; END IF;
 result:=public.ejadwal_create_temporary_class_v1(label,'IKHWAN',d,d+1,payload,public.ejadwal_schedule_read_versions_v1());
 c:=(result->>'class_id')::uuid;
 IF (result->>'inserted')::int<>2 OR (SELECT count(*) FROM public.schedule_incidentals WHERE class_id=c AND deleted_at IS NULL AND period=0)<>0 THEN RAISE EXCEPTION 'Create without JP0 failed'; END IF;
 rejected:=false;
 BEGIN
  UPDATE public.schedule_incidentals SET period=0 WHERE class_id=c AND period=1;
 EXCEPTION WHEN OTHERS THEN
  IF SQLERRM NOT LIKE '%TEMPORARY_CLASS_NO_JP0%' THEN RAISE; END IF;
  rejected:=true;
 END;
 IF NOT rejected THEN RAISE EXCEPTION 'Alternate writer allowed JP0'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.classes WHERE id=c AND active_from=d AND active_until=d+1) THEN RAISE EXCEPTION 'Dates missing'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.schedule_incidentals WHERE class_id=c AND period=1 AND override_end_time='09:10'::time AND deleted_at IS NULL) THEN RAISE EXCEPTION 'Custom time missing'; END IF;
 snapshot:=public.ejadwal_public_schedule_scope_v5(d,d+1,false);
 IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(snapshot->'classes') v WHERE v->>'id'=c::text AND v->>'active_from'=d::text) THEN RAISE EXCEPTION 'Guest metadata missing'; END IF;
 IF EXISTS(SELECT 1 FROM jsonb_array_elements(public.ejadwal_public_schedule_scope_v5(d+2,d+2,false)->'scheduleIncidentals') v WHERE v->>'class_id'=c::text) THEN RAISE EXCEPTION 'Expired rows leaked into later date'; END IF;
 rejected:=false;
 BEGIN
  UPDATE public.schedule_incidentals SET schedule_date=d+2 WHERE class_id=c AND period=1;
 EXCEPTION WHEN OTHERS THEN
  IF SQLERRM NOT LIKE '%TEMPORARY_CLASS_OUTSIDE_ACTIVE_DATES%' THEN RAISE; END IF;
  rejected:=true;
 END;
 IF NOT rejected THEN RAISE EXCEPTION 'Outside-window mutation allowed'; END IF;
 IF (SELECT md5(coalesce(string_agg(to_jsonb(m)::text,',' ORDER BY m.id),'')) FROM public.schedule_master m) IS DISTINCT FROM before_master THEN RAISE EXCEPTION 'Master changed'; END IF;
 RAISE NOTICE 'EX-RC.3.8.7.3 smoke PASS; rollback follows';
END $$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
