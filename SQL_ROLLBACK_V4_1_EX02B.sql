-- Optional rollback, only before any exam is published. Restore EX02A.1 frontend first.
begin;
select pg_advisory_xact_lock(20261204,2);
do $$ begin
 if exists(select 1 from public.ejadwal_exam_events where status in ('PUBLISHED','FINALIZED')) then raise exception 'Rollback refused: published exam data exists; preserve official schedules.'; end if;
end $$;
drop function if exists public.ejadwal_public_exam_schedule_v1(uuid,date,uuid,uuid,text);
drop function if exists public.ejadwal_public_exam_directory_v1(uuid);
drop function if exists public.ejadwal_public_exam_context_v1();
drop function if exists public.ejadwal_publish_exam_v1(uuid,timestamptz,boolean);
commit;
