-- EX04B, after EX04A. No table writes.
begin;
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
 teachers as (select t.id,t.full_name,t.gender,coalesce(l.total,0) total,coalesce(l.daily,0) daily,coalesce(l.badal,0) badal,coalesce(l.minutes,0) minutes, (select coalesce(jsonb_object_agg(j.session_code,case when public.ejadwal_exam_regular_full_day_v1(t.id,p_date) or exists(select 1 from public.ejadwal_exam_leave_requests q where q.event_id=e.id and q.exam_date=p_date and q.teacher_id=t.id and q.deleted_at is null and q.status in ('PENDING','APPROVED') and j.session_code=any(q.session_codes)) then 'LEAVE' when exists(select 1 from effective s where s.exam_date=p_date and s.session_code=j.session_code and s.effective_teacher_id=t.id) then 'BUSY' else 'FREE' end),'{}'::jsonb) from sessions j) states,
 (select coalesce(jsonb_object_agg(j.session_code,to_jsonb(array_remove(array[
 case when exists(select 1 from public.schedule_master m join public.schedule_master_teachers mt on mt.schedule_id=m.id where mt.teacher_id=t.id and m.is_active and m.deleted_at is null and m.day_of_week=extract(isodow from p_date) and m.start_time<j.end_time and j.start_time<m.end_time) then 'Indikasi bentrok jadwal master KBM' end,
 case when exists(select 1 from public.leave_requests l join public.leave_request_periods lp on lp.leave_request_id=l.id where l.teacher_id=t.id and l.deleted_at is null and l.status in ('PENDING','APPROVED') and l.request_type<>'FULL_DAY' and lp.schedule_date=p_date) then 'Izin sebagian JP pada tanggal ini' end,
 case when exists(select 1 from public.substitute_constraints sc where sc.teacher_id=t.id and sc.is_active and sc.deleted_at is null and ((sc.constraint_type='DATE' and sc.specific_date=p_date) or (sc.constraint_type='WEEKLY' and (sc.day_of_week is null or sc.day_of_week=extract(isodow from p_date)) and (sc.valid_from is null or sc.valid_from<=p_date) and (sc.valid_until is null or p_date<=sc.valid_until)))) then 'Restriksi reguler pada tanggal ini' end
 ]::text[],null))),'{}'::jsonb) from sessions j) review_flags from public.teachers t left join load l on l.effective_teacher_id=t.id where t.is_active)
 select jsonb_build_object('updated_at',e.updated_at,'sessions',(select coalesce(jsonb_agg(to_jsonb(j) order by j.start_time),'[]'::jsonb) from sessions j),'teachers',(select coalesce(jsonb_agg(to_jsonb(t) order by t.full_name,t.id),'[]'::jsonb) from teachers t),'slots',(select coalesce(jsonb_agg(jsonb_build_object('session_code',s.session_code,'room_code',s.room_code,'original_id',s.teacher_id,'original_name',o.full_name,'effective_id',s.effective_teacher_id,'effective_name',t.full_name,'is_badal',s.is_badal,'waiting',s.effective_teacher_id is null or s.leave_approved,'note',b.note) order by s.start_time,s.room_code),'[]'::jsonb) from effective s left join public.teachers o on o.id=s.teacher_id left join public.teachers t on t.id=s.effective_teacher_id left join public.ejadwal_exam_badal b on (b.event_id,b.exam_date,b.session_code,b.room_code)=(s.event_id,s.exam_date,s.session_code,s.room_code) and b.deleted_at is null where s.exam_date=p_date)));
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
 'subjects',(select coalesce(jsonb_agg(jsonb_build_object('class_id',p.class_id,'class_name',c.display_name,'subject',p.subject) order by c.display_name,p.class_id),'[]'::jsonb) from public.ejadwal_exam_slot_subjects p join public.classes c on c.id=p.class_id where (p.event_id,p.exam_date,p.session_code,p.room_code)=(s.event_id,s.exam_date,s.session_code,s.room_code))) order by s.exam_date,j.start_time,s.room_code),'[]'::jsonb) into result
 from public.ejadwal_exam_effective_v1 s join public.ejadwal_exam_sessions j on (j.event_id,j.exam_date,j.session_code)=(s.event_id,s.exam_date,s.session_code) left join public.teachers t on t.id=s.effective_teacher_id left join public.teachers o on o.id=s.teacher_id
 where s.event_id=p_event_id and s.deleted_at is null and j.deleted_at is null and (p_date is null or s.exam_date=p_date) and (p_teacher is null or s.teacher_id=p_teacher or s.effective_teacher_id=p_teacher) and (p_room is null or s.room_code=p_room) and (p_class is null or exists(select 1 from public.ejadwal_exam_slot_subjects p where (p.event_id,p.exam_date,p.session_code,p.room_code)=(s.event_id,s.exam_date,s.session_code,s.room_code) and p.class_id=p_class));
 return result;
end $$;
create function public.ejadwal_exam_log_day_v1(p_event_id uuid,p_date date) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
 if not exists(select 1 from public.ejadwal_exam_events e where e.id=p_event_id and e.deleted_at is null and e.status in ('PUBLISHED','FINALIZED') and p_date between e.date_start and e.date_end) then raise exception 'Invalid exam date'; end if;
 return jsonb_build_object(
 'leaves',(select coalesce(jsonb_agg(jsonb_build_object('id',l.id,'name',t.full_name,'phone',t.whatsapp_e164,'sessions',l.session_codes,'status',l.status,'reason',l.reason,'deleted',l.deleted_at is not null) order by l.created_at desc,l.id),'[]'::jsonb) from public.ejadwal_exam_leave_requests l join public.teachers t on t.id=l.teacher_id where l.event_id=p_event_id and l.exam_date=p_date),
 'badal',(select coalesce(jsonb_agg(jsonb_build_object('session',b.session_code,'room',b.room_code,'original',o.full_name,'substitute',t.full_name,'phone',t.whatsapp_e164,'original_phone',o.whatsapp_e164,'note',b.note,'deleted',b.deleted_at is not null,'waiting',coalesce(s.leave_approved,true)) order by b.session_code,b.room_code),'[]'::jsonb) from public.ejadwal_exam_badal b join public.teachers t on t.id=b.substitute_id join public.ejadwal_exam_effective_v1 s using(event_id,exam_date,session_code,room_code) left join public.teachers o on o.id=s.teacher_id where b.event_id=p_event_id and b.exam_date=p_date));
end $$;
revoke all on function public.ejadwal_exam_log_day_v1(uuid,date) from public,anon,authenticated;
grant execute on function public.ejadwal_exam_log_day_v1(uuid,date) to authenticated;
commit;
