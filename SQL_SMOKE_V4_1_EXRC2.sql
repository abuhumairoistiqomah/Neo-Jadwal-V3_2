-- STAGING ONLY. Synthetic teachers and leave fixtures, rolled back. Requires an existing staff account.
BEGIN;
DO $$
DECLARE actor uuid; ev uuid:=gen_random_uuid(); tid uuid:=gen_random_uuid(); lid uuid; dt date:=(now() AT TIME ZONE 'Asia/Jakarta')::date; payload jsonb; a jsonb; b jsonb; t1 uuid:=gen_random_uuid(); t2 uuid:=gen_random_uuid(); cid uuid:=gen_random_uuid(); stamp timestamptz; args jsonb; blocked boolean:=false;
BEGIN
 SELECT user_id INTO actor FROM public.user_roles WHERE role IN ('ADMIN','WAKASEK') ORDER BY user_id LIMIT 1;
 IF actor IS NULL THEN RAISE EXCEPTION 'Staging staff fixture required'; END IF;
 PERFORM set_config('request.jwt.claim.sub',actor::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',actor::text,'role','authenticated')::text,true);
 INSERT INTO public.teachers(id,full_name,gender) VALUES(tid,'RC2 rollback fixture '||tid::text,'IKHWAN');
 INSERT INTO public.ejadwal_exam_events(id,title,date_start,date_end,status,created_by,updated_by) VALUES(ev,'RC2 rollback fixture',dt-2,dt,'PUBLISHED',actor,actor);
 INSERT INTO public.ejadwal_exam_sessions(event_id,exam_date,session_code,start_time,end_time) VALUES(ev,dt-2,'S1','08:00','09:00'),(ev,dt-1,'S1','08:00','09:00'),(ev,dt,'S1','08:00','09:00'),(ev,dt,'S2','09:15','10:15');
 INSERT INTO public.leave_requests(teacher_id,date_start,date_end,reason,status,absence_category) VALUES(tid,dt,dt,'RC2 fixture','APPROVED','PERSONAL') RETURNING id INTO lid;
 INSERT INTO public.leave_request_periods(leave_request_id,schedule_date,period,period_type) VALUES(lid,dt,1,'TEACHING');
 INSERT INTO public.ejadwal_exam_leave_requests(event_id,teacher_id,exam_date,session_codes,category,reason,status) VALUES
 (ev,tid,dt,array['S1'],'PERSONAL','Fixture','APPROVED'),
 (ev,tid,dt,array['S2'],'SCHOOL_DUTY','Fixture','APPROVED'),
 (ev,tid,dt-1,array['S1'],'SCHOOL_DUTY','Fixture','APPROVED'),
 (ev,tid,dt-2,array['S1'],'PERSONAL','Fixture','REJECTED');
 payload:=public.ejadwal_leave_category_teacher_activity_v320(dt-2,dt);
 SELECT value INTO a FROM jsonb_array_elements(payload) WHERE value->>'teacher_id'=tid::text AND value->>'category'='ALL';
 IF a IS NULL OR (a->>'days')::int IS DISTINCT FROM 2 OR (a->>'non_school_duty_days')::int IS DISTINCT FROM 1 OR (a->>'teaching_jp')::int IS DISTINCT FROM 1 OR (a->>'other_jp')::int IS DISTINCT FROM 0 THEN RAISE EXCEPTION 'Day/JP union mismatch %',a; END IF;
 SELECT value INTO b FROM jsonb_array_elements(payload) WHERE value->>'teacher_id'=tid::text AND value->>'category'='SCHOOL_DUTY';
 IF b IS NULL OR (b->>'days')::int IS DISTINCT FROM 2 OR (b->>'teaching_jp')::int IS DISTINCT FROM 0 THEN RAISE EXCEPTION 'School duty mismatch %',b; END IF;
 payload:=public.ejadwal_leave_category_summary_v320(dt-2,dt,tid);
 SELECT value INTO b FROM jsonb_array_elements(payload) WHERE value->>'category'='SCHOOL_DUTY';
 IF b IS NULL OR (b->>'days')::int IS DISTINCT FROM 2 OR (b->>'total_jp')::int IS DISTINCT FROM 0 THEN RAISE EXCEPTION 'Summary mismatch %',b; END IF;
 -- Add two new supervisors in an empty room, preserve the original and reject overwrite.
 INSERT INTO public.teachers(id,full_name,gender) VALUES(t1,'RC2 add fixture 1 '||t1::text,'IKHWAN'),(t2,'RC2 add fixture 2 '||t2::text,'IKHWAN');
 INSERT INTO public.classes(id,code,display_name,gender) VALUES(cid,'RC2-'||cid::text,'RC2 fixture I','IKHWAN');
 INSERT INTO public.ejadwal_exam_rooms(event_id,room_code) VALUES(ev,'ROOM 1');
 INSERT INTO public.ejadwal_exam_room_classes(event_id,room_code,class_id) VALUES(ev,'ROOM 1',cid);
 SELECT updated_at INTO stamp FROM public.ejadwal_exam_events WHERE id=ev;
 args:=jsonb_build_object('date',dt,'session_code','S1','room_code','ROOM 1','supervisor_no',1,'teacher_id',t1,'subjects',jsonb_build_array(jsonb_build_object('class_id',cid,'subject','MATH')),'reviewed',true);
 stamp:=public.ejadwal_exam_add_supervisor_v1(ev,stamp,args);
 args:=args||jsonb_build_object('supervisor_no',2,'teacher_id',t2);
 stamp:=public.ejadwal_exam_add_supervisor_v1(ev,stamp,args);
 IF (SELECT count(*) FROM public.ejadwal_exam_slots WHERE event_id=ev AND deleted_at IS NULL)<>2 OR NOT EXISTS(SELECT 1 FROM public.ejadwal_exam_slots WHERE event_id=ev AND supervisor_no=1 AND teacher_id=t1 AND deleted_at IS NULL) THEN RAISE EXCEPTION 'Quick Add did not preserve positions'; END IF;
 BEGIN
   PERFORM public.ejadwal_exam_add_supervisor_v1(ev,stamp,args);
 EXCEPTION WHEN OTHERS THEN
   IF SQLERRM NOT LIKE '%Supervisor position already exists%' THEN RAISE; END IF;
   blocked:=true;
 END;
 IF NOT blocked THEN RAISE EXCEPTION 'Quick Add allowed overwrite'; END IF;
END $$;
SELECT 'PASS — regular + exam day dedup, school duty exclusion, rejected exclusion, JP isolation, quick add no overwrite' result;
ROLLBACK;
