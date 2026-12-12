-- EX-RC.3.8.7. Requires EX-RC.3.8.6. Logical expiry (WIB); no scheduled deletion.
begin;
alter table public.classes add column if not exists active_from date;
alter table public.classes add column if not exists active_until date;
alter table public.classes drop constraint if exists classes_temporary_window_ck;
alter table public.classes add constraint classes_temporary_window_ck check (
 (active_from is null and active_until is null) or
 (active_from is not null and active_until is not null and isfinite(active_from) and isfinite(active_until) and active_from<=active_until)
);
-- Keep the recurring master untouched and prevent date-specific writes outside the window.
create or replace function public.ejadwal_guard_temporary_class_slot_v1() returns trigger
language plpgsql security definer set search_path='' as $$
declare lo date; hi date;
begin
 select active_from,active_until into lo,hi from public.classes where id=new.class_id;
 if lo is null then return new; end if;
 if tg_table_name='schedule_master' then
  raise exception 'TEMPORARY_CLASS_DATED_ONLY';
 elsif tg_table_name='schedule_incidentals' then
  if new.deleted_at is null and (new.schedule_date<lo or new.schedule_date>hi) then raise exception 'TEMPORARY_CLASS_OUTSIDE_ACTIVE_DATES'; end if;
 elsif tg_table_name='academic_events' then
  if new.status='ACTIVE' and (new.date_start<lo or new.date_end>hi) then raise exception 'TEMPORARY_CLASS_OUTSIDE_ACTIVE_DATES'; end if;
 end if;
 return new;
end $$;
revoke all on function public.ejadwal_guard_temporary_class_slot_v1() from public,anon,authenticated;
drop trigger if exists trg_temporary_class_master_v1 on public.schedule_master;
create trigger trg_temporary_class_master_v1 before insert or update of class_id on public.schedule_master for each row execute function public.ejadwal_guard_temporary_class_slot_v1();
drop trigger if exists trg_temporary_class_incidental_v1 on public.schedule_incidentals;
create trigger trg_temporary_class_incidental_v1 before insert or update of class_id,schedule_date,deleted_at on public.schedule_incidentals for each row execute function public.ejadwal_guard_temporary_class_slot_v1();
drop trigger if exists trg_temporary_class_calendar_v1 on public.academic_events;
create trigger trg_temporary_class_calendar_v1 before insert or update of class_id,date_start,date_end,status on public.academic_events for each row execute function public.ejadwal_guard_temporary_class_slot_v1();

create or replace function public.ejadwal_create_temporary_class_v1(p_name text,p_gender text,p_from date,p_until date,p_rows jsonb,p_version jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); cid uuid; label text; payload jsonb; inserted int:=0; r record;
begin
 if actor is null or not coalesce(public.current_user_has_role('ADMIN'),false) then raise exception 'ADMIN required' using errcode='42501'; end if;
 if p_gender is null or p_gender not in ('IKHWAN','AKHWAT') or nullif(btrim(p_name),'') is null or p_from is null or p_until is null or not isfinite(p_from) or not isfinite(p_until) or p_from>p_until or jsonb_typeof(p_rows) is distinct from 'array' then raise exception 'INVALID_TEMPORARY_CLASS' using errcode='22023'; end if;
 label:=regexp_replace(btrim(p_name),'\s+',' ','g');
 if upper(label) !~ ('(^|\s)'||p_gender||'$') then label:=label||' '||p_gender; end if;
 -- Label must identify one class in the existing name-based timetable; no ambiguous combined delimiter.
 if label ~* '[;,/|&+]|\mand\M' then raise exception 'Nama kelas mengandung pemisah kelas gabung'; end if;
 if exists(select 1 from jsonb_to_recordset(p_rows) a(schedule_date date,period smallint,start_time time,end_time time,subject text,teacher_ids uuid[],room_id text) where a.schedule_date is null or a.schedule_date not between p_from and p_until or a.period is null or a.period not between 0 and 6 or a.start_time is null or a.end_time is null or a.start_time>=a.end_time or nullif(btrim(a.subject),'') is null or (a.period=0 and lower(btrim(a.subject))<>'homeroom') or coalesce(cardinality(a.teacher_ids),0) not between 1 and 6 or array_position(a.teacher_ids,null) is not null or (a.room_id is not null and not exists(select 1 from public.rooms rm where rm.id=a.room_id and rm.status='ACTIVE'))) then raise exception 'INVALID_TEMPORARY_SLOT'; end if;
 -- Each active date must have exactly one Homeroom; the importer enforces non-overlap and active teacher IDs.
 if exists(select 1 from generate_series(0,p_until-p_from) d(day_offset) where (select count(*) from jsonb_to_recordset(p_rows) a(schedule_date date,period smallint) where a.schedule_date=p_from+d.day_offset and a.period=0)<>1) then raise exception 'TEMPORARY_CLASS_JP0_REQUIRED'; end if;
 -- Same lock ordering as the dated importer; version validates the reviewed snapshot.
 for r in select distinct a.schedule_date,g.period from jsonb_to_recordset(p_rows) a(schedule_date date) cross join generate_series(0,6) g(period) order by a.schedule_date,g.period loop
  perform pg_advisory_xact_lock(hashtext(r.schedule_date::text||':'||r.period::text));
 end loop;
 lock table public.classes in share row exclusive mode;
 lock table public.schedule_incidentals in share row exclusive mode;
 lock table public.academic_events in share row exclusive mode;
 if p_version is null or public.ejadwal_schedule_read_versions_v1() is distinct from p_version then raise exception 'STALE_TEMPORARY_CLASS — Muat ulang jadwal dan periksa guru kembali'; end if;
 if exists(select 1 from public.classes c where lower(regexp_replace(btrim(c.display_name),'\s+',' ','g'))=lower(label) or lower(c.code)=lower(label)) then raise exception 'Nama kelas sudah digunakan; gunakan nama yang unik'; end if;
 insert into public.classes(code,display_name,gender,grade_level,program,active_from,active_until,is_active)
 values('TMP-'||gen_random_uuid()::text,label,p_gender,null,'TEMPORARY',p_from,p_until,true) returning id into cid;
 if jsonb_array_length(p_rows)>0 then
  select jsonb_agg(jsonb_build_object('schedule_date',a.schedule_date,'class_id',cid,'period',a.period,'start_time',a.start_time,'end_time',a.end_time,'subject',a.subject,'teacher_ids',a.teacher_ids,'is_combined',false)) into payload from jsonb_to_recordset(p_rows) a(schedule_date date,period smallint,start_time time,end_time time,subject text,teacher_ids uuid[]);
  -- Existing import RPC performs team/slot validation and creates ADDITIONAL rows only.
  perform public.ejadwal_publish_dated_schedule_import_v4(payload,'[]'::jsonb,'Kelas Sementara',true,'Kelas Sementara','CLEAR');
  update public.schedule_incidentals si set override_room_id=a.room_id,override_room_cleared=false
   from jsonb_to_recordset(p_rows) a(schedule_date date,period smallint,room_id text)
   where si.class_id=cid and si.schedule_date=a.schedule_date and si.period=a.period and si.deleted_at is null and a.room_id is not null;
  inserted:=jsonb_array_length(p_rows);
 end if;
 insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_data) values(actor,'TEMPORARY_CLASS_CREATE','CLASS',cid::text,jsonb_build_object('display_name',label,'active_from',p_from,'active_until',p_until,'slots',inserted));
 return jsonb_build_object('class_id',cid,'display_name',label,'inserted',inserted);
end $$;
revoke all on function public.ejadwal_create_temporary_class_v1(text,text,date,date,jsonb,jsonb) from public,anon,authenticated;
grant execute on function public.ejadwal_create_temporary_class_v1(text,text,date,date,jsonb,jsonb) to authenticated;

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
    select id,schedule_date,class_id,period,kind,override_subject,override_start_time,override_end_time,override_room_id,override_room_cleared,override_is_combined,override_class_mode,
      case when reason ~* '^Impor Jadwal • DATED-IMPORT-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then coalesce(override_special_note,'') else override_special_note end as override_special_note,
      incidental_type,deleted_at,
      coalesce(public_import_reason,'') as reason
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
      select id,code,display_name,gender,grade_level,program,is_active,active_from,active_until from public.classes where is_active = true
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
commit;
