-- EX-RC.3.3.2: filter by exam date before pagination. Existing v1 remains intact.
BEGIN;
create or replace function public.ejadwal_list_exam_leave_v2(p_event_id uuid,p_offset integer,p_include_past boolean) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
 if p_offset is null or p_offset<0 or p_include_past is null then raise exception 'Invalid offset' using errcode='22023'; end if;
 return (select coalesce(jsonb_agg(to_jsonb(q) order by q.created_at desc,q.id),'[]'::jsonb) from (select l.id,l.teacher_id,l.updated_at,l.exam_date,l.session_codes,l.category,l.reason,l.status,l.created_at,l.decided_at,l.decision_note,t.full_name as teacher_name,
 (select coalesce(jsonb_agg(jsonb_build_object('session_code',s.session_code,'room_code',s.room_code) order by s.session_code,s.room_code),'[]'::jsonb) from public.ejadwal_exam_timed_slots_v1 s where s.event_id=l.event_id and s.exam_date=l.exam_date and (s.effective_teacher_id=l.teacher_id or s.teacher_id=l.teacher_id) and public.ejadwal_exam_codes_overlap_v1(s.event_id,s.exam_date,array[s.timing_code],l.session_codes) and s.deleted_at is null) as duties
 from public.ejadwal_exam_leave_requests l join public.teachers t on t.id=l.teacher_id where l.event_id=p_event_id and l.deleted_at is null
 and (p_include_past or l.exam_date >= (now() at time zone 'Asia/Jakarta')::date)
 order by l.created_at desc,l.id limit 50 offset p_offset) q);
end $$;
revoke all on function public.ejadwal_list_exam_leave_v2(uuid,integer,boolean) from public,anon,authenticated;
grant execute on function public.ejadwal_list_exam_leave_v2(uuid,integer,boolean) to authenticated;
notify pgrst, 'reload schema';
COMMIT;
