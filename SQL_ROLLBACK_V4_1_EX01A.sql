-- Optional rollback: refuses to delete stored exam events. Export data first if needed.
begin;
lock table public.ejadwal_exam_events in access exclusive mode;
do $$ begin
  if exists(select 1 from public.ejadwal_exam_events) then
    raise exception 'Rollback refused: exam events exist. Preserve data and revert frontend only.';
  end if;
end $$;
drop function if exists public.ejadwal_save_exam_draft_v1(uuid,text,date,date,timestamptz);
drop table public.ejadwal_exam_events;
commit;
