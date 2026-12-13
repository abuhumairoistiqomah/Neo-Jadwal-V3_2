-- STAGING ONLY. Synthetic data; rollback. Requires staff fixture.
BEGIN;
DO $$
DECLARE actor_id uuid; ev uuid:=gen_random_uuid(); t1 uuid:=gen_random_uuid(); t2 uuid:=gen_random_uuid(); t3 uuid:=gen_random_uuid(); c1 uuid:=gen_random_uuid(); dt date; s jsonb; a1 bigint; a2 bigint; a3 bigint; result jsonb; leave_id uuid; stamp timestamptz; args jsonb;
BEGIN
 SELECT user_id INTO actor_id FROM public.user_roles WHERE role IN ('ADMIN','WAKASEK') ORDER BY user_id LIMIT 1;
 IF actor_id IS NULL THEN RAISE EXCEPTION 'Staging staff fixture required'; END IF;
 SELECT greatest(current_date+1,coalesce(max(date_end)+1,current_date+1)) INTO dt FROM public.ejadwal_exam_events;
 PERFORM set_config('request.jwt.claim.sub',actor_id::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',actor_id::text,'role','authenticated')::text,true);
 INSERT INTO public.teachers(id,full_name,gender) VALUES(t1,'RC33 A '||t1,'IKHWAN'),(t2,'RC33 B '||t2,'IKHWAN'),(t3,'RC33 C '||t3,'IKHWAN');
 INSERT INTO public.classes(id,code,display_name,gender) VALUES(c1,'RC33-'||c1,'RC33 fixture I','IKHWAN');
 INSERT INTO public.ejadwal_exam_events(id,title,date_start,date_end,status,created_by,updated_by) VALUES(ev,'RC33 rollback fixture',dt,dt,'DRAFT',actor_id,actor_id);
 INSERT INTO public.ejadwal_exam_sessions(event_id,exam_date,session_code,start_time,end_time) VALUES(ev,dt,'S1','08:00','10:15');
 INSERT INTO public.ejadwal_exam_rooms(event_id,room_code) VALUES(ev,'ROOM 4');
 INSERT INTO public.ejadwal_exam_room_classes(event_id,room_code,class_id) VALUES(ev,'ROOM 4',c1);
 INSERT INTO public.ejadwal_exam_slots(event_id,exam_date,session_code,room_code,supervisor_no,teacher_id) VALUES(ev,dt,'S1','ROOM 4',1,t1);
 INSERT INTO public.ejadwal_exam_slot_subjects(event_id,exam_date,session_code,room_code,class_id,subject) VALUES(ev,dt,'S1','ROOM 4',c1,'MATH');
 UPDATE public.ejadwal_exam_events SET status='PUBLISHED' WHERE id=ev;
 SELECT updated_at INTO stamp FROM public.ejadwal_exam_events WHERE id=ev;
 args:=jsonb_build_object('date',dt,'session_code','S1','room_code','ROOM 4','supervisor_no',1,'teacher_id',t2,'reviewed',true,'subjects',jsonb_build_array(jsonb_build_object('class_id',c1,'subject','MATH')));
 stamp:=public.ejadwal_exam_maintain_v1(ev,stamp,'SLOT_SAVE',args);
 SELECT max(id) INTO a1 FROM public.ejadwal_exam_maintenance_audit WHERE event_id=ev;
 stamp:=public.ejadwal_exam_maintain_v1(ev,stamp,'SLOT_SAVE',args||jsonb_build_object('teacher_id',t3));
 SELECT max(id) INTO a2 FROM public.ejadwal_exam_maintenance_audit WHERE event_id=ev;
 result:=public.ejadwal_exam_log_day_v1(ev,dt);
 IF (SELECT count(*) FROM jsonb_array_elements(result->'schedule_changes') x WHERE x ? 'broadcast')<>1 OR NOT EXISTS(SELECT 1 FROM jsonb_array_elements(result->'schedule_changes') x WHERE x->>'id'=a2::text||':slot' AND x->'broadcast'->>'original'=('RC33 A '||t1) AND x->>'replacement'=('RC33 C '||t3) AND x->'broadcast'->'subjects'->0->>'subject'='MATH') THEN RAISE EXCEPTION 'Net effective broadcast mismatch'; END IF;
 INSERT INTO public.ejadwal_exam_leave_requests(event_id,teacher_id,exam_date,session_codes,category,reason,status,decided_at,decided_by) VALUES(ev,t3,dt,array['S1'],'PERSONAL','RC33 test','APPROVED',clock_timestamp(),actor_id) RETURNING id INTO leave_id;
 result:=public.ejadwal_exam_log_day_v1(ev,dt);
 IF EXISTS(SELECT 1 FROM jsonb_array_elements(result->'schedule_changes') x WHERE x ? 'broadcast') THEN RAISE EXCEPTION 'Approved leave leaked into broadcast'; END IF;
 INSERT INTO public.ejadwal_exam_badal(event_id,exam_date,session_code,room_code,supervisor_no,substitute_id,note,updated_by) VALUES(ev,dt,'S1','ROOM 4',1,t2,'RC33 test',actor_id);
 result:=public.ejadwal_exam_log_day_v1(ev,dt);
 IF EXISTS(SELECT 1 FROM jsonb_array_elements(result->'schedule_changes') x WHERE x ? 'broadcast') OR NOT EXISTS(SELECT 1 FROM jsonb_array_elements(result->'badal') x WHERE x->>'substitute'=('RC33 B '||t2) AND NOT (x->>'waiting')::boolean) THEN RAISE EXCEPTION 'Badal precedence mismatch'; END IF;
 UPDATE public.ejadwal_exam_badal SET deleted_at=clock_timestamp() WHERE event_id=ev;
 UPDATE public.ejadwal_exam_leave_requests SET deleted_at=clock_timestamp() WHERE id=leave_id;
 SELECT updated_at INTO stamp FROM public.ejadwal_exam_events WHERE id=ev;
 stamp:=public.ejadwal_exam_maintain_v1(ev,stamp,'SLOT_SAVE',args||jsonb_build_object('teacher_id',t1));
 SELECT max(id) INTO a3 FROM public.ejadwal_exam_maintenance_audit WHERE event_id=ev;
 result:=public.ejadwal_exam_log_day_v1(ev,dt);
 IF result->>'schedule_change_projection' IS DISTINCT FROM 'RC3.3.1' OR jsonb_array_length(result->'schedule_changes')<>3 OR (SELECT count(*) FROM jsonb_array_elements(result->'schedule_changes') x WHERE x ? 'broadcast')<>1 OR NOT EXISTS(SELECT 1 FROM jsonb_array_elements(result->'schedule_changes') x WHERE x->>'id'=a3::text||':slot' AND x->>'broadcast_status'='READY' AND x->'broadcast'->>'original'=('RC33 C '||t3) AND x->>'replacement'=('RC33 A '||t1)) THEN RAISE EXCEPTION 'Reversal broadcast mismatch'; END IF;
 -- Simulate an import overwriting the audited assignment, not another maintenance edit.
 UPDATE public.ejadwal_exam_slots SET teacher_id=t2 WHERE event_id=ev;
 result:=public.ejadwal_exam_log_day_v1(ev,dt);
 IF EXISTS(SELECT 1 FROM jsonb_array_elements(result->'schedule_changes') x WHERE x ? 'broadcast') OR NOT EXISTS(SELECT 1 FROM jsonb_array_elements(result->'schedule_changes') x WHERE x->>'id'=a3::text||':slot' AND x->>'broadcast_status'='MASTER_MISMATCH') THEN RAISE EXCEPTION 'Stale audit suppression mismatch'; END IF;
END $$;
SELECT 'PASS — actual writer, effective changes, reversal, leave, Badal precedence, stale audit and full history' result;
ROLLBACK;
