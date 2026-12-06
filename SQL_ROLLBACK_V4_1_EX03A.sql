begin;
do $$ begin if exists(select 1 from public.ejadwal_exam_leave_requests) then raise exception 'Rollback refused: exam leave data exists'; end if; end $$;
create or replace function public.ejadwal_public_exam_directory_v1(p_event_id uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if not exists(select 1 from public.ejadwal_exam_events where id=p_event_id and status in ('PUBLISHED','FINALIZED')) then raise exception 'Exam not published' using errcode='22023'; end if;
 return jsonb_build_object(
 'teachers',(select coalesce(jsonb_agg(jsonb_build_object('id',t.id,'name',t.full_name) order by t.full_name,t.id),'[]'::jsonb) from public.teachers t where t.is_active or exists(select 1 from public.ejadwal_exam_slots s where s.event_id=p_event_id and s.teacher_id=t.id)),
 'classes',(select coalesce(jsonb_agg(jsonb_build_object('id',c.id,'name',c.display_name) order by c.display_name,c.id),'[]'::jsonb) from public.classes c where exists(select 1 from public.ejadwal_exam_room_classes r where r.event_id=p_event_id and r.class_id=c.id)),
 'rooms',(select coalesce(jsonb_agg(room_code order by room_code),'[]'::jsonb) from public.ejadwal_exam_rooms where event_id=p_event_id),
 'dates',(select coalesce(jsonb_agg(exam_date order by exam_date),'[]'::jsonb) from (select distinct exam_date from public.ejadwal_exam_sessions where event_id=p_event_id) d));
end $$;
revoke all on function public.ejadwal_public_exam_directory_v1(uuid) from public,anon,authenticated;
grant execute on function public.ejadwal_public_exam_directory_v1(uuid) to anon,authenticated;
-- A day is mandatory for unfiltered reads. Period-wide views require a specific teacher/class/room.
create or replace function public.ejadwal_public_exam_schedule_v1(p_event_id uuid,p_date date,p_teacher uuid,p_class uuid,p_room text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
 if not exists(select 1 from public.ejadwal_exam_events where id=p_event_id and status in ('PUBLISHED','FINALIZED')) then raise exception 'Exam not published' using errcode='22023'; end if;
 if p_date is null and p_teacher is null and p_class is null and p_room is null then raise exception 'A date or specific schedule filter is required' using errcode='22023'; end if;
 select coalesce(jsonb_agg(jsonb_build_object('exam_date',s.exam_date,'session_code',s.session_code,'start_time',j.start_time,'end_time',j.end_time,'room_code',s.room_code,'teacher_id',s.teacher_id,'teacher_name',t.full_name,
 'subjects',(select coalesce(jsonb_agg(jsonb_build_object('class_id',p.class_id,'class_name',c.display_name,'subject',p.subject) order by c.display_name,p.class_id),'[]'::jsonb) from public.ejadwal_exam_slot_subjects p join public.classes c on c.id=p.class_id where (p.event_id,p.exam_date,p.session_code,p.room_code)=(s.event_id,s.exam_date,s.session_code,s.room_code))) order by s.exam_date,j.start_time,s.room_code),'[]'::jsonb) into result
 from public.ejadwal_exam_slots s join public.ejadwal_exam_sessions j on (j.event_id,j.exam_date,j.session_code)=(s.event_id,s.exam_date,s.session_code) left join public.teachers t on t.id=s.teacher_id
 where s.event_id=p_event_id and (p_date is null or s.exam_date=p_date) and (p_teacher is null or s.teacher_id=p_teacher) and (p_room is null or s.room_code=p_room) and (p_class is null or exists(select 1 from public.ejadwal_exam_slot_subjects p where (p.event_id,p.exam_date,p.session_code,p.room_code)=(s.event_id,s.exam_date,s.session_code,s.room_code) and p.class_id=p_class));
 return result;
end $$;
revoke all on function public.ejadwal_public_exam_schedule_v1(uuid,date,uuid,uuid,text) from public,anon,authenticated;
grant execute on function public.ejadwal_public_exam_schedule_v1(uuid,date,uuid,uuid,text) to anon,authenticated;
drop function public.ejadwal_decide_exam_leave_v1(uuid,text,text);
drop function public.ejadwal_list_exam_leave_v1(uuid,integer);
drop function public.ejadwal_submit_exam_leave_v1(uuid,uuid,date,text[],text,text);
drop table public.ejadwal_exam_leave_requests;
commit;
