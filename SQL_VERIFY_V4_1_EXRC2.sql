-- Read only, run as postgres after EX-RC.2 migration.
BEGIN TRANSACTION READ ONLY;
WITH f(name,signature) AS (VALUES
 ('teacher_activity','public.ejadwal_leave_category_teacher_activity_v320(date,date)'),
 ('category_summary','public.ejadwal_leave_category_summary_v320(date,date,uuid)'),
 ('quick_add','public.ejadwal_exam_add_supervisor_v1(uuid,timestamptz,jsonb)')),
 defs AS (SELECT name,to_regprocedure(signature) oid,pg_get_functiondef(to_regprocedure(signature)) body FROM f),
 checks AS (
 SELECT name||'_staff_only' name,coalesce(oid IS NOT NULL AND NOT has_function_privilege('anon',oid,'EXECUTE') AND has_function_privilege('authenticated',oid,'EXECUTE') AND body LIKE '%current_user_is_staff%',false) ok FROM defs
 UNION ALL SELECT 'exam_days_not_jp',coalesce((SELECT body LIKE '%EXAM_DAY%' AND body LIKE '%NULL::integer%' AND body LIKE '%COUNT(DISTINCT date)%' FROM defs WHERE name='teacher_activity'),false)
 UNION ALL SELECT 'non_duty_unique_days',coalesce((SELECT body LIKE '%non_school_duty_days%' AND body LIKE '%non_duty_days%' FROM defs WHERE name='teacher_activity'),false)
 UNION ALL SELECT 'category_summary_day_only',coalesce((SELECT body LIKE '%EXAM_DAY%' AND body LIKE '%COUNT(period)%' FROM defs WHERE name='category_summary'),false)
 UNION ALL SELECT 'quick_add_revision_no_overwrite',coalesce((SELECT body LIKE '%FOR UPDATE%' AND body LIKE '%Supervisor position already exists%' AND body LIKE '%ejadwal_exam_maintain_v1%' FROM defs WHERE name='quick_add'),false)
 ) SELECT CASE WHEN bool_and(ok) THEN 'PASS' ELSE 'FAIL' END status,jsonb_object_agg(name,ok ORDER BY name) details FROM checks;
ROLLBACK;
