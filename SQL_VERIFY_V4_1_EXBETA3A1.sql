-- EX-BETA.3A.1: read-only installation verifier (postgres).
-- The previous EX-BETA.3A verifier expects obsolete identity conversion and must not be run after this migration.
do $$
declare f text; def text; rel text; role_name text;
begin
 if not exists(select 1 from pg_class where oid='public.ejadwal_exam_session_timing'::regclass and relrowsecurity) then raise exception 'Timing overlay RLS missing'; end if;
 foreach rel in array array['ejadwal_exam_session_timing','ejadwal_exam_timing_windows_v1','ejadwal_exam_timing_calendar_v1','ejadwal_exam_timed_slots_v1','ejadwal_exam_timed_controls_v1'] loop
  foreach role_name in array array['anon','authenticated'] loop
   if has_table_privilege(role_name,'public.'||rel,'SELECT') or has_table_privilege(role_name,'public.'||rel,'INSERT') or has_table_privilege(role_name,'public.'||rel,'UPDATE') or has_table_privilege(role_name,'public.'||rel,'DELETE') then raise exception 'Direct API access: % %',role_name,rel; end if;
  end loop;
 end loop;
 def:=pg_get_functiondef('public.ejadwal_exam_split_editor_v1(uuid,timestamptz,date,text,time,time,time,time,jsonb,boolean)'::regprocedure);
 if position('insert into public.ejadwal_exam_session_timing' in def)=0 or position('SESSION_TIMING_OVERLAY' in def)=0 or position('for update' in lower(def))=0 or position('ejadwal_exam_assert_split_v1' in def)=0 or position('Session has leave or Badal history' in def)>0 or position('update public.ejadwal_exam_slots' in def)>0 or position('update public.ejadwal_exam_sessions' in def)>0 then raise exception 'Identity-preserving timing RPC contract missing'; end if;
 if has_function_privilege('anon','public.ejadwal_exam_split_editor_v1(uuid,timestamptz,date,text,time,time,time,time,jsonb,boolean)','EXECUTE') or not has_function_privilege('authenticated','public.ejadwal_exam_split_editor_v1(uuid,timestamptz,date,text,time,time,time,time,jsonb,boolean)','EXECUTE') then raise exception 'Timing RPC grant mismatch'; end if;
 foreach f in array array['ejadwal_replace_exam_draft_data_v1(uuid,timestamptz,jsonb)','ejadwal_import_exam_dates_v1(uuid,timestamptz,jsonb,boolean,boolean)','ejadwal_exam_badal_write_v2(uuid,timestamptz,date,text,text,uuid,text,boolean,boolean,integer)','ejadwal_exam_control_write_v1(uuid,timestamptz,date,uuid,uuid,text,text,boolean)','ejadwal_exam_maintain_v1(uuid,timestamptz,text,jsonb)','ejadwal_publish_exam_v1(uuid,timestamptz,boolean)'] loop
  if position('ejadwal_exam_assert_split_v1' in pg_get_functiondef(('public.'||f)::regprocedure))=0 or has_function_privilege('anon',('public.'||f)::regprocedure,'EXECUTE') then raise exception 'Writer guard missing: %',f; end if;
 end loop;
 foreach f in array array['ejadwal_public_exam_schedule_v1(uuid,date,uuid,uuid,text)','ejadwal_exam_analytics_v1(uuid,date)','ejadwal_exam_badal_day_v1(uuid,date)'] loop
  if position('ejadwal_exam_timed_slots_v1' in pg_get_functiondef(('public.'||f)::regprocedure))=0 then raise exception 'Timed slots not used: %',f; end if;
 end loop;
 if position('timing_overlay_schema' in pg_get_functiondef('public.ejadwal_exam_edit_day_v1(uuid,date)'::regprocedure))=0 then raise exception 'Editor schema marker missing'; end if;
 if position('ejadwal_exam_room_timing_code_v1' in pg_get_viewdef('public.ejadwal_exam_effective_v1'::regclass))=0 then raise exception 'Effective leave scope missing'; end if;
 if public.ejadwal_exam_class_suffix_v1('UNKNOWN','07 AE 1 I','') is distinct from 'I' or public.ejadwal_exam_class_suffix_v1('UNKNOWN','07 AE 1 A','') is distinct from 'A' then raise exception 'Class detection mismatch'; end if;
end $$;
select 'PASS — EX-BETA.3A.1 schema and RPC contracts' as result;
