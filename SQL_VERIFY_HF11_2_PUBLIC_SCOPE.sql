-- HF11.2 read-only verifier. Run once after migration, before deploying frontend.
-- Output only aggregate counts/booleans; no private notes, contacts or task contents.
begin transaction read only;
with old as materialized (select public.ejadwal_public_schedule_snapshot_v4() p),
new as materialized (select public.ejadwal_public_schedule_scope_v5() p),
keys as (select jsonb_object_keys(p) k from old union select jsonb_object_keys(p) from new),
full_check as (
  select k, (select coalesce(jsonb_agg(v order by v),'[]') from jsonb_array_elements(old.p->k) v)
            is not distinct from
            (select coalesce(jsonb_agg(v order by v),'[]') from jsonb_array_elements(new.p->k) v)
            and old.p ? k and new.p ? k as ok,
         jsonb_array_length(old.p->k) old_count, jsonb_array_length(new.p->k) new_count
  from old cross join new cross join keys
), days as (
  select distinct d from (values ((now() at time zone 'Asia/Jakarta')::date),
    ((now() at time zone 'Asia/Jakarta')::date - 1),
    ((now() at time zone 'Asia/Jakarta')::date + 1),
    (date_trunc('week',now() at time zone 'Asia/Jakarta')::date),
    (date_trunc('week',now() at time zone 'Asia/Jakarta')::date + 4)) x(d)
), day_data as materialized (
  select d,public.ejadwal_public_schedule_scope_v5(d,d,true) p from days
), expected as materialized (
  select d, jsonb_build_object(
    'teachers',old.p->'teachers', 'classes',old.p->'classes', 'rooms','[]'::jsonb,
    'scheduleMaster',(select coalesce(jsonb_agg(v),'[]') from jsonb_array_elements(old.p->'scheduleMaster') v where (v->>'day_of_week')::int=extract(isodow from d)),
    'scheduleTeachers',(select coalesce(jsonb_agg(v),'[]') from jsonb_array_elements(old.p->'scheduleTeachers') v where v->>'schedule_id' in (select m->>'id' from jsonb_array_elements(old.p->'scheduleMaster') m where (m->>'day_of_week')::int=extract(isodow from d))),
    'scheduleIncidentals',(select coalesce(jsonb_agg(v),'[]') from jsonb_array_elements(old.p->'scheduleIncidentals') v where (v->>'schedule_date')::date=d),
    'incidentalTeacherOverrides',(select coalesce(jsonb_agg(v),'[]') from jsonb_array_elements(old.p->'incidentalTeacherOverrides') v where v->>'incidental_id' in (select i->>'id' from jsonb_array_elements(old.p->'scheduleIncidentals') i where (i->>'schedule_date')::date=d)),
    'academicEvents',(select coalesce(jsonb_agg(v),'[]') from jsonb_array_elements(old.p->'academicEvents') v where d between (v->>'date_start')::date and (v->>'date_end')::date),
    'coverageSlots',(select coalesce(jsonb_agg(v || jsonb_build_object('absent_teacher_whatsapp_e164',null,'substitute_teacher_whatsapp_e164',null)),'[]') from jsonb_array_elements(old.p->'coverageSlots') v where (v->>'schedule_date')::date=d),
    'learningTasks','[]'::jsonb,'taskResources','[]'::jsonb,'normalTeachingBlocks','[]'::jsonb
  ) p from days cross join old
), day_check as (
  select a.d, k, (select coalesce(jsonb_agg(v order by v),'[]') from jsonb_array_elements(a.p->k) v)
                  is not distinct from
                  (select coalesce(jsonb_agg(v order by v),'[]') from jsonb_array_elements(e.p->k) v)
                  and a.p ? k and e.p ? k as ok
  from day_data a join expected e using(d) cross join lateral (select jsonb_object_keys(a.p) k union select jsonb_object_keys(e.p)) keys
)
select
  case when (select bool_and(ok) from full_check) and (select bool_and(ok) from day_check)
    and has_function_privilege('anon','public.ejadwal_public_schedule_scope_v5(date,date,boolean)','EXECUTE')
    and has_function_privilege('authenticated','public.ejadwal_public_schedule_scope_v5(date,date,boolean)','EXECUTE')
    then 'PASS' else 'REVIEW' end as status,
  (select coalesce(jsonb_agg(k),'[]') from full_check where not ok) as full_mismatch_keys,
  (select coalesce(jsonb_agg(jsonb_build_object('date',d,'key',k)),'[]') from day_check where not ok) as leave_day_mismatches,
  (select count(*) from days) as tested_days,
  (select octet_length(p::text) from old) as v4_json_bytes,
  (select octet_length(p::text) from new) as v5_full_json_bytes,
  (select jsonb_agg(jsonb_build_object('date',d,'bytes',octet_length(p::text),'master_rows',jsonb_array_length(p->'scheduleMaster'),'coverage_rows',jsonb_array_length(p->'coverageSlots')) order by d) from day_data) as scoped_sizes,
  has_function_privilege('anon','public.ejadwal_public_schedule_scope_v5(date,date,boolean)','EXECUTE') as anon_can_execute,
  has_function_privilege('authenticated','public.ejadwal_public_schedule_scope_v5(date,date,boolean)','EXECUTE') as authenticated_can_execute;
commit;
