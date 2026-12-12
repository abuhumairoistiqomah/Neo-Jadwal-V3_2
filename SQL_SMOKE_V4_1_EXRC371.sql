-- STAGING ONLY. Requires staging ADMIN, active class and teacher. All changes roll back.
BEGIN;
DO $$
DECLARE actor uuid; cid uuid; tid uuid; tname text; d date; slot jsonb; lesson jsonb; result jsonb; baseline text; rid uuid; retained uuid;
BEGIN
 SELECT user_id INTO actor FROM public.user_roles WHERE role='ADMIN' LIMIT 1;
 SELECT id INTO cid FROM public.classes WHERE is_active LIMIT 1;
 SELECT id,full_name INTO tid,tname FROM public.teachers WHERE is_active LIMIT 1;
 IF actor IS NULL OR cid IS NULL OR tid IS NULL THEN RAISE EXCEPTION 'Staging fixtures missing'; END IF;
 PERFORM set_config('request.jwt.claim.sub',actor::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated')::text,true);
 SELECT greatest(current_date,coalesce((SELECT max(schedule_date) FROM public.schedule_incidentals),current_date),coalesce((SELECT max(date_end) FROM public.academic_events),current_date))+30 INTO d;
 SELECT md5(coalesce(string_agg(to_jsonb(m)::text,',' ORDER BY m.id),'')) INTO baseline FROM public.schedule_master m;
 slot:=jsonb_build_array(jsonb_build_object('schedule_date',d,'class_id',cid,'period',1));
 lesson:=jsonb_build_array(jsonb_build_object('schedule_date',d,'class_id',cid,'period',1,'start_time','07:40','end_time','08:40','subject','TRACE SYNTHETIC','is_combined',false,'teacher_ids',jsonb_build_array(tid)));
 -- initial import, including a neighboring blank marker
 result:=public.ejadwal_publish_dated_schedule_import_v3(lesson,jsonb_build_array(jsonb_build_object('schedule_date',d,'class_id',cid,'period',2)),'staging initial',true,'  Pengayaan  ');
 IF (result->>'inserted')::int<>1 OR (result->>'suppressed')::int<>1 THEN RAISE EXCEPTION 'initial import %',result; END IF;
 SELECT id INTO retained FROM public.academic_events WHERE admin_group_code=result->>'batch' AND period_start=2 AND status='ACTIVE';
 SELECT id INTO rid FROM public.schedule_incidentals WHERE schedule_date=d AND class_id=cid AND period=1 AND deleted_at IS NULL;
 IF rid IS NULL OR retained IS NULL THEN RAISE EXCEPTION 'initial slots missing'; END IF;
 IF NOT EXISTS(select 1 from public.schedule_incidentals where id=rid and reason='Pengayaan' and public_import_reason='Pengayaan' and override_special_note='') THEN RAISE EXCEPTION 'label not saved'; END IF;
 IF NOT EXISTS(select 1 from jsonb_array_elements(public.ejadwal_public_schedule_scope_v5(d,d,false)->'scheduleIncidentals') x where x->>'id'=rid::text and x->>'reason'='Pengayaan') THEN RAISE EXCEPTION 'public label not projected'; END IF;
 IF NOT EXISTS(select 1 from public.audit_logs where entity_id=result->>'batch' and action='SCHEDULE_IMPORT_PUBLISH' and after_data->>'reason'='Pengayaan') THEN RAISE EXCEPTION 'audit label missing'; END IF;
 -- zero-lessons clear is allowed and archives the old lesson; outside scope stays active
 result:=public.ejadwal_publish_dated_schedule_import_v3('[]'::jsonb,slot,'staging clear-only',true,'');
 IF (result->>'inserted')::int<>0 OR (result->>'archived')::int<>1 OR (result->>'suppressed')::int<>1 THEN RAISE EXCEPTION 'blank overwrite %',result; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.schedule_incidentals WHERE id=rid AND deleted_at IS NOT NULL) OR EXISTS(SELECT 1 FROM public.schedule_incidentals WHERE schedule_date=d AND class_id=cid AND period=1 AND deleted_at IS NULL) THEN RAISE EXCEPTION 'old lesson not archived'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.academic_events WHERE id=retained AND status='ACTIVE') THEN RAISE EXCEPTION 'out-of-scope marker changed'; END IF;
 -- reimport can fill the exact blank slot
 result:=public.ejadwal_publish_dated_schedule_import_v3(lesson,'[]'::jsonb,'staging refill',true,'Remedial');
 IF (SELECT count(*) FROM public.schedule_incidentals WHERE schedule_date=d AND class_id=cid AND period=1 AND deleted_at IS NULL)<>1 OR EXISTS(SELECT 1 FROM public.academic_events WHERE date_start=d AND class_id=cid AND period_start=1 AND admin_group_code LIKE 'DATED-IMPORT-%' AND status='ACTIVE') THEN RAISE EXCEPTION 'refill failed'; END IF;
 -- Blank label is allowed on a filled lesson, without resurrecting the legacy technical reason.
 result:=public.ejadwal_publish_dated_schedule_import_v3(lesson,'[]'::jsonb,'staging optional label',true,'   ');
 IF NOT EXISTS(select 1 from public.schedule_incidentals where schedule_date=d and class_id=cid and period=1 and deleted_at is null and reason is null and public_import_reason is null and override_special_note='') THEN RAISE EXCEPTION 'optional label not cleared'; END IF;
 -- reject ambiguous overlap atomically, preserving prior lesson
 BEGIN
  PERFORM public.ejadwal_publish_dated_schedule_import_v3(lesson,slot,'overlapping fill and clear',true,'Tidak boleh tersimpan');
  RAISE EXCEPTION 'overlapping payload accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 IF (SELECT count(*) FROM public.schedule_incidentals WHERE schedule_date=d AND class_id=cid AND period=1 AND deleted_at IS NULL)<>1 THEN RAISE EXCEPTION 'failed transaction changed slot'; END IF;
 -- clear then manual incidental editor RPC reopens the slot
 PERFORM public.ejadwal_publish_dated_schedule_import_v3('[]'::jsonb,slot,'manual refill test',true,'');
 rid:=public.ejadwal_upsert_schedule_incidental_v3(NULL::uuid,d,cid,1::smallint,'OVERRIDE','TRACE MANUAL',NULL::text,false,'NORMAL',ARRAY[tid],ARRAY[tname],NULL::text,'Staging smoke','Perubahan Jadwal','07:40'::time,'08:40'::time,true);
 IF EXISTS(select 1 from jsonb_array_elements(public.ejadwal_public_schedule_scope_v5(d,d,false)->'scheduleIncidentals') x where x->>'id'=rid::text and coalesce(x->>'reason','')<>'') THEN RAISE EXCEPTION 'manual private reason leaked'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.schedule_incidentals WHERE id=rid AND deleted_at IS NULL) OR EXISTS(SELECT 1 FROM public.academic_events WHERE date_start=d AND class_id=cid AND period_start=1 AND admin_group_code LIKE 'DATED-IMPORT-%' AND status='ACTIVE') THEN RAISE EXCEPTION 'manual editor did not reopen'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.academic_events WHERE id=retained AND status='ACTIVE') THEN RAISE EXCEPTION 'neighbor clear changed'; END IF;
 IF (SELECT md5(coalesce(string_agg(to_jsonb(m)::text,',' ORDER BY m.id),'')) FROM public.schedule_master m) IS DISTINCT FROM baseline THEN RAISE EXCEPTION 'master changed'; END IF;
 RAISE NOTICE 'EX-RC.3.7.1 staging smoke PASS (rollback follows)';
END $$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
