-- EX06: only designated exam reads for committee, no staff elevation.
begin;
alter table public.user_roles drop constraint user_roles_role_check;
alter table public.user_roles add constraint user_roles_role_check check(role in ('TEACHER','WAKASEK','ADMIN','EXAM_COMMITTEE'));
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
 select jsonb_build_object('updated_at',e.updated_at,'sessions',(select coalesce(jsonb_agg(to_jsonb(j) order by j.start_time),'[]'::jsonb) from sessions j),'teachers',(select coalesce(jsonb_agg(to_jsonb(t) order by t.full_name,t.id),'[]'::jsonb) from teachers t),'slots',(select coalesce(jsonb_agg(jsonb_build_object('session_code',s.session_code,'room_code',s.room_code,'original_id',s.teacher_id,'original_name',o.full_name,'effective_id',s.effective_teacher_id,'effective_name',t.full_name,'is_badal',s.is_badal,'waiting',s.effective_teacher_id is null or s.leave_approved,'note',b.note) order by s.start_time,s.room_code),'[]'::jsonb) from effective s left join public.teachers o on o.id=s.teacher_id left join public.teachers t on t.id=s.effective_teacher_id left join public.ejadwal_exam_badal b on (b.event_id,b.exam_date,b.session_code,b.room_code)=(s.event_id,s.exam_date,s.session_code,s.room_code) and b.deleted_at is null where s.exam_date=p_date)));
end $$;
create or replace function public.ejadwal_exam_analytics_v1(p_event_id uuid,p_date date default null) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare e public.ejadwal_exam_events%rowtype;
begin
 if auth.uid() is null or not (coalesce(public.current_user_is_staff(),false) or coalesce(public.current_user_has_role('EXAM_COMMITTEE'),false)) then raise exception 'Exam read access required' using errcode='42501'; end if;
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
 if auth.uid() is null or not (coalesce(public.current_user_is_staff(),false) or coalesce(public.current_user_has_role('EXAM_COMMITTEE'),false)) then raise exception 'Exam read access required' using errcode='42501'; end if;
 if not exists(select 1 from public.ejadwal_exam_events e where e.id=p_event_id and e.deleted_at is null and e.status in ('PUBLISHED','FINALIZED') and p_date between e.date_start and e.date_end) then raise exception 'Invalid exam date'; end if;
 return jsonb_build_object('event_id',p_event_id,'date',p_date,'updated_at',(select updated_at from public.ejadwal_exam_events where id=p_event_id),
 'leaves',(select coalesce(jsonb_agg(jsonb_build_object('id',l.id,'record',jsonb_build_object('id',l.id,'teacher_id',l.teacher_id,'teacher_name',t.full_name,'exam_date',l.exam_date,'session_codes',l.session_codes,'category',l.category,'reason',l.reason,'status',l.status,'created_at',l.created_at,'updated_at',l.updated_at,'decided_at',l.decided_at,'decision_note',l.decision_note,'duties','[]'::jsonb),'name',t.full_name,'phone',t.whatsapp_e164,'sessions',l.session_codes,'status',l.status,'reason',l.reason,'deleted',l.deleted_at is not null) order by l.created_at desc,l.id),'[]'::jsonb) from public.ejadwal_exam_leave_requests l join public.teachers t on t.id=l.teacher_id where l.event_id=p_event_id and l.exam_date=p_date),
 'badal',(select coalesce(jsonb_agg(jsonb_build_object('session',b.session_code,'room',b.room_code,'original',o.full_name,'substitute',t.full_name,'gender',coalesce(t.gender::text,'UNKNOWN'),'subjects',(select coalesce(jsonb_agg(jsonb_build_object('class_name',c.display_name,'subject',p.subject) order by c.display_name,p.class_id),'[]'::jsonb) from public.ejadwal_exam_slot_subjects p join public.classes c on c.id=p.class_id where (p.event_id,p.exam_date,p.session_code,p.room_code)=(b.event_id,b.exam_date,b.session_code,b.room_code)),'phone',t.whatsapp_e164,'original_phone',o.whatsapp_e164,'note',b.note,'deleted',b.deleted_at is not null,'waiting',coalesce(s.leave_approved,true)) order by b.session_code,b.room_code),'[]'::jsonb) from public.ejadwal_exam_badal b join public.teachers t on t.id=b.substitute_id join public.ejadwal_exam_effective_v1 s using(event_id,exam_date,session_code,room_code) left join public.teachers o on o.id=s.teacher_id where b.event_id=p_event_id and b.exam_date=p_date));
end $$;
create or replace function public.ejadwal_submit_exam_leave_v1(p_event_id uuid,p_teacher_id uuid,p_date date,p_sessions text[],p_category text,p_reason text) returns uuid
language plpgsql security definer set search_path='' as $$
declare rid uuid;
begin
 if coalesce(public.current_user_has_role('EXAM_COMMITTEE'),false) and not coalesce(public.current_user_is_staff(),false) then raise exception 'Committee account is read-only' using errcode='42501'; end if;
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
create function public.ejadwal_import_exam_dates_v1(p_event_id uuid,p_expected_updated_at timestamptz,p_payload jsonb,p_confirm_overwrite boolean,p_reviewed boolean)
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
  -- Leave attaches to session identity, not clock time. Keep active referenced sessions.
  if exists(select 1 from public.ejadwal_exam_leave_requests l cross join lateral unnest(l.session_codes) as codes(code)
     where l.event_id=e.id and l.exam_date=any(target_dates) and l.deleted_at is null and l.status in ('PENDING','APPROVED')
     and not exists(select 1 from jsonb_to_recordset(p_payload->'sessions') r(exam_date date,session_code text) where r.exam_date=l.exam_date and r.session_code=codes.code)) then
    raise exception 'Import removes a session with active leave; correct the session manually'; end if;
  -- Keep the original identity and subjects of slots with any Badal history, including archived Badal.
  if exists(select 1 from public.ejadwal_exam_badal b join public.ejadwal_exam_slots s using(event_id,exam_date,session_code,room_code)
    where b.event_id=e.id and b.exam_date=any(target_dates) and (
      (s.deleted_at is null and not exists(select 1 from jsonb_to_recordset(p_payload->'slots') r(exam_date date,session_code text,room_code text,teacher_id uuid) where (r.exam_date,r.session_code,r.room_code)=(s.exam_date,s.session_code,s.room_code) and r.teacher_id is not distinct from s.teacher_id))
      or (s.deleted_at is not null and exists(select 1 from jsonb_to_recordset(p_payload->'slots') r(exam_date date,session_code text,room_code text) where (r.exam_date,r.session_code,r.room_code)=(s.exam_date,s.session_code,s.room_code)))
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
  insert into public.ejadwal_exam_slots(event_id,exam_date,session_code,room_code,teacher_id)
  select p_event_id,r.exam_date,r.session_code,r.room_code,r.teacher_id from jsonb_to_recordset(p_payload->'slots') as r(exam_date date,session_code text,room_code text,teacher_id uuid)
  on conflict(event_id,exam_date,session_code,room_code) do update set teacher_id=excluded.teacher_id,deleted_at=null;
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

create or replace function public.ejadwal_exam_draft_summary_v1(p_event_id uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
  if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
  select jsonb_build_object('event_id',e.id,'status',e.status,'updated_at',e.updated_at,
    'import_dates',(select coalesce(jsonb_agg(d order by d),'[]'::jsonb) from (select distinct exam_date d from public.ejadwal_exam_sessions where event_id=e.id) x),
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

revoke all on function public.ejadwal_import_exam_dates_v1(uuid,timestamptz,jsonb,boolean,boolean) from public,anon,authenticated;
grant execute on function public.ejadwal_import_exam_dates_v1(uuid,timestamptz,jsonb,boolean,boolean) to authenticated;
commit;
