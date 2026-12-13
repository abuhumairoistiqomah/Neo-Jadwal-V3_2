-- STAGING ONLY, synthetic data; rollback. Requires a staff fixture.
BEGIN;
DO $$
DECLARE actor_id uuid; ev uuid:=gen_random_uuid(); t1 uuid:=gen_random_uuid(); t2 uuid:=gen_random_uuid(); t3 uuid:=gen_random_uuid(); c1 uuid:=gen_random_uuid(); dt date; result jsonb; leave_id uuid; stamp timestamptz; new_stamp timestamptz; actions jsonb; denied boolean:=false;
BEGIN
 SELECT user_id INTO actor_id FROM public.user_roles WHERE role IN ('ADMIN','WAKASEK') ORDER BY user_id LIMIT 1;
 IF actor_id IS NULL THEN RAISE EXCEPTION 'Staging staff fixture required'; END IF;
 SELECT greatest(current_date+1,coalesce(max(date_end)+1,current_date+1)) INTO dt FROM public.ejadwal_exam_events;
 PERFORM set_config('request.jwt.claim.sub',actor_id::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',actor_id::text,'role','authenticated')::text,true);
 INSERT INTO public.teachers(id,full_name,gender) VALUES(t1,'RC35 A '||t1,'IKHWAN'),(t2,'RC35 B '||t2,'IKHWAN'),(t3,'RC35 C '||t3,'IKHWAN');
 INSERT INTO public.classes(id,code,display_name,gender) VALUES(c1,'RC35-'||c1,'RC35 fixture I','IKHWAN');
 INSERT INTO public.ejadwal_exam_events(id,title,date_start,date_end,status,created_by,updated_by) VALUES(ev,'RC35 rollback fixture',dt,dt,'DRAFT',actor_id,actor_id);
 INSERT INTO public.ejadwal_exam_sessions(event_id,exam_date,session_code,start_time,end_time) VALUES(ev,dt,'S1','08:00','10:15');
 INSERT INTO public.ejadwal_exam_rooms(event_id,room_code) VALUES(ev,'ROOM 4');
 INSERT INTO public.ejadwal_exam_room_classes(event_id,room_code,class_id) VALUES(ev,'ROOM 4',c1);
 INSERT INTO public.ejadwal_exam_slots(event_id,exam_date,session_code,room_code,supervisor_no,teacher_id) VALUES(ev,dt,'S1','ROOM 4',1,t1),(ev,dt,'S1','ROOM 4',2,t2);
 INSERT INTO public.ejadwal_exam_slot_subjects(event_id,exam_date,session_code,room_code,class_id,subject) VALUES(ev,dt,'S1','ROOM 4',c1,'MATH');
 UPDATE public.ejadwal_exam_events SET status='PUBLISHED' WHERE id=ev;
 INSERT INTO public.ejadwal_exam_leave_requests(event_id,teacher_id,exam_date,session_codes,category,reason,status,decided_at,decided_by) VALUES(ev,t1,dt,array['S1'],'PERSONAL','RC35 test','APPROVED',clock_timestamp(),actor_id) RETURNING id INTO leave_id;
 INSERT INTO public.ejadwal_exam_badal(event_id,exam_date,session_code,room_code,supervisor_no,substitute_id,note,updated_by) VALUES(ev,dt,'S1','ROOM 4',1,t3,'RC35 test',actor_id);
 SELECT updated_at INTO stamp FROM public.ejadwal_exam_events WHERE id=ev;
 actions:=jsonb_build_array(jsonb_build_object('action','ROOM_CLEAR','data',jsonb_build_object('session_code','S1','room_code','ROOM 4','subjects','[]'::jsonb)));
 BEGIN PERFORM public.ejadwal_exam_multi_save_v1(ev,stamp,dt,actions||jsonb_build_array(jsonb_build_object('action','INVALID','data','{}'::jsonb)),true); EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT LIKE '%Unsupported batch action%' THEN RAISE; END IF; denied:=true; END;
 IF NOT denied OR (SELECT count(*) FROM public.ejadwal_exam_slots WHERE event_id=ev AND deleted_at IS NULL)<>2 OR NOT EXISTS(SELECT 1 FROM public.ejadwal_exam_badal WHERE event_id=ev AND deleted_at IS NULL) OR EXISTS(SELECT 1 FROM public.ejadwal_exam_maintenance_audit WHERE event_id=ev) OR (SELECT updated_at FROM public.ejadwal_exam_events WHERE id=ev) IS DISTINCT FROM stamp THEN RAISE EXCEPTION 'Cancellation rollback failed'; END IF;
 new_stamp:=public.ejadwal_exam_multi_save_v1(ev,stamp,dt,actions,true);
 IF new_stamp<=stamp OR EXISTS(SELECT 1 FROM public.ejadwal_exam_slots WHERE event_id=ev AND deleted_at IS NULL) OR EXISTS(SELECT 1 FROM public.ejadwal_exam_badal WHERE event_id=ev AND deleted_at IS NULL) OR (SELECT count(*) FROM public.ejadwal_exam_slots WHERE event_id=ev)<>2 THEN RAISE EXCEPTION 'Published last room cancellation failed'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.ejadwal_exam_slot_subjects WHERE event_id=ev AND subject='MATH') OR NOT EXISTS(SELECT 1 FROM public.ejadwal_exam_leave_requests WHERE id=leave_id AND deleted_at IS NULL AND status='APPROVED') OR (SELECT count(*) FROM public.ejadwal_exam_maintenance_audit WHERE event_id=ev AND action='SLOT_DELETE')<>2 OR (SELECT count(*) FROM public.ejadwal_exam_maintenance_audit WHERE event_id=ev AND action='BADAL_DELETE')<>1 THEN RAISE EXCEPTION 'Historical preservation failed'; END IF;
 IF jsonb_array_length(public.ejadwal_exam_multi_day_v1(ev,dt)->'slots')<>0 THEN RAISE EXCEPTION 'Cancelled slots still editable as active'; END IF;
 result:=public.ejadwal_exam_log_day_v1(ev,dt);
 IF EXISTS(SELECT 1 FROM jsonb_array_elements(result->'schedule_changes') x WHERE x ? 'broadcast') OR (SELECT count(*) FROM jsonb_array_elements(result->'schedule_changes') x WHERE x->>'broadcast_status'='REMOVED')<>2 THEN RAISE EXCEPTION 'Cancelled slot incorrectly projected into broadcast'; END IF;
 -- Reopen with an actual subject and no supervisor: genuine WAITING, no dummy data or revived Badal.
 new_stamp:=public.ejadwal_exam_multi_save_v1(ev,new_stamp,dt,jsonb_build_array(jsonb_build_object('action','SLOT_SAVE','data',jsonb_build_object('session_code','S1','room_code','ROOM 4','supervisor_no',1,'teacher_id',null,'subjects',jsonb_build_array(jsonb_build_object('class_id',c1,'subject','SCIENCE'))))),true);
 IF NOT EXISTS(SELECT 1 FROM public.ejadwal_exam_slots WHERE event_id=ev AND deleted_at IS NULL AND supervisor_no=1 AND teacher_id IS NULL) OR EXISTS(SELECT 1 FROM public.ejadwal_exam_badal WHERE event_id=ev AND deleted_at IS NULL) THEN RAISE EXCEPTION 'WAITING reopen failed'; END IF;
 SET CONSTRAINTS ALL IMMEDIATE;
END $$;
SELECT 'PASS — full Published cancellation, two positions, Badal/leave history, rollback, broadcast and WAITING reopen' AS result;
ROLLBACK;
