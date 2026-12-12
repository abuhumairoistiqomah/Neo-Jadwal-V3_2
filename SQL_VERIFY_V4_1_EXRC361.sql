-- EX-RC.3.6.1 read-only verifier. Every returned boolean should be true.
WITH p AS (
 SELECT to_regprocedure('public.ejadwal_publish_dated_schedule_import_v2(jsonb,jsonb,text,boolean)') AS importer,
        to_regprocedure('public.ejadwal_reopen_import_empty_slot_v1()') AS reopen,
        to_regprocedure('public.ejadwal_publish_dated_schedule_import_v1(jsonb,boolean,text,boolean)') AS prior_importer,
        to_regprocedure('public.ejadwal_update_published_exam_period_v1(uuid,text,date,date,timestamptz,boolean)') AS prior_period
), d AS (SELECT *, pg_get_functiondef(importer) AS imp, pg_get_functiondef(reopen) AS op FROM p)
SELECT importer IS NOT NULL AS importer_installed,
       reopen IS NOT NULL AS reopen_installed,
       prior_importer IS NOT NULL AND prior_period IS NOT NULL AS prior_release_intact,
       coalesce((SELECT prosecdef FROM pg_proc WHERE oid=importer),false) AND coalesce((SELECT prosecdef FROM pg_proc WHERE oid=reopen),false) AS security_definer,
       coalesce(has_function_privilege('authenticated',importer,'EXECUTE') AND NOT has_function_privilege('anon',importer,'EXECUTE') AND NOT has_function_privilege('authenticated',reopen,'EXECUTE'),false) AS grants_correct,
       coalesce(strpos(imp,'p_clear_slots')>0 AND strpos(imp,'previous_empty_markers')>0 AND strpos(imp,'SCHEDULE_IMPORT_PUBLISH')>0,false) AS explicit_clear_and_audit,
       coalesce(strpos(op,'DATED-IMPORT-')>0 AND strpos(op,'JP kosong — Impor Jadwal')>0 AND strpos(op,'calendar_bulk_mode')>0,false) AS scoped_reopen_and_bulk_guard,
       EXISTS(SELECT 1 FROM pg_trigger WHERE tgrelid='public.schedule_incidentals'::regclass AND tgname='reopen_import_empty_slot' AND NOT tgisinternal AND tgenabled IN ('O','A')) AS reopen_trigger_enabled
FROM d;
