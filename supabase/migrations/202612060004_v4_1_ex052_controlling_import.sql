-- EX05.2: atomic controlling matrix import; existing role/row locks retained.
begin;
create or replace function public.ejadwal_replace_exam_draft_data_v1(p_event_id uuid,p_expected_updated_at timestamptz,p_payload jsonb)
returns timestamptz language plpgsql security definer set search_path='' as $$
declare e public.ejadwal_exam_events%rowtype; k text; stamp timestamptz; previous_control jsonb; next_control jsonb;
begin
  if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
  select * into e from public.ejadwal_exam_events where id=p_event_id for update;
  if not found or e.deleted_at is not null or e.status<>'DRAFT' or e.updated_at is distinct from p_expected_updated_at then raise exception 'Draft changed or locked; reload before editing' using errcode='40001'; end if;
  if jsonb_typeof(p_payload) is distinct from 'object' or pg_column_size(p_payload)>4000000 then raise exception 'Invalid exam draft payload' using errcode='22023'; end if;
  foreach k in array array['sessions','rooms','room_classes','slots','subjects'] loop
    if jsonb_typeof(p_payload->k) is distinct from 'array' then raise exception 'Missing array: %',k using errcode='22023'; end if;
  end loop;
  if jsonb_array_length(p_payload->'sessions') not between 1 and 500 or jsonb_array_length(p_payload->'rooms') not between 1 and 200 or jsonb_array_length(p_payload->'room_classes')>3000 or jsonb_array_length(p_payload->'slots') not between 1 and 10000 or jsonb_array_length(p_payload->'subjects')>30000 then raise exception 'Exam draft exceeds limits or is empty' using errcode='22023'; end if;
  if p_payload ? 'controlling' then
    if jsonb_typeof(p_payload->'controlling') is distinct from 'array' then raise exception 'Invalid controlling array'; end if;
    if jsonb_array_length(p_payload->'controlling')>10000 then raise exception 'Too many controlling duties'; end if;
  elsif exists(select 1 from public.ejadwal_exam_controlling where event_id=e.id) then
    raise exception 'Controlling data exists; use updated importer';
  end if;
  select coalesce(jsonb_agg(to_jsonb(c) order by c.id),'[]'::jsonb) into previous_control from public.ejadwal_exam_controlling c where c.event_id=e.id;
  -- Draft only: audit the old controlling rows, then replace before deleting referenced sessions.
  delete from public.ejadwal_exam_controlling where event_id=e.id;
  -- Any exception below rolls back deletions and insertions together.
  delete from public.ejadwal_exam_slots where event_id=p_event_id;
  delete from public.ejadwal_exam_room_classes where event_id=p_event_id;
  delete from public.ejadwal_exam_sessions where event_id=p_event_id;
  delete from public.ejadwal_exam_rooms where event_id=p_event_id;
  insert into public.ejadwal_exam_sessions(event_id,exam_date,session_code,start_time,end_time)
  select p_event_id,r.exam_date,r.session_code,r.start_time,r.end_time from jsonb_to_recordset(p_payload->'sessions') as r(exam_date date,session_code text,start_time time,end_time time);
  if exists(select 1 from public.ejadwal_exam_sessions s where s.event_id=p_event_id and s.exam_date not between e.date_start and e.date_end) then raise exception 'Session outside exam period' using errcode='22023'; end if;
  if exists(select 1 from public.ejadwal_exam_sessions a join public.ejadwal_exam_sessions b on b.event_id=a.event_id and b.exam_date=a.exam_date and b.session_code>a.session_code and a.start_time<b.end_time and b.start_time<a.end_time where a.event_id=p_event_id) then raise exception 'Overlapping exam sessions' using errcode='22023'; end if;
  insert into public.ejadwal_exam_rooms(event_id,room_code,physical_room_id)
  select p_event_id,r.room_code,r.physical_room_id from jsonb_to_recordset(p_payload->'rooms') as r(room_code text,physical_room_id text);
  insert into public.ejadwal_exam_room_classes(event_id,room_code,class_id)
  select p_event_id,r.room_code,r.class_id from jsonb_to_recordset(p_payload->'room_classes') as r(room_code text,class_id uuid);
  insert into public.ejadwal_exam_slots(event_id,exam_date,session_code,room_code,teacher_id)
  select p_event_id,r.exam_date,r.session_code,r.room_code,r.teacher_id from jsonb_to_recordset(p_payload->'slots') as r(exam_date date,session_code text,room_code text,teacher_id uuid);
  insert into public.ejadwal_exam_slot_subjects(event_id,exam_date,session_code,room_code,class_id,subject)
  select p_event_id,r.exam_date,r.session_code,r.room_code,r.class_id,btrim(r.subject) from jsonb_to_recordset(p_payload->'subjects') as r(exam_date date,session_code text,room_code text,class_id uuid,subject text);
  if exists(select 1 from public.ejadwal_exam_room_classes r join public.classes c on c.id=r.class_id where r.event_id=p_event_id and not c.is_active) then raise exception 'Inactive class in exam draft' using errcode='22023'; end if;
  if exists(select 1 from public.ejadwal_exam_slots s join public.teachers t on t.id=s.teacher_id where s.event_id=p_event_id and not t.is_active) then raise exception 'Inactive teacher in exam draft' using errcode='22023'; end if;
  if exists(select 1 from public.ejadwal_exam_rooms r join public.rooms m on m.id=r.physical_room_id where r.event_id=p_event_id and m.status<>'ACTIVE') then raise exception 'Inactive physical room in exam draft' using errcode='22023'; end if;
  if exists(select 1 from public.ejadwal_exam_slots s where s.event_id=p_event_id and s.session_code<>'HR' and not exists(select 1 from public.ejadwal_exam_slot_subjects p where (p.event_id,p.exam_date,p.session_code,p.room_code)=(s.event_id,s.exam_date,s.session_code,s.room_code))) then raise exception 'Exam slot has no class/subject' using errcode='22023'; end if;
  -- Same class may be split into multiple rooms, but must have the same subject in a given session.
  if exists(select 1 from public.ejadwal_exam_slot_subjects where event_id=p_event_id group by exam_date,session_code,class_id having count(distinct lower(btrim(subject)))>1) then raise exception 'Conflicting subjects for split class' using errcode='22023'; end if;
  if exists(select 1 from jsonb_to_recordset(coalesce(p_payload->'controlling','[]'::jsonb)) as r(exam_date date,session_code text,teacher_id uuid,area text)
    where r.teacher_id is null or not exists(select 1 from public.teachers t where t.id=r.teacher_id and t.is_active)
      or r.area is null or char_length(btrim(r.area)) not between 1 and 120
      or not exists(select 1 from public.ejadwal_exam_sessions j where j.event_id=e.id and j.exam_date=r.exam_date and j.session_code=r.session_code and j.deleted_at is null)
      or exists(select 1 from public.ejadwal_exam_slots a where a.event_id=e.id and a.exam_date=r.exam_date and a.session_code=r.session_code and a.teacher_id=r.teacher_id and a.deleted_at is null)
      or public.ejadwal_exam_regular_full_day_v1(r.teacher_id,r.exam_date)) then raise exception 'Invalid or unavailable controlling assignment'; end if;
  insert into public.ejadwal_exam_controlling(event_id,exam_date,session_code,teacher_id,area,updated_by)
    select e.id,r.exam_date,r.session_code,r.teacher_id,btrim(r.area),auth.uid() from jsonb_to_recordset(coalesce(p_payload->'controlling','[]'::jsonb)) as r(exam_date date,session_code text,teacher_id uuid,area text);
  select coalesce(jsonb_agg(to_jsonb(c) order by c.id),'[]'::jsonb) into next_control from public.ejadwal_exam_controlling c where c.event_id=e.id;
  if previous_control<>'[]'::jsonb or next_control<>'[]'::jsonb then
    insert into public.ejadwal_exam_maintenance_audit(event_id,action,actor,before_data,after_data) values(e.id,'CONTROL_DRAFT_IMPORT',auth.uid(),previous_control,next_control);
  end if;
  update public.ejadwal_exam_events set updated_at=greatest(clock_timestamp(),e.updated_at+interval '1 microsecond'),updated_by=auth.uid() where id=p_event_id returning updated_at into stamp;
  return stamp;
end $$;

create or replace function public.ejadwal_exam_draft_summary_v1(p_event_id uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
  if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
  select jsonb_build_object('event_id',e.id,'status',e.status,'updated_at',e.updated_at,
    'sessions',(select count(*) from public.ejadwal_exam_sessions where event_id=e.id and deleted_at is null),
    'rooms',(select count(*) from public.ejadwal_exam_rooms where event_id=e.id),
    'exam_slots',(select count(*) from public.ejadwal_exam_slots where event_id=e.id and deleted_at is null and session_code<>'HR'),
    'assigned',(select count(*) from public.ejadwal_exam_slots where event_id=e.id and deleted_at is null and session_code<>'HR' and teacher_id is not null),
    'waiting',(select count(*) from public.ejadwal_exam_slots where event_id=e.id and deleted_at is null and session_code<>'HR' and teacher_id is null),
    'controlling',(select count(*) from public.ejadwal_exam_controlling c join public.ejadwal_exam_sessions j using(event_id,exam_date,session_code) where c.event_id=e.id and c.deleted_at is null and j.deleted_at is null),
    'subjects',(select count(*) from public.ejadwal_exam_slot_subjects p join public.ejadwal_exam_slots s using(event_id,exam_date,session_code,room_code) where p.event_id=e.id and s.deleted_at is null)) into result
  from public.ejadwal_exam_events e where e.id=p_event_id and e.deleted_at is null;
  if result is null then raise exception 'Exam event not found' using errcode='22023'; end if;
  return result;
end $$;

create or replace function public.ejadwal_publish_exam_v1(p_event_id uuid,p_expected_updated_at timestamptz,p_reviewed boolean)
returns timestamptz language plpgsql security definer set search_path='' as $$
declare e public.ejadwal_exam_events%rowtype; stamp timestamptz;
begin
 if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
 if p_reviewed is distinct from true then raise exception 'Review cross-context conflicts before publishing' using errcode='22023'; end if;
 perform pg_advisory_xact_lock(20261204, 2);
 select * into e from public.ejadwal_exam_events where id=p_event_id for update;
 if not found or e.deleted_at is not null or e.status<>'DRAFT' or e.updated_at is distinct from p_expected_updated_at then raise exception 'Draft changed or locked; reload before publishing' using errcode='40001'; end if;
 if exists(select 1 from public.ejadwal_exam_events x where x.id<>e.id and x.status in ('PUBLISHED','FINALIZED') and x.date_start<=e.date_end and e.date_start<=x.date_end) then raise exception 'Published exam periods overlap' using errcode='22023'; end if;
 if not exists(select 1 from public.ejadwal_exam_slots where event_id=e.id and deleted_at is null and session_code<>'HR') then raise exception 'No exam slots to publish' using errcode='22023'; end if;
 if exists(select 1 from public.ejadwal_exam_slots s join public.teachers t on t.id=s.teacher_id where s.event_id=e.id and s.deleted_at is null and not t.is_active) or exists(select 1 from public.ejadwal_exam_room_classes r join public.classes c on c.id=r.class_id where r.event_id=e.id and not c.is_active) then raise exception 'Inactive master identity; review draft' using errcode='22023'; end if;
 if exists(select 1 from public.ejadwal_exam_controlling c join public.teachers t on t.id=c.teacher_id join public.ejadwal_exam_sessions j using(event_id,exam_date,session_code)
   where c.event_id=e.id and c.deleted_at is null and (not t.is_active or j.deleted_at is not null or public.ejadwal_exam_regular_full_day_v1(c.teacher_id,c.exam_date) or exists(select 1 from public.ejadwal_exam_slots a where a.event_id=e.id and a.exam_date=c.exam_date and a.session_code=c.session_code and a.teacher_id=c.teacher_id and a.deleted_at is null))) then raise exception 'Controlling conflict or inactive identity; review draft'; end if;
 update public.ejadwal_exam_events set status='PUBLISHED',updated_at=greatest(clock_timestamp(),e.updated_at+interval '1 microsecond'),updated_by=auth.uid() where id=e.id returning updated_at into stamp;
 return stamp;
end $$;
-- New client uses explicit v2 to fail closed if the migration is missing.
create function public.ejadwal_replace_exam_draft_data_v2(p_event_id uuid,p_expected_updated_at timestamptz,p_payload jsonb)
returns timestamptz language plpgsql security invoker set search_path='' as $$
begin
 if jsonb_typeof(p_payload->'controlling') is distinct from 'array' then raise exception 'Explicit controlling array required'; end if;
 return public.ejadwal_replace_exam_draft_data_v1(p_event_id,p_expected_updated_at,p_payload);
end $$;
revoke all on function public.ejadwal_replace_exam_draft_data_v2(uuid,timestamptz,jsonb) from public,anon,authenticated;
grant execute on function public.ejadwal_replace_exam_draft_data_v2(uuid,timestamptz,jsonb) to authenticated;
commit;
