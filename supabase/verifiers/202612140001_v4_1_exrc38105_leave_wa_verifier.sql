-- Read-only verifier. All ok values should be true.
SELECT 'new RPC public callable' AS check_name,
  has_function_privilege('anon','public.ejadwal_submit_public_leave_wa_v1(text,date,text,text,text,jsonb,jsonb,jsonb,text)','EXECUTE')
  AND has_function_privilege('authenticated','public.ejadwal_submit_public_leave_wa_v1(text,date,text,text,text,jsonb,jsonb,jsonb,text)','EXECUTE') AS ok
UNION ALL SELECT 'raw v3 core not public',
  NOT has_function_privilege('anon','public.ejadwal_submit_public_leave_request_v3(text,date,text,text,text,jsonb,jsonb,jsonb)','EXECUTE')
  AND NOT has_function_privilege('authenticated','public.ejadwal_submit_public_leave_request_v3(text,date,text,text,text,jsonb,jsonb,jsonb)','EXECUTE')
UNION ALL SELECT 'staff approval not anonymous',
  NOT has_function_privilege('anon','public.ejadwal_submit_staff_leave_v320(text,date,text,text,text,jsonb,jsonb,jsonb,boolean,text,text)','EXECUTE')
UNION ALL SELECT 'legacy evidence guard remains enabled', EXISTS (
  SELECT 1 FROM pg_trigger WHERE tgrelid='public.leave_requests'::regclass AND tgname='ejadwal_leave_evidence_approval_guard' AND tgenabled<>'D')
UNION ALL SELECT 'private evidence bucket preserved', EXISTS (SELECT 1 FROM storage.buckets WHERE id='ejadwal-leave-evidence' AND public=false)
UNION ALL SELECT 'new RPC security definer', EXISTS (
  SELECT 1 FROM pg_proc WHERE oid='public.ejadwal_submit_public_leave_wa_v1(text,date,text,text,text,jsonb,jsonb,jsonb,text)'::regprocedure AND prosecdef)
UNION ALL SELECT 'new RPC has no approval call',
  position('ejadwal_decide_leave_request' IN pg_get_functiondef('public.ejadwal_submit_public_leave_wa_v1(text,date,text,text,text,jsonb,jsonb,jsonb,text)'::regprocedure))=0;
