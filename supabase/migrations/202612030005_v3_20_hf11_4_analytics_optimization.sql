-- HF11.4 additive read optimization. No table, data or existing RPC changes.
-- Requires HF10.3 permission statistics and V3.18 effective activity.
BEGIN;
CREATE OR REPLACE FUNCTION public.ejadwal_teacher_effective_activity_v318_hf114(
  p_date_start date,
  p_date_end date,
  p_teacher_id uuid DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $fn$
DECLARE
  v_result jsonb;
BEGIN
  IF auth.uid() IS NULL OR public.current_user_is_staff() IS NOT TRUE THEN
    RAISE EXCEPTION 'STAFF_REQUIRED';
  END IF;
  IF p_date_start IS NULL OR p_date_end IS NULL OR p_date_end < p_date_start
    OR (p_date_end - p_date_start) > 730 THEN
    RAISE EXCEPTION 'ANALYTICS_DATE_RANGE_INVALID';
  END IF;

  WITH
  dates AS (
    SELECT gs::date AS schedule_date,
           extract(isodow FROM gs)::smallint AS day_of_week
    FROM generate_series(p_date_start, p_date_end, interval '1 day') gs
    WHERE extract(isodow FROM gs) BETWEEN 1 AND 5
  ),
  master_ranked AS (
    SELECT d.schedule_date, sm.id AS schedule_id, sm.class_id, sm.period,
           sm.subject, sm.other_teachers_supervise,
           row_number() over (PARTITION BY d.schedule_date, sm.class_id, sm.period ORDER BY sm.id) AS rn
    FROM dates d
    JOIN public.schedule_master sm ON sm.day_of_week=d.day_of_week
      AND sm.is_active=true AND sm.deleted_at IS NULL AND sm.period BETWEEN 1 AND 6
  ),
  -- Preserve distinct master rows when no date override exists. A date override
  -- replaces the whole class/date/JP group once, matching effectiveSchedule.ts.
  master_slots AS (SELECT * FROM master_ranked),
  incidental_ranked AS (
    SELECT si.*,
           row_number() over (PARTITION BY si.schedule_date,si.class_id,si.period
                              ORDER BY si.updated_at DESC,si.id DESC) AS rn
    FROM public.schedule_incidentals si
    WHERE si.schedule_date BETWEEN p_date_start AND p_date_end
      AND si.deleted_at IS NULL AND si.period BETWEEN 1 AND 6
  ),
  incidental_slots AS (SELECT * FROM incidental_ranked WHERE rn=1),
  effective_sessions AS (
    SELECT ms.schedule_date, ms.class_id, ms.period,ms.schedule_id,
           si.id AS incidental_id,
           coalesce(nullif(trim(si.override_subject),''),ms.subject) AS subject,
           ms.other_teachers_supervise,
           si.reason AS incidental_reason,si.incidental_type,
           EXISTS (SELECT 1 FROM public.schedule_incidental_teacher_overrides ito
                   WHERE ito.incidental_id=si.id) AS teacher_team_replaced
    FROM master_slots ms
    LEFT JOIN incidental_slots si ON si.schedule_date=ms.schedule_date
      AND si.class_id=ms.class_id AND si.period=ms.period
    WHERE si.id IS NULL OR ms.rn=1
    UNION ALL
    SELECT si.schedule_date,si.class_id,si.period,null::uuid AS schedule_id,
           si.id AS incidental_id,coalesce(si.override_subject,'') AS subject,
           false AS other_teachers_supervise,
           si.reason,si.incidental_type,
           EXISTS (SELECT 1 FROM public.schedule_incidental_teacher_overrides ito
                   WHERE ito.incidental_id=si.id)
    FROM incidental_slots si
    WHERE NOT EXISTS (SELECT 1 FROM master_slots ms
                      WHERE ms.schedule_date=si.schedule_date
                        AND ms.class_id=si.class_id AND ms.period=si.period)
  ),
  active_sessions AS (
    SELECT e.*
    FROM effective_sessions e
    WHERE NOT EXISTS (
      SELECT 1 FROM public.academic_events ae
      WHERE ae.status='ACTIVE' AND e.schedule_date BETWEEN ae.date_start AND ae.date_end
        AND (ae.scope='ALL' OR (ae.scope='CLASS' AND ae.class_id=e.class_id))
        AND (ae.period_start IS NULL OR e.period BETWEEN ae.period_start AND ae.period_end)
        AND (
          -- A dated explicit teacher-team replacement can teach during a
          -- non-holiday calendar closure; master/room-only cannot.
          concat_ws(' ',ae.event_name,ae.event_type) ~* 'libur|holiday|cuti bersama'
          OR e.incidental_id IS NULL OR NOT e.teacher_team_replaced
          OR NOT EXISTS (SELECT 1 FROM public.schedule_incidental_teacher_overrides ito
                         WHERE ito.incidental_id=e.incidental_id AND ito.action='SET'
                           AND ito.teacher_id IS NOT NULL)
        )
    )
  ),
  instructional_sessions AS (
    SELECT e.*
    FROM active_sessions e
    -- Incidental roles such as exam invigilation are NOT instructional JP.
    -- This is based on explicit operational note/type, not on 'TO' in a subject name.
    WHERE NOT (
      coalesce(e.incidental_reason,'') ~* '\m(mengawas|pengawas|panitia|piket|rapat|seminar|outing)\M'
      OR coalesce(e.incidental_type,'') ~* '\m(mengawas|pengawas|panitia|piket|rapat|seminar|outing)\M'
    )
  ),
  scheduled_teaching AS (
    SELECT DISTINCT assigned.teacher_id, s.schedule_date, s.period
    FROM instructional_sessions s
    JOIN LATERAL (
      SELECT smt.teacher_id,smt.position
      FROM public.schedule_master_teachers smt
      WHERE smt.schedule_id=s.schedule_id
        AND NOT s.teacher_team_replaced
      UNION ALL
      SELECT ito.teacher_id,ito.position
      FROM public.schedule_incidental_teacher_overrides ito
      WHERE ito.incidental_id=s.incidental_id AND s.teacher_team_replaced
        AND ito.action='SET'
    ) assigned ON assigned.teacher_id IS NOT NULL
    WHERE (assigned.position=1 OR NOT s.other_teachers_supervise
           OR s.subject ~* 'qur.?an|tahsin')
      AND (p_teacher_id IS NULL OR assigned.teacher_id=p_teacher_id)
  ),
  substitute_teaching AS (
    SELECT DISTINCT cs.substitute_teacher_id AS teacher_id,cs.schedule_date,cs.period
    FROM public.coverage_slots cs
    WHERE cs.schedule_date BETWEEN p_date_start AND p_date_end
      AND cs.period BETWEEN 1 AND 6
      AND cs.status IN ('ASSIGNED','COMPLETED') AND cs.deleted_at IS NULL
      AND cs.substitute_teacher_id IS NOT NULL
      AND (p_teacher_id IS NULL OR cs.substitute_teacher_id=p_teacher_id)
  ),
  -- Include legacy/admin absence only where it represents an actual absent teacher;
  -- OFFICIAL_DUTY is a separate operational reason, never 'JP izin'.
  legacy_absence AS (
    SELECT DISTINCT cs.absent_teacher_id AS teacher_id,cs.schedule_date,cs.period
    FROM public.coverage_slots cs
    WHERE cs.schedule_date BETWEEN p_date_start AND p_date_end
      AND cs.period BETWEEN 1 AND 6 AND cs.deleted_at IS NULL
      AND cs.status <> 'CANCELLED'
      AND cs.source IN ('LEGACY_IMPORT','ADMIN_MANUAL')
      AND cs.absent_teacher_id IS NOT NULL
      AND (p_teacher_id IS NULL OR cs.absent_teacher_id=p_teacher_id)
  ),
  approved_leave AS (
    SELECT DISTINCT lr.teacher_id,lp.schedule_date,lp.period,lp.period_type
    FROM public.leave_request_periods lp
    JOIN public.leave_requests lr ON lr.id=lp.leave_request_id
    WHERE lr.status='APPROVED' AND lr.deleted_at IS NULL
      AND (p_teacher_id IS NULL OR lr.teacher_id=p_teacher_id)
      AND lp.schedule_date BETWEEN p_date_start AND p_date_end
  ),
  leave_jp AS (
    SELECT teacher_id,schedule_date,period
    FROM approved_leave WHERE period_type='TEACHING' AND period BETWEEN 1 AND 6
    UNION
    SELECT teacher_id,schedule_date,period FROM legacy_absence
  ),
  leave_days AS (
    SELECT teacher_id,schedule_date FROM approved_leave
    UNION
    SELECT teacher_id,schedule_date FROM legacy_absence
  ),
  official_duty_blocks AS (
    SELECT sc.teacher_id,d.schedule_date,p.period
    FROM public.substitute_constraints sc
    JOIN dates d ON (
      (sc.constraint_type='DATE' AND sc.specific_date=d.schedule_date)
      OR (sc.constraint_type='WEEKLY'
        AND (sc.day_of_week IS NULL OR sc.day_of_week=d.day_of_week)
        AND (sc.valid_from IS NULL OR sc.valid_from<=d.schedule_date)
        AND (sc.valid_until IS NULL OR sc.valid_until>=d.schedule_date))
    )
    CROSS JOIN LATERAL generate_series(1,6) AS p(period)
    WHERE sc.is_active AND sc.deleted_at IS NULL AND sc.blocks_normal_teaching
      AND (p_teacher_id IS NULL OR sc.teacher_id=p_teacher_id)
      AND p.period BETWEEN sc.period_start AND sc.period_end
  ),
  missed_coverage AS (
    SELECT DISTINCT cs.absent_teacher_id AS teacher_id,cs.schedule_date,cs.period
    FROM public.coverage_slots cs
    WHERE cs.schedule_date BETWEEN p_date_start AND p_date_end
      AND cs.period BETWEEN 1 AND 6 AND cs.deleted_at IS NULL
      AND cs.status <> 'CANCELLED' AND cs.absent_teacher_id IS NOT NULL
      AND (p_teacher_id IS NULL OR cs.absent_teacher_id=p_teacher_id)
  ),
  -- Explicit non-instructional dated duties take precedence over a base teaching
  -- slot on that date/JP; don't count invigilation as teaching.
  nonteaching_incidental AS (
    SELECT DISTINCT assigned.teacher_id,s.schedule_date,s.period
    FROM active_sessions s
    JOIN LATERAL (
      SELECT ito.teacher_id FROM public.schedule_incidental_teacher_overrides ito
      WHERE ito.incidental_id=s.incidental_id AND ito.action='SET'
    ) assigned ON assigned.teacher_id IS NOT NULL
    WHERE (coalesce(s.incidental_reason,'') ~* '\m(mengawas|pengawas|panitia|piket|rapat|seminar|outing)\M'
        OR coalesce(s.incidental_type,'') ~* '\m(mengawas|pengawas|panitia|piket|rapat|seminar|outing)\M')
      AND (p_teacher_id IS NULL OR assigned.teacher_id=p_teacher_id)
  ),
  teaching_units AS (
    SELECT DISTINCT candidate.teacher_id,candidate.schedule_date,candidate.period
    FROM (
      SELECT * FROM scheduled_teaching
      UNION ALL
      SELECT * FROM substitute_teaching
    ) candidate
    WHERE NOT EXISTS (SELECT 1 FROM approved_leave a
      WHERE a.teacher_id=candidate.teacher_id AND a.schedule_date=candidate.schedule_date AND a.period=candidate.period)
      AND NOT EXISTS (SELECT 1 FROM legacy_absence a
      WHERE a.teacher_id=candidate.teacher_id AND a.schedule_date=candidate.schedule_date AND a.period=candidate.period)
      AND NOT EXISTS (SELECT 1 FROM official_duty_blocks b
      WHERE b.teacher_id=candidate.teacher_id AND b.schedule_date=candidate.schedule_date AND b.period=candidate.period)
      AND NOT EXISTS (SELECT 1 FROM missed_coverage a
      WHERE a.teacher_id=candidate.teacher_id AND a.schedule_date=candidate.schedule_date AND a.period=candidate.period)
      AND NOT EXISTS (SELECT 1 FROM nonteaching_incidental a
      WHERE a.teacher_id=candidate.teacher_id AND a.schedule_date=candidate.schedule_date AND a.period=candidate.period)
  ),
  -- Aggregate each set once, instead of correlated scans per teacher.
  teaching_counts AS (
    SELECT teacher_id, count(*)::int AS jp, count(DISTINCT schedule_date)::int AS days
    FROM teaching_units GROUP BY teacher_id
  ), leave_jp_counts AS (
    SELECT teacher_id, count(*)::int AS jp FROM leave_jp GROUP BY teacher_id
  ), leave_day_counts AS (
    SELECT teacher_id, count(*)::int AS days FROM leave_days GROUP BY teacher_id
  ), teacher_counts AS (
    SELECT t.id AS teacher_id,
      coalesce(tc.jp,0) AS effective_teaching_jp,
      coalesce(lj.jp,0) AS leave_jp,
      coalesce(tc.days,0) AS effective_teaching_days,
      coalesce(ld.days,0) AS leave_days
    FROM public.teachers t
    LEFT JOIN teaching_counts tc ON tc.teacher_id=t.id
    LEFT JOIN leave_jp_counts lj ON lj.teacher_id=t.id
    LEFT JOIN leave_day_counts ld ON ld.teacher_id=t.id
    WHERE (p_teacher_id IS NULL OR t.id=p_teacher_id)
      AND (t.is_active OR tc.teacher_id IS NOT NULL OR ld.teacher_id IS NOT NULL)
  )
  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'teacher_id',teacher_id,
    'effective_teaching_jp',effective_teaching_jp,
    'leave_jp',leave_jp,
    'effective_teaching_days',effective_teaching_days,
    'leave_days',leave_days
  ) ORDER BY teacher_id),'[]'::jsonb) INTO v_result FROM teacher_counts;

  RETURN v_result;
END;
$fn$;

REVOKE ALL ON FUNCTION public.ejadwal_teacher_effective_activity_v318_hf114(date,date,uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.ejadwal_teacher_effective_activity_v318_hf114(date,date,uuid) TO authenticated;
CREATE OR REPLACE FUNCTION public.ejadwal_teacher_daily_permission_patterns_hf114_internal(
  p_date_start date, p_date_end date, p_teacher_id uuid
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
    AND (p_teacher_id IS NULL OR lr.teacher_id = p_teacher_id)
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
REVOKE ALL ON FUNCTION public.ejadwal_teacher_daily_permission_patterns_hf114_internal(date,date,uuid) FROM PUBLIC, anon, authenticated, service_role;
CREATE OR REPLACE FUNCTION public.ejadwal_permission_pattern_statistics_v2(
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
    CROSS JOIN LATERAL public.ejadwal_teacher_daily_permission_patterns_hf114_internal(
      p_date_start + chunk.n * 31, least(p_date_end, p_date_start + chunk.n * 31 + 30), p_teacher_id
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
REVOKE ALL ON FUNCTION public.ejadwal_permission_pattern_statistics_v2(date,date,uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.ejadwal_permission_pattern_statistics_v2(date,date,uuid) TO authenticated;
COMMIT;
