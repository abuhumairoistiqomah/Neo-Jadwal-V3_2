-- EX-RC.3.8.11 candidate. Apply only after staging verification.
BEGIN;
CREATE TABLE public.ejadwal_health_assessments (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 regular_id uuid UNIQUE REFERENCES public.leave_requests(id) ON DELETE RESTRICT,
 exam_id uuid UNIQUE REFERENCES public.ejadwal_exam_leave_requests(id) ON DELETE RESTRICT,
 teacher_id uuid NOT NULL REFERENCES public.teachers(id) ON DELETE RESTRICT,
 leave_date date NOT NULL,
 kind text NOT NULL CHECK(kind IN ('SICK','NON_SICK')),
 notes text NOT NULL CHECK(length(btrim(notes)) BETWEEN 1 AND 4000),
 answers jsonb NOT NULL DEFAULT '{}'::jsonb CHECK(jsonb_typeof(answers)='object'),
 documentation_status text NOT NULL CHECK(documentation_status IN ('COMPLETE','BYPASSED','PARTIALLY_COMPLETED','COMPLETED_BY_MANAGEMENT','NOT_APPLICABLE')),
 bypassed_by uuid, bypassed_at timestamptz, updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK((regular_id IS NULL) <> (exam_id IS NULL))
);
CREATE TABLE public.ejadwal_health_audit (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 assessment_id uuid NOT NULL REFERENCES public.ejadwal_health_assessments(id) ON DELETE RESTRICT,
 actor uuid, changed_at timestamptz NOT NULL DEFAULT clock_timestamp(), action text NOT NULL,
 reason text NOT NULL, before_data jsonb, after_data jsonb
);
CREATE INDEX health_list_date_idx ON public.ejadwal_health_assessments(leave_date DESC,id) WHERE kind='SICK';
CREATE INDEX health_teacher_date_idx ON public.ejadwal_health_assessments(teacher_id,leave_date);
CREATE INDEX health_audit_assessment_idx ON public.ejadwal_health_audit(assessment_id,changed_at DESC);
CREATE TABLE public.ejadwal_daily_leave_receipts(user_id uuid NOT NULL, school_date date NOT NULL, PRIMARY KEY(user_id,school_date));
ALTER TABLE public.ejadwal_health_assessments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ejadwal_health_audit ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ejadwal_daily_leave_receipts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.ejadwal_health_assessments,public.ejadwal_health_audit,public.ejadwal_daily_leave_receipts FROM PUBLIC,anon,authenticated;
-- All sensitive access through bounded, role-checked RPCs; never generic public projection.
CREATE FUNCTION public.ejadwal_health_staff_guard() RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
BEGIN IF auth.uid() IS NULL OR NOT coalesce(public.current_user_is_staff(),false) THEN RAISE EXCEPTION 'STAFF_REQUIRED' USING ERRCODE='42501'; END IF; END $$;
CREATE FUNCTION public.ejadwal_health_answers_valid(a jsonb, complete boolean) RETURNS boolean LANGUAGE plpgsql IMMUTABLE SET search_path=pg_catalog,pg_temp AS $$
DECLARE spec jsonb := '{"q1":{"options":["Demam","Batuk","Flu/Pilek","Sakit kepala","Pusing","Sakit tenggorokan","Gangguan pencernaan","Nyeri/pegal pada tubuh","Lemas/kelelahan","Cedera","Lainnya"],"multi":true},"q2":{"options":["Hari ini","1 hari yang lalu","2–3 hari yang lalu","Lebih dari 3 hari"],"multi":false},"q3":{"options":["Ringan","Sedang","Berat","Sangat berat"],"multi":false},"q4":{"options":["Tidak","Sedikit","Cukup mengganggu","Sangat mengganggu"],"multi":false},"q5":{"options":["Tidak","Ya","Tidak yakin"],"multi":false},"q6":{"options":["Tidak","Sedikit","Cukup memengaruhi","Sangat memengaruhi"],"multi":false},"q7":{"options":["Sudah","Belum"],"multi":false},"q8":{"options":["Beristirahat","Mengonsumsi obat","Berkonsultasi dengan tenaga medis","Melakukan pemeriksaan kesehatan","Belum melakukan penanganan","Lainnya"],"multi":true},"q9":{"options":["Mulai membaik","Relatif sama","Semakin memburuk","Belum dapat dipastikan"],"multi":false},"q10":{"options":["Beristirahat di rumah","Melanjutkan pengobatan","Melakukan pemeriksaan kepada tenaga medis","Melakukan pemeriksaan lanjutan","Memantau perkembangan kondisi kesehatan","Lainnya"],"multi":true},"q11":{"options":["Hari ini, setelah JP izin selesai","Hari kerja berikutnya","Dalam 2–3 hari","Lebih dari 3 hari","Belum dapat dipastikan"],"multi":false},"q13":{"options":["Jakarta Pusat","Jakarta Utara","Jakarta Barat","Jakarta Selatan","Jakarta Timur","Kepulauan Seribu","Depok","Bekasi","Tangerang","Tangerang Selatan","Bogor","Lainnya"],"multi":false},"q14":{"options":["Jalan kaki","Sepeda","Sepeda motor","Mobil pribadi","Ojek online","Taksi online","Angkutan umum/angkot","Bus/TransJakarta","KRL/Commuter Line","MRT/LRT","Diantar oleh orang lain","Lainnya"],"multi":true},"q15":{"options":["Sendiri","Bersama keluarga","Bersama teman/rekan kerja","Lainnya","Tidak ingin menjawab"],"multi":false},"q16":{"options":["Kurang dari 15 menit","15–30 menit","31–60 menit","61–90 menit","Lebih dari 90 menit"],"multi":false},"q17":{"options":["Ya, tersedia","Ada, tetapi tidak selalu tersedia","Tidak ada","Tidak yakin","Tidak ingin menjawab"],"multi":false}}'::jsonb; k text; item jsonb; v jsonb; x jsonb; n int; allowed jsonb;
BEGIN
 IF a IS NULL OR jsonb_typeof(a)<>'object' OR octet_length(a::text)>20000 THEN RETURN false; END IF;
 FOR k,v IN SELECT key,value FROM jsonb_each(a) LOOP
  IF NOT (spec ? k OR k='q12' OR k IN ('facility','exam_date') OR k IN ('q1_other','q8_other','q10_other','q13_other','q14_other','q15_other')) THEN RETURN false; END IF;
  IF NOT (spec ? k) THEN IF jsonb_typeof(v)<>'string' OR length(v#>>'{}')>1000 THEN RETURN false; END IF; END IF;
 END LOOP;
 FOR k,item IN SELECT key,value FROM jsonb_each(spec) LOOP
  v:=a->k; allowed:=item->'options';
  IF v IS NULL THEN IF complete THEN RETURN false; ELSE CONTINUE; END IF; END IF;
  IF (item->>'multi')::boolean THEN
   IF jsonb_typeof(v)<>'array' THEN RETURN false; END IF;
   n:=jsonb_array_length(v); IF n=0 AND complete THEN RETURN false; END IF;
   IF n<>(SELECT count(DISTINCT value) FROM jsonb_array_elements(v)) THEN RETURN false; END IF;
   FOR x IN SELECT value FROM jsonb_array_elements(v) LOOP IF jsonb_typeof(x)<>'string' OR NOT (allowed @> jsonb_build_array(x)) THEN RETURN false; END IF; END LOOP;
   IF k='q8' AND v ? 'Belum melakukan penanganan' AND n>1 THEN RETURN false; END IF;
  ELSE
   IF jsonb_typeof(v)<>'string' OR NOT (allowed @> jsonb_build_array(v)) THEN RETURN false; END IF;
  END IF;
  IF complete AND (v='"Lainnya"'::jsonb OR (jsonb_typeof(v)='array' AND v ? 'Lainnya')) AND length(btrim(coalesce(a->>(k||'_other'),'')))=0 THEN RETURN false; END IF;
 END LOOP;
 IF a->>'q7'='Sudah' THEN
  IF complete AND (length(btrim(coalesce(a->>'facility','')))=0 OR coalesce(a->>'exam_date','')='') THEN RETURN false; END IF;
  IF a ? 'exam_date' THEN IF a->>'exam_date' !~ '^\d{4}-\d{2}-\d{2}$' THEN RETURN false; END IF; PERFORM (a->>'exam_date')::date; END IF;
 ELSIF a ? 'facility' OR a ? 'exam_date' THEN RETURN false;
 END IF;
 RETURN true;
EXCEPTION WHEN invalid_datetime_format OR datetime_field_overflow THEN RETURN false;
END $$;
CREATE FUNCTION public.ejadwal_health_validate_submission(p_kind text,p_notes text,p_answers jsonb,p_bypass boolean) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
BEGIN
 IF p_kind IS NULL OR p_kind NOT IN ('SICK','NON_SICK') OR length(btrim(coalesce(p_notes,''))) NOT BETWEEN 1 AND 4000 OR p_bypass IS NULL THEN RAISE EXCEPTION 'HEALTH_CATEGORY_AND_NOTES_REQUIRED'; END IF;
 IF p_bypass THEN PERFORM public.ejadwal_health_staff_guard(); IF p_kind<>'SICK' THEN RAISE EXCEPTION 'SICK_ONLY_BYPASS'; END IF;
 ELSIF p_kind='SICK' AND NOT public.ejadwal_health_answers_valid(p_answers,true) THEN RAISE EXCEPTION 'HEALTH_ASSESSMENT_INCOMPLETE'; END IF;
END $$;
CREATE FUNCTION public.ejadwal_health_create(p_regular uuid,p_exam uuid,p_kind text,p_notes text,p_answers jsonb,p_bypass boolean) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE rid uuid; tid uuid; dt date;
BEGIN
 IF p_regular IS NOT NULL THEN SELECT teacher_id,date_start INTO tid,dt FROM public.leave_requests WHERE id=p_regular;
 ELSE SELECT teacher_id,exam_date INTO tid,dt FROM public.ejadwal_exam_leave_requests WHERE id=p_exam; END IF;
 INSERT INTO public.ejadwal_health_assessments(regular_id,exam_id,teacher_id,leave_date,kind,notes,answers,documentation_status,bypassed_by,bypassed_at)
 VALUES(p_regular,p_exam,tid,dt,p_kind,btrim(p_notes),CASE WHEN p_kind='NON_SICK' OR p_bypass THEN '{}'::jsonb ELSE p_answers END,
 CASE WHEN p_kind='NON_SICK' THEN 'NOT_APPLICABLE' WHEN p_bypass THEN 'BYPASSED' ELSE 'COMPLETE' END,CASE WHEN p_bypass THEN auth.uid() END,CASE WHEN p_bypass THEN clock_timestamp() END) RETURNING id INTO rid;
 INSERT INTO public.ejadwal_health_audit(assessment_id,actor,action,reason) VALUES(rid,auth.uid(),CASE WHEN p_bypass THEN 'BYPASS' ELSE 'SUBMIT' END,CASE WHEN p_bypass THEN 'Bypass Manajemen' ELSE 'Pengajuan izin' END);
END $$;
CREATE FUNCTION public.ejadwal_submit_health_leave_v1(p_teacher_name text,p_schedule_date date,p_request_type text,p_reason text,p_detail text,p_slots jsonb,p_periods jsonb,p_tasks jsonb,p_absence_category text,p_health_kind text,p_answers jsonb,p_staff boolean,p_approve_now boolean,p_authorization_note text,p_bypass boolean) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE r jsonb; rid uuid; tid uuid;
BEGIN
 PERFORM public.ejadwal_health_validate_submission(p_health_kind,p_detail,p_answers,p_bypass);
 IF p_staff IS NULL OR p_approve_now IS NULL THEN RAISE EXCEPTION 'INVALID_SUBMISSION_MODE'; END IF;
 SELECT id INTO tid FROM public.teachers WHERE is_active AND (lower(btrim(full_name))=lower(btrim(p_teacher_name)) OR lower(btrim(coalesce(legacy_name,'')))=lower(btrim(p_teacher_name))) ORDER BY CASE WHEN lower(btrim(full_name))=lower(btrim(p_teacher_name)) THEN 0 ELSE 1 END,id LIMIT 1;
 IF tid IS NULL OR p_schedule_date IS NULL THEN RAISE EXCEPTION 'INVALID_TEACHER_OR_DATE'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(tid::text||':'||p_schedule_date::text,0));
 IF p_staff THEN
  PERFORM public.ejadwal_health_staff_guard();
  r:=public.ejadwal_submit_staff_leave_v320(p_teacher_name,p_schedule_date,p_request_type,p_reason,NULL,p_slots,p_periods,p_tasks,p_approve_now OR p_bypass,CASE WHEN p_bypass THEN 'Bypass Manajemen' ELSE p_authorization_note END,p_absence_category);
 ELSE
  IF p_approve_now OR p_bypass THEN RAISE EXCEPTION 'STAFF_REQUIRED' USING ERRCODE='42501'; END IF;
  r:=public.ejadwal_submit_public_leave_wa_v1(p_teacher_name,p_schedule_date,p_request_type,p_reason,NULL,p_slots,p_periods,p_tasks,p_absence_category);
 END IF;
 rid:=(r->>'request_id')::uuid;
 PERFORM public.ejadwal_health_create(rid,NULL,p_health_kind,p_detail,p_answers,p_bypass);
 RETURN r;
END $$;
CREATE FUNCTION public.ejadwal_submit_health_exam_leave_v1(p_event_id uuid,p_teacher_id uuid,p_date date,p_sessions text[],p_category text,p_reason text,p_notes text,p_health_kind text,p_answers jsonb,p_staff boolean,p_bypass boolean) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE rid uuid; existing uuid; reused boolean:=false;
BEGIN
 PERFORM public.ejadwal_health_validate_submission(p_health_kind,p_notes,p_answers,p_bypass);
 IF p_staff IS NULL THEN RAISE EXCEPTION 'INVALID_SUBMISSION_MODE'; END IF;
 IF p_staff THEN PERFORM public.ejadwal_health_staff_guard(); ELSIF p_bypass THEN RAISE EXCEPTION 'STAFF_REQUIRED' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM public.ejadwal_exam_events WHERE id=p_event_id FOR UPDATE;
 IF NOT p_staff THEN
  SELECT id INTO existing FROM public.ejadwal_exam_leave_requests WHERE event_id=p_event_id AND teacher_id=p_teacher_id AND deleted_at IS NULL AND (status='PENDING' OR (status='APPROVED' AND exam_date=p_date)) ORDER BY CASE WHEN status='PENDING' THEN 0 ELSE 1 END,created_at DESC,id LIMIT 1;
 END IF;
 rid:=public.ejadwal_exam_leave_submit_core_v1(p_event_id,p_teacher_id,p_date,p_sessions,p_category,p_reason,p_staff);
 reused:=existing IS NOT NULL AND existing=rid;
 IF NOT reused THEN
  PERFORM public.ejadwal_health_create(NULL,rid,p_health_kind,p_notes,p_answers,p_bypass);
  IF p_bypass THEN PERFORM public.ejadwal_decide_exam_leave_v1(rid,'APPROVED','Bypass Manajemen'); END IF;
 END IF;
 IF p_staff THEN RETURN jsonb_build_object('status',CASE WHEN p_bypass THEN 'APPROVED' ELSE 'PENDING' END,'date',p_date,'reused',false); END IF;
 RETURN public.ejadwal_exam_public_leave_status_v1(p_event_id,p_teacher_id,p_date)||jsonb_build_object('reused',reused);
END $$;
CREATE FUNCTION public.ejadwal_health_list_v1(p_search text,p_from date,p_to date,p_status text,p_offset integer) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
BEGIN
 PERFORM public.ejadwal_health_staff_guard();
 IF p_offset IS NULL OR p_offset<0 OR p_offset>1000000 THEN RAISE EXCEPTION 'INVALID_OFFSET'; END IF;
 RETURN (SELECT coalesce(jsonb_agg(to_jsonb(q) ORDER BY q.leave_date DESC,q.id),'[]'::jsonb) FROM (
 SELECT h.id,t.full_name AS teacher_name,h.leave_date AS leave_date,h.documentation_status,coalesce(r.status,e.status) AS leave_status
 FROM public.ejadwal_health_assessments h LEFT JOIN public.leave_requests r ON r.id=h.regular_id LEFT JOIN public.ejadwal_exam_leave_requests e ON e.id=h.exam_id JOIN public.teachers t ON t.id=h.teacher_id
 WHERE h.kind='SICK' AND (p_from IS NULL OR h.leave_date>=p_from) AND (p_to IS NULL OR h.leave_date<=p_to)
 AND (coalesce(p_status,'')='' OR h.documentation_status=p_status) AND (coalesce(p_search,'')='' OR position(lower(p_search) in lower(t.full_name))>0)
 ORDER BY h.leave_date DESC,h.id LIMIT 25 OFFSET p_offset) q);
END $$;
CREATE FUNCTION public.ejadwal_health_detail_v1(p_id uuid,p_regular uuid DEFAULT NULL,p_exam uuid DEFAULT NULL) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE h public.ejadwal_health_assessments%rowtype;
BEGIN
 PERFORM public.ejadwal_health_staff_guard();
 SELECT * INTO h FROM public.ejadwal_health_assessments WHERE id=p_id OR (regular_id=p_regular AND EXISTS(SELECT 1 FROM public.leave_requests r WHERE r.id=p_regular AND r.teacher_id=ejadwal_health_assessments.teacher_id AND r.date_start=ejadwal_health_assessments.leave_date)) OR (exam_id=p_exam AND EXISTS(SELECT 1 FROM public.ejadwal_exam_leave_requests e WHERE e.id=p_exam AND e.teacher_id=ejadwal_health_assessments.teacher_id AND e.exam_date=ejadwal_health_assessments.leave_date)) LIMIT 1;
 IF NOT FOUND THEN RETURN NULL; END IF;
 RETURN to_jsonb(h)||jsonb_build_object('history',(SELECT coalesce(jsonb_agg(jsonb_build_object('actor',a.actor,'changed_at',a.changed_at,'action',a.action,'reason',a.reason) ORDER BY a.changed_at DESC),'[]'::jsonb) FROM public.ejadwal_health_audit a WHERE a.assessment_id=h.id));
END $$;
CREATE FUNCTION public.ejadwal_health_edit_v1(p_id uuid,p_answers jsonb,p_reason text,p_expected timestamptz) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE h public.ejadwal_health_assessments%rowtype; next_status text; new_time timestamptz;
BEGIN
 PERFORM public.ejadwal_health_staff_guard();
 IF length(btrim(coalesce(p_reason,''))) NOT BETWEEN 1 AND 1000 OR NOT public.ejadwal_health_answers_valid(p_answers,false) THEN RAISE EXCEPTION 'INVALID_HEALTH_EDIT'; END IF;
 SELECT * INTO h FROM public.ejadwal_health_assessments WHERE id=p_id AND kind='SICK' FOR UPDATE;
 IF NOT FOUND OR h.updated_at IS DISTINCT FROM p_expected THEN RAISE EXCEPTION 'HEALTH_RECORD_CHANGED'; END IF;
 next_status:=CASE WHEN public.ejadwal_health_answers_valid(p_answers,true) THEN 'COMPLETED_BY_MANAGEMENT' ELSE 'PARTIALLY_COMPLETED' END;
 new_time:=greatest(clock_timestamp(),h.updated_at+interval '1 microsecond');
 UPDATE public.ejadwal_health_assessments SET answers=p_answers,documentation_status=next_status,updated_at=new_time WHERE id=p_id;
 INSERT INTO public.ejadwal_health_audit(assessment_id,actor,action,reason,before_data,after_data) VALUES(p_id,auth.uid(),'EDIT',btrim(p_reason),jsonb_build_object('answers',h.answers,'status',h.documentation_status),jsonb_build_object('answers',p_answers,'status',next_status));
 RETURN public.ejadwal_health_detail_v1(p_id);
END $$;
CREATE FUNCTION public.ejadwal_health_approval_summary_v1(p_ids uuid[],p_exam boolean) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
BEGIN
 PERFORM public.ejadwal_health_staff_guard();
 IF p_ids IS NULL OR cardinality(p_ids)>250 THEN RAISE EXCEPTION 'INVALID_REQUEST_IDS'; END IF;
 RETURN (SELECT coalesce(jsonb_agg(jsonb_build_object('request_id',CASE WHEN p_exam THEN exam_id ELSE regular_id END,'kind',kind,'notes',notes,'documentation_status',documentation_status,'symptoms',answers->'q1','severity',answers->>'q3','medical',answers->>'q7','return_estimate',answers->>'q11')),'[]'::jsonb) FROM public.ejadwal_health_assessments WHERE (p_exam AND exam_id=ANY(p_ids) AND EXISTS(SELECT 1 FROM public.ejadwal_exam_leave_requests e WHERE e.id=exam_id AND e.teacher_id=ejadwal_health_assessments.teacher_id AND e.exam_date=leave_date)) OR (NOT p_exam AND regular_id=ANY(p_ids) AND EXISTS(SELECT 1 FROM public.leave_requests r WHERE r.id=regular_id AND r.teacher_id=ejadwal_health_assessments.teacher_id AND r.date_start=leave_date)));
END $$;
REVOKE ALL ON FUNCTION public.ejadwal_health_approval_summary_v1(uuid[],boolean) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.ejadwal_health_approval_summary_v1(uuid[],boolean) TO authenticated;
-- Anonymous caller gets only a boolean, never raw leave history or health answers.
CREATE FUNCTION public.ejadwal_health_reminder_v1(p_teacher_name text,p_date date) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE tid uuid; d date; i int; school_today date:=(now() AT TIME ZONE 'Asia/Jakarta')::date;
BEGIN
 SELECT id INTO tid FROM public.teachers WHERE is_active AND (lower(btrim(full_name))=lower(btrim(p_teacher_name)) OR lower(btrim(coalesce(legacy_name,'')))=lower(btrim(p_teacher_name))) ORDER BY id LIMIT 1;
 IF tid IS NULL OR p_date IS NULL THEN RETURN false; END IF;
 IF NOT coalesce(public.current_user_is_staff(),false) AND (p_date<school_today OR p_date>school_today+7) THEN RETURN false; END IF;
 FOR i IN 1..366 LOOP
  d:=p_date-i;
  IF EXISTS(SELECT 1 FROM generate_series(0,6) p WHERE public.ejadwal_school_period_active(d,p::smallint)) OR EXISTS(SELECT 1 FROM public.ejadwal_exam_sessions s JOIN public.ejadwal_exam_events e ON e.id=s.event_id WHERE s.exam_date=d AND s.deleted_at IS NULL AND e.deleted_at IS NULL AND e.status='PUBLISHED') THEN
   RETURN EXISTS(SELECT 1 FROM public.ejadwal_health_assessments h JOIN public.leave_requests r ON r.id=h.regular_id WHERE h.kind='SICK' AND h.teacher_id=tid AND h.leave_date=d AND r.teacher_id=tid AND r.status='APPROVED' AND r.deleted_at IS NULL AND d BETWEEN r.date_start AND r.date_end)
    OR EXISTS(SELECT 1 FROM public.ejadwal_health_assessments h JOIN public.ejadwal_exam_leave_requests r ON r.id=h.exam_id WHERE h.kind='SICK' AND h.teacher_id=tid AND h.leave_date=d AND r.teacher_id=tid AND r.status='APPROVED' AND r.deleted_at IS NULL AND r.exam_date=d);
  END IF;
 END LOOP; RETURN false;
END $$;
-- Public operational projection: approved only; never expose private notes/answers.
CREATE FUNCTION public.ejadwal_daily_leave_v1() RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public,pg_temp AS $$
 SELECT coalesce(jsonb_agg(to_jsonb(q) ORDER BY q.teacher_name,q.scope),'[]'::jsonb) FROM (
 SELECT t.full_name AS teacher_name,CASE WHEN h.kind='SICK' THEN 'Sakit' ELSE r.reason END AS reason,
 CASE WHEN r.request_type='FULL_DAY' THEN 'Sehari penuh' ELSE coalesce((SELECT 'JP '||string_agg(p.period::text,', ' ORDER BY p.period) FROM public.leave_request_periods p WHERE p.leave_request_id=r.id AND p.schedule_date=(now() AT TIME ZONE 'Asia/Jakarta')::date),'Sebagian JP') END AS scope
 FROM public.leave_requests r JOIN public.teachers t ON t.id=r.teacher_id LEFT JOIN public.ejadwal_health_assessments h ON h.regular_id=r.id AND h.teacher_id=r.teacher_id AND h.leave_date=r.date_start WHERE r.status='APPROVED' AND r.deleted_at IS NULL AND (now() AT TIME ZONE 'Asia/Jakarta')::date BETWEEN r.date_start AND r.date_end
 UNION ALL
 SELECT t.full_name,CASE WHEN h.kind='SICK' THEN 'Sakit' ELSE r.reason END,'Sesi '||array_to_string(r.session_codes,', ') FROM public.ejadwal_exam_leave_requests r JOIN public.teachers t ON t.id=r.teacher_id LEFT JOIN public.ejadwal_health_assessments h ON h.exam_id=r.id AND h.teacher_id=r.teacher_id AND h.leave_date=r.exam_date WHERE r.status='APPROVED' AND r.deleted_at IS NULL AND r.exam_date=(now() AT TIME ZONE 'Asia/Jakarta')::date
 ) q;
$$;
CREATE FUNCTION public.ejadwal_daily_leave_claim_v1() RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE inserted int; d date:=(now() AT TIME ZONE 'Asia/Jakarta')::date;
BEGIN
 IF auth.uid() IS NULL OR extract(hour FROM now() AT TIME ZONE 'Asia/Jakarta')<7 OR jsonb_array_length(public.ejadwal_daily_leave_v1())=0 THEN RETURN false; END IF;
 INSERT INTO public.ejadwal_daily_leave_receipts(user_id,school_date) VALUES(auth.uid(),d) ON CONFLICT DO NOTHING;
 GET DIAGNOSTICS inserted=ROW_COUNT; RETURN inserted=1;
END $$;
REVOKE ALL ON FUNCTION public.ejadwal_submit_health_leave_v1(text,date,text,text,text,jsonb,jsonb,jsonb,text,text,jsonb,boolean,boolean,text,boolean) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.ejadwal_submit_health_exam_leave_v1(uuid,uuid,date,text[],text,text,text,text,jsonb,boolean,boolean) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.ejadwal_health_reminder_v1(text,date) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.ejadwal_daily_leave_v1() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.ejadwal_health_list_v1(text,date,date,text,integer) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.ejadwal_health_detail_v1(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.ejadwal_health_edit_v1(uuid,jsonb,text,timestamptz) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.ejadwal_daily_leave_claim_v1() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.ejadwal_health_staff_guard() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.ejadwal_health_answers_valid(jsonb,boolean) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.ejadwal_health_validate_submission(text,text,jsonb,boolean) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.ejadwal_health_create(uuid,uuid,text,text,jsonb,boolean) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.ejadwal_submit_public_leave_wa_v1(text,date,text,text,text,jsonb,jsonb,jsonb,text) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.ejadwal_submit_staff_leave_v320(text,date,text,text,text,jsonb,jsonb,jsonb,boolean,text,text) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.ejadwal_submit_staff_leave_v1(text,date,text,text,text,jsonb,jsonb,jsonb,boolean,text) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.ejadwal_submit_public_leave_request_v320(text,date,text,text,text,jsonb,jsonb,jsonb,text,text) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.ejadwal_submit_public_leave_request_v4(text,date,text,text,text,jsonb,jsonb,jsonb,text) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.ejadwal_submit_public_leave_request_v3(text,date,text,text,text,jsonb,jsonb,jsonb) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.ejadwal_submit_public_leave_request_v2(text,date,text,text,text,jsonb,jsonb) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.ejadwal_submit_public_leave_request(text,date,text,text,text,jsonb) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.ejadwal_submit_exam_leave_v1(uuid,uuid,date,text[],text,text) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.ejadwal_submit_exam_leave_wa_v1(uuid,uuid,date,text[],text,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.ejadwal_submit_health_leave_v1(text,date,text,text,text,jsonb,jsonb,jsonb,text,text,jsonb,boolean,boolean,text,boolean) TO anon,authenticated;
GRANT EXECUTE ON FUNCTION public.ejadwal_submit_health_exam_leave_v1(uuid,uuid,date,text[],text,text,text,text,jsonb,boolean,boolean) TO anon,authenticated;
GRANT EXECUTE ON FUNCTION public.ejadwal_health_reminder_v1(text,date) TO anon,authenticated;
GRANT EXECUTE ON FUNCTION public.ejadwal_daily_leave_v1() TO anon,authenticated;
GRANT EXECUTE ON FUNCTION public.ejadwal_health_list_v1(text,date,date,text,integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.ejadwal_health_detail_v1(uuid,uuid,uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.ejadwal_health_edit_v1(uuid,jsonb,text,timestamptz) TO authenticated;
GRANT EXECUTE ON FUNCTION public.ejadwal_daily_leave_claim_v1() TO authenticated;
-- No direct INSERT by browser roles; security-definer core remains available to wrappers.
REVOKE INSERT ON public.leave_requests FROM anon,authenticated;
COMMIT;
