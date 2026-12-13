-- EX-RC.3: staff-only draft availability; existing published Badal read unchanged.
begin;
create or replace function public.ejadwal_exam_badal_day_v1(p_event_id uuid,p_date date) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare e public.ejadwal_exam_events%rowtype;
begin
 if auth.uid() is null or not (coalesce(public.current_user_is_staff(),false) or coalesce(public.current_user_has_role('EXAM_COMMITTEE'),false)) then raise exception 'Exam read access required' using errcode='42501'; end if;
 select * into e from public.ejadwal_exam_events where id=p_event_id and deleted_at is null and (status in ('PUBLISHED','FINALIZED') or (status='DRAFT' and coalesce(public.current_user_is_staff(),false)));
 if not found or p_date is null or p_date not between e.date_start and e.date_end then raise exception 'Invalid exam date'; end if;
 return (with effective as materialized (select s.* from public.ejadwal_exam_timed_slots_v1 s where s.event_id=e.id and s.deleted_at is null),
 load as (select effective_teacher_id,count(*) filter(where session_code<>'HR' and not leave_approved) as total,count(*) filter(where exam_date=p_date and session_code<>'HR' and not leave_approved) as daily,count(*) filter(where is_badal and session_code<>'HR' and not leave_approved) as badal,coalesce(sum(extract(epoch from (end_time-start_time))/60) filter(where session_code<>'HR' and not leave_approved),0) as minutes from effective group by effective_teacher_id),
 sessions as (select session_code,start_time,end_time,group_times from public.ejadwal_exam_timing_calendar_v1 where event_id=e.id and exam_date=p_date),
 state_sessions as (select session_code,session_code base_code,start_time,end_time from sessions union all select timing_code,session_code,start_time,end_time from public.ejadwal_exam_timing_windows_v1 where event_id=e.id and exam_date=p_date and timing_code<>session_code),
 teachers as (select t.id,t.full_name,t.gender,coalesce(l.total,0) total,coalesce(l.daily,0) daily,coalesce(l.badal,0) badal,coalesce(l.minutes,0) minutes, (select coalesce(jsonb_object_agg(j.session_code,case when public.ejadwal_exam_regular_full_day_v1(t.id,p_date) or exists(select 1 from public.ejadwal_exam_leave_requests q where q.event_id=e.id and q.exam_date=p_date and q.teacher_id=t.id and q.deleted_at is null and q.status in ('PENDING','APPROVED') and public.ejadwal_exam_codes_overlap_v1(e.id,p_date,array[j.session_code],q.session_codes)) then 'LEAVE' when exists(select 1 from effective s where s.exam_date=p_date and (s.session_code=j.base_code or public.ejadwal_exam_codes_overlap_v1(e.id,p_date,array[s.timing_code],array[j.session_code])) and s.effective_teacher_id=t.id) then 'BUSY' when exists(select 1 from public.ejadwal_exam_timed_controls_v1 c where c.event_id=e.id and c.exam_date=p_date and (c.session_code=j.base_code or public.ejadwal_exam_codes_overlap_v1(e.id,p_date,array[c.timing_code],array[j.session_code])) and c.teacher_id=t.id and c.deleted_at is null) then 'BUSY' else 'FREE' end),'{}'::jsonb) from state_sessions j) states,
 (select coalesce(jsonb_object_agg(j.session_code,to_jsonb(array_remove(array[
 case when exists(select 1 from public.schedule_master m join public.schedule_master_teachers mt on mt.schedule_id=m.id where mt.teacher_id=t.id and m.is_active and m.deleted_at is null and m.day_of_week=extract(isodow from p_date) and m.start_time<j.end_time and j.start_time<m.end_time) then 'Indikasi bentrok jadwal master KBM' end,
 case when exists(select 1 from public.leave_requests l join public.leave_request_periods lp on lp.leave_request_id=l.id where l.teacher_id=t.id and l.deleted_at is null and l.status in ('PENDING','APPROVED') and l.request_type<>'FULL_DAY' and lp.schedule_date=p_date) then 'Izin sebagian JP pada tanggal ini' end,
 case when exists(select 1 from public.substitute_constraints sc where sc.teacher_id=t.id and sc.is_active and sc.deleted_at is null and ((sc.constraint_type='DATE' and sc.specific_date=p_date) or (sc.constraint_type='WEEKLY' and (sc.day_of_week is null or sc.day_of_week=extract(isodow from p_date)) and (sc.valid_from is null or sc.valid_from<=p_date) and (sc.valid_until is null or p_date<=sc.valid_until)))) then 'Restriksi reguler pada tanggal ini' end
 ]::text[],null))),'{}'::jsonb) from state_sessions j) review_flags, c.urgency as committee_urgency, (select coalesce(jsonb_agg(j.session_code order by j.session_code),'[]'::jsonb) from state_sessions j where exists(select 1 from public.ejadwal_exam_timed_controls_v1 cc where cc.event_id=e.id and cc.exam_date=p_date and cc.teacher_id=t.id and cc.deleted_at is null and (cc.session_code=j.base_code or public.ejadwal_exam_codes_overlap_v1(e.id,p_date,array[cc.timing_code],array[j.session_code])))) controlling_sessions from public.teachers t left join load l on l.effective_teacher_id=t.id left join public.ejadwal_exam_committee c on c.event_id=e.id and c.teacher_id=t.id and c.deleted_at is null where t.is_active)
 select jsonb_build_object('updated_at',e.updated_at,'sessions',(select coalesce(jsonb_agg(to_jsonb(j) order by j.start_time),'[]'::jsonb) from sessions j),'teachers',(select coalesce(jsonb_agg(to_jsonb(t) order by t.full_name,t.id),'[]'::jsonb) from teachers t),'slots',(select coalesce(jsonb_agg(jsonb_build_object('session_code',s.session_code,'timing_code',s.timing_code,'start_time',s.start_time,'end_time',s.end_time,'room_code',s.room_code,'supervisor_no',s.supervisor_no,'original_id',s.teacher_id,'original_name',o.full_name,'effective_id',s.effective_teacher_id,'effective_name',t.full_name,'is_badal',s.is_badal,'waiting',s.effective_teacher_id is null or s.leave_approved,'note',b.note) order by s.start_time,s.room_code,s.supervisor_no),'[]'::jsonb) from effective s left join public.teachers o on o.id=s.teacher_id left join public.teachers t on t.id=s.effective_teacher_id left join public.ejadwal_exam_badal b on (b.event_id,b.exam_date,b.session_code,b.room_code,b.supervisor_no)=(s.event_id,s.exam_date,s.session_code,s.room_code,s.supervisor_no) and b.deleted_at is null where s.exam_date=p_date)));
end $$;

-- Keep the non-deferrable unique index: temporarily clear the two teacher IDs
-- inside the transaction, then assign both new values. Never create a dummy account.
create or replace function public.ejadwal_exam_swap_supervisors_v1(p_event_id uuid,p_expected_updated_at timestamptz,p_data jsonb)
returns timestamptz language plpgsql security definer set search_path='' as $$
declare
 e public.ejadwal_exam_events%rowtype;
 dst public.ejadwal_exam_slots%rowtype; src public.ejadwal_exam_slots%rowtype;
 v_date date; v_code text; v_room text; v_source_room text; v_pos int; v_source_pos int;
 v_teacher uuid; v_expected_teacher uuid; v_dst_timing text; v_src_timing text;
 v_move record; v_before jsonb; v_after jsonb; v_stamp timestamptz;
begin
 if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
 select * into e from public.ejadwal_exam_events where id=p_event_id for update;
 if not found or e.deleted_at is not null or e.status not in ('DRAFT','PUBLISHED') or e.updated_at is distinct from p_expected_updated_at then raise exception 'Exam changed or locked; reload first' using errcode='40001'; end if;
 v_date:=(p_data->>'date')::date; v_code:=p_data->>'session_code'; v_room:=p_data->>'room_code'; v_source_room:=p_data->>'source_room_code';
 v_pos:=(p_data->>'supervisor_no')::int; v_source_pos:=(p_data->>'source_supervisor_no')::int;
 v_teacher:=(p_data->>'teacher_id')::uuid; v_expected_teacher:=(p_data->>'expected_target_teacher_id')::uuid;
 if v_date is null or v_date not between e.date_start and e.date_end or v_code is null or v_code !~ '^S[1-9][0-9]?[IA]?$' or v_room is null or v_source_room is null or v_room=v_source_room or v_pos is null or v_pos not in (1,2) or v_source_pos is null or v_source_pos not in (1,2) or v_teacher is null or v_expected_teacher is null or v_teacher=v_expected_teacher then raise exception 'Invalid swap: two occupied rooms in the same session required'; end if;
 if e.status='PUBLISHED' and (p_data->'reviewed') is distinct from 'true'::jsonb then raise exception 'Review cross-context conflicts first'; end if;
 if not exists(select 1 from public.ejadwal_exam_sessions j where (j.event_id,j.exam_date,j.session_code)=(e.id,v_date,v_code) and j.deleted_at is null) then raise exception 'Unknown active session'; end if;
 select * into dst from public.ejadwal_exam_slots s where (s.event_id,s.exam_date,s.session_code,s.room_code,s.supervisor_no)=(e.id,v_date,v_code,v_room,v_pos) and s.deleted_at is null for update;
 if not found or dst.teacher_id is distinct from v_expected_teacher then raise exception 'Target supervisor changed; reload first' using errcode='40001'; end if;
 select * into src from public.ejadwal_exam_slots s where (s.event_id,s.exam_date,s.session_code,s.room_code,s.supervisor_no)=(e.id,v_date,v_code,v_source_room,v_source_pos) and s.deleted_at is null for update;
 if not found or src.teacher_id is distinct from v_teacher then raise exception 'Source supervisor changed; reload first' using errcode='40001'; end if;
 if exists(select 1 from public.ejadwal_exam_badal b where (b.event_id,b.exam_date,b.session_code)=(e.id,v_date,v_code) and (b.room_code,b.supervisor_no) in ((v_room,v_pos),(v_source_room,v_source_pos)) and b.deleted_at is null) then raise exception 'Active Badal; archive or edit Badal first'; end if;
 v_dst_timing:=public.ejadwal_exam_room_timing_code_v1(e.id,v_date,v_code,v_room);
 v_src_timing:=public.ejadwal_exam_room_timing_code_v1(e.id,v_date,v_code,v_source_room);
 if not exists(select 1 from public.ejadwal_exam_timing_windows_v1 w where (w.event_id,w.exam_date,w.timing_code)=(e.id,v_date,v_dst_timing)) or not exists(select 1 from public.ejadwal_exam_timing_windows_v1 w where (w.event_id,w.exam_date,w.timing_code)=(e.id,v_date,v_src_timing)) then raise exception 'Unknown room group or timing'; end if;
 -- Check both incoming teachers at their original AND destination timing. Check other
 -- original/effective assignments and controls; do not assume BUSY means swappable.
 for v_move in select * from (values (v_teacher,v_src_timing,v_dst_timing),(v_expected_teacher,v_dst_timing,v_src_timing)) m(teacher_id,old_timing,new_timing) loop
  if not exists(select 1 from public.teachers t where t.id=v_move.teacher_id and t.is_active) or public.ejadwal_exam_regular_full_day_v1(v_move.teacher_id,v_date) or exists(select 1 from public.ejadwal_exam_leave_requests l where l.event_id=e.id and l.exam_date=v_date and l.teacher_id=v_move.teacher_id and l.deleted_at is null and l.status in ('PENDING','APPROVED') and public.ejadwal_exam_codes_overlap_v1(e.id,v_date,array[v_move.old_timing,v_move.new_timing],l.session_codes)) then raise exception 'Teacher inactive or unavailable due to leave'; end if;
  if exists(select 1 from public.ejadwal_exam_timed_controls_v1 c where c.event_id=e.id and c.exam_date=v_date and c.teacher_id=v_move.teacher_id and c.deleted_at is null and (c.session_code=v_code or public.ejadwal_exam_codes_overlap_v1(e.id,v_date,array[c.timing_code],array[v_move.old_timing,v_move.new_timing]))) then raise exception 'Teacher has controlling duty'; end if;
  if exists(select 1 from public.ejadwal_exam_timed_slots_v1 s where s.event_id=e.id and s.exam_date=v_date and s.deleted_at is null and (s.teacher_id=v_move.teacher_id or s.effective_teacher_id=v_move.teacher_id) and not (s.session_code=v_code and (s.room_code,s.supervisor_no) in ((v_room,v_pos),(v_source_room,v_source_pos))) and (s.session_code=v_code or public.ejadwal_exam_codes_overlap_v1(e.id,v_date,array[s.timing_code],array[v_move.new_timing]))) then raise exception 'Teacher double-booked with another duty'; end if;
 end loop;
 v_before:=jsonb_build_object('target',to_jsonb(dst),'source',to_jsonb(src));
 update public.ejadwal_exam_slots s set teacher_id=null where (s.event_id,s.exam_date,s.session_code)=(e.id,v_date,v_code) and (s.room_code,s.supervisor_no) in ((v_room,v_pos),(v_source_room,v_source_pos));
 update public.ejadwal_exam_slots s set teacher_id=case when (s.room_code,s.supervisor_no)=(v_room,v_pos) then v_teacher else v_expected_teacher end where (s.event_id,s.exam_date,s.session_code)=(e.id,v_date,v_code) and (s.room_code,s.supervisor_no) in ((v_room,v_pos),(v_source_room,v_source_pos));
 perform public.ejadwal_exam_assert_split_v1(e.id,array[v_date]);
 select jsonb_build_object('target',(select to_jsonb(s) from public.ejadwal_exam_slots s where (s.event_id,s.exam_date,s.session_code,s.room_code,s.supervisor_no)=(e.id,v_date,v_code,v_room,v_pos)),'source',(select to_jsonb(s) from public.ejadwal_exam_slots s where (s.event_id,s.exam_date,s.session_code,s.room_code,s.supervisor_no)=(e.id,v_date,v_code,v_source_room,v_source_pos))) into v_after;
 insert into public.ejadwal_exam_maintenance_audit(event_id,action,actor,before_data,after_data) values(e.id,'SLOT_SWAP',auth.uid(),v_before,v_after);
 update public.ejadwal_exam_events set updated_at=greatest(clock_timestamp(),e.updated_at+interval '1 microsecond'),updated_by=auth.uid() where id=e.id returning updated_at into v_stamp;
 return v_stamp;
end $$;
revoke all on function public.ejadwal_exam_swap_supervisors_v1(uuid,timestamptz,jsonb) from public,anon,authenticated;
grant execute on function public.ejadwal_exam_swap_supervisors_v1(uuid,timestamptz,jsonb) to authenticated;
commit;
