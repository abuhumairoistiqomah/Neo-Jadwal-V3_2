-- Read-only structural verifier (not end-to-end execution).
with checks as (select
 to_regprocedure('public.ejadwal_exam_log_day_v1(uuid,date)') is not null as log_exists,
 not has_function_privilege('anon','public.ejadwal_exam_log_day_v1(uuid,date)','EXECUTE') as log_private,
 has_function_privilege('authenticated','public.ejadwal_exam_log_day_v1(uuid,date)','EXECUTE') as staff_rpc_grant,
 position('current_user_is_staff' in pg_get_functiondef('public.ejadwal_exam_log_day_v1(uuid,date)'::regprocedure))>0 as staff_guard,
 position('review_flags' in pg_get_functiondef('public.ejadwal_exam_badal_day_v1(uuid,date)'::regprocedure))>0 as review_flags,
 position('Asia/Jakarta' in pg_get_functiondef('public.ejadwal_public_exam_schedule_v1(uuid,date,uuid,uuid,text)'::regprocedure))>0 as dated_contacts)
select case when log_exists and log_private and staff_rpc_grant and staff_guard and review_flags and dated_contacts then 'PASS' else 'FAIL' end as status,* from checks;
