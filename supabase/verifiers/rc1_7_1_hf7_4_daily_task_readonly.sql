-- Read-only verification after running HF7.4 migration in Supabase SQL Editor.
select
  to_regprocedure('public.ejadwal_unlock_leave_task_hf7(text,date,smallint,text)') is not null as unlock_function_exists,
  position('24 hours' in pg_get_functiondef('public.ejadwal_unlock_leave_task_hf7(text,date,smallint,text)'::regprocedure)) > 0 as access_valid_for_24_hours,
  position('TASK_PASSWORD_TEMPORARILY_LOCKED' in pg_get_functiondef('public.ejadwal_unlock_leave_task_hf7(text,date,smallint,text)'::regprocedure)) > 0 as existing_password_guard_preserved;
