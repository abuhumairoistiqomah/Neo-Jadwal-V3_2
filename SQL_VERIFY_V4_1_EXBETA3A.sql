-- EX-BETA.3A read-only verifier. Run as postgres after migration.
-- Checks installed contracts and pure compatibility; not a replacement for UAT.
do $$
declare fn text; def text;
begin
 if not exists(select 1 from pg_constraint c where c.conrelid='public.ejadwal_exam_sessions'::regclass and c.conname='ejadwal_exam_sessions_session_code_check' and position('[IA]?' in pg_get_constraintdef(c.oid))>0) then raise exception 'Split session check missing'; end if;
 if public.ejadwal_exam_group_v1('S2I')<>'IKHWAN' or public.ejadwal_exam_group_v1('S2A')<>'AKHWAT' or public.ejadwal_exam_group_v1('S2')<>'SHARED' then raise exception 'Group identity mismatch'; end if;
 if not public.ejadwal_exam_sessions_compatible_v1('S1A','08:00','09:45','S1I','08:00','10:00') then raise exception 'Opposite group overlap should be allowed'; end if;
 if public.ejadwal_exam_sessions_compatible_v1('S1I','08:00','10:00','S2I','09:45','11:05') then raise exception 'Same group overlap must block'; end if;
 if public.ejadwal_exam_sessions_compatible_v1('S1','08:00','10:00','S1A','10:00','11:20') then raise exception 'Shared and split same logical number must block'; end if;
 if not public.ejadwal_exam_sessions_compatible_v1('S1I','08:00','10:00','S2I','10:00','11:20') then raise exception 'Adjacent intervals should be allowed'; end if;
 if not public.ejadwal_exam_codes_overlap_v1('00000000-0000-0000-0000-000000000000','2026-12-07',array['S1'],array['S1']) then raise exception 'Legacy exact leave matching broken'; end if;
 if public.ejadwal_exam_codes_overlap_v1('00000000-0000-0000-0000-000000000000','2026-12-07',array['S1'],array['S2']) then raise exception 'Legacy different sessions incorrectly match'; end if;
 foreach fn in array array['ejadwal_replace_exam_draft_data_v1(uuid,timestamptz,jsonb)','ejadwal_import_exam_dates_v1(uuid,timestamptz,jsonb,boolean,boolean)','ejadwal_exam_badal_write_v2(uuid,timestamptz,date,text,text,uuid,text,boolean,boolean,integer)','ejadwal_exam_control_write_v1(uuid,timestamptz,date,uuid,uuid,text,text,boolean)','ejadwal_exam_maintain_v1(uuid,timestamptz,text,jsonb)','ejadwal_publish_exam_v1(uuid,timestamptz,boolean)'] loop
  def:=pg_get_functiondef(('public.'||fn)::regprocedure);
  if position('ejadwal_exam_assert_split_v1' in def)=0 then raise exception 'Missing split guard: %',fn; end if;
  if has_function_privilege('anon',('public.'||fn)::regprocedure,'EXECUTE') then raise exception 'Anonymous mutation permission: %',fn; end if;
 end loop;
 if has_function_privilege('authenticated','public.ejadwal_exam_assert_split_v1(uuid,date[])','EXECUTE') or has_function_privilege('anon','public.ejadwal_exam_assert_split_v1(uuid,date[])','EXECUTE') then raise exception 'Internal guard exposed'; end if;
 if position('ejadwal_exam_codes_overlap_v1' in pg_get_viewdef('public.ejadwal_exam_effective_v1'::regclass))=0 then raise exception 'Effective leave overlap missing'; end if;
 if position('ejadwal_exam_codes_overlap_v1' in pg_get_functiondef('public.ejadwal_exam_badal_day_v1(uuid,date)'::regprocedure))=0 then raise exception 'Availability overlap missing'; end if;
 if position('start_time' in pg_get_functiondef('public.ejadwal_exam_log_day_v1(uuid,date)'::regprocedure))=0 then raise exception 'Broadcast times missing'; end if;
 if public.ejadwal_exam_class_suffix_v1('UNKNOWN','07 AE 1 I','') is distinct from 'I' or public.ejadwal_exam_class_suffix_v1('UNKNOWN','12 MQ AKHWAT','') is distinct from 'A' or public.ejadwal_exam_class_suffix_v1('IKHWAN','07 AE 1 A','') is not null then raise exception 'Class suffix inference mismatch'; end if;
 if public.ejadwal_exam_area_suffix_v1('Lantai 2 Ikhwan') is distinct from 'I' or public.ejadwal_exam_area_suffix_v1('Lantai 2') is not null then raise exception 'Area suffix inference mismatch'; end if;
 if has_function_privilege('anon','public.ejadwal_exam_split_editor_v1(uuid,timestamptz,date,text,time,time,time,time,jsonb,boolean)','EXECUTE') or not has_function_privilege('authenticated','public.ejadwal_exam_split_editor_v1(uuid,timestamptz,date,text,time,time,time,time,jsonb,boolean)','EXECUTE') then raise exception 'Split editor grant mismatch'; end if;
 if has_function_privilege('authenticated','public.ejadwal_exam_retain_split_import_v1(uuid,jsonb)','EXECUTE') then raise exception 'Internal import helper exposed'; end if;
 if position('Session has leave or Badal history' in pg_get_functiondef('public.ejadwal_exam_split_editor_v1(uuid,timestamptz,date,text,time,time,time,time,jsonb,boolean)'::regprocedure))=0 then raise exception 'History guard missing'; end if;
 if position('ejadwal_exam_retain_split_import_v1' in pg_get_functiondef('public.ejadwal_import_exam_dates_v1(uuid,timestamptz,jsonb,boolean,boolean)'::regprocedure))=0 then raise exception 'Import preservation missing'; end if;
end $$;
select 'PASS — EX-BETA.3A editor split-session schema and RPC contracts' as result;
