-- EX05.1: operational exam committee roster, not authentication roles.
begin;
create table public.ejadwal_exam_committee (
 event_id uuid not null references public.ejadwal_exam_events(id), teacher_id uuid not null references public.teachers(id),
 urgency text not null check(urgency in ('IMPORTANT','NORMAL','FLEXIBLE')), duty text not null check(char_length(btrim(duty)) between 1 and 200),
 updated_at timestamptz not null default clock_timestamp(), updated_by uuid not null, deleted_at timestamptz,
 primary key(event_id,teacher_id)
);
alter table public.ejadwal_exam_committee enable row level security;
revoke all on public.ejadwal_exam_committee from public,anon,authenticated;
create function public.ejadwal_exam_committee_read_v1(p_event_id uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare e public.ejadwal_exam_events%rowtype;
begin
 if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
 select * into e from public.ejadwal_exam_events where id=p_event_id and deleted_at is null;
 if not found then raise exception 'Exam not found'; end if;
 return jsonb_build_object('event_id',e.id,'updated_at',e.updated_at,
 'teachers',(select coalesce(jsonb_agg(jsonb_build_object('id',t.id,'name',t.full_name) order by t.full_name,t.id),'[]'::jsonb) from public.teachers t where t.is_active or exists(select 1 from public.ejadwal_exam_committee c where c.event_id=e.id and c.teacher_id=t.id and c.deleted_at is null)),
 'members',(select coalesce(jsonb_agg(jsonb_build_object('teacher_id',c.teacher_id,'name',t.full_name,'urgency',c.urgency,'duty',c.duty,'deleted',c.deleted_at is not null) order by c.deleted_at is not null,c.urgency,t.full_name,t.id),'[]'::jsonb) from public.ejadwal_exam_committee c join public.teachers t on t.id=c.teacher_id where c.event_id=e.id));
end $$;
create function public.ejadwal_exam_committee_write_v1(p_event_id uuid,p_expected timestamptz,p_teacher uuid,p_urgency text,p_duty text,p_archive boolean) returns timestamptz
language plpgsql security definer set search_path='' as $$
declare e public.ejadwal_exam_events%rowtype; old public.ejadwal_exam_committee%rowtype; stamp timestamptz;
begin
 if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
 select * into e from public.ejadwal_exam_events where id=p_event_id for update;
 if not found or e.deleted_at is not null or e.status not in ('DRAFT','PUBLISHED') or e.updated_at is distinct from p_expected then raise exception 'Exam changed or locked; reload first' using errcode='40001'; end if;
 if p_archive is null or p_teacher is null then raise exception 'Invalid committee input'; end if;
 select * into old from public.ejadwal_exam_committee where event_id=e.id and teacher_id=p_teacher;
 if p_archive then
  if old.event_id is null or old.deleted_at is not null then raise exception 'No active committee member'; end if;
  update public.ejadwal_exam_committee set deleted_at=clock_timestamp(),updated_at=clock_timestamp(),updated_by=auth.uid() where event_id=e.id and teacher_id=p_teacher;
 else
  if p_urgency is null or p_urgency not in ('IMPORTANT','NORMAL','FLEXIBLE') or p_duty is null or char_length(btrim(p_duty)) not between 1 and 200 or not exists(select 1 from public.teachers where id=p_teacher and is_active) then raise exception 'Invalid committee member, urgency or duty'; end if;
  if p_urgency='IMPORTANT' and exists(select 1 from public.ejadwal_exam_badal b where b.event_id=e.id and b.substitute_id=p_teacher and b.deleted_at is null and b.exam_date >= (now() at time zone 'Asia/Jakarta')::date) then raise exception 'Teacher has active Badal today or later; resolve Badal before marking Important'; end if;
  insert into public.ejadwal_exam_committee(event_id,teacher_id,urgency,duty,updated_by) values(e.id,p_teacher,p_urgency,btrim(p_duty),auth.uid())
   on conflict(event_id,teacher_id) do update set urgency=excluded.urgency,duty=excluded.duty,deleted_at=null,updated_at=clock_timestamp(),updated_by=auth.uid();
 end if;
 insert into public.ejadwal_exam_maintenance_audit(event_id,action,actor,before_data,after_data)
 select e.id,case when p_archive then 'COMMITTEE_ARCHIVE' else 'COMMITTEE_SAVE' end,auth.uid(),coalesce(to_jsonb(old),'null'::jsonb),to_jsonb(c) from public.ejadwal_exam_committee c where c.event_id=e.id and c.teacher_id=p_teacher;
 update public.ejadwal_exam_events set updated_at=greatest(clock_timestamp(),e.updated_at+interval '1 microsecond'),updated_by=auth.uid() where id=e.id returning updated_at into stamp;
 return stamp;
end $$;
revoke all on function public.ejadwal_exam_committee_read_v1(uuid),public.ejadwal_exam_committee_write_v1(uuid,timestamptz,uuid,text,text,boolean) from public,anon,authenticated;
grant execute on function public.ejadwal_exam_committee_read_v1(uuid),public.ejadwal_exam_committee_write_v1(uuid,timestamptz,uuid,text,text,boolean) to authenticated;
-- Controlling is a distinct duty, never a classroom/subject or an invigilation slot.
create table public.ejadwal_exam_controlling (
 id uuid primary key default gen_random_uuid(), event_id uuid not null, exam_date date not null, session_code text not null,
 teacher_id uuid not null references public.teachers(id), area text not null check(char_length(btrim(area)) between 1 and 120),
 updated_at timestamptz not null default clock_timestamp(), updated_by uuid not null, deleted_at timestamptz,
 foreign key(event_id,exam_date,session_code) references public.ejadwal_exam_sessions(event_id,exam_date,session_code)
);
create unique index ex051_control_teacher_once on public.ejadwal_exam_controlling(event_id,exam_date,session_code,teacher_id) where deleted_at is null;
alter table public.ejadwal_exam_controlling enable row level security;
revoke all on public.ejadwal_exam_controlling from public,anon,authenticated;
create function public.ejadwal_exam_control_read_v1(p_event_id uuid,p_date date) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare e public.ejadwal_exam_events%rowtype;
begin
 if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
 select * into e from public.ejadwal_exam_events where id=p_event_id and deleted_at is null and status in ('PUBLISHED','FINALIZED');
 if not found or p_date is null or p_date not between e.date_start and e.date_end then raise exception 'Invalid exam date'; end if;
 return jsonb_build_object('event_id',e.id,'date',p_date,'updated_at',e.updated_at,
 'sessions',(select coalesce(jsonb_agg(jsonb_build_object('code',j.session_code,'start',j.start_time,'end',j.end_time) order by j.start_time),'[]'::jsonb) from public.ejadwal_exam_sessions j where j.event_id=e.id and j.exam_date=p_date and j.deleted_at is null),
 'teachers',(select coalesce(jsonb_agg(jsonb_build_object('id',t.id,'name',t.full_name) order by t.full_name,t.id),'[]'::jsonb) from public.teachers t where t.is_active),
 'assignments',(select coalesce(jsonb_agg(jsonb_build_object('id',c.id,'teacher_id',c.teacher_id,'name',t.full_name,'session',c.session_code,'area',c.area,'deleted',c.deleted_at is not null) order by c.session_code,c.area,t.full_name),'[]'::jsonb) from public.ejadwal_exam_controlling c join public.teachers t on t.id=c.teacher_id where c.event_id=e.id and c.exam_date=p_date));
end $$;
create function public.ejadwal_exam_control_write_v1(p_event_id uuid,p_expected timestamptz,p_date date,p_id uuid,p_teacher uuid,p_session text,p_area text,p_archive boolean) returns timestamptz
language plpgsql security definer set search_path='' as $$
declare e public.ejadwal_exam_events%rowtype; old public.ejadwal_exam_controlling%rowtype; rid uuid; stamp timestamptz;
begin
 if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
 select * into e from public.ejadwal_exam_events where id=p_event_id for update;
 if not found or e.deleted_at is not null or e.status<>'PUBLISHED' or e.updated_at is distinct from p_expected then raise exception 'Exam changed or locked; reload first' using errcode='40001'; end if;
 if p_date is null or p_date not between e.date_start and e.date_end or p_archive is null then raise exception 'Invalid control input'; end if;
 if p_id is not null then
  select * into old from public.ejadwal_exam_controlling where id=p_id and event_id=e.id and exam_date=p_date and deleted_at is null;
  if not found then raise exception 'Active controlling duty not found'; end if;
 end if;
 if p_archive then
  if old.id is null then raise exception 'Active controlling duty required'; end if;
  update public.ejadwal_exam_controlling set deleted_at=clock_timestamp(),updated_at=clock_timestamp(),updated_by=auth.uid() where id=old.id; rid:=old.id;
 else
  if p_teacher is null or not exists(select 1 from public.teachers where id=p_teacher and is_active) or p_area is null or char_length(btrim(p_area)) not between 1 and 120 or not exists(select 1 from public.ejadwal_exam_sessions j where j.event_id=e.id and j.exam_date=p_date and j.session_code=p_session and j.deleted_at is null) then raise exception 'Invalid teacher, area or session'; end if;
  if public.ejadwal_exam_regular_full_day_v1(p_teacher,p_date) or exists(select 1 from public.ejadwal_exam_leave_requests l where l.event_id=e.id and l.exam_date=p_date and l.teacher_id=p_teacher and l.deleted_at is null and l.status in ('PENDING','APPROVED') and p_session=any(l.session_codes)) then raise exception 'Controller unavailable due to leave'; end if;
  if exists(select 1 from public.ejadwal_exam_effective_v1 q where q.event_id=e.id and q.exam_date=p_date and q.session_code=p_session and q.deleted_at is null and q.effective_teacher_id=p_teacher) then raise exception 'Controller already assigned as supervisor'; end if;
  if exists(select 1 from public.ejadwal_exam_controlling c where c.event_id=e.id and c.exam_date=p_date and c.session_code=p_session and c.teacher_id=p_teacher and c.deleted_at is null and c.id is distinct from p_id) then raise exception 'Controller already assigned'; end if;
  if old.id is null then insert into public.ejadwal_exam_controlling(event_id,exam_date,session_code,teacher_id,area,updated_by) values(e.id,p_date,p_session,p_teacher,btrim(p_area),auth.uid()) returning id into rid;
  else update public.ejadwal_exam_controlling set session_code=p_session,teacher_id=p_teacher,area=btrim(p_area),updated_at=clock_timestamp(),updated_by=auth.uid() where id=old.id returning id into rid; end if;
 end if;
 insert into public.ejadwal_exam_maintenance_audit(event_id,action,actor,before_data,after_data) select e.id,case when p_archive then 'CONTROL_ARCHIVE' else 'CONTROL_SAVE' end,auth.uid(),coalesce(to_jsonb(old),'null'::jsonb),to_jsonb(c) from public.ejadwal_exam_controlling c where c.id=rid;
 update public.ejadwal_exam_events set updated_at=greatest(clock_timestamp(),e.updated_at+interval '1 microsecond'),updated_by=auth.uid() where id=e.id returning updated_at into stamp;
 return stamp;
end $$;
revoke all on function public.ejadwal_exam_control_read_v1(uuid,date),public.ejadwal_exam_control_write_v1(uuid,timestamptz,date,uuid,uuid,text,text,boolean) from public,anon,authenticated;
grant execute on function public.ejadwal_exam_control_read_v1(uuid,date),public.ejadwal_exam_control_write_v1(uuid,timestamptz,date,uuid,uuid,text,text,boolean) to authenticated;
create or replace function public.ejadwal_exam_badal_day_v1(p_event_id uuid,p_date date) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare e public.ejadwal_exam_events%rowtype;
begin
 if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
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
 select jsonb_build_object('updated_at',e.updated_at,'sessions',(select coalesce(jsonb_agg(to_jsonb(j) order by j.start_time),'[]'::jsonb) from sessions j),'teachers',(select coalesce(jsonb_agg(to_jsonb(t) order by t.full_name,t.id),'[]'::jsonb) from teachers t),'slots',(select coalesce(jsonb_agg(jsonb_build_object('session_code',s.session_code,'room_code',s.room_code,'original_id',s.teacher_id,'original_name',o.full_name,'effective_id',s.effective_teacher_id,'effective_name',t.full_name,'is_badal',s.is_badal,'waiting',s.effective_teacher_id is null or s.leave_approved,'note',b.note) order by s.start_time,s.room_code),'[]'::jsonb) from effective s left join public.teachers o on o.id=s.teacher_id left join public.teachers t on t.id=s.effective_teacher_id left join public.ejadwal_exam_badal b on (b.event_id,b.exam_date,b.session_code,b.room_code)=(s.event_id,s.exam_date,s.session_code,s.room_code) and b.deleted_at is null where s.exam_date=p_date)));
end $$;
create or replace function public.ejadwal_exam_badal_write_v1(p_event_id uuid,p_expected_updated_at timestamptz,p_date date,p_session text,p_room text,p_substitute uuid,p_note text,p_reviewed boolean,p_archive boolean) returns timestamptz
language plpgsql security definer set search_path='' as $$
declare e public.ejadwal_exam_events%rowtype; s public.ejadwal_exam_slots%rowtype; b public.ejadwal_exam_badal%rowtype; stamp timestamptz; before_j jsonb;
begin
 if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
 select * into e from public.ejadwal_exam_events where id=p_event_id for update;
 if not found or e.deleted_at is not null or e.status<>'PUBLISHED' or e.updated_at is distinct from p_expected_updated_at then raise exception 'Exam changed or locked; reload first' using errcode='40001'; end if;
 if p_reviewed is distinct from true or p_archive is null then raise exception 'Review cross-context conflicts first'; end if;
 select * into s from public.ejadwal_exam_slots where (event_id,exam_date,session_code,room_code)=(e.id,p_date,p_session,p_room) and deleted_at is null;
 if not found or p_session='HR' or not exists(select 1 from public.ejadwal_exam_sessions j where (j.event_id,j.exam_date,j.session_code)=(e.id,p_date,p_session) and j.deleted_at is null) then raise exception 'Active exam slot required'; end if;
 select * into b from public.ejadwal_exam_badal where (event_id,exam_date,session_code,room_code)=(e.id,p_date,p_session,p_room);
 before_j:=coalesce(to_jsonb(b),'null'::jsonb);
 if p_archive then
  if b.event_id is null or b.deleted_at is not null then raise exception 'No active Badal'; end if;
  -- Returning the original teacher must not double-book an effective slot.
  if s.teacher_id is not null and exists(select 1 from public.ejadwal_exam_controlling c where c.event_id=e.id and c.exam_date=p_date and c.session_code=p_session and c.teacher_id=s.teacher_id and c.deleted_at is null) then raise exception 'Original teacher has controlling duty'; end if;
  if s.teacher_id is not null and exists(select 1 from public.ejadwal_exam_effective_v1 q where q.event_id=e.id and q.exam_date=p_date and q.session_code=p_session and q.room_code<>p_room and q.deleted_at is null and q.effective_teacher_id=s.teacher_id) then raise exception 'Original teacher is assigned elsewhere'; end if;
  update public.ejadwal_exam_badal set deleted_at=clock_timestamp(),updated_at=clock_timestamp(),updated_by=auth.uid() where (event_id,exam_date,session_code,room_code)=(e.id,p_date,p_session,p_room);
 else
  if p_substitute is null or p_substitute=s.teacher_id or not exists(select 1 from public.teachers where id=p_substitute and is_active) or p_note is null or char_length(btrim(p_note)) not between 1 and 1000 then raise exception 'Invalid substitute or note'; end if;
  if (b.event_id is null or b.deleted_at is not null) and s.teacher_id is not null and not exists(select 1 from public.ejadwal_exam_effective_v1 q where (q.event_id,q.exam_date,q.session_code,q.room_code)=(e.id,p_date,p_session,p_room) and q.leave_approved) then raise exception 'Slot is not waiting; use normal schedule editor'; end if;
  if exists(select 1 from public.ejadwal_exam_controlling c where c.event_id=e.id and c.exam_date=p_date and c.session_code=p_session and c.teacher_id=p_substitute and c.deleted_at is null) then raise exception 'Substitute has controlling duty'; end if;
  if exists(select 1 from public.ejadwal_exam_committee c where c.event_id=e.id and c.teacher_id=p_substitute and c.deleted_at is null and c.urgency='IMPORTANT') then raise exception 'Important exam committee duty: substitute unavailable'; end if;
  if public.ejadwal_exam_regular_full_day_v1(p_substitute,p_date) or exists(select 1 from public.ejadwal_exam_leave_requests l where l.event_id=e.id and l.exam_date=p_date and l.teacher_id=p_substitute and l.deleted_at is null and l.status in ('PENDING','APPROVED') and p_session=any(l.session_codes)) then raise exception 'Substitute unavailable due to leave'; end if;
  if exists(select 1 from public.ejadwal_exam_effective_v1 q where q.event_id=e.id and q.exam_date=p_date and q.session_code=p_session and q.room_code<>p_room and q.deleted_at is null and q.effective_teacher_id=p_substitute) then raise exception 'Substitute already assigned'; end if;
  insert into public.ejadwal_exam_badal(event_id,exam_date,session_code,room_code,substitute_id,note,updated_by) values(e.id,p_date,p_session,p_room,p_substitute,btrim(p_note),auth.uid()) on conflict(event_id,exam_date,session_code,room_code) do update set substitute_id=excluded.substitute_id,note=excluded.note,updated_by=auth.uid(),updated_at=clock_timestamp(),deleted_at=null;
 end if;
 insert into public.ejadwal_exam_maintenance_audit(event_id,action,actor,before_data,after_data) select e.id,case when p_archive then 'BADAL_DELETE' else 'BADAL_SAVE' end,auth.uid(),before_j,to_jsonb(x) from public.ejadwal_exam_badal x where (x.event_id,x.exam_date,x.session_code,x.room_code)=(e.id,p_date,p_session,p_room);
 update public.ejadwal_exam_events set updated_at=greatest(clock_timestamp(),e.updated_at+interval '1 microsecond'),updated_by=auth.uid() where id=e.id returning updated_at into stamp;
 return stamp;
end $$;
create or replace function public.ejadwal_exam_maintain_v1(p_event_id uuid,p_expected_updated_at timestamptz,p_action text,p_data jsonb) returns timestamptz
language plpgsql security definer set search_path='' as $$
declare e public.ejadwal_exam_events%rowtype; l public.ejadwal_exam_leave_requests%rowtype; s public.ejadwal_exam_sessions%rowtype; a public.ejadwal_exam_slots%rowtype;
 dt date; code text; room text; teacher uuid; st time; en time; sid uuid; codes text[]; cat text; reason text; before_j jsonb:='null'::jsonb; after_j jsonb:='null'::jsonb; stamp timestamptz; exists_row boolean;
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
     select * into a from public.ejadwal_exam_slots where event_id=e.id and exam_date=dt and session_code=code and room_code=room;
     exists_row:=found and a.deleted_at is null;
     before_j:=jsonb_build_object('slot',to_jsonb(a),'subjects',(select coalesce(jsonb_agg(to_jsonb(p)),'[]'::jsonb) from public.ejadwal_exam_slot_subjects p where (p.event_id,p.exam_date,p.session_code,p.room_code)=(e.id,dt,code,room)));
     teacher:=nullif(p_data->>'teacher_id','')::uuid;
     if exists_row and (p_action='SLOT_DELETE' or teacher is distinct from a.teacher_id) and exists(select 1 from public.ejadwal_exam_badal b where (b.event_id,b.exam_date,b.session_code,b.room_code)=(e.id,dt,code,room) and b.deleted_at is null) then raise exception 'Active Badal; archive or edit Badal first'; end if;
     if exists_row and (p_action='SLOT_DELETE' or teacher is distinct from a.teacher_id) and (public.ejadwal_exam_regular_full_day_v1(a.teacher_id,dt) or exists(select 1 from public.ejadwal_exam_leave_requests q where q.event_id=e.id and q.exam_date=dt and q.teacher_id=a.teacher_id and q.deleted_at is null and q.status in ('PENDING','APPROVED') and code=any(q.session_codes))) then raise exception 'Original teacher has active leave; use Badal workflow when available'; end if;
     if p_action='SLOT_DELETE' then
       if not exists_row then raise exception 'Slot not found'; end if;
       if e.status='PUBLISHED' and code<>'HR' and (select count(*) from public.ejadwal_exam_slots q where q.event_id=e.id and q.deleted_at is null and q.session_code<>'HR')<=1 then raise exception 'Cannot archive last published exam slot'; end if;
       update public.ejadwal_exam_slots set deleted_at=clock_timestamp() where (event_id,exam_date,session_code,room_code)=(e.id,dt,code,room);
     else
       if teacher is not null and exists(select 1 from public.ejadwal_exam_controlling c where c.event_id=e.id and c.exam_date=dt and c.session_code=code and c.teacher_id=teacher and c.deleted_at is null) then raise exception 'Teacher has controlling duty'; end if;
       if teacher is not null and (not exists(select 1 from public.teachers where id=teacher and is_active) or ((not exists_row or teacher is distinct from a.teacher_id) and (public.ejadwal_exam_regular_full_day_v1(teacher,dt) or exists(select 1 from public.ejadwal_exam_leave_requests q where q.event_id=e.id and q.exam_date=dt and q.teacher_id=teacher and q.deleted_at is null and q.status in ('PENDING','APPROVED') and code=any(q.session_codes))))) then raise exception 'Teacher inactive or unavailable'; end if;
       if jsonb_typeof(p_data->'subjects') is distinct from 'array' or jsonb_array_length(p_data->'subjects')>200 or (code<>'HR' and jsonb_array_length(p_data->'subjects')=0) then raise exception 'Invalid class/subject list'; end if;
       if exists(select 1 from jsonb_to_recordset(p_data->'subjects') as z(class_id uuid,subject text) where z.class_id is null or z.subject is null or char_length(btrim(z.subject)) not between 1 and 160 or not exists(select 1 from public.ejadwal_exam_room_classes r join public.classes c on c.id=r.class_id where r.event_id=e.id and r.room_code=room and r.class_id=z.class_id and c.is_active)) then raise exception 'Invalid room class or subject'; end if;
       if teacher is not null and exists(select 1 from public.ejadwal_exam_badal b where b.event_id=e.id and b.exam_date=dt and b.session_code=code and b.room_code<>room and b.substitute_id=teacher and b.deleted_at is null) then raise exception 'Teacher already assigned as Badal'; end if;
       insert into public.ejadwal_exam_slots(event_id,exam_date,session_code,room_code,teacher_id) values(e.id,dt,code,room,teacher) on conflict(event_id,exam_date,session_code,room_code) do update set teacher_id=excluded.teacher_id,deleted_at=null;
       delete from public.ejadwal_exam_slot_subjects where (event_id,exam_date,session_code,room_code)=(e.id,dt,code,room);
       insert into public.ejadwal_exam_slot_subjects(event_id,exam_date,session_code,room_code,class_id,subject) select e.id,dt,code,room,z.class_id,btrim(z.subject) from jsonb_to_recordset(p_data->'subjects') z(class_id uuid,subject text);
       if exists(select 1 from public.ejadwal_exam_slot_subjects p join public.ejadwal_exam_slots q using(event_id,exam_date,session_code,room_code) where p.event_id=e.id and p.exam_date=dt and p.session_code=code and q.deleted_at is null group by p.class_id having count(distinct lower(btrim(p.subject)))>1) then raise exception 'Conflicting subjects for split class'; end if;
     end if;
     select jsonb_build_object('slot',to_jsonb(x),'subjects',(select coalesce(jsonb_agg(to_jsonb(p)),'[]'::jsonb) from public.ejadwal_exam_slot_subjects p where (p.event_id,p.exam_date,p.session_code,p.room_code)=(e.id,dt,code,room))) into after_j from public.ejadwal_exam_slots x where (x.event_id,x.exam_date,x.session_code,x.room_code)=(e.id,dt,code,room);
   end if;
 else raise exception 'Unknown maintenance action'; end if;
 insert into public.ejadwal_exam_maintenance_audit(event_id,action,actor,before_data,after_data) values(e.id,p_action,auth.uid(),coalesce(before_j,'null'::jsonb),coalesce(after_j,'null'::jsonb));
 update public.ejadwal_exam_events set updated_at=greatest(clock_timestamp(),e.updated_at+interval '1 microsecond'),updated_by=auth.uid() where id=e.id returning updated_at into stamp;
 return stamp;
end $$;
create or replace function public.ejadwal_public_exam_schedule_v1(p_event_id uuid,p_date date,p_teacher uuid,p_class uuid,p_room text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
 if not exists(select 1 from public.ejadwal_exam_events where id=p_event_id and deleted_at is null and status in ('PUBLISHED','FINALIZED')) then raise exception 'Exam not published' using errcode='22023'; end if;
 if p_date is null and p_teacher is null and p_class is null and p_room is null then raise exception 'A date or specific schedule filter is required' using errcode='22023'; end if;
 select coalesce(jsonb_agg(jsonb_build_object('exam_date',s.exam_date,'session_code',s.session_code,'start_time',j.start_time,'end_time',j.end_time,'room_code',s.room_code,'teacher_id',s.effective_teacher_id,'teacher_name',t.full_name,'original_teacher_id',s.teacher_id,'original_teacher_name',o.full_name,'is_badal',s.is_badal,
 'leave_approved',s.leave_approved,
 'original_whatsapp',case when p_teacher=s.effective_teacher_id and s.is_badal and not s.leave_approved and s.exam_date >= (now() at time zone 'Asia/Jakarta')::date and o.is_active then o.whatsapp_e164 else null end,
 'substitute_whatsapp',case when p_teacher=s.teacher_id and s.is_badal and not s.leave_approved and s.exam_date >= (now() at time zone 'Asia/Jakarta')::date and t.is_active then t.whatsapp_e164 else null end,
 'original_gender',case when p_teacher=s.effective_teacher_id and s.is_badal and not s.leave_approved and s.exam_date >= (now() at time zone 'Asia/Jakarta')::date and o.is_active then o.gender else null end,
 'substitute_gender',case when p_teacher=s.teacher_id and s.is_badal and not s.leave_approved and s.exam_date >= (now() at time zone 'Asia/Jakarta')::date and t.is_active then t.gender else null end,
 'subjects',(select coalesce(jsonb_agg(jsonb_build_object('class_id',p.class_id,'class_name',c.display_name,'subject',p.subject) order by c.display_name,p.class_id),'[]'::jsonb) from public.ejadwal_exam_slot_subjects p join public.classes c on c.id=p.class_id where (p.event_id,p.exam_date,p.session_code,p.room_code)=(s.event_id,s.exam_date,s.session_code,s.room_code))) order by s.exam_date,j.start_time,s.room_code),'[]'::jsonb) into result
 from public.ejadwal_exam_effective_v1 s join public.ejadwal_exam_sessions j on (j.event_id,j.exam_date,j.session_code)=(s.event_id,s.exam_date,s.session_code) left join public.teachers t on t.id=s.effective_teacher_id left join public.teachers o on o.id=s.teacher_id
 where s.event_id=p_event_id and s.deleted_at is null and j.deleted_at is null and (p_date is null or s.exam_date=p_date) and (p_teacher is null or s.teacher_id=p_teacher or s.effective_teacher_id=p_teacher) and (p_room is null or s.room_code=p_room) and (p_class is null or exists(select 1 from public.ejadwal_exam_slot_subjects p where (p.event_id,p.exam_date,p.session_code,p.room_code)=(s.event_id,s.exam_date,s.session_code,s.room_code) and p.class_id=p_class));
 -- Control duties are returned only for teacher or management views, not class/physical-room filters.
 if p_class is null and p_room is null then
  result:=result||(select coalesce(jsonb_agg(jsonb_build_object('exam_date',c.exam_date,'session_code',c.session_code,'start_time',j.start_time,'end_time',j.end_time,'room_code','CONTROLLING — '||c.area,'teacher_id',c.teacher_id,'teacher_name',t.full_name,'duty_kind','CONTROLLING','control_id',c.id,'leave_approved',public.ejadwal_exam_regular_full_day_v1(c.teacher_id,c.exam_date) or exists(select 1 from public.ejadwal_exam_leave_requests l where l.event_id=c.event_id and l.exam_date=c.exam_date and l.teacher_id=c.teacher_id and l.deleted_at is null and l.status='APPROVED' and c.session_code=any(l.session_codes)),'subjects','[]'::jsonb) order by c.exam_date,j.start_time,c.area,c.id),'[]'::jsonb) from public.ejadwal_exam_controlling c join public.ejadwal_exam_sessions j using(event_id,exam_date,session_code) join public.teachers t on t.id=c.teacher_id where c.event_id=p_event_id and c.deleted_at is null and j.deleted_at is null and (p_date is null or c.exam_date=p_date) and (p_teacher is null or c.teacher_id=p_teacher));
 end if;
 return result;
end $$;
create or replace function public.ejadwal_exam_analytics_v1(p_event_id uuid,p_date date default null) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare e public.ejadwal_exam_events%rowtype;
begin
 if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
 select * into e from public.ejadwal_exam_events where id=p_event_id and deleted_at is null and status in ('PUBLISHED','FINALIZED');
 if not found or (p_date is not null and p_date not between e.date_start and e.date_end) then raise exception 'Invalid exam period/date'; end if;
 return (with slots as materialized (
  select s.teacher_id,s.effective_teacher_id,s.is_badal,coalesce(s.leave_approved,false) leave_approved,extract(epoch from (j.end_time-j.start_time))/60 as minutes
  from public.ejadwal_exam_effective_v1 s join public.ejadwal_exam_sessions j using(event_id,exam_date,session_code)
  where s.event_id=e.id and s.deleted_at is null and j.deleted_at is null and s.session_code<>'HR' and (p_date is null or s.exam_date=p_date)
 ), original as (select teacher_id,count(*) original,count(*) filter(where is_badal) replaced from slots where teacher_id is not null group by teacher_id),
 effective as (select effective_teacher_id,count(*) filter(where not leave_approved and not is_badal) regular,count(*) filter(where not leave_approved and is_badal) badal,count(*) filter(where not leave_approved) effective,coalesce(sum(minutes) filter(where not leave_approved),0) minutes,count(*) filter(where leave_approved) waiting from slots where effective_teacher_id is not null group by effective_teacher_id),
 control_load as (select c.teacher_id,count(*) controlling,coalesce(sum(extract(epoch from (j.end_time-j.start_time))/60),0) controlling_minutes
 from public.ejadwal_exam_controlling c join public.ejadwal_exam_sessions j using(event_id,exam_date,session_code)
 where c.event_id=e.id and c.deleted_at is null and j.deleted_at is null and (p_date is null or c.exam_date=p_date) and not public.ejadwal_exam_regular_full_day_v1(c.teacher_id,c.exam_date) and not exists(select 1 from public.ejadwal_exam_leave_requests l where l.event_id=c.event_id and l.exam_date=c.exam_date and l.teacher_id=c.teacher_id and l.deleted_at is null and l.status='APPROVED' and c.session_code=any(l.session_codes)) group by c.teacher_id),
 roster as (select t.id,t.full_name name,coalesce(t.gender::text,'UNKNOWN') gender,t.is_active active,coalesce(o.original,0) original,coalesce(o.replaced,0) replaced,coalesce(f.regular,0) regular,coalesce(f.badal,0) badal,coalesce(f.effective,0) effective,coalesce(f.minutes,0) minutes,coalesce(f.waiting,0) waiting,coalesce(cl.controlling,0) controlling,coalesce(cl.controlling_minutes,0) controlling_minutes from public.teachers t left join original o on o.teacher_id=t.id left join effective f on f.effective_teacher_id=t.id left join control_load cl on cl.teacher_id=t.id where t.is_active or o.teacher_id is not null or f.effective_teacher_id is not null or cl.teacher_id is not null)
 select jsonb_build_object('event_id',e.id,'date',p_date,'dates',(select coalesce(jsonb_agg(d.exam_date order by d.exam_date),'[]'::jsonb) from (select distinct exam_date from public.ejadwal_exam_sessions where event_id=e.id and deleted_at is null) d),
 'slots',(select count(*) from slots),'assigned',(select count(*) from slots where effective_teacher_id is not null and not leave_approved),'waiting',(select count(*) from slots where effective_teacher_id is null or leave_approved),'teachers',(select coalesce(jsonb_agg(to_jsonb(r) order by r.name,r.id),'[]'::jsonb) from roster r)));
end $$;
commit;
