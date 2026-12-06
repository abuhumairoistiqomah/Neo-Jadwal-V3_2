-- EX04A: Exam Badal foundation, availability and scoped effective schedules. Requires EX03B.1.
begin;
create table public.ejadwal_exam_badal (
 event_id uuid not null, exam_date date not null, session_code text not null, room_code text not null,
 substitute_id uuid not null references public.teachers(id), note text not null check(char_length(note) between 1 and 1000),
 updated_at timestamptz not null default clock_timestamp(), updated_by uuid not null, deleted_at timestamptz,
 primary key(event_id,exam_date,session_code,room_code),
 foreign key(event_id,exam_date,session_code,room_code) references public.ejadwal_exam_slots(event_id,exam_date,session_code,room_code)
);
alter table public.ejadwal_exam_badal enable row level security;
revoke all on public.ejadwal_exam_badal from public,anon,authenticated;
create unique index ex04a_badal_once on public.ejadwal_exam_badal(event_id,exam_date,session_code,substitute_id) where deleted_at is null;
-- Private effective projection. Never grant this view to API roles.
create view public.ejadwal_exam_effective_v1 as
 select s.*, coalesce(b.substitute_id,s.teacher_id) as effective_teacher_id, b.substitute_id is not null as is_badal,
 public.ejadwal_exam_regular_full_day_v1(coalesce(b.substitute_id,s.teacher_id),s.exam_date) or exists(
 select 1 from public.ejadwal_exam_leave_requests l where l.event_id=s.event_id and l.exam_date=s.exam_date and l.teacher_id=coalesce(b.substitute_id,s.teacher_id) and l.deleted_at is null and l.status='APPROVED' and s.session_code=any(l.session_codes)) as leave_approved
 from public.ejadwal_exam_slots s left join public.ejadwal_exam_badal b on (b.event_id,b.exam_date,b.session_code,b.room_code)=(s.event_id,s.exam_date,s.session_code,s.room_code) and b.deleted_at is null;
revoke all on public.ejadwal_exam_effective_v1 from public,anon,authenticated;
create function public.ejadwal_exam_badal_day_v1(p_event_id uuid,p_date date) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare e public.ejadwal_exam_events%rowtype;
begin
 if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
 select * into e from public.ejadwal_exam_events where id=p_event_id and deleted_at is null and status in ('PUBLISHED','FINALIZED');
 if not found or p_date is null or p_date not between e.date_start and e.date_end then raise exception 'Invalid exam date'; end if;
 return (with effective as materialized (select s.*,j.start_time,j.end_time from public.ejadwal_exam_effective_v1 s join public.ejadwal_exam_sessions j using(event_id,exam_date,session_code) where s.event_id=e.id and s.deleted_at is null and j.deleted_at is null),
 load as (select effective_teacher_id,count(*) filter(where session_code<>'HR' and not leave_approved) as total,count(*) filter(where exam_date=p_date and session_code<>'HR' and not leave_approved) as daily,count(*) filter(where is_badal and session_code<>'HR' and not leave_approved) as badal,coalesce(sum(extract(epoch from (end_time-start_time))/60) filter(where session_code<>'HR' and not leave_approved),0) as minutes from effective group by effective_teacher_id),
 sessions as (select session_code,start_time,end_time from public.ejadwal_exam_sessions where event_id=e.id and exam_date=p_date and deleted_at is null),
 teachers as (select t.id,t.full_name,t.gender,coalesce(l.total,0) total,coalesce(l.daily,0) daily,coalesce(l.badal,0) badal,coalesce(l.minutes,0) minutes, (select coalesce(jsonb_object_agg(j.session_code,case when public.ejadwal_exam_regular_full_day_v1(t.id,p_date) or exists(select 1 from public.ejadwal_exam_leave_requests q where q.event_id=e.id and q.exam_date=p_date and q.teacher_id=t.id and q.deleted_at is null and q.status in ('PENDING','APPROVED') and j.session_code=any(q.session_codes)) then 'LEAVE' when exists(select 1 from effective s where s.exam_date=p_date and s.session_code=j.session_code and s.effective_teacher_id=t.id) then 'BUSY' else 'FREE' end),'{}'::jsonb) from sessions j) states from public.teachers t left join load l on l.effective_teacher_id=t.id where t.is_active)
 select jsonb_build_object('updated_at',e.updated_at,'sessions',(select coalesce(jsonb_agg(to_jsonb(j) order by j.start_time),'[]'::jsonb) from sessions j),'teachers',(select coalesce(jsonb_agg(to_jsonb(t) order by t.full_name,t.id),'[]'::jsonb) from teachers t),'slots',(select coalesce(jsonb_agg(jsonb_build_object('session_code',s.session_code,'room_code',s.room_code,'original_id',s.teacher_id,'original_name',o.full_name,'effective_id',s.effective_teacher_id,'effective_name',t.full_name,'is_badal',s.is_badal,'waiting',s.effective_teacher_id is null or s.leave_approved,'note',b.note) order by s.start_time,s.room_code),'[]'::jsonb) from effective s left join public.teachers o on o.id=s.teacher_id left join public.teachers t on t.id=s.effective_teacher_id left join public.ejadwal_exam_badal b on (b.event_id,b.exam_date,b.session_code,b.room_code)=(s.event_id,s.exam_date,s.session_code,s.room_code) and b.deleted_at is null where s.exam_date=p_date)));
end $$;
create function public.ejadwal_exam_badal_write_v1(p_event_id uuid,p_expected_updated_at timestamptz,p_date date,p_session text,p_room text,p_substitute uuid,p_note text,p_reviewed boolean,p_archive boolean) returns timestamptz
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
  if s.teacher_id is not null and exists(select 1 from public.ejadwal_exam_effective_v1 q where q.event_id=e.id and q.exam_date=p_date and q.session_code=p_session and q.room_code<>p_room and q.deleted_at is null and q.effective_teacher_id=s.teacher_id) then raise exception 'Original teacher is assigned elsewhere'; end if;
  update public.ejadwal_exam_badal set deleted_at=clock_timestamp(),updated_at=clock_timestamp(),updated_by=auth.uid() where (event_id,exam_date,session_code,room_code)=(e.id,p_date,p_session,p_room);
 else
  if p_substitute is null or p_substitute=s.teacher_id or not exists(select 1 from public.teachers where id=p_substitute and is_active) or p_note is null or char_length(btrim(p_note)) not between 1 and 1000 then raise exception 'Invalid substitute or note'; end if;
  if (b.event_id is null or b.deleted_at is not null) and s.teacher_id is not null and not exists(select 1 from public.ejadwal_exam_effective_v1 q where (q.event_id,q.exam_date,q.session_code,q.room_code)=(e.id,p_date,p_session,p_room) and q.leave_approved) then raise exception 'Slot is not waiting; use normal schedule editor'; end if;
  if public.ejadwal_exam_regular_full_day_v1(p_substitute,p_date) or exists(select 1 from public.ejadwal_exam_leave_requests l where l.event_id=e.id and l.exam_date=p_date and l.teacher_id=p_substitute and l.deleted_at is null and l.status in ('PENDING','APPROVED') and p_session=any(l.session_codes)) then raise exception 'Substitute unavailable due to leave'; end if;
  if exists(select 1 from public.ejadwal_exam_effective_v1 q where q.event_id=e.id and q.exam_date=p_date and q.session_code=p_session and q.room_code<>p_room and q.deleted_at is null and q.effective_teacher_id=p_substitute) then raise exception 'Substitute already assigned'; end if;
  insert into public.ejadwal_exam_badal(event_id,exam_date,session_code,room_code,substitute_id,note,updated_by) values(e.id,p_date,p_session,p_room,p_substitute,btrim(p_note),auth.uid()) on conflict(event_id,exam_date,session_code,room_code) do update set substitute_id=excluded.substitute_id,note=excluded.note,updated_by=auth.uid(),updated_at=clock_timestamp(),deleted_at=null;
 end if;
 insert into public.ejadwal_exam_maintenance_audit(event_id,action,actor,before_data,after_data) select e.id,case when p_archive then 'BADAL_DELETE' else 'BADAL_SAVE' end,auth.uid(),before_j,to_jsonb(x) from public.ejadwal_exam_badal x where (x.event_id,x.exam_date,x.session_code,x.room_code)=(e.id,p_date,p_session,p_room);
 update public.ejadwal_exam_events set updated_at=greatest(clock_timestamp(),e.updated_at+interval '1 microsecond'),updated_by=auth.uid() where id=e.id returning updated_at into stamp;
 return stamp;
end $$;
revoke all on function public.ejadwal_exam_badal_day_v1(uuid,date),public.ejadwal_exam_badal_write_v1(uuid,timestamptz,date,text,text,uuid,text,boolean,boolean) from public,anon,authenticated;
grant execute on function public.ejadwal_exam_badal_day_v1(uuid,date),public.ejadwal_exam_badal_write_v1(uuid,timestamptz,date,text,text,uuid,text,boolean,boolean) to authenticated;

create or replace function public.ejadwal_public_exam_directory_v1(p_event_id uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if not exists(select 1 from public.ejadwal_exam_events where id=p_event_id and deleted_at is null and status in ('PUBLISHED','FINALIZED')) then raise exception 'Exam not published' using errcode='22023'; end if;
 return jsonb_build_object(
 'teachers',(select coalesce(jsonb_agg(jsonb_build_object('id',t.id,'name',t.full_name) order by t.full_name,t.id),'[]'::jsonb) from public.teachers t where t.is_active or exists(select 1 from public.ejadwal_exam_slots s where s.event_id=p_event_id and s.teacher_id=t.id and s.deleted_at is null) or exists(select 1 from public.ejadwal_exam_badal b where b.event_id=p_event_id and b.substitute_id=t.id and b.deleted_at is null)),
 'classes',(select coalesce(jsonb_agg(jsonb_build_object('id',c.id,'name',c.display_name) order by c.display_name,c.id),'[]'::jsonb) from public.classes c where exists(select 1 from public.ejadwal_exam_room_classes r where r.event_id=p_event_id and r.class_id=c.id)),
 'rooms',(select coalesce(jsonb_agg(room_code order by room_code),'[]'::jsonb) from public.ejadwal_exam_rooms where event_id=p_event_id),
 'sessions',(select coalesce(jsonb_agg(jsonb_build_object('exam_date',exam_date,'session_code',session_code,'start_time',start_time,'end_time',end_time) order by exam_date,start_time),'[]'::jsonb) from public.ejadwal_exam_sessions where event_id=p_event_id and deleted_at is null),
 'dates',(select coalesce(jsonb_agg(exam_date order by exam_date),'[]'::jsonb) from (select distinct exam_date from public.ejadwal_exam_sessions where event_id=p_event_id and deleted_at is null) d));
end $$;
create or replace function public.ejadwal_public_exam_schedule_v1(p_event_id uuid,p_date date,p_teacher uuid,p_class uuid,p_room text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
 if not exists(select 1 from public.ejadwal_exam_events where id=p_event_id and deleted_at is null and status in ('PUBLISHED','FINALIZED')) then raise exception 'Exam not published' using errcode='22023'; end if;
 if p_date is null and p_teacher is null and p_class is null and p_room is null then raise exception 'A date or specific schedule filter is required' using errcode='22023'; end if;
 select coalesce(jsonb_agg(jsonb_build_object('exam_date',s.exam_date,'session_code',s.session_code,'start_time',j.start_time,'end_time',j.end_time,'room_code',s.room_code,'teacher_id',s.effective_teacher_id,'teacher_name',t.full_name,'original_teacher_id',s.teacher_id,'original_teacher_name',o.full_name,'is_badal',s.is_badal,
 'leave_approved',s.leave_approved,
 'subjects',(select coalesce(jsonb_agg(jsonb_build_object('class_id',p.class_id,'class_name',c.display_name,'subject',p.subject) order by c.display_name,p.class_id),'[]'::jsonb) from public.ejadwal_exam_slot_subjects p join public.classes c on c.id=p.class_id where (p.event_id,p.exam_date,p.session_code,p.room_code)=(s.event_id,s.exam_date,s.session_code,s.room_code))) order by s.exam_date,j.start_time,s.room_code),'[]'::jsonb) into result
 from public.ejadwal_exam_effective_v1 s join public.ejadwal_exam_sessions j on (j.event_id,j.exam_date,j.session_code)=(s.event_id,s.exam_date,s.session_code) left join public.teachers t on t.id=s.effective_teacher_id left join public.teachers o on o.id=s.teacher_id
 where s.event_id=p_event_id and s.deleted_at is null and j.deleted_at is null and (p_date is null or s.exam_date=p_date) and (p_teacher is null or s.teacher_id=p_teacher or s.effective_teacher_id=p_teacher) and (p_room is null or s.room_code=p_room) and (p_class is null or exists(select 1 from public.ejadwal_exam_slot_subjects p where (p.event_id,p.exam_date,p.session_code,p.room_code)=(s.event_id,s.exam_date,s.session_code,s.room_code) and p.class_id=p_class));
 return result;
end $$;
create or replace function public.ejadwal_list_exam_leave_v1(p_event_id uuid,p_offset integer default 0) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
 if p_offset is null or p_offset<0 then raise exception 'Invalid offset' using errcode='22023'; end if;
 return (select coalesce(jsonb_agg(to_jsonb(q) order by q.created_at desc,q.id),'[]'::jsonb) from (select l.id,l.teacher_id,l.updated_at,l.exam_date,l.session_codes,l.category,l.reason,l.status,l.created_at,l.decided_at,l.decision_note,t.full_name as teacher_name,
 (select coalesce(jsonb_agg(jsonb_build_object('session_code',s.session_code,'room_code',s.room_code) order by s.session_code,s.room_code),'[]'::jsonb) from public.ejadwal_exam_effective_v1 s where s.event_id=l.event_id and s.exam_date=l.exam_date and (s.effective_teacher_id=l.teacher_id or s.teacher_id=l.teacher_id) and s.session_code=any(l.session_codes) and s.deleted_at is null) as duties
 from public.ejadwal_exam_leave_requests l join public.teachers t on t.id=l.teacher_id where l.event_id=p_event_id and l.deleted_at is null order by l.created_at desc,l.id limit 50 offset p_offset) q);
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
create or replace function public.ejadwal_exam_draft_summary_v1(p_event_id uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
  if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
  select jsonb_build_object('event_id',e.id,'status',e.status,'updated_at',e.updated_at,
    'sessions',(select count(*) from public.ejadwal_exam_sessions where event_id=e.id and deleted_at is null),
    'rooms',(select count(*) from public.ejadwal_exam_rooms where event_id=e.id),
    'exam_slots',(select count(*) from public.ejadwal_exam_slots where event_id=e.id and deleted_at is null and session_code<>'HR'),
    'assigned',(select count(*) from public.ejadwal_exam_effective_v1 where event_id=e.id and deleted_at is null and session_code<>'HR' and effective_teacher_id is not null and (e.status='DRAFT' or not leave_approved)),
    'waiting',(select count(*) from public.ejadwal_exam_effective_v1 where event_id=e.id and deleted_at is null and session_code<>'HR' and (effective_teacher_id is null or (e.status<>'DRAFT' and leave_approved))),
    'subjects',(select count(*) from public.ejadwal_exam_slot_subjects p join public.ejadwal_exam_slots s using(event_id,exam_date,session_code,room_code) where p.event_id=e.id and s.deleted_at is null)) into result
  from public.ejadwal_exam_events e where e.id=p_event_id and e.deleted_at is null;
  if result is null then raise exception 'Exam event not found' using errcode='22023'; end if;
  return result;
end $$;
commit;
