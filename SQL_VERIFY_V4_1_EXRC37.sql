-- Read only; all booleans should be true.
with p as (select to_regprocedure('public.ejadwal_swap_dated_teachers_v1(date,jsonb)') f), d as (select f,pg_get_functiondef(f) def from p)
select f is not null as installed,
 coalesce((select prosecdef from pg_proc where oid=f),false) as security_definer,
 coalesce(has_function_privilege('authenticated',f,'EXECUTE') and not has_function_privilege('anon',f,'EXECUTE'),false) as role_grants,
 coalesce(strpos(def,'ADMIN_REQUIRED')>0 and strpos(def,'STALE_OR_INVALID_SWAP_TEAM')>0 and strpos(def,'STALE_SWAP_SLOT')>0,false) as auth_and_stale_guard,
 coalesce(strpos(def,'pg_advisory_xact_lock')>0 and strpos(def,'SCHEDULE_DATED_TEACHER_SWAP')>0 and strpos(def,'array_replace')>0,false) as transaction_and_audit,
 coalesce(def !~* '(update|insert into|delete from)[[:space:]]+public\.schedule_master([[:space:](]|$)',false) as master_not_written,
 to_regprocedure('public.ejadwal_publish_dated_schedule_import_v2(jsonb,jsonb,text,boolean)') is not null as prior_importer,
 to_regprocedure('public.ejadwal_upsert_schedule_incidental_session_v3(jsonb,date,text,text,text,boolean,text,uuid[],text[],text,text,text,time without time zone,time without time zone,boolean)') is not null as prior_editor
from d;
