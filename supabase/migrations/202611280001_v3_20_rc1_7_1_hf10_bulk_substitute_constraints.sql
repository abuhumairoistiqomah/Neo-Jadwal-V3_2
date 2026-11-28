-- =============================================================================
-- E-Jadwal V3.20 RC1.7.1 HF10 — Bulk substitute restrictions (Aturan Guru Badal)
-- -----------------------------------------------------------------------------
-- * substitute_constraints.batch_id groups rows created by one "Input Massal".
-- * ejadwal_bulk_save_substitute_constraints_v1: creates one rule per teacher in
--   ONE transaction. Conflicts with existing active rules (same teacher,
--   overlapping date/day and JP range) are handled by p_conflict_mode:
--     STRICT    -> raise BULK_RESTRICTION_CONFLICT (default; protects against a
--                  conflict that appeared after the preview)
--     SKIP      -> do not create a rule for conflicting teachers ("Lewati")
--     OVERWRITE -> deactivate the conflicting rules through the existing
--                  ejadwal_change_substitute_constraint_v319 (same cascade and
--                  audit as the single "Nonaktifkan" button), then create
--                  ("Timpa")
--   "Batal" is handled in the UI: nothing is sent.
-- * ejadwal_deactivate_substitute_batch_v1: "Nonaktifkan Semua" for one batch.
-- No schedule snapshot is produced (substitute_constraints audits are not
-- schedule-versioning actions).
-- =============================================================================
begin;

alter table public.substitute_constraints
  add column if not exists batch_id uuid null;

create index if not exists substitute_constraints_batch_idx
  on public.substitute_constraints (batch_id)
  where batch_id is not null;

comment on column public.substitute_constraints.batch_id is
  'HF10: rows created together by one bulk input share this id (Nonaktifkan Semua).';

-- Overlap rule shared by preview (TypeScript mirror) and save.
create or replace function public.ejadwal_substitute_rules_overlap_v1(
  a_type text, a_date date, a_dow smallint, a_from date, a_until date, a_ps smallint, a_pe smallint,
  b_type text, b_date date, b_dow smallint, b_from date, b_until date, b_ps smallint, b_pe smallint
) returns boolean
language sql
immutable
set search_path = public, pg_temp
as $$
  select
    -- JP ranges overlap
    a_ps <= b_pe and b_ps <= a_pe
    and case
      when a_type = 'DATE' and b_type = 'DATE' then a_date = b_date
      when a_type = 'DATE' and b_type = 'WEEKLY' then
        (b_dow is null or b_dow = extract(isodow from a_date)::smallint)
        and (b_from is null or a_date >= b_from) and (b_until is null or a_date <= b_until)
      when a_type = 'WEEKLY' and b_type = 'DATE' then
        (a_dow is null or a_dow = extract(isodow from b_date)::smallint)
        and (a_from is null or b_date >= a_from) and (a_until is null or b_date <= a_until)
      else
        (a_dow is null or b_dow is null or a_dow = b_dow)
        and (a_from is null or b_until is null or a_from <= b_until)
        and (b_from is null or a_until is null or b_from <= a_until)
    end;
$$;

revoke all on function public.ejadwal_substitute_rules_overlap_v1(
  text, date, smallint, date, date, smallint, smallint,
  text, date, smallint, date, date, smallint, smallint) from public;

create or replace function public.ejadwal_bulk_save_substitute_constraints_v1(
  p_teacher_ids uuid[],
  p_rule jsonb,
  p_conflict_mode text default 'STRICT',
  p_note text default null
) returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_actor uuid := auth.uid();
  v_mode text := upper(trim(coalesce(p_conflict_mode, 'STRICT')));
  v_type text := upper(trim(coalesce(p_rule->>'kind', '')));
  v_date date := nullif(p_rule->>'specificDate', '')::date;
  v_dow smallint := nullif(p_rule->>'dayOfWeek', '')::smallint;
  v_from date := nullif(p_rule->>'validFrom', '')::date;
  v_until date := nullif(p_rule->>'validUntil', '')::date;
  v_ps smallint := nullif(p_rule->>'periodStart', '')::smallint;
  v_pe smallint := nullif(p_rule->>'periodEnd', '')::smallint;
  v_reason text := nullif(trim(coalesce(p_rule->>'reason', '')), '');
  v_override boolean := coalesce((p_rule->>'overrideAllowed')::boolean, false);
  v_blocks boolean := coalesce((p_rule->>'blocksNormalTeaching')::boolean, false);
  v_requires boolean := coalesce((p_rule->>'requiresBadal')::boolean, false);
  v_note text := nullif(trim(coalesce(p_note, '')), '');
  v_teachers uuid[];
  v_conflicting_teachers uuid[] := '{}';
  v_conflict_rule_ids uuid[] := '{}';
  v_create_teachers uuid[];
  v_batch uuid := gen_random_uuid();
  v_rule_id uuid;
  v_result jsonb;
  v_coverage_hidden integer := 0;
  v_tasks_hidden integer := 0;
  v_created integer := 0;
begin
  if v_actor is null or not public.current_user_is_staff() then
    raise exception 'STAFF_REQUIRED';
  end if;
  if v_mode not in ('STRICT', 'SKIP', 'OVERWRITE') then
    raise exception 'INVALID_CONFLICT_MODE';
  end if;

  -- Rule validation (mirrors the single-row form).
  if v_type not in ('DATE', 'WEEKLY') then raise exception 'INVALID_RESTRICTION_KIND'; end if;
  if v_reason is null then raise exception 'RESTRICTION_REASON_REQUIRED'; end if;
  if v_ps is null or v_pe is null or v_ps < 0 or v_pe > 6 or v_pe < v_ps then
    raise exception 'INVALID_PERIOD_RANGE';
  end if;
  if v_type = 'DATE' then
    if v_date is null then raise exception 'RESTRICTION_DATE_REQUIRED'; end if;
    v_dow := null; v_from := null; v_until := null;
  else
    v_date := null;
    if v_dow is not null and (v_dow < 1 or v_dow > 7) then raise exception 'INVALID_DAY_OF_WEEK'; end if;
    if v_from is not null and v_until is not null and v_until < v_from then raise exception 'INVALID_VALIDITY_RANGE'; end if;
  end if;
  v_requires := v_blocks and v_requires;
  if v_mode = 'OVERWRITE' and v_note is null then
    v_note := 'Ditimpa oleh Input Massal: ' || v_reason;
  end if;

  select array_agg(distinct t.id) into v_teachers
  from unnest(coalesce(p_teacher_ids, '{}'::uuid[])) as input(id)
  join public.teachers t on t.id = input.id and t.is_active;
  if v_teachers is null or cardinality(v_teachers) = 0 then
    raise exception 'BULK_RESTRICTION_NO_TEACHERS';
  end if;
  if cardinality(v_teachers) <> (select count(distinct x) from unnest(p_teacher_ids) x) then
    raise exception 'BULK_RESTRICTION_UNKNOWN_TEACHER';
  end if;

  -- Lock and find conflicting active rules.
  select coalesce(array_agg(distinct sc.teacher_id), '{}'), coalesce(array_agg(sc.id), '{}')
    into v_conflicting_teachers, v_conflict_rule_ids
  from (
    select sc.id, sc.teacher_id
    from public.substitute_constraints sc
    where sc.teacher_id = any(v_teachers)
      and sc.is_active and sc.deleted_at is null
      and public.ejadwal_substitute_rules_overlap_v1(
        v_type, v_date, v_dow, v_from, v_until, v_ps, v_pe,
        sc.constraint_type, sc.specific_date, sc.day_of_week, sc.valid_from, sc.valid_until,
        sc.period_start, sc.period_end)
    for update
  ) sc;

  if cardinality(v_conflict_rule_ids) > 0 and v_mode = 'STRICT' then
    raise exception 'BULK_RESTRICTION_CONFLICT: % guru sudah punya restriksi yang bentrok', cardinality(v_conflicting_teachers);
  end if;

  if v_mode = 'OVERWRITE' then
    foreach v_rule_id in array v_conflict_rule_ids loop
      v_result := public.ejadwal_change_substitute_constraint_v319(v_rule_id, 'DEACTIVATE', v_note);
      v_coverage_hidden := v_coverage_hidden + coalesce((v_result->>'coverage_hidden')::int, 0);
      v_tasks_hidden := v_tasks_hidden + coalesce((v_result->>'tasks_hidden')::int, 0);
    end loop;
    v_create_teachers := v_teachers;
  elsif v_mode = 'SKIP' then
    select coalesce(array_agg(t), '{}') into v_create_teachers
    from unnest(v_teachers) t where not (t = any(v_conflicting_teachers));
  else
    v_create_teachers := v_teachers;
  end if;

  insert into public.substitute_constraints(
    teacher_id, constraint_type, day_of_week, specific_date, period_start, period_end,
    valid_from, valid_until, reason, override_allowed, blocks_normal_teaching, requires_badal,
    is_active, created_by, batch_id
  )
  select t, v_type, v_dow, v_date, v_ps, v_pe, v_from, v_until, v_reason, v_override, v_blocks,
         v_requires, true, v_actor, v_batch
  from unnest(v_create_teachers) t;
  get diagnostics v_created = row_count;

  insert into public.audit_logs(actor_user_id, action, entity_type, entity_id, before_data, after_data, request_id)
  values (v_actor, 'SUBSTITUTE_CONSTRAINT_BULK_CREATE', 'substitute_constraint_batch', v_batch::text, null,
    jsonb_build_object('rule', p_rule, 'mode', v_mode, 'created', v_created,
      'skipped_teacher_ids', case when v_mode = 'SKIP' then to_jsonb(v_conflicting_teachers) else '[]'::jsonb end,
      'overwritten_rule_ids', case when v_mode = 'OVERWRITE' then to_jsonb(v_conflict_rule_ids) else '[]'::jsonb end),
    gen_random_uuid());

  return jsonb_build_object(
    'batch_id', case when v_created > 0 then v_batch else null end,
    'created', v_created,
    'skipped', case when v_mode = 'SKIP' then cardinality(v_conflicting_teachers) else 0 end,
    'overwritten_rules', case when v_mode = 'OVERWRITE' then cardinality(v_conflict_rule_ids) else 0 end,
    'coverage_hidden', v_coverage_hidden,
    'tasks_hidden', v_tasks_hidden
  );
end;
$$;

revoke all on function public.ejadwal_bulk_save_substitute_constraints_v1(uuid[], jsonb, text, text) from public;
grant execute on function public.ejadwal_bulk_save_substitute_constraints_v1(uuid[], jsonb, text, text) to authenticated;

create or replace function public.ejadwal_deactivate_substitute_batch_v1(
  p_batch_id uuid,
  p_note text
) returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_actor uuid := auth.uid();
  v_note text := nullif(trim(coalesce(p_note, '')), '');
  v_rule_id uuid;
  v_result jsonb;
  v_count integer := 0;
  v_coverage_hidden integer := 0;
  v_tasks_hidden integer := 0;
begin
  if v_actor is null or not public.current_user_is_staff() then
    raise exception 'STAFF_REQUIRED';
  end if;
  if p_batch_id is null then raise exception 'BATCH_REQUIRED'; end if;
  if v_note is null then raise exception 'RESTRICTION_CHANGE_REASON_REQUIRED'; end if;

  for v_rule_id in
    select id from public.substitute_constraints
    where batch_id = p_batch_id and is_active and deleted_at is null
    order by id
    for update
  loop
    v_result := public.ejadwal_change_substitute_constraint_v319(v_rule_id, 'DEACTIVATE', v_note);
    v_count := v_count + 1;
    v_coverage_hidden := v_coverage_hidden + coalesce((v_result->>'coverage_hidden')::int, 0);
    v_tasks_hidden := v_tasks_hidden + coalesce((v_result->>'tasks_hidden')::int, 0);
  end loop;

  return jsonb_build_object('batch_id', p_batch_id, 'deactivated', v_count,
    'coverage_hidden', v_coverage_hidden, 'tasks_hidden', v_tasks_hidden);
end;
$$;

revoke all on function public.ejadwal_deactivate_substitute_batch_v1(uuid, text) from public;
grant execute on function public.ejadwal_deactivate_substitute_batch_v1(uuid, text) to authenticated;

commit;
