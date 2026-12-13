-- Read-only verifier; all rows must be true.
select 'date columns' as check_name, count(*)=2 as ok from information_schema.columns where table_schema='public' and table_name='classes' and column_name in ('active_from','active_until')
union all select 'date constraint',exists(select 1 from pg_constraint where conrelid='public.classes'::regclass and conname='classes_temporary_window_ck')
union all select 'create RPC',to_regprocedure('public.ejadwal_create_temporary_class_v1(text,text,date,date,jsonb,jsonb)') is not null
union all select 'authenticated execute',has_function_privilege('authenticated','public.ejadwal_create_temporary_class_v1(text,text,date,date,jsonb,jsonb)','EXECUTE')
union all select 'anon denied',not has_function_privilege('anon','public.ejadwal_create_temporary_class_v1(text,text,date,date,jsonb,jsonb)','EXECUTE')
union all select 'JP0 guard',position('TEMPORARY_CLASS_JP0_REQUIRED' in pg_get_functiondef('public.ejadwal_create_temporary_class_v1(text,text,date,date,jsonb,jsonb)'::regprocedure))>0
union all select 'date guard triggers',count(*)=3 from pg_trigger where tgname in ('trg_temporary_class_master_v1','trg_temporary_class_incidental_v1','trg_temporary_class_calendar_v1') and tgenabled<>'D'
union all select 'public class metadata',position('active_from,active_until' in pg_get_functiondef('public.ejadwal_public_schedule_scope_v5(date,date,boolean)'::regprocedure))>0
union all select 'no recurring temporary lessons',not exists(select 1 from public.schedule_master m join public.classes c on c.id=m.class_id where c.active_from is not null and m.is_active and m.deleted_at is null);
