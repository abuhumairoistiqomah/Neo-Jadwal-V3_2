begin;
-- Refuse rollback while draft controlling exists: old import cannot safely replace its referenced sessions.
do $$ begin if exists(select 1 from public.ejadwal_exam_controlling c join public.ejadwal_exam_events e on e.id=c.event_id where e.status='DRAFT') then raise exception 'Draft controlling exists; resolve before rollback'; end if; end $$;
create or replace function public.ejadwal_replace_exam_draft_data_v1(p_event_id uuid,p_expected_updated_at timestamptz,p_payload jsonb)
returns timestamptz language plpgsql security definer set search_path='' as $$
declare e public.ejadwal_exam_events%rowtype; k text; stamp timestamptz;
begin
  if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
  select * into e from public.ejadwal_exam_events where id=p_event_id for update;
  if not found or e.deleted_at is not null or e.status<>'DRAFT' or e.updated_at is distinct from p_expected_updated_at then raise exception 'Draft changed or locked; reload before editing' using errcode='40001'; end if;
  if jsonb_typeof(p_payload) is distinct from 'object' or pg_column_size(p_payload)>4000000 then raise exception 'Invalid exam draft payload' using errcode='22023'; end if;
  foreach k in array array['sessions','rooms','room_classes','slots','subjects'] loop
    if jsonb_typeof(p_payload->k) is distinct from 'array' then raise exception 'Missing array: %',k using errcode='22023'; end if;
  end loop;
  if jsonb_array_length(p_payload->'sessions') not between 1 and 500 or jsonb_array_length(p_payload->'rooms') not between 1 and 200 or jsonb_array_length(p_payload->'room_classes')>3000 or jsonb_array_length(p_payload->'slots') not between 1 and 10000 or jsonb_array_length(p_payload->'subjects')>30000 then raise exception 'Exam draft exceeds limits or is empty' using errcode='22023'; end if;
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
 update public.ejadwal_exam_events set status='PUBLISHED',updated_at=greatest(clock_timestamp(),e.updated_at+interval '1 microsecond'),updated_by=auth.uid() where id=e.id returning updated_at into stamp;
 return stamp;
end $$;
drop function public.ejadwal_replace_exam_draft_data_v2(uuid,timestamptz,jsonb);
commit;
