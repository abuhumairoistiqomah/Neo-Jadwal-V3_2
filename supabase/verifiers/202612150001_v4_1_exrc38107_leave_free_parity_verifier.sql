-- READ ONLY. Run before and after migration. SQL Editor as DB owner.
-- Screenshot teacher; check both incidental dates because screenshot does not show date.
BEGIN READ ONLY;
SELECT to_regprocedure('public.ejadwal_leave_day_assignments_v1(text,date)') IS NOT NULL AS new_projection_installed,
 position('if v_has_teacher_override then' in pg_get_functiondef('public.ejadwal_teacher_scheduled_for_leave_slot(uuid,date,uuid,smallint)'::regprocedure))>0 AS full_team_replacement_installed;
WITH target AS (SELECT id,full_name FROM public.teachers WHERE is_active AND full_name ILIKE '%KHOIRUDDIN AKMAL%'), dates AS (SELECT unnest(ARRAY[date '2026-12-14',date '2026-12-15']) AS dt),
 candidates AS (
 SELECT t.id AS teacher_id,t.full_name,d.dt,c.id AS class_id,c.display_name,
   ARRAY(SELECT sm.id FROM public.schedule_master sm WHERE sm.class_id=c.id AND sm.day_of_week=extract(isodow FROM d.dt)::smallint AND sm.period=3 AND sm.is_active AND sm.deleted_at IS NULL) AS master_ids,
   ARRAY(SELECT si.id FROM public.schedule_incidentals si WHERE si.class_id=c.id AND si.schedule_date=d.dt AND si.period=3 AND si.deleted_at IS NULL ORDER BY si.updated_at DESC,si.id) AS incidental_ids
 FROM target t CROSS JOIN dates d CROSS JOIN public.classes c WHERE c.is_active
), trace AS (
 SELECT x.*,
   ARRAY(SELECT coalesce(t.full_name,mt.teacher_name_snapshot) FROM public.schedule_master_teachers mt LEFT JOIN public.teachers t ON t.id=mt.teacher_id WHERE mt.schedule_id=ANY(x.master_ids) ORDER BY mt.schedule_id,mt.position) AS master_team,
   ARRAY(SELECT o.action||':'||coalesce(t.full_name,o.teacher_name_snapshot,'') FROM public.schedule_incidental_teacher_overrides o LEFT JOIN public.teachers t ON t.id=o.teacher_id WHERE o.incidental_id=x.incidental_ids[1] ORDER BY o.position) AS latest_dated_team,
   ARRAY(SELECT ae.event_name FROM public.academic_events ae WHERE ae.status='ACTIVE' AND x.dt BETWEEN ae.date_start AND ae.date_end AND (ae.scope='ALL' OR ae.class_id=x.class_id) AND (ae.period_start IS NULL OR 3 BETWEEN ae.period_start AND ae.period_end)) AS calendar,
   public.ejadwal_teacher_scheduled_for_leave_slot(x.teacher_id,x.dt,x.class_id,3::smallint) AS class_validator,
   public.ejadwal_teacher_has_active_teaching_at_period(x.teacher_id,x.dt,3::smallint) AS jp_validator
 FROM candidates x
)
SELECT full_name,dt,display_name,master_team,latest_dated_team,calendar,cardinality(incidental_ids) AS active_incidental_count,class_validator,jp_validator
FROM trace WHERE class_validator OR EXISTS(SELECT 1 FROM unnest(master_team||latest_dated_team) n WHERE n ILIKE '%KHOIRUDDIN AKMAL%') ORDER BY dt,display_name;
-- If no target appears, inspect the spelling in teachers first.
SELECT t.full_name,d.dt,public.ejadwal_teacher_has_active_teaching_at_period(t.id,d.dt,3::smallint) AS jp3_has_teaching
FROM public.teachers t CROSS JOIN (VALUES(date '2026-12-14'),(date '2026-12-15')) d(dt) WHERE t.is_active AND t.full_name ILIKE '%KHOIRUDDIN AKMAL%';
-- Post-migration access check (NULL until projection exists).
SELECT has_function_privilege('anon',to_regprocedure('public.ejadwal_leave_day_assignments_v1(text,date)'),'EXECUTE') AS anon_can_read_projection,
  NOT has_function_privilege('anon','public.ejadwal_teacher_scheduled_for_leave_slot(uuid,date,uuid,smallint)','EXECUTE') AS internal_slot_validator_private,
  NOT has_function_privilege('anon','public.ejadwal_submit_public_leave_request(text,date,text,text,text,jsonb)','EXECUTE') AS raw_submit_private;
COMMIT;
