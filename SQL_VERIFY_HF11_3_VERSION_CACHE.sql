-- Read-only: metadata/grants plus parity of wrapper vs sanitized V5.
-- Run as SQL Editor owner after migration. No mutation of business data.
with expected(table_name) as (values
 ('teachers'),('classes'),('rooms'),('schedule_master'),('schedule_master_teachers'),
 ('schedule_incidentals'),('schedule_incidental_teacher_overrides'),('academic_events'),('coverage_slots'),
 ('learning_tasks'),('task_resources'),('substitute_constraints')
), trigger_check as (
 select e.table_name, exists (
   select 1 from pg_catalog.pg_trigger t
   join pg_catalog.pg_class c on c.oid=t.tgrelid
   join pg_catalog.pg_namespace n on n.oid=c.relnamespace
   where n.nspname='public' and c.relname=e.table_name
     and t.tgname='ejadwal_cache_version_hf113' and not t.tgisinternal
     and t.tgenabled in ('O','A') and t.tgtype=60
     and t.tgfoid='public.ejadwal_touch_cache_version_v1()'::regprocedure
 ) as enabled
 from expected e
), versions as materialized (
 select public.ejadwal_schedule_read_versions_v1() as v
), wrapped as materialized (
 select public.ejadwal_public_schedule_versioned_snapshot_v1() as w
), baseline as materialized (
 select public.ejadwal_public_schedule_scope_v5(null::date,null::date,false) as b
), parity as (
 select coalesce(jsonb_agg(key order by key) filter (where not same),'[]'::jsonb) as mismatch_keys
 from (
   select k.key,
     case when jsonb_typeof(b->k.key)='array' and jsonb_typeof((w->'snapshot')->k.key)='array' then
       (select coalesce(jsonb_agg(x order by x),'[]'::jsonb) from jsonb_array_elements(b->k.key) x)
       = (select coalesce(jsonb_agg(x order by x),'[]'::jsonb) from jsonb_array_elements((w->'snapshot')->k.key) x)
     else (b->k.key) is not distinct from ((w->'snapshot')->k.key) end as same
   from baseline cross join wrapped
   cross join lateral (select jsonb_object_keys(b) as key union select jsonb_object_keys(w->'snapshot') as key) k
 ) q
), checks as (
 select (select count(*) from public.ejadwal_cache_versions) as token_rows,
        (select count(*) from trigger_check where enabled) as enabled_triggers,
        (select coalesce(jsonb_agg(table_name order by table_name) filter(where not enabled),'[]'::jsonb) from trigger_check) as missing_triggers,
        (select coalesce(jsonb_agg(e.table_name order by e.table_name),'[]'::jsonb) from expected e left join public.ejadwal_cache_versions v on v.table_name=e.table_name where v.version_token is null) as missing_tokens,
        (select relrowsecurity from pg_catalog.pg_class where oid='public.ejadwal_cache_versions'::regclass) as rls_enabled,
        not (has_table_privilege('anon','public.ejadwal_cache_versions','SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
          or has_table_privilege('authenticated','public.ejadwal_cache_versions','SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')) as table_private,
        not (has_function_privilege('anon','public.ejadwal_touch_cache_version_v1()','EXECUTE')
          or has_function_privilege('authenticated','public.ejadwal_touch_cache_version_v1()','EXECUTE')) as trigger_fn_private,
        (has_function_privilege('anon','public.ejadwal_schedule_read_versions_v1()','EXECUTE')
          and has_function_privilege('authenticated','public.ejadwal_schedule_read_versions_v1()','EXECUTE')
          and has_function_privilege('anon','public.ejadwal_public_schedule_versioned_snapshot_v1()','EXECUTE')
          and has_function_privilege('authenticated','public.ejadwal_public_schedule_versioned_snapshot_v1()','EXECUTE')) as read_grants_ok,
        coalesce((v->>'master') ~ '^[a-f0-9]{32}$' and (v->>'operational') ~ '^[a-f0-9]{32}$'
          and v->>'school_date' = ((now() at time zone 'Asia/Jakarta')::date)::text,false) as version_valid,
        (w->'version') is not distinct from v as wrapper_version_equal,
        mismatch_keys,
        pg_total_relation_size('public.ejadwal_cache_versions'::regclass) as version_table_bytes,
        octet_length(v::text) as version_json_bytes,
        octet_length(b::text) as v5_json_bytes,
        octet_length(w::text) as wrapped_json_bytes
 from versions cross join wrapped cross join baseline cross join parity
)
select case when token_rows=12 and enabled_triggers=12 and missing_tokens='[]'::jsonb
  and rls_enabled and table_private and trigger_fn_private and read_grants_ok and version_valid
  and wrapper_version_equal and mismatch_keys='[]'::jsonb then 'PASS' else 'REVIEW' end as status, checks.* from checks;
