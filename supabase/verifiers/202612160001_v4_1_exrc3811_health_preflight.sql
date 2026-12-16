-- Read-only: every dependency must exist before migration.
SELECT signature, to_regprocedure(signature) IS NOT NULL AS present FROM unnest(ARRAY[
'public.ejadwal_submit_public_leave_wa_v1(text,date,text,text,text,jsonb,jsonb,jsonb,text)',
'public.ejadwal_submit_staff_leave_v320(text,date,text,text,text,jsonb,jsonb,jsonb,boolean,text,text)',
'public.ejadwal_submit_staff_leave_v1(text,date,text,text,text,jsonb,jsonb,jsonb,boolean,text)',
'public.ejadwal_submit_public_leave_request_v320(text,date,text,text,text,jsonb,jsonb,jsonb,text,text)',
'public.ejadwal_submit_public_leave_request_v4(text,date,text,text,text,jsonb,jsonb,jsonb,text)',
'public.ejadwal_submit_public_leave_request_v3(text,date,text,text,text,jsonb,jsonb,jsonb)',
'public.ejadwal_submit_public_leave_request_v2(text,date,text,text,text,jsonb,jsonb)',
'public.ejadwal_submit_public_leave_request(text,date,text,text,text,jsonb)',
'public.ejadwal_submit_exam_leave_v1(uuid,uuid,date,text[],text,text)',
'public.ejadwal_submit_exam_leave_wa_v1(uuid,uuid,date,text[],text,text)',
'public.current_user_is_staff()',
'public.ejadwal_school_period_active(date,smallint)',
'public.ejadwal_exam_leave_submit_core_v1(uuid,uuid,date,text[],text,text,boolean)',
'public.ejadwal_decide_exam_leave_v1(uuid,text,text)'
]) AS t(signature);
