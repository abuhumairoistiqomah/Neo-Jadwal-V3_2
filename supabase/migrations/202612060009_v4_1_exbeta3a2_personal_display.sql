-- EX-BETA.3A.2: additive read metadata; includes prior room group parameter hotfix.
begin;
create or replace function public.ejadwal_exam_room_group_v1(ev uuid,dt date,code text,room text) returns text
language sql stable set search_path='' as $$
 select case when count(*)>0 and count(*)=count(g) and count(distinct g)=1 then min(g) end from (
 select public.ejadwal_exam_class_suffix_v1(c.gender,c.display_name,c.code) g from public.ejadwal_exam_slot_subjects p join public.classes c on c.id=p.class_id where (p.event_id,p.exam_date,p.session_code,p.room_code)=($1,$2,$3,$4)) q
$$;

create or replace function public.ejadwal_public_exam_directory_v1(p_event_id uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if not exists(select 1 from public.ejadwal_exam_events where id=p_event_id and deleted_at is null and status in ('PUBLISHED','FINALIZED')) then raise exception 'Exam not published' using errcode='22023'; end if;
 return jsonb_build_object(
 'teachers',(select coalesce(jsonb_agg(jsonb_build_object('id',t.id,'name',t.full_name,'gender',coalesce(t.gender::text,'UNKNOWN')) order by t.full_name,t.id),'[]'::jsonb) from public.teachers t where t.is_active or exists(select 1 from public.ejadwal_exam_slots s where s.event_id=p_event_id and s.teacher_id=t.id and s.deleted_at is null) or exists(select 1 from public.ejadwal_exam_badal b where b.event_id=p_event_id and b.substitute_id=t.id and b.deleted_at is null)),
 'classes',(select coalesce(jsonb_agg(jsonb_build_object('id',c.id,'name',c.display_name) order by c.display_name,c.id),'[]'::jsonb) from public.classes c where exists(select 1 from public.ejadwal_exam_room_classes r where r.event_id=p_event_id and r.class_id=c.id)),
 'rooms',(select coalesce(jsonb_agg(room_code order by room_code),'[]'::jsonb) from public.ejadwal_exam_rooms where event_id=p_event_id),
 'sessions',(select coalesce(jsonb_agg(jsonb_build_object('exam_date',exam_date,'session_code',session_code,'start_time',start_time,'end_time',end_time,'group_times',group_times) order by exam_date,start_time),'[]'::jsonb) from public.ejadwal_exam_timing_calendar_v1 where event_id=p_event_id),
 'scheduled_dates',(select coalesce(jsonb_agg(d.exam_date order by d.exam_date),'[]'::jsonb) from (select s.exam_date from public.ejadwal_exam_slots s where s.event_id=p_event_id and s.deleted_at is null union select c.exam_date from public.ejadwal_exam_controlling c where c.event_id=p_event_id and c.deleted_at is null) d),
 'dates',(select coalesce(jsonb_agg(exam_date order by exam_date),'[]'::jsonb) from (select distinct exam_date from public.ejadwal_exam_sessions where event_id=p_event_id and deleted_at is null) d));
end $$;


commit;
