-- EX-RC.3.8.10.5: public leave is submitted BEFORE opening WhatsApp.
-- Existing evidence RPCs, private screenshot storage and approval guard stay intact.
BEGIN;
CREATE OR REPLACE FUNCTION public.ejadwal_submit_public_leave_wa_v1(
  p_teacher_name text, p_schedule_date date, p_request_type text, p_reason text,
  p_detail text DEFAULT NULL, p_slots jsonb DEFAULT '[]'::jsonb,
  p_periods jsonb DEFAULT '[]'::jsonb, p_tasks jsonb DEFAULT '[]'::jsonb,
  p_absence_category text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $fn$
DECLARE v_result jsonb; v_id uuid; v_teacher_id uuid; v_normalized jsonb; v_converted jsonb;
BEGIN
  IF p_absence_category IS NULL OR p_absence_category NOT IN ('PERSONAL','SCHOOL_DUTY') THEN
    RAISE EXCEPTION 'ABSENCE_CATEGORY_REQUIRED';
  END IF;
  SELECT t.id INTO v_teacher_id FROM public.teachers t WHERE t.is_active=true AND (
    lower(trim(t.full_name))=lower(trim(p_teacher_name)) OR
    lower(trim(coalesce(t.legacy_name,'')))=lower(trim(p_teacher_name)))
  ORDER BY CASE WHEN lower(trim(t.full_name))=lower(trim(p_teacher_name)) THEN 0 ELSE 1 END,t.id LIMIT 1;
  IF v_teacher_id IS NULL THEN RAISE EXCEPTION 'TEACHER_NOT_FOUND'; END IF;
  IF p_schedule_date IS NULL THEN RAISE EXCEPTION 'SCHEDULE_DATE_REQUIRED'; END IF;
  -- Serialize the new public path by teacher/date, including double clicks.
  PERFORM pg_advisory_xact_lock(hashtextextended(v_teacher_id::text||':'||p_schedule_date::text,0));
  IF EXISTS (SELECT 1 FROM public.leave_requests r WHERE r.teacher_id=v_teacher_id
      AND p_schedule_date BETWEEN r.date_start AND r.date_end AND r.deleted_at IS NULL
      AND r.status IN ('SUBMITTED','APPROVED')) THEN
    RAISE EXCEPTION 'DUPLICATE_ACTIVE_LEAVE_REQUEST';
  END IF;
  v_normalized := public.ejadwal_normalize_leave_workday_v320(p_teacher_name,p_schedule_date,p_slots,p_periods,p_tasks);
  v_result := public.ejadwal_submit_public_leave_request_v3(p_teacher_name,p_schedule_date,p_request_type,p_reason,p_detail,
    v_normalized->'slots',v_normalized->'periods',v_normalized->'tasks');
  v_id := nullif(v_result->>'request_id','')::uuid;
  IF v_id IS NULL OR v_result->>'status' IS DISTINCT FROM 'SUBMITTED' THEN
    RAISE EXCEPTION 'LEAVE_SUBMISSION_FAILED';
  END IF;
  -- Only this newly created request. No old evidence or approved leave is modified.
  UPDATE public.leave_requests SET absence_category=p_absence_category,evidence_required=false,updated_at=now()
    WHERE id=v_id AND status='SUBMITTED';
  IF NOT FOUND THEN RAISE EXCEPTION 'LEAVE_SUBMISSION_NOT_FOUND'; END IF;
  v_converted := v_normalized->'converted_free_periods';
  IF jsonb_array_length(v_converted)>0 THEN
    INSERT INTO public.audit_logs(actor_user_id,action,entity_type,entity_id,before_data,after_data,request_id)
    VALUES(auth.uid(),'LEAVE_TEACHING_TO_FREE_NORMALIZED','leave_request',v_id::text,
      jsonb_build_object('submitted_periods',p_periods),jsonb_build_object('converted_free_periods',v_converted),gen_random_uuid());
  END IF;
  INSERT INTO public.audit_logs(actor_user_id,action,entity_type,entity_id,before_data,after_data,request_id)
  VALUES(auth.uid(),'PUBLIC_LEAVE_WA_SUBMITTED','leave_request',v_id::text,NULL,
    jsonb_build_object('status','SUBMITTED','evidence_required',false,'channel','WA_HANDOFF'),gen_random_uuid());
  RETURN v_result || jsonb_build_object('absence_category',p_absence_category,'converted_free_periods',v_converted);
END;
$fn$;
REVOKE ALL ON FUNCTION public.ejadwal_submit_public_leave_wa_v1(text,date,text,text,text,jsonb,jsonb,jsonb,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.ejadwal_submit_public_leave_wa_v1(text,date,text,text,text,jsonb,jsonb,jsonb,text) TO anon,authenticated;
-- Older core remains internal: do not expose raw or staff approval RPCs.
REVOKE EXECUTE ON FUNCTION public.ejadwal_submit_public_leave_request_v3(text,date,text,text,text,jsonb,jsonb,jsonb) FROM PUBLIC,anon,authenticated;
COMMIT;
