-- HF7.3 READ-ONLY TRACE — run in Supabase SQL Editor (staging).
-- Adjust the date/teacher below to match the failed request. Screenshot
-- date is not completely visible; 2026-11-11 is an example only.
-- No inserts, updates, secrets or schema changes.
with params as (
  select 'YUSRIL IZA MAHENDRA'::text as teacher_name,
         date '2026-11-11' as schedule_date,
         3::smallint as period
), teacher as (
  select t.id,t.full_name from public.teachers t cross join params p
  where t.is_active = true
    and (lower(trim(t.full_name)) = lower(trim(p.teacher_name))
      or lower(trim(coalesce(t.legacy_name,''))) = lower(trim(p.teacher_name)))
  order by case when lower(trim(t.full_name))=lower(trim(p.teacher_name)) then 0 else 1 end
  limit 1
), class_slots as (
 select c.id as class_id,c.display_name as class_name,
        sm.id as master_id,sm.subject as master_subject,
        si.id as incidental_id,si.kind as incidental_kind
 from public.classes c cross join params p
 left join lateral (
   select x.id,x.subject from public.schedule_master x
   where x.class_id=c.id and x.day_of_week=extract(isodow from p.schedule_date)::smallint
      and x.period=p.period and x.is_active=true and x.deleted_at is null
   order by x.id limit 1
 ) sm on true
 left join lateral (
   select x.id,x.kind from public.schedule_incidentals x
   where x.class_id=c.id and x.schedule_date=p.schedule_date
     and x.period=p.period and x.deleted_at is null
   order by x.updated_at desc,x.id limit 1
 ) si on true
 where c.is_active=true and (sm.id is not null or si.id is not null)
), flags as (
 select cs.*,
  exists (select 1 from public.schedule_incidental_teacher_overrides ito
      where ito.incidental_id=cs.incidental_id) as has_dated_team_override,
  exists (select 1 from public.schedule_master_teachers smt cross join teacher t
      where smt.schedule_id=cs.master_id and
        (smt.teacher_id=t.id or (smt.teacher_id is null and
        lower(trim(coalesce(smt.teacher_name_snapshot,'')))=lower(trim(t.full_name))))) as master_contains_teacher,
  exists (select 1 from public.schedule_incidental_teacher_overrides ito cross join teacher t
      where ito.incidental_id=cs.incidental_id and ito.action='SET' and
        (ito.teacher_id=t.id or (ito.teacher_id is null and
        lower(trim(coalesce(ito.teacher_name_snapshot,'')))=lower(trim(t.full_name))))) as dated_override_contains_teacher
 from class_slots cs
)
select p.teacher_name,p.schedule_date,p.period,f.class_name,f.master_subject,f.incidental_kind,
       f.has_dated_team_override,f.master_contains_teacher,f.dated_override_contains_teacher,
       case when f.has_dated_team_override then f.dated_override_contains_teacher
         else f.master_contains_teacher end as expected_effective_teacher,
       public.ejadwal_teacher_scheduled_for_leave_slot(t.id,p.schedule_date,f.class_id,p.period)
         as current_validator_says_teaching
from flags f cross join params p cross join teacher t
where f.master_contains_teacher or f.dated_override_contains_teacher
order by f.class_name;

-- The aggregate validator that raises FREE_PERIOD_HAS_TEACHING:
with params as (
  select 'YUSRIL IZA MAHENDRA'::text as teacher_name,
         date '2026-11-11' as schedule_date,
         3::smallint as period
)
select t.full_name,p.schedule_date,p.period,
       public.ejadwal_teacher_has_active_teaching_at_period(t.id,p.schedule_date,p.period)
         as server_sees_active_teaching
from public.teachers t cross join params p
where t.is_active = true
  and (lower(trim(t.full_name))=lower(trim(p.teacher_name))
    or lower(trim(coalesce(t.legacy_name,'')))=lower(trim(p.teacher_name)))
order by t.full_name;
