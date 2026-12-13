-- Optional rollback only before maintenance history exists. Roll back application to EX03A too.
begin;
lock table public.ejadwal_exam_events,public.ejadwal_exam_sessions,public.ejadwal_exam_slots,public.ejadwal_exam_leave_requests,public.ejadwal_exam_maintenance_audit in access exclusive mode;
do $$ begin
 if exists(select 1 from public.ejadwal_exam_maintenance_audit) or exists(select 1 from public.ejadwal_exam_events where deleted_at is not null) or exists(select 1 from public.ejadwal_exam_sessions where deleted_at is not null) or exists(select 1 from public.ejadwal_exam_slots where deleted_at is not null) or exists(select 1 from public.ejadwal_exam_leave_requests where deleted_at is not null) then raise exception 'Rollback refused: exam maintenance history exists'; end if;
end $$;
drop function public.ejadwal_exam_maintain_v1(uuid,timestamptz,text,jsonb);
drop function public.ejadwal_exam_edit_day_v1(uuid,date);


create or replace function public.ejadwal_save_exam_draft_v1(p_id uuid,p_title text,p_date_start date,p_date_end date,p_expected_updated_at timestamptz)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  if auth.uid() is null or not public.current_user_is_staff() then
    raise exception 'ADMIN/WAKASEK required' using errcode='42501';
  end if;
  if p_title is null or char_length(btrim(p_title)) not between 1 and 160 or p_date_start is null or p_date_end is null or p_date_end < p_date_start then
    raise exception 'Invalid exam period' using errcode='22023';
  end if;
  if p_id is null then
    insert into public.ejadwal_exam_events(title,date_start,date_end,created_by,updated_by)
    values(btrim(p_title),p_date_start,p_date_end,auth.uid(),auth.uid()) returning id into v_id;
  else
    update public.ejadwal_exam_events set title=btrim(p_title),date_start=p_date_start,date_end=p_date_end,updated_at=clock_timestamp(),updated_by=auth.uid()
    where id=p_id and status='DRAFT' and updated_at=p_expected_updated_at returning id into v_id;
    if v_id is null then raise exception 'Draft changed or locked; reload before editing' using errcode='40001'; end if;
  end if;
  return v_id;
end;
$$;

create or replace function public.ejadwal_replace_exam_draft_data_v1(p_event_id uuid,p_expected_updated_at timestamptz,p_payload jsonb)
returns timestamptz language plpgsql security definer set search_path='' as $$
declare e public.ejadwal_exam_events%rowtype; k text; stamp timestamptz;
begin
  if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
  select * into e from public.ejadwal_exam_events where id=p_event_id for update;
  if not found or e.status<>'DRAFT' or e.updated_at is distinct from p_expected_updated_at then raise exception 'Draft changed or locked; reload before editing' using errcode='40001'; end if;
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
    'sessions',(select count(*) from public.ejadwal_exam_sessions where event_id=e.id),
    'rooms',(select count(*) from public.ejadwal_exam_rooms where event_id=e.id),
    'exam_slots',(select count(*) from public.ejadwal_exam_slots where event_id=e.id and session_code<>'HR'),
    'assigned',(select count(*) from public.ejadwal_exam_slots where event_id=e.id and session_code<>'HR' and teacher_id is not null),
    'waiting',(select count(*) from public.ejadwal_exam_slots where event_id=e.id and session_code<>'HR' and teacher_id is null),
    'subjects',(select count(*) from public.ejadwal_exam_slot_subjects where event_id=e.id)) into result
  from public.ejadwal_exam_events e where e.id=p_event_id;
  if result is null then raise exception 'Exam event not found' using errcode='22023'; end if;
  return result;
end $$;

create or replace function public.ejadwal_exam_guard_event_dates_v1() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if exists(select 1 from public.ejadwal_exam_sessions s where s.event_id=old.id and (s.exam_date<new.date_start or s.exam_date>new.date_end)) then
    raise exception 'Exam period cannot exclude existing sessions' using errcode='22023';
  end if;
  return new;
end $$;

create or replace function public.ejadwal_publish_exam_v1(p_event_id uuid,p_expected_updated_at timestamptz,p_reviewed boolean)
returns timestamptz language plpgsql security definer set search_path='' as $$
declare e public.ejadwal_exam_events%rowtype; stamp timestamptz;
begin
 if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
 if p_reviewed is distinct from true then raise exception 'Review cross-context conflicts before publishing' using errcode='22023'; end if;
 perform pg_advisory_xact_lock(20261204, 2);
 select * into e from public.ejadwal_exam_events where id=p_event_id for update;
 if not found or e.status<>'DRAFT' or e.updated_at is distinct from p_expected_updated_at then raise exception 'Draft changed or locked; reload before publishing' using errcode='40001'; end if;
 if exists(select 1 from public.ejadwal_exam_events x where x.id<>e.id and x.status in ('PUBLISHED','FINALIZED') and x.date_start<=e.date_end and e.date_start<=x.date_end) then raise exception 'Published exam periods overlap' using errcode='22023'; end if;
 if not exists(select 1 from public.ejadwal_exam_slots where event_id=e.id and session_code<>'HR') then raise exception 'No exam slots to publish' using errcode='22023'; end if;
 if exists(select 1 from public.ejadwal_exam_slots s join public.teachers t on t.id=s.teacher_id where s.event_id=e.id and not t.is_active) or exists(select 1 from public.ejadwal_exam_room_classes r join public.classes c on c.id=r.class_id where r.event_id=e.id and not c.is_active) then raise exception 'Inactive master identity; review draft' using errcode='22023'; end if;
 update public.ejadwal_exam_events set status='PUBLISHED',updated_at=greatest(clock_timestamp(),e.updated_at+interval '1 microsecond'),updated_by=auth.uid() where id=e.id returning updated_at into stamp;
 return stamp;
end $$;

create or replace function public.ejadwal_submit_exam_leave_v1(p_event_id uuid,p_teacher_id uuid,p_date date,p_sessions text[],p_category text,p_reason text) returns uuid
language plpgsql security definer set search_path='' as $$
declare rid uuid;
begin
 if p_date is null or p_sessions is null or cardinality(p_sessions) not between 1 and 100 or array_position(p_sessions,null) is not null or cardinality(p_sessions)<>(select count(distinct x) from unnest(p_sessions) x) or p_category is null or p_category not in ('PERSONAL','SCHOOL_DUTY') or p_reason is null or char_length(btrim(p_reason)) not between 1 and 1000 then raise exception 'Invalid exam leave request' using errcode='22023'; end if;
 if not exists(select 1 from public.ejadwal_exam_events e where e.id=p_event_id and e.status='PUBLISHED' and p_date between e.date_start and e.date_end) or p_date<(now() at time zone 'Asia/Jakarta')::date then raise exception 'Exam leave requires a current or future published date' using errcode='22023'; end if;
 if not exists(select 1 from public.teachers where id=p_teacher_id and is_active) then raise exception 'Invalid active teacher' using errcode='22023'; end if;
 if exists(select 1 from unnest(p_sessions) x where not exists(select 1 from public.ejadwal_exam_sessions s where s.event_id=p_event_id and s.exam_date=p_date and s.session_code=x)) then raise exception 'Unknown exam session' using errcode='22023'; end if;
 perform pg_advisory_xact_lock(hashtextextended(p_event_id::text||':'||p_teacher_id::text||':'||p_date::text,0));
 if exists(select 1 from public.ejadwal_exam_leave_requests where event_id=p_event_id and teacher_id=p_teacher_id and exam_date=p_date and status in ('PENDING','APPROVED') and session_codes&&p_sessions) then raise exception 'Overlapping pending or approved exam leave' using errcode='22023'; end if;
 insert into public.ejadwal_exam_leave_requests(event_id,teacher_id,exam_date,session_codes,category,reason) values(p_event_id,p_teacher_id,p_date,p_sessions,p_category,btrim(p_reason)) returning id into rid;
 return rid;
end $$;

create or replace function public.ejadwal_list_exam_leave_v1(p_event_id uuid,p_offset integer default 0) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
 if p_offset is null or p_offset<0 then raise exception 'Invalid offset' using errcode='22023'; end if;
 return (select coalesce(jsonb_agg(to_jsonb(q) order by q.created_at desc,q.id),'[]'::jsonb) from (select l.id,l.exam_date,l.session_codes,l.category,l.reason,l.status,l.created_at,l.decided_at,l.decision_note,t.full_name as teacher_name,
 (select coalesce(jsonb_agg(jsonb_build_object('session_code',s.session_code,'room_code',s.room_code) order by s.session_code,s.room_code),'[]'::jsonb) from public.ejadwal_exam_slots s where s.event_id=l.event_id and s.exam_date=l.exam_date and s.teacher_id=l.teacher_id and s.session_code=any(l.session_codes)) as duties
 from public.ejadwal_exam_leave_requests l join public.teachers t on t.id=l.teacher_id where l.event_id=p_event_id order by l.created_at desc,l.id limit 50 offset p_offset) q);
end $$;

create or replace function public.ejadwal_decide_exam_leave_v1(p_id uuid,p_decision text,p_note text) returns void
language plpgsql security definer set search_path='' as $$
declare l public.ejadwal_exam_leave_requests%rowtype;
begin
 if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
 if p_decision is null or p_decision not in ('APPROVED','REJECTED') or char_length(coalesce(p_note,''))>1000 then raise exception 'Invalid decision' using errcode='22023'; end if;
 select * into l from public.ejadwal_exam_leave_requests where id=p_id for update;
 if not found or l.status<>'PENDING' then raise exception 'Request already decided or missing' using errcode='40001'; end if;
 if not exists(select 1 from public.ejadwal_exam_events where id=l.event_id and status='PUBLISHED') then raise exception 'Exam is locked' using errcode='22023'; end if;
 update public.ejadwal_exam_leave_requests set status=p_decision,decided_at=clock_timestamp(),decided_by=auth.uid(),decision_note=nullif(btrim(p_note),'') where id=p_id;
end $$;

create or replace function public.ejadwal_public_exam_directory_v1(p_event_id uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if not exists(select 1 from public.ejadwal_exam_events where id=p_event_id and status in ('PUBLISHED','FINALIZED')) then raise exception 'Exam not published' using errcode='22023'; end if;
 return jsonb_build_object(
 'teachers',(select coalesce(jsonb_agg(jsonb_build_object('id',t.id,'name',t.full_name) order by t.full_name,t.id),'[]'::jsonb) from public.teachers t where t.is_active or exists(select 1 from public.ejadwal_exam_slots s where s.event_id=p_event_id and s.teacher_id=t.id)),
 'classes',(select coalesce(jsonb_agg(jsonb_build_object('id',c.id,'name',c.display_name) order by c.display_name,c.id),'[]'::jsonb) from public.classes c where exists(select 1 from public.ejadwal_exam_room_classes r where r.event_id=p_event_id and r.class_id=c.id)),
 'rooms',(select coalesce(jsonb_agg(room_code order by room_code),'[]'::jsonb) from public.ejadwal_exam_rooms where event_id=p_event_id),
 'sessions',(select coalesce(jsonb_agg(jsonb_build_object('exam_date',exam_date,'session_code',session_code,'start_time',start_time,'end_time',end_time) order by exam_date,start_time),'[]'::jsonb) from public.ejadwal_exam_sessions where event_id=p_event_id),
 'dates',(select coalesce(jsonb_agg(exam_date order by exam_date),'[]'::jsonb) from (select distinct exam_date from public.ejadwal_exam_sessions where event_id=p_event_id) d));
end $$;

create or replace function public.ejadwal_public_exam_schedule_v1(p_event_id uuid,p_date date,p_teacher uuid,p_class uuid,p_room text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
 if not exists(select 1 from public.ejadwal_exam_events where id=p_event_id and status in ('PUBLISHED','FINALIZED')) then raise exception 'Exam not published' using errcode='22023'; end if;
 if p_date is null and p_teacher is null and p_class is null and p_room is null then raise exception 'A date or specific schedule filter is required' using errcode='22023'; end if;
 select coalesce(jsonb_agg(jsonb_build_object('exam_date',s.exam_date,'session_code',s.session_code,'start_time',j.start_time,'end_time',j.end_time,'room_code',s.room_code,'teacher_id',s.teacher_id,'teacher_name',t.full_name,
 'leave_approved',exists(select 1 from public.ejadwal_exam_leave_requests l where l.event_id=s.event_id and l.exam_date=s.exam_date and l.teacher_id=s.teacher_id and l.status='APPROVED' and s.session_code=any(l.session_codes)),
 'subjects',(select coalesce(jsonb_agg(jsonb_build_object('class_id',p.class_id,'class_name',c.display_name,'subject',p.subject) order by c.display_name,p.class_id),'[]'::jsonb) from public.ejadwal_exam_slot_subjects p join public.classes c on c.id=p.class_id where (p.event_id,p.exam_date,p.session_code,p.room_code)=(s.event_id,s.exam_date,s.session_code,s.room_code))) order by s.exam_date,j.start_time,s.room_code),'[]'::jsonb) into result
 from public.ejadwal_exam_slots s join public.ejadwal_exam_sessions j on (j.event_id,j.exam_date,j.session_code)=(s.event_id,s.exam_date,s.session_code) left join public.teachers t on t.id=s.teacher_id
 where s.event_id=p_event_id and (p_date is null or s.exam_date=p_date) and (p_teacher is null or s.teacher_id=p_teacher) and (p_room is null or s.room_code=p_room) and (p_class is null or exists(select 1 from public.ejadwal_exam_slot_subjects p where (p.event_id,p.exam_date,p.session_code,p.room_code)=(s.event_id,s.exam_date,s.session_code,s.room_code) and p.class_id=p_class));
 return result;
end $$;

grant execute on function public.ejadwal_decide_exam_leave_v1(uuid,text,text) to authenticated;
drop function public.ejadwal_exam_regular_full_day_v1(uuid,date);
drop policy ex01a_staff_read on public.ejadwal_exam_events;
create policy ex01a_staff_read on public.ejadwal_exam_events for select to authenticated using (public.current_user_is_staff());
drop index public.ex01b_teacher_once_per_session;
create unique index ex01b_teacher_once_per_session on public.ejadwal_exam_slots(event_id,exam_date,session_code,teacher_id) where teacher_id is not null;
drop table public.ejadwal_exam_maintenance_audit;
alter table public.ejadwal_exam_events drop column deleted_at;
alter table public.ejadwal_exam_sessions drop column deleted_at;
alter table public.ejadwal_exam_slots drop column deleted_at;
alter table public.ejadwal_exam_leave_requests drop column deleted_at,drop column updated_at;
commit;
