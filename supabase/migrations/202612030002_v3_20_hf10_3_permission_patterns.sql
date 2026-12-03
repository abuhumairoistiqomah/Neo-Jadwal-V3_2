-- HF10.3 phase 2 / 02: install only after reviewing preview results.
-- No changes to leave records, schedule, or attendance tables.
-- Backend-only read RPC; do not share service_role credentials with HRIS/frontend.
BEGIN;
CREATE OR REPLACE FUNCTION public.ejadwal_teacher_daily_permission_patterns_v1(
  p_date_start date, p_date_end date
) RETURNS TABLE (
  employee_id text, teacher_uuid uuid, teacher_name text, work_date date,
  work_periods integer[], absent_periods integer[], non_leave_periods integer[],
  period_categories jsonb, classification_status text,
  is_late_arrival boolean, late_arrival_return_jp integer, late_arrival_periods integer[],
  is_early_departure boolean, early_departure_from_jp integer, early_departure_periods integer[],
  is_midday_leave boolean, midday_leave_periods integer[], is_full_day_leave boolean,
  declared_full_day boolean, outside_work_periods integer[]
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, pg_temp
AS $fn$
BEGIN
  IF p_date_start IS NULL OR p_date_end IS NULL
     OR p_date_end < p_date_start OR p_date_end - p_date_start > 30 THEN
    RAISE EXCEPTION 'INVALID_PERMISSION_PATTERN_RANGE: maximum 31 calendar days';
  END IF;
  RETURN QUERY
WITH params AS (
  SELECT p_date_start AS date_start, p_date_end AS date_end
), raw AS MATERIALIZED (
  SELECT lr.teacher_id, lp.schedule_date AS work_date, lp.period::integer AS jp,
         coalesce(lr.absence_category, 'UNCLASSIFIED')::text AS category,
         lr.request_type
  FROM public.leave_requests lr
  JOIN public.leave_request_periods lp ON lp.leave_request_id = lr.id
  CROSS JOIN params p
  WHERE lr.status = 'APPROVED' AND lr.deleted_at IS NULL
    AND lp.schedule_date BETWEEN p.date_start AND p.date_end
    AND lp.schedule_date BETWEEN lr.date_start AND lr.date_end
), per_period AS (
  SELECT r.teacher_id, r.work_date, r.jp,
         array_agg(DISTINCT r.category ORDER BY r.category) AS categories,
         bool_or(r.request_type = 'FULL_DAY') AS declared_full_day
  FROM raw r
  GROUP BY r.teacher_id, r.work_date, r.jp
), daily AS (
  SELECT pp.teacher_id, pp.work_date,
         array_agg(pp.jp ORDER BY pp.jp) AS absent_periods,
         jsonb_object_agg(pp.jp::text, to_jsonb(pp.categories)) AS period_categories,
         bool_or(pp.declared_full_day) AS declared_full_day
  FROM per_period pp
  GROUP BY pp.teacher_id, pp.work_date
), dates AS (
  SELECT DISTINCT d.work_date FROM daily d
), workdays AS MATERIALIZED (
  SELECT dt.work_date,
         ARRAY(SELECT g.jp FROM generate_series(0, 6) AS g(jp)
               WHERE public.ejadwal_school_period_active(dt.work_date, g.jp::smallint)
               ORDER BY g.jp) AS work_periods
  FROM dates dt
), available AS (
  SELECT d.*, w.work_periods, t.employee_id, t.full_name AS teacher_name,
         ARRAY(SELECT j.jp FROM unnest(w.work_periods) AS j(jp)
               WHERE NOT (j.jp = ANY(d.absent_periods)) ORDER BY j.jp) AS non_leave_periods,
         ARRAY(SELECT j.jp FROM unnest(d.absent_periods) AS j(jp)
               WHERE NOT (j.jp = ANY(w.work_periods)) ORDER BY j.jp) AS outside_work_periods
  FROM daily d
  JOIN workdays w ON w.work_date = d.work_date
  JOIN public.teachers t ON t.id = d.teacher_id
), checked AS (
  SELECT a.*,
         a.non_leave_periods[1] AS first_non_leave,
         a.non_leave_periods[cardinality(a.non_leave_periods)] AS last_non_leave,
         CASE
           WHEN cardinality(a.work_periods) = 0 THEN 'REVIEW_NO_WORK_PERIODS'
           WHEN cardinality(a.outside_work_periods) > 0 THEN 'REVIEW_OUTSIDE_WORK_PERIODS'
           WHEN a.declared_full_day AND cardinality(a.non_leave_periods) > 0 THEN 'REVIEW_FULL_DAY_MISMATCH'
           ELSE 'OK'
         END AS classification_status
  FROM available a
), segments AS (
  SELECT c.*,
         ARRAY(SELECT j.jp FROM unnest(c.absent_periods) AS j(jp)
               WHERE j.jp < c.first_non_leave ORDER BY j.jp) AS late_periods,
         ARRAY(SELECT j.jp FROM unnest(c.absent_periods) AS j(jp)
               WHERE j.jp > c.last_non_leave ORDER BY j.jp) AS early_periods,
         ARRAY(SELECT j.jp FROM unnest(c.absent_periods) AS j(jp)
               WHERE j.jp > c.first_non_leave AND j.jp < c.last_non_leave ORDER BY j.jp) AS middle_periods
  FROM checked c
)
SELECT s.employee_id::text, s.teacher_id AS teacher_uuid, s.teacher_name::text, s.work_date,
       s.work_periods, s.absent_periods, s.non_leave_periods, s.period_categories,
       s.classification_status,
       CASE WHEN s.classification_status = 'OK' THEN cardinality(s.late_periods) > 0 END AS is_late_arrival,
       CASE WHEN s.classification_status = 'OK' AND cardinality(s.late_periods) > 0 THEN s.first_non_leave END AS late_arrival_return_jp,
       CASE WHEN s.classification_status = 'OK' THEN s.late_periods END AS late_arrival_periods,
       CASE WHEN s.classification_status = 'OK' THEN cardinality(s.early_periods) > 0 END AS is_early_departure,
       CASE WHEN s.classification_status = 'OK' THEN s.early_periods[1] END AS early_departure_from_jp,
       CASE WHEN s.classification_status = 'OK' THEN s.early_periods END AS early_departure_periods,
       CASE WHEN s.classification_status = 'OK' THEN cardinality(s.middle_periods) > 0 END AS is_midday_leave,
       CASE WHEN s.classification_status = 'OK' THEN s.middle_periods END AS midday_leave_periods,
       CASE WHEN s.classification_status = 'OK' THEN cardinality(s.non_leave_periods) = 0 END AS is_full_day_leave,
       s.declared_full_day, s.outside_work_periods
FROM segments s
ORDER BY s.work_date DESC, s.teacher_name, s.teacher_id;
END;
$fn$;
REVOKE ALL ON FUNCTION public.ejadwal_teacher_daily_permission_patterns_v1(date,date)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.ejadwal_teacher_daily_permission_patterns_v1(date,date) TO service_role;
COMMENT ON FUNCTION public.ejadwal_teacher_daily_permission_patterns_v1(date,date) IS
  'Read-only derived approved permission patterns (not physical presence), one teacher/date, explicit period facts, existing school-period validator, 31-day maximum. Backend only.';
COMMIT;
