-- EX-RC.3.8: Atomic dated draft, no recurring master mutation.
begin;
create or replace function public.ejadwal_publish_weekly_draft_v1(p_changes jsonb,p_version jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); batch text:='DATED-IMPORT-'||gen_random_uuid()::text; r record; inserted int:=0; archived int:=0; suppressed int:=0; before_j jsonb; scope_j jsonb; affected jsonb; previous_markers jsonb; p_rows jsonb; p_clear_slots jsonb;
begin
 if actor is null or not coalesce(public.current_user_has_role('ADMIN'),false) then raise exception 'ADMIN required' using errcode='42501'; end if;
 if jsonb_typeof(p_changes) is distinct from 'array' or jsonb_array_length(p_changes)=0 or exists(select 1 from jsonb_to_recordset(p_changes) as a(clear boolean) where a.clear is null) then raise exception 'Invalid weekly draft'; end if;
 select coalesce(jsonb_agg(v) filter(where not (v->>'clear')::boolean),'[]'::jsonb),coalesce(jsonb_agg(v) filter(where (v->>'clear')::boolean),'[]'::jsonb) into p_rows,p_clear_slots from jsonb_array_elements(p_changes) v;
 affected := p_rows || p_clear_slots;
 if jsonb_array_length(affected)=0 then raise exception 'Empty import' using errcode='22023'; end if;
 if exists(select 1 from jsonb_to_recordset(p_clear_slots) as a(schedule_date date,class_id uuid,period smallint) where a.schedule_date is null or a.class_id is null or a.period is null or a.period not between 0 and 6 or not exists(select 1 from public.classes c where c.id=a.class_id and c.is_active)) then raise exception 'Invalid clear slot' using errcode='22023'; end if;
 -- Prevent concurrent date/slot writers; consistent date/JP ordering. Scope is exact class/date pairs.
 for r in select distinct a.schedule_date,g.period from jsonb_to_recordset(affected) as a(schedule_date date) cross join generate_series(0,6) as g(period) order by a.schedule_date,g.period loop
  if r.schedule_date is null then raise exception 'Missing date'; end if;
  perform pg_advisory_xact_lock(hashtext(r.schedule_date::text||':'||r.period::text));
 end loop;
 -- Serialize writes which do not use the existing per-slot advisory lock, including legacy imports.
 lock table public.schedule_incidentals in share row exclusive mode;
 lock table public.schedule_incidental_teacher_overrides in share row exclusive mode;
 lock table public.academic_events in share row exclusive mode;
 -- Freeze underlying data used by the verified client snapshot. No master writes.
 lock table public.schedule_master, public.schedule_master_teachers, public.teachers, public.classes, public.rooms, public.coverage_slots in share mode;
 if p_version is null or public.ejadwal_schedule_read_versions_v1() is distinct from p_version then raise exception 'STALE_WEEKLY_DRAFT — Muat ulang jadwal sebelum mengedit kembali'; end if;
 if exists(select 1 from jsonb_to_recordset(p_rows) as a(schedule_date date,class_id uuid,period smallint,start_time time,end_time time,subject text,class_mode text,teacher_ids uuid[],room_id text,special_note text,reason text) where a.schedule_date is null or a.class_id is null or a.period is null or a.period not between 0 and 6 or a.start_time is null or a.end_time is null or a.start_time>=a.end_time or nullif(btrim(a.subject),'') is null or a.class_mode is null or a.class_mode not in ('NORMAL','COMBINED','ALTERNATING') or (a.room_id is not null and not exists(select 1 from public.rooms rm where rm.id=a.room_id)) or coalesce(cardinality(a.teacher_ids),0) not between 1 and 6 or array_position(a.teacher_ids,null) is not null or cardinality(a.teacher_ids)<>(select count(distinct t) from unnest(a.teacher_ids) t) or not exists(select 1 from public.classes c where c.id=a.class_id and c.is_active) or exists(select 1 from unnest(a.teacher_ids) t(id) where not exists(select 1 from public.teachers q where q.id=t.id and q.is_active))) then raise exception 'Invalid class, period, time, subject or teacher team' using errcode='22023'; end if;
 if exists(select 1 from jsonb_to_recordset(affected) as a(schedule_date date,class_id uuid,period smallint) group by a.schedule_date,a.class_id,a.period having count(*)>1) then raise exception 'Duplicate class/date/JP' using errcode='22023'; end if;
 if exists(with x as materialized (select * from jsonb_to_recordset(p_rows) as a(schedule_date date,class_id uuid,period smallint,start_time time,end_time time,subject text,class_mode text,teacher_ids uuid[],room_id text,special_note text,reason text)) select 1 from x a join x b on a.schedule_date=b.schedule_date and a.start_time<b.end_time and b.start_time<a.end_time and (a.class_id,a.period)<(b.class_id,b.period) where a.class_id=b.class_id or (a.teacher_ids&&b.teacher_ids and not(a.class_mode='COMBINED' and b.class_mode='COMBINED' and a.period=b.period and a.start_time=b.start_time and a.end_time=b.end_time and lower(btrim(a.subject))=lower(btrim(b.subject)) and a.teacher_ids@>b.teacher_ids and b.teacher_ids@>a.teacher_ids))) then raise exception 'Teacher/class interval conflict inside weekly draft' using errcode='22023'; end if;
 -- The normal-mode import does not change exam periods. An overlapping published
 -- exam can still control automatic mode; the preview explicitly warns staff.
 -- Archive ONLY old incidentals in explicitly reviewed date/class scope. Include teacher overrides in audit.
 select coalesce(jsonb_agg(jsonb_build_object('row',to_jsonb(si),'teachers',coalesce((select jsonb_agg(to_jsonb(t) order by t.position) from public.schedule_incidental_teacher_overrides t where t.incidental_id=si.id),'[]'::jsonb))),'[]'::jsonb) into before_j from public.schedule_incidentals si where si.deleted_at is null and exists(select 1 from jsonb_to_recordset(affected) as a(schedule_date date,class_id uuid,period smallint) where (a.schedule_date,a.class_id,a.period)=(si.schedule_date,si.class_id,si.period));
 update public.schedule_incidentals si set deleted_at=clock_timestamp(),deleted_by=actor,updated_at=clock_timestamp() where si.deleted_at is null and exists(select 1 from jsonb_to_recordset(affected) as a(schedule_date date,class_id uuid,period smallint) where (a.schedule_date,a.class_id,a.period)=(si.schedule_date,si.class_id,si.period));
 get diagnostics archived=row_count;
 -- Existing import-generated cancellations only, leaving unrelated calendar events intact.
 perform set_config('ejadwal.calendar_bulk_mode','on',true);
 select coalesce(jsonb_agg(to_jsonb(ae)),'[]'::jsonb) into previous_markers from public.academic_events ae where ae.status='ACTIVE' and ae.admin_group_code like 'DATED-IMPORT-%' and ae.event_name='JP kosong — Impor Jadwal' and ae.scope='CLASS' and ae.date_start=ae.date_end and ae.period_start=ae.period_end and exists(select 1 from jsonb_to_recordset(affected) as a(schedule_date date,class_id uuid,period smallint) where (a.schedule_date,a.class_id,a.period)=(ae.date_start,ae.class_id,ae.period_start));
 update public.academic_events ae set status='INACTIVE' where ae.status='ACTIVE' and ae.admin_group_code like 'DATED-IMPORT-%' and ae.event_name='JP kosong — Impor Jadwal' and ae.scope='CLASS' and ae.date_start=ae.date_end and ae.period_start=ae.period_end and exists(select 1 from jsonb_to_recordset(affected) as a(schedule_date date,class_id uuid,period smallint) where (a.schedule_date,a.class_id,a.period)=(ae.date_start,ae.class_id,ae.period_start));
 -- One set-based insert of new dated lessons and teacher teams; inherited room is not fabricated.
 with input as materialized (select * from jsonb_to_recordset(p_rows) as a(schedule_date date,class_id uuid,period smallint,start_time time,end_time time,subject text,class_mode text,teacher_ids uuid[],room_id text,special_note text,reason text)), new_rows as (
 insert into public.schedule_incidentals(schedule_date,class_id,period,kind,override_subject,override_start_time,override_end_time,override_room_id,override_is_combined,override_class_mode,override_special_note,reason,public_import_reason,incidental_type)
 select a.schedule_date,a.class_id,a.period,case when exists(select 1 from public.schedule_master m where m.class_id=a.class_id and m.day_of_week=extract(isodow from a.schedule_date) and m.period=a.period and m.is_active and m.deleted_at is null) then 'OVERRIDE' else 'ADDITIONAL' end,btrim(a.subject),a.start_time,a.end_time,a.room_id,a.class_mode='COMBINED',a.class_mode,coalesce(a.special_note,''),nullif(btrim(coalesce(a.reason,'')),''),(select v->'row'->>'public_import_reason' from jsonb_array_elements(before_j) v where (v->'row'->>'class_id')::uuid=a.class_id and (v->'row'->>'schedule_date')::date=a.schedule_date and (v->'row'->>'period')::smallint=a.period limit 1),coalesce((select v->'row'->>'incidental_type' from jsonb_array_elements(before_j) v where (v->'row'->>'class_id')::uuid=a.class_id and (v->'row'->>'schedule_date')::date=a.schedule_date and (v->'row'->>'period')::smallint=a.period limit 1),'Perubahan Jadwal') from input a returning id,schedule_date,class_id,period
 ), teams as (insert into public.schedule_incidental_teacher_overrides(incidental_id,position,action,teacher_id,teacher_name_snapshot)
 select n.id,t.position::smallint,'SET',q.id,q.full_name from new_rows n join input a using(schedule_date,class_id,period) cross join lateral unnest(a.teacher_ids) with ordinality t(id,position) join public.teachers q on q.id=t.id returning incidental_id)
 select count(*) into inserted from new_rows;
 if inserted<>jsonb_array_length(p_rows) then raise exception 'Incomplete import'; end if;
 -- Internal reversible empty-slot markers preserve the weekly baseline. These
 -- are not school events in the schedule UI and may be replaced by new teaching.
 insert into public.academic_events(admin_group_code,date_start,date_end,event_name,event_type,scope,class_id,period_start,period_end,status)
 select batch,t.schedule_date,t.schedule_date,'JP kosong — Impor Jadwal','Perubahan Jadwal','CLASS',t.class_id,t.period,t.period,'ACTIVE'
 from jsonb_to_recordset(p_clear_slots) as t(schedule_date date,class_id uuid,period smallint);
 get diagnostics suppressed=row_count;
 perform set_config('ejadwal.calendar_bulk_mode','off',true);
 select jsonb_agg(to_jsonb(t)) into scope_j from (select distinct schedule_date,class_id from jsonb_to_recordset(affected) as a(schedule_date date,class_id uuid)) t;
 -- Existing version capture recognizes SCHEDULE_IMPORT_PUBLISH; records one snapshot at commit.
 insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,before_data,after_data) values(actor,'SCHEDULE_IMPORT_PUBLISH','SCHEDULE_INCIDENTAL',batch,jsonb_build_object('archived_incidentals',before_j,'previous_empty_markers',previous_markers),jsonb_build_object('mode','WEEKLY_MULTI_EDIT','changes',p_changes,'inserted',inserted,'archived',archived,'suppressed',suppressed,'cleared_slots',p_clear_slots,'scope',scope_j));
 return jsonb_build_object('batch',batch,'inserted',inserted,'archived',archived,'suppressed',suppressed);
end $$;
revoke all on function public.ejadwal_publish_weekly_draft_v1(jsonb,jsonb) from public,anon,authenticated;
grant execute on function public.ejadwal_publish_weekly_draft_v1(jsonb,jsonb) to authenticated;


notify pgrst, 'reload schema';
commit;
