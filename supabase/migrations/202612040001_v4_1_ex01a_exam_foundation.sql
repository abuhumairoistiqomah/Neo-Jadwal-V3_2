-- EX01A: isolated draft events. No changes to regular schedules or role helpers.
begin;
create table if not exists public.ejadwal_exam_events (
  id uuid primary key default gen_random_uuid(),
  title text not null check (char_length(btrim(title)) between 1 and 160),
  date_start date not null,
  date_end date not null check (date_end >= date_start),
  status text not null default 'DRAFT' check (status in ('DRAFT','PUBLISHED','FINALIZED')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  created_by uuid not null default auth.uid(),
  updated_by uuid not null default auth.uid()
);
alter table public.ejadwal_exam_events enable row level security;
revoke all on public.ejadwal_exam_events from public, anon, authenticated;
grant select on public.ejadwal_exam_events to authenticated;
drop policy if exists ex01a_staff_read on public.ejadwal_exam_events;
create policy ex01a_staff_read on public.ejadwal_exam_events for select to authenticated using (public.current_user_is_staff());
-- Only the guarded RPC may create/edit a draft. No publish/delete API yet.
create or replace function public.ejadwal_save_exam_draft_v1(p_id uuid,p_title text,p_date_start date,p_date_end date,p_expected_updated_at timestamptz)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  if auth.uid() is null or not public.current_user_is_staff() then
    raise exception 'ADMIN/WAKASEK required' using errcode='42501';
  end if;
  if p_title is null or char_length(btrim(p_title)) not between 1 and 160 or p_date_start is null or p_date_end is null or p_date_end < p_date_start then
    raise exception 'Invalid exam period' using errcode='22023';
  end if;
  if p_id is null then
    insert into public.ejadwal_exam_events(title,date_start,date_end,created_by,updated_by)
    values(btrim(p_title),p_date_start,p_date_end,auth.uid(),auth.uid()) returning id into v_id;
  else
    update public.ejadwal_exam_events set title=btrim(p_title),date_start=p_date_start,date_end=p_date_end,updated_at=clock_timestamp(),updated_by=auth.uid()
    where id=p_id and status='DRAFT' and updated_at=p_expected_updated_at returning id into v_id;
    if v_id is null then raise exception 'Draft changed or locked; reload before editing' using errcode='40001'; end if;
  end if;
  return v_id;
end;
$$;
revoke all on function public.ejadwal_save_exam_draft_v1(uuid,text,date,date,timestamptz) from public, anon, authenticated;
grant execute on function public.ejadwal_save_exam_draft_v1(uuid,text,date,date,timestamptz) to authenticated;
commit;
