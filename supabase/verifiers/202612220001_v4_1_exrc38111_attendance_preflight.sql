-- Read-only, before applying 202612220001. Expected all true.
SELECT
 to_regprocedure('public.ejadwal_submit_health_leave_v1(text,date,text,text,text,jsonb,jsonb,jsonb,text,text,jsonb,boolean,boolean,text,boolean)') IS NOT NULL AS baseline_health_rpc,
 to_regprocedure('public.ejadwal_health_create(uuid,uuid,text,text,jsonb,boolean)') IS NOT NULL AS baseline_health_writer,
 to_regprocedure('public.ejadwal_teacher_has_active_teaching_at_period(uuid,date,smallint)') IS NOT NULL AS baseline_parity,
 to_regprocedure('public.ejadwal_decide_leave_request(uuid,text,text)') IS NOT NULL AS baseline_approval,
 to_regprocedure('public.ejadwal_teacher_effective_activity_v318_hf114(date,date,uuid)') IS NOT NULL AS baseline_analytics,
 NOT EXISTS(SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='leave_requests' AND column_name='attendance_only') AS migration_not_yet_applied;
