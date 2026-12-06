-- EX-BETA.3B: one unresolved exam leave per teacher/event, public minimal status.
-- No history rewrite; existing duplicate pending rows remain for staff resolution.
begin;
create index if not exists exbeta3b_leave_teacher_status on public.ejadwal_exam_leave_requests(event_id,teacher_id,status,exam_date,created_at desc) where deleted_at is null;

-- All existing maintenance mutations acquire the event row lock. This guard also
-- covers admin edits back to PENDING, without rejecting unchanged legacy duplicates.
create or replace function public.ejadwal_exam_single_pending_guard_v1() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 if new.deleted_at is not null or new.status<>'PENDING' then return new; end if;
 if tg_op='UPDATE' then
  if old.status='PENDING' and old.deleted_at is null and old.event_id=new.event_id and old.teacher_id=new.teacher_id then return new; end if;
 end if;
 perform 1 from public.ejadwal_exam_events where id=new.event_id for update;
 if exists(select 1 from public.ejadwal_exam_leave_requests l where l.event_id=new.event_id and l.teacher_id=new.teacher_id and l.status='PENDING' and l.deleted_at is null and l.id<>new.id) then
  raise exception 'Teacher already has a pending exam leave; resolve it first' using errcode='23505';
 end if;
 return new;
end $$;
revoke all on function public.ejadwal_exam_single_pending_guard_v1() from public,anon,authenticated;
drop trigger if exists exbeta3b_single_pending on public.ejadwal_exam_leave_requests;
create trigger exbeta3b_single_pending before insert or update of status,teacher_id,event_id,deleted_at on public.ejadwal_exam_leave_requests for each row execute function public.ejadwal_exam_single_pending_guard_v1();

create or replace function public.ejadwal_exam_leave_submit_core_v1(p_event_id uuid,p_teacher_id uuid,p_date date,p_sessions text[],p_category text,p_reason text,p_direct boolean) returns uuid
language plpgsql security definer set search_path='' as $$
declare rid uuid; e public.ejadwal_exam_events%rowtype;
begin
 if p_direct is distinct from false and (auth.uid() is null or not coalesce(public.current_user_is_staff(),false)) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
 select * into e from public.ejadwal_exam_events where id=p_event_id for update;
 if not found or e.deleted_at is not null or e.status<>'PUBLISHED' then raise exception 'Exam not published' using errcode='22023'; end if;
 if p_date is null or p_date not between e.date_start and e.date_end or p_date<(now() at time zone 'Asia/Jakarta')::date or p_sessions is null or cardinality(p_sessions) not between 1 and 100 or array_position(p_sessions,null) is not null or cardinality(p_sessions)<>(select count(distinct x) from unnest(p_sessions) x) or p_category is null or p_category not in ('PERSONAL','SCHOOL_DUTY') or p_reason is null or char_length(btrim(p_reason)) not between 1 and 1000 then raise exception 'Invalid exam leave request' using errcode='22023'; end if;
 if not exists(select 1 from public.teachers where id=p_teacher_id and is_active) then raise exception 'Invalid active teacher' using errcode='22023'; end if;
 if exists(select 1 from unnest(p_sessions) x where not exists(select 1 from public.ejadwal_exam_sessions s where s.event_id=p_event_id and s.exam_date=p_date and s.session_code=x and s.deleted_at is null)) then raise exception 'Unknown exam session' using errcode='22023'; end if;
 select l.id into rid from public.ejadwal_exam_leave_requests l where l.event_id=p_event_id and l.teacher_id=p_teacher_id and l.deleted_at is null and l.status='PENDING' order by l.created_at desc,l.id limit 1;
 if found then
  if p_direct then raise exception 'Teacher already has a pending exam leave; resolve it first' using errcode='23505'; end if;
  return rid;
 end if;
 -- Public approval closes the selected date. Staff can add non-overlapping sessions.
 if not p_direct then
  select l.id into rid from public.ejadwal_exam_leave_requests l where l.event_id=p_event_id and l.teacher_id=p_teacher_id and l.exam_date=p_date and l.deleted_at is null and l.status='APPROVED' order by l.created_at desc,l.id limit 1;
  if found then return rid; end if;
 end if;
 if exists(select 1 from public.ejadwal_exam_leave_requests l where l.event_id=p_event_id and l.teacher_id=p_teacher_id and l.exam_date=p_date and l.deleted_at is null and l.status in ('PENDING','APPROVED') and public.ejadwal_exam_codes_overlap_v1(p_event_id,p_date,l.session_codes,p_sessions)) then raise exception 'Overlapping pending or approved exam leave' using errcode='22023'; end if;
 insert into public.ejadwal_exam_leave_requests(event_id,teacher_id,exam_date,session_codes,category,reason) values(p_event_id,p_teacher_id,p_date,p_sessions,p_category,btrim(p_reason)) returning id into rid;
 update public.ejadwal_exam_events set updated_at=greatest(clock_timestamp(),e.updated_at+interval '1 microsecond') where id=e.id;
 return rid;
end $$;
revoke all on function public.ejadwal_exam_leave_submit_core_v1(uuid,uuid,date,text[],text,text,boolean) from public,anon,authenticated;

-- Old direct submit becomes staff-only; anonymous clients use the new workflow.
create or replace function public.ejadwal_submit_exam_leave_v1(p_event_id uuid,p_teacher_id uuid,p_date date,p_sessions text[],p_category text,p_reason text) returns uuid
language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
 return public.ejadwal_exam_leave_submit_core_v1(p_event_id,p_teacher_id,p_date,p_sessions,p_category,p_reason,true);
end $$;
revoke all on function public.ejadwal_submit_exam_leave_v1(uuid,uuid,date,text[],text,text) from public,anon,authenticated;
grant execute on function public.ejadwal_submit_exam_leave_v1(uuid,uuid,date,text[],text,text) to authenticated;

-- Only decision/date are public. Never include private reason, note, phone or ID.
create or replace function public.ejadwal_exam_public_leave_status_v1(p_event_id uuid,p_teacher_id uuid,p_date date) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare l record; rejected boolean; day_start timestamptz := date_trunc('day',now() at time zone 'Asia/Jakarta') at time zone 'Asia/Jakarta';
begin
 if not exists(select 1 from public.ejadwal_exam_events e where e.id=p_event_id and e.deleted_at is null and e.status='PUBLISHED' and p_date between e.date_start and e.date_end) then raise exception 'Exam not published' using errcode='22023'; end if;
 if not exists(select 1 from public.teachers t where t.id=p_teacher_id and t.is_active) then raise exception 'Invalid active teacher' using errcode='22023'; end if;
 select exists(select 1 from public.ejadwal_exam_leave_requests r where r.event_id=p_event_id and r.teacher_id=p_teacher_id and r.deleted_at is null and r.status='REJECTED' and r.decided_at>=day_start and not exists(select 1 from public.ejadwal_exam_leave_requests a where a.event_id=r.event_id and a.teacher_id=r.teacher_id and a.deleted_at is null and a.status='APPROVED' and a.decided_at>=r.decided_at)) into rejected;
 select q.status,q.exam_date into l from public.ejadwal_exam_leave_requests q where q.event_id=p_event_id and q.teacher_id=p_teacher_id and q.deleted_at is null and (q.status='PENDING' or (q.status='APPROVED' and q.exam_date=p_date)) order by case when q.status='PENDING' then 0 else 1 end,q.created_at desc,q.id limit 1;
 if found then return jsonb_build_object('status',l.status,'date',l.exam_date,'previousRejected',rejected); end if;
 return jsonb_build_object('status',case when rejected then 'REJECTED' else 'NEW' end,'date',p_date,'previousRejected',rejected);
end $$;
revoke all on function public.ejadwal_exam_public_leave_status_v1(uuid,uuid,date) from public,anon,authenticated;
grant execute on function public.ejadwal_exam_public_leave_status_v1(uuid,uuid,date) to anon,authenticated;

create or replace function public.ejadwal_submit_exam_leave_wa_v1(p_event_id uuid,p_teacher_id uuid,p_date date,p_sessions text[],p_category text,p_reason text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare rid uuid; reused boolean;
begin
 perform 1 from public.ejadwal_exam_events where id=p_event_id for update;
 select exists(select 1 from public.ejadwal_exam_leave_requests l where l.event_id=p_event_id and l.teacher_id=p_teacher_id and l.deleted_at is null and (l.status='PENDING' or (l.status='APPROVED' and l.exam_date=p_date))) into reused;
 rid:=public.ejadwal_exam_leave_submit_core_v1(p_event_id,p_teacher_id,p_date,p_sessions,p_category,p_reason,false);
 return public.ejadwal_exam_public_leave_status_v1(p_event_id,p_teacher_id,p_date)||jsonb_build_object('reused',reused);
end $$;
revoke all on function public.ejadwal_submit_exam_leave_wa_v1(uuid,uuid,date,text[],text,text) from public,anon,authenticated;
grant execute on function public.ejadwal_submit_exam_leave_wa_v1(uuid,uuid,date,text[],text,text) to anon,authenticated;
commit;
