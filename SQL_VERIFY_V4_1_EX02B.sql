-- Read-only verification of EX02B structure and grants; does not execute a publication.
with checks as (
 select
 to_regprocedure('public.ejadwal_publish_exam_v1(uuid,timestamptz,boolean)') is not null as publish_exists,
 to_regprocedure('public.ejadwal_public_exam_context_v1()') is not null as context_exists,
 to_regprocedure('public.ejadwal_public_exam_directory_v1(uuid)') is not null as directory_exists,
 to_regprocedure('public.ejadwal_public_exam_schedule_v1(uuid,date,uuid,uuid,text)') is not null as schedule_exists,
 not coalesce(has_function_privilege('anon',to_regprocedure('public.ejadwal_publish_exam_v1(uuid,timestamptz,boolean)'),'EXECUTE'),true) as anon_publish_denied,
 coalesce(has_function_privilege('authenticated',to_regprocedure('public.ejadwal_publish_exam_v1(uuid,timestamptz,boolean)'),'EXECUTE'),false) as staff_rpc_grant,
 coalesce(has_function_privilege('anon',to_regprocedure('public.ejadwal_public_exam_context_v1()'),'EXECUTE'),false) and coalesce(has_function_privilege('anon',to_regprocedure('public.ejadwal_public_exam_directory_v1(uuid)'),'EXECUTE'),false) and coalesce(has_function_privilege('anon',to_regprocedure('public.ejadwal_public_exam_schedule_v1(uuid,date,uuid,uuid,text)'),'EXECUTE'),false) as public_read_grants,
 coalesce(pg_get_functiondef(to_regprocedure('public.ejadwal_publish_exam_v1(uuid,timestamptz,boolean)')) like '%current_user_is_staff()%pg_advisory_xact_lock%for update%Published exam periods overlap%',false) as publish_guards,
 coalesce(pg_get_functiondef(to_regprocedure('public.ejadwal_public_exam_schedule_v1(uuid,date,uuid,uuid,text)')) like '%status in (''PUBLISHED'',''FINALIZED'')%A date or specific schedule filter is required%',false) as scoped_read_guard,
 coalesce(pg_get_functiondef(to_regprocedure('public.ejadwal_public_exam_directory_v1(uuid)')) like '%status in (''PUBLISHED'',''FINALIZED'')%',false) as directory_guard,
 coalesce(pg_get_functiondef(to_regprocedure('public.ejadwal_public_exam_context_v1()')) like '%status in (''PUBLISHED'',''FINALIZED'')%',false) as context_guard,
 not exists(select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and c.relname in ('ejadwal_exam_events','ejadwal_exam_sessions','ejadwal_exam_rooms','ejadwal_exam_room_classes','ejadwal_exam_slots','ejadwal_exam_slot_subjects') and (not c.relrowsecurity or has_table_privilege('anon',c.oid,'SELECT'))) as anon_tables_private
)
select case when publish_exists and context_exists and directory_exists and schedule_exists and anon_publish_denied and staff_rpc_grant and public_read_grants and publish_guards and scoped_read_guard and directory_guard and context_guard and anon_tables_private then 'PASS' else 'FAIL' end as status, checks.* from checks;
