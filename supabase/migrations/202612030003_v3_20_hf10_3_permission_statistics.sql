-- HF10.3: staff-only aggregate of the existing backend-only permission-pattern RPC.
-- Prerequisite: HF10.3-04-Attendance-Pattern-RPC.sql (and employee_id migration).
BEGIN;
DO $$ BEGIN
  IF to_regprocedure('public.ejadwal_teacher_daily_permission_patterns_v1(date,date)') IS NULL THEN
    RAISE EXCEPTION 'HF10.3 SQL 04 must be installed first';
  END IF;
END $$;
CREATE OR REPLACE FUNCTION public.ejadwal_permission_pattern_statistics_v1(
  p_date_start date, p_date_end date, p_teacher_id uuid DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, pg_temp
AS $fn$
DECLARE result jsonb;
BEGIN
  IF auth.uid() IS NULL OR public.current_user_is_staff() IS NOT TRUE THEN
    RAISE EXCEPTION 'STAFF_REQUIRED';
  END IF;
  IF p_date_start IS NULL OR p_date_end IS NULL OR p_date_end < p_date_start
     OR p_date_end - p_date_start > 180
     OR p_date_end > (now() AT TIME ZONE 'Asia/Jakarta')::date THEN
    RAISE EXCEPTION 'INVALID_PERMISSION_STATISTICS_RANGE: maximum 181 calendar days, no future dates';
  END IF;
  WITH patterns AS MATERIALIZED (
    SELECT d.*
    FROM generate_series(0, (p_date_end-p_date_start)/31) AS chunk(n)
    CROSS JOIN LATERAL public.ejadwal_teacher_daily_permission_patterns_v1(
      p_date_start + chunk.n * 31, least(p_date_end, p_date_start + chunk.n * 31 + 30)
    ) d
    WHERE p_teacher_id IS NULL OR d.teacher_uuid = p_teacher_id
  ), events AS (
    SELECT p.teacher_uuid, p.work_date, e.kind,
      CASE
        WHEN NOT EXISTS (SELECT 1 FROM unnest(e.periods) AS jp(n)
          WHERE (p.period_categories -> jp.n::text) IS DISTINCT FROM '["PERSONAL"]'::jsonb) THEN 'PERSONAL'
        WHEN NOT EXISTS (SELECT 1 FROM unnest(e.periods) AS jp(n)
          WHERE (p.period_categories -> jp.n::text) IS DISTINCT FROM '["SCHOOL_DUTY"]'::jsonb) THEN 'SCHOOL_DUTY'
        ELSE 'OTHER'
      END AS category
    FROM patterns p
    CROSS JOIN LATERAL (VALUES
      ('LATE', p.is_late_arrival, p.late_arrival_periods),
      ('EARLY', p.is_early_departure, p.early_departure_periods)
    ) e(kind, active, periods)
    WHERE p.classification_status = 'OK' AND e.active IS TRUE AND cardinality(e.periods)>0
  ), counts AS (
    SELECT e.teacher_uuid,
      count(*) FILTER (WHERE e.kind='LATE') AS late_total,
      count(*) FILTER (WHERE e.kind='LATE' AND e.category='PERSONAL') AS late_personal,
      count(*) FILTER (WHERE e.kind='LATE' AND e.category='SCHOOL_DUTY') AS late_duty,
      count(*) FILTER (WHERE e.kind='LATE' AND e.category='OTHER') AS late_other,
      count(*) FILTER (WHERE e.kind='EARLY') AS early_total,
      count(*) FILTER (WHERE e.kind='EARLY' AND e.category='PERSONAL') AS early_personal,
      count(*) FILTER (WHERE e.kind='EARLY' AND e.category='SCHOOL_DUTY') AS early_duty,
      count(*) FILTER (WHERE e.kind='EARLY' AND e.category='OTHER') AS early_other
    FROM events e GROUP BY e.teacher_uuid
  ), reviews AS (
    SELECT p.teacher_uuid, count(*) FILTER (WHERE p.classification_status IS DISTINCT FROM 'OK') AS review_days
    FROM patterns p GROUP BY p.teacher_uuid
  )
  SELECT jsonb_build_object('rows', coalesce(jsonb_agg(jsonb_build_object(
    'teacher_id', r.teacher_uuid,
    'late_total', coalesce(c.late_total,0), 'late_personal', coalesce(c.late_personal,0),
    'late_duty', coalesce(c.late_duty,0), 'late_other', coalesce(c.late_other,0),
    'early_total', coalesce(c.early_total,0), 'early_personal', coalesce(c.early_personal,0),
    'early_duty', coalesce(c.early_duty,0), 'early_other', coalesce(c.early_other,0),
    'review_days', r.review_days
  ) ORDER BY r.teacher_uuid), '[]'::jsonb)) INTO result
  FROM reviews r LEFT JOIN counts c USING (teacher_uuid);
  RETURN result;
END;
$fn$;
REVOKE ALL ON FUNCTION public.ejadwal_permission_pattern_statistics_v1(date,date,uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.ejadwal_permission_pattern_statistics_v1(date,date,uuid) TO authenticated;
COMMENT ON FUNCTION public.ejadwal_permission_pattern_statistics_v1(date,date,uuid) IS
  'Staff-only aggregate of approved permission patterns; one event per teacher/date/type. Mixed or unknown segment categories are OTHER, reviews excluded; not physical presence.';
COMMIT;
