-- STAGING ONLY. Synthetic changes; entire transaction rolled back.
BEGIN;
DO $$
DECLARE actor uuid; c1 uuid; c2 uuid; t1 uuid; t2 uuid; d date; d2 date; v jsonb; payload jsonb; clear1 jsonb; result jsonb; baseline text; oldid uuid; new_id uuid; n int;
BEGIN
 SELECT user_id INTO actor FROM public.user_roles WHERE role='ADMIN' LIMIT 1;
 SELECT id INTO c1 FROM public.classes WHERE is_active ORDER BY id LIMIT 1;
 SELECT id INTO c2 FROM public.classes WHERE is_active AND id<>c1 ORDER BY id LIMIT 1;
 SELECT id INTO t1 FROM public.teachers WHERE is_active ORDER BY id LIMIT 1;
 SELECT id INTO t2 FROM public.teachers WHERE is_active AND id<>t1 ORDER BY id LIMIT 1;
 IF actor IS NULL OR c1 IS NULL OR c2 IS NULL OR t1 IS NULL OR t2 IS NULL THEN RAISE EXCEPTION 'Staging fixtures missing'; END IF;
 PERFORM set_config('request.jwt.claim.sub',actor::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated')::text,true);
 SELECT greatest(current_date,coalesce((SELECT max(schedule_date) FROM public.schedule_incidentals),current_date),coalesce((SELECT max(date_end) FROM public.academic_events),current_date))+30 INTO d; d2:=d+1;
 SELECT md5(coalesce(string_agg(to_jsonb(m)::text,',' ORDER BY m.id),'')) INTO baseline FROM public.schedule_master m;
 PERFORM public.ejadwal_publish_dated_schedule_import_v3(jsonb_build_array(jsonb_build_object('schedule_date',d,'class_id',c1,'period',1,'start_time','07:40','end_time','08:40','subject','TRACE SYNTHETIC','is_combined',false,'teacher_ids',jsonb_build_array(t1))), '[]'::jsonb,'staging RC38',true,'Pengayaan');
 SELECT id INTO oldid FROM public.schedule_incidentals WHERE schedule_date=d AND class_id=c1 AND period=1 AND deleted_at IS NULL;
 v:=public.ejadwal_schedule_read_versions_v1();
 payload:=jsonb_build_array(jsonb_build_object('schedule_date',d,'class_id',c1,'period',1,'clear',false,'subject','TRACE SYNTHETIC','start_time','07:40','end_time','08:40','class_mode','NORMAL','teacher_ids',jsonb_build_array(t2),'reason','Pengayaan'),jsonb_build_object('schedule_date',d2,'class_id',c2,'period',1,'clear',false,'subject','TRACE SYNTHETIC 2','start_time','07:40','end_time','08:40','class_mode','NORMAL','teacher_ids',jsonb_build_array(t1),'reason','Private admin note'));
 result:=public.ejadwal_publish_weekly_draft_v1(payload,v);
 IF (result->>'inserted')::int<>2 OR (result->>'archived')::int<>1 THEN RAISE EXCEPTION 'batch result invalid %',result; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.schedule_incidentals WHERE id=oldid AND deleted_at IS NOT NULL) THEN RAISE EXCEPTION 'history lost'; END IF;
 SELECT id INTO new_id FROM public.schedule_incidentals WHERE schedule_date=d AND class_id=c1 AND period=1 AND deleted_at IS NULL AND public_import_reason='Pengayaan';
 IF new_id IS NULL OR NOT EXISTS(SELECT 1 FROM public.schedule_incidental_teacher_overrides WHERE incidental_id=new_id AND teacher_id=t2) THEN RAISE EXCEPTION 'swap/label failed'; END IF;
 IF EXISTS(SELECT 1 FROM public.schedule_incidentals WHERE schedule_date=d2 AND class_id=c2 AND period=1 AND deleted_at IS NULL AND public_import_reason IS NOT NULL) THEN RAISE EXCEPTION 'private note leaked'; END IF;
 BEGIN
  PERFORM public.ejadwal_publish_weekly_draft_v1(payload,v);
  RAISE EXCEPTION 'stale payload accepted';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM NOT LIKE 'STALE_WEEKLY_DRAFT%' THEN RAISE; END IF; END;
 clear1:=jsonb_build_array(jsonb_build_object('schedule_date',d,'class_id',c1,'period',1,'clear',true));
 result:=public.ejadwal_publish_weekly_draft_v1(clear1,public.ejadwal_schedule_read_versions_v1());
 IF (result->>'suppressed')::int<>1 OR EXISTS(SELECT 1 FROM public.schedule_incidentals WHERE schedule_date=d AND class_id=c1 AND period=1 AND deleted_at IS NULL) THEN RAISE EXCEPTION 'clear failed'; END IF;
 PERFORM public.ejadwal_publish_weekly_draft_v1(jsonb_build_array(payload->0),public.ejadwal_schedule_read_versions_v1());
 IF EXISTS(SELECT 1 FROM public.academic_events WHERE date_start=d AND class_id=c1 AND period_start=1 AND admin_group_code LIKE 'DATED-IMPORT-%' AND status='ACTIVE') THEN RAISE EXCEPTION 'marker not reopened'; END IF;
 SELECT count(*) INTO n FROM public.schedule_incidentals WHERE schedule_date in(d,d2) AND deleted_at IS NULL;
 BEGIN
  PERFORM public.ejadwal_publish_weekly_draft_v1(payload||jsonb_build_array(payload->0),public.ejadwal_schedule_read_versions_v1());
  RAISE EXCEPTION 'duplicate accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 IF (SELECT count(*) FROM public.schedule_incidentals WHERE schedule_date in(d,d2) AND deleted_at IS NULL)<>n THEN RAISE EXCEPTION 'rollback failed'; END IF;
 IF (SELECT md5(coalesce(string_agg(to_jsonb(m)::text,',' ORDER BY m.id),'')) FROM public.schedule_master m) IS DISTINCT FROM baseline THEN RAISE EXCEPTION 'master mutated'; END IF;
 RAISE NOTICE 'EX-RC.3.8 smoke PASS; rollback follows';
END $$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
