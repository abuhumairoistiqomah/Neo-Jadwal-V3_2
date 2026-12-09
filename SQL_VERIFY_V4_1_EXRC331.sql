-- Read-only; run after EX-RC.3.3.1 migration.
BEGIN TRANSACTION READ ONLY;
WITH f AS (SELECT to_regprocedure('public.ejadwal_exam_log_day_v1(uuid,date)') oid),
 d AS (SELECT oid,lower(pg_get_functiondef(oid)) body FROM f), checks AS (
 SELECT 'broadcast_projection' name,coalesce(body LIKE '%''rc3.3.1''%' AND body LIKE '%''broadcast_status''%' AND body LIKE '%''master_mismatch''%' AND body LIKE '%''broadcast''%' AND body LIKE '%first_value(original_id)%' AND body LIKE '%q.newest=1%',false) ok FROM d
 UNION ALL SELECT 'effective_assignment_only',coalesce(body LIKE '%live.deleted_at is null%' AND body LIKE '%live.effective_teacher_id=q.replacement_id%' AND body LIKE '%not live.is_badal and not live.leave_approved%',false) FROM d
 UNION ALL SELECT 'timing_and_subjects',coalesce(body LIKE '%ejadwal_exam_timed_slots_v1%' AND body LIKE '%live.timing_code%' AND body LIKE '%ejadwal_exam_slot_subjects%',false) FROM d
 UNION ALL SELECT 'staff_or_committee_only',coalesce(body LIKE '%current_user_is_staff%' AND body LIKE '%current_user_has_role(''exam_committee'')%' AND NOT has_function_privilege('anon',oid,'EXECUTE') AND has_function_privilege('authenticated',oid,'EXECUTE'),false) FROM d
 UNION ALL SELECT 'audit_private',NOT has_table_privilege('anon','public.ejadwal_exam_maintenance_audit','SELECT') AND NOT has_table_privilege('authenticated','public.ejadwal_exam_maintenance_audit','SELECT')
 ) SELECT CASE WHEN bool_and(ok) THEN 'PASS' ELSE 'FAIL' END status,jsonb_object_agg(name,ok ORDER BY name) details FROM checks;
ROLLBACK;
