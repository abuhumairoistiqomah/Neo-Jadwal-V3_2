-- Optional rollback: removes only HF11.3 cache metadata, NOT HF11.4 Analytics.
-- Prefer roll back frontend first; new frontend can also fall back to live V5/V4.
begin;
drop function if exists public.ejadwal_public_schedule_versioned_snapshot_v1();
drop function if exists public.ejadwal_schedule_read_versions_v1();
do $$
declare t text;
begin
  foreach t in array array['teachers','classes','rooms','schedule_master','schedule_master_teachers',
    'schedule_incidentals','schedule_incidental_teacher_overrides','academic_events','coverage_slots',
    'learning_tasks','task_resources','substitute_constraints'] loop
    execute format('drop trigger if exists ejadwal_cache_version_hf113 on public.%I', t);
  end loop;
end $$;
drop function if exists public.ejadwal_touch_cache_version_v1();
drop table if exists public.ejadwal_cache_versions;
commit;
