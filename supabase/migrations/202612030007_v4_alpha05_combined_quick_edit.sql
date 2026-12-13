-- V4 Alpha 05: narrow shared-session exemption for permanent Quick Edit.
begin;
create or replace function public.ejadwal_update_schedule_master_v4(
  p_schedule_ids uuid[],
  p_class_id uuid,
  p_day_of_week smallint,
  p_period smallint,
  p_start_time time,
  p_end_time time,
  p_subject text,
  p_room_id text,
  p_is_combined boolean,
  p_class_mode text,
  p_teacher_ids uuid[],
  p_teacher_names text[],
  p_special_note text default null,
  p_allow_teacher_conflict boolean default false
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_actor uuid := auth.uid();
  v_id uuid;
  v_class_id uuid;
  v_teacher_id uuid;
  v_position integer;
  v_before jsonb;
  v_subject text := trim(coalesce(p_subject, ''));
  v_mode text := upper(trim(coalesce(p_class_mode, case when p_is_combined then 'COMBINED' else 'NORMAL' end)));
  v_teacher_conflicts jsonb := '[]'::jsonb;
  v_shared_ids uuid[] := '{}'::uuid[];
begin
  if v_actor is null or not public.current_user_has_role('ADMIN') then
    raise exception 'ADMIN_REQUIRED';
  end if;
  if p_schedule_ids is null or array_length(p_schedule_ids, 1) is null then raise exception 'SCHEDULE_IDS_REQUIRED'; end if;
  if p_class_id is not null and array_length(p_schedule_ids, 1) <> 1 then raise exception 'CLASS_CHANGE_REQUIRES_SINGLE_SCHEDULE'; end if;
  if p_class_id is not null and not exists(select 1 from public.classes where id = p_class_id and is_active = true) then raise exception 'CLASS_NOT_FOUND'; end if;
  if p_day_of_week < 1 or p_day_of_week > 7 or p_period < 0 or p_period > 6 then raise exception 'INVALID_SLOT'; end if;
  if v_subject = '' then raise exception 'SUBJECT_REQUIRED'; end if;
  if v_mode not in ('NORMAL', 'COMBINED', 'ALTERNATING') then raise exception 'INVALID_CLASS_MODE'; end if;
  if coalesce(array_length(p_teacher_ids, 1), 0) <> coalesce(array_length(p_teacher_names, 1), 0) then raise exception 'TEACHER_PAYLOAD_MISMATCH'; end if;
  if coalesce(array_length(p_teacher_ids, 1), 0) > 6 then raise exception 'TOO_MANY_TEACHERS'; end if;

  select jsonb_agg(to_jsonb(sm)) into v_before
  from public.schedule_master sm
  where sm.id = any(p_schedule_ids);

  -- Static collision checks are meaningful only for concurrently-active master
  -- rows. Rotation rows intentionally represent mutually-exclusive weeks.
  if v_mode <> 'ALTERNATING' then
    foreach v_id in array p_schedule_ids
    loop
      select coalesce(p_class_id, class_id) into v_class_id
      from public.schedule_master
      where id = v_id and is_active = true and deleted_at is null;
      if v_class_id is null then raise exception 'SCHEDULE_NOT_FOUND:%', v_id; end if;

      if exists (
        select 1 from public.schedule_master other
        where other.class_id = v_class_id
          and other.day_of_week = p_day_of_week
          and other.period = p_period
          and coalesce(other.class_mode, case when other.is_combined then 'COMBINED' else 'NORMAL' end) <> 'ALTERNATING'
          and other.is_active = true
          and other.deleted_at is null
          and not (other.id = any(p_schedule_ids))
      ) then
        raise exception 'CLASS_SLOT_CONFLICT:%', v_id;
      end if;
    end loop;

    -- A different class may share an explicitly combined session, only if its
    -- subject, venue, actual times and resolved teacher UUID set all agree.
    -- CLASS_SLOT_CONFLICT above remains unconditional.
    if v_mode = 'COMBINED' and nullif(trim(p_room_id), '') is not null
      and cardinality(p_teacher_ids) > 0
      and array_position(p_teacher_ids, null::uuid) is null
      and cardinality(p_teacher_ids) = (select count(distinct t.teacher_id) from unnest(p_teacher_ids) as t(teacher_id))
    then
      select coalesce(array_agg(sm.id), '{}'::uuid[]) into v_shared_ids
      from public.schedule_master sm
      where sm.day_of_week = p_day_of_week and sm.period = p_period
        and sm.is_active = true and sm.deleted_at is null
        and not (sm.id = any(p_schedule_ids))
        and coalesce(sm.class_mode, case when sm.is_combined then 'COMBINED' else 'NORMAL' end) = 'COMBINED'
        and sm.room_id = trim(p_room_id)
        and lower(trim(sm.subject)) = lower(v_subject)
        and sm.start_time is not distinct from p_start_time
        and sm.end_time is not distinct from p_end_time
        and not exists (select 1 from public.schedule_master_teachers x where x.schedule_id = sm.id and x.teacher_id is null)
        and (select array_agg(distinct x.teacher_id order by x.teacher_id) from public.schedule_master_teachers x where x.schedule_id = sm.id)
            = (select array_agg(distinct t.teacher_id order by t.teacher_id) from unnest(p_teacher_ids) as t(teacher_id));
    end if;

    select coalesce(jsonb_agg(jsonb_build_object(
      'teacher_id', smt.teacher_id,
      'schedule_id', sm.id,
      'class_id', sm.class_id,
      'class_name', c.display_name,
      'subject', sm.subject,
      'period', sm.period,
      'day_of_week', sm.day_of_week
    )), '[]'::jsonb)
    into v_teacher_conflicts
    from unnest(coalesce(p_teacher_ids, '{}'::uuid[])) as input_teacher(teacher_id)
    join public.schedule_master_teachers smt on smt.teacher_id = input_teacher.teacher_id
    join public.schedule_master sm on sm.id = smt.schedule_id
    join public.classes c on c.id = sm.class_id
    where sm.day_of_week = p_day_of_week
      and sm.period = p_period
      and coalesce(sm.class_mode, case when sm.is_combined then 'COMBINED' else 'NORMAL' end) <> 'ALTERNATING'
      and sm.is_active = true
      and sm.deleted_at is null
      and not (sm.id = any(p_schedule_ids))
      and not (sm.id = any(v_shared_ids));

    if jsonb_array_length(v_teacher_conflicts) > 0 and not coalesce(p_allow_teacher_conflict, false) then
      raise exception 'TEACHER_SLOT_CONFLICT_CONFIRM_REQUIRED';
    end if;

    if p_room_id is not null and exists (
      select 1 from public.schedule_master sm
      where sm.room_id = trim(p_room_id)
        and sm.day_of_week = p_day_of_week
        and sm.period = p_period
        and coalesce(sm.class_mode, case when sm.is_combined then 'COMBINED' else 'NORMAL' end) <> 'ALTERNATING'
        and sm.is_active = true
        and sm.deleted_at is null
        and not (sm.id = any(p_schedule_ids))
        and not (sm.id = any(v_shared_ids))
    ) then
      raise exception 'ROOM_SLOT_CONFLICT';
    end if;
  else
    -- Still prove that every requested row actually exists before mutating it.
    foreach v_id in array p_schedule_ids
    loop
      if not exists (
        select 1 from public.schedule_master sm
        where sm.id = v_id and sm.is_active = true and sm.deleted_at is null
      ) then
        raise exception 'SCHEDULE_NOT_FOUND:%', v_id;
      end if;
    end loop;
  end if;

  update public.schedule_master
  set class_id = case when p_class_id is not null and array_length(p_schedule_ids, 1) = 1 then p_class_id else class_id end,
      day_of_week = p_day_of_week,
      period = p_period,
      start_time = p_start_time,
      end_time = p_end_time,
      subject = v_subject,
      room_id = nullif(trim(coalesce(p_room_id, '')), ''),
      is_combined = (v_mode = 'COMBINED'),
      class_mode = v_mode,
      special_note = nullif(trim(coalesce(p_special_note, '')), ''),
      updated_at = now()
  where id = any(p_schedule_ids)
    and is_active = true
    and deleted_at is null;

  foreach v_id in array p_schedule_ids
  loop
    delete from public.schedule_master_teachers where schedule_id = v_id;
    if coalesce(array_length(p_teacher_ids, 1), 0) > 0 then
      for v_position in 1..array_length(p_teacher_ids, 1)
      loop
        v_teacher_id := p_teacher_ids[v_position];
        if v_teacher_id is null or not exists(select 1 from public.teachers where id = v_teacher_id and is_active = true) then
          raise exception 'TEACHER_NOT_FOUND:%', v_position;
        end if;
        insert into public.schedule_master_teachers(schedule_id, position, teacher_id, teacher_name_snapshot)
        values (v_id, v_position, v_teacher_id, coalesce(p_teacher_names[v_position], ''));
      end loop;
    end if;
  end loop;

  insert into public.audit_logs(actor_user_id, action, entity_type, entity_id, before_data, after_data)
  values (
    v_actor,
    'SCHEDULE_MASTER_QUICK_EDIT',
    'SCHEDULE_MASTER_SESSION',
    array_to_string(p_schedule_ids, ','),
    v_before,
    jsonb_build_object(
      'schedule_ids', p_schedule_ids,
      'class_id', p_class_id,
      'day_of_week', p_day_of_week,
      'period', p_period,
      'start_time', p_start_time,
      'end_time', p_end_time,
      'subject', v_subject,
      'room_id', p_room_id,
      'is_combined', (v_mode = 'COMBINED'),
      'class_mode', v_mode,
      'rotation_note', nullif(trim(coalesce(p_special_note, '')), ''),
      'teacher_ids', p_teacher_ids,
      'teacher_names', p_teacher_names,
      'teacher_conflict_override', jsonb_array_length(v_teacher_conflicts) > 0,
      'teacher_conflicts', v_teacher_conflicts,
      'shared_room_schedule_ids', v_shared_ids,
      'alternating_static_conflicts_suppressed', (v_mode = 'ALTERNATING'),
      'v3_14_2', true
    )
  );
end;
$$;

revoke all on function public.ejadwal_update_schedule_master_v4(uuid[],uuid,smallint,smallint,time without time zone,time without time zone,text,text,boolean,text,uuid[],text[],text,boolean) from public;
grant execute on function public.ejadwal_update_schedule_master_v4(uuid[],uuid,smallint,smallint,time without time zone,time without time zone,text,text,boolean,text,uuid[],text[],text,boolean) to authenticated;

commit;
