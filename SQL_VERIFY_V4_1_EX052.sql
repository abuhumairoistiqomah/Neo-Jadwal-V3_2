-- Read-only structural and data invariant check. Not a transactional smoke test.
with defs as (select pg_get_functiondef('public.ejadwal_replace_exam_draft_data_v1(uuid,timestamptz,jsonb)'::regprocedure) imp,
pg_get_functiondef('public.ejadwal_publish_exam_v1(uuid,timestamptz,boolean)'::regprocedure) pub,
pg_get_functiondef('public.ejadwal_exam_draft_summary_v1(uuid)'::regprocedure) summary,
pg_get_functiondef('public.ejadwal_replace_exam_draft_data_v2(uuid,timestamptz,jsonb)'::regprocedure) v2), checks as (select
 not has_function_privilege('anon','public.ejadwal_replace_exam_draft_data_v2(uuid,timestamptz,jsonb)','EXECUTE') and has_function_privilege('authenticated','public.ejadwal_replace_exam_draft_data_v2(uuid,timestamptz,jsonb)','EXECUTE') as grants_ok,
 position('current_user_is_staff' in imp)>0 and position('for update' in imp)>0 and position('p_expected_updated_at' in imp)>0 as staff_revision,
 position('Explicit controlling array required' in v2)>0 and position('Controlling data exists; use updated importer' in imp)>0 as compatibility_guard,
 position('delete from public.ejadwal_exam_controlling' in imp)>0 and position('insert into public.ejadwal_exam_controlling' in imp)>0 and position('CONTROL_DRAFT_IMPORT' in imp)>0 as atomic_audit,
 position('Invalid or unavailable controlling assignment' in imp)>0 and position('Controlling conflict or inactive identity' in pub)>0 as conflict_guards,
 position('controlling' in summary)>0 as summary_ok,
 not exists(select 1 from public.ejadwal_exam_controlling c join public.ejadwal_exam_slots s using(event_id,exam_date,session_code,teacher_id) join public.ejadwal_exam_events e on e.id=c.event_id where e.status='DRAFT' and e.deleted_at is null and c.deleted_at is null and s.deleted_at is null) as no_draft_conflicts
 from defs) select case when grants_ok and staff_revision and compatibility_guard and atomic_audit and conflict_guards and summary_ok and no_draft_conflicts then 'PASS' else 'FAIL' end status,* from checks;
