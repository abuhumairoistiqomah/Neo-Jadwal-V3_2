-- Rollback only access/implementation. Does not reverse successful imports.
begin;
do $$begin if exists(select 1 from public.user_roles where role='EXAM_COMMITTEE') then raise exception 'Rollback refused: remove committee role assignments first'; end if; end$$;
drop function public.ejadwal_import_exam_dates_v1(uuid,timestamptz,jsonb,boolean,boolean);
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
create or replace function public.ejadwal_exam_log_day_v1(p_event_id uuid,p_date date) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
 if not exists(select 1 from public.ejadwal_exam_events e where e.id=p_event_id and e.deleted_at is null and e.status in ('PUBLISHED','FINALIZED') and p_date between e.date_start and e.date_end) then raise exception 'Invalid exam date'; end if;
 return jsonb_build_object('event_id',p_event_id,'date',p_date,'updated_at',(select updated_at from public.ejadwal_exam_events where id=p_event_id),
 'leaves',(select coalesce(jsonb_agg(jsonb_build_object('id',l.id,'record',jsonb_build_object('id',l.id,'teacher_id',l.teacher_id,'teacher_name',t.full_name,'exam_date',l.exam_date,'session_codes',l.session_codes,'category',l.category,'reason',l.reason,'status',l.status,'created_at',l.created_at,'updated_at',l.updated_at,'decided_at',l.decided_at,'decision_note',l.decision_note,'duties','[]'::jsonb),'name',t.full_name,'phone',t.whatsapp_e164,'sessions',l.session_codes,'status',l.status,'reason',l.reason,'deleted',l.deleted_at is not null) order by l.created_at desc,l.id),'[]'::jsonb) from public.ejadwal_exam_leave_requests l join public.teachers t on t.id=l.teacher_id where l.event_id=p_event_id and l.exam_date=p_date),
 'badal',(select coalesce(jsonb_agg(jsonb_build_object('session',b.session_code,'room',b.room_code,'original',o.full_name,'substitute',t.full_name,'gender',coalesce(t.gender::text,'UNKNOWN'),'subjects',(select coalesce(jsonb_agg(jsonb_build_object('class_name',c.display_name,'subject',p.subject) order by c.display_name,p.class_id),'[]'::jsonb) from public.ejadwal_exam_slot_subjects p join public.classes c on c.id=p.class_id where (p.event_id,p.exam_date,p.session_code,p.room_code)=(b.event_id,b.exam_date,b.session_code,b.room_code)),'phone',t.whatsapp_e164,'original_phone',o.whatsapp_e164,'note',b.note,'deleted',b.deleted_at is not null,'waiting',coalesce(s.leave_approved,true)) order by b.session_code,b.room_code),'[]'::jsonb) from public.ejadwal_exam_badal b join public.teachers t on t.id=b.substitute_id join public.ejadwal_exam_effective_v1 s using(event_id,exam_date,session_code,room_code) left join public.teachers o on o.id=s.teacher_id where b.event_id=p_event_id and b.exam_date=p_date));
end $$;
create or replace function public.ejadwal_submit_exam_leave_v1(p_event_id uuid,p_teacher_id uuid,p_date date,p_sessions text[],p_category text,p_reason text) returns uuid
language plpgsql security definer set search_path='' as $$
declare rid uuid;
begin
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
alter table public.user_roles drop constraint user_roles_role_check;
alter table public.user_roles add constraint user_roles_role_check check(role in ('TEACHER','WAKASEK','ADMIN'));
commit;
