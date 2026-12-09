-- EX-RC.3.4: reuse validated, audited single operations inside one transaction.
BEGIN;
create or replace function public.ejadwal_exam_multi_day_v1(p_event_id uuid,p_date date) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare d jsonb;
begin
 d:=public.ejadwal_exam_edit_day_v1(p_event_id,p_date);
 return d||jsonb_build_object('period_codes',(select coalesce(jsonb_agg(distinct s.session_code),'[]'::jsonb) from public.ejadwal_exam_sessions s where s.event_id=p_event_id and s.deleted_at is null));
end $$;
create or replace function public.ejadwal_exam_multi_save_v1(p_event_id uuid,p_expected_updated_at timestamptz,p_date date,p_actions jsonb,p_reviewed boolean) returns timestamptz
language plpgsql security definer set search_path='' as $$
declare e public.ejadwal_exam_events%rowtype; a jsonb; d jsonb; stamp timestamptz; idx integer:=0; old_timing text; new_timing text; old_teacher uuid; new_teacher uuid; v_pos integer;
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
 return stamp;
end $$;
revoke all on function public.ejadwal_exam_multi_day_v1(uuid,date),public.ejadwal_exam_multi_save_v1(uuid,timestamptz,date,jsonb,boolean) from public,anon,authenticated;
grant execute on function public.ejadwal_exam_multi_day_v1(uuid,date),public.ejadwal_exam_multi_save_v1(uuid,timestamptz,date,jsonb,boolean) to authenticated;
notify pgrst, 'reload schema';
COMMIT;
