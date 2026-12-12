-- Read-only verifier. Expected: all true.
select
 to_regprocedure('public.ejadwal_publish_dated_schedule_import_v3(jsonb,jsonb,text,boolean,text)') is not null as import_v3_exists,
 to_regprocedure('public.ejadwal_publish_dated_schedule_import_v2(jsonb,jsonb,text,boolean)') is not null as v2_retained,
 to_regprocedure('public.ejadwal_swap_dated_teachers_v1(date,jsonb)') is not null as swap_retained,
 exists(select 1 from information_schema.columns where table_schema='public' and table_name='schedule_incidentals' and column_name='public_import_reason') as public_label_column,
 coalesce(position('public_import_reason' in pg_get_functiondef(to_regprocedure('public.ejadwal_public_schedule_scope_v5(date,date,boolean)')))>0,false) as public_projection_label,
 coalesce(position('public_import_reason' in pg_get_functiondef(to_regprocedure('public.ejadwal_rollback_schedule_version_v1(uuid,text)')))>0,false) as rollback_label,
 coalesce(not has_function_privilege('anon',to_regprocedure('public.ejadwal_publish_dated_schedule_import_v3(jsonb,jsonb,text,boolean,text)'),'EXECUTE'),false) as anon_import_denied,
 coalesce(has_function_privilege('authenticated',to_regprocedure('public.ejadwal_publish_dated_schedule_import_v3(jsonb,jsonb,text,boolean,text)'),'EXECUTE'),false) as authenticated_import_available,
 exists(select 1 from pg_trigger where tgrelid='public.schedule_incidentals'::regclass and tgname='preserve_explicit_incidental_note' and not tgisinternal) as note_trigger;
