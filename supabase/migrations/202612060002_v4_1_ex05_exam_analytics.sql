-- EX05, requires EX04B. Read projections only.
begin;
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
 return result;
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
revoke all on function public.ejadwal_exam_log_day_v1(uuid,date) from public,anon,authenticated;
grant execute on function public.ejadwal_exam_log_day_v1(uuid,date) to authenticated;
create function public.ejadwal_exam_analytics_v1(p_event_id uuid,p_date date default null) returns jsonb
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
 roster as (select t.id,t.full_name name,coalesce(t.gender::text,'UNKNOWN') gender,t.is_active active,coalesce(o.original,0) original,coalesce(o.replaced,0) replaced,coalesce(f.regular,0) regular,coalesce(f.badal,0) badal,coalesce(f.effective,0) effective,coalesce(f.minutes,0) minutes,coalesce(f.waiting,0) waiting from public.teachers t left join original o on o.teacher_id=t.id left join effective f on f.effective_teacher_id=t.id where t.is_active or o.teacher_id is not null or f.effective_teacher_id is not null)
 select jsonb_build_object('event_id',e.id,'date',p_date,'dates',(select coalesce(jsonb_agg(d.exam_date order by d.exam_date),'[]'::jsonb) from (select distinct exam_date from public.ejadwal_exam_sessions where event_id=e.id and deleted_at is null) d),
 'slots',(select count(*) from slots),'assigned',(select count(*) from slots where effective_teacher_id is not null and not leave_approved),'waiting',(select count(*) from slots where effective_teacher_id is null or leave_approved),'teachers',(select coalesce(jsonb_agg(to_jsonb(r) order by r.name,r.id),'[]'::jsonb) from roster r)));
end $$;
revoke all on function public.ejadwal_exam_analytics_v1(uuid,date) from public,anon,authenticated;
grant execute on function public.ejadwal_exam_analytics_v1(uuid,date) to authenticated;
commit;
