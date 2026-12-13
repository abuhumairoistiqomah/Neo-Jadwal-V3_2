-- STAGING ONLY. Existing staging ADMIN, active class and active teacher required.
-- All synthetic business rows rolled back. Do not run on production.
BEGIN;
DO $$
DECLARE actor uuid; cid uuid; tid uuid; eid uuid; d date; stamp timestamptz; fresh timestamptz; payload jsonb; result jsonb; n bigint;
BEGIN
 SELECT user_id INTO actor FROM public.user_roles WHERE role='ADMIN' LIMIT 1;
 SELECT id INTO cid FROM public.classes WHERE is_active LIMIT 1;
 SELECT id INTO tid FROM public.teachers WHERE is_active LIMIT 1;
 IF actor IS NULL OR cid IS NULL OR tid IS NULL THEN RAISE EXCEPTION 'Staging fixtures missing'; END IF;
 PERFORM set_config('request.jwt.claim.sub',actor::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated')::text,true);
 SELECT greatest(current_date,coalesce(max(date_end),current_date))+30 INTO d FROM public.ejadwal_exam_events;
 INSERT INTO public.ejadwal_exam_events(title,date_start,date_end,status,created_by,updated_by) VALUES('TRACE SYNTHETIC EXRC36',d,d+1,'PUBLISHED',actor,actor) RETURNING id,updated_at INTO eid,stamp;
 INSERT INTO public.ejadwal_exam_sessions(event_id,exam_date,session_code,start_time,end_time) VALUES(eid,d,'S1','08:00','09:00'),(eid,d+1,'S1','08:00','09:00');
 INSERT INTO public.ejadwal_exam_rooms(event_id,room_code) VALUES(eid,'TRACE ROOM');
 INSERT INTO public.ejadwal_exam_room_classes(event_id,room_code,class_id) VALUES(eid,'TRACE ROOM',cid);
 INSERT INTO public.ejadwal_exam_slots(event_id,exam_date,session_code,room_code,supervisor_no,teacher_id) VALUES(eid,d,'S1','TRACE ROOM',1,tid),(eid,d+1,'S1','TRACE ROOM',1,tid);
 SELECT updated_at INTO stamp FROM public.ejadwal_exam_events WHERE id=eid;
 fresh:=public.ejadwal_update_published_exam_period_v1(eid,'TRACE SYNTHETIC EXRC36',d,d,stamp,true);
 IF NOT EXISTS(SELECT 1 FROM public.ejadwal_exam_events WHERE id=eid AND date_end=d AND status='PUBLISHED') OR (SELECT count(*) FROM public.ejadwal_exam_sessions WHERE event_id=eid AND deleted_at IS NULL)<>1 OR (SELECT count(*) FROM public.ejadwal_exam_slots WHERE event_id=eid AND deleted_at IS NULL)<>1 THEN RAISE EXCEPTION 'Shortening did not preserve active scope'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.ejadwal_exam_maintenance_audit WHERE event_id=eid AND action='PUBLISHED_PERIOD_UPDATE') THEN RAISE EXCEPTION 'Missing period audit'; END IF;
 BEGIN
  PERFORM public.ejadwal_update_published_exam_period_v1(eid,'STALE',d,d,stamp,true);
  RAISE EXCEPTION 'Stale revision unexpectedly accepted';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 d:=d+2;
 SELECT count(*) INTO n FROM public.schedule_master;
 payload:=jsonb_build_array(jsonb_build_object('schedule_date',d,'class_id',cid,'period',1,'start_time','07:40','end_time','08:40','subject','TRACE TEST ONLY','is_combined',false,'teacher_ids',jsonb_build_array(tid)));
 result:=public.ejadwal_publish_dated_schedule_import_v1(payload,true,'staging smoke',true);
 IF (result->>'inserted')::int<>1 OR (result->>'suppressed')::int<>5 THEN RAISE EXCEPTION 'Unexpected import result %',result; END IF;
 IF (SELECT count(*) FROM public.schedule_incidentals WHERE schedule_date=d AND class_id=cid AND period=1 AND deleted_at IS NULL)<>1 THEN RAISE EXCEPTION 'Missing dated slot'; END IF;
 IF (SELECT count(*) FROM public.academic_events WHERE admin_group_code=result->>'batch' AND status='ACTIVE')<>5 THEN RAISE EXCEPTION 'Missing cancellations'; END IF;
 BEGIN
  PERFORM public.ejadwal_publish_dated_schedule_import_v1(payload||payload,true,'duplicate test',true);
  RAISE EXCEPTION 'Duplicate unexpectedly accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 IF (SELECT count(*) FROM public.schedule_master)<>n THEN RAISE EXCEPTION 'Master was modified'; END IF;
 result:=public.ejadwal_publish_dated_schedule_import_v1(payload,true,'reimport smoke',true);
 IF (result->>'archived')::int<>1 OR (SELECT count(*) FROM public.schedule_incidentals WHERE schedule_date=d AND class_id=cid AND period=1 AND deleted_at IS NULL)<>1 THEN RAISE EXCEPTION 'Reimport not idempotent in effective schedule'; END IF;
 RAISE NOTICE 'EXRC36 synthetic smoke PASS (rollback follows)';
END $$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
