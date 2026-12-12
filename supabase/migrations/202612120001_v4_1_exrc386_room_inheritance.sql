-- EX-RC.3.8.6: explicit room clearing for dated schedules. Apply after EX-RC.3.8.
-- No data backfill. Legacy null rooms retain inheritance. All existing signatures/ACLs preserved.
begin;
alter table public.schedule_incidentals add column if not exists override_room_cleared boolean not null default false;
-- An explicit room assignment always wins, including existing relocation/Badal RPCs.
create or replace function public.ejadwal_normalize_incidental_room_v1() returns trigger
language plpgsql set search_path='' as $$
begin
 if new.override_room_id is not null then new.override_room_cleared := false; end if;
 return new;
end $$;
drop trigger if exists trg_ejadwal_normalize_incidental_room_v1 on public.schedule_incidentals;
create trigger trg_ejadwal_normalize_incidental_room_v1 before insert or update on public.schedule_incidentals
for each row execute function public.ejadwal_normalize_incidental_room_v1();
revoke all on function public.ejadwal_normalize_incidental_room_v1() from public,anon,authenticated;

create or replace function public.ejadwal_publish_dated_schedule_import_v4(p_rows jsonb,p_clear_slots jsonb,p_source text,p_reviewed boolean,p_reason text,p_room_mode text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); batch text:='DATED-IMPORT-'||gen_random_uuid()::text; r record; inserted int:=0; archived int:=0; suppressed int:=0; before_j jsonb; scope_j jsonb; affected jsonb; previous_markers jsonb;
begin
 if actor is null or not coalesce(public.current_user_has_role('ADMIN'),false) then raise exception 'ADMIN required' using errcode='42501'; end if;
 if p_reviewed is distinct from true or jsonb_typeof(p_rows) is distinct from 'array' or jsonb_typeof(p_clear_slots) is distinct from 'array' then raise exception 'Invalid or unreviewed import' using errcode='22023'; end if;
 if p_room_mode is null or p_room_mode not in ('CLEAR','INHERIT') then raise exception 'Invalid room mode' using errcode='22023'; end if;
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
 lock table public.academic_events in share row exclusive mode;
 if exists(select 1 from jsonb_to_recordset(p_rows) as a(schedule_date date,class_id uuid,period smallint,start_time time,end_time time,subject text,is_combined boolean,teacher_ids uuid[]) where a.schedule_date is null or a.class_id is null or a.period is null or a.period not between 0 and 6 or a.start_time is null or a.end_time is null or a.start_time>=a.end_time or nullif(btrim(a.subject),'') is null or a.is_combined is null or coalesce(cardinality(a.teacher_ids),0) not between 1 and 6 or array_position(a.teacher_ids,null) is not null or cardinality(a.teacher_ids)<>(select count(distinct t) from unnest(a.teacher_ids) t) or not exists(select 1 from public.classes c where c.id=a.class_id and c.is_active) or exists(select 1 from unnest(a.teacher_ids) t(id) where not exists(select 1 from public.teachers q where q.id=t.id and q.is_active))) then raise exception 'Invalid class, period, time, subject or teacher team' using errcode='22023'; end if;
 if exists(select 1 from jsonb_to_recordset(affected) as a(schedule_date date,class_id uuid,period smallint) group by a.schedule_date,a.class_id,a.period having count(*)>1) then raise exception 'Duplicate class/date/JP' using errcode='22023'; end if;
 if exists(with x as materialized (select * from jsonb_to_recordset(p_rows) as a(schedule_date date,class_id uuid,period smallint,start_time time,end_time time,subject text,is_combined boolean,teacher_ids uuid[])) select 1 from x a join x b on a.schedule_date=b.schedule_date and a.start_time<b.end_time and b.start_time<a.end_time and (a.class_id,a.period)<(b.class_id,b.period) where a.class_id=b.class_id or (a.teacher_ids&&b.teacher_ids and not(a.is_combined and b.is_combined and a.period=b.period and a.start_time=b.start_time and a.end_time=b.end_time and lower(btrim(a.subject))=lower(btrim(b.subject)) and a.teacher_ids@>b.teacher_ids and b.teacher_ids@>a.teacher_ids))) then raise exception 'Teacher/class interval conflict inside import' using errcode='22023'; end if;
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
 with input as materialized (select * from jsonb_to_recordset(p_rows) as a(schedule_date date,class_id uuid,period smallint,start_time time,end_time time,subject text,is_combined boolean,teacher_ids uuid[])), new_rows as (
 insert into public.schedule_incidentals(schedule_date,class_id,period,kind,override_subject,override_start_time,override_end_time,override_room_cleared,override_is_combined,override_class_mode,override_special_note,reason,public_import_reason,incidental_type)
 select a.schedule_date,a.class_id,a.period,case when exists(select 1 from public.schedule_master m where m.class_id=a.class_id and m.day_of_week=extract(isodow from a.schedule_date) and m.period=a.period and m.is_active and m.deleted_at is null) then 'OVERRIDE' else 'ADDITIONAL' end,btrim(a.subject),a.start_time,a.end_time,p_room_mode='CLEAR',a.is_combined,case when a.is_combined then 'COMBINED' else 'NORMAL' end,'',nullif(btrim(coalesce(p_reason,'')),''),nullif(btrim(coalesce(p_reason,'')),''),'Perubahan Jadwal' from input a returning id,schedule_date,class_id,period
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
 insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,before_data,after_data) values(actor,'SCHEDULE_IMPORT_PUBLISH','SCHEDULE_INCIDENTAL',batch,jsonb_build_object('archived_incidentals',before_j,'previous_empty_markers',previous_markers),jsonb_build_object('mode','DATED_IMPORT','room_mode',p_room_mode,'source',p_source,'reason',nullif(btrim(coalesce(p_reason,'')),''),'inserted',inserted,'archived',archived,'suppressed',suppressed,'cleared_slots',p_clear_slots,'scope',scope_j));
 return jsonb_build_object('batch',batch,'inserted',inserted,'archived',archived,'suppressed',suppressed);
end $$;
revoke all on function public.ejadwal_publish_dated_schedule_import_v4(jsonb,jsonb,text,boolean,text,text) from public,anon,authenticated;
grant execute on function public.ejadwal_publish_dated_schedule_import_v4(jsonb,jsonb,text,boolean,text,text) to authenticated;

-- Room-only repair: exact reviewed keys, never creates/archives lessons or changes teams.
create or replace function public.ejadwal_clear_dated_rooms_v1(p_slots jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); r record; matched int; changed int; before_j jsonb; batch text:='ROOM-CLEAR-'||gen_random_uuid()::text;
begin
 if actor is null or not coalesce(public.current_user_has_role('ADMIN'),false) then raise exception 'ADMIN required' using errcode='42501'; end if;
 if jsonb_typeof(p_slots) is distinct from 'array' or jsonb_array_length(p_slots)=0 then raise exception 'Invalid room scope' using errcode='22023'; end if;
 if exists(select 1 from jsonb_to_recordset(p_slots) as a(schedule_date date,class_id uuid,period smallint) where a.schedule_date is null or not isfinite(a.schedule_date) or a.class_id is null or a.period is null or a.period not between 0 and 6 or not exists(select 1 from public.classes c where c.id=a.class_id and c.is_active)) then raise exception 'Invalid room slot' using errcode='22023'; end if;
 if exists(select 1 from jsonb_to_recordset(p_slots) as a(schedule_date date,class_id uuid,period smallint) group by a.schedule_date,a.class_id,a.period having count(*)>1) then raise exception 'Duplicate room slot' using errcode='22023'; end if;
 for r in select distinct a.schedule_date,g.period from jsonb_to_recordset(p_slots) as a(schedule_date date) cross join generate_series(0,6) g(period) order by a.schedule_date,g.period loop
  perform pg_advisory_xact_lock(hashtext(r.schedule_date::text||':'||r.period::text));
 end loop;
 lock table public.schedule_incidentals in share row exclusive mode;
 select count(*) into matched from public.schedule_incidentals si where si.deleted_at is null and exists(select 1 from jsonb_to_recordset(p_slots) a(schedule_date date,class_id uuid,period smallint) where (a.schedule_date,a.class_id,a.period)=(si.schedule_date,si.class_id,si.period));
 select coalesce(jsonb_agg(to_jsonb(si)),'[]'::jsonb) into before_j from public.schedule_incidentals si where si.deleted_at is null and (si.override_room_id is not null or not si.override_room_cleared) and exists(select 1 from jsonb_to_recordset(p_slots) a(schedule_date date,class_id uuid,period smallint) where (a.schedule_date,a.class_id,a.period)=(si.schedule_date,si.class_id,si.period));
 update public.schedule_incidentals si set override_room_id=null,override_room_cleared=true,updated_at=clock_timestamp() where si.deleted_at is null and (si.override_room_id is not null or not si.override_room_cleared) and exists(select 1 from jsonb_to_recordset(p_slots) a(schedule_date date,class_id uuid,period smallint) where (a.schedule_date,a.class_id,a.period)=(si.schedule_date,si.class_id,si.period));
 get diagnostics changed=row_count;
 if changed>0 then
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,before_data,after_data) values(actor,'SCHEDULE_IMPORT_PUBLISH','SCHEDULE_INCIDENTAL',batch,jsonb_build_object('room_rows',before_j),jsonb_build_object('mode','DATED_ROOM_CLEAR','scope',p_slots,'matched',matched,'changed',changed));
 end if;
 return jsonb_build_object('matched',matched,'changed',changed);
end $$;
revoke all on function public.ejadwal_clear_dated_rooms_v1(jsonb) from public,anon,authenticated;
grant execute on function public.ejadwal_clear_dated_rooms_v1(jsonb) to authenticated;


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
 if exists(select 1 from jsonb_to_recordset(p_rows) as a(schedule_date date,class_id uuid,period smallint,start_time time,end_time time,subject text,class_mode text,teacher_ids uuid[],room_id text,room_cleared boolean,special_note text,reason text) where a.schedule_date is null or a.class_id is null or a.period is null or a.period not between 0 and 6 or a.start_time is null or a.end_time is null or a.start_time>=a.end_time or nullif(btrim(a.subject),'') is null or a.class_mode is null or a.class_mode not in ('NORMAL','COMBINED','ALTERNATING') or (a.room_id is not null and not exists(select 1 from public.rooms rm where rm.id=a.room_id)) or coalesce(cardinality(a.teacher_ids),0) not between 1 and 6 or array_position(a.teacher_ids,null) is not null or cardinality(a.teacher_ids)<>(select count(distinct t) from unnest(a.teacher_ids) t) or not exists(select 1 from public.classes c where c.id=a.class_id and c.is_active) or exists(select 1 from unnest(a.teacher_ids) t(id) where not exists(select 1 from public.teachers q where q.id=t.id and q.is_active))) then raise exception 'Invalid class, period, time, subject or teacher team' using errcode='22023'; end if;
 if exists(select 1 from jsonb_to_recordset(affected) as a(schedule_date date,class_id uuid,period smallint) group by a.schedule_date,a.class_id,a.period having count(*)>1) then raise exception 'Duplicate class/date/JP' using errcode='22023'; end if;
 if exists(with x as materialized (select * from jsonb_to_recordset(p_rows) as a(schedule_date date,class_id uuid,period smallint,start_time time,end_time time,subject text,class_mode text,teacher_ids uuid[],room_id text,room_cleared boolean,special_note text,reason text)) select 1 from x a join x b on a.schedule_date=b.schedule_date and a.start_time<b.end_time and b.start_time<a.end_time and (a.class_id,a.period)<(b.class_id,b.period) where a.class_id=b.class_id or (a.teacher_ids&&b.teacher_ids and not(a.class_mode='COMBINED' and b.class_mode='COMBINED' and a.period=b.period and a.start_time=b.start_time and a.end_time=b.end_time and lower(btrim(a.subject))=lower(btrim(b.subject)) and a.teacher_ids@>b.teacher_ids and b.teacher_ids@>a.teacher_ids))) then raise exception 'Teacher/class interval conflict inside weekly draft' using errcode='22023'; end if;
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
 with input as materialized (select * from jsonb_to_recordset(p_rows) as a(schedule_date date,class_id uuid,period smallint,start_time time,end_time time,subject text,class_mode text,teacher_ids uuid[],room_id text,room_cleared boolean,special_note text,reason text)), new_rows as (
 insert into public.schedule_incidentals(schedule_date,class_id,period,kind,override_subject,override_start_time,override_end_time,override_room_id,override_room_cleared,override_is_combined,override_class_mode,override_special_note,reason,public_import_reason,incidental_type)
 select a.schedule_date,a.class_id,a.period,case when exists(select 1 from public.schedule_master m where m.class_id=a.class_id and m.day_of_week=extract(isodow from a.schedule_date) and m.period=a.period and m.is_active and m.deleted_at is null) then 'OVERRIDE' else 'ADDITIONAL' end,btrim(a.subject),a.start_time,a.end_time,a.room_id,case when a.room_id is not null then false else coalesce(a.room_cleared,(select (v->'row'->>'override_room_cleared')::boolean from jsonb_array_elements(before_j) v where (v->'row'->>'class_id')::uuid=a.class_id and (v->'row'->>'schedule_date')::date=a.schedule_date and (v->'row'->>'period')::smallint=a.period limit 1),false) end,a.class_mode='COMBINED',a.class_mode,coalesce(a.special_note,''),nullif(btrim(coalesce(a.reason,'')),''),(select v->'row'->>'public_import_reason' from jsonb_array_elements(before_j) v where (v->'row'->>'class_id')::uuid=a.class_id and (v->'row'->>'schedule_date')::date=a.schedule_date and (v->'row'->>'period')::smallint=a.period limit 1),coalesce((select v->'row'->>'incidental_type' from jsonb_array_elements(before_j) v where (v->'row'->>'class_id')::uuid=a.class_id and (v->'row'->>'schedule_date')::date=a.schedule_date and (v->'row'->>'period')::smallint=a.period limit 1),'Perubahan Jadwal') from input a returning id,schedule_date,class_id,period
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

create or replace function public.ejadwal_rollback_schedule_version_v1(
  p_version_id uuid,
  p_reason text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_actor uuid := auth.uid();
  v_snapshot jsonb;
  v_target_no bigint;
  v_before_version uuid;
  v_before_no bigint;
  v_master_count integer := 0;
  v_incidental_count integer := 0;
  v_calendar_count integer := 0;
  r record;
begin
  if v_actor is null or not public.current_user_has_role('ADMIN') then
    raise exception 'ADMIN_REQUIRED';
  end if;

  select sv.snapshot, sv.version_no
    into v_snapshot, v_target_no
  from public.schedule_versions sv
  where sv.id = p_version_id;

  if v_snapshot is null then
    raise exception 'SCHEDULE_VERSION_NOT_FOUND';
  end if;

  select sv.id, sv.version_no
    into v_before_version, v_before_no
  from public.schedule_versions sv
  order by sv.version_no desc
  limit 1;

  perform set_config('ejadwal.rollback_mode', 'on', true);

  -- Rows created after the target version are retained historically but disabled.
  update public.schedule_master sm
     set is_active = false,
         deleted_at = coalesce(sm.deleted_at, now()),
         deleted_by = coalesce(sm.deleted_by, v_actor),
         updated_at = now()
   where not exists (
     select 1
     from jsonb_array_elements(coalesce(v_snapshot->'schedule_master', '[]'::jsonb)) x
     where (x->>'id')::uuid = sm.id
   );

  for r in
    select * from jsonb_to_recordset(coalesce(v_snapshot->'schedule_master', '[]'::jsonb)) as x(
      id uuid,
      class_id uuid,
      day_of_week smallint,
      period smallint,
      start_time time without time zone,
      end_time time without time zone,
      subject text,
      room_id text,
      is_combined boolean,
      other_teachers_supervise boolean,
      special_note text,
      is_active boolean,
      legacy_row_id text,
      created_at timestamptz,
      updated_at timestamptz,
      deleted_at timestamptz,
      deleted_by uuid,
      class_mode text
    )
  loop
    insert into public.schedule_master(
      id, class_id, day_of_week, period, start_time, end_time, subject, room_id,
      is_combined, other_teachers_supervise, special_note, is_active, legacy_row_id,
      created_at, updated_at, deleted_at, deleted_by, class_mode
    ) values (
      r.id, r.class_id, r.day_of_week, r.period, r.start_time, r.end_time, r.subject, r.room_id,
      coalesce(r.is_combined, false), coalesce(r.other_teachers_supervise, false), r.special_note,
      coalesce(r.is_active, true), r.legacy_row_id, coalesce(r.created_at, now()), now(),
      r.deleted_at, r.deleted_by, coalesce(r.class_mode, case when r.is_combined then 'COMBINED' else 'NORMAL' end)
    )
    on conflict (id) do update
      set class_id = excluded.class_id,
          day_of_week = excluded.day_of_week,
          period = excluded.period,
          start_time = excluded.start_time,
          end_time = excluded.end_time,
          subject = excluded.subject,
          room_id = excluded.room_id,
          is_combined = excluded.is_combined,
          other_teachers_supervise = excluded.other_teachers_supervise,
          special_note = excluded.special_note,
          is_active = excluded.is_active,
          legacy_row_id = excluded.legacy_row_id,
          updated_at = now(),
          deleted_at = excluded.deleted_at,
          deleted_by = excluded.deleted_by,
          class_mode = excluded.class_mode;
    v_master_count := v_master_count + 1;
  end loop;

  -- V3.20 HF8: only replace teacher rows of schedules that exist in the snapshot.
  -- Teacher rows of schedules absent from the snapshot are left as history
  -- (those schedules are soft-deleted above), so slim snapshots stay safe.
  delete from public.schedule_master_teachers smt
   where exists (
     select 1
     from jsonb_array_elements(coalesce(v_snapshot->'schedule_master', '[]'::jsonb)) x
     where (x->>'id')::uuid = smt.schedule_id
   );
  insert into public.schedule_master_teachers(schedule_id, position, teacher_id, teacher_name_snapshot, created_at)
  select schedule_id, position, teacher_id, coalesce(teacher_name_snapshot, ''), coalesce(created_at, now())
  from jsonb_to_recordset(coalesce(v_snapshot->'schedule_master_teachers', '[]'::jsonb)) as x(
    schedule_id uuid,
    position smallint,
    teacher_id uuid,
    teacher_name_snapshot text,
    created_at timestamptz
  );

  update public.schedule_incidentals si
     set deleted_at = coalesce(si.deleted_at, now()),
         deleted_by = coalesce(si.deleted_by, v_actor),
         updated_at = now()
   where not exists (
     select 1
     from jsonb_array_elements(coalesce(v_snapshot->'schedule_incidentals', '[]'::jsonb)) x
     where (x->>'id')::uuid = si.id
   );

  for r in
    select * from jsonb_to_recordset(coalesce(v_snapshot->'schedule_incidentals', '[]'::jsonb)) as x(
      id uuid,
      schedule_date date,
      class_id uuid,
      period smallint,
      kind text,
      override_subject text,
      override_room_id text,
      override_room_cleared boolean,
      override_is_combined boolean,
      override_special_note text,
      reason text,
      public_import_reason text,
      incidental_type text,
      legacy_row_id text,
      created_at timestamptz,
      updated_at timestamptz,
      deleted_at timestamptz,
      deleted_by uuid,
      override_class_mode text,
      override_start_time time without time zone,
      override_end_time time without time zone,
      copied_from_incidental_id uuid
    )
  loop
    insert into public.schedule_incidentals(
      id, schedule_date, class_id, period, kind, override_subject, override_room_id, override_room_cleared,
      override_is_combined, override_special_note, reason, public_import_reason, incidental_type, legacy_row_id,
      created_at, updated_at, deleted_at, deleted_by, override_class_mode,
      override_start_time, override_end_time, copied_from_incidental_id
    ) values (
      r.id, r.schedule_date, r.class_id, r.period, coalesce(r.kind, 'OVERRIDE'), r.override_subject,
      r.override_room_id, coalesce(r.override_room_cleared,false), r.override_is_combined, r.override_special_note, r.reason, r.public_import_reason, r.incidental_type,
      r.legacy_row_id, coalesce(r.created_at, now()), now(), r.deleted_at, r.deleted_by, r.override_class_mode,
      r.override_start_time, r.override_end_time, r.copied_from_incidental_id
    )
    on conflict (id) do update
      set schedule_date = excluded.schedule_date,
          class_id = excluded.class_id,
          period = excluded.period,
          kind = excluded.kind,
          override_subject = excluded.override_subject,
          override_room_id = excluded.override_room_id,
          override_room_cleared = excluded.override_room_cleared,
          override_is_combined = excluded.override_is_combined,
          override_special_note = excluded.override_special_note,
          reason = excluded.reason,
          public_import_reason = excluded.public_import_reason,
          incidental_type = excluded.incidental_type,
          legacy_row_id = excluded.legacy_row_id,
          updated_at = now(),
          deleted_at = excluded.deleted_at,
          deleted_by = excluded.deleted_by,
          override_class_mode = excluded.override_class_mode,
          override_start_time = excluded.override_start_time,
          override_end_time = excluded.override_end_time,
          copied_from_incidental_id = excluded.copied_from_incidental_id;
    v_incidental_count := v_incidental_count + 1;
  end loop;

  delete from public.schedule_incidental_teacher_overrides ito
   where exists (
     select 1
     from jsonb_array_elements(coalesce(v_snapshot->'schedule_incidentals', '[]'::jsonb)) x
     where (x->>'id')::uuid = ito.incidental_id
   );
  insert into public.schedule_incidental_teacher_overrides(
    incidental_id, position, action, teacher_id, teacher_name_snapshot, created_at
  )
  select incidental_id, position, coalesce(action, 'SET'), teacher_id, teacher_name_snapshot, coalesce(created_at, now())
  from jsonb_to_recordset(coalesce(v_snapshot->'schedule_incidental_teacher_overrides', '[]'::jsonb)) as x(
    incidental_id uuid,
    position smallint,
    action text,
    teacher_id uuid,
    teacher_name_snapshot text,
    created_at timestamptz
  );

  delete from public.academic_events ae
   where not exists (
     select 1
     from jsonb_array_elements(coalesce(v_snapshot->'academic_events', '[]'::jsonb)) x
     where (x->>'id')::uuid = ae.id
   );

  for r in
    select * from jsonb_to_recordset(coalesce(v_snapshot->'academic_events', '[]'::jsonb)) as x(
      id uuid,
      legacy_event_code text,
      date_start date,
      date_end date,
      event_name text,
      event_type text,
      scope text,
      class_id uuid,
      period_start smallint,
      period_end smallint,
      status text,
      created_at timestamptz,
      updated_at timestamptz,
      admin_group_code text
    )
  loop
    insert into public.academic_events(
      id, legacy_event_code, date_start, date_end, event_name, event_type, scope, class_id,
      period_start, period_end, status, created_at, updated_at, admin_group_code
    ) values (
      r.id, r.legacy_event_code, r.date_start, r.date_end, r.event_name, r.event_type,
      coalesce(r.scope, 'ALL'), r.class_id, r.period_start, r.period_end, coalesce(r.status, 'ACTIVE'),
      coalesce(r.created_at, now()), now(), r.admin_group_code
    )
    on conflict (id) do update
      set legacy_event_code = excluded.legacy_event_code,
          date_start = excluded.date_start,
          date_end = excluded.date_end,
          event_name = excluded.event_name,
          event_type = excluded.event_type,
          scope = excluded.scope,
          class_id = excluded.class_id,
          period_start = excluded.period_start,
          period_end = excluded.period_end,
          status = excluded.status,
          updated_at = now(),
          admin_group_code = excluded.admin_group_code;
    v_calendar_count := v_calendar_count + 1;
  end loop;

  perform set_config('ejadwal.rollback_mode', 'off', true);

  insert into public.audit_logs(actor_user_id, action, entity_type, entity_id, before_data, after_data)
  values (
    v_actor,
    'SCHEDULE_VERSION_ROLLBACK',
    'SCHEDULE_VERSION',
    p_version_id::text,
    jsonb_build_object('previous_version_id', v_before_version, 'previous_version_no', v_before_no),
    jsonb_build_object(
      'rolled_back_to_version_id', p_version_id,
      'rolled_back_to_version_no', v_target_no,
      'reason', nullif(trim(coalesce(p_reason, '')), ''),
      'master_rows_restored', v_master_count,
      'incidentals_restored', v_incidental_count,
      'academic_events_restored', v_calendar_count
    )
  );

  return jsonb_build_object(
    'rolled_back_to_version_id', p_version_id,
    'rolled_back_to_version_no', v_target_no,
    'master_rows_restored', v_master_count,
    'incidentals_restored', v_incidental_count,
    'academic_events_restored', v_calendar_count
  );
end;
$$;

create or replace function public.ejadwal_public_schedule_scope_v5(
  p_start date default null, p_end date default null, p_leave_only boolean default false
) returns jsonb
language plpgsql stable security definer
set search_path = public, pg_temp
as $$
declare result jsonb;
begin
  if p_leave_only is null or (p_start is null) <> (p_end is null)
    or (p_start is not null and (not isfinite(p_start) or not isfinite(p_end)))
    or (p_start is not null and (p_end < p_start or p_end-p_start > 6))
    or (p_leave_only and (p_start is null or p_start <> p_end)) then
    raise exception 'INVALID_SCHEDULE_SCOPE' using errcode = '22023';
  end if;
  with master as materialized (
    select id,class_id,day_of_week,period,start_time,end_time,subject,room_id,is_combined,class_mode,other_teachers_supervise,special_note,is_active,deleted_at
    from public.schedule_master
    where is_active = true and deleted_at is null
      and (p_start is null or day_of_week in (select extract(isodow from p_start + d)::int from generate_series(0, p_end-p_start) d))
  ), incidentals as materialized (
    select id,schedule_date,class_id,period,kind,override_subject,override_start_time,override_end_time,override_room_id,override_room_cleared,override_is_combined,override_class_mode,
      case when reason ~* '^Impor Jadwal • DATED-IMPORT-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then coalesce(override_special_note,'') else override_special_note end as override_special_note,
      incidental_type,deleted_at,
      coalesce(public_import_reason,'') as reason
    from public.schedule_incidentals where deleted_at is null
      and (p_start is null or schedule_date between p_start and p_end)
  ), coverage as materialized (
    select cs.id,cs.schedule_date,cs.class_id,cs.class_name_snapshot,cs.period,cs.subject_snapshot,cs.absent_teacher_id,cs.absent_teacher_name_snapshot,
      cs.substitute_teacher_id,cs.substitute_teacher_name_snapshot,cs.source,cs.status,cs.created_at,cs.deleted_at,
      ''::text as reason_snapshot,
      case when not p_leave_only and cs.schedule_date >= (now() at time zone 'Asia/Jakarta')::date then absent.whatsapp_e164 else null::text end as absent_teacher_whatsapp_e164,
      case when not p_leave_only and cs.schedule_date >= (now() at time zone 'Asia/Jakarta')::date then substitute.whatsapp_e164 else null::text end as substitute_teacher_whatsapp_e164
    from public.coverage_slots cs
    left join public.teachers absent on not p_leave_only and absent.id=cs.absent_teacher_id and absent.is_active=true
    left join public.teachers substitute on not p_leave_only and substitute.id=cs.substitute_teacher_id and substitute.is_active=true
    where cs.deleted_at is null and cs.status not in ('CANCELLED','EXPIRED')
      and (p_start is null or cs.schedule_date between p_start and p_end)
  ), visible_tasks as materialized (
    select lt.id,lt.coverage_slot_id,lt.description,lt.deleted_at
    from public.learning_tasks lt join coverage cs on cs.id=lt.coverage_slot_id
    where not p_leave_only and lt.deleted_at is null
  )
  select jsonb_build_object(
    'teachers', (select coalesce(jsonb_agg(to_jsonb(row_data)), '[]'::jsonb) from (
      select t.id,t.full_name,t.short_name,t.gender,t.primary_subjects_text,t.subject_cluster,t.levels_text,t.additional_task,t.legacy_name,t.is_active,
  null::text as whatsapp_e164,
  case when lower(coalesce(t.additional_task,'')) ~ '(wali|pendamping)' then
    coalesce((select string_agg(c.display_name,' + ' order by c.display_name)
      from public.classes c where c.is_active = true
      and position(upper(c.display_name) in upper(coalesce(t.notes,''))) > 0),'')
  else '' end as notes
 from public.teachers t where t.is_active = true
    ) as row_data),
    'classes', (select coalesce(jsonb_agg(to_jsonb(row_data)), '[]'::jsonb) from (
      select id,code,display_name,gender,grade_level,program,is_active from public.classes where is_active = true
    ) as row_data),
    'rooms', (select coalesce(jsonb_agg(to_jsonb(row_data)), '[]'::jsonb) from (
      select id,name,aliases,capacity,location,room_type,status from public.rooms where not p_leave_only
    ) as row_data),
    'scheduleMaster', (select coalesce(jsonb_agg(to_jsonb(row_data)), '[]'::jsonb) from (
      select * from master
    ) as row_data),
    'scheduleTeachers', (select coalesce(jsonb_agg(to_jsonb(row_data)), '[]'::jsonb) from (
      select st.schedule_id,st.position,st.teacher_id,st.teacher_name_snapshot from public.schedule_master_teachers st
      where p_start is null or exists (select 1 from master m where m.id=st.schedule_id)
    ) as row_data),
    'scheduleIncidentals', (select coalesce(jsonb_agg(to_jsonb(row_data)), '[]'::jsonb) from (
      select * from incidentals
    ) as row_data),
    'incidentalTeacherOverrides', (select coalesce(jsonb_agg(to_jsonb(row_data)), '[]'::jsonb) from (
      select it.incidental_id,it.position,it.action,it.teacher_id,it.teacher_name_snapshot from public.schedule_incidental_teacher_overrides it
      where p_start is null or exists (select 1 from incidentals i where i.id=it.incidental_id)
    ) as row_data),
    'academicEvents', (select coalesce(jsonb_agg(to_jsonb(row_data)), '[]'::jsonb) from (
      select id,legacy_event_code,date_start,date_end,event_name,event_type,scope,class_id,period_start,period_end,status from public.academic_events
      where p_start is null or (date_start <= p_end and date_end >= p_start)
    ) as row_data),
    'coverageSlots', (select coalesce(jsonb_agg(to_jsonb(row_data)), '[]'::jsonb) from (
      select * from coverage
    ) as row_data),
     'learningTasks', (select coalesce(jsonb_agg(to_jsonb(t)), '[]'::jsonb) from visible_tasks t),
    'taskResources', (select coalesce(jsonb_agg(to_jsonb(r)), '[]'::jsonb) from (
      select tr.id,tr.task_id,tr.resource_type,tr.label,tr.url from public.task_resources tr join visible_tasks t on t.id=tr.task_id
    ) r),
    -- A dated staff duty can cancel normal lessons. The public needs this
    -- boolean schedule effect, but never the private reason or override notes.
    'normalTeachingBlocks', (select coalesce(jsonb_agg(to_jsonb(row_data)), '[]'::jsonb) from (
      select id,teacher_id,constraint_type,day_of_week,specific_date,
        period_start,period_end,valid_from,valid_until,
        true as blocks_normal_teaching, true as is_active,
        false as override_allowed, ''::text as reason
      from public.substitute_constraints
      where not p_leave_only and is_active = true and deleted_at is null and blocks_normal_teaching = true
    ) as row_data)
  ) into result;
  return result;
end;
$$;

create or replace function public.ejadwal_relocate_room_date_v1(
  p_schedule_date date,
  p_period smallint,
  p_class_ids uuid[],
  p_room_id text,
  p_reason text
)
returns integer
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_actor uuid := auth.uid();
  v_day smallint;
  v_class uuid;
  v_incidental public.schedule_incidentals%rowtype;
  v_id uuid;
  v_is_new boolean;
  v_count integer := 0;
  v_classes uuid[];
begin
  if v_actor is null or not public.current_user_is_staff() then
    raise exception 'STAFF_REQUIRED';
  end if;
  if p_schedule_date is null or p_period is null or p_period < 0 or p_period > 6 then
    raise exception 'INVALID_ROOM_EDIT_DATE_OR_PERIOD';
  end if;
  if nullif(trim(coalesce(p_reason, '')), '') is null then
    raise exception 'RELOCATION_REASON_REQUIRED';
  end if;
  select coalesce(array_agg(distinct source.class_id), '{}'::uuid[])
    into v_classes from unnest(coalesce(p_class_ids, '{}'::uuid[])) as source(class_id)
    where source.class_id is not null;
  if cardinality(v_classes) < 1 then raise exception 'CLASS_REQUIRED'; end if;
  if not exists(select 1 from public.rooms where id = p_room_id and status = 'ACTIVE') then
    raise exception 'ROOM_NOT_FOUND';
  end if;
  v_day := extract(isodow from p_schedule_date)::smallint;

  -- Serialize this RPC against other calls to itself at the same date + period.
  perform pg_advisory_xact_lock(hashtext(p_schedule_date::text || ':' || p_period::text));

  -- Every selected class must have a schedule to move. New activities are added
  -- separately through the existing incidental ADDITIONAL editor.
  foreach v_class in array v_classes loop
    if not exists (
      select 1 from public.schedule_master sm
       where sm.class_id = v_class and sm.day_of_week = v_day
         and sm.period = p_period and sm.is_active and sm.deleted_at is null
    ) and not exists (
      select 1 from public.schedule_incidentals si
       where si.class_id = v_class and si.schedule_date = p_schedule_date
         and si.period = p_period and si.deleted_at is null
    ) then
      raise exception 'ROOM_EDIT_CLASS_HAS_NO_SESSION';
    end if;
  end loop;

  -- Check *effective dated* room usage: old master rooms relinquished by dated
  -- incidentals are no longer occupied. Never overwrite another class' slot.
  if exists (
    select 1
      from public.schedule_master sm
      left join public.schedule_incidentals si
        on si.class_id = sm.class_id and si.schedule_date = p_schedule_date
       and si.period = p_period and si.deleted_at is null
     where sm.day_of_week = v_day and sm.period = p_period
       and sm.is_active and sm.deleted_at is null
       and not (sm.class_id = any(v_classes))
       and case when si.override_room_cleared then null else coalesce(si.override_room_id, sm.room_id) end = p_room_id
       and not exists (
         select 1 from public.academic_events ae
         where ae.status = 'ACTIVE'
           and p_schedule_date between ae.date_start and ae.date_end
           and (ae.scope = 'ALL' or (ae.scope = 'CLASS' and ae.class_id = sm.class_id))
           and (ae.period_start is null or p_period between ae.period_start and ae.period_end)
       )
  ) or exists (
    select 1 from public.schedule_incidentals si
      where si.schedule_date = p_schedule_date and si.period = p_period
        and si.deleted_at is null and si.kind = 'ADDITIONAL'
        and si.override_room_id = p_room_id and not (si.class_id = any(v_classes))
  ) then
    raise exception 'ROOM_TARGET_OCCUPIED';
  end if;

  foreach v_class in array v_classes loop
    select * into v_incidental from public.schedule_incidentals si
     where si.class_id = v_class and si.schedule_date = p_schedule_date
       and si.period = p_period and si.deleted_at is null for update;
    v_is_new := not found;
    if not v_is_new then
      v_id := v_incidental.id;
      update public.schedule_incidentals
         set override_room_id = p_room_id,
             reason = concat_ws(' | ', nullif(v_incidental.reason, ''), trim(p_reason)),
             updated_at = now()
       where id = v_id;
    else
      insert into public.schedule_incidentals
        (schedule_date, class_id, period, kind, override_room_id, reason, incidental_type)
      values
        (p_schedule_date, v_class, p_period, 'OVERRIDE', p_room_id,
         trim(p_reason), 'Relokasi Ruangan Mingguan') returning id into v_id;
    end if;

    insert into public.audit_logs(actor_user_id, action, entity_type, entity_id, before_data, after_data)
    values (
      v_actor,
      case when v_is_new then 'SCHEDULE_INCIDENTAL_INSERT' else 'SCHEDULE_INCIDENTAL_UPDATE' end,
      'SCHEDULE_INCIDENTAL', v_id::text,
      case when v_is_new then null else to_jsonb(v_incidental) end,
      jsonb_build_object('schedule_date', p_schedule_date, 'period', p_period,
        'class_id', v_class, 'room_id', p_room_id, 'room_edit_scope', 'SINGLE_DATE',
        'reason', p_reason, 'affected_classes', v_classes)
    );
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

create or replace function public.ejadwal_upsert_schedule_incidental_v1(
  p_incidental_id uuid,
  p_schedule_date date,
  p_class_id uuid,
  p_period smallint,
  p_kind text,
  p_subject text,
  p_room_id text,
  p_is_combined boolean,
  p_teacher_ids uuid[],
  p_teacher_names text[],
  p_special_note text default null,
  p_reason text default null,
  p_incidental_type text default null,
  p_allow_teacher_conflict boolean default false
)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_actor uuid := auth.uid();
  v_id uuid := p_incidental_id;
  v_kind text := upper(trim(coalesce(p_kind, 'OVERRIDE')));
  v_subject text := trim(coalesce(p_subject, ''));
  v_day smallint;
  v_before jsonb;
  v_teacher_conflicts jsonb := '[]'::jsonb;
  v_room_conflict boolean := false;
  v_position integer;
  v_teacher_id uuid;
begin
  if v_actor is null or not public.current_user_is_staff() then
    raise exception 'STAFF_REQUIRED';
  end if;
  if p_schedule_date is null then raise exception 'SCHEDULE_DATE_REQUIRED'; end if;
  if p_class_id is null or not exists(select 1 from public.classes where id = p_class_id and is_active = true) then
    raise exception 'CLASS_NOT_FOUND';
  end if;
  if p_period < 0 or p_period > 6 then raise exception 'INVALID_PERIOD'; end if;
  if v_subject = '' then raise exception 'SUBJECT_REQUIRED'; end if;
  if coalesce(array_length(p_teacher_ids, 1), 0) = 0 then raise exception 'TEACHER_REQUIRED'; end if;
  if coalesce(array_length(p_teacher_ids, 1), 0) <> coalesce(array_length(p_teacher_names, 1), 0) then
    raise exception 'TEACHER_PAYLOAD_MISMATCH';
  end if;
  if coalesce(array_length(p_teacher_ids, 1), 0) > 6 then raise exception 'TOO_MANY_TEACHERS'; end if;

  v_day := extract(isodow from p_schedule_date)::smallint;

  -- Serialize dated writes together with weekly room relocations at this slot.
  perform pg_advisory_xact_lock(hashtext(p_schedule_date::text || ':' || p_period::text));

  -- RC3: Determine OVERRIDE vs ADDITIONAL from the canonical class/DATE/JP
  -- slot itself, regardless of the master's subject or the caller's old mode.
  -- Once a master exists at this class/weekday/period, its dated occurrence is
  -- replaced. Without a master, the incidental is an additional dated session.
  v_kind := case when exists (
    select 1 from public.schedule_master sm
    where sm.class_id = p_class_id
      and sm.day_of_week = v_day
      and sm.period = p_period
      and sm.is_active = true and sm.deleted_at is null
  ) then 'OVERRIDE' else 'ADDITIONAL' end;

  if exists (
    select 1 from public.schedule_incidentals si
    where si.schedule_date = p_schedule_date
      and si.class_id = p_class_id
      and si.period = p_period
      and si.deleted_at is null
      and (v_id is null or si.id <> v_id)
  ) then
    raise exception 'INCIDENTAL_SLOT_ALREADY_EXISTS';
  end if;

  if p_room_id is not null and trim(p_room_id) <> '' and not exists (
    select 1 from public.rooms r where r.id = p_room_id and r.status = 'ACTIVE'
  ) then
    raise exception 'ROOM_NOT_FOUND';
  end if;

  -- Check actual occupancy for this DATE, rather than blindly reading weekly
  -- master rows. An existing dated override replaces its master's room/teachers.
  -- An intentional cross-class session shares one venue and one teacher team:
  -- same date, JP, subject, room and COMPLETE teacher set, with the incoming
  -- row explicitly marked as combined. A different session still conflicts.
  with effective_slots as (
    select sm.class_id, sm.subject as master_subject,
           coalesce(si.override_subject, sm.subject) as subject,
           case when si.override_room_cleared then null else coalesce(si.override_room_id, sm.room_id) end as room_id,
           case when si.id is not null and exists (
             select 1 from public.schedule_incidental_teacher_overrides ito
              where ito.incidental_id = si.id
           ) then array(
             select distinct ito.teacher_id
             from public.schedule_incidental_teacher_overrides ito
             where ito.incidental_id = si.id and ito.action = 'SET'
               and ito.teacher_id is not null
             order by ito.teacher_id
           ) else array(
             select distinct smt.teacher_id
             from public.schedule_master_teachers smt
             where smt.schedule_id = sm.id and smt.teacher_id is not null
             order by smt.teacher_id
           ) end as teacher_ids,
           'MASTER_OR_OVERRIDE'::text as source
    from public.schedule_master sm
    left join public.schedule_incidentals si
      on si.class_id = sm.class_id and si.schedule_date = p_schedule_date
     and si.period = p_period and si.deleted_at is null and si.kind = 'OVERRIDE'
    where sm.day_of_week = v_day and sm.period = p_period
      and sm.is_active = true and sm.deleted_at is null
      and sm.class_id <> p_class_id
      and not exists (
        select 1 from public.academic_events ae
        where ae.status = 'ACTIVE'
          and p_schedule_date between ae.date_start and ae.date_end
          and (ae.scope = 'ALL' or (ae.scope = 'CLASS' and ae.class_id = sm.class_id))
          and (ae.period_start is null or p_period between ae.period_start and ae.period_end)
      )
    union all
    select si.class_id, null::text, si.override_subject,
           si.override_room_id,
           array(
             select distinct ito.teacher_id
             from public.schedule_incidental_teacher_overrides ito
             where ito.incidental_id = si.id and ito.action = 'SET'
               and ito.teacher_id is not null
             order by ito.teacher_id
           ),
           'ADDITIONAL'::text
    from public.schedule_incidentals si
    where si.schedule_date = p_schedule_date and si.period = p_period
      and si.deleted_at is null and si.kind = 'ADDITIONAL'
      and si.class_id <> p_class_id
  ), assessed_slots as (
    select e.*, c.display_name as class_name,
           (
             coalesce(p_is_combined, false)
             and nullif(trim(coalesce(p_room_id, '')), '') is not null
             and e.room_id = p_room_id
             and lower(trim(coalesce(e.subject, ''))) = lower(v_subject)
             and cardinality(e.teacher_ids) > 0
             and e.teacher_ids @> p_teacher_ids
             and p_teacher_ids @> e.teacher_ids
           ) as shared_session
    from effective_slots e
    join public.classes c on c.id = e.class_id
  )
  select coalesce(bool_or(
      nullif(trim(coalesce(p_room_id, '')), '') is not null
      and a.room_id = p_room_id and not a.shared_session
    ), false),
    coalesce(jsonb_agg(distinct jsonb_build_object(
      'class_name', a.class_name,
      'subject', a.subject,
      'source', a.source
    )) filter (where a.teacher_ids && p_teacher_ids and not a.shared_session), '[]'::jsonb)
  into v_room_conflict, v_teacher_conflicts
  from assessed_slots a;

  -- RC3: Occupied rooms are an OPERATIONAL WARNING, not a write rejection.
  -- The dated conflict remains visible in Conflict Center and Jadwal Ruangan,
  -- where staff can relocate either class for this single date.
  -- Do not disable the single-class/day/period uniqueness, staff authorization,
  -- teacher confirmation, or active-room validation above.

  if jsonb_array_length(v_teacher_conflicts) > 0 and not coalesce(p_allow_teacher_conflict, false) then
    raise exception 'TEACHER_SLOT_CONFLICT_CONFIRM_REQUIRED';
  end if;

  if v_id is not null then
    select jsonb_build_object(
      'row', to_jsonb(si),
      'teachers', coalesce((select jsonb_agg(to_jsonb(ito) order by ito.position) from public.schedule_incidental_teacher_overrides ito where ito.incidental_id = si.id), '[]'::jsonb)
    ) into v_before
    from public.schedule_incidentals si
    where si.id = v_id and si.deleted_at is null;
    if v_before is null then raise exception 'INCIDENTAL_NOT_FOUND'; end if;

    update public.schedule_incidentals
       set schedule_date = p_schedule_date,
           class_id = p_class_id,
           period = p_period,
           kind = v_kind,
           override_subject = v_subject,
           override_room_id = nullif(trim(coalesce(p_room_id, '')), ''),
           override_is_combined = coalesce(p_is_combined, false),
           override_class_mode = case when coalesce(p_is_combined, false) then 'COMBINED' else 'NORMAL' end,
           override_special_note = nullif(trim(coalesce(p_special_note, '')), ''),
           reason = nullif(trim(coalesce(p_reason, '')), ''),
           incidental_type = nullif(trim(coalesce(p_incidental_type, '')), ''),
           updated_at = now()
     where id = v_id;
  else
    insert into public.schedule_incidentals(
      schedule_date, class_id, period, kind,
      override_subject, override_room_id, override_is_combined, override_class_mode,
      override_special_note, reason, incidental_type
    ) values (
      p_schedule_date, p_class_id, p_period, v_kind,
      v_subject, nullif(trim(coalesce(p_room_id, '')), ''), coalesce(p_is_combined, false),
      case when coalesce(p_is_combined, false) then 'COMBINED' else 'NORMAL' end,
      nullif(trim(coalesce(p_special_note, '')), ''),
      nullif(trim(coalesce(p_reason, '')), ''),
      nullif(trim(coalesce(p_incidental_type, '')), '')
    ) returning id into v_id;
  end if;

  delete from public.schedule_incidental_teacher_overrides where incidental_id = v_id;
  for v_position in 1..array_length(p_teacher_ids, 1)
  loop
    v_teacher_id := p_teacher_ids[v_position];
    if v_teacher_id is null or not exists(select 1 from public.teachers where id = v_teacher_id and is_active = true) then
      raise exception 'TEACHER_NOT_FOUND:%', v_position;
    end if;
    insert into public.schedule_incidental_teacher_overrides(
      incidental_id, position, action, teacher_id, teacher_name_snapshot
    ) values (
      v_id, v_position, 'SET', v_teacher_id, coalesce(p_teacher_names[v_position], '')
    );
  end loop;

  insert into public.audit_logs(actor_user_id, action, entity_type, entity_id, before_data, after_data)
  values (
    v_actor,
    case when p_incidental_id is null then 'SCHEDULE_INCIDENTAL_INSERT' else 'SCHEDULE_INCIDENTAL_UPDATE' end,
    'SCHEDULE_INCIDENTAL',
    v_id::text,
    v_before,
    jsonb_build_object(
      'schedule_date', p_schedule_date,
      'class_id', p_class_id,
      'period', p_period,
      'kind', v_kind,
      'subject', v_subject,
      'room_id', p_room_id,
      'teacher_ids', p_teacher_ids,
      'teacher_names', p_teacher_names,
      'room_conflict_warning', v_room_conflict,
      'teacher_conflict_override', jsonb_array_length(v_teacher_conflicts) > 0,
      'teacher_conflicts', v_teacher_conflicts,
      'reason', p_reason,
      'incidental_type', p_incidental_type
    )
  );

  return v_id;
end;
$$;

CREATE OR REPLACE FUNCTION public.ejadwal_room_conflicts_rc17(
 p_room_id text,p_date date,p_start time,p_end time,p_exclude_id uuid DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE v_result jsonb;
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS (SELECT 1 FROM public.user_roles
   WHERE user_id=auth.uid() AND role IN ('ADMIN','WAKASEK'))
 THEN RAISE EXCEPTION 'ADMIN_OR_WAKASEK_REQUIRED'; END IF;
 IF p_room_id IS NULL OR p_date IS NULL OR p_start IS NULL OR p_end IS NULL OR p_start>=p_end
 THEN RAISE EXCEPTION 'INVALID_ROOM_DATE_OR_TIME'; END IF;
 SELECT coalesce(jsonb_agg(to_jsonb(conflicts) ORDER BY conflict_type,label), '[]'::jsonb)
 INTO v_result FROM (
   SELECT 'EVENT'::text AS conflict_type, r.title AS label,
     r.start_time::text AS starts, r.end_time::text AS ends
   FROM public.room_event_reservations r WHERE r.room_id=p_room_id
     AND r.event_date=p_date AND r.status='ACTIVE'
     AND (p_exclude_id IS NULL OR r.id<>p_exclude_id)
     AND p_start<r.end_time AND p_end>r.start_time
   UNION ALL
   SELECT 'LESSON'::text, concat(c.code,' • JP',sm.period,' • ',sm.subject),
     coalesce(si.override_start_time,sm.start_time,public.ejadwal_period_start_rc17(sm.period))::text,
     coalesce(si.override_end_time,sm.end_time,public.ejadwal_period_end_rc17(sm.period))::text
   FROM public.schedule_master sm
   JOIN public.classes c ON c.id=sm.class_id
   LEFT JOIN LATERAL (
     SELECT s.override_room_id,s.override_room_cleared,s.override_start_time,s.override_end_time
     FROM public.schedule_incidentals s
     WHERE s.class_id=sm.class_id AND s.schedule_date=p_date AND s.period=sm.period
       AND s.deleted_at IS NULL
     ORDER BY s.updated_at DESC,s.id DESC LIMIT 1
   ) si ON true
   WHERE sm.is_active AND sm.deleted_at IS NULL
     AND sm.day_of_week=extract(isodow FROM p_date)::smallint
     AND (case when si.override_room_cleared then null else coalesce(si.override_room_id,sm.room_id) end)=p_room_id
     AND NOT EXISTS (SELECT 1 FROM public.academic_events ae WHERE ae.status='ACTIVE' AND ae.admin_group_code LIKE 'DATED-IMPORT-%' AND ae.event_name='JP kosong — Impor Jadwal' AND ae.event_type='Perubahan Jadwal' AND ae.scope='CLASS' AND ae.class_id=sm.class_id AND ae.date_start=p_date AND ae.date_end=p_date AND ae.period_start=sm.period AND ae.period_end=sm.period)
     AND p_start<coalesce(si.override_end_time,sm.end_time,public.ejadwal_period_end_rc17(sm.period))
     AND p_end>coalesce(si.override_start_time,sm.start_time,public.ejadwal_period_start_rc17(sm.period))
   UNION ALL
   SELECT 'ADDITIONAL_LESSON'::text,concat(c.code,' • JP',si.period,' • ',coalesce(si.override_subject,'Kegiatan Insidental')),
     coalesce(si.override_start_time,public.ejadwal_period_start_rc17(si.period))::text,
     coalesce(si.override_end_time,public.ejadwal_period_end_rc17(si.period))::text
   FROM public.schedule_incidentals si JOIN public.classes c ON c.id=si.class_id
   WHERE si.schedule_date=p_date AND si.deleted_at IS NULL AND si.kind='ADDITIONAL'
     AND si.override_room_id=p_room_id
     AND NOT EXISTS(SELECT 1 FROM public.schedule_master sm WHERE sm.class_id=si.class_id
       AND sm.period=si.period AND sm.day_of_week=extract(isodow FROM p_date)::smallint
       AND sm.deleted_at IS NULL AND sm.is_active)
     AND p_start<coalesce(si.override_end_time,public.ejadwal_period_end_rc17(si.period))
     AND p_end>coalesce(si.override_start_time,public.ejadwal_period_start_rc17(si.period))
   UNION ALL
   SELECT 'BLOCKED_ROOM'::text,coalesce(ru.reason,'Ruangan tidak tersedia'),
      CASE WHEN ru.period_start IS NULL THEN '00:00' ELSE public.ejadwal_period_start_rc17(ru.period_start)::text END,
      CASE WHEN ru.period_end IS NULL THEN '23:59' ELSE public.ejadwal_period_end_rc17(ru.period_end)::text END
   FROM public.room_unavailability ru WHERE ru.room_id=p_room_id
     AND p_date BETWEEN ru.date_start AND ru.date_end
     AND ru.status='ACTIVE' AND ru.deleted_at IS NULL
     AND (ru.period_start IS NULL OR
       (p_start<public.ejadwal_period_end_rc17(ru.period_end) AND
        p_end>public.ejadwal_period_start_rc17(ru.period_start)))
 ) conflicts;
 RETURN v_result;
END; $$;
notify pgrst, 'reload schema';
commit;
