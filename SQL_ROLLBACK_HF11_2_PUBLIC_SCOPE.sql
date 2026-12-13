-- Optional rollback after reverting frontend to HF11.1.1.
-- Old v1–v4 are unchanged. Does not modify school records.
begin;
drop function if exists public.ejadwal_public_schedule_scope_v5(date,date,boolean);
notify pgrst, 'reload schema';
commit;
