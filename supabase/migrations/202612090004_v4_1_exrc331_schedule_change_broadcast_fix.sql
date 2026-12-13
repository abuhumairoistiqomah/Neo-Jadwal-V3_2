-- EX-RC.3.3.1: never silently omit an effective reversal; expose projection status. No write path changes.
begin;
create or replace function public.ejadwal_exam_log_day_v1(p_event_id uuid,p_date date) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not (coalesce(public.current_user_is_staff(),false) or coalesce(public.current_user_has_role('EXAM_COMMITTEE'),false)) then raise exception 'Exam read access required' using errcode='42501'; end if;
 if not exists(select 1 from public.ejadwal_exam_events e where e.id=p_event_id and e.deleted_at is null and e.status in ('PUBLISHED','FINALIZED') and p_date between e.date_start and e.date_end) then raise exception 'Invalid exam date'; end if;
 return jsonb_build_object('event_id',p_event_id,'date',p_date,'updated_at',(select updated_at from public.ejadwal_exam_events where id=p_event_id),
 'schedule_change_projection','RC3.3.1',
 'schedule_changes',(
   with snapshots as (
     select a.id,a.changed_at,a.action,v.part,v.old_slot,v.new_slot
     from public.ejadwal_exam_maintenance_audit a
     cross join lateral (values
       ('slot',a.before_data->'slot',a.after_data->'slot'),
       ('target',a.before_data->'target',a.after_data->'target'),
       ('source',a.before_data->'source',a.after_data->'source')
     ) v(part,old_slot,new_slot)
     where a.event_id=p_event_id and a.action in ('SLOT_SAVE','SLOT_DELETE','SLOT_SWAP')
       and ((a.action='SLOT_SWAP' and v.part in ('source','target')) or (a.action<>'SLOT_SWAP' and v.part='slot'))
       and (v.new_slot->>'exam_date')::date=p_date
       and v.new_slot->>'session_code'<>'HR'
   ), changes as (
     select id,changed_at,action,part,new_slot->>'session_code' as session,new_slot->>'room_code' as room,
       coalesce((new_slot->>'supervisor_no')::integer,1) as supervisor_no,
       case when old_slot->>'deleted_at' is null then nullif(old_slot->>'teacher_id','')::uuid end as original_id,
       case when new_slot->>'deleted_at' is null then nullif(new_slot->>'teacher_id','')::uuid end as replacement_id
     from snapshots
   ), ranked as (
     select q.*,
       row_number() over (partition by session,room,supervisor_no order by changed_at desc,id desc,part desc) as newest,
       first_value(original_id) over (partition by session,room,supervisor_no order by changed_at,id,part) as initial_id
     from changes q where original_id is distinct from replacement_id
   )
   select coalesce(jsonb_agg(jsonb_build_object('id',q.id::text||':'||q.part,'changed_at',q.changed_at,'action',q.action,'session',q.session,'room',q.room,'supervisor_no',q.supervisor_no,
       'original',case when q.original_id is not null then coalesce(o.full_name,q.original_id::text) end,
       'replacement',case when q.replacement_id is not null then coalesce(n.full_name,q.replacement_id::text) end,
       'broadcast_status',case
         when q.newest<>1 then 'SUPERSEDED'
         when q.replacement_id is null then 'REMOVED'
         when live.event_id is null or live.deleted_at is not null then 'INACTIVE_SLOT'
         when live.teacher_id is distinct from q.replacement_id then 'MASTER_MISMATCH'
         when live.is_badal then 'ACTIVE_BADAL'
         when live.leave_approved then 'APPROVED_LEAVE'
         when live.effective_teacher_id is distinct from q.replacement_id then 'EFFECTIVE_MISMATCH'
         else 'READY' end)
       || case when q.newest=1 and q.replacement_id is not null
         and live.deleted_at is null and live.teacher_id=q.replacement_id and live.effective_teacher_id=q.replacement_id
         and not live.is_badal and not live.leave_approved then jsonb_build_object(
         'broadcast',jsonb_build_object('original',case when q.initial_id is not null and q.initial_id is distinct from q.replacement_id then coalesce(i.full_name,q.initial_id::text) when q.original_id is not null then coalesce(o.full_name,q.original_id::text) end,
           'timing_code',live.timing_code,'start_time',live.start_time,'end_time',live.end_time,
           'subjects',(select coalesce(jsonb_agg(jsonb_build_object('class_name',c.display_name,'subject',p.subject) order by c.display_name,p.class_id),'[]'::jsonb)
             from public.ejadwal_exam_slot_subjects p join public.classes c on c.id=p.class_id
             where (p.event_id,p.exam_date,p.session_code,p.room_code)=(p_event_id,p_date,q.session,q.room))))
         else '{}'::jsonb end
       order by q.changed_at desc,q.id desc,q.part),'[]'::jsonb)
   from ranked q left join public.teachers o on o.id=q.original_id left join public.teachers n on n.id=q.replacement_id
   left join public.teachers i on i.id=q.initial_id
   left join public.ejadwal_exam_timed_slots_v1 live on q.newest=1
     and (live.event_id,live.exam_date,live.session_code,live.room_code,live.supervisor_no)=(p_event_id,p_date,q.session,q.room,q.supervisor_no)
   where q.original_id is distinct from q.replacement_id
 ),
 'leaves',(select coalesce(jsonb_agg(jsonb_build_object('id',l.id,'record',jsonb_build_object('id',l.id,'teacher_id',l.teacher_id,'teacher_name',t.full_name,'exam_date',l.exam_date,'session_codes',l.session_codes,'category',l.category,'reason',l.reason,'status',l.status,'created_at',l.created_at,'updated_at',l.updated_at,'decided_at',l.decided_at,'decision_note',l.decision_note,'duties','[]'::jsonb),'name',t.full_name,'phone',t.whatsapp_e164,'sessions',l.session_codes,'status',l.status,'reason',l.reason,'deleted',l.deleted_at is not null) order by l.created_at desc,l.id),'[]'::jsonb) from public.ejadwal_exam_leave_requests l join public.teachers t on t.id=l.teacher_id where l.event_id=p_event_id and l.exam_date=p_date),
 'badal',(select coalesce(jsonb_agg(jsonb_build_object('session',b.session_code,'timing_code',public.ejadwal_exam_room_timing_code_v1(b.event_id,b.exam_date,b.session_code,b.room_code),'start_time',coalesce(w.start_time,j.start_time),'end_time',coalesce(w.end_time,j.end_time),'room',b.room_code,'supervisor_no',b.supervisor_no,'original',o.full_name,'substitute',t.full_name,'gender',coalesce(t.gender::text,'UNKNOWN'),'subjects',(select coalesce(jsonb_agg(jsonb_build_object('class_name',c.display_name,'subject',p.subject) order by c.display_name,p.class_id),'[]'::jsonb) from public.ejadwal_exam_slot_subjects p join public.classes c on c.id=p.class_id where (p.event_id,p.exam_date,p.session_code,p.room_code)=(b.event_id,b.exam_date,b.session_code,b.room_code)),'phone',t.whatsapp_e164,'original_phone',o.whatsapp_e164,'note',b.note,'deleted',b.deleted_at is not null,'waiting',coalesce(s.leave_approved,true)) order by b.session_code,b.room_code,b.supervisor_no),'[]'::jsonb) from public.ejadwal_exam_badal b join public.teachers t on t.id=b.substitute_id join public.ejadwal_exam_effective_v1 s using(event_id,exam_date,session_code,room_code,supervisor_no) join public.ejadwal_exam_sessions j using(event_id,exam_date,session_code) left join public.ejadwal_exam_timing_windows_v1 w on (w.event_id,w.exam_date,w.timing_code)=(b.event_id,b.exam_date,public.ejadwal_exam_room_timing_code_v1(b.event_id,b.exam_date,b.session_code,b.room_code)) left join public.teachers o on o.id=s.teacher_id where b.event_id=p_event_id and b.exam_date=p_date));
end $$;
revoke all on function public.ejadwal_exam_log_day_v1(uuid,date) from public,anon,authenticated;
grant execute on function public.ejadwal_exam_log_day_v1(uuid,date) to authenticated;
commit;
