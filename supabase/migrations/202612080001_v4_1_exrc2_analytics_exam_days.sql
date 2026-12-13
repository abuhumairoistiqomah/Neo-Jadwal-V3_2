-- EX-RC.2: day-only exam leave; preserve regular JP and category precedence.
BEGIN;
CREATE OR REPLACE FUNCTION public.ejadwal_leave_category_summary_v320(
  p_date_start date,p_date_end date,p_teacher_id uuid DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE v_result jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT coalesce(public.current_user_is_staff(),false) THEN RAISE EXCEPTION 'STAFF_REQUIRED'; END IF;
  IF p_date_start IS NULL OR p_date_end IS NULL OR p_date_end<p_date_start
     OR p_date_end-p_date_start>180 OR p_date_end>(now() AT TIME ZONE 'Asia/Jakarta')::date THEN
    RAISE EXCEPTION 'INVALID_ANALYTICS_RANGE';
  END IF;
  WITH raw AS (
    SELECT lr.teacher_id,lp.schedule_date AS date,lp.period,
      lp.period_type::text AS period_type,lr.absence_category AS category,1 AS priority
    FROM public.leave_requests lr JOIN public.leave_request_periods lp ON lp.leave_request_id=lr.id
    WHERE lr.status='APPROVED' AND lr.deleted_at IS NULL
      AND lp.schedule_date BETWEEN p_date_start AND p_date_end
      AND (p_teacher_id IS NULL OR lr.teacher_id=p_teacher_id)
    UNION ALL
    SELECT coalesce(cs.absent_teacher_id,sc.teacher_id),cs.schedule_date,cs.period,'TEACHING'::text,'SCHOOL_DUTY'::text,2
    FROM public.coverage_slots cs JOIN public.substitute_constraints sc ON sc.id=cs.official_duty_constraint_id
    WHERE cs.source='OFFICIAL_DUTY' AND cs.deleted_at IS NULL AND cs.status<>'CANCELLED'
      AND sc.is_active AND sc.deleted_at IS NULL AND coalesce(cs.absent_teacher_id,sc.teacher_id) IS NOT NULL
      AND cs.schedule_date BETWEEN p_date_start AND p_date_end
      AND (p_teacher_id IS NULL OR cs.absent_teacher_id=p_teacher_id)
    UNION ALL
    SELECT coalesce(cs.absent_teacher_id,nm.teacher_id),cs.schedule_date,cs.period,
      'TEACHING'::text,coalesce(cs.absence_category,'UNCLASSIFIED')::text,3
    FROM public.coverage_slots cs
    -- Older GDrive imports sometimes have only a teacher-name snapshot.
    -- Resolve a *unique* exact normalized name; ambiguous names stay unattributed.
    LEFT JOIN LATERAL (
      SELECT (array_agg(t.id))[1] AS teacher_id
      FROM public.teachers t
      WHERE lower(regexp_replace(trim(t.full_name),'\s+',' ','g')) =
            lower(regexp_replace(trim(cs.absent_teacher_name_snapshot),'\s+',' ','g'))
      HAVING count(*)=1
    ) nm ON cs.absent_teacher_id IS NULL
    WHERE cs.source IN ('LEGACY_IMPORT','ADMIN_MANUAL') AND cs.deleted_at IS NULL
      AND cs.status <> 'CANCELLED' AND coalesce(cs.absent_teacher_id,nm.teacher_id) IS NOT NULL
      AND cs.schedule_date BETWEEN p_date_start AND p_date_end
      AND (p_teacher_id IS NULL OR cs.absent_teacher_id=p_teacher_id)
  ), unique_units AS (
    SELECT DISTINCT ON (teacher_id,date,period) teacher_id,date,period,period_type,category
    FROM raw
    WHERE teacher_id IS NOT NULL
      AND EXISTS (
        SELECT 1 FROM public.teachers t
        WHERE t.id=raw.teacher_id
          AND lower(regexp_replace(trim(t.full_name),'\s+',' ','g')) <> 'guru belum ditentukan'
      )
    ORDER BY teacher_id,date,period,priority
  ), activity_units AS (
    SELECT teacher_id,date,period,period_type,category FROM unique_units
    UNION ALL
    SELECT l.teacher_id,l.exam_date,NULL::integer,'EXAM_DAY'::text,l.category
    FROM public.ejadwal_exam_leave_requests l
    JOIN public.ejadwal_exam_events e ON e.id=l.event_id
    JOIN public.teachers t ON t.id=l.teacher_id
    WHERE l.status='APPROVED' AND l.deleted_at IS NULL
      AND e.deleted_at IS NULL AND e.status IN ('PUBLISHED','FINALIZED')
      AND l.exam_date BETWEEN p_date_start AND p_date_end
      AND lower(regexp_replace(trim(t.full_name),'\s+',' ','g')) <> 'guru belum ditentukan' 
      AND (p_teacher_id IS NULL OR l.teacher_id=p_teacher_id)
  ), grouped AS (
    SELECT category,COUNT(period)::int AS jp_total,
      COUNT(*) FILTER(WHERE period>0 AND period_type='TEACHING')::int AS jp_teaching,
      COUNT(*) FILTER(WHERE period=0 OR period_type='FREE')::int AS jp_other,
      COUNT(DISTINCT date)::int AS days,COUNT(DISTINCT teacher_id)::int AS teachers
    FROM activity_units GROUP BY category
  )
  SELECT coalesce(jsonb_agg(jsonb_build_object('category',category,'total_jp',jp_total,
    'teaching_jp',jp_teaching,'other_jp',jp_other,'days',days,'teachers',teachers)
    ORDER BY category),'[]'::jsonb) INTO v_result FROM grouped;
  RETURN v_result;
END; $$;
REVOKE ALL ON FUNCTION public.ejadwal_leave_category_summary_v320(date,date,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.ejadwal_leave_category_summary_v320(date,date,uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.ejadwal_leave_category_teacher_activity_v320(
  p_date_start date,p_date_end date
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE v_result jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT coalesce(public.current_user_is_staff(),false) THEN RAISE EXCEPTION 'STAFF_REQUIRED'; END IF;
  IF p_date_start IS NULL OR p_date_end IS NULL OR p_date_end<p_date_start
    OR p_date_end-p_date_start>180 OR p_date_end>(now() AT TIME ZONE 'Asia/Jakarta')::date THEN
    RAISE EXCEPTION 'INVALID_ANALYTICS_RANGE';
  END IF;
  WITH raw AS (
    SELECT lr.teacher_id,lp.schedule_date AS date,lp.period,
      lp.period_type::text AS period_type,lr.absence_category AS category,1 AS priority
    FROM public.leave_requests lr JOIN public.leave_request_periods lp ON lp.leave_request_id=lr.id
    WHERE lr.status='APPROVED' AND lr.deleted_at IS NULL
      AND lp.schedule_date BETWEEN p_date_start AND p_date_end
    UNION ALL
    SELECT coalesce(cs.absent_teacher_id,sc.teacher_id),cs.schedule_date,cs.period,'TEACHING'::text,'SCHOOL_DUTY'::text,2
    FROM public.coverage_slots cs JOIN public.substitute_constraints sc ON sc.id=cs.official_duty_constraint_id
    WHERE cs.source='OFFICIAL_DUTY' AND cs.deleted_at IS NULL AND cs.status<>'CANCELLED'
      AND sc.is_active AND sc.deleted_at IS NULL AND coalesce(cs.absent_teacher_id,sc.teacher_id) IS NOT NULL
      AND cs.schedule_date BETWEEN p_date_start AND p_date_end
    UNION ALL
    SELECT coalesce(cs.absent_teacher_id,nm.teacher_id),cs.schedule_date,cs.period,
      'TEACHING'::text,coalesce(cs.absence_category,'UNCLASSIFIED')::text,3
    FROM public.coverage_slots cs
    -- Older GDrive imports sometimes have only a teacher-name snapshot.
    -- Resolve a *unique* exact normalized name; ambiguous names stay unattributed.
    LEFT JOIN LATERAL (
      SELECT (array_agg(t.id))[1] AS teacher_id
      FROM public.teachers t
      WHERE lower(regexp_replace(trim(t.full_name),'\s+',' ','g')) =
            lower(regexp_replace(trim(cs.absent_teacher_name_snapshot),'\s+',' ','g'))
      HAVING count(*)=1
    ) nm ON cs.absent_teacher_id IS NULL
    WHERE cs.source IN ('LEGACY_IMPORT','ADMIN_MANUAL') AND cs.deleted_at IS NULL
      AND cs.status <> 'CANCELLED' AND coalesce(cs.absent_teacher_id,nm.teacher_id) IS NOT NULL
      AND cs.schedule_date BETWEEN p_date_start AND p_date_end
  ), unique_units AS (
    SELECT DISTINCT ON (teacher_id,date,period) teacher_id,date,period,period_type,category
    FROM raw
    WHERE teacher_id IS NOT NULL
      AND EXISTS (
        SELECT 1 FROM public.teachers t
        WHERE t.id=raw.teacher_id
          AND lower(regexp_replace(trim(t.full_name),'\s+',' ','g')) <> 'guru belum ditentukan'
      )
    ORDER BY teacher_id,date,period,priority
  ), activity_units AS (
    SELECT teacher_id,date,period,period_type,category FROM unique_units
    UNION ALL
    SELECT l.teacher_id,l.exam_date,NULL::integer,'EXAM_DAY'::text,l.category
    FROM public.ejadwal_exam_leave_requests l
    JOIN public.ejadwal_exam_events e ON e.id=l.event_id
    JOIN public.teachers t ON t.id=l.teacher_id
    WHERE l.status='APPROVED' AND l.deleted_at IS NULL
      AND e.deleted_at IS NULL AND e.status IN ('PUBLISHED','FINALIZED')
      AND l.exam_date BETWEEN p_date_start AND p_date_end
      AND lower(regexp_replace(trim(t.full_name),'\s+',' ','g')) <> 'guru belum ditentukan' 
  ), grouped AS (
    SELECT teacher_id,
      CASE WHEN GROUPING(category)=1 THEN 'ALL'::text ELSE category END AS category,
      COUNT(*) FILTER (WHERE period BETWEEN 1 AND 6 AND period_type='TEACHING')::int AS teaching_jp,
      COUNT(*) FILTER (WHERE period=0 OR period_type='FREE')::int AS other_jp,
      COUNT(DISTINCT date)::int AS days
    FROM activity_units
    GROUP BY GROUPING SETS ((teacher_id,category),(teacher_id))
  ), non_duty_days AS (
    SELECT teacher_id,COUNT(DISTINCT date)::int AS days
    FROM activity_units WHERE category IN ('PERSONAL','UNCLASSIFIED') GROUP BY teacher_id
  )
  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'teacher_id',g.teacher_id,'category',g.category,
    'teaching_jp',g.teaching_jp,'other_jp',g.other_jp,'days',g.days,
    'non_school_duty_days',coalesce(n.days,0))
    ORDER BY g.teacher_id,g.category),'[]'::jsonb) INTO v_result
  FROM grouped g LEFT JOIN non_duty_days n ON n.teacher_id=g.teacher_id;
  RETURN v_result;
END; $$;
REVOKE ALL ON FUNCTION public.ejadwal_leave_category_teacher_activity_v320(date,date) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.ejadwal_leave_category_teacher_activity_v320(date,date) TO authenticated;
-- Add-only guard under the same event lock as the existing maintenance RPC.
CREATE OR REPLACE FUNCTION public.ejadwal_exam_add_supervisor_v1(p_event_id uuid,p_expected_updated_at timestamptz,p_data jsonb)
RETURNS timestamptz LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE e public.ejadwal_exam_events%rowtype; dt date; code text; room text; pos integer; teacher uuid; stamp timestamptz; timing text;
BEGIN
 IF auth.uid() IS NULL OR NOT coalesce(public.current_user_is_staff(),false) THEN RAISE EXCEPTION 'ADMIN/WAKASEK required' USING errcode='42501'; END IF;
 SELECT * INTO e FROM public.ejadwal_exam_events WHERE id=p_event_id FOR UPDATE;
 IF NOT FOUND OR e.deleted_at IS NOT NULL OR e.status<>'PUBLISHED' OR e.updated_at IS DISTINCT FROM p_expected_updated_at THEN RAISE EXCEPTION 'Exam changed or locked; reload first' USING errcode='40001'; END IF;
 dt:=(p_data->>'date')::date; code:=p_data->>'session_code'; room:=p_data->>'room_code'; pos:=(p_data->>'supervisor_no')::int; teacher:=(p_data->>'teacher_id')::uuid;
 IF dt IS NULL OR dt NOT BETWEEN e.date_start AND e.date_end OR code IS NULL OR code='HR' OR room IS NULL OR pos IS NULL OR pos NOT IN (1,2) OR teacher IS NULL OR (p_data->'reviewed') IS DISTINCT FROM 'true'::jsonb THEN RAISE EXCEPTION 'Invalid additional supervisor'; END IF;
 IF EXISTS(SELECT 1 FROM public.ejadwal_exam_slots s WHERE (s.event_id,s.exam_date,s.session_code,s.room_code,s.supervisor_no)=(e.id,dt,code,room,pos) AND s.deleted_at IS NULL) THEN RAISE EXCEPTION 'Supervisor position already exists; use editor or Badal'; END IF;
 IF EXISTS(SELECT 1 FROM public.ejadwal_exam_badal b WHERE (b.event_id,b.exam_date,b.session_code,b.room_code,b.supervisor_no)=(e.id,dt,code,room,pos) AND b.deleted_at IS NULL) THEN RAISE EXCEPTION 'Active Badal; archive or edit Badal first'; END IF;
 stamp:=public.ejadwal_exam_maintain_v1(e.id,e.updated_at,'SLOT_SAVE',p_data);
 -- For a newly created room the actual pupil group can only be resolved after its subjects exist.
 timing:=public.ejadwal_exam_room_timing_code_v1(e.id,dt,code,room);
 IF public.ejadwal_exam_regular_full_day_v1(teacher,dt) OR EXISTS(SELECT 1 FROM public.ejadwal_exam_leave_requests l WHERE l.event_id=e.id AND l.exam_date=dt AND l.teacher_id=teacher AND l.deleted_at IS NULL AND l.status IN ('PENDING','APPROVED') AND public.ejadwal_exam_codes_overlap_v1(e.id,dt,array[timing],l.session_codes)) THEN RAISE EXCEPTION 'Teacher inactive or unavailable'; END IF;
 RETURN stamp;
END $$;
REVOKE ALL ON FUNCTION public.ejadwal_exam_add_supervisor_v1(uuid,timestamptz,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.ejadwal_exam_add_supervisor_v1(uuid,timestamptz,jsonb) TO authenticated;
COMMIT;
