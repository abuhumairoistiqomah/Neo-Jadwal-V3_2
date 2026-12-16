-- Read-only post-migration ACL checks; all expected true.
SELECT t, NOT has_table_privilege('anon',t,'SELECT') AND NOT has_table_privilege('authenticated',t,'SELECT') AS no_direct_read,
 NOT has_table_privilege('anon',t,'INSERT') AND NOT has_table_privilege('authenticated',t,'INSERT') AS no_direct_insert
FROM unnest(ARRAY['public.ejadwal_health_assessments','public.ejadwal_health_audit','public.ejadwal_daily_leave_receipts']) t;
SELECT signature, NOT has_function_privilege('anon',signature,'EXECUTE') AS anon_denied, NOT has_function_privilege('authenticated',signature,'EXECUTE') AS direct_call_denied FROM unnest(ARRAY[
'public.ejadwal_submit_public_leave_wa_v1(text,date,text,text,text,jsonb,jsonb,jsonb,text)',
'public.ejadwal_submit_staff_leave_v320(text,date,text,text,text,jsonb,jsonb,jsonb,boolean,text,text)',
'public.ejadwal_submit_staff_leave_v1(text,date,text,text,text,jsonb,jsonb,jsonb,boolean,text)',
'public.ejadwal_submit_public_leave_request_v320(text,date,text,text,text,jsonb,jsonb,jsonb,text,text)',
'public.ejadwal_submit_public_leave_request_v4(text,date,text,text,text,jsonb,jsonb,jsonb,text)',
'public.ejadwal_submit_public_leave_request_v3(text,date,text,text,text,jsonb,jsonb,jsonb)',
'public.ejadwal_submit_public_leave_request_v2(text,date,text,text,text,jsonb,jsonb)',
'public.ejadwal_submit_public_leave_request(text,date,text,text,text,jsonb)',
'public.ejadwal_submit_exam_leave_v1(uuid,uuid,date,text[],text,text)',
'public.ejadwal_submit_exam_leave_wa_v1(uuid,uuid,date,text[],text,text)']) t(signature);
SELECT has_function_privilege('anon','public.ejadwal_submit_health_leave_v1(text,date,text,text,text,jsonb,jsonb,jsonb,text,text,jsonb,boolean,boolean,text,boolean)','EXECUTE') AS public_submit_available,
NOT has_function_privilege('anon','public.ejadwal_health_detail_v1(uuid,uuid,uuid)','EXECUTE') AS private_detail,
NOT has_function_privilege('anon','public.ejadwal_health_edit_v1(uuid,jsonb,text,timestamptz)','EXECUTE') AS private_edit,
NOT has_function_privilege('anon','public.ejadwal_health_list_v1(text,date,date,text,integer)','EXECUTE') AS private_list;
SELECT relname,relrowsecurity AS rls_enabled FROM pg_class WHERE relnamespace='public'::regnamespace AND relname IN ('ejadwal_health_assessments','ejadwal_health_audit','ejadwal_daily_leave_receipts');
