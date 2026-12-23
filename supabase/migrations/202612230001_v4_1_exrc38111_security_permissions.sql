-- Security fix on EX-RC.3.8.11.1. Requires 202612220001. Permissions only: no data or function body changes.
-- Supabase grants EXECUTE on new public functions directly to anon/authenticated, so the
-- earlier "revoke ... from public" did not remove anonymous access to these functions.
begin;

-- Deletes old schedule versions. The body skips its ADMIN check when auth.uid() is null
-- (intended for the SQL editor), which also matches an anonymous API caller.
-- authenticated keeps EXECUTE: the body requires ADMIN for signed-in users.
revoke execute on function public.ejadwal_prune_schedule_versions_v1(integer, integer, boolean) from public, anon;

-- Internal helpers returning the full schedule, including internal notes. The app never
-- calls them; the versioning trigger runs with owner rights and is unaffected.
revoke execute on function public.ejadwal_schedule_snapshot_v1() from public, anon, authenticated;
revoke execute on function public.ejadwal_schedule_snapshot_v2() from public, anon, authenticated;

-- Internal helper copying a teacher's task to the substitute. A direct call could undo staff
-- edits or restore a removed task. Its callers (the token-checked teacher RPC and the task
-- triggers) run with owner rights and are unaffected.
revoke execute on function public.ejadwal_sync_leave_task_to_coverage(uuid, smallint) from public, anon, authenticated;

commit;
