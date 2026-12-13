-- STAGING ONLY. Synthetic records, all changes rolled back. Requires existing staff.
BEGIN;
DO $$
DECLARE actor uuid; ev uuid:=gen_random_uuid(); a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); c1 uuid:=gen_random_uuid(); c2 uuid:=gen_random_uuid(); dt date:=(now() at time zone 'Asia/Jakarta')::date; stamp timestamptz; next_stamp timestamptz; swap_args jsonb; subject_args jsonb; actions jsonb; denied boolean:=false;
BEGIN
 SELECT user_id INTO actor FROM public.user_roles WHERE role IN ('ADMIN','WAKASEK') ORDER BY user_id LIMIT 1;
 IF actor IS NULL THEN RAISE EXCEPTION 'Staging staff fixture required'; END IF;
 PERFORM set_config('request.jwt.claim.sub',actor::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',actor::text,'role','authenticated')::text,true);
 INSERT INTO public.teachers(id,full_name,gender) VALUES(a,'RC34 test '||a,'IKHWAN'),(b,'RC34 test '||b,'IKHWAN');
 INSERT INTO public.classes(id,code,display_name,gender) VALUES(c1,'RC34-'||c1,'RC34 fixture I','IKHWAN'),(c2,'RC34-'||c2,'RC34 fixture I','IKHWAN');
 INSERT INTO public.ejadwal_exam_events(id,title,date_start,date_end,status,created_by,updated_by) VALUES(ev,'RC34 rollback fixture',dt,dt,'DRAFT',actor,actor);
 INSERT INTO public.ejadwal_exam_sessions(event_id,exam_date,session_code,start_time,end_time) VALUES(ev,dt,'S1','08:00','09:00');
 INSERT INTO public.ejadwal_exam_rooms(event_id,room_code) VALUES(ev,'ROOM 2'),(ev,'ROOM 4');
 INSERT INTO public.ejadwal_exam_room_classes(event_id,room_code,class_id) VALUES(ev,'ROOM 2',c1),(ev,'ROOM 4',c2);
 INSERT INTO public.ejadwal_exam_slots(event_id,exam_date,session_code,room_code,supervisor_no,teacher_id) VALUES(ev,dt,'S1','ROOM 2',1,a),(ev,dt,'S1','ROOM 4',1,b);
 INSERT INTO public.ejadwal_exam_slot_subjects(event_id,exam_date,session_code,room_code,class_id,subject) VALUES(ev,dt,'S1','ROOM 2',c1,'MATH'),(ev,dt,'S1','ROOM 4',c2,'SCIENCE');
 SELECT updated_at INTO stamp FROM public.ejadwal_exam_events WHERE id=ev;
 swap_args:=jsonb_build_object('session_code','S1','room_code','ROOM 2','supervisor_no',1,'teacher_id',b,'expected_target_teacher_id',a,'source_room_code','ROOM 4','source_supervisor_no',1);
 subject_args:=jsonb_build_object('session_code','S1','room_code','ROOM 2','supervisor_no',1,'teacher_id',b,'subjects',jsonb_build_array(jsonb_build_object('class_id',c1,'subject','ENGLISH')));
 actions:=jsonb_build_array(jsonb_build_object('action','SLOT_SWAP','data',swap_args),jsonb_build_object('action','SLOT_SAVE','data',subject_args));
 BEGIN PERFORM public.ejadwal_exam_multi_save_v1(ev,stamp,dt,actions||jsonb_build_array(jsonb_build_object('action','INVALID','data','{}'::jsonb)),true); EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT LIKE '%Unsupported batch action%' THEN RAISE; END IF; denied:=true; END;
 IF NOT denied OR NOT EXISTS(SELECT 1 FROM public.ejadwal_exam_slots WHERE event_id=ev AND room_code='ROOM 2' AND teacher_id=a) OR EXISTS(SELECT 1 FROM public.ejadwal_exam_maintenance_audit WHERE event_id=ev) OR (SELECT updated_at FROM public.ejadwal_exam_events WHERE id=ev) IS DISTINCT FROM stamp THEN RAISE EXCEPTION 'Atomic rollback failed'; END IF;
 next_stamp:=public.ejadwal_exam_multi_save_v1(ev,stamp,dt,actions||jsonb_build_array(jsonb_build_object('action','SESSION_SAVE','data',jsonb_build_object('session_code','S2','start_time','09:15','end_time','10:15'))),true);
 IF NOT EXISTS(SELECT 1 FROM public.ejadwal_exam_slots WHERE event_id=ev AND room_code='ROOM 2' AND teacher_id=b) OR NOT EXISTS(SELECT 1 FROM public.ejadwal_exam_slots WHERE event_id=ev AND room_code='ROOM 4' AND teacher_id=a) OR NOT EXISTS(SELECT 1 FROM public.ejadwal_exam_slot_subjects WHERE event_id=ev AND room_code='ROOM 2' AND subject='ENGLISH') OR NOT EXISTS(SELECT 1 FROM public.ejadwal_exam_sessions WHERE event_id=ev AND session_code='S2') THEN RAISE EXCEPTION 'Batch result mismatch'; END IF;
 IF NOT ((public.ejadwal_exam_multi_day_v1(ev,dt)->'period_codes') ? 'S2') THEN RAISE EXCEPTION 'Missing period session'; END IF;
 denied:=false;
 BEGIN PERFORM public.ejadwal_exam_multi_save_v1(ev,stamp,dt,actions,true); EXCEPTION WHEN serialization_failure THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'Stale revision accepted'; END IF;
 SET CONSTRAINTS ALL IMMEDIATE;
END $$;
SELECT 'PASS — atomic rollback, swap, subjects, new session, period codes and stale revision' AS result;
ROLLBACK;
