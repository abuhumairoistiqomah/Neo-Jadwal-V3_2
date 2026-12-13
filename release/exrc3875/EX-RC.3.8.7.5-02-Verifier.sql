-- Read-only. Run after migration. All checks should be true.
select 'Bulk RPC exists' as check_name,to_regprocedure('public.ejadwal_import_temporary_classes_v1(jsonb,jsonb)') is not null as ok
union all select 'Authenticated execute',has_function_privilege('authenticated','public.ejadwal_import_temporary_classes_v1(jsonb,jsonb)','EXECUTE')
union all select 'Anon denied',not has_function_privilege('anon','public.ejadwal_import_temporary_classes_v1(jsonb,jsonb)','EXECUTE')
union all select 'ADMIN gate',position('current_user_has_role' in pg_get_functiondef('public.ejadwal_import_temporary_classes_v1(jsonb,jsonb)'::regprocedure))>0
union all select 'No JP0',position('a.period not between 1 and 6' in pg_get_functiondef('public.ejadwal_import_temporary_classes_v1(jsonb,jsonb)'::regprocedure))>0
union all select 'Dated publisher',position('ejadwal_publish_dated_schedule_import_v4' in pg_get_functiondef('public.ejadwal_import_temporary_classes_v1(jsonb,jsonb)'::regprocedure))>0
union all select 'Stale snapshot rejected',position('STALE_TEMPORARY_IMPORT' in pg_get_functiondef('public.ejadwal_import_temporary_classes_v1(jsonb,jsonb)'::regprocedure))>0;
