-- Read-only verification in SQL Editor. No JWT/session claims persist beyond rollback.
-- Privilege check does not replace testing a real staff login in the application.
BEGIN READ ONLY;
SELECT has_function_privilege('anon','public.ejadwal_permission_pattern_statistics_v1(date,date,uuid)','EXECUTE') AS anon_can_execute,
       has_function_privilege('authenticated','public.ejadwal_permission_pattern_statistics_v1(date,date,uuid)','EXECUTE') AS authenticated_can_execute_staff_guarded,
       has_function_privilege('authenticated','public.ejadwal_teacher_daily_permission_patterns_v1(date,date)','EXECUTE') AS raw_rpc_authenticated_can_execute,
       has_function_privilege('service_role','public.ejadwal_teacher_daily_permission_patterns_v1(date,date)','EXECUTE') AS raw_rpc_backend_can_execute;
-- Use a real existing ADMIN/WAKASEK in the SQL Editor for a transaction-local auth context.
DO $$ DECLARE staff_id uuid; BEGIN
  SELECT user_id INTO staff_id FROM public.user_roles WHERE role IN ('ADMIN','WAKASEK') ORDER BY user_id LIMIT 1;
  IF staff_id IS NULL THEN RAISE EXCEPTION 'NO_STAFF_USER_FOR_VERIFIER'; END IF;
  PERFORM set_config('request.jwt.claim.sub',staff_id::text,true);
  PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',staff_id,'role','authenticated')::text,true);
END $$;
WITH bounds AS (SELECT (now() AT TIME ZONE 'Asia/Jakarta')::date AS last_day),
result AS MATERIALIZED (
 SELECT public.ejadwal_permission_pattern_statistics_v1(last_day-29,last_day,NULL) AS data FROM bounds
), rows AS (
 SELECT r.* FROM result CROSS JOIN LATERAL jsonb_to_recordset(result.data->'rows') AS r(
   teacher_id uuid, late_total bigint, late_personal bigint, late_duty bigint, late_other bigint,
   early_total bigint, early_personal bigint, early_duty bigint, early_other bigint, review_days bigint)
), raw_counts AS (
 SELECT count(*) FILTER (WHERE d.is_late_arrival IS TRUE AND d.classification_status='OK') AS late,
        count(*) FILTER (WHERE d.is_early_departure IS TRUE AND d.classification_status='OK') AS early,
        count(*) FILTER (WHERE d.classification_status IS DISTINCT FROM 'OK') AS review
 FROM bounds CROSS JOIN LATERAL public.ejadwal_teacher_daily_permission_patterns_v1(last_day-29,last_day) d
)
SELECT count(*) AS teacher_rows,
  count(*)-count(DISTINCT teacher_id) AS duplicate_teachers,
  count(*) FILTER (WHERE late_total IS DISTINCT FROM late_personal+late_duty+late_other OR early_total IS DISTINCT FROM early_personal+early_duty+early_other) AS invalid_breakdown,
  coalesce(sum(late_total),0) AS late_total, coalesce(sum(late_personal),0) AS late_personal, coalesce(sum(late_duty),0) AS late_duty, coalesce(sum(late_other),0) AS late_other,
  coalesce(sum(early_total),0) AS early_total, coalesce(sum(early_personal),0) AS early_personal, coalesce(sum(early_duty),0) AS early_duty, coalesce(sum(early_other),0) AS early_other,
  coalesce(sum(review_days),0) AS review_days,
  coalesce(sum(late_total),0)=(SELECT late FROM raw_counts) AND coalesce(sum(early_total),0)=(SELECT early FROM raw_counts) AND coalesce(sum(review_days),0)=(SELECT review FROM raw_counts) AS matches_raw_patterns
FROM rows;
-- Explicitly display results for two chunks (61 days) to check the range path.
SELECT jsonb_array_length(public.ejadwal_permission_pattern_statistics_v1(
  (now() AT TIME ZONE 'Asia/Jakarta')::date-60,(now() AT TIME ZONE 'Asia/Jakarta')::date,NULL)->'rows') AS teacher_rows_61_days;
ROLLBACK;
