-- Read-only: expected all true. Run after RC3.5.1 migration.
WITH f AS (SELECT to_regprocedure('public.ejadwal_exam_multi_save_v1(uuid,timestamptz,date,jsonb,boolean)') oid), d AS (SELECT oid,pg_get_functiondef(oid) def FROM f)
SELECT oid IS NOT NULL AS rpc_exists,
 coalesce(has_function_privilege('authenticated',oid,'EXECUTE'),false) AS authenticated_allowed,
 coalesce(NOT has_function_privilege('anon',oid,'EXECUTE'),false) AS anon_denied,
 coalesce((SELECT prosecdef FROM pg_proc WHERE pg_proc.oid=d.oid),false) AS security_definer,
 coalesce(strpos(def,'current_user_is_staff()')>0 AND strpos(def,'for update')>0 AND strpos(def,'p_expected_updated_at')>0,false) AS authority_and_revision,
 coalesce(strpos(def,'''ROOM_CLEAR''')>0 AND strpos(def,'update public.ejadwal_exam_slots q set deleted_at')>0 AND strpos(def,'update public.ejadwal_exam_badal b set deleted_at')>0,false) AS cancellation_installed,
 coalesce(strpos(def,'''SLOT_DELETE''')>0 AND strpos(def,'''BADAL_DELETE''')>0 AND strpos(def,'prior_subjects')>0,false) AS audited_archive,
 coalesce(strpos(def,'ejadwal_exam_maintain_v1')>0 AND strpos(def,'ejadwal_exam_swap_supervisors_v1')>0 AND strpos(def,'Batch action')>0,false) AS atomic_batch_preserved,
 coalesce(strpos(def,'needs_clear_validation:=true')>0 AND strpos(def,'if needs_clear_validation then')>strpos(def,'Unsupported batch action') AND (length(def)-length(replace(def,'perform public.ejadwal_exam_assert_split_v1','')))/length('perform public.ejadwal_exam_assert_split_v1')=1,false) AS deferred_clear_validation
FROM d;
