-- Read-only structural verifier; no edits, no data writes. Runtime behavior still requires staging UAT.
with fn as (
  select to_regprocedure('public.ejadwal_update_schedule_master_v4(uuid[],uuid,smallint,smallint,time without time zone,time without time zone,text,text,boolean,text,uuid[],text[],text,boolean)') as oid
), src as (
  select oid, case when oid is not null then pg_get_functiondef(oid) else '' end as body from fn
), checks as (
  select
    oid is not null as rpc_exists,
    coalesce(position('v_shared_ids uuid[]' in body)>0 and position('shared_room_schedule_ids' in body)>0,false) as shared_session_logic,
    coalesce(position('sm.start_time is not distinct from p_start_time' in body)>0 and position('sm.end_time is not distinct from p_end_time' in body)>0 and position('array_agg(distinct x.teacher_id order by x.teacher_id)' in body)>0,false) as exact_clock_and_team,
    coalesce(position('CLASS_SLOT_CONFLICT' in body)>0 and position('ROOM_SLOT_CONFLICT' in body)>0 and position('TEACHER_SLOT_CONFLICT_CONFIRM_REQUIRED' in body)>0,false) as original_conflict_guards,
    coalesce(position('ADMIN_REQUIRED' in body)>0 and position('SCHEDULE_MASTER_QUICK_EDIT' in body)>0,false) as auth_and_audit,
    coalesce(not has_function_privilege('anon',oid,'EXECUTE'),false) as anon_denied,
    coalesce(has_function_privilege('authenticated',oid,'EXECUTE'),false) as authenticated_grant
  from src
)
select case when rpc_exists and shared_session_logic and exact_clock_and_team and original_conflict_guards and auth_and_audit and anon_denied and authenticated_grant then 'PASS' else 'FAIL' end as status, * from checks;
