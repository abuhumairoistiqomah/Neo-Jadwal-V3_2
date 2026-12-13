-- STAGING ONLY, run as postgres. All synthetic fixture writes rolled back.
-- Tests actual private views and public schedule RPC. Does not impersonate staff or call the staff-only write RPC.
begin;
do $$
declare ev uuid:=gen_random_uuid(); actor uuid:=gen_random_uuid(); dt date:='2099-12-07'; ci uuid; ca uuid; ids uuid[]; lid uuid; snapshot jsonb; x jsonb; rejected boolean:=false;
begin
 select id into ci from public.classes where is_active and public.ejadwal_exam_class_suffix_v1(gender,display_name,code)='I' limit 1;
 select id into ca from public.classes where is_active and public.ejadwal_exam_class_suffix_v1(gender,display_name,code)='A' limit 1;
 select array_agg(id) into ids from (select id from public.teachers where is_active order by id limit 3) q;
 if ci is null or ca is null or coalesce(cardinality(ids),0)<3 then raise exception 'Fixture requires active I/A classes and three teachers'; end if;
 insert into public.ejadwal_exam_events(id,title,date_start,date_end,status,created_by,updated_by) values(ev,'ROLLBACK ONLY timing overlay smoke',dt,dt,'PUBLISHED',actor,actor);
 insert into public.ejadwal_exam_sessions(event_id,exam_date,session_code,start_time,end_time) values(ev,dt,'S1','08:00','10:00'),(ev,dt,'S2','10:30','11:50');
 insert into public.ejadwal_exam_rooms(event_id,room_code) values(ev,'ROOM 1'),(ev,'ROOM 2');
 insert into public.ejadwal_exam_room_classes(event_id,room_code,class_id) values(ev,'ROOM 1',ci),(ev,'ROOM 2',ca);
 insert into public.ejadwal_exam_slots(event_id,exam_date,session_code,room_code,teacher_id) values(ev,dt,'S1','ROOM 1',ids[1]),(ev,dt,'S1','ROOM 2',ids[2]),(ev,dt,'S2','ROOM 2',ids[3]);
 insert into public.ejadwal_exam_slot_subjects(event_id,exam_date,session_code,room_code,class_id,subject) values(ev,dt,'S1','ROOM 1',ci,'MATH'),(ev,dt,'S1','ROOM 2',ca,'MATH'),(ev,dt,'S2','ROOM 2',ca,'SKI');
 insert into public.ejadwal_exam_leave_requests(event_id,exam_date,teacher_id,session_codes,category,reason,status) values(ev,dt,ids[1],array['S1'],'PERSONAL','Fixture','APPROVED') returning id into lid;
 insert into public.ejadwal_exam_badal(event_id,exam_date,session_code,room_code,substitute_id,note,updated_by) values(ev,dt,'S1','ROOM 1',ids[3],'Fixture',actor);
 select jsonb_build_object('leave',(select to_jsonb(l) from public.ejadwal_exam_leave_requests l where id=lid),'badal',(select to_jsonb(b) from public.ejadwal_exam_badal b where event_id=ev),'slots',(select jsonb_agg(to_jsonb(s) order by session_code,room_code,supervisor_no) from public.ejadwal_exam_slots s where event_id=ev)) into snapshot;
 insert into public.ejadwal_exam_session_timing(event_id,exam_date,session_code,i_start,i_end,a_start,a_end) values(ev,dt,'S1','08:00','10:30','08:00','10:00');
 perform public.ejadwal_exam_assert_split_v1(ev,array[dt]);
 if not exists(select 1 from public.ejadwal_exam_timed_slots_v1 where event_id=ev and session_code='S1' and timing_code='S1I' and room_code='ROOM 1' and effective_teacher_id=ids[3] and is_badal and end_time='10:30' and extract(epoch from (end_time-start_time))/60=150) then raise exception 'Badal clock/identity incorrect'; end if;
 if not exists(select 1 from public.ejadwal_exam_timed_slots_v1 where event_id=ev and session_code='S1' and timing_code='S1A' and room_code='ROOM 2' and extract(epoch from (end_time-start_time))/60=120) then raise exception 'Akhwat clock incorrect'; end if;
 if not public.ejadwal_exam_codes_overlap_v1(ev,dt,array['S1'],array['S1A']) or public.ejadwal_exam_codes_overlap_v1(ev,dt,array['S1I'],array['S2']) then raise exception 'Leave or adjacent interval incorrect'; end if;
 x:=public.ejadwal_public_exam_schedule_v1(ev,dt,null,null,null);
 if jsonb_array_length(x)<>3 or not exists(select 1 from jsonb_array_elements(x) a where a->>'session_code'='S1' and a->>'timing_code'='S1I' and a->>'end_time'='10:30:00' and (a->>'is_badal')::boolean) then raise exception 'Public effective schedule mismatch'; end if;
 -- Early Akhwat S2 overlaps the Ikhwan S1 Badal for the same teacher. Roll back this attempted clock change.
 begin
  insert into public.ejadwal_exam_session_timing(event_id,exam_date,session_code,i_start,i_end,a_start,a_end) values(ev,dt,'S2','10:30','11:50','10:15','11:35');
  perform public.ejadwal_exam_assert_split_v1(ev,array[dt]);
 exception when others then
  if sqlerrm not like 'Teacher double-booked across split sessions%' then raise; end if;
  rejected:=true;
 end;
 if not rejected then raise exception 'Conflicting cross-group effective teacher was accepted'; end if;
 if snapshot is distinct from jsonb_build_object('leave',(select to_jsonb(l) from public.ejadwal_exam_leave_requests l where id=lid),'badal',(select to_jsonb(b) from public.ejadwal_exam_badal b where event_id=ev),'slots',(select jsonb_agg(to_jsonb(s) order by session_code,room_code,supervisor_no) from public.ejadwal_exam_slots s where event_id=ev)) then raise exception 'Existing rows changed'; end if;
 if exists(select 1 from public.ejadwal_exam_sessions where event_id=ev and session_code ~ '[IA]$') then raise exception 'Physical split keys created'; end if;
end $$;
set constraints all immediate;
select 'PASS — timing overlay fixture, effective clocks, Badal history, conflict rollback' as result;
rollback;
