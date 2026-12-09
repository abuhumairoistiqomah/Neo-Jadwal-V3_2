-- Read-only. Both RPC rows should have all checks true.
WITH f(signature) AS (VALUES ('public.ejadwal_exam_multi_day_v1(uuid,date)'),('public.ejadwal_exam_multi_save_v1(uuid,timestamptz,date,jsonb,boolean)')), p AS (SELECT signature,to_regprocedure(signature) oid FROM f)
SELECT signature,oid IS NOT NULL AS exists_rpc,coalesce(has_function_privilege('authenticated',oid,'EXECUTE'),false) AS authenticated_allowed,coalesce(NOT has_function_privilege('anon',oid,'EXECUTE'),false) AS anon_denied,
coalesce((SELECT prosecdef FROM pg_proc WHERE pg_proc.oid=p.oid),false) AS security_definer,
coalesce(CASE WHEN signature LIKE '%multi_save%' THEN strpos(pg_get_functiondef(oid),'current_user_is_staff()')>0 AND strpos(pg_get_functiondef(oid),'ejadwal_exam_swap_supervisors_v1')>0 AND strpos(pg_get_functiondef(oid),'ejadwal_exam_maintain_v1')>0 ELSE strpos(pg_get_functiondef(oid),'ejadwal_exam_edit_day_v1')>0 END,false) AS reuses_guards FROM p;
