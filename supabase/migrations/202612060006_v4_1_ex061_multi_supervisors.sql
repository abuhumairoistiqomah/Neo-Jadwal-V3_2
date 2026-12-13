-- EX06.1: two independent supervisor positions sharing one room and subject roster.
-- Existing rows and Badal retain position 1. No data deleted.
begin;
alter table public.ejadwal_exam_slots add column supervisor_no integer not null default 1 check(supervisor_no in (1,2));
alter table public.ejadwal_exam_badal add column supervisor_no integer not null default 1 check(supervisor_no in (1,2));
alter table public.ejadwal_exam_slot_subjects add column anchor_no integer not null default 1 check(anchor_no=1);
-- Drop only the two foreign keys referencing the old room/session primary key.
do $$ declare c record; begin
 for c in select conrelid::regclass as rel,conname from pg_constraint where contype='f' and confrelid='public.ejadwal_exam_slots'::regclass and conrelid in ('public.ejadwal_exam_badal'::regclass,'public.ejadwal_exam_slot_subjects'::regclass) loop
 execute format('alter table %s drop constraint %I',c.rel,c.conname); end loop;
end $$;
alter table public.ejadwal_exam_slots drop constraint ejadwal_exam_slots_pkey;
alter table public.ejadwal_exam_badal drop constraint ejadwal_exam_badal_pkey;
alter table public.ejadwal_exam_slots add primary key(event_id,exam_date,session_code,room_code,supervisor_no);
alter table public.ejadwal_exam_badal add primary key(event_id,exam_date,session_code,room_code,supervisor_no);
alter table public.ejadwal_exam_slot_subjects add constraint ex061_subject_room_anchor foreign key(event_id,exam_date,session_code,room_code,anchor_no) references public.ejadwal_exam_slots(event_id,exam_date,session_code,room_code,supervisor_no) on delete cascade;
alter table public.ejadwal_exam_badal add constraint ex061_badal_position foreign key(event_id,exam_date,session_code,room_code,supervisor_no) references public.ejadwal_exam_slots(event_id,exam_date,session_code,room_code,supervisor_no);
-- Preserve existing view column order; append supervisor_no.
create or replace view public.ejadwal_exam_effective_v1 as
 select s.event_id,s.exam_date,s.session_code,s.room_code,s.teacher_id,s.deleted_at,
 coalesce(b.substitute_id,s.teacher_id) as effective_teacher_id,b.substitute_id is not null as is_badal,
 public.ejadwal_exam_regular_full_day_v1(coalesce(b.substitute_id,s.teacher_id),s.exam_date) or exists(select 1 from public.ejadwal_exam_leave_requests l where l.event_id=s.event_id and l.exam_date=s.exam_date and l.teacher_id=coalesce(b.substitute_id,s.teacher_id) and l.deleted_at is null and l.status='APPROVED' and s.session_code=any(l.session_codes)) as leave_approved,s.supervisor_no
 from public.ejadwal_exam_slots s left join public.ejadwal_exam_badal b on (b.event_id,b.exam_date,b.session_code,b.room_code,b.supervisor_no)=(s.event_id,s.exam_date,s.session_code,s.room_code,s.supervisor_no) and b.deleted_at is null;
revoke all on public.ejadwal_exam_effective_v1 from public,anon,authenticated;
-- Active position 2 must have an active position 1, checked after all writes in the transaction.
create function public.ejadwal_exam_position_guard_v1() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if exists(select 1 from public.ejadwal_exam_slots s where s.event_id=(case when tg_op='DELETE' then old.event_id else new.event_id end) and s.exam_date=(case when tg_op='DELETE' then old.exam_date else new.exam_date end) and s.session_code=(case when tg_op='DELETE' then old.session_code else new.session_code end) and s.room_code=(case when tg_op='DELETE' then old.room_code else new.room_code end) and s.supervisor_no=2 and s.deleted_at is null and not exists(select 1 from public.ejadwal_exam_slots a where (a.event_id,a.exam_date,a.session_code,a.room_code)=(s.event_id,s.exam_date,s.session_code,s.room_code) and a.supervisor_no=1 and a.deleted_at is null)) then raise exception 'Second supervisor requires active first position'; end if;
 return null;
end $$;
revoke all on function public.ejadwal_exam_position_guard_v1() from public,anon,authenticated;
create constraint trigger ex061_position_guard after insert or update or delete on public.ejadwal_exam_slots deferrable initially deferred for each row execute function public.ejadwal_exam_position_guard_v1();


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
  if coalesce(p_payload->>'supervisor_schema','')<>'2' and (exists(select 1 from jsonb_to_recordset(p_payload->'slots') r(supervisor_no integer) where coalesce(r.supervisor_no,1)<>1) or exists(select 1 from public.ejadwal_exam_slots s where s.event_id=e.id and s.supervisor_no=2)) then raise exception 'Multiple supervisors exist; use updated EX06.1 importer'; end if;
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
  insert into public.ejadwal_exam_slots(event_id,exam_date,session_code,room_code,teacher_id,supervisor_no)
  select p_event_id,r.exam_date,r.session_code,r.room_code,r.teacher_id,coalesce(r.supervisor_no,1) from jsonb_to_recordset(p_payload->'slots') as r(exam_date date,session_code text,room_code text,teacher_id uuid,supervisor_no integer);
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

create or replace function public.ejadwal_import_exam_dates_v1(p_event_id uuid,p_expected_updated_at timestamptz,p_payload jsonb,p_confirm_overwrite boolean,p_reviewed boolean)
returns timestamptz language plpgsql security definer set search_path='' as $$
declare e public.ejadwal_exam_events%rowtype; k text; stamp timestamptz; previous_control jsonb; next_control jsonb; target_dates date[]; before_j jsonb;
begin
  if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
  select * into e from public.ejadwal_exam_events where id=p_event_id for update;
  if not found or e.deleted_at is not null or e.status not in ('DRAFT','PUBLISHED') or e.updated_at is distinct from p_expected_updated_at then raise exception 'Exam changed or finalized; reload before importing' using errcode='40001'; end if;
  if jsonb_typeof(p_payload) is distinct from 'object' or pg_column_size(p_payload)>4000000 then raise exception 'Invalid exam draft payload' using errcode='22023'; end if;
  foreach k in array array['sessions','rooms','room_classes','slots','subjects'] loop
    if jsonb_typeof(p_payload->k) is distinct from 'array' then raise exception 'Missing array: %',k using errcode='22023'; end if;
  end loop;
  if jsonb_array_length(p_payload->'sessions') not between 1 and 500 or jsonb_array_length(p_payload->'rooms') not between 1 and 200 or jsonb_array_length(p_payload->'room_classes')>3000 or jsonb_array_length(p_payload->'slots') not between 1 and 10000 or jsonb_array_length(p_payload->'subjects')>30000 then raise exception 'Exam draft exceeds limits or is empty' using errcode='22023'; end if;
  if jsonb_typeof(p_payload->'controlling') is distinct from 'array' or jsonb_array_length(p_payload->'controlling')>10000 then raise exception 'Explicit controlling array required'; end if;
  if e.status='DRAFT' then return public.ejadwal_replace_exam_draft_data_v2(p_event_id,p_expected_updated_at,p_payload); end if;
  if p_reviewed is distinct from true then raise exception 'Review cross-context conflicts before published import'; end if;
  -- Only dates containing an actual imported duty are selected; blank template days never erase data.
  select array_agg(distinct d) into target_dates from (
    select r.exam_date d from jsonb_to_recordset(p_payload->'slots') r(exam_date date)
    union select r.exam_date from jsonb_to_recordset(p_payload->'controlling') r(exam_date date)
  ) x;
  if not exists(select 1 from jsonb_to_recordset(p_payload->'slots') r(session_code text) where r.session_code<>'HR') then raise exception 'No exam slots to import'; end if;
  if target_dates is null or array_position(target_dates,null) is not null or exists(select 1 from unnest(target_dates) d where d not between e.date_start and e.date_end) then raise exception 'Invalid import dates'; end if;
  if exists(select 1 from public.ejadwal_exam_sessions s where s.event_id=e.id and s.exam_date=any(target_dates)) and p_confirm_overwrite is distinct from true then raise exception 'Existing dates require overwrite confirmation'; end if;
  if coalesce(p_payload->>'supervisor_schema','')<>'2' and (exists(select 1 from jsonb_to_recordset(p_payload->'slots') r(supervisor_no integer) where coalesce(r.supervisor_no,1)<>1) or exists(select 1 from public.ejadwal_exam_slots s where s.event_id=e.id and s.supervisor_no=2 and s.exam_date=any(target_dates))) then raise exception 'Multiple supervisors exist; use updated EX06.1 importer'; end if;
  -- Leave attaches to session identity, not clock time. Keep active referenced sessions.
  if exists(select 1 from public.ejadwal_exam_leave_requests l cross join lateral unnest(l.session_codes) as codes(code)
     where l.event_id=e.id and l.exam_date=any(target_dates) and l.deleted_at is null and l.status in ('PENDING','APPROVED')
     and not exists(select 1 from jsonb_to_recordset(p_payload->'sessions') r(exam_date date,session_code text) where r.exam_date=l.exam_date and r.session_code=codes.code)) then
    raise exception 'Import removes a session with active leave; correct the session manually'; end if;
  -- Keep the original identity and subjects of slots with any Badal history, including archived Badal.
  if exists(select 1 from public.ejadwal_exam_badal b join public.ejadwal_exam_slots s using(event_id,exam_date,session_code,room_code,supervisor_no)
    where b.event_id=e.id and b.exam_date=any(target_dates) and (
      (s.deleted_at is null and not exists(select 1 from jsonb_to_recordset(p_payload->'slots') r(exam_date date,session_code text,room_code text,teacher_id uuid,supervisor_no integer) where (r.exam_date,r.session_code,r.room_code,coalesce(r.supervisor_no,1))=(s.exam_date,s.session_code,s.room_code,s.supervisor_no) and r.teacher_id is not distinct from s.teacher_id))
      or (s.deleted_at is not null and exists(select 1 from jsonb_to_recordset(p_payload->'slots') r(exam_date date,session_code text,room_code text,supervisor_no integer) where (r.exam_date,r.session_code,r.room_code,coalesce(r.supervisor_no,1))=(s.exam_date,s.session_code,s.room_code,s.supervisor_no)))
      or (s.deleted_at is null and (select coalesce(jsonb_agg(jsonb_build_array(p.class_id,p.subject) order by p.class_id),'[]'::jsonb) from public.ejadwal_exam_slot_subjects p where (p.event_id,p.exam_date,p.session_code,p.room_code)=(s.event_id,s.exam_date,s.session_code,s.room_code)) is distinct from (select coalesce(jsonb_agg(jsonb_build_array(r.class_id,btrim(r.subject)) order by r.class_id),'[]'::jsonb) from jsonb_to_recordset(p_payload->'subjects') r(exam_date date,session_code text,room_code text,class_id uuid,subject text) where (r.exam_date,r.session_code,r.room_code)=(s.exam_date,s.session_code,s.room_code)))
    )) then raise exception 'Import changes a slot with Badal history; retain its original teacher and subjects or correct manually'; end if;
  if exists(select 1 from jsonb_to_recordset(p_payload->'subjects') r(exam_date date) where r.exam_date is null or not(r.exam_date=any(target_dates))) then raise exception 'Subject outside target dates'; end if;
  select jsonb_build_object('dates',to_jsonb(target_dates),'sessions',(select coalesce(jsonb_agg(to_jsonb(s)),'[]'::jsonb) from public.ejadwal_exam_sessions s where s.event_id=e.id and s.exam_date=any(target_dates)), 'slots',(select coalesce(jsonb_agg(to_jsonb(s)),'[]'::jsonb) from public.ejadwal_exam_slots s where s.event_id=e.id and s.exam_date=any(target_dates)), 'subjects',(select coalesce(jsonb_agg(to_jsonb(s)),'[]'::jsonb) from public.ejadwal_exam_slot_subjects s where s.event_id=e.id and s.exam_date=any(target_dates)), 'controlling',(select coalesce(jsonb_agg(to_jsonb(s)),'[]'::jsonb) from public.ejadwal_exam_controlling s where s.event_id=e.id and s.exam_date=any(target_dates))) into before_j;
  -- Keep archived controlling rows and session keys; archive the previous active duties.
  update public.ejadwal_exam_controlling set deleted_at=clock_timestamp(),updated_at=clock_timestamp(),updated_by=auth.uid() where event_id=e.id and exam_date=any(target_dates) and deleted_at is null;
  update public.ejadwal_exam_slots set deleted_at=clock_timestamp() where event_id=e.id and exam_date=any(target_dates) and deleted_at is null;
  update public.ejadwal_exam_sessions set deleted_at=clock_timestamp() where event_id=e.id and exam_date=any(target_dates) and deleted_at is null;
  insert into public.ejadwal_exam_sessions(event_id,exam_date,session_code,start_time,end_time)
  select p_event_id,r.exam_date,r.session_code,r.start_time,r.end_time from jsonb_to_recordset(p_payload->'sessions') as r(exam_date date,session_code text,start_time time,end_time time) where r.exam_date=any(target_dates)
  on conflict(event_id,exam_date,session_code) do update set start_time=excluded.start_time,end_time=excluded.end_time,deleted_at=null;
  if exists(select 1 from public.ejadwal_exam_sessions s where s.event_id=p_event_id and s.exam_date not between e.date_start and e.date_end) then raise exception 'Session outside exam period' using errcode='22023'; end if;
  if exists(select 1 from public.ejadwal_exam_sessions a join public.ejadwal_exam_sessions b on b.event_id=a.event_id and b.exam_date=a.exam_date and b.session_code>a.session_code and a.start_time<b.end_time and b.start_time<a.end_time where a.event_id=p_event_id and a.exam_date=any(target_dates) and a.deleted_at is null and b.deleted_at is null) then raise exception 'Overlapping exam sessions' using errcode='22023'; end if;
  insert into public.ejadwal_exam_rooms(event_id,room_code,physical_room_id)
  select p_event_id,r.room_code,r.physical_room_id from jsonb_to_recordset(p_payload->'rooms') as r(room_code text,physical_room_id text) on conflict(event_id,room_code) do nothing;
  insert into public.ejadwal_exam_room_classes(event_id,room_code,class_id)
  select p_event_id,r.room_code,r.class_id from jsonb_to_recordset(p_payload->'room_classes') as r(room_code text,class_id uuid) on conflict do nothing;
  insert into public.ejadwal_exam_slots(event_id,exam_date,session_code,room_code,teacher_id,supervisor_no)
  select p_event_id,r.exam_date,r.session_code,r.room_code,r.teacher_id,coalesce(r.supervisor_no,1) from jsonb_to_recordset(p_payload->'slots') as r(exam_date date,session_code text,room_code text,teacher_id uuid,supervisor_no integer)
  on conflict(event_id,exam_date,session_code,room_code,supervisor_no) do update set teacher_id=excluded.teacher_id,deleted_at=null;
  delete from public.ejadwal_exam_slot_subjects p using public.ejadwal_exam_slots s where (p.event_id,p.exam_date,p.session_code,p.room_code)=(s.event_id,s.exam_date,s.session_code,s.room_code) and s.event_id=e.id and s.exam_date=any(target_dates) and s.deleted_at is null;
  insert into public.ejadwal_exam_slot_subjects(event_id,exam_date,session_code,room_code,class_id,subject)
  select p_event_id,r.exam_date,r.session_code,r.room_code,r.class_id,btrim(r.subject) from jsonb_to_recordset(p_payload->'subjects') as r(exam_date date,session_code text,room_code text,class_id uuid,subject text);
  if exists(select 1 from jsonb_to_recordset(p_payload->'subjects') r(exam_date date,session_code text,room_code text) where not exists(select 1 from public.ejadwal_exam_slots s where s.event_id=e.id and s.exam_date=r.exam_date and s.session_code=r.session_code and s.room_code=r.room_code and s.deleted_at is null)) then raise exception 'Subject references inactive slot'; end if;
  if exists(select 1 from public.ejadwal_exam_room_classes r join public.classes c on c.id=r.class_id where r.event_id=p_event_id and exists(select 1 from jsonb_to_recordset(p_payload->'room_classes') x(room_code text,class_id uuid) where x.room_code=r.room_code and x.class_id=r.class_id) and not c.is_active) then raise exception 'Inactive class in exam draft' using errcode='22023'; end if;
  if exists(select 1 from public.ejadwal_exam_slots s join public.ejadwal_exam_sessions j using(event_id,exam_date,session_code) where s.event_id=e.id and s.exam_date=any(target_dates) and s.deleted_at is null and j.deleted_at is not null) then raise exception 'Slot references inactive session'; end if;
  if exists(select 1 from public.ejadwal_exam_slots s join public.teachers t on t.id=s.teacher_id where s.event_id=p_event_id and s.exam_date=any(target_dates) and s.deleted_at is null and not t.is_active) then raise exception 'Inactive teacher in exam draft' using errcode='22023'; end if;
  if exists(select 1 from public.ejadwal_exam_rooms r join public.rooms m on m.id=r.physical_room_id where r.event_id=p_event_id and exists(select 1 from jsonb_to_recordset(p_payload->'rooms') x(room_code text) where x.room_code=r.room_code) and m.status<>'ACTIVE') then raise exception 'Inactive physical room in exam draft' using errcode='22023'; end if;
  if exists(select 1 from public.ejadwal_exam_slots s where s.event_id=p_event_id and s.exam_date=any(target_dates) and s.deleted_at is null and s.session_code<>'HR' and not exists(select 1 from public.ejadwal_exam_slot_subjects p where (p.event_id,p.exam_date,p.session_code,p.room_code)=(s.event_id,s.exam_date,s.session_code,s.room_code))) then raise exception 'Exam slot has no class/subject' using errcode='22023'; end if;
  -- Same class may be split into multiple rooms, but must have the same subject in a given session.
  if exists(select 1 from public.ejadwal_exam_slot_subjects p where p.event_id=p_event_id and p.exam_date=any(target_dates) and exists(select 1 from public.ejadwal_exam_slots s where (s.event_id,s.exam_date,s.session_code,s.room_code)=(p.event_id,p.exam_date,p.session_code,p.room_code) and s.deleted_at is null) group by exam_date,session_code,class_id having count(distinct lower(btrim(subject)))>1) then raise exception 'Conflicting subjects for split class' using errcode='22023'; end if;
  if exists(select 1 from jsonb_to_recordset(coalesce(p_payload->'controlling','[]'::jsonb)) as r(exam_date date,session_code text,teacher_id uuid,area text)
    where r.teacher_id is null or not exists(select 1 from public.teachers t where t.id=r.teacher_id and t.is_active)
      or r.area is null or char_length(btrim(r.area)) not between 1 and 120
      or not exists(select 1 from public.ejadwal_exam_sessions j where j.event_id=e.id and j.exam_date=r.exam_date and j.session_code=r.session_code and j.deleted_at is null)
      or exists(select 1 from public.ejadwal_exam_slots a where a.event_id=e.id and a.exam_date=r.exam_date and a.session_code=r.session_code and a.teacher_id=r.teacher_id and a.deleted_at is null)
      or public.ejadwal_exam_regular_full_day_v1(r.teacher_id,r.exam_date)) then raise exception 'Invalid or unavailable controlling assignment'; end if;
  insert into public.ejadwal_exam_controlling(event_id,exam_date,session_code,teacher_id,area,updated_by)
    select e.id,r.exam_date,r.session_code,r.teacher_id,btrim(r.area),auth.uid() from jsonb_to_recordset(coalesce(p_payload->'controlling','[]'::jsonb)) as r(exam_date date,session_code text,teacher_id uuid,area text);
  if exists(select 1 from public.ejadwal_exam_effective_v1 s where s.event_id=e.id and s.exam_date=any(target_dates) and s.deleted_at is null and s.effective_teacher_id is not null group by s.exam_date,s.session_code,s.effective_teacher_id having count(*)>1) then raise exception 'Import conflicts with existing Badal'; end if;
  if exists(select 1 from public.ejadwal_exam_controlling c join public.ejadwal_exam_effective_v1 s on (s.event_id,s.exam_date,s.session_code,s.effective_teacher_id)=(c.event_id,c.exam_date,c.session_code,c.teacher_id) where c.event_id=e.id and c.exam_date=any(target_dates) and c.deleted_at is null and s.deleted_at is null) then raise exception 'Controlling conflicts with existing Badal'; end if;
  if exists(select 1 from public.ejadwal_exam_controlling c join public.ejadwal_exam_leave_requests l on l.event_id=c.event_id and l.exam_date=c.exam_date and l.teacher_id=c.teacher_id and c.session_code=any(l.session_codes) where c.event_id=e.id and c.exam_date=any(target_dates) and c.deleted_at is null and l.deleted_at is null and l.status in ('PENDING','APPROVED')) then raise exception 'Controller has active exam leave'; end if;
  insert into public.ejadwal_exam_maintenance_audit(event_id,action,actor,before_data,after_data) values(e.id,'PUBLISHED_DATE_IMPORT',auth.uid(),before_j,p_payload||jsonb_build_object('dates',to_jsonb(target_dates)));
  update public.ejadwal_exam_events set updated_at=greatest(clock_timestamp(),e.updated_at+interval '1 microsecond'),updated_by=auth.uid() where id=p_event_id returning updated_at into stamp;
  return stamp;
end $$;

create or replace function public.ejadwal_exam_badal_day_v1(p_event_id uuid,p_date date) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare e public.ejadwal_exam_events%rowtype;
begin
 if auth.uid() is null or not (coalesce(public.current_user_is_staff(),false) or coalesce(public.current_user_has_role('EXAM_COMMITTEE'),false)) then raise exception 'Exam read access required' using errcode='42501'; end if;
 select * into e from public.ejadwal_exam_events where id=p_event_id and deleted_at is null and status in ('PUBLISHED','FINALIZED');
 if not found or p_date is null or p_date not between e.date_start and e.date_end then raise exception 'Invalid exam date'; end if;
 return (with effective as materialized (select s.*,j.start_time,j.end_time from public.ejadwal_exam_effective_v1 s join public.ejadwal_exam_sessions j using(event_id,exam_date,session_code) where s.event_id=e.id and s.deleted_at is null and j.deleted_at is null),
 load as (select effective_teacher_id,count(*) filter(where session_code<>'HR' and not leave_approved) as total,count(*) filter(where exam_date=p_date and session_code<>'HR' and not leave_approved) as daily,count(*) filter(where is_badal and session_code<>'HR' and not leave_approved) as badal,coalesce(sum(extract(epoch from (end_time-start_time))/60) filter(where session_code<>'HR' and not leave_approved),0) as minutes from effective group by effective_teacher_id),
 sessions as (select session_code,start_time,end_time from public.ejadwal_exam_sessions where event_id=e.id and exam_date=p_date and deleted_at is null),
 teachers as (select t.id,t.full_name,t.gender,coalesce(l.total,0) total,coalesce(l.daily,0) daily,coalesce(l.badal,0) badal,coalesce(l.minutes,0) minutes, (select coalesce(jsonb_object_agg(j.session_code,case when public.ejadwal_exam_regular_full_day_v1(t.id,p_date) or exists(select 1 from public.ejadwal_exam_leave_requests q where q.event_id=e.id and q.exam_date=p_date and q.teacher_id=t.id and q.deleted_at is null and q.status in ('PENDING','APPROVED') and j.session_code=any(q.session_codes)) then 'LEAVE' when exists(select 1 from effective s where s.exam_date=p_date and s.session_code=j.session_code and s.effective_teacher_id=t.id) then 'BUSY' when exists(select 1 from public.ejadwal_exam_controlling c where c.event_id=e.id and c.exam_date=p_date and c.session_code=j.session_code and c.teacher_id=t.id and c.deleted_at is null) then 'BUSY' else 'FREE' end),'{}'::jsonb) from sessions j) states,
 (select coalesce(jsonb_object_agg(j.session_code,to_jsonb(array_remove(array[
 case when exists(select 1 from public.schedule_master m join public.schedule_master_teachers mt on mt.schedule_id=m.id where mt.teacher_id=t.id and m.is_active and m.deleted_at is null and m.day_of_week=extract(isodow from p_date) and m.start_time<j.end_time and j.start_time<m.end_time) then 'Indikasi bentrok jadwal master KBM' end,
 case when exists(select 1 from public.leave_requests l join public.leave_request_periods lp on lp.leave_request_id=l.id where l.teacher_id=t.id and l.deleted_at is null and l.status in ('PENDING','APPROVED') and l.request_type<>'FULL_DAY' and lp.schedule_date=p_date) then 'Izin sebagian JP pada tanggal ini' end,
 case when exists(select 1 from public.substitute_constraints sc where sc.teacher_id=t.id and sc.is_active and sc.deleted_at is null and ((sc.constraint_type='DATE' and sc.specific_date=p_date) or (sc.constraint_type='WEEKLY' and (sc.day_of_week is null or sc.day_of_week=extract(isodow from p_date)) and (sc.valid_from is null or sc.valid_from<=p_date) and (sc.valid_until is null or p_date<=sc.valid_until)))) then 'Restriksi reguler pada tanggal ini' end
 ]::text[],null))),'{}'::jsonb) from sessions j) review_flags, c.urgency as committee_urgency, (select coalesce(jsonb_agg(cc.session_code order by cc.session_code),'[]'::jsonb) from public.ejadwal_exam_controlling cc where cc.event_id=e.id and cc.exam_date=p_date and cc.teacher_id=t.id and cc.deleted_at is null) controlling_sessions from public.teachers t left join load l on l.effective_teacher_id=t.id left join public.ejadwal_exam_committee c on c.event_id=e.id and c.teacher_id=t.id and c.deleted_at is null where t.is_active)
 select jsonb_build_object('updated_at',e.updated_at,'sessions',(select coalesce(jsonb_agg(to_jsonb(j) order by j.start_time),'[]'::jsonb) from sessions j),'teachers',(select coalesce(jsonb_agg(to_jsonb(t) order by t.full_name,t.id),'[]'::jsonb) from teachers t),'slots',(select coalesce(jsonb_agg(jsonb_build_object('session_code',s.session_code,'room_code',s.room_code,'supervisor_no',s.supervisor_no,'original_id',s.teacher_id,'original_name',o.full_name,'effective_id',s.effective_teacher_id,'effective_name',t.full_name,'is_badal',s.is_badal,'waiting',s.effective_teacher_id is null or s.leave_approved,'note',b.note) order by s.start_time,s.room_code,s.supervisor_no),'[]'::jsonb) from effective s left join public.teachers o on o.id=s.teacher_id left join public.teachers t on t.id=s.effective_teacher_id left join public.ejadwal_exam_badal b on (b.event_id,b.exam_date,b.session_code,b.room_code,b.supervisor_no)=(s.event_id,s.exam_date,s.session_code,s.room_code,s.supervisor_no) and b.deleted_at is null where s.exam_date=p_date)));
end $$;

create or replace function public.ejadwal_exam_log_day_v1(p_event_id uuid,p_date date) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not (coalesce(public.current_user_is_staff(),false) or coalesce(public.current_user_has_role('EXAM_COMMITTEE'),false)) then raise exception 'Exam read access required' using errcode='42501'; end if;
 if not exists(select 1 from public.ejadwal_exam_events e where e.id=p_event_id and e.deleted_at is null and e.status in ('PUBLISHED','FINALIZED') and p_date between e.date_start and e.date_end) then raise exception 'Invalid exam date'; end if;
 return jsonb_build_object('event_id',p_event_id,'date',p_date,'updated_at',(select updated_at from public.ejadwal_exam_events where id=p_event_id),
 'leaves',(select coalesce(jsonb_agg(jsonb_build_object('id',l.id,'record',jsonb_build_object('id',l.id,'teacher_id',l.teacher_id,'teacher_name',t.full_name,'exam_date',l.exam_date,'session_codes',l.session_codes,'category',l.category,'reason',l.reason,'status',l.status,'created_at',l.created_at,'updated_at',l.updated_at,'decided_at',l.decided_at,'decision_note',l.decision_note,'duties','[]'::jsonb),'name',t.full_name,'phone',t.whatsapp_e164,'sessions',l.session_codes,'status',l.status,'reason',l.reason,'deleted',l.deleted_at is not null) order by l.created_at desc,l.id),'[]'::jsonb) from public.ejadwal_exam_leave_requests l join public.teachers t on t.id=l.teacher_id where l.event_id=p_event_id and l.exam_date=p_date),
 'badal',(select coalesce(jsonb_agg(jsonb_build_object('session',b.session_code,'room',b.room_code,'supervisor_no',b.supervisor_no,'original',o.full_name,'substitute',t.full_name,'gender',coalesce(t.gender::text,'UNKNOWN'),'subjects',(select coalesce(jsonb_agg(jsonb_build_object('class_name',c.display_name,'subject',p.subject) order by c.display_name,p.class_id),'[]'::jsonb) from public.ejadwal_exam_slot_subjects p join public.classes c on c.id=p.class_id where (p.event_id,p.exam_date,p.session_code,p.room_code)=(b.event_id,b.exam_date,b.session_code,b.room_code)),'phone',t.whatsapp_e164,'original_phone',o.whatsapp_e164,'note',b.note,'deleted',b.deleted_at is not null,'waiting',coalesce(s.leave_approved,true)) order by b.session_code,b.room_code,b.supervisor_no),'[]'::jsonb) from public.ejadwal_exam_badal b join public.teachers t on t.id=b.substitute_id join public.ejadwal_exam_effective_v1 s using(event_id,exam_date,session_code,room_code,supervisor_no) left join public.teachers o on o.id=s.teacher_id where b.event_id=p_event_id and b.exam_date=p_date));
end $$;

create or replace function public.ejadwal_public_exam_schedule_v1(p_event_id uuid,p_date date,p_teacher uuid,p_class uuid,p_room text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
 if not exists(select 1 from public.ejadwal_exam_events where id=p_event_id and deleted_at is null and status in ('PUBLISHED','FINALIZED')) then raise exception 'Exam not published' using errcode='22023'; end if;
 if p_date is null and p_teacher is null and p_class is null and p_room is null then raise exception 'A date or specific schedule filter is required' using errcode='22023'; end if;
 select coalesce(jsonb_agg(jsonb_build_object('exam_date',s.exam_date,'session_code',s.session_code,'start_time',j.start_time,'end_time',j.end_time,'room_code',s.room_code,'supervisor_no',s.supervisor_no,'teacher_id',s.effective_teacher_id,'teacher_name',t.full_name,'original_teacher_id',s.teacher_id,'original_teacher_name',o.full_name,'is_badal',s.is_badal,
 'leave_approved',s.leave_approved,
 'original_whatsapp',case when p_teacher=s.effective_teacher_id and s.is_badal and not s.leave_approved and s.exam_date >= (now() at time zone 'Asia/Jakarta')::date and o.is_active then o.whatsapp_e164 else null end,
 'substitute_whatsapp',case when p_teacher=s.teacher_id and s.is_badal and not s.leave_approved and s.exam_date >= (now() at time zone 'Asia/Jakarta')::date and t.is_active then t.whatsapp_e164 else null end,
 'original_gender',case when p_teacher=s.effective_teacher_id and s.is_badal and not s.leave_approved and s.exam_date >= (now() at time zone 'Asia/Jakarta')::date and o.is_active then o.gender else null end,
 'substitute_gender',case when p_teacher=s.teacher_id and s.is_badal and not s.leave_approved and s.exam_date >= (now() at time zone 'Asia/Jakarta')::date and t.is_active then t.gender else null end,
 'subjects',(select coalesce(jsonb_agg(jsonb_build_object('class_id',p.class_id,'class_name',c.display_name,'subject',p.subject) order by c.display_name,p.class_id),'[]'::jsonb) from public.ejadwal_exam_slot_subjects p join public.classes c on c.id=p.class_id where (p.event_id,p.exam_date,p.session_code,p.room_code)=(s.event_id,s.exam_date,s.session_code,s.room_code))) order by s.exam_date,j.start_time,s.room_code,s.supervisor_no),'[]'::jsonb) into result
 from public.ejadwal_exam_effective_v1 s join public.ejadwal_exam_sessions j on (j.event_id,j.exam_date,j.session_code)=(s.event_id,s.exam_date,s.session_code) left join public.teachers t on t.id=s.effective_teacher_id left join public.teachers o on o.id=s.teacher_id
 where s.event_id=p_event_id and s.deleted_at is null and j.deleted_at is null and (p_date is null or s.exam_date=p_date) and (p_teacher is null or s.teacher_id=p_teacher or s.effective_teacher_id=p_teacher) and (p_room is null or s.room_code=p_room) and (p_class is null or exists(select 1 from public.ejadwal_exam_slot_subjects p where (p.event_id,p.exam_date,p.session_code,p.room_code)=(s.event_id,s.exam_date,s.session_code,s.room_code) and p.class_id=p_class));
 -- Control duties are returned only for teacher or management views, not class/physical-room filters.
 if p_class is null and p_room is null then
  result:=result||(select coalesce(jsonb_agg(jsonb_build_object('exam_date',c.exam_date,'session_code',c.session_code,'start_time',j.start_time,'end_time',j.end_time,'room_code','CONTROLLING — '||c.area,'teacher_id',c.teacher_id,'teacher_name',t.full_name,'duty_kind','CONTROLLING','control_id',c.id,'leave_approved',public.ejadwal_exam_regular_full_day_v1(c.teacher_id,c.exam_date) or exists(select 1 from public.ejadwal_exam_leave_requests l where l.event_id=c.event_id and l.exam_date=c.exam_date and l.teacher_id=c.teacher_id and l.deleted_at is null and l.status='APPROVED' and c.session_code=any(l.session_codes)),'subjects','[]'::jsonb) order by c.exam_date,j.start_time,c.area,c.id),'[]'::jsonb) from public.ejadwal_exam_controlling c join public.ejadwal_exam_sessions j using(event_id,exam_date,session_code) join public.teachers t on t.id=c.teacher_id where c.event_id=p_event_id and c.deleted_at is null and j.deleted_at is null and (p_date is null or c.exam_date=p_date) and (p_teacher is null or c.teacher_id=p_teacher));
 end if;
 return result;
end $$;

create or replace function public.ejadwal_exam_edit_day_v1(p_event_id uuid,p_date date) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare e public.ejadwal_exam_events%rowtype;
begin
 if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
 select * into e from public.ejadwal_exam_events where id=p_event_id and deleted_at is null;
 if not found or p_date is null or p_date not between e.date_start and e.date_end then raise exception 'Invalid exam day'; end if;
 return jsonb_build_object('supervisor_schema',2,'updated_at',e.updated_at,
 'sessions',(select coalesce(jsonb_agg(jsonb_build_object('exam_date',s.exam_date,'session_code',s.session_code,'start_time',s.start_time,'end_time',s.end_time) order by s.start_time),'[]'::jsonb) from public.ejadwal_exam_sessions s where s.event_id=e.id and s.exam_date=p_date and s.deleted_at is null),
 'rooms',(select coalesce(jsonb_agg(r.room_code order by r.room_code),'[]'::jsonb) from public.ejadwal_exam_rooms r where r.event_id=e.id),
 'teachers',(select coalesce(jsonb_agg(jsonb_build_object('id',t.id,'name',t.full_name) order by t.full_name),'[]'::jsonb) from public.teachers t where t.is_active),
 'room_classes',(select coalesce(jsonb_agg(jsonb_build_object('room_code',r.room_code,'id',c.id,'name',c.display_name) order by c.display_name),'[]'::jsonb) from public.ejadwal_exam_room_classes r join public.classes c on c.id=r.class_id where r.event_id=e.id and c.is_active),
 'slots',(select coalesce(jsonb_agg(jsonb_build_object('session_code',s.session_code,'room_code',s.room_code,'supervisor_no',s.supervisor_no,'teacher_id',s.teacher_id,'subjects',(select coalesce(jsonb_agg(jsonb_build_object('class_id',p.class_id,'subject',p.subject) order by p.class_id),'[]'::jsonb) from public.ejadwal_exam_slot_subjects p where (p.event_id,p.exam_date,p.session_code,p.room_code)=(s.event_id,s.exam_date,s.session_code,s.room_code))) order by s.session_code,s.room_code,s.supervisor_no),'[]'::jsonb) from public.ejadwal_exam_slots s where s.event_id=e.id and s.exam_date=p_date and s.deleted_at is null));
end $$;

create or replace function public.ejadwal_exam_draft_summary_v1(p_event_id uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
  if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
  select jsonb_build_object('supervisor_schema',2,'event_id',e.id,'status',e.status,'updated_at',e.updated_at,
    'import_dates',(select coalesce(jsonb_agg(d order by d),'[]'::jsonb) from (select distinct exam_date d from public.ejadwal_exam_sessions where event_id=e.id) x),
    'sessions',(select count(*) from public.ejadwal_exam_sessions where event_id=e.id and deleted_at is null),
    'rooms',(select count(*) from public.ejadwal_exam_rooms where event_id=e.id),
    'exam_slots',(select count(*) from public.ejadwal_exam_slots where event_id=e.id and deleted_at is null and session_code<>'HR'),
    'assigned',(select count(*) from public.ejadwal_exam_slots where event_id=e.id and deleted_at is null and session_code<>'HR' and teacher_id is not null),
    'waiting',(select count(*) from public.ejadwal_exam_slots where event_id=e.id and deleted_at is null and session_code<>'HR' and teacher_id is null),
    'controlling',(select count(*) from public.ejadwal_exam_controlling c join public.ejadwal_exam_sessions j using(event_id,exam_date,session_code) where c.event_id=e.id and c.deleted_at is null and j.deleted_at is null),
    'subjects',(select count(*) from public.ejadwal_exam_slot_subjects p join public.ejadwal_exam_slots s using(event_id,exam_date,session_code,room_code) where p.event_id=e.id and s.deleted_at is null and s.supervisor_no=1)) into result
  from public.ejadwal_exam_events e where e.id=p_event_id and e.deleted_at is null;
  if result is null then raise exception 'Exam event not found' using errcode='22023'; end if;
  return result;
end $$;

create or replace function public.ejadwal_exam_badal_write_v2(p_event_id uuid,p_expected_updated_at timestamptz,p_date date,p_session text,p_room text,p_substitute uuid,p_note text,p_reviewed boolean,p_archive boolean,p_supervisor_no integer) returns timestamptz
language plpgsql security definer set search_path='' as $$
declare e public.ejadwal_exam_events%rowtype; s public.ejadwal_exam_slots%rowtype; b public.ejadwal_exam_badal%rowtype; stamp timestamptz; before_j jsonb;
begin
 if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
 select * into e from public.ejadwal_exam_events where id=p_event_id for update;
 if not found or e.deleted_at is not null or e.status<>'PUBLISHED' or e.updated_at is distinct from p_expected_updated_at then raise exception 'Exam changed or locked; reload first' using errcode='40001'; end if;
 if p_supervisor_no is null or p_supervisor_no not in (1,2) or p_reviewed is distinct from true or p_archive is null then raise exception 'Review cross-context conflicts first'; end if;
 select * into s from public.ejadwal_exam_slots where (event_id,exam_date,session_code,room_code,supervisor_no)=(e.id,p_date,p_session,p_room,p_supervisor_no) and deleted_at is null;
 if not found or p_session='HR' or not exists(select 1 from public.ejadwal_exam_sessions j where (j.event_id,j.exam_date,j.session_code)=(e.id,p_date,p_session) and j.deleted_at is null) then raise exception 'Active exam slot required'; end if;
 select * into b from public.ejadwal_exam_badal where (event_id,exam_date,session_code,room_code,supervisor_no)=(e.id,p_date,p_session,p_room,p_supervisor_no);
 before_j:=coalesce(to_jsonb(b),'null'::jsonb);
 if p_archive then
  if b.event_id is null or b.deleted_at is not null then raise exception 'No active Badal'; end if;
  -- Returning the original teacher must not double-book an effective slot.
  if s.teacher_id is not null and exists(select 1 from public.ejadwal_exam_controlling c where c.event_id=e.id and c.exam_date=p_date and c.session_code=p_session and c.teacher_id=s.teacher_id and c.deleted_at is null) then raise exception 'Original teacher has controlling duty'; end if;
  if s.teacher_id is not null and exists(select 1 from public.ejadwal_exam_effective_v1 q where q.event_id=e.id and q.exam_date=p_date and q.session_code=p_session and (q.room_code,q.supervisor_no)<>(p_room,p_supervisor_no) and q.deleted_at is null and q.effective_teacher_id=s.teacher_id) then raise exception 'Original teacher is assigned elsewhere'; end if;
  update public.ejadwal_exam_badal set deleted_at=clock_timestamp(),updated_at=clock_timestamp(),updated_by=auth.uid() where (event_id,exam_date,session_code,room_code,supervisor_no)=(e.id,p_date,p_session,p_room,p_supervisor_no);
 else
  if p_substitute is null or p_substitute=s.teacher_id or not exists(select 1 from public.teachers where id=p_substitute and is_active) or p_note is null or char_length(btrim(p_note)) not between 1 and 1000 then raise exception 'Invalid substitute or note'; end if;
  if (b.event_id is null or b.deleted_at is not null) and s.teacher_id is not null and not exists(select 1 from public.ejadwal_exam_effective_v1 q where (q.event_id,q.exam_date,q.session_code,q.room_code,q.supervisor_no)=(e.id,p_date,p_session,p_room,p_supervisor_no) and q.leave_approved) then raise exception 'Slot is not waiting; use normal schedule editor'; end if;
  if exists(select 1 from public.ejadwal_exam_controlling c where c.event_id=e.id and c.exam_date=p_date and c.session_code=p_session and c.teacher_id=p_substitute and c.deleted_at is null) then raise exception 'Substitute has controlling duty'; end if;
  if exists(select 1 from public.ejadwal_exam_committee c where c.event_id=e.id and c.teacher_id=p_substitute and c.deleted_at is null and c.urgency='IMPORTANT') then raise exception 'Important exam committee duty: substitute unavailable'; end if;
  if public.ejadwal_exam_regular_full_day_v1(p_substitute,p_date) or exists(select 1 from public.ejadwal_exam_leave_requests l where l.event_id=e.id and l.exam_date=p_date and l.teacher_id=p_substitute and l.deleted_at is null and l.status in ('PENDING','APPROVED') and p_session=any(l.session_codes)) then raise exception 'Substitute unavailable due to leave'; end if;
  if exists(select 1 from public.ejadwal_exam_effective_v1 q where q.event_id=e.id and q.exam_date=p_date and q.session_code=p_session and (q.room_code,q.supervisor_no)<>(p_room,p_supervisor_no) and q.deleted_at is null and q.effective_teacher_id=p_substitute) then raise exception 'Substitute already assigned'; end if;
  insert into public.ejadwal_exam_badal(event_id,exam_date,session_code,room_code,supervisor_no,substitute_id,note,updated_by) values(e.id,p_date,p_session,p_room,p_supervisor_no,p_substitute,btrim(p_note),auth.uid()) on conflict(event_id,exam_date,session_code,room_code,supervisor_no) do update set substitute_id=excluded.substitute_id,note=excluded.note,updated_by=auth.uid(),updated_at=clock_timestamp(),deleted_at=null;
 end if;
 insert into public.ejadwal_exam_maintenance_audit(event_id,action,actor,before_data,after_data) select e.id,case when p_archive then 'BADAL_DELETE' else 'BADAL_SAVE' end,auth.uid(),before_j,to_jsonb(x) from public.ejadwal_exam_badal x where (x.event_id,x.exam_date,x.session_code,x.room_code,x.supervisor_no)=(e.id,p_date,p_session,p_room,p_supervisor_no);
 update public.ejadwal_exam_events set updated_at=greatest(clock_timestamp(),e.updated_at+interval '1 microsecond'),updated_by=auth.uid() where id=e.id returning updated_at into stamp;
 return stamp;
end $$;

revoke all on function public.ejadwal_exam_badal_write_v2(uuid,timestamptz,date,text,text,uuid,text,boolean,boolean,integer) from public,anon,authenticated;
grant execute on function public.ejadwal_exam_badal_write_v2(uuid,timestamptz,date,text,text,uuid,text,boolean,boolean,integer) to authenticated;
create or replace function public.ejadwal_exam_badal_write_v1(p_event_id uuid,p_expected_updated_at timestamptz,p_date date,p_session text,p_room text,p_substitute uuid,p_note text,p_reviewed boolean,p_archive boolean) returns timestamptz
language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
 perform 1 from public.ejadwal_exam_events where id=p_event_id for update;
 if exists(select 1 from public.ejadwal_exam_slots where event_id=p_event_id and exam_date=p_date and session_code=p_session and room_code=p_room and supervisor_no=2) then raise exception 'Use updated Badal editor for multiple supervisors'; end if;
 return public.ejadwal_exam_badal_write_v2(p_event_id,p_expected_updated_at,p_date,p_session,p_room,p_substitute,p_note,p_reviewed,p_archive,1);
end $$;

create or replace function public.ejadwal_exam_maintain_v1(p_event_id uuid,p_expected_updated_at timestamptz,p_action text,p_data jsonb) returns timestamptz
language plpgsql security definer set search_path='' as $$
declare e public.ejadwal_exam_events%rowtype; l public.ejadwal_exam_leave_requests%rowtype; s public.ejadwal_exam_sessions%rowtype; a public.ejadwal_exam_slots%rowtype;
 dt date; code text; room text; position_no integer; teacher uuid; st time; en time; sid uuid; codes text[]; cat text; reason text; before_j jsonb:='null'::jsonb; after_j jsonb:='null'::jsonb; stamp timestamptz; exists_row boolean;
begin
 if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
 select * into e from public.ejadwal_exam_events where id=p_event_id for update;
 if not found or e.deleted_at is not null or e.status='FINALIZED' or e.updated_at is distinct from p_expected_updated_at then raise exception 'Exam changed or locked; reload first' using errcode='40001'; end if;
 if jsonb_typeof(p_data) is distinct from 'object' or pg_column_size(p_data)>100000 then raise exception 'Invalid maintenance payload'; end if;
 if p_action='EVENT_DELETE' then
   if e.status<>'DRAFT' then raise exception 'Only draft events can be archived'; end if;
   before_j:=to_jsonb(e); update public.ejadwal_exam_events set deleted_at=clock_timestamp() where id=e.id;
   select to_jsonb(x) into after_j from public.ejadwal_exam_events x where id=e.id;
 elsif p_action in ('LEAVE_EDIT','LEAVE_DELETE','LEAVE_DECIDE') then
   if e.status<>'PUBLISHED' then raise exception 'Exam leave requires a published event'; end if;
   sid:=(p_data->>'id')::uuid;
   select * into l from public.ejadwal_exam_leave_requests where id=sid and event_id=e.id for update;
   if not found or l.deleted_at is not null or l.updated_at is distinct from (p_data->>'updated_at')::timestamptz then raise exception 'Leave changed; reload first' using errcode='40001'; end if;
   before_j:=to_jsonb(l);
   if p_action='LEAVE_DELETE' then
     update public.ejadwal_exam_leave_requests set deleted_at=clock_timestamp(),updated_at=greatest(clock_timestamp(),l.updated_at+interval '1 microsecond') where id=l.id;
   elsif p_action='LEAVE_DECIDE' then
     if l.status<>'PENDING' or coalesce(p_data->>'decision','') not in ('APPROVED','REJECTED') or char_length(coalesce(p_data->>'note',''))>1000 then raise exception 'Invalid leave decision'; end if;
     update public.ejadwal_exam_leave_requests set status=p_data->>'decision',decision_note=nullif(btrim(p_data->>'note'),''),decided_by=auth.uid(),decided_at=clock_timestamp(),updated_at=greatest(clock_timestamp(),l.updated_at+interval '1 microsecond') where id=l.id;
   else
     dt:=(p_data->>'date')::date; teacher:=(p_data->>'teacher_id')::uuid; cat:=p_data->>'category'; reason:=btrim(p_data->>'reason');
     select array_agg(x) into codes from jsonb_array_elements_text(p_data->'sessions') x;
     if dt is null or dt not between e.date_start and e.date_end or teacher is null or not exists(select 1 from public.teachers where id=teacher and is_active) or cat is null or cat not in ('PERSONAL','SCHOOL_DUTY') or reason is null or char_length(reason) not between 1 and 1000 or codes is null or cardinality(codes) not between 1 and 100 or array_position(codes,null) is not null or cardinality(codes)<>(select count(distinct x) from unnest(codes) x) then raise exception 'Invalid leave edit'; end if;
     if exists(select 1 from unnest(codes) x where not exists(select 1 from public.ejadwal_exam_sessions j where j.event_id=e.id and j.exam_date=dt and j.session_code=x and j.deleted_at is null)) then raise exception 'Unknown exam session'; end if;
     if exists(select 1 from public.ejadwal_exam_leave_requests q where q.event_id=e.id and q.id<>l.id and q.teacher_id=teacher and q.exam_date=dt and q.deleted_at is null and q.status in ('PENDING','APPROVED') and q.session_codes&&codes) then raise exception 'Overlapping exam leave'; end if;
     update public.ejadwal_exam_leave_requests set teacher_id=teacher,exam_date=dt,session_codes=codes,category=cat,reason=btrim(p_data->>'reason'),status='PENDING',decided_at=null,decided_by=null,decision_note=null,updated_at=greatest(clock_timestamp(),l.updated_at+interval '1 microsecond') where id=l.id;
   end if;
   select to_jsonb(x) into after_j from public.ejadwal_exam_leave_requests x where id=l.id;
 elsif p_action in ('SESSION_SAVE','SESSION_DELETE','SLOT_SAVE','SLOT_DELETE') then
   dt:=(p_data->>'date')::date; code:=p_data->>'session_code'; room:=p_data->>'room_code';
   if dt is null or dt not between e.date_start and e.date_end or code is null or code !~ '^(HR|S[1-9][0-9]?)$' then raise exception 'Invalid session key'; end if;
   if e.status='PUBLISHED' and p_data->>'reviewed' is distinct from 'true' then raise exception 'Review cross-context conflicts first'; end if;
   select * into s from public.ejadwal_exam_sessions where event_id=e.id and exam_date=dt and session_code=code;
   if p_action like 'SESSION_%' then
     before_j:=coalesce(to_jsonb(s),'null'::jsonb);
     if p_action='SESSION_DELETE' then
       if s.event_id is null or s.deleted_at is not null then raise exception 'Session not found'; end if;
       if exists(select 1 from public.ejadwal_exam_controlling c where c.event_id=e.id and c.exam_date=dt and c.session_code=code and c.deleted_at is null) then raise exception 'Session has controlling duty; archive controlling first'; end if;
       if exists(select 1 from public.ejadwal_exam_slots q where q.event_id=e.id and q.exam_date=dt and q.session_code=code and q.deleted_at is null) or exists(select 1 from public.ejadwal_exam_leave_requests q where q.event_id=e.id and q.exam_date=dt and q.deleted_at is null and code=any(q.session_codes)) then raise exception 'Session has active duties or leave history; cannot archive'; end if;
       update public.ejadwal_exam_sessions set deleted_at=clock_timestamp() where event_id=e.id and exam_date=dt and session_code=code;
     else
       st:=(p_data->>'start_time')::time; en:=(p_data->>'end_time')::time;
       if st is null or en is null or st>=en or en='24:00:00'::time then raise exception 'Invalid session time'; end if;
       if exists(select 1 from public.ejadwal_exam_sessions j where j.event_id=e.id and j.exam_date=dt and j.session_code<>code and j.deleted_at is null and j.start_time<en and st<j.end_time) then raise exception 'Overlapping exam sessions'; end if;
       -- Leave remains tied to event/date/session code; keep its status and history.
       if s.event_id is not null and (s.start_time is distinct from st or s.end_time is distinct from en) and exists(select 1 from public.ejadwal_exam_leave_requests q where q.event_id=e.id and q.exam_date=dt and q.deleted_at is null and q.status in ('PENDING','APPROVED') and code=any(q.session_codes)) and (p_data->'acknowledge_session_time_change') is distinct from 'true'::jsonb then raise exception 'Confirm session time change with active leave' using errcode='22023'; end if;
       insert into public.ejadwal_exam_sessions(event_id,exam_date,session_code,start_time,end_time) values(e.id,dt,code,st,en) on conflict(event_id,exam_date,session_code) do update set start_time=excluded.start_time,end_time=excluded.end_time,deleted_at=null;
     end if;
     select to_jsonb(x) into after_j from public.ejadwal_exam_sessions x where x.event_id=e.id and x.exam_date=dt and x.session_code=code;
   else
     if s.event_id is null or s.deleted_at is not null or not exists(select 1 from public.ejadwal_exam_rooms r where r.event_id=e.id and r.room_code=room) then raise exception 'Unknown active session or room'; end if;
     position_no:=coalesce((p_data->>'supervisor_no')::integer,1);
     if position_no not in (1,2) then raise exception 'Invalid supervisor position'; end if;
     if not (p_data ? 'supervisor_no') and exists(select 1 from public.ejadwal_exam_slots q where (q.event_id,q.exam_date,q.session_code,q.room_code)=(e.id,dt,code,room) and q.supervisor_no=2) then raise exception 'Use updated schedule editor for multiple supervisors'; end if;
     if position_no=2 and not exists(select 1 from public.ejadwal_exam_slots q where (q.event_id,q.exam_date,q.session_code,q.room_code)=(e.id,dt,code,room) and q.supervisor_no=1 and q.deleted_at is null) then raise exception 'Save first supervisor position before adding second'; end if;
     if p_action='SLOT_DELETE' and position_no=1 and exists(select 1 from public.ejadwal_exam_slots q where (q.event_id,q.exam_date,q.session_code,q.room_code)=(e.id,dt,code,room) and q.supervisor_no=2 and q.deleted_at is null) then raise exception 'Archive second supervisor position first'; end if;
     select * into a from public.ejadwal_exam_slots where event_id=e.id and exam_date=dt and session_code=code and room_code=room and supervisor_no=position_no;
     exists_row:=found and a.deleted_at is null;
     before_j:=jsonb_build_object('slot',to_jsonb(a),'subjects',(select coalesce(jsonb_agg(to_jsonb(p)),'[]'::jsonb) from public.ejadwal_exam_slot_subjects p where (p.event_id,p.exam_date,p.session_code,p.room_code)=(e.id,dt,code,room)));
     teacher:=nullif(p_data->>'teacher_id','')::uuid;
     if exists_row and (p_action='SLOT_DELETE' or teacher is distinct from a.teacher_id) and exists(select 1 from public.ejadwal_exam_badal b where (b.event_id,b.exam_date,b.session_code,b.room_code,b.supervisor_no)=(e.id,dt,code,room,position_no) and b.deleted_at is null) then raise exception 'Active Badal; archive or edit Badal first'; end if;
     if exists_row and (p_action='SLOT_DELETE' or teacher is distinct from a.teacher_id) and (public.ejadwal_exam_regular_full_day_v1(a.teacher_id,dt) or exists(select 1 from public.ejadwal_exam_leave_requests q where q.event_id=e.id and q.exam_date=dt and q.teacher_id=a.teacher_id and q.deleted_at is null and q.status in ('PENDING','APPROVED') and code=any(q.session_codes))) then raise exception 'Original teacher has active leave; use Badal workflow when available'; end if;
     if p_action='SLOT_DELETE' then
       if not exists_row then raise exception 'Slot not found'; end if;
       if e.status='PUBLISHED' and code<>'HR' and (select count(*) from public.ejadwal_exam_slots q where q.event_id=e.id and q.deleted_at is null and q.session_code<>'HR')<=1 then raise exception 'Cannot archive last published exam slot'; end if;
       update public.ejadwal_exam_slots set deleted_at=clock_timestamp() where (event_id,exam_date,session_code,room_code,supervisor_no)=(e.id,dt,code,room,position_no);
     else
       if teacher is not null and exists(select 1 from public.ejadwal_exam_controlling c where c.event_id=e.id and c.exam_date=dt and c.session_code=code and c.teacher_id=teacher and c.deleted_at is null) then raise exception 'Teacher has controlling duty'; end if;
       if teacher is not null and (not exists(select 1 from public.teachers where id=teacher and is_active) or ((not exists_row or teacher is distinct from a.teacher_id) and (public.ejadwal_exam_regular_full_day_v1(teacher,dt) or exists(select 1 from public.ejadwal_exam_leave_requests q where q.event_id=e.id and q.exam_date=dt and q.teacher_id=teacher and q.deleted_at is null and q.status in ('PENDING','APPROVED') and code=any(q.session_codes))))) then raise exception 'Teacher inactive or unavailable'; end if;
       if jsonb_typeof(p_data->'subjects') is distinct from 'array' or jsonb_array_length(p_data->'subjects')>200 or (code<>'HR' and jsonb_array_length(p_data->'subjects')=0) then raise exception 'Invalid class/subject list'; end if;
       if exists(select 1 from jsonb_to_recordset(p_data->'subjects') as z(class_id uuid,subject text) where z.class_id is null or z.subject is null or char_length(btrim(z.subject)) not between 1 and 160 or not exists(select 1 from public.ejadwal_exam_room_classes r join public.classes c on c.id=r.class_id where r.event_id=e.id and r.room_code=room and r.class_id=z.class_id and c.is_active)) then raise exception 'Invalid room class or subject'; end if;
       if teacher is not null and exists(select 1 from public.ejadwal_exam_badal b where b.event_id=e.id and b.exam_date=dt and b.session_code=code and (b.room_code,b.supervisor_no)<>(room,position_no) and b.substitute_id=teacher and b.deleted_at is null) then raise exception 'Teacher already assigned as Badal'; end if;
       insert into public.ejadwal_exam_slots(event_id,exam_date,session_code,room_code,teacher_id,supervisor_no) values(e.id,dt,code,room,teacher,position_no) on conflict(event_id,exam_date,session_code,room_code,supervisor_no) do update set teacher_id=excluded.teacher_id,deleted_at=null;
       if position_no=1 then
       delete from public.ejadwal_exam_slot_subjects where (event_id,exam_date,session_code,room_code)=(e.id,dt,code,room);
       insert into public.ejadwal_exam_slot_subjects(event_id,exam_date,session_code,room_code,class_id,subject) select e.id,dt,code,room,z.class_id,btrim(z.subject) from jsonb_to_recordset(p_data->'subjects') z(class_id uuid,subject text);
       end if;
       if exists(select 1 from public.ejadwal_exam_slot_subjects p join public.ejadwal_exam_slots q using(event_id,exam_date,session_code,room_code) where p.event_id=e.id and p.exam_date=dt and p.session_code=code and q.deleted_at is null group by p.class_id having count(distinct lower(btrim(p.subject)))>1) then raise exception 'Conflicting subjects for split class'; end if;
     end if;
     select jsonb_build_object('slot',to_jsonb(x),'subjects',(select coalesce(jsonb_agg(to_jsonb(p)),'[]'::jsonb) from public.ejadwal_exam_slot_subjects p where (p.event_id,p.exam_date,p.session_code,p.room_code)=(e.id,dt,code,room))) into after_j from public.ejadwal_exam_slots x where (x.event_id,x.exam_date,x.session_code,x.room_code,x.supervisor_no)=(e.id,dt,code,room,position_no);
   end if;
 else raise exception 'Unknown maintenance action'; end if;
 insert into public.ejadwal_exam_maintenance_audit(event_id,action,actor,before_data,after_data) values(e.id,p_action,auth.uid(),coalesce(before_j,'null'::jsonb),coalesce(after_j,'null'::jsonb));
 update public.ejadwal_exam_events set updated_at=greatest(clock_timestamp(),e.updated_at+interval '1 microsecond'),updated_by=auth.uid() where id=e.id returning updated_at into stamp;
 return stamp;
end $$;

create or replace function public.ejadwal_submit_exam_leave_v1(p_event_id uuid,p_teacher_id uuid,p_date date,p_sessions text[],p_category text,p_reason text) returns uuid
language plpgsql security definer set search_path='' as $$
declare rid uuid;
begin
 -- Public teacher submission is separate from committee read-only administration.
 perform 1 from public.ejadwal_exam_events where id=p_event_id for update;
 if p_date is null or p_sessions is null or cardinality(p_sessions) not between 1 and 100 or array_position(p_sessions,null) is not null or cardinality(p_sessions)<>(select count(distinct x) from unnest(p_sessions) x) or p_category is null or p_category not in ('PERSONAL','SCHOOL_DUTY') or p_reason is null or char_length(btrim(p_reason)) not between 1 and 1000 then raise exception 'Invalid exam leave request' using errcode='22023'; end if;
 if not exists(select 1 from public.ejadwal_exam_events e where e.id=p_event_id and e.deleted_at is null and e.status='PUBLISHED' and p_date between e.date_start and e.date_end) or p_date<(now() at time zone 'Asia/Jakarta')::date then raise exception 'Exam leave requires a current or future published date' using errcode='22023'; end if;
 if not exists(select 1 from public.teachers where id=p_teacher_id and is_active) then raise exception 'Invalid active teacher' using errcode='22023'; end if;
 if exists(select 1 from unnest(p_sessions) x where not exists(select 1 from public.ejadwal_exam_sessions s where s.event_id=p_event_id and s.exam_date=p_date and s.session_code=x and s.deleted_at is null)) then raise exception 'Unknown exam session' using errcode='22023'; end if;
 perform pg_advisory_xact_lock(hashtextextended(p_event_id::text||':'||p_teacher_id::text||':'||p_date::text,0));
 if exists(select 1 from public.ejadwal_exam_leave_requests where event_id=p_event_id and teacher_id=p_teacher_id and exam_date=p_date and deleted_at is null and status in ('PENDING','APPROVED') and session_codes&&p_sessions) then raise exception 'Overlapping pending or approved exam leave' using errcode='22023'; end if;
 insert into public.ejadwal_exam_leave_requests(event_id,teacher_id,exam_date,session_codes,category,reason) values(p_event_id,p_teacher_id,p_date,p_sessions,p_category,btrim(p_reason)) returning id into rid;
 return rid;
end $$;

commit;
