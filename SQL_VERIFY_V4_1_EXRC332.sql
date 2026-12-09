-- Read-only verifier. All columns should be true.
WITH f AS (SELECT to_regprocedure('public.ejadwal_list_exam_leave_v2(uuid,integer,boolean)') AS oid)
SELECT oid IS NOT NULL AS rpc_exists,
 coalesce(has_function_privilege('authenticated',oid,'EXECUTE'),false) AS authenticated_allowed,
 coalesce(NOT has_function_privilege('anon',oid,'EXECUTE'),false) AS anon_denied,
 coalesce((SELECT prosecdef FROM pg_proc WHERE pg_proc.oid=f.oid),false) AS security_definer,
 coalesce(strpos(pg_get_functiondef(oid),'current_user_is_staff()')>0,false) AS staff_guard,
 coalesce(strpos(pg_get_functiondef(oid),$q$p_include_past or l.exam_date >= (now() at time zone 'Asia/Jakarta')::date$q$)>0,false) AS wib_date_filter,
 coalesce(strpos(pg_get_functiondef(oid),'p_include_past or l.exam_date') < strpos(pg_get_functiondef(oid),'limit 50 offset p_offset'),false) AS filter_before_pagination,
 to_regprocedure('public.ejadwal_list_exam_leave_v1(uuid,integer)') IS NOT NULL AS legacy_preserved
FROM f;
