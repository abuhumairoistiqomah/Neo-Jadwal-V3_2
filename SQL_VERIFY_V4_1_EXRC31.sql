-- Read-only; run as postgres after EX-RC.3.1 migration.
BEGIN TRANSACTION READ ONLY;
WITH f AS (SELECT to_regprocedure('public.ejadwal_exam_log_day_v1(uuid,date)') oid),
 d AS (SELECT oid,lower(pg_get_functiondef(oid)) body FROM f), checks AS (
 SELECT 'log_projection' name,coalesce(body LIKE '%schedule_changes%' AND body LIKE '%slot_swap%' AND body LIKE '%slot_save%' AND body LIKE '%slot_delete%' AND body LIKE '%original_id is distinct from q.replacement_id%',false) ok FROM d
 UNION ALL SELECT 'scoped_by_event_and_date',coalesce(body LIKE '%a.event_id=p_event_id%' AND body LIKE '%exam_date'')::date=p_date%',false) FROM d
 UNION ALL SELECT 'staff_or_committee_only',coalesce(body LIKE '%current_user_is_staff%' AND body LIKE '%current_user_has_role(''exam_committee'')%' AND NOT has_function_privilege('anon',oid,'EXECUTE') AND has_function_privilege('authenticated',oid,'EXECUTE'),false) FROM d
 UNION ALL SELECT 'audit_table_private',NOT has_table_privilege('anon','public.ejadwal_exam_maintenance_audit','SELECT') AND NOT has_table_privilege('authenticated','public.ejadwal_exam_maintenance_audit','SELECT')
 ) SELECT CASE WHEN bool_and(ok) THEN 'PASS' ELSE 'FAIL' END status,jsonb_object_agg(name,ok ORDER BY name) details FROM checks;
ROLLBACK;
