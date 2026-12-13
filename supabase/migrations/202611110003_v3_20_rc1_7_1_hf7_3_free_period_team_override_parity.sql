-- E-Jadwal V3.20 RC1.7.1 HF7.3 — effective team replacement parity.
-- Safe scope: only the teacher-at-class-date-JP lookup used by leave validation.
-- The original master team MUST NOT be inherited when any explicit dated
-- teacher override exists for the same class/date/JP. Frontend treats such an
-- incidental as one full team replacement; empty positions mean no teacher.
-- Genuine master teaching (no dated team overrides), homeroom JP0, and
-- teacher-specific incidentals remain protected.
-- Apply on staging and run the read-only verifier BEFORE/AFTER promotion.
begin;

create or replace function public.ejadwal_teacher_scheduled_for_leave_slot(
  p_teacher_id uuid,
  p_schedule_date date,
  p_class_id uuid,
  p_period smallint
)
returns boolean
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_teacher_name text;
  v_master_id uuid;
  v_incidental_id uuid;
  v_has_teacher_override boolean := false;
  v_found boolean := false;
begin
  select t.full_name into v_teacher_name
  from public.teachers t
  where t.id = p_teacher_id and t.is_active = true;

  if v_teacher_name is null then return false; end if;

  -- JP0 remains a virtual homeroom duty even if there is no master JP0 row.
  -- Retain the multi-class homeroom parsing from RC3.4.5.
  if p_period = 0 and exists (
    select 1
    from public.teachers t
    join public.classes c on c.id = p_class_id and c.is_active = true
    where t.id = p_teacher_id
      and t.is_active = true
      and (
        lower(coalesce(t.additional_task, '')) like '%wali%'
        or lower(coalesce(t.additional_task, '')) like '%pendamping%'
      )
      and exists (
        select 1
        from regexp_split_to_table(
          coalesce(t.notes, ''),
          '(?i)([+,;&|/\n]+|[[:space:]]+dan[[:space:]]+)'
        ) as assigned(class_label)
        where public.ejadwal_normalize_class_label(
          regexp_replace(trim(assigned.class_label),
            '^(wali[[:space:]]+kelas|pendamping[[:space:]]+kelas|kelas)[[:space:]]*[:=-]?[[:space:]]*',
            '', 'i')
        ) in (
          public.ejadwal_normalize_class_label(c.display_name),
          public.ejadwal_normalize_class_label(c.code)
        )
      )
  ) then return true; end if;

  select sm.id into v_master_id
  from public.schedule_master sm
  where sm.class_id = p_class_id
    and sm.day_of_week = extract(isodow from p_schedule_date)::smallint
    and sm.period = p_period
    and sm.is_active = true and sm.deleted_at is null
  order by sm.id limit 1;

  select si.id into v_incidental_id
  from public.schedule_incidentals si
  where si.schedule_date = p_schedule_date
    and si.class_id = p_class_id and si.period = p_period
    and si.deleted_at is null
  order by si.updated_at desc, si.id limit 1;

  if v_master_id is null and v_incidental_id is null then return false; end if;

  select exists (
    select 1 from public.schedule_incidental_teacher_overrides ito
    where ito.incidental_id = v_incidental_id
  ) into v_has_teacher_override;

  -- A dated team override replaces the ENTIRE team. When any row is present,
  -- master teachers that are not explicitly SET must no longer count as
  -- assigned for FREE/TEACHING leave validation. CLEAR is also not teaching.
  if v_has_teacher_override then
    select exists (
      select 1
      from public.schedule_incidental_teacher_overrides ito
      where ito.incidental_id = v_incidental_id
        and ito.action = 'SET'
        and (
          ito.teacher_id = p_teacher_id
          or (
            ito.teacher_id is null
            and lower(trim(coalesce(ito.teacher_name_snapshot, ''))) = lower(trim(v_teacher_name))
          )
        )
    ) into v_found;
    return coalesce(v_found, false);
  end if;

  -- Room / time / mapel-only incidental: all master teachers are inherited.
  -- Standalone incidental with no explicit teacher team has no assigned teacher.
  if v_master_id is null then return false; end if;
  select exists (
    select 1
    from public.schedule_master_teachers smt
    where smt.schedule_id = v_master_id
      and (
        smt.teacher_id = p_teacher_id
        or (
          smt.teacher_id is null
          and lower(trim(coalesce(smt.teacher_name_snapshot, ''))) = lower(trim(v_teacher_name))
        )
      )
  ) into v_found;
  return coalesce(v_found, false);
end;
$$;

-- Leave RPCs invoke the guarded validator internally. No public direct grants.
revoke all on function public.ejadwal_teacher_scheduled_for_leave_slot(uuid,date,uuid,smallint) from public, anon;

comment on function public.ejadwal_teacher_scheduled_for_leave_slot(uuid,date,uuid,smallint) is
  'HF7.3: dated teacher overrides replace the entire team; no inheritance of unused master positions. Retains multi-class JP0 homeroom rules.';

commit;
