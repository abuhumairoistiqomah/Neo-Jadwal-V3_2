-- Read-only structural checks; run after EX03B.1 migration.
with f as (select pg_get_functiondef('public.ejadwal_exam_maintain_v1(uuid,timestamptz,text,jsonb)'::regprocedure) as body),
checks as (select
 position('acknowledge_session_time_change' in body)>0 and position('Confirm session time change with active leave' in body)>0 and position('Session has active leave; resolve it before changing time' in body)=0 as confirmation_guard,
 position('Overlapping exam sessions' in body)>0 and position('Invalid session time' in body)>0 as time_guards,
 position('Session has active duties or leave history; cannot archive' in body)>0 and position('Original teacher has active leave' in body)>0 as history_guards,
 position('current_user_is_staff()' in body)>0 and position('e.updated_at is distinct from p_expected_updated_at' in body)>0 and position('for update' in lower(body))>0 as staff_version_guard,
 position('before_data,after_data' in body)>0 as audit_guard,
 not has_function_privilege('anon','public.ejadwal_exam_maintain_v1(uuid,timestamptz,text,jsonb)','EXECUTE') and has_function_privilege('authenticated','public.ejadwal_exam_maintain_v1(uuid,timestamptz,text,jsonb)','EXECUTE') as grants_ok
 from f)
select case when confirmation_guard and time_guards and history_guards and staff_version_guard and audit_guard and grants_ok then 'PASS' else 'FAIL' end as status,* from checks;
