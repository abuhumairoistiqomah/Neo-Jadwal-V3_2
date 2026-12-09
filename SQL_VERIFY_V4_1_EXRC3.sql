-- Read-only verification, after EX-RC.3 migration, run as postgres.
BEGIN TRANSACTION READ ONLY;
WITH f AS (SELECT to_regprocedure('public.ejadwal_exam_swap_supervisors_v1(uuid,timestamptz,jsonb)') swap_oid,to_regprocedure('public.ejadwal_exam_badal_day_v1(uuid,date)') stats_oid),
 d AS (SELECT *,lower(pg_get_functiondef(swap_oid)) swap_body,lower(pg_get_functiondef(stats_oid)) stats_body FROM f),
 checks AS (
 SELECT 'swap_staff_only' name,coalesce(swap_oid IS NOT NULL AND NOT has_function_privilege('anon',swap_oid,'EXECUTE') AND has_function_privilege('authenticated',swap_oid,'EXECUTE') AND swap_body LIKE '%current_user_is_staff%',false) ok FROM d
 UNION ALL SELECT 'draft_stats_staff_only',coalesce(stats_body LIKE '%status=''draft'' and coalesce(public.current_user_is_staff(),false)%' AND NOT has_function_privilege('anon',stats_oid,'EXECUTE'),false) FROM d
 UNION ALL SELECT 'revision_and_audit',coalesce(swap_body LIKE '%for update%' AND swap_body LIKE '%e.updated_at is distinct from p_expected_updated_at%' AND swap_body LIKE '%''slot_swap''%' AND swap_body LIKE '%v_before,v_after%',false) FROM d
 UNION ALL SELECT 'source_target_identity',coalesce(swap_body LIKE '%dst.teacher_id is distinct from v_expected_teacher%' AND swap_body LIKE '%src.teacher_id is distinct from v_teacher%',false) FROM d
 UNION ALL SELECT 'leave_badal_controls_protected',coalesce(swap_body LIKE '%active badal%' AND swap_body LIKE '%pending%approved%' AND swap_body LIKE '%ejadwal_exam_timed_controls_v1%' AND swap_body LIKE '%ejadwal_exam_assert_split_v1%',false) FROM d
 UNION ALL SELECT 'unique_index_retained',EXISTS(SELECT 1 FROM pg_index i WHERE i.indexrelid=to_regclass('public.ex01b_teacher_once_per_session') AND i.indisunique AND i.indisvalid)
 ) SELECT CASE WHEN bool_and(ok) THEN 'PASS' ELSE 'FAIL' END status,jsonb_object_agg(name,ok ORDER BY name) details FROM checks;
ROLLBACK;
