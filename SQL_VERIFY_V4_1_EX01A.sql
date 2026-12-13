-- Read-only structural verification. Run after migration.
with checks as (
 select
  coalesce((select relrowsecurity from pg_class where oid=to_regclass('public.ejadwal_exam_events')),false) as rls_enabled,
  exists(select 1 from pg_policies where schemaname='public' and tablename='ejadwal_exam_events' and policyname='ex01a_staff_read' and cmd='SELECT' and qual like '%current_user_is_staff%') as staff_read_policy,
  not has_table_privilege('anon','public.ejadwal_exam_events','SELECT') as anon_read_denied,
  not (has_table_privilege('authenticated','public.ejadwal_exam_events','INSERT') or has_table_privilege('authenticated','public.ejadwal_exam_events','UPDATE') or has_table_privilege('authenticated','public.ejadwal_exam_events','DELETE')) as direct_write_denied,
  not has_function_privilege('anon','public.ejadwal_save_exam_draft_v1(uuid,text,date,date,timestamptz)','EXECUTE') as anon_rpc_denied,
  has_function_privilege('authenticated','public.ejadwal_save_exam_draft_v1(uuid,text,date,date,timestamptz)','EXECUTE') as staff_guarded_rpc_grant,
  exists(select 1 from pg_proc where oid=to_regprocedure('public.ejadwal_save_exam_draft_v1(uuid,text,date,date,timestamptz)') and prosecdef and prosrc like '%current_user_is_staff%' and prosrc like '%updated_at=p_expected_updated_at%' and prosrc like '%status=''DRAFT''%') as guarded_draft_rpc
)
select case when rls_enabled and staff_read_policy and anon_read_denied and direct_write_denied and anon_rpc_denied and staff_guarded_rpc_grant and guarded_draft_rpc then 'PASS' else 'FAIL' end as status,* from checks;
