-- STAGING ONLY. Synthetic records, rollback even on success.
BEGIN;
DO $$
DECLARE actor uuid; t uuid; d date; label text:='TRACE BULK '||gen_random_uuid()::text; label2 text; badlabel text; payload jsonb; result jsonb; before_master text; rejected boolean; a jsonb; b jsonb;
BEGIN
 SELECT user_id INTO actor FROM public.user_roles WHERE role='ADMIN' LIMIT 1;
 SELECT id INTO t FROM public.teachers WHERE is_active ORDER BY id LIMIT 1;
 IF actor IS NULL OR t IS NULL THEN RAISE EXCEPTION 'Staging fixtures missing'; END IF;
 PERFORM set_config('request.jwt.claim.sub',actor::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated')::text,true);
 d:=(now() at time zone 'Asia/Jakarta')::date+30; label2:=label||' SECOND'; badlabel:=label||' CONFLICT';
 SELECT md5(coalesce(string_agg(to_jsonb(m)::text,',' ORDER BY m.id),'')) INTO before_master FROM public.schedule_master m;
 a:=jsonb_build_object('name',label||' IKHWAN','gender','IKHWAN','start',d,'end',d,'rows',jsonb_build_array(jsonb_build_object('schedule_date',d,'period',1,'start_time','07:40','end_time','08:40','subject','Math','teacher_ids',jsonb_build_array(t))));
 b:=jsonb_build_object('name',label2||' IKHWAN','gender','IKHWAN','start',d,'end',d,'rows',jsonb_build_array(jsonb_build_object('schedule_date',d,'period',3,'start_time','10:00','end_time','11:00','subject','Science','teacher_ids',jsonb_build_array(t))));
 rejected:=false;
 BEGIN
  PERFORM public.ejadwal_import_temporary_classes_v1(jsonb_build_array(a,a||jsonb_build_object('name',badlabel||' IKHWAN')),public.ejadwal_schedule_read_versions_v1());
 EXCEPTION WHEN OTHERS THEN
  IF SQLERRM NOT LIKE '%Teacher/class interval conflict%' THEN RAISE; END IF;
  rejected:=true;
 END;
 IF NOT rejected OR EXISTS(SELECT 1 FROM public.classes WHERE display_name IN (label||' IKHWAN',badlabel||' IKHWAN')) THEN RAISE EXCEPTION 'Atomic rollback failed'; END IF;
 payload:=jsonb_build_array(a,b);
 result:=public.ejadwal_import_temporary_classes_v1(payload,public.ejadwal_schedule_read_versions_v1());
 IF (result->>'classes')::integer<>2 OR (result->>'inserted')::integer<>2 THEN RAISE EXCEPTION 'Import count mismatch'; END IF;
 IF (SELECT count(*) FROM public.schedule_incidentals si JOIN public.classes c ON c.id=si.class_id WHERE c.display_name IN (label||' IKHWAN',label2||' IKHWAN') AND si.schedule_date=d AND si.period IN (1,3) AND si.deleted_at IS NULL)<>2 THEN RAISE EXCEPTION 'Dated slots missing'; END IF;
 IF (SELECT md5(coalesce(string_agg(to_jsonb(m)::text,',' ORDER BY m.id),'')) FROM public.schedule_master m) IS DISTINCT FROM before_master THEN RAISE EXCEPTION 'Master changed'; END IF;
 RAISE NOTICE 'EX-RC.3.8.7.5 smoke PASS; rollback follows';
END $$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
