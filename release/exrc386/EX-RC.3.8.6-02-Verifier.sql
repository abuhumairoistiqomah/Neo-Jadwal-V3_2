-- Read-only verifier. Every pass should be true.
with f as (select to_regprocedure('public.ejadwal_publish_dated_schedule_import_v4(jsonb,jsonb,text,boolean,text,text)') imp,to_regprocedure('public.ejadwal_clear_dated_rooms_v1(jsonb)') clr,to_regprocedure('public.ejadwal_publish_weekly_draft_v1(jsonb,jsonb)') wk,to_regprocedure('public.ejadwal_public_schedule_scope_v5(date,date,boolean)') pub,to_regprocedure('public.ejadwal_room_conflicts_rc17(text,date,time,time,uuid)') conf,to_regprocedure('public.ejadwal_rollback_schedule_version_v1(uuid,text)') rb)
select 'explicit_clear_column' check_name,exists(select 1 from information_schema.columns where table_schema='public' and table_name='schedule_incidentals' and column_name='override_room_cleared' and data_type='boolean' and is_nullable='NO' and column_default='false') pass
union all select 'new_import_rpc',imp is not null from f
union all select 'room_only_rpc',clr is not null from f
union all select 'authenticated_execute',coalesce(has_function_privilege('authenticated',imp,'EXECUTE') and has_function_privilege('authenticated',clr,'EXECUTE'),false) from f
union all select 'anon_denied',not coalesce(has_function_privilege('anon',imp,'EXECUTE') or has_function_privilege('anon',clr,'EXECUTE'),true) from f
union all select 'admin_guard',coalesce(pg_get_functiondef(imp) like '%current_user_has_role(''ADMIN'')%' and pg_get_functiondef(clr) like '%current_user_has_role(''ADMIN'')%',false) from f
union all select 'weekly_preserves_room',coalesce(pg_get_functiondef(wk) like '%override_room_cleared%',false) from f
union all select 'public_projection',coalesce(pg_get_functiondef(pub) like '%override_room_cleared%',false) from f
union all select 'room_conflict_resolver',coalesce(pg_get_functiondef(conf) like '%override_room_cleared%',false) from f
union all select 'rollback_preserves_room',coalesce(pg_get_functiondef(rb) like '%override_room_cleared = excluded.override_room_cleared%',false) from f
union all select 'set_room_trigger',exists(select 1 from pg_trigger where tgrelid='public.schedule_incidentals'::regclass and tgname='trg_ejadwal_normalize_incidental_room_v1' and tgenabled<>'D')
union all select 'legacy_import_unchanged_signature',to_regprocedure('public.ejadwal_publish_dated_schedule_import_v3(jsonb,jsonb,text,boolean,text)') is not null;
