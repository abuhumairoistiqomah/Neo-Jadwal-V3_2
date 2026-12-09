-- EX-RC.3.5.1: coalesce day-wide validation for ROOM_CLEAR operations.
-- Apply after RC3.5. All writes/audit remain in one transaction; no timeout increase.
BEGIN;
create or replace function public.ejadwal_exam_multi_save_v1(p_event_id uuid,p_expected_updated_at timestamptz,p_date date,p_actions jsonb,p_reviewed boolean) returns timestamptz
language plpgsql security definer set search_path='' as $$
declare e public.ejadwal_exam_events%rowtype; a jsonb; d jsonb; stamp timestamptz; idx integer:=0; old_timing text; new_timing text; old_teacher uuid; new_teacher uuid; v_pos integer; old_slot public.ejadwal_exam_slots%rowtype; old_badal public.ejadwal_exam_badal%rowtype; prior_subjects jsonb; clear_code text; clear_room text; needs_clear_validation boolean:=false;
begin
 if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
 select * into e from public.ejadwal_exam_events where id=p_event_id for update;
 if not found or e.deleted_at is not null or e.status not in ('DRAFT','PUBLISHED') or e.updated_at is distinct from p_expected_updated_at then raise exception 'Exam changed or locked; reload first' using errcode='40001'; end if;
 if p_date is null or p_date not between e.date_start and e.date_end or p_reviewed is distinct from true or jsonb_typeof(p_actions) is distinct from 'array' or pg_column_size(p_actions)>2000000 then raise exception 'Invalid batch or review required'; end if;
 if jsonb_array_length(p_actions) not between 1 and 500 then raise exception 'Invalid batch size'; end if;
 stamp:=e.updated_at;
 for a in select value from jsonb_array_elements(p_actions) loop
  idx:=idx+1;
  d:=(a->'data')||jsonb_build_object('date',p_date,'reviewed',true);
  if jsonb_typeof(a->'data') is distinct from 'object' then raise exception 'Invalid batch action %',idx; end if;
  begin
   if a->>'action'='SESSION_SAVE' then
    if exists(select 1 from public.ejadwal_exam_sessions s where s.event_id=e.id and s.exam_date=p_date and s.session_code=d->>'session_code') then raise exception 'Session already exists; use single editor for timing changes'; end if;
    stamp:=public.ejadwal_exam_maintain_v1(e.id,stamp,'SESSION_SAVE',d);
   elsif a->>'action'='ROOM_CLEAR' then
    clear_code:=d->>'session_code'; clear_room:=d->>'room_code';
    if clear_code is null or clear_code !~ '^S[1-9][0-9]?[IA]?$' or clear_room is null or d->'subjects' is distinct from '[]'::jsonb or not exists(select 1 from public.ejadwal_exam_rooms r where r.event_id=e.id and r.room_code=clear_room) or not exists(select 1 from public.ejadwal_exam_sessions j where j.event_id=e.id and j.exam_date=p_date and j.session_code=clear_code and j.deleted_at is null) then raise exception 'Invalid room cancellation'; end if;
    select coalesce(jsonb_agg(to_jsonb(p)),'[]'::jsonb) into prior_subjects from public.ejadwal_exam_slot_subjects p where (p.event_id,p.exam_date,p.session_code,p.room_code)=(e.id,p_date,clear_code,clear_room);
    -- Cancellation is not a replacement: release both positions even with leave or active Badal.
    -- Retain the old subject rows as inactive history under the archived room anchor.
    for old_badal in select b.* from public.ejadwal_exam_badal b where (b.event_id,b.exam_date,b.session_code,b.room_code)=(e.id,p_date,clear_code,clear_room) and b.deleted_at is null for update loop
     update public.ejadwal_exam_badal b set deleted_at=clock_timestamp(),updated_at=clock_timestamp(),updated_by=auth.uid() where (b.event_id,b.exam_date,b.session_code,b.room_code,b.supervisor_no)=(e.id,p_date,clear_code,clear_room,old_badal.supervisor_no);
     insert into public.ejadwal_exam_maintenance_audit(event_id,action,actor,before_data,after_data) select e.id,'BADAL_DELETE',auth.uid(),to_jsonb(old_badal),to_jsonb(b)||jsonb_build_object('cause','ROOM_CLEAR') from public.ejadwal_exam_badal b where (b.event_id,b.exam_date,b.session_code,b.room_code,b.supervisor_no)=(e.id,p_date,clear_code,clear_room,old_badal.supervisor_no);
    end loop;
    for old_slot in select q.* from public.ejadwal_exam_slots q where (q.event_id,q.exam_date,q.session_code,q.room_code)=(e.id,p_date,clear_code,clear_room) and q.deleted_at is null order by q.supervisor_no desc for update loop
     update public.ejadwal_exam_slots q set deleted_at=clock_timestamp() where (q.event_id,q.exam_date,q.session_code,q.room_code,q.supervisor_no)=(e.id,p_date,clear_code,clear_room,old_slot.supervisor_no);
     insert into public.ejadwal_exam_maintenance_audit(event_id,action,actor,before_data,after_data) select e.id,'SLOT_DELETE',auth.uid(),jsonb_build_object('slot',to_jsonb(old_slot),'subjects',prior_subjects),jsonb_build_object('slot',to_jsonb(q),'subjects',prior_subjects,'cause','ROOM_CLEAR') from public.ejadwal_exam_slots q where (q.event_id,q.exam_date,q.session_code,q.room_code,q.supervisor_no)=(e.id,p_date,clear_code,clear_room,old_slot.supervisor_no);
    end loop;
    update public.ejadwal_exam_events set updated_at=greatest(clock_timestamp(),stamp+interval '1 microsecond'),updated_by=auth.uid() where id=e.id returning updated_at into stamp;
    -- Clearing cannot introduce an overlapping duty. Validate the final day once, not per room.
    needs_clear_validation:=true;
   elsif a->>'action'='SLOT_SAVE' then
    v_pos:=coalesce((d->>'supervisor_no')::integer,1);
    old_timing:=null; old_teacher:=null;
    select public.ejadwal_exam_room_timing_code_v1(e.id,p_date,s.session_code,s.room_code),s.teacher_id into old_timing,old_teacher
     from public.ejadwal_exam_slots s where s.event_id=e.id and s.exam_date=p_date and s.session_code=d->>'session_code' and s.room_code=d->>'room_code' and s.supervisor_no=v_pos and s.deleted_at is null;
    stamp:=public.ejadwal_exam_maintain_v1(e.id,stamp,'SLOT_SAVE',d);
    new_timing:=public.ejadwal_exam_room_timing_code_v1(e.id,p_date,d->>'session_code',d->>'room_code');
    new_teacher:=nullif(d->>'teacher_id','')::uuid;
    -- Changing an existing group's clock is a separate, reviewed single-editor operation.
    if old_timing is not null and new_timing is distinct from old_timing then raise exception 'Room timing group changed; use single editor'; end if;
    if new_teacher is not null and new_teacher is distinct from old_teacher and exists(select 1 from public.ejadwal_exam_leave_requests l where l.event_id=e.id and l.exam_date=p_date and l.teacher_id=new_teacher and l.deleted_at is null and l.status in ('PENDING','APPROVED') and public.ejadwal_exam_codes_overlap_v1(e.id,p_date,array[new_timing],l.session_codes)) then raise exception 'Teacher unavailable at actual room timing'; end if;
   elsif a->>'action'='SLOT_SWAP' then
    stamp:=public.ejadwal_exam_swap_supervisors_v1(e.id,stamp,d);
   else raise exception 'Unsupported batch action'; end if;
  exception when others then
   raise exception 'Batch action % (% / %): %',idx,d->>'session_code',coalesce(d->>'room_code','session'),sqlerrm using errcode=sqlstate;
  end;
 end loop;
 -- Keep all existing per-step validation in the single-editor and swap RPCs.
 if needs_clear_validation then
  perform public.ejadwal_exam_assert_split_v1(e.id,array[p_date]);
 end if;
 return stamp;
end $$;
revoke all on function public.ejadwal_exam_multi_save_v1(uuid,timestamptz,date,jsonb,boolean) from public,anon,authenticated;
grant execute on function public.ejadwal_exam_multi_save_v1(uuid,timestamptz,date,jsonb,boolean) to authenticated;
notify pgrst, 'reload schema';
COMMIT;
