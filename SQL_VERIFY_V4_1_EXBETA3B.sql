-- Read-only, run as postgres after migration.
DO $$
BEGIN
 IF to_regclass('public.exbeta3b_leave_teacher_status') IS NULL OR NOT EXISTS(SELECT 1 FROM pg_trigger WHERE tgname='exbeta3b_single_pending' AND tgrelid='public.ejadwal_exam_leave_requests'::regclass AND tgenabled<>'D' AND NOT tgisinternal) THEN RAISE EXCEPTION 'Missing pending guard/index'; END IF;
 IF has_function_privilege('anon','public.ejadwal_submit_exam_leave_v1(uuid,uuid,date,text[],text,text)','EXECUTE') OR NOT has_function_privilege('authenticated','public.ejadwal_submit_exam_leave_v1(uuid,uuid,date,text[],text,text)','EXECUTE') THEN RAISE EXCEPTION 'Direct submit grants incorrect'; END IF;
 IF has_function_privilege('anon','public.ejadwal_exam_leave_submit_core_v1(uuid,uuid,date,text[],text,text,boolean)','EXECUTE') OR has_function_privilege('authenticated','public.ejadwal_exam_leave_submit_core_v1(uuid,uuid,date,text[],text,text,boolean)','EXECUTE') THEN RAISE EXCEPTION 'Core must be private'; END IF;
 IF NOT has_function_privilege('anon','public.ejadwal_submit_exam_leave_wa_v1(uuid,uuid,date,text[],text,text)','EXECUTE') OR NOT has_function_privilege('authenticated','public.ejadwal_submit_exam_leave_wa_v1(uuid,uuid,date,text[],text,text)','EXECUTE') OR NOT has_function_privilege('anon','public.ejadwal_exam_public_leave_status_v1(uuid,uuid,date)','EXECUTE') OR NOT has_function_privilege('authenticated','public.ejadwal_exam_public_leave_status_v1(uuid,uuid,date)','EXECUTE') THEN RAISE EXCEPTION 'Public RPC grant missing'; END IF;
 IF has_table_privilege('anon','public.ejadwal_exam_leave_requests','SELECT') OR has_table_privilege('authenticated','public.ejadwal_exam_leave_requests','SELECT') OR has_table_privilege('anon','public.ejadwal_exam_leave_requests','INSERT') OR has_table_privilege('authenticated','public.ejadwal_exam_leave_requests','INSERT') THEN RAISE EXCEPTION 'Leave table access exposed'; END IF;
 IF position('current_user_is_staff' in pg_get_functiondef('public.ejadwal_submit_exam_leave_v1(uuid,uuid,date,text[],text,text)'::regprocedure))=0 THEN RAISE EXCEPTION 'Missing direct staff guard'; END IF;
END $$;
SELECT 'PASS — EX-BETA.3B structure and permission checks' AS result;
-- Existing duplicates are intentionally not rewritten; staff resolve these manually.
SELECT l.event_id,l.teacher_id,t.full_name,count(*) AS pending_count
FROM public.ejadwal_exam_leave_requests l JOIN public.teachers t ON t.id=l.teacher_id
WHERE l.deleted_at IS NULL AND l.status='PENDING'
GROUP BY l.event_id,l.teacher_id,t.full_name HAVING count(*)>1;
