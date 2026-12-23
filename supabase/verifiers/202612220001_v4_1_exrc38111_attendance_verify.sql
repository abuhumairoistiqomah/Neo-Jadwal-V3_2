-- Read-only. Every ok value should be true (except counts which must be zero).
SELECT 'attendance_columns' AS check_name,count(*)=3 AS ok
FROM information_schema.columns WHERE table_schema='public' AND table_name='leave_requests'
AND column_name IN ('attendance_only','attendance_start','attendance_end')
UNION ALL SELECT 'attendance_scope_constraint',EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='public.leave_requests'::regclass AND conname='leave_requests_attendance_scope_ck')
UNION ALL SELECT 'child_guards',count(*)=3 FROM pg_trigger WHERE NOT tgisinternal AND tgname IN ('attendance_leave_period_guard','attendance_leave_slot_guard','attendance_leave_task_guard')
UNION ALL SELECT 'approval_guard',EXISTS(SELECT 1 FROM pg_trigger WHERE NOT tgisinternal AND tgname='attendance_leave_approval_guard')
UNION ALL SELECT 'public_submit_available',has_function_privilege('anon','public.ejadwal_submit_attendance_leave_v1(text,date,text,text,text,jsonb,jsonb,jsonb,text,text,jsonb,boolean,boolean,text,boolean,text,text)','EXECUTE')
UNION ALL SELECT 'anon_no_direct_insert',NOT has_table_privilege('anon','public.leave_requests','INSERT')
UNION ALL SELECT 'auth_no_direct_insert',NOT has_table_privilege('authenticated','public.leave_requests','INSERT')
UNION ALL SELECT 'private_medical_not_readable',NOT has_table_privilege('anon','public.ejadwal_health_assessments','SELECT') AND NOT has_table_privilege('authenticated','public.ejadwal_health_assessments','SELECT')
UNION ALL SELECT 'anon_no_medical_detail',NOT has_function_privilege('anon','public.ejadwal_health_detail_v1(uuid,uuid,uuid)','EXECUTE')
UNION ALL SELECT 'no_jp_analytics_retains_day',position('ATTENDANCE_DAY' in pg_get_functiondef('public.ejadwal_leave_category_summary_v320(date,date,uuid)'::regprocedure))>0;
SELECT count(*) AS invalid_attendance_children_expected_zero FROM public.leave_requests r WHERE r.attendance_only AND
(EXISTS(SELECT 1 FROM public.leave_request_periods p WHERE p.leave_request_id=r.id) OR
 EXISTS(SELECT 1 FROM public.leave_request_slots s WHERE s.leave_request_id=r.id) OR
 EXISTS(SELECT 1 FROM public.leave_request_tasks t WHERE t.leave_request_id=r.id) OR
 EXISTS(SELECT 1 FROM public.coverage_slots c WHERE c.leave_request_id=r.id));
