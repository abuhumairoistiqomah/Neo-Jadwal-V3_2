-- STAGING ONLY. Temporary fixtures are inserted and rolled back, never run in production.
BEGIN;
DO $smoke$
DECLARE a uuid; b uuid; c uuid; c2 uuid; m uuid; m4 uuid; m5 uuid; m6 uuid; i uuid; i4 uuid; i5 uuid;
  dt date := date '2099-01-05'; dow smallint; prefix text:='TRACE107-'||gen_random_uuid()::text; r jsonb; rid uuid; rejected boolean:=false;
BEGIN
  -- 2099-01-05 is Monday. Use a far-future date to avoid real schedules/calendar.
  dow:=extract(isodow FROM dt)::smallint;
  IF dow NOT BETWEEN 1 AND 5 OR EXISTS(SELECT 1 FROM public.academic_events WHERE status='ACTIVE' AND scope='ALL' AND dt BETWEEN date_start AND date_end) THEN RAISE EXCEPTION 'Choose a staging fixture workday without global events'; END IF;
  INSERT INTO public.teachers(full_name) VALUES(prefix||'-A') RETURNING id INTO a;
  INSERT INTO public.teachers(full_name) VALUES(prefix||'-B') RETURNING id INTO b;
  INSERT INTO public.classes(code,display_name) VALUES(prefix||'-C',prefix||'-C') RETURNING id INTO c;
  INSERT INTO public.classes(code,display_name) VALUES(prefix||'-D',prefix||'-D') RETURNING id INTO c2;
  INSERT INTO public.schedule_master(class_id,day_of_week,period,subject) VALUES(c,dow,3,'Math') RETURNING id INTO m;
  INSERT INTO public.schedule_master_teachers(schedule_id,position,teacher_id,teacher_name_snapshot) VALUES(m,1,b,prefix||'-B'),(m,2,a,prefix||'-A');
  INSERT INTO public.schedule_incidentals(class_id,schedule_date,period,override_subject) VALUES(c,dt,3,'Pengayaan') RETURNING id INTO i;
  INSERT INTO public.schedule_incidental_teacher_overrides(incidental_id,position,action,teacher_id,teacher_name_snapshot) VALUES(i,1,'SET',b,prefix||'-B');
  IF public.ejadwal_teacher_has_active_teaching_at_period(a,dt,3::smallint) OR NOT public.ejadwal_teacher_has_active_teaching_at_period(b,dt,3::smallint) THEN RAISE EXCEPTION 'FAIL full team replacement'; END IF;
  -- JP4: room/subject-only inherits teacher; two real classes remain two coverage rows.
  INSERT INTO public.schedule_master(class_id,day_of_week,period,subject) VALUES(c,dow,4,'Math') RETURNING id INTO m4;
  INSERT INTO public.schedule_master_teachers(schedule_id,position,teacher_id,teacher_name_snapshot) VALUES(m4,1,a,prefix||'-A');
  INSERT INTO public.schedule_incidentals(class_id,schedule_date,period,override_subject) VALUES(c,dt,4,'Math') RETURNING id INTO i4;
  INSERT INTO public.schedule_master(class_id,day_of_week,period,subject) VALUES(c2,dow,4,'Math');
  INSERT INTO public.schedule_master_teachers(schedule_id,position,teacher_id,teacher_name_snapshot) SELECT id,1,a,prefix||'-A' FROM public.schedule_master WHERE class_id=c2 AND period=4;
  IF NOT public.ejadwal_teacher_scheduled_for_leave_slot(a,dt,c,4::smallint) THEN RAISE EXCEPTION 'FAIL inheritance'; END IF;
  -- JP5: explicit dated teaching over a nonholiday activity, and later holiday suppression.
  INSERT INTO public.schedule_incidentals(class_id,schedule_date,period,kind,override_subject) VALUES(c,dt,5,'ADDITIONAL','Quran') RETURNING id INTO i5;
  INSERT INTO public.schedule_incidental_teacher_overrides(incidental_id,position,action,teacher_id,teacher_name_snapshot) VALUES(i5,1,'SET',a,prefix||'-A');
  INSERT INTO public.academic_events(date_start,date_end,event_name,event_type,scope,class_id,period_start,period_end) VALUES(dt,dt,'Class Meeting','Kegiatan','CLASS',c,5,5);
  IF NOT public.ejadwal_teacher_scheduled_for_leave_slot(a,dt,c,5::smallint) THEN RAISE EXCEPTION 'FAIL explicit dated instruction'; END IF;
  INSERT INTO public.academic_events(date_start,date_end,event_name,event_type,scope,class_id,period_start,period_end) VALUES(dt,dt,'Libur','Libur','CLASS',c,5,5);
  IF public.ejadwal_teacher_scheduled_for_leave_slot(a,dt,c,5::smallint) THEN RAISE EXCEPTION 'FAIL holiday suppression'; END IF;
  -- JP6: imported blank cancels underlying weekly lesson; CLEAR-only team also stays empty.
  INSERT INTO public.schedule_master(class_id,day_of_week,period,subject) VALUES(c2,dow,6,'Math') RETURNING id INTO m5;
  INSERT INTO public.schedule_master_teachers(schedule_id,position,teacher_id,teacher_name_snapshot) VALUES(m5,1,a,prefix||'-A');
  INSERT INTO public.schedule_incidentals(class_id,schedule_date,period,override_subject) VALUES(c2,dt,6,'Math') RETURNING id INTO i4;
  INSERT INTO public.schedule_incidental_teacher_overrides(incidental_id,position,action) VALUES(i4,1,'CLEAR');
  INSERT INTO public.schedule_master(class_id,day_of_week,period,subject) VALUES(c,dow,6,'Math') RETURNING id INTO m6;
  INSERT INTO public.schedule_master_teachers(schedule_id,position,teacher_id,teacher_name_snapshot) VALUES(m6,1,a,prefix||'-A');
  INSERT INTO public.academic_events(date_start,date_end,event_name,event_type,scope,class_id,period_start,period_end) VALUES(dt,dt,'JP kosong — Impor Jadwal','Perubahan Jadwal','CLASS',c,6,6);
  IF public.ejadwal_teacher_has_active_teaching_at_period(a,dt,6::smallint) THEN RAISE EXCEPTION 'FAIL empty marker'; END IF;
  r:=public.ejadwal_leave_day_assignments_v1(prefix||'-A',dt);
  IF jsonb_array_length(r->'assignments')<>2 OR EXISTS(SELECT 1 FROM jsonb_array_elements(r->'assignments') x WHERE (x->>'period')::int<>4) THEN RAISE EXCEPTION 'FAIL projection: %',r; END IF;
  -- Real TEACHING cannot be submitted as FREE (transactional rejection).
  BEGIN
    PERFORM public.ejadwal_submit_public_leave_wa_v1(prefix||'-A',dt,'PARTIAL','TRACE rollback',NULL,'[]'::jsonb,'[{"period":4,"period_type":"FREE"}]'::jsonb,'[]'::jsonb,'PERSONAL');
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM LIKE '%FREE_PERIOD_HAS_TEACHING%' THEN rejected:=true; ELSE RAISE; END IF;
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'FAIL real teaching mislabeled FREE'; END IF;
  r:=public.ejadwal_submit_public_leave_wa_v1(prefix||'-A',dt,'PARTIAL','TRACE rollback',NULL,
    jsonb_build_array(jsonb_build_object('class_code',prefix||'-C','period',4,'subject','Math'),jsonb_build_object('class_code',prefix||'-D','period',4,'subject','Math')),
    '[{"period":3,"period_type":"FREE"},{"period":4,"period_type":"TEACHING"}]'::jsonb,'[{"period":4,"description":"TRACE task","resources":[]}]'::jsonb,'PERSONAL');
  rid:=(r->>'request_id')::uuid;
  IF r->>'status'<>'SUBMITTED' OR NOT EXISTS(SELECT 1 FROM public.leave_request_periods WHERE leave_request_id=rid AND period=3 AND period_type='FREE') OR (SELECT count(*) FROM public.leave_request_slots WHERE leave_request_id=rid AND period=4)<>2 OR EXISTS(SELECT 1 FROM public.leave_request_slots WHERE leave_request_id=rid AND period=3) THEN RAISE EXCEPTION 'FAIL mixed submit'; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.leave_request_tasks WHERE leave_request_id=rid AND period=4 AND description='TRACE task') OR EXISTS(SELECT 1 FROM public.coverage_slots WHERE absent_teacher_id=a AND schedule_date=dt) THEN RAISE EXCEPTION 'FAIL tasks or premature coverage'; END IF;
  RAISE NOTICE 'PASS: replacement, room-only inheritance, calendar, projection, rejection and mixed FREE/TEACHING submit. Rolling back.';
END;
$smoke$;
ROLLBACK;
