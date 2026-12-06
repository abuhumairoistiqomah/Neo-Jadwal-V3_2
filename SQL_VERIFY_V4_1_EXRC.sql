-- EX-RC.1 release gate. Read only. Run as postgres after EX-BETA.3B.
-- No grants, writes, or schema changes. FAIL blocks promotion to STABLE.
BEGIN TRANSACTION READ ONLY;
WITH
private_rel(name) AS (VALUES
 ('ejadwal_exam_leave_requests'),('ejadwal_exam_session_timing'),
 ('ejadwal_exam_timing_windows_v1'),('ejadwal_exam_timing_calendar_v1'),
 ('ejadwal_exam_timed_slots_v1'),('ejadwal_exam_timed_controls_v1'),('ejadwal_exam_effective_v1')),
private_fn(name) AS (VALUES
 ('ejadwal_exam_leave_submit_core_v1(uuid,uuid,date,text[],text,text,boolean)'),
 ('ejadwal_exam_single_pending_guard_v1()'),('ejadwal_exam_assert_split_v1(uuid,date[])'),
 ('ejadwal_exam_room_group_v1(uuid,date,text,text)')),
staff_fn(name) AS (VALUES
 ('ejadwal_submit_exam_leave_v1(uuid,uuid,date,text[],text,text)'),
 ('ejadwal_list_exam_leave_v1(uuid,integer)'),
 ('ejadwal_exam_maintain_v1(uuid,timestamptz,text,jsonb)'),
 ('ejadwal_exam_badal_write_v2(uuid,timestamptz,date,text,text,uuid,text,boolean,boolean,integer)'),
 ('ejadwal_exam_control_write_v1(uuid,timestamptz,date,uuid,uuid,text,text,boolean)'),
 ('ejadwal_exam_split_editor_v1(uuid,timestamptz,date,text,time,time,time,time,jsonb,boolean)')),
public_fn(name) AS (VALUES
 ('ejadwal_submit_exam_leave_wa_v1(uuid,uuid,date,text[],text,text)'),
 ('ejadwal_exam_public_leave_status_v1(uuid,uuid,date)'),
 ('ejadwal_public_exam_directory_v1(uuid)'),
 ('ejadwal_public_exam_schedule_v1(uuid,date,uuid,uuid,text)')),
roles(name) AS (VALUES ('anon'),('authenticated')),
privs(name) AS (VALUES ('SELECT'),('INSERT'),('UPDATE'),('DELETE')),
checks(name,ok) AS (
 SELECT 'private_relations_no_direct_access', NOT EXISTS (SELECT 1 FROM private_rel r CROSS JOIN roles a CROSS JOIN privs p WHERE to_regclass('public.'||r.name) IS NULL OR coalesce(has_table_privilege(a.name,to_regclass('public.'||r.name),p.name),true))
 UNION ALL SELECT 'private_helpers_no_api_execute', NOT EXISTS (SELECT 1 FROM private_fn f CROSS JOIN roles a WHERE to_regprocedure('public.'||f.name) IS NULL OR coalesce(has_function_privilege(a.name,to_regprocedure('public.'||f.name),'EXECUTE'),true))
 UNION ALL SELECT 'staff_rpc_grants_and_guard', NOT EXISTS (SELECT 1 FROM staff_fn f WHERE to_regprocedure('public.'||f.name) IS NULL OR coalesce(has_function_privilege('anon',to_regprocedure('public.'||f.name),'EXECUTE'),true) OR NOT coalesce(has_function_privilege('authenticated',to_regprocedure('public.'||f.name),'EXECUTE'),false) OR NOT coalesce(pg_get_functiondef(to_regprocedure('public.'||f.name)) LIKE '%current_user_is_staff%',false) OR coalesce(pg_get_functiondef(to_regprocedure('public.'||f.name)) LIKE '%EXAM_COMMITTEE%',true))
 UNION ALL SELECT 'public_rpc_grants', NOT EXISTS (SELECT 1 FROM public_fn f CROSS JOIN roles a WHERE to_regprocedure('public.'||f.name) IS NULL OR NOT coalesce(has_function_privilege(a.name,to_regprocedure('public.'||f.name),'EXECUTE'),false))
 UNION ALL SELECT 'committee_not_staff', coalesce(pg_get_functiondef(to_regprocedure('public.current_user_is_staff()')) NOT LIKE '%EXAM_COMMITTEE%',false)
 UNION ALL SELECT 'leave_and_timing_rls', (SELECT count(*)=2 FROM pg_class WHERE oid IN (to_regclass('public.ejadwal_exam_session_timing'),to_regclass('public.ejadwal_exam_leave_requests')) AND relrowsecurity)
 UNION ALL SELECT 'pending_guard_enabled', EXISTS (SELECT 1 FROM pg_trigger WHERE tgname='exbeta3b_single_pending' AND tgrelid=to_regclass('public.ejadwal_exam_leave_requests') AND tgenabled IN ('O','A') AND NOT tgisinternal)
 UNION ALL SELECT 'no_duplicate_pending', NOT EXISTS (SELECT 1 FROM public.ejadwal_exam_leave_requests WHERE deleted_at IS NULL AND status='PENDING' GROUP BY event_id,teacher_id HAVING count(*)>1)
 UNION ALL SELECT 'room_group_hotfix', coalesce(position('$3' in pg_get_functiondef(to_regprocedure('public.ejadwal_exam_room_group_v1(uuid,date,text,text)')))>0,false)
 UNION ALL SELECT 'directory_gender_and_scheduled_dates', coalesce(pg_get_functiondef(to_regprocedure('public.ejadwal_public_exam_directory_v1(uuid)')) LIKE '%scheduled_dates%' AND pg_get_functiondef(to_regprocedure('public.ejadwal_public_exam_directory_v1(uuid)')) LIKE '%gender%',false)
 UNION ALL SELECT 'active_overlay_rooms_resolved', NOT EXISTS (SELECT 1 FROM public.ejadwal_exam_timed_slots_v1 s JOIN public.ejadwal_exam_session_timing o USING(event_id,exam_date,session_code) WHERE s.deleted_at IS NULL AND s.timing_code=s.session_code)
 UNION ALL SELECT 'active_overlay_controls_resolved', NOT EXISTS (SELECT 1 FROM public.ejadwal_exam_timed_controls_v1 c JOIN public.ejadwal_exam_session_timing o USING(event_id,exam_date,session_code) WHERE c.deleted_at IS NULL AND c.timing_code=c.session_code)
)
SELECT CASE WHEN bool_and(ok IS TRUE) THEN 'PASS' ELSE 'FAIL' END AS status, jsonb_object_agg(name,ok IS TRUE ORDER BY name) AS details FROM checks;
-- Run the existing EX-BETA.3B staging smoke test separately for behavioral checks.
-- A PASS here is not a role impersonation, concurrency, browser or performance test.
ROLLBACK;
