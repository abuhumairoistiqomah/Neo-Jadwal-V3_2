-- Read-only structural verifier. Not an end-to-end transaction test.
with f as (select
 pg_get_functiondef('public.ejadwal_exam_badal_write_v1(uuid,timestamptz,date,text,text,uuid,text,boolean,boolean)'::regprocedure) w,
 pg_get_functiondef('public.ejadwal_exam_badal_day_v1(uuid,date)'::regprocedure) d,
 pg_get_functiondef('public.ejadwal_public_exam_schedule_v1(uuid,date,uuid,uuid,text)'::regprocedure) r,
 pg_get_functiondef('public.ejadwal_exam_maintain_v1(uuid,timestamptz,text,jsonb)'::regprocedure) m), checks as (select
 (select relrowsecurity from pg_class where oid='public.ejadwal_exam_badal'::regclass) as rls,
 not has_table_privilege('anon','public.ejadwal_exam_badal','SELECT') and not has_table_privilege('authenticated','public.ejadwal_exam_badal','SELECT') and not has_table_privilege('anon','public.ejadwal_exam_effective_v1','SELECT') and not has_table_privilege('authenticated','public.ejadwal_exam_effective_v1','SELECT') as private_data,
 not has_function_privilege('anon','public.ejadwal_exam_badal_write_v1(uuid,timestamptz,date,text,text,uuid,text,boolean,boolean)','EXECUTE') and not has_function_privilege('anon','public.ejadwal_exam_badal_day_v1(uuid,date)','EXECUTE') and has_function_privilege('authenticated','public.ejadwal_exam_badal_write_v1(uuid,timestamptz,date,text,text,uuid,text,boolean,boolean)','EXECUTE') and has_function_privilege('authenticated','public.ejadwal_exam_badal_day_v1(uuid,date)','EXECUTE') as grants_ok,
 position('current_user_is_staff()' in w)>0 and position('current_user_is_staff()' in d)>0 and position('for update' in lower(w))>0 and position('p_expected_updated_at' in w)>0 as staff_lock,
 position('Substitute unavailable due to leave' in w)>0 and position('Substitute already assigned' in w)>0 and position('Original teacher is assigned elsewhere' in w)>0 as conflict_guards,
 position('original_teacher_id' in r)>0 and position('effective_teacher_id' in r)>0 and position('is_badal' in r)>0 as public_projection,
 position('Active Badal; archive or edit Badal first' in m)>0 and position('Teacher already assigned as Badal' in m)>0 and position('Confirm session time change with active leave' in m)>0 as maintenance_guards,
 position('before_data,after_data' in w)>0 and position('set deleted_at=clock_timestamp()' in w)>0 as audit_archive,
 to_regclass('public.ex04a_badal_once') is not null as unique_index,
 not exists(select 1 from public.ejadwal_exam_effective_v1 s where s.deleted_at is null and s.effective_teacher_id is not null group by s.event_id,s.exam_date,s.session_code,s.effective_teacher_id having count(*)>1) as no_double_booking
 from f)
select case when rls and private_data and grants_ok and staff_lock and conflict_guards and public_projection and maintenance_guards and audit_archive and unique_index and no_double_booking then 'PASS' else 'FAIL' end as status,* from checks;
