-- Optional. Old endpoints were not changed; revert frontend or use missing-RPC fallback.
BEGIN;
DROP FUNCTION IF EXISTS public.ejadwal_permission_pattern_statistics_v2(date,date,uuid);
DROP FUNCTION IF EXISTS public.ejadwal_teacher_daily_permission_patterns_hf114_internal(date,date,uuid);
DROP FUNCTION IF EXISTS public.ejadwal_teacher_effective_activity_v318_hf114(date,date,uuid);
COMMIT;
