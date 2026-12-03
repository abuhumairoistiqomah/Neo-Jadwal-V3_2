-- HF11.3 integrated AFTER HF11.4. Transactional per-table invalidation tokens.
-- No business rows rewritten; no history or snapshots added.
begin;
create table if not exists public.ejadwal_cache_versions (
  table_name text primary key,
  version_token uuid not null default gen_random_uuid()
);
alter table public.ejadwal_cache_versions enable row level security;
revoke all on table public.ejadwal_cache_versions from public, anon, authenticated;

create or replace function public.ejadwal_touch_cache_version_v1()
returns trigger language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  if tg_table_schema <> 'public' then raise exception 'INVALID_CACHE_SOURCE'; end if;
  update public.ejadwal_cache_versions
  set version_token = gen_random_uuid() where table_name = tg_table_name;
  if not found then raise exception 'CACHE_VERSION_SOURCE_MISSING: %', tg_table_name; end if;
  return null;
end;
$$;
revoke all on function public.ejadwal_touch_cache_version_v1() from public, anon, authenticated;

-- Statement-level (including bulk writes and cascades); conservative invalidation
-- also on zero-row writes. A rolled-back write rolls back its token update.
do $$
declare t text;
begin
  foreach t in array array['teachers','classes','rooms','schedule_master','schedule_master_teachers',
    'schedule_incidentals','schedule_incidental_teacher_overrides','academic_events','coverage_slots',
    'learning_tasks','task_resources','substitute_constraints'] loop
    insert into public.ejadwal_cache_versions(table_name) values (t)
    on conflict (table_name) do update set version_token = gen_random_uuid();
    execute format('drop trigger if exists ejadwal_cache_version_hf113 on public.%I', t);
    execute format('create trigger ejadwal_cache_version_hf113 after insert or update or delete or truncate on public.%I for each statement execute function public.ejadwal_touch_cache_version_v1()', t);
  end loop;
end $$;

-- Public only receives two opaque group fingerprints and the school date.
-- Tokens are not authorization credentials and reveal no rows, names or reasons.
create or replace function public.ejadwal_schedule_read_versions_v1()
returns jsonb language sql stable security definer
set search_path = pg_catalog, public, pg_temp
as $$
  select case when count(*) = 12 then jsonb_build_object(
    'master', md5(string_agg(version_token::text, ',' order by table_name) filter (where table_name in ('teachers','classes','rooms','schedule_master','schedule_master_teachers'))),
    'operational', md5(string_agg(version_token::text, ',' order by table_name) filter (where table_name in ('schedule_incidentals','schedule_incidental_teacher_overrides','academic_events','coverage_slots','learning_tasks','task_resources','substitute_constraints'))),
    'school_date', (now() at time zone 'Asia/Jakarta')::date
  ) else null end
  from public.ejadwal_cache_versions
  where table_name in ('teachers','classes','rooms','schedule_master','schedule_master_teachers',
    'schedule_incidentals','schedule_incidental_teacher_overrides','academic_events','coverage_slots',
    'learning_tasks','task_resources','substitute_constraints');
$$;
revoke all on function public.ejadwal_schedule_read_versions_v1() from public;
grant execute on function public.ejadwal_schedule_read_versions_v1() to anon, authenticated, service_role;
-- One stable SQL statement: the snapshot and token see the same MVCC snapshot.
-- Delegate exclusively to the existing sanitized public V5 projection.
create or replace function public.ejadwal_public_schedule_versioned_snapshot_v1()
returns jsonb language sql stable security invoker
set search_path = pg_catalog, public, pg_temp
as $$
  select jsonb_build_object(
    'version', public.ejadwal_schedule_read_versions_v1(),
    'snapshot', public.ejadwal_public_schedule_scope_v5(null::date,null::date,false)
  );
$$;
revoke all on function public.ejadwal_public_schedule_versioned_snapshot_v1() from public;
grant execute on function public.ejadwal_public_schedule_versioned_snapshot_v1() to anon, authenticated, service_role;
commit;
