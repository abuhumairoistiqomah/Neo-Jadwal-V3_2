-- Read-only EX-RC.3.6 verifier. Every returned boolean should be true.
WITH p AS (SELECT to_regprocedure('public.ejadwal_update_published_exam_period_v1(uuid,text,date,date,timestamptz,boolean)') AS period_rpc,to_regprocedure('public.ejadwal_publish_dated_schedule_import_v1(jsonb,boolean,text,boolean)') AS import_rpc,to_regprocedure('public.ejadwal_import_exam_dates_v1(uuid,timestamptz,jsonb,boolean,boolean)') AS exam_import_rpc), d AS (SELECT *,pg_get_functiondef(period_rpc) AS pd,pg_get_functiondef(import_rpc) AS idf,pg_get_functiondef(exam_import_rpc) AS ed FROM p)
SELECT period_rpc IS NOT NULL AS period_installed,import_rpc IS NOT NULL AS dated_import_installed,
 coalesce((SELECT prosecdef FROM pg_proc WHERE oid=period_rpc),false) AND coalesce((SELECT prosecdef FROM pg_proc WHERE oid=import_rpc),false) AS guarded_rpc,
 coalesce(has_function_privilege('authenticated',period_rpc,'EXECUTE') AND has_function_privilege('authenticated',import_rpc,'EXECUTE') AND NOT has_function_privilege('anon',period_rpc,'EXECUTE') AND NOT has_function_privilege('anon',import_rpc,'EXECUTE'),false) AS grants_correct,
 coalesce(strpos(pd,'PUBLISHED_PERIOD_UPDATE')>0 AND strpos(pd,'PERIOD_SESSION_ARCHIVE')>0 AND strpos(pd,'p_expected_updated_at')>0,false) AS period_audit_revision,
 coalesce(strpos(idf,'schedule_incidental_teacher_overrides')>0 AND strpos(idf,'DATED-IMPORT-')>0 AND strpos(idf,'SCHEDULE_IMPORT_PUBLISH')>0,false) AS dated_atomic_import,
 coalesce(strpos(ed,'deleted_at is null')>0,false) AS exam_import_compatible,
 to_regprocedure('public.ejadwal_exam_multi_save_v1(uuid,timestamptz,date,jsonb,boolean)') IS NOT NULL AS prior_multi_save_installed,
 EXISTS(SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname='ejadwal_list_exam_leave_v2') AS prior_leave_rpc_installed
FROM d;
