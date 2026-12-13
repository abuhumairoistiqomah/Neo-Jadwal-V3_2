-- Read-only verification; run only after EX01B migration succeeds.
with tables(name) as (values ('ejadwal_exam_sessions'),('ejadwal_exam_rooms'),('ejadwal_exam_room_classes'),('ejadwal_exam_slots'),('ejadwal_exam_slot_subjects')),
checks as (select
  (select count(*) from tables t join pg_class c on c.oid=to_regclass('public.'||t.name) where c.relrowsecurity)=5 as rls_all,
  (select bool_and(not has_table_privilege('anon','public.'||name,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') and not has_table_privilege('authenticated','public.'||name,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')) from tables) as tables_private,
  not has_function_privilege('anon','public.ejadwal_replace_exam_draft_data_v1(uuid,timestamptz,jsonb)','EXECUTE') and not has_function_privilege('anon','public.ejadwal_exam_draft_summary_v1(uuid)','EXECUTE') as anon_rpc_denied,
  has_function_privilege('authenticated','public.ejadwal_replace_exam_draft_data_v1(uuid,timestamptz,jsonb)','EXECUTE') and has_function_privilege('authenticated','public.ejadwal_exam_draft_summary_v1(uuid)','EXECUTE') as authenticated_rpc_grants,
  (select count(*) from pg_proc where oid in (to_regprocedure('public.ejadwal_replace_exam_draft_data_v1(uuid,timestamptz,jsonb)'),to_regprocedure('public.ejadwal_exam_draft_summary_v1(uuid)')) and prosecdef and prosrc like '%current_user_is_staff%')=2 as staff_guards,
  exists(select 1 from pg_proc where oid=to_regprocedure('public.ejadwal_replace_exam_draft_data_v1(uuid,timestamptz,jsonb)') and prosrc like '%for update%' and prosrc like '%p_expected_updated_at%' and prosrc like '%DRAFT%') as draft_lock,
  exists(select 1 from pg_index where indexrelid=to_regclass('public.ex01b_teacher_once_per_session') and indisunique and indisvalid and indpred is not null) as teacher_unique,
  exists(select 1 from pg_trigger where tgrelid='public.ejadwal_exam_events'::regclass and tgname='ex01b_guard_event_dates' and tgenabled in ('O','A')) as date_guard,
  not exists(select 1 from public.ejadwal_exam_sessions s join public.ejadwal_exam_events e on e.id=s.event_id where s.exam_date not between e.date_start and e.date_end) as dates_valid,
  not exists(select 1 from public.ejadwal_exam_sessions a join public.ejadwal_exam_sessions b on b.event_id=a.event_id and b.exam_date=a.exam_date and b.session_code>a.session_code and a.start_time<b.end_time and b.start_time<a.end_time) as no_session_overlap,
  not exists(select 1 from public.ejadwal_exam_slots s where s.session_code<>'HR' and not exists(select 1 from public.ejadwal_exam_slot_subjects p where (p.event_id,p.exam_date,p.session_code,p.room_code)=(s.event_id,s.exam_date,s.session_code,s.room_code))) as slots_have_subjects
)
select case when rls_all and tables_private and anon_rpc_denied and authenticated_rpc_grants and staff_guards and draft_lock and teacher_unique and date_guard and dates_valid and no_session_overlap and slots_have_subjects then 'PASS' else 'FAIL' end status, * from checks;
