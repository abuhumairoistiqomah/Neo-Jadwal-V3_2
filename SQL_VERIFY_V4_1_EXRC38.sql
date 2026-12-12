-- EX-RC.3.8 read-only; all rows should be true.
with f as (select to_regprocedure('public.ejadwal_publish_weekly_draft_v1(jsonb,jsonb)') as oid)
select 'weekly_draft_rpc_exists' as check_name, oid is not null as pass from f
union all select 'authenticated_can_execute',coalesce(has_function_privilege('authenticated',oid,'EXECUTE'),false) from f
union all select 'anon_cannot_execute',not coalesce(has_function_privilege('anon',oid,'EXECUTE'),true) from f
union all select 'admin_guard',coalesce(pg_get_functiondef(oid) like '%current_user_has_role(''ADMIN'')%',false) from f
union all select 'version_guard',coalesce(pg_get_functiondef(oid) like '%ejadwal_schedule_read_versions_v1() is distinct from p_version%',false) from f
union all select 'version_token_available',public.ejadwal_schedule_read_versions_v1() is not null
union all select 'previous_import_rpc_exists',to_regprocedure('public.ejadwal_publish_dated_schedule_import_v3(jsonb,jsonb,text,boolean,text)') is not null
union all select 'public_label_preserved',coalesce(pg_get_functiondef(oid) like '%public_import_reason%',false) from f
union all select 'audit_present',coalesce(pg_get_functiondef(oid) like '%WEEKLY_MULTI_EDIT%',false) from f;
