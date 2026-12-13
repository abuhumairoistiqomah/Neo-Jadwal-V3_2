-- HF11.2 — additive, public read-only projection. Install before frontend.
-- Full mode preserves v4 field allowlists. Date mode filters BEFORE JSON aggregation.
-- Leave mode retains every class in the selected day (school-wide JP inference),
-- omits task resources, contacts, room directory and restriction rows not consumed by form.
-- No new table grants; no write or stored cache; v4 remains available for rollback.
begin;
create or replace function public.ejadwal_public_schedule_scope_v5(
  p_start date default null, p_end date default null, p_leave_only boolean default false
) returns jsonb
language plpgsql stable security definer
set search_path = public, pg_temp
as $$
declare result jsonb;
begin
  if p_leave_only is null or (p_start is null) <> (p_end is null)
    or (p_start is not null and (not isfinite(p_start) or not isfinite(p_end)))
    or (p_start is not null and (p_end < p_start or p_end-p_start > 6))
    or (p_leave_only and (p_start is null or p_start <> p_end)) then
    raise exception 'INVALID_SCHEDULE_SCOPE' using errcode = '22023';
  end if;
  with master as materialized (
    select id,class_id,day_of_week,period,start_time,end_time,subject,room_id,is_combined,class_mode,other_teachers_supervise,special_note,is_active,deleted_at
    from public.schedule_master
    where is_active = true and deleted_at is null
      and (p_start is null or day_of_week in (select extract(isodow from p_start + d)::int from generate_series(0, p_end-p_start) d))
  ), incidentals as materialized (
    select id,schedule_date,class_id,period,kind,override_subject,override_start_time,override_end_time,override_room_id,override_is_combined,override_class_mode,override_special_note,incidental_type,deleted_at,
      ''::text as reason
    from public.schedule_incidentals where deleted_at is null
      and (p_start is null or schedule_date between p_start and p_end)
  ), coverage as materialized (
    select cs.id,cs.schedule_date,cs.class_id,cs.class_name_snapshot,cs.period,cs.subject_snapshot,cs.absent_teacher_id,cs.absent_teacher_name_snapshot,
      cs.substitute_teacher_id,cs.substitute_teacher_name_snapshot,cs.source,cs.status,cs.created_at,cs.deleted_at,
      ''::text as reason_snapshot,
      case when not p_leave_only and cs.schedule_date >= (now() at time zone 'Asia/Jakarta')::date then absent.whatsapp_e164 else null::text end as absent_teacher_whatsapp_e164,
      case when not p_leave_only and cs.schedule_date >= (now() at time zone 'Asia/Jakarta')::date then substitute.whatsapp_e164 else null::text end as substitute_teacher_whatsapp_e164
    from public.coverage_slots cs
    left join public.teachers absent on not p_leave_only and absent.id=cs.absent_teacher_id and absent.is_active=true
    left join public.teachers substitute on not p_leave_only and substitute.id=cs.substitute_teacher_id and substitute.is_active=true
    where cs.deleted_at is null and cs.status not in ('CANCELLED','EXPIRED')
      and (p_start is null or cs.schedule_date between p_start and p_end)
  ), visible_tasks as materialized (
    select lt.id,lt.coverage_slot_id,lt.description,lt.deleted_at
    from public.learning_tasks lt join coverage cs on cs.id=lt.coverage_slot_id
    where not p_leave_only and lt.deleted_at is null
  )
  select jsonb_build_object(
    'teachers', (select coalesce(jsonb_agg(to_jsonb(row_data)), '[]'::jsonb) from (
      select t.id,t.full_name,t.short_name,t.gender,t.primary_subjects_text,t.subject_cluster,t.levels_text,t.additional_task,t.legacy_name,t.is_active,
  null::text as whatsapp_e164,
  case when lower(coalesce(t.additional_task,'')) ~ '(wali|pendamping)' then
    coalesce((select string_agg(c.display_name,' + ' order by c.display_name)
      from public.classes c where c.is_active = true
      and position(upper(c.display_name) in upper(coalesce(t.notes,''))) > 0),'')
  else '' end as notes
 from public.teachers t where t.is_active = true
    ) as row_data),
    'classes', (select coalesce(jsonb_agg(to_jsonb(row_data)), '[]'::jsonb) from (
      select id,code,display_name,gender,grade_level,program,is_active from public.classes where is_active = true
    ) as row_data),
    'rooms', (select coalesce(jsonb_agg(to_jsonb(row_data)), '[]'::jsonb) from (
      select id,name,aliases,capacity,location,room_type,status from public.rooms where not p_leave_only
    ) as row_data),
    'scheduleMaster', (select coalesce(jsonb_agg(to_jsonb(row_data)), '[]'::jsonb) from (
      select * from master
    ) as row_data),
    'scheduleTeachers', (select coalesce(jsonb_agg(to_jsonb(row_data)), '[]'::jsonb) from (
      select st.schedule_id,st.position,st.teacher_id,st.teacher_name_snapshot from public.schedule_master_teachers st
      where p_start is null or exists (select 1 from master m where m.id=st.schedule_id)
    ) as row_data),
    'scheduleIncidentals', (select coalesce(jsonb_agg(to_jsonb(row_data)), '[]'::jsonb) from (
      select * from incidentals
    ) as row_data),
    'incidentalTeacherOverrides', (select coalesce(jsonb_agg(to_jsonb(row_data)), '[]'::jsonb) from (
      select it.incidental_id,it.position,it.action,it.teacher_id,it.teacher_name_snapshot from public.schedule_incidental_teacher_overrides it
      where p_start is null or exists (select 1 from incidentals i where i.id=it.incidental_id)
    ) as row_data),
    'academicEvents', (select coalesce(jsonb_agg(to_jsonb(row_data)), '[]'::jsonb) from (
      select id,legacy_event_code,date_start,date_end,event_name,event_type,scope,class_id,period_start,period_end,status from public.academic_events
      where p_start is null or (date_start <= p_end and date_end >= p_start)
    ) as row_data),
    'coverageSlots', (select coalesce(jsonb_agg(to_jsonb(row_data)), '[]'::jsonb) from (
      select * from coverage
    ) as row_data),
     'learningTasks', (select coalesce(jsonb_agg(to_jsonb(t)), '[]'::jsonb) from visible_tasks t),
    'taskResources', (select coalesce(jsonb_agg(to_jsonb(r)), '[]'::jsonb) from (
      select tr.id,tr.task_id,tr.resource_type,tr.label,tr.url from public.task_resources tr join visible_tasks t on t.id=tr.task_id
    ) r),
    -- A dated staff duty can cancel normal lessons. The public needs this
    -- boolean schedule effect, but never the private reason or override notes.
    'normalTeachingBlocks', (select coalesce(jsonb_agg(to_jsonb(row_data)), '[]'::jsonb) from (
      select id,teacher_id,constraint_type,day_of_week,specific_date,
        period_start,period_end,valid_from,valid_until,
        true as blocks_normal_teaching, true as is_active,
        false as override_allowed, ''::text as reason
      from public.substitute_constraints
      where not p_leave_only and is_active = true and deleted_at is null and blocks_normal_teaching = true
    ) as row_data)
  ) into result;
  return result;
end;
$$;
revoke all on function public.ejadwal_public_schedule_scope_v5(date,date,boolean) from public;
grant execute on function public.ejadwal_public_schedule_scope_v5(date,date,boolean) to anon, authenticated;
comment on function public.ejadwal_public_schedule_scope_v5(date,date,boolean) is
  'HF11.2: explicit public allowlist, full compatibility or <=7-day scope; leave-only exactly one day, no contacts or instructional tasks.';
notify pgrst, 'reload schema';
commit;
