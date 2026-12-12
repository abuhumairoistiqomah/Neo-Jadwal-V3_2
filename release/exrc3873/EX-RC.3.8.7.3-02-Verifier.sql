-- Read-only. Run after migration. All checks should return true.
select 'RPC accepts JP1–6' as check_name, position('a.period not between 1 and 6' in pg_get_functiondef('public.ejadwal_create_temporary_class_v1(text,text,date,date,jsonb,jsonb)'::regprocedure))>0 as ok
union all select 'old required Homeroom removed',position('TEMPORARY_CLASS_JP0_REQUIRED' in pg_get_functiondef('public.ejadwal_create_temporary_class_v1(text,text,date,date,jsonb,jsonb)'::regprocedure))=0
union all select 'temporary-only JP0 guard',position('c.active_from is not null' in pg_get_functiondef('public.ejadwal_guard_temporary_no_jp0_v1()'::regprocedure))>0
union all select 'guard enabled',exists(select 1 from pg_trigger where tgrelid='public.schedule_incidentals'::regclass and tgname='trg_temporary_no_jp0_v1' and tgenabled<>'D')
union all select 'authenticated execute',has_function_privilege('authenticated','public.ejadwal_create_temporary_class_v1(text,text,date,date,jsonb,jsonb)','EXECUTE')
union all select 'anon denied',not has_function_privilege('anon','public.ejadwal_create_temporary_class_v1(text,text,date,date,jsonb,jsonb)','EXECUTE');
-- Informational only: pre-existing JP0 records are deliberately untouched.
select c.display_name,si.schedule_date,si.id from public.schedule_incidentals si join public.classes c on c.id=si.class_id where c.active_from is not null and si.period=0 and si.deleted_at is null and si.schedule_date >= (now() at time zone 'Asia/Jakarta')::date order by si.schedule_date,c.display_name;
