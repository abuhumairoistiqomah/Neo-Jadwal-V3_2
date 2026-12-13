-- STAGING ONLY. Uses a free JP of an existing active teacher, then rolls back.
-- No WhatsApp is opened, no evidence storage upload, no approval performed.
BEGIN;
DO $smoke$
DECLARE candidate record; receipt jsonb; rid uuid; duplicate_rejected boolean:=false;
BEGIN
  SELECT t.id,t.full_name,d.day::date AS dt,p.jp::smallint AS jp INTO candidate
  FROM public.teachers t
  CROSS JOIN generate_series((now() at time zone 'Asia/Jakarta')::date+1,(now() at time zone 'Asia/Jakarta')::date+21,interval '1 day') d(day)
  CROSS JOIN generate_series(1,6) p(jp)
  WHERE t.is_active AND nullif(trim(t.full_name),'') IS NOT NULL
    AND extract(isodow from d.day) BETWEEN 1 AND 5
    AND public.ejadwal_school_period_active(d.day::date,p.jp::smallint)
    AND NOT public.ejadwal_teacher_has_active_teaching_at_period(t.id,d.day::date,p.jp::smallint)
    AND NOT EXISTS (SELECT 1 FROM public.leave_requests r WHERE r.teacher_id=t.id AND d.day::date BETWEEN r.date_start AND r.date_end AND r.status IN ('PENDING_EVIDENCE','SUBMITTED','APPROVED'))
  LIMIT 1;
  IF NOT FOUND THEN RAISE EXCEPTION 'No eligible staging fixture. Choose an unused free JP manually.'; END IF;
  receipt:=public.ejadwal_submit_public_leave_wa_v1(candidate.full_name,candidate.dt,'PARTIAL','TRACE SMOKE ROLLBACK',NULL,'[]'::jsonb,
    jsonb_build_array(jsonb_build_object('period',candidate.jp,'period_type','FREE')),'[]'::jsonb,'PERSONAL');
  rid:=(receipt->>'request_id')::uuid;
  IF receipt->>'status' IS DISTINCT FROM 'SUBMITTED' OR NOT EXISTS (SELECT 1 FROM public.leave_requests WHERE id=rid AND status='SUBMITTED' AND NOT evidence_required AND absence_category='PERSONAL' AND evidence_path IS NULL) THEN RAISE EXCEPTION 'Pending receipt invalid'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.leave_request_periods WHERE leave_request_id=rid AND period=candidate.jp AND period_type='FREE') THEN RAISE EXCEPTION 'FREE period missing'; END IF;
  IF EXISTS (SELECT 1 FROM public.leave_request_slots WHERE leave_request_id=rid) THEN RAISE EXCEPTION 'Unexpected teaching coverage request'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.audit_logs WHERE entity_id=rid::text AND action='PUBLIC_LEAVE_WA_SUBMITTED') THEN RAISE EXCEPTION 'WA audit missing'; END IF;
  BEGIN
    PERFORM public.ejadwal_submit_public_leave_wa_v1(candidate.full_name,candidate.dt,'PARTIAL','TRACE DUPLICATE',NULL,'[]'::jsonb,
      jsonb_build_array(jsonb_build_object('period',candidate.jp,'period_type','FREE')),'[]'::jsonb,'PERSONAL');
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM LIKE '%DUPLICATE_ACTIVE_LEAVE_REQUEST%' THEN duplicate_rejected:=true; ELSE RAISE; END IF;
  END;
  IF NOT duplicate_rejected THEN RAISE EXCEPTION 'Duplicate was not rejected'; END IF;
  RAISE NOTICE 'PASS: SUBMITTED, FREE period, audit, duplicate prevented. Rolling back.';
END;
$smoke$;
ROLLBACK;
