-- HF7.6 read-only migration verifier. Run after migration in staging.
SELECT
  to_regprocedure('public.ejadwal_school_period_active(date,smallint)') IS NOT NULL
    AS school_period_function_present,
  to_regprocedure('public.ejadwal_normalize_leave_workday_v320(text,date,jsonb,jsonb,jsonb)') IS NOT NULL
    AS workday_normalizer_present,
  pg_get_functiondef('public.ejadwal_submit_public_leave_request_v320(text,date,text,text,text,jsonb,jsonb,jsonb,text,text)'::regprocedure)
    LIKE '%ejadwal_normalize_leave_workday_v320%' AS public_entrypoint_uses_normalizer,
  pg_get_functiondef('public.ejadwal_submit_staff_leave_v320(text,date,text,text,text,jsonb,jsonb,jsonb,boolean,text,text)'::regprocedure)
    LIKE '%ejadwal_normalize_leave_workday_v320%' AS staff_entrypoint_uses_normalizer,
  public.ejadwal_school_period_active(date '2026-11-19', 0::smallint)
    AS sample_thursday_jp0_is_eligible_workday,
  public.ejadwal_school_period_active(date '2026-11-20', 5::smallint)
    AS sample_friday_jp5_is_eligible_workday,
  public.ejadwal_school_period_active(date '2026-11-21', 3::smallint)
    AS sample_saturday_jp3_is_active;
-- Expected: first four true. Thu/Fri depend on local calendar (non-holiday = true).
-- Saturday usually false, unless the school actually configured an active schedule.
-- DO NOT execute production INSERT/UPDATE to test; use an authorized staging account.
