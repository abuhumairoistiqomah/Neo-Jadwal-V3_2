-- Read-only. Run as postgres in Supabase SQL Editor. Change all 2026-12-10 occurrences for another date.
BEGIN TRANSACTION READ ONLY;
SELECT CASE WHEN pg_get_functiondef(to_regprocedure('public.ejadwal_exam_log_day_v1(uuid,date)')) LIKE '%''RC3.3.1''%' THEN 'RC3.3.1 installed' ELSE 'OLD SQL / migration missing' END AS rpc_version;
   with snapshots as (
     select a.event_id,a.id,a.changed_at,a.action,v.part,v.old_slot,v.new_slot
     from public.ejadwal_exam_maintenance_audit a
     cross join lateral (values
       ('slot',a.before_data->'slot',a.after_data->'slot'),
       ('target',a.before_data->'target',a.after_data->'target'),
       ('source',a.before_data->'source',a.after_data->'source')
     ) v(part,old_slot,new_slot)
     where a.event_id in (select id from public.ejadwal_exam_events where deleted_at is null and status in ('PUBLISHED','FINALIZED') and date '2026-12-10' between date_start and date_end) and a.action in ('SLOT_SAVE','SLOT_DELETE','SLOT_SWAP')
       and ((a.action='SLOT_SWAP' and v.part in ('source','target')) or (a.action<>'SLOT_SWAP' and v.part='slot'))
       and (v.new_slot->>'exam_date')::date=date '2026-12-10'
       and v.new_slot->>'session_code'<>'HR'
   ), changes as (
     select event_id,id,changed_at,action,part,new_slot->>'session_code' as session,new_slot->>'room_code' as room,
       coalesce((new_slot->>'supervisor_no')::integer,1) as supervisor_no,
       case when old_slot->>'deleted_at' is null then nullif(old_slot->>'teacher_id','')::uuid end as original_id,
       case when new_slot->>'deleted_at' is null then nullif(new_slot->>'teacher_id','')::uuid end as replacement_id
     from snapshots
   ), ranked as (
     select q.*,
       row_number() over (partition by event_id,session,room,supervisor_no order by changed_at desc,id desc,part desc) as newest,
       first_value(original_id) over (partition by event_id,session,room,supervisor_no order by changed_at,id,part) as initial_id
     from changes q where original_id is distinct from replacement_id
   )
SELECT e.title,q.changed_at,q.action,q.session,q.room,q.supervisor_no,o.full_name AS previous_teacher,n.full_name AS audited_replacement,t.full_name AS current_effective_teacher,
 CASE WHEN q.newest<>1 THEN 'SUPERSEDED' WHEN q.replacement_id IS NULL THEN 'REMOVED' WHEN live.event_id IS NULL OR live.deleted_at IS NOT NULL THEN 'INACTIVE_SLOT' WHEN live.teacher_id IS DISTINCT FROM q.replacement_id THEN 'MASTER_MISMATCH' WHEN live.is_badal THEN 'ACTIVE_BADAL' WHEN live.leave_approved THEN 'APPROVED_LEAVE' WHEN live.effective_teacher_id IS DISTINCT FROM q.replacement_id THEN 'EFFECTIVE_MISMATCH' ELSE 'READY' END AS broadcast_status
FROM ranked q JOIN public.ejadwal_exam_events e ON e.id=q.event_id LEFT JOIN public.teachers o ON o.id=q.original_id LEFT JOIN public.teachers n ON n.id=q.replacement_id
LEFT JOIN public.ejadwal_exam_timed_slots_v1 live ON q.newest=1 AND (live.event_id,live.exam_date,live.session_code,live.room_code,live.supervisor_no)=(q.event_id,date '2026-12-10',q.session,q.room,q.supervisor_no)
LEFT JOIN public.teachers t ON t.id=live.effective_teacher_id
ORDER BY q.changed_at DESC,q.id DESC,q.part;
ROLLBACK;
