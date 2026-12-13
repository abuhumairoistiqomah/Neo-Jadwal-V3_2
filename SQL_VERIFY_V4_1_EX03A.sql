-- Read only; structural verification, not runtime authorization test.
with checks as (select
 (select relrowsecurity from pg_class where oid='public.ejadwal_exam_leave_requests'::regclass) as rls_enabled,
 not has_table_privilege('anon','public.ejadwal_exam_leave_requests','SELECT') and not has_table_privilege('authenticated','public.ejadwal_exam_leave_requests','SELECT') and not has_table_privilege('anon','public.ejadwal_exam_leave_requests','INSERT') and not has_table_privilege('authenticated','public.ejadwal_exam_leave_requests','UPDATE') as private_table,
 has_function_privilege('anon','public.ejadwal_submit_exam_leave_v1(uuid,uuid,date,text[],text,text)','EXECUTE') as public_submit,
 not has_function_privilege('anon','public.ejadwal_list_exam_leave_v1(uuid,integer)','EXECUTE') and not has_function_privilege('anon','public.ejadwal_decide_exam_leave_v1(uuid,text,text)','EXECUTE') as anon_staff_denied,
 has_function_privilege('authenticated','public.ejadwal_list_exam_leave_v1(uuid,integer)','EXECUTE') and has_function_privilege('authenticated','public.ejadwal_decide_exam_leave_v1(uuid,text,text)','EXECUTE') as staff_rpc_grants,
 position('current_user_is_staff' in pg_get_functiondef('public.ejadwal_decide_exam_leave_v1(uuid,text,text)'::regprocedure))>0 and position('current_user_is_staff' in pg_get_functiondef('public.ejadwal_list_exam_leave_v1(uuid,integer)'::regprocedure))>0 as staff_guards,
 position('sessions' in pg_get_functiondef('public.ejadwal_public_exam_directory_v1(uuid)'::regprocedure))>0 as calendar_projection,
 position('leave_approved' in pg_get_functiondef('public.ejadwal_public_exam_schedule_v1(uuid,date,uuid,uuid,text)'::regprocedure))>0 as leave_projection)
select case when rls_enabled and private_table and public_submit and anon_staff_denied and staff_rpc_grants and staff_guards and calendar_projection and leave_projection then 'PASS' else 'FAIL' end as status,* from checks;
