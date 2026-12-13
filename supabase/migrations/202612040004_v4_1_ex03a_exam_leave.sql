-- EX03A: session calendar projection and independent exam leave request/approval.
-- No regular leave, HRIS or replacement mutation. Anonymous submission follows existing public workflow.
begin;
create table public.ejadwal_exam_leave_requests (
 id uuid primary key default gen_random_uuid(),
 event_id uuid not null references public.ejadwal_exam_events(id) on delete restrict,
 teacher_id uuid not null references public.teachers(id) on delete restrict,
 exam_date date not null,
 session_codes text[] not null check(cardinality(session_codes) between 1 and 100),
 category text not null check(category in ('PERSONAL','SCHOOL_DUTY')),
 reason text not null check(char_length(btrim(reason)) between 1 and 1000),
 status text not null default 'PENDING' check(status in ('PENDING','APPROVED','REJECTED')),
 created_at timestamptz not null default clock_timestamp(),
 decided_at timestamptz,
 decided_by uuid,
 decision_note text check(char_length(decision_note)<=1000)
);
alter table public.ejadwal_exam_leave_requests enable row level security;
revoke all on public.ejadwal_exam_leave_requests from public,anon,authenticated;
create index ex03a_exam_leave_lookup on public.ejadwal_exam_leave_requests(event_id,exam_date,teacher_id,status);
create function public.ejadwal_submit_exam_leave_v1(p_event_id uuid,p_teacher_id uuid,p_date date,p_sessions text[],p_category text,p_reason text) returns uuid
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
revoke all on function public.ejadwal_submit_exam_leave_v1(uuid,uuid,date,text[],text,text) from public,anon,authenticated;
grant execute on function public.ejadwal_submit_exam_leave_v1(uuid,uuid,date,text[],text,text) to anon,authenticated;
create function public.ejadwal_list_exam_leave_v1(p_event_id uuid,p_offset integer default 0) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
 if p_offset is null or p_offset<0 then raise exception 'Invalid offset' using errcode='22023'; end if;
 return (select coalesce(jsonb_agg(to_jsonb(q) order by q.created_at desc,q.id),'[]'::jsonb) from (select l.id,l.exam_date,l.session_codes,l.category,l.reason,l.status,l.created_at,l.decided_at,l.decision_note,t.full_name as teacher_name,
 (select coalesce(jsonb_agg(jsonb_build_object('session_code',s.session_code,'room_code',s.room_code) order by s.session_code,s.room_code),'[]'::jsonb) from public.ejadwal_exam_slots s where s.event_id=l.event_id and s.exam_date=l.exam_date and s.teacher_id=l.teacher_id and s.session_code=any(l.session_codes)) as duties
 from public.ejadwal_exam_leave_requests l join public.teachers t on t.id=l.teacher_id where l.event_id=p_event_id order by l.created_at desc,l.id limit 50 offset p_offset) q);
end $$;
revoke all on function public.ejadwal_list_exam_leave_v1(uuid,integer) from public,anon,authenticated;
grant execute on function public.ejadwal_list_exam_leave_v1(uuid,integer) to authenticated;
create function public.ejadwal_decide_exam_leave_v1(p_id uuid,p_decision text,p_note text) returns void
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
revoke all on function public.ejadwal_decide_exam_leave_v1(uuid,text,text) from public,anon,authenticated;
grant execute on function public.ejadwal_decide_exam_leave_v1(uuid,text,text) to authenticated;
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
revoke all on function public.ejadwal_public_exam_directory_v1(uuid) from public,anon,authenticated;
grant execute on function public.ejadwal_public_exam_directory_v1(uuid) to anon,authenticated;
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
revoke all on function public.ejadwal_public_exam_schedule_v1(uuid,date,uuid,uuid,text) from public,anon,authenticated;
grant execute on function public.ejadwal_public_exam_schedule_v1(uuid,date,uuid,uuid,text) to anon,authenticated;
commit;
