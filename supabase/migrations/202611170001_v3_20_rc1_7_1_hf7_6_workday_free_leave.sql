-- E-JADWAL V3.20 RC1.7.1 HF7.6
-- Allow workday leave when school activities replace all regular teaching.
-- No phantom coverage: TEACHING is downgraded to FREE only when the authoritative
-- teacher/date/JP validator confirms there is no active lesson/duty.
-- Existing leave approval, management evidence, category and audit rules remain.
-- Apply after 202611110004_v3_20_rc1_7_1_hf7_4_daily_task_access.sql.
BEGIN;

-- A school workday is not synonymous with having an active KBM master row.
-- Keep the original active-period check, adding the weekday FREE fallback.
-- The fallback does NOT turn an official holiday into a working day.
CREATE OR REPLACE FUNCTION public.ejadwal_school_period_active(
  p_schedule_date date, p_period smallint
) RETURNS boolean
LANGUAGE sql SECURITY DEFINER SET search_path=public,pg_temp AS $fn$
  SELECT CASE
    WHEN p_schedule_date IS NULL OR p_period IS NULL OR p_period NOT BETWEEN 0 AND 6 THEN false
    ELSE (
      EXISTS (
        SELECT 1 FROM public.classes c
        WHERE c.is_active=true
          AND (
            EXISTS (SELECT 1 FROM public.schedule_master sm
              WHERE sm.class_id=c.id AND sm.day_of_week=extract(isodow FROM p_schedule_date)::smallint
                AND sm.period=p_period AND sm.is_active=true AND sm.deleted_at IS NULL)
            OR EXISTS (SELECT 1 FROM public.schedule_incidentals si
              WHERE si.class_id=c.id AND si.schedule_date=p_schedule_date
                AND si.period=p_period AND si.deleted_at IS NULL)
          )
          AND NOT EXISTS (
            SELECT 1 FROM public.academic_events ae
            WHERE ae.status='ACTIVE' AND p_schedule_date BETWEEN ae.date_start AND ae.date_end
              AND (ae.scope='ALL' OR (ae.scope='CLASS' AND ae.class_id=c.id))
              AND ((ae.period_start IS NULL AND ae.period_end IS NULL)
                OR p_period BETWEEN ae.period_start AND ae.period_end)
          )
      )
      OR (
        extract(isodow FROM p_schedule_date)::int BETWEEN 1 AND 5
        AND p_period BETWEEN 0 AND (CASE WHEN extract(isodow FROM p_schedule_date)::int=5 THEN 5 ELSE 6 END)
        AND NOT EXISTS (
          SELECT 1 FROM public.academic_events ae
          WHERE ae.status='ACTIVE' AND ae.scope='ALL'
            AND p_schedule_date BETWEEN ae.date_start AND ae.date_end
            AND concat_ws(' ',ae.event_name,ae.event_type) ~* 'libur|holiday|cuti bersama'
            AND ((ae.period_start IS NULL AND ae.period_end IS NULL)
              OR p_period BETWEEN ae.period_start AND ae.period_end)
        )
      )
    )
  END;
$fn$;
REVOKE ALL ON FUNCTION public.ejadwal_school_period_active(date,smallint) FROM PUBLIC,anon;
COMMENT ON FUNCTION public.ejadwal_school_period_active(date,smallint) IS
  'HF7.6: JP on a nonholiday Mon-Fri school workday remains eligible for attendance leave even if normal KBM is cancelled; actual TEACHING still independently validated.';

-- Keep the existing v2/v3 strict checks unchanged, but normalize the payload
-- *before* those checks. A false-positive teaching JP is recorded as FREE.
-- Actual teaching slots are never converted and still require coverage.
CREATE OR REPLACE FUNCTION public.ejadwal_normalize_leave_workday_v320(
  p_teacher_name text, p_schedule_date date,
  p_slots jsonb, p_periods jsonb, p_tasks jsonb
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $fn$
DECLARE
  v_teacher_id uuid;
  v_period_row jsonb;
  v_period smallint;
  v_type text;
  v_downgraded smallint[] := '{}'::smallint[];
  v_periods jsonb := '[]'::jsonb;
  v_slots jsonb := '[]'::jsonb;
  v_tasks jsonb := '[]'::jsonb;
  v_slot jsonb;
  v_task jsonb;
BEGIN
  IF p_periods IS NULL OR jsonb_typeof(p_periods)<>'array' OR
     p_slots IS NULL OR jsonb_typeof(p_slots)<>'array' OR
     p_tasks IS NULL OR jsonb_typeof(p_tasks)<>'array' THEN
    RAISE EXCEPTION 'LEAVE_PAYLOAD_ARRAY_REQUIRED';
  END IF;
  SELECT t.id INTO v_teacher_id FROM public.teachers t
  WHERE t.is_active=true AND (
    lower(trim(t.full_name))=lower(trim(p_teacher_name))
    OR lower(trim(coalesce(t.legacy_name,'')))=lower(trim(p_teacher_name))
  ) ORDER BY CASE WHEN lower(trim(t.full_name))=lower(trim(p_teacher_name)) THEN 0 ELSE 1 END,t.id
  LIMIT 1;
  IF v_teacher_id IS NULL THEN RAISE EXCEPTION 'TEACHER_NOT_FOUND'; END IF;

  FOR v_period_row IN SELECT value FROM jsonb_array_elements(p_periods)
  LOOP
    -- The canonical v2 RPC still handles malformed periods and duplicates.
    v_period := nullif(trim(coalesce(v_period_row->>'period','')),'')::smallint;
    v_type := upper(trim(coalesce(v_period_row->>'period_type','')));
    IF v_type='TEACHING' AND v_period BETWEEN 0 AND 6
      AND NOT public.ejadwal_teacher_has_active_teaching_at_period(v_teacher_id,p_schedule_date,v_period)
    THEN
      v_downgraded := array_append(v_downgraded,v_period);
      v_periods := v_periods || jsonb_build_array(v_period_row || jsonb_build_object('period_type','FREE'));
    ELSE
      v_periods := v_periods || jsonb_build_array(v_period_row);
    END IF;
  END LOOP;
  FOR v_slot IN SELECT value FROM jsonb_array_elements(p_slots)
  LOOP
    IF NOT coalesce((v_slot->>'period')::smallint = ANY(v_downgraded),false) THEN
      v_slots := v_slots || jsonb_build_array(v_slot);
    END IF;
  END LOOP;
  FOR v_task IN SELECT value FROM jsonb_array_elements(p_tasks)
  LOOP
    IF NOT coalesce((v_task->>'period')::smallint = ANY(v_downgraded),false) THEN
      v_tasks := v_tasks || jsonb_build_array(v_task);
    END IF;
  END LOOP;

  RETURN jsonb_build_object('periods',v_periods,'slots',v_slots,'tasks',v_tasks,
    'converted_free_periods',to_jsonb(v_downgraded));
END;
$fn$;
REVOKE ALL ON FUNCTION public.ejadwal_normalize_leave_workday_v320(text,date,jsonb,jsonb,jsonb)
  FROM PUBLIC,anon,authenticated;

-- Public submission retains existing evidence requirement, task uploads,
-- category classification and controlled authorization.
CREATE OR REPLACE FUNCTION public.ejadwal_submit_public_leave_request_v320(
  p_teacher_name text, p_schedule_date date, p_request_type text, p_reason text,
  p_detail text DEFAULT NULL, p_slots jsonb DEFAULT '[]'::jsonb,
  p_periods jsonb DEFAULT '[]'::jsonb, p_tasks jsonb DEFAULT '[]'::jsonb,
  p_evidence_extension text DEFAULT NULL, p_absence_category text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $fn$
DECLARE v_result jsonb; v_id uuid; v_normalized jsonb; v_converted jsonb;
BEGIN
  IF p_absence_category NOT IN ('PERSONAL','SCHOOL_DUTY') OR p_absence_category IS NULL THEN
    RAISE EXCEPTION 'ABSENCE_CATEGORY_REQUIRED';
  END IF;
  v_normalized := public.ejadwal_normalize_leave_workday_v320(
    p_teacher_name,p_schedule_date,p_slots,p_periods,p_tasks);
  v_result := public.ejadwal_submit_public_leave_request_v4(
    p_teacher_name,p_schedule_date,p_request_type,p_reason,p_detail,
    v_normalized->'slots',v_normalized->'periods',v_normalized->'tasks',p_evidence_extension);
  v_id := nullif(v_result->>'request_id','')::uuid;
  IF v_id IS NULL THEN RAISE EXCEPTION 'LEAVE_DRAFT_CREATION_FAILED'; END IF;
  UPDATE public.leave_requests SET absence_category=p_absence_category,updated_at=now() WHERE id=v_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'LEAVE_DRAFT_NOT_FOUND'; END IF;
  v_converted := v_normalized->'converted_free_periods';
  IF jsonb_array_length(v_converted)>0 THEN
    INSERT INTO public.audit_logs(actor_user_id,action,entity_type,entity_id,before_data,after_data,request_id)
    VALUES(auth.uid(),'LEAVE_TEACHING_TO_FREE_NORMALIZED','leave_request',v_id::text,
      jsonb_build_object('submitted_periods',p_periods),
      jsonb_build_object('converted_free_periods',v_converted),gen_random_uuid());
  END IF;
  RETURN v_result || jsonb_build_object('absence_category',p_absence_category,
    'converted_free_periods',v_converted);
END;
$fn$;
REVOKE ALL ON FUNCTION public.ejadwal_submit_public_leave_request_v320(text,date,text,text,text,jsonb,jsonb,jsonb,text,text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.ejadwal_submit_public_leave_request_v320(text,date,text,text,text,jsonb,jsonb,jsonb,text,text)
  TO anon,authenticated;

-- Staff path follows the same normalization, with staff role verified first.
CREATE OR REPLACE FUNCTION public.ejadwal_submit_staff_leave_v320(
  p_teacher_name text,p_schedule_date date,p_request_type text,p_reason text,
  p_detail text DEFAULT NULL,p_slots jsonb DEFAULT '[]'::jsonb,
  p_periods jsonb DEFAULT '[]'::jsonb,p_tasks jsonb DEFAULT '[]'::jsonb,
  p_approve_now boolean DEFAULT false,p_authorization_note text DEFAULT NULL,
  p_absence_category text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $fn$
DECLARE v_result jsonb; v_id uuid; v_normalized jsonb; v_converted jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public.current_user_is_staff() THEN RAISE EXCEPTION 'STAFF_REQUIRED'; END IF;
  IF p_absence_category NOT IN ('PERSONAL','SCHOOL_DUTY') OR p_absence_category IS NULL THEN
    RAISE EXCEPTION 'ABSENCE_CATEGORY_REQUIRED';
  END IF;
  v_normalized := public.ejadwal_normalize_leave_workday_v320(
    p_teacher_name,p_schedule_date,p_slots,p_periods,p_tasks);
  v_result := public.ejadwal_submit_staff_leave_v1(
    p_teacher_name,p_schedule_date,p_request_type,p_reason,p_detail,
    v_normalized->'slots',v_normalized->'periods',v_normalized->'tasks',p_approve_now,p_authorization_note);
  v_id := nullif(v_result->>'request_id','')::uuid;
  IF v_id IS NULL THEN RAISE EXCEPTION 'STAFF_LEAVE_INSERT_FAILED'; END IF;
  UPDATE public.leave_requests SET absence_category=p_absence_category,updated_at=now() WHERE id=v_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'STAFF_LEAVE_NOT_FOUND'; END IF;
  v_converted := v_normalized->'converted_free_periods';
  IF jsonb_array_length(v_converted)>0 THEN
    INSERT INTO public.audit_logs(actor_user_id,action,entity_type,entity_id,before_data,after_data,request_id)
    VALUES(auth.uid(),'LEAVE_TEACHING_TO_FREE_NORMALIZED','leave_request',v_id::text,
      jsonb_build_object('submitted_periods',p_periods),
      jsonb_build_object('converted_free_periods',v_converted),gen_random_uuid());
  END IF;
  RETURN v_result || jsonb_build_object('absence_category',p_absence_category,
    'converted_free_periods',v_converted);
END;
$fn$;
REVOKE ALL ON FUNCTION public.ejadwal_submit_staff_leave_v320(text,date,text,text,text,jsonb,jsonb,jsonb,boolean,text,text)
  FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.ejadwal_submit_staff_leave_v320(text,date,text,text,text,jsonb,jsonb,jsonb,boolean,text,text)
  TO authenticated;
COMMIT;
