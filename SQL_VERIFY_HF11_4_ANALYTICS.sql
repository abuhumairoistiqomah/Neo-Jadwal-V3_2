-- Read-only, one consistent MVCC snapshot. Run as SQL Editor owner, not browser user.
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
DO $$ DECLARE staff_id uuid; BEGIN
 SELECT user_id INTO staff_id FROM public.user_roles WHERE role IN ('ADMIN','WAKASEK') ORDER BY user_id LIMIT 1;
 IF staff_id IS NULL THEN RAISE EXCEPTION 'NO_STAFF_USER_FOR_VERIFIER'; END IF;
 PERFORM set_config('request.jwt.claim.sub',staff_id::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',staff_id,'role','authenticated')::text,true);
END $$;
-- Change 29 to 60 to verify a two-chunk range, if necessary. No future dates.
WITH bounds AS (SELECT (now() AT TIME ZONE 'Asia/Jakarta')::date AS e),
all_results AS MATERIALIZED (
 SELECT e, e-29 AS s,
 public.ejadwal_teacher_effective_activity_v318(e-29,e) AS old_activity,
 public.ejadwal_teacher_effective_activity_v318_hf114(e-29,e,NULL) AS new_activity,
 public.ejadwal_permission_pattern_statistics_v1(e-29,e,NULL) AS old_permission,
 public.ejadwal_permission_pattern_statistics_v2(e-29,e,NULL) AS new_permission
 FROM bounds
), sample AS MATERIALIZED (
 -- Choose one teacher with a permission-pattern row, and one without, if available.
 SELECT q.teacher_id FROM all_results a CROSS JOIN LATERAL (
  (SELECT (x->>'teacher_id')::uuid AS teacher_id FROM jsonb_array_elements(a.old_activity) x
   WHERE EXISTS (SELECT 1 FROM jsonb_array_elements(a.old_permission->'rows') p WHERE p->>'teacher_id'=x->>'teacher_id') ORDER BY teacher_id LIMIT 1)
  UNION
  (SELECT (x->>'teacher_id')::uuid AS teacher_id FROM jsonb_array_elements(a.old_activity) x
   WHERE NOT EXISTS (SELECT 1 FROM jsonb_array_elements(a.old_permission->'rows') p WHERE p->>'teacher_id'=x->>'teacher_id') ORDER BY teacher_id LIMIT 1)
 ) q
), scoped AS MATERIALIZED (
 SELECT t.teacher_id,
  (SELECT coalesce(jsonb_agg(x ORDER BY x->>'teacher_id'),'[]'::jsonb) FROM jsonb_array_elements(a.old_activity) x WHERE x->>'teacher_id'=t.teacher_id::text) AS expected_activity,
  public.ejadwal_teacher_effective_activity_v318_hf114(a.s,a.e,t.teacher_id) AS actual_activity,
  jsonb_build_object('rows',(SELECT coalesce(jsonb_agg(x ORDER BY x->>'teacher_id'),'[]'::jsonb) FROM jsonb_array_elements(a.old_permission->'rows') x WHERE x->>'teacher_id'=t.teacher_id::text)) AS expected_permission,
  public.ejadwal_permission_pattern_statistics_v2(a.s,a.e,t.teacher_id) AS actual_permission
 FROM all_results a CROSS JOIN sample t
), checks AS (
 SELECT a.*, a.old_activity=a.new_activity AS full_activity_equal, a.old_permission=a.new_permission AS full_permission_equal,
  (SELECT count(*) FROM scoped) AS sample_count,
  (SELECT count(*) FROM scoped WHERE expected_activity IS DISTINCT FROM actual_activity OR expected_permission IS DISTINCT FROM actual_permission) AS scoped_mismatches,
  NOT has_function_privilege('anon','public.ejadwal_teacher_effective_activity_v318_hf114(date,date,uuid)','EXECUTE')
  AND NOT has_function_privilege('anon','public.ejadwal_permission_pattern_statistics_v2(date,date,uuid)','EXECUTE')
  AND has_function_privilege('authenticated','public.ejadwal_teacher_effective_activity_v318_hf114(date,date,uuid)','EXECUTE')
  AND has_function_privilege('authenticated','public.ejadwal_permission_pattern_statistics_v2(date,date,uuid)','EXECUTE')
  AND NOT has_function_privilege('anon','public.ejadwal_teacher_daily_permission_patterns_hf114_internal(date,date,uuid)','EXECUTE')
  AND NOT has_function_privilege('authenticated','public.ejadwal_teacher_daily_permission_patterns_hf114_internal(date,date,uuid)','EXECUTE')
  AND NOT has_function_privilege('service_role','public.ejadwal_teacher_daily_permission_patterns_hf114_internal(date,date,uuid)','EXECUTE')
  AND NOT has_function_privilege('authenticated','public.ejadwal_teacher_daily_permission_patterns_v1(date,date)','EXECUTE')
  AND has_function_privilege('service_role','public.ejadwal_teacher_daily_permission_patterns_v1(date,date)','EXECUTE') AS grants_ok
 FROM all_results a
)
SELECT CASE WHEN full_activity_equal AND full_permission_equal AND sample_count>0 AND scoped_mismatches=0 AND grants_ok THEN 'PASS' ELSE 'FAIL' END AS status,
 s AS date_start,e AS date_end,full_activity_equal,full_permission_equal,sample_count,scoped_mismatches,grants_ok,
 jsonb_array_length(old_activity) AS all_teacher_rows,octet_length(old_activity::text) AS all_activity_json_bytes,
 (SELECT jsonb_agg(jsonb_build_object('teacher_id',teacher_id,'scoped_activity_rows',jsonb_array_length(actual_activity),'scoped_activity_json_bytes',octet_length(actual_activity::text),'activity_equal',actual_activity=expected_activity,'permission_equal',actual_permission=expected_permission)) FROM scoped) AS scoped_samples
FROM checks;
ROLLBACK;
