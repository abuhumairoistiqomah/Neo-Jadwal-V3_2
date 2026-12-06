-- EX03B.1: session-based leave survives an explicitly confirmed time change. Requires EX03B.
begin;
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
     if exists_row and (p_action='SLOT_DELETE' or teacher is distinct from a.teacher_id) and (public.ejadwal_exam_regular_full_day_v1(a.teacher_id,dt) or exists(select 1 from public.ejadwal_exam_leave_requests q where q.event_id=e.id and q.exam_date=dt and q.teacher_id=a.teacher_id and q.deleted_at is null and q.status in ('PENDING','APPROVED') and code=any(q.session_codes))) then raise exception 'Original teacher has active leave; use Badal workflow when available'; end if;
     if p_action='SLOT_DELETE' then
       if not exists_row then raise exception 'Slot not found'; end if;
       if e.status='PUBLISHED' and code<>'HR' and (select count(*) from public.ejadwal_exam_slots q where q.event_id=e.id and q.deleted_at is null and q.session_code<>'HR')<=1 then raise exception 'Cannot archive last published exam slot'; end if;
       update public.ejadwal_exam_slots set deleted_at=clock_timestamp() where (event_id,exam_date,session_code,room_code)=(e.id,dt,code,room);
     else
       if teacher is not null and (not exists(select 1 from public.teachers where id=teacher and is_active) or ((not exists_row or teacher is distinct from a.teacher_id) and (public.ejadwal_exam_regular_full_day_v1(teacher,dt) or exists(select 1 from public.ejadwal_exam_leave_requests q where q.event_id=e.id and q.exam_date=dt and q.teacher_id=teacher and q.deleted_at is null and q.status in ('PENDING','APPROVED') and code=any(q.session_codes))))) then raise exception 'Teacher inactive or unavailable'; end if;
       if jsonb_typeof(p_data->'subjects') is distinct from 'array' or jsonb_array_length(p_data->'subjects')>200 or (code<>'HR' and jsonb_array_length(p_data->'subjects')=0) then raise exception 'Invalid class/subject list'; end if;
       if exists(select 1 from jsonb_to_recordset(p_data->'subjects') as z(class_id uuid,subject text) where z.class_id is null or z.subject is null or char_length(btrim(z.subject)) not between 1 and 160 or not exists(select 1 from public.ejadwal_exam_room_classes r join public.classes c on c.id=r.class_id where r.event_id=e.id and r.room_code=room and r.class_id=z.class_id and c.is_active)) then raise exception 'Invalid room class or subject'; end if;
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
commit;
