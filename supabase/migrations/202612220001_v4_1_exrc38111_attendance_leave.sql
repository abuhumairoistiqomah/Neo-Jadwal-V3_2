-- EX-RC.3.8.11.1: attendance leave independent of KBM. Requires 202612160001.
BEGIN;
ALTER TABLE public.leave_requests
 ADD COLUMN attendance_only boolean NOT NULL DEFAULT false,
 ADD COLUMN attendance_start time without time zone,
 ADD COLUMN attendance_end time without time zone,
 ADD CONSTRAINT leave_requests_attendance_scope_ck CHECK (
   (NOT attendance_only AND attendance_start IS NULL AND attendance_end IS NULL)
   OR (attendance_only AND date_start=date_end AND (
     (request_type='FULL_DAY' AND attendance_start IS NULL AND attendance_end IS NULL)
     OR (request_type='PARTIAL' AND attendance_start IS NOT NULL AND attendance_end IS NOT NULL
       AND attendance_start < attendance_end AND attendance_end < time '24:00'
       AND extract(second from attendance_start)=0 AND extract(second from attendance_end)=0)
   ))
 );
-- Existing JP-based RPC remains unchanged. This dedicated RPC never writes
-- leave_request_periods, leave_request_slots or leave_request_tasks.
CREATE FUNCTION public.ejadwal_submit_attendance_leave_v1(
 p_teacher_name text,p_schedule_date date,p_request_type text,p_reason text,p_detail text,
 p_slots jsonb,p_periods jsonb,p_tasks jsonb,p_absence_category text,p_health_kind text,
 p_answers jsonb,p_staff boolean,p_approve_now boolean,p_authorization_note text,p_bypass boolean,
 p_attendance_start text,p_attendance_end text
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE tid uuid; rid uuid; code text; a time; b time; note text; result_status text := 'SUBMITTED';
BEGIN
 PERFORM public.ejadwal_health_validate_submission(p_health_kind,p_detail,p_answers,p_bypass);
 IF p_staff IS NULL OR p_approve_now IS NULL THEN RAISE EXCEPTION 'INVALID_SUBMISSION_MODE'; END IF;
 IF p_staff THEN PERFORM public.ejadwal_health_staff_guard();
 ELSIF p_approve_now OR p_bypass THEN RAISE EXCEPTION 'STAFF_REQUIRED' USING ERRCODE='42501'; END IF;
 note:=CASE WHEN p_bypass THEN 'Bypass Manajemen' ELSE nullif(btrim(p_authorization_note),'') END;
 IF (p_approve_now OR p_bypass) AND note IS NULL THEN RAISE EXCEPTION 'ORAL_AUTHORIZATION_NOTE_REQUIRED'; END IF;
 IF p_schedule_date IS NULL OR NOT isfinite(p_schedule_date)
   OR p_request_type IS NULL OR p_request_type NOT IN ('FULL_DAY','PARTIAL')
   OR p_absence_category IS NULL OR p_absence_category NOT IN ('PERSONAL','SCHOOL_DUTY')
   OR nullif(btrim(p_reason),'') IS NULL THEN RAISE EXCEPTION 'INVALID_LEAVE_DATA'; END IF;
 IF p_slots IS DISTINCT FROM '[]'::jsonb OR p_periods IS DISTINCT FROM '[]'::jsonb
   OR p_tasks IS DISTINCT FROM '[]'::jsonb THEN RAISE EXCEPTION 'ATTENDANCE_LEAVE_NO_JP_OR_TASKS'; END IF;
 IF p_request_type='FULL_DAY' THEN
   IF p_attendance_start IS NOT NULL OR p_attendance_end IS NOT NULL THEN RAISE EXCEPTION 'FULL_DAY_NO_TIME_RANGE'; END IF;
 ELSE
   IF p_attendance_start IS NULL OR p_attendance_end IS NULL
     OR p_attendance_start !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
     OR p_attendance_end !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' THEN RAISE EXCEPTION 'ATTENDANCE_TIME_REQUIRED'; END IF;
   a:=p_attendance_start::time; b:=p_attendance_end::time;
   IF a>=b THEN RAISE EXCEPTION 'ATTENDANCE_TIME_ORDER'; END IF;
 END IF;
 SELECT t.id INTO tid FROM public.teachers t WHERE t.is_active
   AND (lower(btrim(t.full_name))=lower(btrim(p_teacher_name)) OR lower(btrim(coalesce(t.legacy_name,'')))=lower(btrim(p_teacher_name)))
   ORDER BY CASE WHEN lower(btrim(t.full_name))=lower(btrim(p_teacher_name)) THEN 0 ELSE 1 END,t.id LIMIT 1;
 IF tid IS NULL THEN RAISE EXCEPTION 'TEACHER_NOT_FOUND'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(tid::text||':'||p_schedule_date::text,0));
 IF EXISTS(SELECT 1 FROM public.leave_requests r WHERE r.teacher_id=tid AND r.deleted_at IS NULL
   AND p_schedule_date BETWEEN r.date_start AND r.date_end AND r.status IN ('SUBMITTED','APPROVED')) THEN
   RAISE EXCEPTION 'DUPLICATE_ACTIVE_LEAVE_REQUEST';
 END IF;
 -- Never let an empty client payload silently bypass an active schedule.
 -- JP0 virtual duty is not a real school session on a zero-JP day.
 IF EXISTS(SELECT 1 FROM generate_series(0,6) g(p) WHERE public.ejadwal_school_period_active(p_schedule_date,g.p::smallint))
   OR EXISTS(SELECT 1 FROM generate_series(1,6) g(p) WHERE public.ejadwal_teacher_has_active_teaching_at_period(tid,p_schedule_date,g.p::smallint)) THEN
   RAISE EXCEPTION 'ATTENDANCE_LEAVE_HAS_ACTIVE_JP';
 END IF;
 LOOP
   code:='IZN-'||to_char(p_schedule_date,'YYYYMMDD')||'-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,6));
   EXIT WHEN NOT EXISTS(SELECT 1 FROM public.leave_requests r WHERE r.request_code=code);
 END LOOP;
 INSERT INTO public.leave_requests(teacher_id,date_start,date_end,reason,detail,status,submitted_by,request_code,request_type,source,
   absence_category,evidence_required,attendance_only,attendance_start,attendance_end)
 VALUES(tid,p_schedule_date,p_schedule_date,btrim(p_reason),NULL,'SUBMITTED',CASE WHEN p_staff THEN auth.uid() END,code,p_request_type,'PUBLIC_FORM',
   p_absence_category,false,true,a,b) RETURNING id INTO rid;
 PERFORM public.ejadwal_health_create(rid,NULL,p_health_kind,p_detail,p_answers,p_bypass);
 INSERT INTO public.audit_logs(actor_user_id,action,entity_type,entity_id,before_data,after_data,request_id)
 VALUES(auth.uid(),'ATTENDANCE_LEAVE_SUBMITTED','leave_request',rid::text,NULL,
   jsonb_build_object('status','SUBMITTED','request_type',p_request_type,'attendance_start',a,'attendance_end',b,'staff',p_staff,'evidence_required',false),gen_random_uuid());
 IF p_staff AND (p_approve_now OR p_bypass) THEN
   PERFORM public.ejadwal_decide_leave_request(rid,'APPROVE',note);
   result_status:='APPROVED';
 END IF;
 RETURN jsonb_build_object('request_id',rid,'request_code',code,'status',result_status,'period_count',0,
   'slot_count',0,'teaching_slot_count',0,'free_period_count',0,'task_count',0,'converted_free_periods','[]'::jsonb);
END $$;
REVOKE ALL ON FUNCTION public.ejadwal_submit_attendance_leave_v1(text,date,text,text,text,jsonb,jsonb,jsonb,text,text,jsonb,boolean,boolean,text,boolean,text,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.ejadwal_submit_attendance_leave_v1(text,date,text,text,text,jsonb,jsonb,jsonb,text,text,jsonb,boolean,boolean,text,boolean,text,text) TO anon,authenticated;

-- Preserve separation: older admin JP correction must not add a JP to a no-JP request.
CREATE FUNCTION public.ejadwal_guard_attendance_leave_children_v1() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
BEGIN
 IF EXISTS(SELECT 1 FROM public.leave_requests r WHERE r.id=NEW.leave_request_id AND r.attendance_only) THEN
   RAISE EXCEPTION 'ATTENDANCE_LEAVE_NO_JP_OR_TASKS';
 END IF;
 RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public.ejadwal_guard_attendance_leave_children_v1() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER attendance_leave_period_guard BEFORE INSERT OR UPDATE OF leave_request_id ON public.leave_request_periods FOR EACH ROW EXECUTE FUNCTION public.ejadwal_guard_attendance_leave_children_v1();
CREATE TRIGGER attendance_leave_slot_guard BEFORE INSERT OR UPDATE OF leave_request_id ON public.leave_request_slots FOR EACH ROW EXECUTE FUNCTION public.ejadwal_guard_attendance_leave_children_v1();
CREATE TRIGGER attendance_leave_task_guard BEFORE INSERT OR UPDATE OF leave_request_id ON public.leave_request_tasks FOR EACH ROW EXECUTE FUNCTION public.ejadwal_guard_attendance_leave_children_v1();

-- A new active teaching assignment between submission and approval needs review,
-- just like the existing approval path. Never silently make or omit real Badal.
CREATE FUNCTION public.ejadwal_guard_attendance_leave_approval_v1() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
BEGIN
 IF NEW.attendance_only AND NEW.status='APPROVED' AND OLD.status IS DISTINCT FROM 'APPROVED' AND
 EXISTS(SELECT 1 FROM generate_series(0,6) g(p)
   WHERE (g.p>0 OR public.ejadwal_school_period_active(NEW.date_start,0::smallint))
     AND public.ejadwal_teacher_has_active_teaching_at_period(NEW.teacher_id,NEW.date_start,g.p::smallint)) THEN
   RAISE EXCEPTION 'ATTENDANCE_LEAVE_HAS_ACTIVE_JP';
 END IF;
 RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public.ejadwal_guard_attendance_leave_approval_v1() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER attendance_leave_approval_guard BEFORE UPDATE OF status ON public.leave_requests FOR EACH ROW EXECUTE FUNCTION public.ejadwal_guard_attendance_leave_approval_v1();

-- Analytics: null is a day-level unit, NOT JP0. Existing COUNT(period) and
-- filtered JP metrics remain intact; date/teacher distinct counts include it.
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
    SELECT r.teacher_id,r.date_start,NULL::integer,'ATTENDANCE_DAY'::text,r.absence_category
    FROM public.leave_requests r JOIN public.teachers t ON t.id=r.teacher_id
    WHERE r.attendance_only AND r.status='APPROVED' AND r.deleted_at IS NULL
      AND r.date_start BETWEEN p_date_start AND p_date_end
      AND lower(regexp_replace(trim(t.full_name),'\s+',' ','g')) <> 'guru belum ditentukan'
      AND (p_teacher_id IS NULL OR r.teacher_id=p_teacher_id)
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
    SELECT r.teacher_id,r.date_start,NULL::integer,'ATTENDANCE_DAY'::text,r.absence_category
    FROM public.leave_requests r JOIN public.teachers t ON t.id=r.teacher_id
    WHERE r.attendance_only AND r.status='APPROVED' AND r.deleted_at IS NULL
      AND r.date_start BETWEEN p_date_start AND p_date_end
      AND lower(regexp_replace(trim(t.full_name),'\s+',' ','g')) <> 'guru belum ditentukan'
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
CREATE OR REPLACE FUNCTION public.ejadwal_management_leave_days_v320(
  p_date_start date, p_date_end date
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE v_result jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public.current_user_is_staff() THEN
    RAISE EXCEPTION 'STAFF_REQUIRED';
  END IF;
  IF p_date_start IS NULL OR p_date_end IS NULL OR p_date_end < p_date_start
    OR p_date_end - p_date_start > 1461
    OR p_date_end > (now() AT TIME ZONE 'Asia/Jakarta')::date THEN
    RAISE EXCEPTION 'INVALID_ANALYTICS_RANGE';
  END IF;

  WITH raw AS (
    SELECT lr.teacher_id, lp.schedule_date AS day, lp.period,
      coalesce(lr.absence_category,'UNCLASSIFIED')::text AS category, 1 AS priority
    FROM public.leave_requests lr
    JOIN public.leave_request_periods lp ON lp.leave_request_id = lr.id
    WHERE lr.status = 'APPROVED' AND lr.deleted_at IS NULL
      AND lp.schedule_date BETWEEN p_date_start AND p_date_end

    UNION ALL
    SELECT lr.teacher_id,lr.date_start,NULL::integer,coalesce(lr.absence_category,'UNCLASSIFIED')::text,1
    FROM public.leave_requests lr
    WHERE lr.attendance_only AND lr.status='APPROVED' AND lr.deleted_at IS NULL
      AND lr.date_start BETWEEN p_date_start AND p_date_end

    UNION ALL

    SELECT coalesce(cs.absent_teacher_id, sc.teacher_id), cs.schedule_date, cs.period,
      'SCHOOL_DUTY'::text, 2
    FROM public.coverage_slots cs
    JOIN public.substitute_constraints sc ON sc.id = cs.official_duty_constraint_id
    WHERE cs.source = 'OFFICIAL_DUTY' AND cs.deleted_at IS NULL
      AND cs.status <> 'CANCELLED' AND sc.is_active AND sc.deleted_at IS NULL
      AND coalesce(cs.absent_teacher_id,sc.teacher_id) IS NOT NULL
      AND cs.schedule_date BETWEEN p_date_start AND p_date_end

    UNION ALL

    SELECT coalesce(cs.absent_teacher_id, nm.teacher_id), cs.schedule_date, cs.period,
      coalesce(cs.absence_category,'UNCLASSIFIED')::text, 3
    FROM public.coverage_slots cs
    LEFT JOIN LATERAL (
      SELECT (array_agg(t.id))[1] AS teacher_id
      FROM public.teachers t
      WHERE lower(regexp_replace(trim(t.full_name),'\s+',' ','g')) =
            lower(regexp_replace(trim(cs.absent_teacher_name_snapshot),'\s+',' ','g'))
      HAVING count(*)=1
    ) nm ON cs.absent_teacher_id IS NULL
    WHERE cs.source IN ('LEGACY_IMPORT','ADMIN_MANUAL')
      AND cs.deleted_at IS NULL AND cs.status <> 'CANCELLED'
      AND coalesce(cs.absent_teacher_id,nm.teacher_id) IS NOT NULL
      AND cs.schedule_date BETWEEN p_date_start AND p_date_end
  ), per_jp AS (
    SELECT DISTINCT ON (teacher_id, day, period)
      teacher_id, day, period, category
    FROM raw
    WHERE teacher_id IS NOT NULL AND (period IS NULL OR period BETWEEN 0 AND 6)
    ORDER BY teacher_id, day, period, priority, category
  ), teacher_day_category AS (
    SELECT DISTINCT p.teacher_id, t.full_name AS teacher_name, p.day, p.category
    FROM per_jp p
    JOIN public.teachers t ON t.id = p.teacher_id
    WHERE lower(regexp_replace(trim(t.full_name),'\s+',' ','g')) <> 'guru belum ditentukan'
  )
  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'teacher_id',teacher_id,'teacher_name',teacher_name,'date',day,'category',category)
    ORDER BY day,teacher_id,category),'[]'::jsonb) INTO v_result
  FROM teacher_day_category;

  RETURN v_result;
END; $$;

REVOKE ALL ON FUNCTION public.ejadwal_management_leave_days_v320(date,date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.ejadwal_management_leave_days_v320(date,date) TO authenticated;
CREATE OR REPLACE FUNCTION public.ejadwal_teacher_leave_profile_v320(
  p_teacher_id uuid,p_date_start date,p_date_end date
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE v_base jsonb; v_units jsonb; v_duties jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public.current_user_is_staff() THEN RAISE EXCEPTION 'STAFF_REQUIRED'; END IF;
  v_base := public.ejadwal_teacher_leave_profile_v2(p_teacher_id,p_date_start,p_date_end);
  SELECT coalesce(jsonb_agg(u.value || jsonb_build_object('absence_category',
    CASE WHEN u.value->>'source'='APPROVED' THEN coalesce((
      SELECT lr.absence_category FROM public.leave_request_periods lp
      JOIN public.leave_requests lr ON lr.id=lp.leave_request_id
      WHERE lr.teacher_id=p_teacher_id AND lr.status='APPROVED' AND lr.deleted_at IS NULL
        AND lp.schedule_date=(u.value->>'date')::date
        AND lp.period=(u.value->>'period')::integer
      ORDER BY lr.decided_at DESC NULLS LAST,lr.created_at DESC LIMIT 1), 'UNCLASSIFIED')
    ELSE coalesce((
      SELECT cs.absence_category
      FROM public.coverage_slots cs
      WHERE (cs.absent_teacher_id=p_teacher_id OR (
          cs.absent_teacher_id IS NULL AND EXISTS (
            SELECT 1 FROM public.teachers t WHERE t.id=p_teacher_id
              AND lower(regexp_replace(trim(t.full_name),'\s+',' ','g')) =
                  lower(regexp_replace(trim(cs.absent_teacher_name_snapshot),'\s+',' ','g'))
              AND (SELECT count(*) FROM public.teachers exact_names
                  WHERE lower(regexp_replace(trim(exact_names.full_name),'\s+',' ','g')) =
                        lower(regexp_replace(trim(cs.absent_teacher_name_snapshot),'\s+',' ','g'))) = 1
          )))
        AND cs.schedule_date=(u.value->>'date')::date
        AND cs.period=(u.value->>'period')::integer
        AND cs.source IN ('LEGACY_IMPORT','ADMIN_MANUAL')
        AND cs.deleted_at IS NULL AND cs.status <> 'CANCELLED'
      ORDER BY CASE WHEN cs.absence_category='UNCLASSIFIED' THEN 1 ELSE 0 END,
        cs.updated_at DESC NULLS LAST LIMIT 1), 'UNCLASSIFIED') END
  ) ORDER BY u.value->>'date',(u.value->>'period')::integer),'[]'::jsonb)
  INTO v_units FROM jsonb_array_elements(coalesce(v_base->'units','[]'::jsonb)) u(value)
  WHERE u.value->>'source' <> 'APPROVED' OR EXISTS (
    SELECT 1 FROM public.leave_request_periods lp
    JOIN public.leave_requests lr ON lr.id=lp.leave_request_id
    WHERE lr.teacher_id=p_teacher_id AND lr.status='APPROVED' AND lr.deleted_at IS NULL
      AND lp.schedule_date=(u.value->>'date')::date
      AND lp.period=(u.value->>'period')::integer
  );
  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'date',d.schedule_date,'period',d.period,'period_type','TEACHING',
    'reason',d.reason,'source','OFFICIAL_DUTY','request_type','UNKNOWN',
    'absence_category','SCHOOL_DUTY') ORDER BY d.schedule_date,d.period),'[]'::jsonb)
  INTO v_duties FROM (
    SELECT DISTINCT ON (cs.schedule_date,cs.period)
      cs.schedule_date,cs.period,coalesce(nullif(trim(cs.reason_snapshot),''),sc.reason,'Tugas Sekolah') AS reason
    FROM public.coverage_slots cs
    JOIN public.substitute_constraints sc ON sc.id=cs.official_duty_constraint_id
    WHERE cs.source='OFFICIAL_DUTY' AND cs.absent_teacher_id=p_teacher_id
      AND cs.schedule_date BETWEEN p_date_start AND p_date_end AND cs.period BETWEEN 0 AND 6
      AND cs.deleted_at IS NULL AND cs.status <> 'CANCELLED'
      AND sc.deleted_at IS NULL AND sc.is_active
      AND NOT EXISTS(SELECT 1 FROM jsonb_array_elements(v_units) u
        WHERE u.value->>'date'=cs.schedule_date::text AND (u.value->>'period')::int=cs.period)
    ORDER BY cs.schedule_date,cs.period,cs.updated_at DESC
  ) d;
  RETURN jsonb_set(v_base,'{units}',v_units || v_duties,true) || jsonb_build_object('attendance_days',(
    SELECT coalesce(jsonb_agg(jsonb_build_object('date',r.date_start,'reason',r.reason,'request_type',r.request_type,
      'absence_category',r.absence_category,'start_time',r.attendance_start,'end_time',r.attendance_end) ORDER BY r.date_start),'[]'::jsonb)
    FROM public.leave_requests r WHERE r.attendance_only AND r.status='APPROVED' AND r.deleted_at IS NULL
      AND r.teacher_id=p_teacher_id AND r.date_start BETWEEN p_date_start AND p_date_end
  ));
END; $$;
REVOKE ALL ON FUNCTION public.ejadwal_teacher_leave_profile_v320(uuid,date,date) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.ejadwal_teacher_leave_profile_v320(uuid,date,date) TO authenticated;

CREATE OR REPLACE FUNCTION public.ejadwal_daily_leave_v1() RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public,pg_temp AS $$
 SELECT coalesce(jsonb_agg(to_jsonb(q) ORDER BY q.teacher_name,q.scope),'[]'::jsonb) FROM (
 SELECT t.full_name AS teacher_name,CASE WHEN h.kind='SICK' THEN 'Sakit' ELSE r.reason END AS reason,
 CASE WHEN r.attendance_only THEN CASE WHEN r.request_type='FULL_DAY' THEN 'Sehari penuh · tanpa JP'
 ELSE to_char(r.attendance_start,'HH24:MI')||'–'||to_char(r.attendance_end,'HH24:MI')||' WIB · tanpa JP' END
 WHEN r.request_type='FULL_DAY' THEN 'Sehari penuh' ELSE coalesce((SELECT 'JP '||string_agg(p.period::text,', ' ORDER BY p.period) FROM public.leave_request_periods p WHERE p.leave_request_id=r.id AND p.schedule_date=(now() AT TIME ZONE 'Asia/Jakarta')::date),'Sebagian JP') END AS scope
 FROM public.leave_requests r JOIN public.teachers t ON t.id=r.teacher_id LEFT JOIN public.ejadwal_health_assessments h ON h.regular_id=r.id AND h.teacher_id=r.teacher_id AND h.leave_date=r.date_start WHERE r.status='APPROVED' AND r.deleted_at IS NULL AND (now() AT TIME ZONE 'Asia/Jakarta')::date BETWEEN r.date_start AND r.date_end
 UNION ALL
 SELECT t.full_name,CASE WHEN h.kind='SICK' THEN 'Sakit' ELSE r.reason END,'Sesi '||array_to_string(r.session_codes,', ') FROM public.ejadwal_exam_leave_requests r JOIN public.teachers t ON t.id=r.teacher_id LEFT JOIN public.ejadwal_health_assessments h ON h.exam_id=r.id AND h.teacher_id=r.teacher_id AND h.leave_date=r.exam_date WHERE r.status='APPROVED' AND r.deleted_at IS NULL AND r.exam_date=(now() AT TIME ZONE 'Asia/Jakarta')::date
 ) q;
$$;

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
    UNION
    SELECT r.teacher_id,r.date_start FROM public.leave_requests r
    WHERE r.attendance_only AND r.status='APPROVED' AND r.deleted_at IS NULL
      AND r.date_start BETWEEN p_date_start AND p_date_end
      AND (p_teacher_id IS NULL OR r.teacher_id=p_teacher_id)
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

CREATE OR REPLACE FUNCTION public.ejadwal_teacher_effective_activity_v318(
  p_date_start date,
  p_date_end date
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $fn$
DECLARE
  v_result jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public.current_user_is_staff() THEN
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
  ),
  substitute_teaching AS (
    SELECT DISTINCT cs.substitute_teacher_id AS teacher_id,cs.schedule_date,cs.period
    FROM public.coverage_slots cs
    WHERE cs.schedule_date BETWEEN p_date_start AND p_date_end
      AND cs.period BETWEEN 1 AND 6
      AND cs.status IN ('ASSIGNED','COMPLETED') AND cs.deleted_at IS NULL
      AND cs.substitute_teacher_id IS NOT NULL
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
  ),
  approved_leave AS (
    SELECT DISTINCT lr.teacher_id,lp.schedule_date,lp.period,lp.period_type
    FROM public.leave_request_periods lp
    JOIN public.leave_requests lr ON lr.id=lp.leave_request_id
    WHERE lr.status='APPROVED' AND lr.deleted_at IS NULL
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
    UNION
    SELECT r.teacher_id,r.date_start FROM public.leave_requests r
    WHERE r.attendance_only AND r.status='APPROVED' AND r.deleted_at IS NULL
      AND r.date_start BETWEEN p_date_start AND p_date_end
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
      AND p.period BETWEEN sc.period_start AND sc.period_end
  ),
  missed_coverage AS (
    SELECT DISTINCT cs.absent_teacher_id AS teacher_id,cs.schedule_date,cs.period
    FROM public.coverage_slots cs
    WHERE cs.schedule_date BETWEEN p_date_start AND p_date_end
      AND cs.period BETWEEN 1 AND 6 AND cs.deleted_at IS NULL
      AND cs.status <> 'CANCELLED' AND cs.absent_teacher_id IS NOT NULL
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
  teacher_counts AS (
    SELECT t.id AS teacher_id,
      (SELECT count(*)::int FROM teaching_units x WHERE x.teacher_id=t.id) AS effective_teaching_jp,
      (SELECT count(*)::int FROM leave_jp x WHERE x.teacher_id=t.id) AS leave_jp,
      (SELECT count(DISTINCT x.schedule_date)::int FROM teaching_units x WHERE x.teacher_id=t.id) AS effective_teaching_days,
      (SELECT count(DISTINCT x.schedule_date)::int FROM leave_days x WHERE x.teacher_id=t.id) AS leave_days
    FROM public.teachers t
    WHERE t.is_active
      OR EXISTS(SELECT 1 FROM teaching_units x WHERE x.teacher_id=t.id)
      OR EXISTS(SELECT 1 FROM leave_days x WHERE x.teacher_id=t.id)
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

REVOKE ALL ON FUNCTION public.ejadwal_teacher_effective_activity_v318(date,date) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.ejadwal_teacher_effective_activity_v318(date,date) TO authenticated;

CREATE OR REPLACE FUNCTION public.ejadwal_health_reminder_v1(p_teacher_name text,p_date date) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE tid uuid; d date; i int; school_today date:=(now() AT TIME ZONE 'Asia/Jakarta')::date;
BEGIN
 SELECT id INTO tid FROM public.teachers WHERE is_active AND (lower(btrim(full_name))=lower(btrim(p_teacher_name)) OR lower(btrim(coalesce(legacy_name,'')))=lower(btrim(p_teacher_name))) ORDER BY id LIMIT 1;
 IF tid IS NULL OR p_date IS NULL THEN RETURN false; END IF;
 IF NOT coalesce(public.current_user_is_staff(),false) AND (p_date<school_today OR p_date>school_today+7) THEN RETURN false; END IF;
 FOR i IN 1..366 LOOP
  d:=p_date-i;
  IF EXISTS(SELECT 1 FROM public.leave_requests r WHERE r.attendance_only AND r.status='APPROVED' AND r.deleted_at IS NULL AND r.teacher_id=tid AND r.date_start=d)
   OR EXISTS(SELECT 1 FROM generate_series(0,6) p WHERE public.ejadwal_school_period_active(d,p::smallint)) OR EXISTS(SELECT 1 FROM public.ejadwal_exam_sessions s JOIN public.ejadwal_exam_events e ON e.id=s.event_id WHERE s.exam_date=d AND s.deleted_at IS NULL AND e.deleted_at IS NULL AND e.status='PUBLISHED') THEN
   RETURN EXISTS(SELECT 1 FROM public.ejadwal_health_assessments h JOIN public.leave_requests r ON r.id=h.regular_id WHERE h.kind='SICK' AND h.teacher_id=tid AND h.leave_date=d AND r.teacher_id=tid AND r.status='APPROVED' AND r.deleted_at IS NULL AND d BETWEEN r.date_start AND r.date_end)
    OR EXISTS(SELECT 1 FROM public.ejadwal_health_assessments h JOIN public.ejadwal_exam_leave_requests r ON r.id=h.exam_id WHERE h.kind='SICK' AND h.teacher_id=tid AND h.leave_date=d AND r.teacher_id=tid AND r.status='APPROVED' AND r.deleted_at IS NULL AND r.exam_date=d);
  END IF;
 END LOOP; RETURN false;
END $$;

NOTIFY pgrst,'reload schema';
COMMIT;
