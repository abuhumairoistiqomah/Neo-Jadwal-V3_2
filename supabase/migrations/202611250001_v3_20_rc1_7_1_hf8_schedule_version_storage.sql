-- =============================================================================
-- E-Jadwal V3.20 RC1.7.1 HF8 — Schedule Version Storage Diet
-- -----------------------------------------------------------------------------
-- Problem (V3.13.6 .. HF7.5):
--   * Every schedule-changing audit row stored a FULL copy of the whole schedule
--     (all master rows, all incidentals, all calendar rows) in schedule_versions.
--   * The copy also included every soft-deleted row, so each import
--     (REPLACE_ACTIVE soft-deletes ~all master rows and inserts new ones) makes
--     every future snapshot bigger. Total storage grows ~quadratically.
--   * Inside one transaction, every extra audit row re-computed the full
--     snapshot and rewrote the same row (dead TOAST bloat + timeouts 57014).
--   * No retention: versions were never deleted.
--
-- This migration:
--   1. ejadwal_schedule_snapshot_v2(): same JSON shape, but without
--      soft-deleted schedule_master / schedule_incidentals rows (and their
--      teacher rows). Calendar rows (ACTIVE/INACTIVE) are kept as before.
--   2. The audit trigger no longer computes the snapshot. It inserts a small
--      placeholder row once per transaction; a DEFERRED constraint trigger
--      computes the snapshot exactly once at COMMIT.
--   3. If the new snapshot is identical to the previous version, the new
--      version row is discarded (no duplicate checkpoints).
--   4. metadata keeps audit_id/request_id/after_data (before_data stays in audit_logs).
--   5. Rollback keeps working with old (fat) and new (slim) snapshots, and now
--      also restores dated time overrides + copied_from_incidental_id.
--   6. ejadwal_prune_schedule_versions_v1(): retention, dry-run by default.
--
-- This migration does NOT delete anything. Pruning is a separate, explicit step
-- (see bottom of file / HF8 notes). Apply in STAGING first.
-- =============================================================================
begin;

alter table public.schedule_versions
  add column if not exists snapshot_hash text null;

-- 1. Slim canonical snapshot ---------------------------------------------------
create or replace function public.ejadwal_schedule_snapshot_v2()
returns jsonb
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select jsonb_build_object(
    'schema_version', 2,
    'captured_at', now(),
    'schedule_master', coalesce((
      select jsonb_agg(to_jsonb(sm) order by sm.id)
      from public.schedule_master sm
      where sm.deleted_at is null
    ), '[]'::jsonb),
    'schedule_master_teachers', coalesce((
      select jsonb_agg(to_jsonb(smt) order by smt.schedule_id, smt.position)
      from public.schedule_master_teachers smt
      join public.schedule_master sm on sm.id = smt.schedule_id
      where sm.deleted_at is null
    ), '[]'::jsonb),
    'schedule_incidentals', coalesce((
      select jsonb_agg(to_jsonb(si) order by si.id)
      from public.schedule_incidentals si
      where si.deleted_at is null
    ), '[]'::jsonb),
    'schedule_incidental_teacher_overrides', coalesce((
      select jsonb_agg(to_jsonb(ito) order by ito.incidental_id, ito.position)
      from public.schedule_incidental_teacher_overrides ito
      join public.schedule_incidentals si on si.id = ito.incidental_id
      where si.deleted_at is null
    ), '[]'::jsonb),
    'academic_events', coalesce((
      select jsonb_agg(to_jsonb(ae) order by ae.id)
      from public.academic_events ae
    ), '[]'::jsonb)
  );
$$;

revoke all on function public.ejadwal_schedule_snapshot_v2() from public;

-- 2. Audit trigger: register the version, do NOT build the snapshot here ------
create or replace function public.ejadwal_capture_schedule_version_from_audit_v1()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_txid bigint := txid_current();
  v_relevant boolean;
begin
  if current_setting('ejadwal.calendar_bulk_mode', true) = 'on'
    and new.action like 'OPERATIONAL_RULE_%'
    and upper(coalesce(new.entity_type, '')) = 'ACADEMIC_EVENTS'
  then
    return new;
  end if;

  v_relevant := new.action in (
    'SCHEDULE_MASTER_QUICK_EDIT',
    'SCHEDULE_INCIDENTAL_INSERT',
    'SCHEDULE_INCIDENTAL_UPDATE',
    'SCHEDULE_INCIDENTAL_DELETE',
    'SCHEDULE_IMPORT_PUBLISH',
    'SYAIKH_ROTATION_IMPORT_PUBLISH',
    'SCHEDULE_VERSION_ROLLBACK',
    'ACADEMIC_EVENT_GROUP_PUBLISH',
    'ACADEMIC_EVENT_GROUP_STATUS'
  ) or (
    new.action like 'OPERATIONAL_RULE_%'
    and upper(coalesce(new.entity_type, '')) = 'ACADEMIC_EVENTS'
  );
  if not v_relevant then return new; end if;

  -- Placeholder row; snapshot is filled once at COMMIT by the deferred trigger.
  -- Later audits in the same transaction only update the small label columns
  -- (same "last action wins" behaviour as before).
  insert into public.schedule_versions(
    txid, source_action, source_entity_type, source_entity_id,
    actor_user_id, metadata, snapshot, created_at
  ) values (
    v_txid, new.action, new.entity_type, new.entity_id,
    new.actor_user_id,
    -- after_data is kept: ScheduleControlCenter.tsx (metadataSummary) reads
    -- metadata.after_data for import counts, rollback target and reason.
    -- It is one small row/summary; only before_data is dropped.
    jsonb_build_object('audit_id', new.id, 'request_id', new.request_id, 'after_data', new.after_data),
    '{}'::jsonb, new.created_at
  )
  on conflict (txid) do update
    set source_action = excluded.source_action,
        source_entity_type = excluded.source_entity_type,
        source_entity_id = excluded.source_entity_id,
        actor_user_id = coalesce(excluded.actor_user_id, public.schedule_versions.actor_user_id),
        metadata = excluded.metadata,
        created_at = excluded.created_at;
  return new;
end;
$$;

revoke all on function public.ejadwal_capture_schedule_version_from_audit_v1() from public;

-- 3. Deferred finaliser: one snapshot per transaction, skip duplicates -------
create or replace function public.ejadwal_finalize_schedule_version_v2()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_current record;
  v_snapshot jsonb;
  v_hash text;
  v_prev_hash text;
begin
  select sv.id, sv.version_no, sv.source_action, sv.snapshot
    into v_current
  from public.schedule_versions sv
  where sv.id = new.id;

  -- Row already finalised/removed, or written with a real snapshot by an older
  -- code path (e.g. baseline insert): nothing to do.
  if v_current.id is null or v_current.snapshot <> '{}'::jsonb then
    return null;
  end if;

  v_snapshot := public.ejadwal_schedule_snapshot_v2();
  v_hash := md5((v_snapshot - 'captured_at')::text);

  select sv.snapshot_hash
    into v_prev_hash
  from public.schedule_versions sv
  where sv.version_no < v_current.version_no
  order by sv.version_no desc
  limit 1;

  if v_prev_hash is not null
     and v_prev_hash = v_hash
     and v_current.source_action <> 'SCHEDULE_VERSION_ROLLBACK'
  then
    -- Nothing in the canonical schedule changed: do not store another copy.
    delete from public.schedule_versions where id = v_current.id;
  else
    update public.schedule_versions
       set snapshot = v_snapshot,
           snapshot_hash = v_hash
     where id = v_current.id;
  end if;

  return null;
end;
$$;

revoke all on function public.ejadwal_finalize_schedule_version_v2() from public;

drop trigger if exists finalize_schedule_version_v2 on public.schedule_versions;
create constraint trigger finalize_schedule_version_v2
after insert on public.schedule_versions
deferrable initially deferred
for each row execute function public.ejadwal_finalize_schedule_version_v2();

-- 4. Rollback: compatible with slim snapshots (+ restores newer columns) -----
create or replace function public.ejadwal_rollback_schedule_version_v1(
  p_version_id uuid,
  p_reason text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_actor uuid := auth.uid();
  v_snapshot jsonb;
  v_target_no bigint;
  v_before_version uuid;
  v_before_no bigint;
  v_master_count integer := 0;
  v_incidental_count integer := 0;
  v_calendar_count integer := 0;
  r record;
begin
  if v_actor is null or not public.current_user_has_role('ADMIN') then
    raise exception 'ADMIN_REQUIRED';
  end if;

  select sv.snapshot, sv.version_no
    into v_snapshot, v_target_no
  from public.schedule_versions sv
  where sv.id = p_version_id;

  if v_snapshot is null then
    raise exception 'SCHEDULE_VERSION_NOT_FOUND';
  end if;

  select sv.id, sv.version_no
    into v_before_version, v_before_no
  from public.schedule_versions sv
  order by sv.version_no desc
  limit 1;

  perform set_config('ejadwal.rollback_mode', 'on', true);

  -- Rows created after the target version are retained historically but disabled.
  update public.schedule_master sm
     set is_active = false,
         deleted_at = coalesce(sm.deleted_at, now()),
         deleted_by = coalesce(sm.deleted_by, v_actor),
         updated_at = now()
   where not exists (
     select 1
     from jsonb_array_elements(coalesce(v_snapshot->'schedule_master', '[]'::jsonb)) x
     where (x->>'id')::uuid = sm.id
   );

  for r in
    select * from jsonb_to_recordset(coalesce(v_snapshot->'schedule_master', '[]'::jsonb)) as x(
      id uuid,
      class_id uuid,
      day_of_week smallint,
      period smallint,
      start_time time without time zone,
      end_time time without time zone,
      subject text,
      room_id text,
      is_combined boolean,
      other_teachers_supervise boolean,
      special_note text,
      is_active boolean,
      legacy_row_id text,
      created_at timestamptz,
      updated_at timestamptz,
      deleted_at timestamptz,
      deleted_by uuid,
      class_mode text
    )
  loop
    insert into public.schedule_master(
      id, class_id, day_of_week, period, start_time, end_time, subject, room_id,
      is_combined, other_teachers_supervise, special_note, is_active, legacy_row_id,
      created_at, updated_at, deleted_at, deleted_by, class_mode
    ) values (
      r.id, r.class_id, r.day_of_week, r.period, r.start_time, r.end_time, r.subject, r.room_id,
      coalesce(r.is_combined, false), coalesce(r.other_teachers_supervise, false), r.special_note,
      coalesce(r.is_active, true), r.legacy_row_id, coalesce(r.created_at, now()), now(),
      r.deleted_at, r.deleted_by, coalesce(r.class_mode, case when r.is_combined then 'COMBINED' else 'NORMAL' end)
    )
    on conflict (id) do update
      set class_id = excluded.class_id,
          day_of_week = excluded.day_of_week,
          period = excluded.period,
          start_time = excluded.start_time,
          end_time = excluded.end_time,
          subject = excluded.subject,
          room_id = excluded.room_id,
          is_combined = excluded.is_combined,
          other_teachers_supervise = excluded.other_teachers_supervise,
          special_note = excluded.special_note,
          is_active = excluded.is_active,
          legacy_row_id = excluded.legacy_row_id,
          updated_at = now(),
          deleted_at = excluded.deleted_at,
          deleted_by = excluded.deleted_by,
          class_mode = excluded.class_mode;
    v_master_count := v_master_count + 1;
  end loop;

  -- V3.20 HF8: only replace teacher rows of schedules that exist in the snapshot.
  -- Teacher rows of schedules absent from the snapshot are left as history
  -- (those schedules are soft-deleted above), so slim snapshots stay safe.
  delete from public.schedule_master_teachers smt
   where exists (
     select 1
     from jsonb_array_elements(coalesce(v_snapshot->'schedule_master', '[]'::jsonb)) x
     where (x->>'id')::uuid = smt.schedule_id
   );
  insert into public.schedule_master_teachers(schedule_id, position, teacher_id, teacher_name_snapshot, created_at)
  select schedule_id, position, teacher_id, coalesce(teacher_name_snapshot, ''), coalesce(created_at, now())
  from jsonb_to_recordset(coalesce(v_snapshot->'schedule_master_teachers', '[]'::jsonb)) as x(
    schedule_id uuid,
    position smallint,
    teacher_id uuid,
    teacher_name_snapshot text,
    created_at timestamptz
  );

  update public.schedule_incidentals si
     set deleted_at = coalesce(si.deleted_at, now()),
         deleted_by = coalesce(si.deleted_by, v_actor),
         updated_at = now()
   where not exists (
     select 1
     from jsonb_array_elements(coalesce(v_snapshot->'schedule_incidentals', '[]'::jsonb)) x
     where (x->>'id')::uuid = si.id
   );

  for r in
    select * from jsonb_to_recordset(coalesce(v_snapshot->'schedule_incidentals', '[]'::jsonb)) as x(
      id uuid,
      schedule_date date,
      class_id uuid,
      period smallint,
      kind text,
      override_subject text,
      override_room_id text,
      override_is_combined boolean,
      override_special_note text,
      reason text,
      incidental_type text,
      legacy_row_id text,
      created_at timestamptz,
      updated_at timestamptz,
      deleted_at timestamptz,
      deleted_by uuid,
      override_class_mode text,
      override_start_time time without time zone,
      override_end_time time without time zone,
      copied_from_incidental_id uuid
    )
  loop
    insert into public.schedule_incidentals(
      id, schedule_date, class_id, period, kind, override_subject, override_room_id,
      override_is_combined, override_special_note, reason, incidental_type, legacy_row_id,
      created_at, updated_at, deleted_at, deleted_by, override_class_mode,
      override_start_time, override_end_time, copied_from_incidental_id
    ) values (
      r.id, r.schedule_date, r.class_id, r.period, coalesce(r.kind, 'OVERRIDE'), r.override_subject,
      r.override_room_id, r.override_is_combined, r.override_special_note, r.reason, r.incidental_type,
      r.legacy_row_id, coalesce(r.created_at, now()), now(), r.deleted_at, r.deleted_by, r.override_class_mode,
      r.override_start_time, r.override_end_time, r.copied_from_incidental_id
    )
    on conflict (id) do update
      set schedule_date = excluded.schedule_date,
          class_id = excluded.class_id,
          period = excluded.period,
          kind = excluded.kind,
          override_subject = excluded.override_subject,
          override_room_id = excluded.override_room_id,
          override_is_combined = excluded.override_is_combined,
          override_special_note = excluded.override_special_note,
          reason = excluded.reason,
          incidental_type = excluded.incidental_type,
          legacy_row_id = excluded.legacy_row_id,
          updated_at = now(),
          deleted_at = excluded.deleted_at,
          deleted_by = excluded.deleted_by,
          override_class_mode = excluded.override_class_mode,
          override_start_time = excluded.override_start_time,
          override_end_time = excluded.override_end_time,
          copied_from_incidental_id = excluded.copied_from_incidental_id;
    v_incidental_count := v_incidental_count + 1;
  end loop;

  delete from public.schedule_incidental_teacher_overrides ito
   where exists (
     select 1
     from jsonb_array_elements(coalesce(v_snapshot->'schedule_incidentals', '[]'::jsonb)) x
     where (x->>'id')::uuid = ito.incidental_id
   );
  insert into public.schedule_incidental_teacher_overrides(
    incidental_id, position, action, teacher_id, teacher_name_snapshot, created_at
  )
  select incidental_id, position, coalesce(action, 'SET'), teacher_id, teacher_name_snapshot, coalesce(created_at, now())
  from jsonb_to_recordset(coalesce(v_snapshot->'schedule_incidental_teacher_overrides', '[]'::jsonb)) as x(
    incidental_id uuid,
    position smallint,
    action text,
    teacher_id uuid,
    teacher_name_snapshot text,
    created_at timestamptz
  );

  delete from public.academic_events ae
   where not exists (
     select 1
     from jsonb_array_elements(coalesce(v_snapshot->'academic_events', '[]'::jsonb)) x
     where (x->>'id')::uuid = ae.id
   );

  for r in
    select * from jsonb_to_recordset(coalesce(v_snapshot->'academic_events', '[]'::jsonb)) as x(
      id uuid,
      legacy_event_code text,
      date_start date,
      date_end date,
      event_name text,
      event_type text,
      scope text,
      class_id uuid,
      period_start smallint,
      period_end smallint,
      status text,
      created_at timestamptz,
      updated_at timestamptz,
      admin_group_code text
    )
  loop
    insert into public.academic_events(
      id, legacy_event_code, date_start, date_end, event_name, event_type, scope, class_id,
      period_start, period_end, status, created_at, updated_at, admin_group_code
    ) values (
      r.id, r.legacy_event_code, r.date_start, r.date_end, r.event_name, r.event_type,
      coalesce(r.scope, 'ALL'), r.class_id, r.period_start, r.period_end, coalesce(r.status, 'ACTIVE'),
      coalesce(r.created_at, now()), now(), r.admin_group_code
    )
    on conflict (id) do update
      set legacy_event_code = excluded.legacy_event_code,
          date_start = excluded.date_start,
          date_end = excluded.date_end,
          event_name = excluded.event_name,
          event_type = excluded.event_type,
          scope = excluded.scope,
          class_id = excluded.class_id,
          period_start = excluded.period_start,
          period_end = excluded.period_end,
          status = excluded.status,
          updated_at = now(),
          admin_group_code = excluded.admin_group_code;
    v_calendar_count := v_calendar_count + 1;
  end loop;

  perform set_config('ejadwal.rollback_mode', 'off', true);

  insert into public.audit_logs(actor_user_id, action, entity_type, entity_id, before_data, after_data)
  values (
    v_actor,
    'SCHEDULE_VERSION_ROLLBACK',
    'SCHEDULE_VERSION',
    p_version_id::text,
    jsonb_build_object('previous_version_id', v_before_version, 'previous_version_no', v_before_no),
    jsonb_build_object(
      'rolled_back_to_version_id', p_version_id,
      'rolled_back_to_version_no', v_target_no,
      'reason', nullif(trim(coalesce(p_reason, '')), ''),
      'master_rows_restored', v_master_count,
      'incidentals_restored', v_incidental_count,
      'academic_events_restored', v_calendar_count
    )
  );

  return jsonb_build_object(
    'rolled_back_to_version_id', p_version_id,
    'rolled_back_to_version_no', v_target_no,
    'master_rows_restored', v_master_count,
    'incidentals_restored', v_incidental_count,
    'academic_events_restored', v_calendar_count
  );
end;
$$;

revoke all on function public.ejadwal_rollback_schedule_version_v1(uuid,text) from public;
grant execute on function public.ejadwal_rollback_schedule_version_v1(uuid,text) to authenticated;
-- 5. Retention ---------------------------------------------------------------
-- Keeps: the newest p_keep_latest versions, the last version of each day for
-- the past p_keep_days days, and the VERSIONING_BASELINE row.
-- p_dry_run = true (default) only reports what would be deleted.
create or replace function public.ejadwal_prune_schedule_versions_v1(
  p_keep_latest integer default 30,
  p_keep_days integer default 60,
  p_dry_run boolean default true
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_keep_latest integer := greatest(coalesce(p_keep_latest, 30), 5);
  v_keep_days integer := greatest(coalesce(p_keep_days, 60), 0);
  v_total integer;
  v_delete integer;
  v_bytes bigint;
begin
  -- Called from the app: ADMIN only. From the Supabase SQL editor auth.uid()
  -- is null and the owner role runs it directly.
  if auth.uid() is not null and not public.current_user_has_role('ADMIN') then
    raise exception 'ADMIN_REQUIRED';
  end if;

  create temporary table if not exists _ejadwal_prune_ids(id uuid primary key) on commit drop;
  truncate _ejadwal_prune_ids;

  insert into _ejadwal_prune_ids(id)
  select sv.id
  from public.schedule_versions sv
  where sv.source_action <> 'VERSIONING_BASELINE'
    and sv.id not in (
      select id from public.schedule_versions order by version_no desc limit v_keep_latest
    )
    and sv.id not in (
      select distinct on ((created_at at time zone 'Asia/Jakarta')::date) id
      from public.schedule_versions
      where created_at >= now() - make_interval(days => v_keep_days)
      order by (created_at at time zone 'Asia/Jakarta')::date, version_no desc
    );

  select count(*) into v_total from public.schedule_versions;
  select count(*), coalesce(sum(pg_column_size(sv.snapshot) + pg_column_size(sv.metadata)), 0)
    into v_delete, v_bytes
  from public.schedule_versions sv
  join _ejadwal_prune_ids p on p.id = sv.id;

  if not p_dry_run then
    delete from public.schedule_versions sv using _ejadwal_prune_ids p where p.id = sv.id;
  end if;

  return jsonb_build_object(
    'dry_run', p_dry_run,
    'versions_total', v_total,
    'versions_deleted', v_delete,
    'versions_kept', v_total - v_delete,
    'approx_bytes_freed', v_bytes,
    'approx_freed_pretty', pg_size_pretty(v_bytes),
    'note', case when p_dry_run
      then 'Dry run. Call again with p_dry_run => false to delete.'
      else 'Deleted. Run VACUUM FULL public.schedule_versions; to return the space to Supabase.' end
  );
end;
$$;

revoke all on function public.ejadwal_prune_schedule_versions_v1(integer, integer, boolean) from public;
grant execute on function public.ejadwal_prune_schedule_versions_v1(integer, integer, boolean) to authenticated;

commit;

-- -----------------------------------------------------------------------------
-- AFTER the migration (run manually, one statement at a time):
--
--   select public.ejadwal_prune_schedule_versions_v1(30, 60, true);   -- preview
--   select public.ejadwal_prune_schedule_versions_v1(30, 60, false);  -- delete
--   vacuum full public.schedule_versions;                             -- reclaim
--
-- Optional (pg_cron extension enabled): weekly automatic pruning, Sunday 02:00 WIB
--   select cron.schedule('ejadwal-prune-versions', '0 19 * * 6',
--     $$select public.ejadwal_prune_schedule_versions_v1(30, 60, false)$$);
-- -----------------------------------------------------------------------------
