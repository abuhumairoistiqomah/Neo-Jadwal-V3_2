-- Read-only. Every ok value must be true after 202612230001.
select 'anon_cannot_prune_versions' as check_name,
  not has_function_privilege('anon','public.ejadwal_prune_schedule_versions_v1(integer,integer,boolean)','EXECUTE') as ok
union all select 'signed_in_prune_still_available_admin_checked',
  has_function_privilege('authenticated','public.ejadwal_prune_schedule_versions_v1(integer,integer,boolean)','EXECUTE')
union all select 'snapshot_v1_private',
  not has_function_privilege('anon','public.ejadwal_schedule_snapshot_v1()','EXECUTE')
  and not has_function_privilege('authenticated','public.ejadwal_schedule_snapshot_v1()','EXECUTE')
union all select 'snapshot_v2_private',
  not has_function_privilege('anon','public.ejadwal_schedule_snapshot_v2()','EXECUTE')
  and not has_function_privilege('authenticated','public.ejadwal_schedule_snapshot_v2()','EXECUTE')
union all select 'task_sync_private',
  not has_function_privilege('anon','public.ejadwal_sync_leave_task_to_coverage(uuid,smallint)','EXECUTE')
  and not has_function_privilege('authenticated','public.ejadwal_sync_leave_task_to_coverage(uuid,smallint)','EXECUTE')
union all select 'versioning_trigger_runs_as_owner',
  coalesce((select bool_and(p.prosecdef) from pg_proc p
    where p.pronamespace='public'::regnamespace and p.proname='ejadwal_finalize_schedule_version_v2'), false)
union all select 'public_schedule_still_available',
  has_function_privilege('anon','public.ejadwal_public_schedule_scope_v5(date,date,boolean)','EXECUTE');
