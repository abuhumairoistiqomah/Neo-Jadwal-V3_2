-- EX-RC.3.7.1: human-readable batch reason, separate from audit metadata.
-- Apply after EX-RC.3.7. No existing data modified on installation.
begin;
-- Only the explicitly public bulk-import label is exposed to guests.
alter table public.schedule_incidentals add column if not exists public_import_reason text;
create or replace function public.ejadwal_publish_dated_schedule_import_v3(p_rows jsonb,p_clear_slots jsonb,p_source text,p_reviewed boolean,p_reason text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); batch text:='DATED-IMPORT-'||gen_random_uuid()::text; r record; inserted int:=0; archived int:=0; suppressed int:=0; before_j jsonb; scope_j jsonb; affected jsonb; previous_markers jsonb;
begin
 if actor is null or not coalesce(public.current_user_has_role('ADMIN'),false) then raise exception 'ADMIN required' using errcode='42501'; end if;
 if p_reviewed is distinct from true or jsonb_typeof(p_rows) is distinct from 'array' or jsonb_typeof(p_clear_slots) is distinct from 'array' then raise exception 'Invalid or unreviewed import' using errcode='22023'; end if;
 affected := p_rows || p_clear_slots;
 if jsonb_array_length(affected)=0 then raise exception 'Empty import' using errcode='22023'; end if;
 if exists(select 1 from jsonb_to_recordset(p_clear_slots) as a(schedule_date date,class_id uuid,period smallint) where a.schedule_date is null or a.class_id is null or a.period is null or a.period not between 0 and 6 or not exists(select 1 from public.classes c where c.id=a.class_id and c.is_active)) then raise exception 'Invalid clear slot' using errcode='22023'; end if;
 -- Prevent concurrent date/slot writers; consistent date/JP ordering. Scope is exact class/date pairs.
 for r in select distinct a.schedule_date,g.period from jsonb_to_recordset(affected) as a(schedule_date date) cross join generate_series(0,6) as g(period) order by a.schedule_date,g.period loop
  if r.schedule_date is null then raise exception 'Missing date'; end if;
  perform pg_advisory_xact_lock(hashtext(r.schedule_date::text||':'||r.period::text));
 end loop;
 -- Serialize writes which do not use the existing per-slot advisory lock, including legacy imports.
 lock table public.schedule_incidentals in share row exclusive mode;
 lock table public.academic_events in share row exclusive mode;
 if exists(select 1 from jsonb_to_recordset(p_rows) as a(schedule_date date,class_id uuid,period smallint,start_time time,end_time time,subject text,is_combined boolean,teacher_ids uuid[]) where a.schedule_date is null or a.class_id is null or a.period is null or a.period not between 0 and 6 or a.start_time is null or a.end_time is null or a.start_time>=a.end_time or nullif(btrim(a.subject),'') is null or a.is_combined is null or coalesce(cardinality(a.teacher_ids),0) not between 1 and 6 or array_position(a.teacher_ids,null) is not null or cardinality(a.teacher_ids)<>(select count(distinct t) from unnest(a.teacher_ids) t) or not exists(select 1 from public.classes c where c.id=a.class_id and c.is_active) or exists(select 1 from unnest(a.teacher_ids) t(id) where not exists(select 1 from public.teachers q where q.id=t.id and q.is_active))) then raise exception 'Invalid class, period, time, subject or teacher team' using errcode='22023'; end if;
 if exists(select 1 from jsonb_to_recordset(affected) as a(schedule_date date,class_id uuid,period smallint) group by a.schedule_date,a.class_id,a.period having count(*)>1) then raise exception 'Duplicate class/date/JP' using errcode='22023'; end if;
 if exists(with x as materialized (select * from jsonb_to_recordset(p_rows) as a(schedule_date date,class_id uuid,period smallint,start_time time,end_time time,subject text,is_combined boolean,teacher_ids uuid[])) select 1 from x a join x b on a.schedule_date=b.schedule_date and a.start_time<b.end_time and b.start_time<a.end_time and (a.class_id,a.period)<(b.class_id,b.period) where a.class_id=b.class_id or (a.teacher_ids&&b.teacher_ids and not(a.is_combined and b.is_combined and a.period=b.period and a.start_time=b.start_time and a.end_time=b.end_time and lower(btrim(a.subject))=lower(btrim(b.subject)) and a.teacher_ids@>b.teacher_ids and b.teacher_ids@>a.teacher_ids))) then raise exception 'Teacher/class interval conflict inside import' using errcode='22023'; end if;
 -- The normal-mode import does not change exam periods. An overlapping published
 -- exam can still control automatic mode; the preview explicitly warns staff.
 -- Archive ONLY old incidentals in explicitly reviewed date/class scope. Include teacher overrides in audit.
 select coalesce(jsonb_agg(jsonb_build_object('row',to_jsonb(si),'teachers',coalesce((select jsonb_agg(to_jsonb(t) order by t.position) from public.schedule_incidental_teacher_overrides t where t.incidental_id=si.id),'[]'::jsonb))),'[]'::jsonb) into before_j from public.schedule_incidentals si where si.deleted_at is null and exists(select 1 from jsonb_to_recordset(affected) as a(schedule_date date,class_id uuid,period smallint) where (a.schedule_date,a.class_id,a.period)=(si.schedule_date,si.class_id,si.period));
 update public.schedule_incidentals si set deleted_at=clock_timestamp(),deleted_by=actor,updated_at=clock_timestamp() where si.deleted_at is null and exists(select 1 from jsonb_to_recordset(affected) as a(schedule_date date,class_id uuid,period smallint) where (a.schedule_date,a.class_id,a.period)=(si.schedule_date,si.class_id,si.period));
 get diagnostics archived=row_count;
 -- Existing import-generated cancellations only, leaving unrelated calendar events intact.
 perform set_config('ejadwal.calendar_bulk_mode','on',true);
 select coalesce(jsonb_agg(to_jsonb(ae)),'[]'::jsonb) into previous_markers from public.academic_events ae where ae.status='ACTIVE' and ae.admin_group_code like 'DATED-IMPORT-%' and ae.event_name='JP kosong — Impor Jadwal' and ae.scope='CLASS' and ae.date_start=ae.date_end and ae.period_start=ae.period_end and exists(select 1 from jsonb_to_recordset(affected) as a(schedule_date date,class_id uuid,period smallint) where (a.schedule_date,a.class_id,a.period)=(ae.date_start,ae.class_id,ae.period_start));
 update public.academic_events ae set status='INACTIVE' where ae.status='ACTIVE' and ae.admin_group_code like 'DATED-IMPORT-%' and ae.event_name='JP kosong — Impor Jadwal' and ae.scope='CLASS' and ae.date_start=ae.date_end and ae.period_start=ae.period_end and exists(select 1 from jsonb_to_recordset(affected) as a(schedule_date date,class_id uuid,period smallint) where (a.schedule_date,a.class_id,a.period)=(ae.date_start,ae.class_id,ae.period_start));
 -- One set-based insert of new dated lessons and teacher teams; inherited room is not fabricated.
 with input as materialized (select * from jsonb_to_recordset(p_rows) as a(schedule_date date,class_id uuid,period smallint,start_time time,end_time time,subject text,is_combined boolean,teacher_ids uuid[])), new_rows as (
 insert into public.schedule_incidentals(schedule_date,class_id,period,kind,override_subject,override_start_time,override_end_time,override_is_combined,override_class_mode,override_special_note,reason,public_import_reason,incidental_type)
 select a.schedule_date,a.class_id,a.period,case when exists(select 1 from public.schedule_master m where m.class_id=a.class_id and m.day_of_week=extract(isodow from a.schedule_date) and m.period=a.period and m.is_active and m.deleted_at is null) then 'OVERRIDE' else 'ADDITIONAL' end,btrim(a.subject),a.start_time,a.end_time,a.is_combined,case when a.is_combined then 'COMBINED' else 'NORMAL' end,'',nullif(btrim(coalesce(p_reason,'')),''),nullif(btrim(coalesce(p_reason,'')),''),'Perubahan Jadwal' from input a returning id,schedule_date,class_id,period
 ), teams as (insert into public.schedule_incidental_teacher_overrides(incidental_id,position,action,teacher_id,teacher_name_snapshot)
 select n.id,t.position::smallint,'SET',q.id,q.full_name from new_rows n join input a using(schedule_date,class_id,period) cross join lateral unnest(a.teacher_ids) with ordinality t(id,position) join public.teachers q on q.id=t.id returning incidental_id)
 select count(*) into inserted from new_rows;
 if inserted<>jsonb_array_length(p_rows) then raise exception 'Incomplete import'; end if;
 -- Internal reversible empty-slot markers preserve the weekly baseline. These
 -- are not school events in the schedule UI and may be replaced by new teaching.
 insert into public.academic_events(admin_group_code,date_start,date_end,event_name,event_type,scope,class_id,period_start,period_end,status)
 select batch,t.schedule_date,t.schedule_date,'JP kosong — Impor Jadwal','Perubahan Jadwal','CLASS',t.class_id,t.period,t.period,'ACTIVE'
 from jsonb_to_recordset(p_clear_slots) as t(schedule_date date,class_id uuid,period smallint);
 get diagnostics suppressed=row_count;
 perform set_config('ejadwal.calendar_bulk_mode','off',true);
 select jsonb_agg(to_jsonb(t)) into scope_j from (select distinct schedule_date,class_id from jsonb_to_recordset(affected) as a(schedule_date date,class_id uuid)) t;
 -- Existing version capture recognizes SCHEDULE_IMPORT_PUBLISH; records one snapshot at commit.
 insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,before_data,after_data) values(actor,'SCHEDULE_IMPORT_PUBLISH','SCHEDULE_INCIDENTAL',batch,jsonb_build_object('archived_incidentals',before_j,'previous_empty_markers',previous_markers),jsonb_build_object('mode','DATED_IMPORT','source',p_source,'reason',nullif(btrim(coalesce(p_reason,'')),''),'inserted',inserted,'archived',archived,'suppressed',suppressed,'cleared_slots',p_clear_slots,'scope',scope_j));
 return jsonb_build_object('batch',batch,'inserted',inserted,'archived',archived,'suppressed',suppressed);
end $$;
revoke all on function public.ejadwal_publish_dated_schedule_import_v3(jsonb,jsonb,text,boolean,text) from public,anon,authenticated;
grant execute on function public.ejadwal_publish_dated_schedule_import_v3(jsonb,jsonb,text,boolean,text) to authenticated;


-- Preserve intentional suppression of inherited master notes on later edits of an imported row.
create or replace function public.ejadwal_preserve_explicit_incidental_note_v1()
returns trigger language plpgsql security invoker set search_path='' as $$
begin
 if current_setting('ejadwal.rollback_mode',true)='on' then return new; end if;
 if new.override_special_note is null and (old.override_special_note = '' or old.reason ~* '^Impor Jadwal • DATED-IMPORT-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$') then
  new.override_special_note := '';
 end if;
 return new;
end $$;
revoke all on function public.ejadwal_preserve_explicit_incidental_note_v1() from public,anon,authenticated;
drop trigger if exists preserve_explicit_incidental_note on public.schedule_incidentals;
create trigger preserve_explicit_incidental_note before update of override_special_note on public.schedule_incidentals for each row execute function public.ejadwal_preserve_explicit_incidental_note_v1();
-- Preserve public label in version rollback. Existing snapshot uses to_jsonb(si).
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
      public_import_reason text,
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
      override_is_combined, override_special_note, reason, public_import_reason, incidental_type, legacy_row_id,
      created_at, updated_at, deleted_at, deleted_by, override_class_mode,
      override_start_time, override_end_time, copied_from_incidental_id
    ) values (
      r.id, r.schedule_date, r.class_id, r.period, coalesce(r.kind, 'OVERRIDE'), r.override_subject,
      r.override_room_id, r.override_is_combined, r.override_special_note, r.reason, r.public_import_reason, r.incidental_type,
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
          public_import_reason = excluded.public_import_reason,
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

-- Public projection: only the deliberately public import label. Leave/duty reasons stay redacted.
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
    select id,schedule_date,class_id,period,kind,override_subject,override_start_time,override_end_time,override_room_id,override_is_combined,override_class_mode,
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
