-- Inventory only. Existing indexes may already cover the query; do not add duplicates.
SELECT schemaname,tablename,indexname,indexdef
FROM pg_indexes WHERE schemaname='public' AND tablename IN
 ('schedule_master','schedule_master_teachers','schedule_incidentals','schedule_incidental_teacher_overrides','academic_events','coverage_slots','leave_requests','leave_request_periods','substitute_constraints')
ORDER BY tablename,indexname;
-- Run separately to see table and index sizes / usage since last stats reset.
SELECT relname,n_live_tup,seq_scan,idx_scan,pg_size_pretty(pg_relation_size(relid)) AS table_size,
 pg_size_pretty(pg_indexes_size(relid)) AS indexes_size,last_analyze,last_autoanalyze
FROM pg_stat_user_tables WHERE schemaname='public' AND relname IN
 ('schedule_master','schedule_master_teachers','schedule_incidentals','schedule_incidental_teacher_overrides','academic_events','coverage_slots','leave_requests','leave_request_periods','substitute_constraints')
ORDER BY pg_total_relation_size(relid) DESC;
-- Optional read-only plan (no ANALYZE; actual table sizes and selectivity matter).
EXPLAIN (COSTS, VERBOSE) SELECT lr.teacher_id,lp.schedule_date,lp.period,lp.period_type
FROM public.leave_request_periods lp JOIN public.leave_requests lr ON lr.id=lp.leave_request_id
WHERE lr.status='APPROVED' AND lr.deleted_at IS NULL
AND lp.schedule_date BETWEEN (now() AT TIME ZONE 'Asia/Jakarta')::date-29 AND (now() AT TIME ZONE 'Asia/Jakarta')::date;
