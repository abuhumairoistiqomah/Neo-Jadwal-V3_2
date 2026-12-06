with checks as (select
 to_regprocedure('public.ejadwal_exam_analytics_v1(uuid,date)') is not null as analytics_exists,
 not has_function_privilege('anon','public.ejadwal_exam_analytics_v1(uuid,date)','execute') as anon_denied,
 has_function_privilege('authenticated','public.ejadwal_exam_analytics_v1(uuid,date)','execute') as authenticated_allowed,
 position('current_user_is_staff()' in pg_get_functiondef('public.ejadwal_exam_analytics_v1(uuid,date)'::regprocedure))>0 as staff_guard,
 position('session_code<>''HR''' in pg_get_functiondef('public.ejadwal_exam_analytics_v1(uuid,date)'::regprocedure))>0 as excludes_hr,
 position('ejadwal_exam_effective_v1' in pg_get_functiondef('public.ejadwal_exam_analytics_v1(uuid,date)'::regprocedure))>0 as uses_effective,
 position('record' in pg_get_functiondef('public.ejadwal_exam_log_day_v1(uuid,date)'::regprocedure))>0 as editable_log,
 not has_function_privilege('anon','public.ejadwal_exam_log_day_v1(uuid,date)','execute') as log_private)
select case when analytics_exists and anon_denied and authenticated_allowed and staff_guard and excludes_hr and uses_effective and editable_log and log_private then 'PASS' else 'FAIL' end status,* from checks;
