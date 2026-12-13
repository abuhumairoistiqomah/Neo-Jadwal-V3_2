-- Optional rollback. Never discard exam data; preserve EX01A events.
begin;
lock table public.ejadwal_exam_events in access exclusive mode;
lock table public.ejadwal_exam_sessions,public.ejadwal_exam_rooms,public.ejadwal_exam_room_classes,public.ejadwal_exam_slots,public.ejadwal_exam_slot_subjects in access exclusive mode;
do $$ begin
  if exists(select 1 from public.ejadwal_exam_sessions) or exists(select 1 from public.ejadwal_exam_rooms) or exists(select 1 from public.ejadwal_exam_room_classes) or exists(select 1 from public.ejadwal_exam_slots) or exists(select 1 from public.ejadwal_exam_slot_subjects) then
    raise exception 'EX01B contains exam data; rollback refused';
  end if;
end $$;
drop function public.ejadwal_exam_draft_summary_v1(uuid);
drop function public.ejadwal_replace_exam_draft_data_v1(uuid,timestamptz,jsonb);
drop trigger ex01b_guard_event_dates on public.ejadwal_exam_events;
drop function public.ejadwal_exam_guard_event_dates_v1();
drop table public.ejadwal_exam_slot_subjects,public.ejadwal_exam_slots,public.ejadwal_exam_room_classes,public.ejadwal_exam_rooms,public.ejadwal_exam_sessions;
commit;
