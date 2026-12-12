-- EX-RC.3.6 candidate. Apply in staging first. No business rows change on installation.
BEGIN;
create or replace function public.ejadwal_update_published_exam_period_v1(
 p_event_id uuid,p_title text,p_date_start date,p_date_end date,p_expected_updated_at timestamptz,p_reviewed boolean
) returns timestamptz language plpgsql security definer set search_path='' as $$
declare e public.ejadwal_exam_events%rowtype; stamp timestamptz; r record; ns int; nc int; nx int;
begin
 if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
 if p_reviewed is distinct from true or p_title is null or char_length(btrim(p_title)) not between 1 and 160 or p_date_start is null or p_date_end is null or p_date_end<p_date_start then raise exception 'Invalid or unreviewed exam period' using errcode='22023'; end if;
 -- Same global lock used by published-period overlap validation.
 perform pg_advisory_xact_lock(20261204,2);
 select * into e from public.ejadwal_exam_events where id=p_event_id for update;
 if not found or e.deleted_at is not null or e.status<>'PUBLISHED' or e.updated_at is distinct from p_expected_updated_at then raise exception 'Exam changed or locked; reload first' using errcode='40001'; end if;
 if exists(select 1 from public.ejadwal_exam_events x where x.id<>e.id and x.deleted_at is null and x.status in ('PUBLISHED','FINALIZED') and x.date_start<=p_date_end and p_date_start<=x.date_end) then raise exception 'Published exam periods overlap' using errcode='22023'; end if;
 -- All excluded dates, not merely rooms, are cancelled. Preserve history and subjects.
 -- Archived exam leave cannot block future pending requests; regular leave is untouched.
 for r in select * from public.ejadwal_exam_badal where event_id=e.id and deleted_at is null and exam_date not between p_date_start and p_date_end for update loop
  update public.ejadwal_exam_badal b set deleted_at=clock_timestamp(),updated_at=greatest(clock_timestamp(),b.updated_at+interval '1 microsecond'),updated_by=auth.uid() where (b.event_id,b.exam_date,b.session_code,b.room_code,b.supervisor_no)=(r.event_id,r.exam_date,r.session_code,r.room_code,r.supervisor_no);
  insert into public.ejadwal_exam_maintenance_audit(event_id,action,actor,before_data,after_data) select e.id,'BADAL_DELETE',auth.uid(),to_jsonb(r),to_jsonb(b)||jsonb_build_object('cause','PERIOD_RESIZE') from public.ejadwal_exam_badal b where (b.event_id,b.exam_date,b.session_code,b.room_code,b.supervisor_no)=(r.event_id,r.exam_date,r.session_code,r.room_code,r.supervisor_no);
 end loop;
 for r in select * from public.ejadwal_exam_leave_requests where event_id=e.id and deleted_at is null and exam_date not between p_date_start and p_date_end for update loop
  update public.ejadwal_exam_leave_requests l set deleted_at=clock_timestamp(),updated_at=greatest(clock_timestamp(),l.updated_at+interval '1 microsecond') where l.id=r.id;
  insert into public.ejadwal_exam_maintenance_audit(event_id,action,actor,before_data,after_data) select e.id,'LEAVE_DELETE',auth.uid(),to_jsonb(r),to_jsonb(l)||jsonb_build_object('cause','PERIOD_RESIZE') from public.ejadwal_exam_leave_requests l where l.id=r.id;
 end loop;
 -- Keep before-images in the maintenance audit even though records are retained.
 with prior as materialized (select * from public.ejadwal_exam_controlling where event_id=e.id and deleted_at is null and exam_date not between p_date_start and p_date_end), changed as (update public.ejadwal_exam_controlling c set deleted_at=clock_timestamp(),updated_at=greatest(clock_timestamp(),c.updated_at+interval '1 microsecond'),updated_by=auth.uid() from prior p where c.id=p.id returning c.*)
 insert into public.ejadwal_exam_maintenance_audit(event_id,action,actor,before_data,after_data) select e.id,'PERIOD_CONTROL_ARCHIVE',auth.uid(),to_jsonb(p),to_jsonb(c) from prior p join changed c using(id);
 get diagnostics nc=row_count;
 with prior as materialized (select * from public.ejadwal_exam_slots where event_id=e.id and deleted_at is null and exam_date not between p_date_start and p_date_end), changed as (update public.ejadwal_exam_slots s set deleted_at=clock_timestamp() from prior p where (s.event_id,s.exam_date,s.session_code,s.room_code,s.supervisor_no)=(p.event_id,p.exam_date,p.session_code,p.room_code,p.supervisor_no) returning s.*)
 insert into public.ejadwal_exam_maintenance_audit(event_id,action,actor,before_data,after_data) select e.id,'PERIOD_SLOT_ARCHIVE',auth.uid(),to_jsonb(p),to_jsonb(c) from prior p join changed c using(event_id,exam_date,session_code,room_code,supervisor_no);
 get diagnostics nx=row_count;
 with prior as materialized (select * from public.ejadwal_exam_sessions where event_id=e.id and deleted_at is null and exam_date not between p_date_start and p_date_end), changed as (update public.ejadwal_exam_sessions s set deleted_at=clock_timestamp() from prior p where (s.event_id,s.exam_date,s.session_code)=(p.event_id,p.exam_date,p.session_code) returning s.*)
 insert into public.ejadwal_exam_maintenance_audit(event_id,action,actor,before_data,after_data) select e.id,'PERIOD_SESSION_ARCHIVE',auth.uid(),to_jsonb(p),to_jsonb(c) from prior p join changed c using(event_id,exam_date,session_code);
 get diagnostics ns=row_count;
 update public.ejadwal_exam_events set title=btrim(p_title),date_start=p_date_start,date_end=p_date_end,updated_at=greatest(clock_timestamp(),e.updated_at+interval '1 microsecond'),updated_by=auth.uid() where id=e.id returning updated_at into stamp;
 insert into public.ejadwal_exam_maintenance_audit(event_id,action,actor,before_data,after_data) select e.id,'PUBLISHED_PERIOD_UPDATE',auth.uid(),to_jsonb(e),to_jsonb(x)||jsonb_build_object('archived_sessions',ns,'archived_slots',nx,'archived_controls',nc) from public.ejadwal_exam_events x where x.id=e.id;
 return stamp;
end $$;
revoke all on function public.ejadwal_update_published_exam_period_v1(uuid,text,date,date,timestamptz,boolean) from public,anon,authenticated;
grant execute on function public.ejadwal_update_published_exam_period_v1(uuid,text,date,date,timestamptz,boolean) to authenticated;

-- Atomic dated import. Uses existing date/class/JP identities and academic-event cancellation.
-- No changes to the recurring schedule, leave, regular Badal or room master.
create or replace function public.ejadwal_publish_dated_schedule_import_v1(p_rows jsonb,p_replace_day boolean,p_source text,p_reviewed boolean)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); batch text:='DATED-IMPORT-'||gen_random_uuid()::text; r record; inserted int:=0; archived int:=0; suppressed int:=0; before_j jsonb; scope_j jsonb;
begin
 if actor is null or not coalesce(public.current_user_has_role('ADMIN'),false) then raise exception 'ADMIN required' using errcode='42501'; end if;
 if p_reviewed is distinct from true or p_replace_day is null or jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows)=0 then raise exception 'Empty or unreviewed import' using errcode='22023'; end if;
 -- Prevent concurrent date/slot writers; consistent date/JP ordering. Scope is exact class/date pairs.
 for r in select distinct a.schedule_date,g.period from jsonb_to_recordset(p_rows) as a(schedule_date date) cross join generate_series(0,6) as g(period) order by a.schedule_date,g.period loop
  if r.schedule_date is null then raise exception 'Missing date'; end if;
  perform pg_advisory_xact_lock(hashtext(r.schedule_date::text||':'||r.period::text));
 end loop;
 -- Serialize writes which do not use the existing per-slot advisory lock, including legacy imports.
 lock table public.schedule_incidentals in share row exclusive mode;
 lock table public.academic_events in share row exclusive mode;
 if exists(select 1 from jsonb_to_recordset(p_rows) as a(schedule_date date,class_id uuid,period smallint,start_time time,end_time time,subject text,is_combined boolean,teacher_ids uuid[]) where a.schedule_date is null or a.class_id is null or a.period is null or a.period not between 0 and 6 or a.start_time is null or a.end_time is null or a.start_time>=a.end_time or nullif(btrim(a.subject),'') is null or a.is_combined is null or coalesce(cardinality(a.teacher_ids),0) not between 1 and 6 or array_position(a.teacher_ids,null) is not null or cardinality(a.teacher_ids)<>(select count(distinct t) from unnest(a.teacher_ids) t) or not exists(select 1 from public.classes c where c.id=a.class_id and c.is_active) or exists(select 1 from unnest(a.teacher_ids) t(id) where not exists(select 1 from public.teachers q where q.id=t.id and q.is_active))) then raise exception 'Invalid class, period, time, subject or teacher team' using errcode='22023'; end if;
 if exists(select 1 from jsonb_to_recordset(p_rows) as a(schedule_date date,class_id uuid,period smallint) group by a.schedule_date,a.class_id,a.period having count(*)>1) then raise exception 'Duplicate class/date/JP' using errcode='22023'; end if;
 if exists(with x as materialized (select * from jsonb_to_recordset(p_rows) as a(schedule_date date,class_id uuid,period smallint,start_time time,end_time time,subject text,is_combined boolean,teacher_ids uuid[])) select 1 from x a join x b on a.schedule_date=b.schedule_date and a.start_time<b.end_time and b.start_time<a.end_time and (a.class_id,a.period)<(b.class_id,b.period) where a.class_id=b.class_id or (a.teacher_ids&&b.teacher_ids and not(a.is_combined and b.is_combined and a.period=b.period and a.start_time=b.start_time and a.end_time=b.end_time and lower(btrim(a.subject))=lower(btrim(b.subject)) and a.teacher_ids@>b.teacher_ids and b.teacher_ids@>a.teacher_ids))) then raise exception 'Teacher/class interval conflict inside import' using errcode='22023'; end if;
 -- The normal-mode import does not change exam periods. An overlapping published
 -- exam can still control automatic mode; the preview explicitly warns staff.
 -- Archive ONLY old incidentals in explicitly reviewed date/class scope. Include teacher overrides in audit.
 select coalesce(jsonb_agg(jsonb_build_object('row',to_jsonb(si),'teachers',coalesce((select jsonb_agg(to_jsonb(t) order by t.position) from public.schedule_incidental_teacher_overrides t where t.incidental_id=si.id),'[]'::jsonb))),'[]'::jsonb) into before_j from public.schedule_incidentals si where si.deleted_at is null and exists(select 1 from jsonb_to_recordset(p_rows) as a(schedule_date date,class_id uuid,period smallint) where a.schedule_date=si.schedule_date and a.class_id=si.class_id and (a.period=si.period or (p_replace_day and si.period between 1 and 6)));
 update public.schedule_incidentals si set deleted_at=clock_timestamp(),deleted_by=actor,updated_at=clock_timestamp() where si.deleted_at is null and exists(select 1 from jsonb_to_recordset(p_rows) as a(schedule_date date,class_id uuid,period smallint) where a.schedule_date=si.schedule_date and a.class_id=si.class_id and (a.period=si.period or (p_replace_day and si.period between 1 and 6)));
 get diagnostics archived=row_count;
 -- Existing import-generated cancellations only, leaving unrelated calendar events intact.
 perform set_config('ejadwal.calendar_bulk_mode','on',true);
 update public.academic_events ae set status='INACTIVE' where ae.status='ACTIVE' and ae.admin_group_code like 'DATED-IMPORT-%' and ae.date_start=ae.date_end and ae.period_start=ae.period_end and exists(select 1 from jsonb_to_recordset(p_rows) as a(schedule_date date,class_id uuid,period smallint) where a.schedule_date=ae.date_start and a.class_id=ae.class_id and (a.period=ae.period_start or (p_replace_day and ae.period_start between 1 and 6)));
 -- One set-based insert of new dated lessons and teacher teams; inherited room is not fabricated.
 with input as materialized (select * from jsonb_to_recordset(p_rows) as a(schedule_date date,class_id uuid,period smallint,start_time time,end_time time,subject text,is_combined boolean,teacher_ids uuid[])), new_rows as (
 insert into public.schedule_incidentals(schedule_date,class_id,period,kind,override_subject,override_start_time,override_end_time,override_is_combined,override_class_mode,reason,incidental_type)
 select a.schedule_date,a.class_id,a.period,case when exists(select 1 from public.schedule_master m where m.class_id=a.class_id and m.day_of_week=extract(isodow from a.schedule_date) and m.period=a.period and m.is_active and m.deleted_at is null) then 'OVERRIDE' else 'ADDITIONAL' end,btrim(a.subject),a.start_time,a.end_time,a.is_combined,case when a.is_combined then 'COMBINED' else 'NORMAL' end,'Impor Jadwal • '||batch,'Perubahan Jadwal' from input a returning id,schedule_date,class_id,period
 ), teams as (insert into public.schedule_incidental_teacher_overrides(incidental_id,position,action,teacher_id,teacher_name_snapshot)
 select n.id,t.position::smallint,'SET',q.id,q.full_name from new_rows n join input a using(schedule_date,class_id,period) cross join lateral unnest(a.teacher_ids) with ordinality t(id,position) join public.teachers q on q.id=t.id returning incidental_id)
 select count(*) into inserted from new_rows;
 if inserted<>jsonb_array_length(p_rows) then raise exception 'Incomplete import'; end if;
 if p_replace_day then
  with input as materialized (select * from jsonb_to_recordset(p_rows) as a(schedule_date date,class_id uuid,period smallint)), targets as (select distinct schedule_date,class_id from input)
  insert into public.academic_events(admin_group_code,date_start,date_end,event_name,event_type,scope,class_id,period_start,period_end,status)
  select batch,t.schedule_date,t.schedule_date,'JP kosong — Impor Jadwal','Perubahan Jadwal','CLASS',t.class_id,g.period,g.period,'ACTIVE' from targets t cross join generate_series(1,6) g(period) where not exists(select 1 from input a where (a.schedule_date,a.class_id,a.period)=(t.schedule_date,t.class_id,g.period));
  get diagnostics suppressed=row_count;
 end if;
 perform set_config('ejadwal.calendar_bulk_mode','off',true);
 select jsonb_agg(to_jsonb(t)) into scope_j from (select distinct schedule_date,class_id from jsonb_to_recordset(p_rows) as a(schedule_date date,class_id uuid)) t;
 -- Existing version capture recognizes SCHEDULE_IMPORT_PUBLISH; records one snapshot at commit.
 insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,before_data,after_data) values(actor,'SCHEDULE_IMPORT_PUBLISH','SCHEDULE_INCIDENTAL',batch,jsonb_build_object('archived_incidentals',before_j),jsonb_build_object('mode','DATED_IMPORT','source',p_source,'inserted',inserted,'archived',archived,'suppressed',suppressed,'replace_day',p_replace_day,'scope',scope_j));
 return jsonb_build_object('batch',batch,'inserted',inserted,'archived',archived,'suppressed',suppressed);
end $$;
revoke all on function public.ejadwal_publish_dated_schedule_import_v1(jsonb,boolean,text,boolean) from public,anon,authenticated;
grant execute on function public.ejadwal_publish_dated_schedule_import_v1(jsonb,boolean,text,boolean) to authenticated;

-- Allow future published date import after shrinking a period; exclude archived sessions.
create or replace function public.ejadwal_import_exam_dates_v1(p_event_id uuid,p_expected_updated_at timestamptz,p_payload jsonb,p_confirm_overwrite boolean,p_reviewed boolean)
returns timestamptz language plpgsql security definer set search_path='' as $$
declare e public.ejadwal_exam_events%rowtype; k text; stamp timestamptz; previous_control jsonb; next_control jsonb; target_dates date[]; before_j jsonb;
begin
  if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
  select * into e from public.ejadwal_exam_events where id=p_event_id for update;
  if not found or e.deleted_at is not null or e.status not in ('DRAFT','PUBLISHED') or e.updated_at is distinct from p_expected_updated_at then raise exception 'Exam changed or finalized; reload before importing' using errcode='40001'; end if;
  if jsonb_typeof(p_payload) is distinct from 'object' or pg_column_size(p_payload)>4000000 then raise exception 'Invalid exam draft payload' using errcode='22023'; end if;
  foreach k in array array['sessions','rooms','room_classes','slots','subjects'] loop
    if jsonb_typeof(p_payload->k) is distinct from 'array' then raise exception 'Missing array: %',k using errcode='22023'; end if;
  end loop;
  if jsonb_array_length(p_payload->'sessions') not between 1 and 500 or jsonb_array_length(p_payload->'rooms') not between 1 and 200 or jsonb_array_length(p_payload->'room_classes')>3000 or jsonb_array_length(p_payload->'slots') not between 1 and 10000 or jsonb_array_length(p_payload->'subjects')>30000 then raise exception 'Exam draft exceeds limits or is empty' using errcode='22023'; end if;
  if jsonb_typeof(p_payload->'controlling') is distinct from 'array' or jsonb_array_length(p_payload->'controlling')>10000 then raise exception 'Explicit controlling array required'; end if;
  if e.status='DRAFT' then return public.ejadwal_replace_exam_draft_data_v2(p_event_id,p_expected_updated_at,p_payload); end if;
  if p_reviewed is distinct from true then raise exception 'Review cross-context conflicts before published import'; end if;
  -- Only dates containing an actual imported duty are selected; blank template days never erase data.
  select array_agg(distinct d) into target_dates from (
    select r.exam_date d from jsonb_to_recordset(p_payload->'slots') r(exam_date date)
    union select r.exam_date from jsonb_to_recordset(p_payload->'controlling') r(exam_date date)
  ) x;
  if not exists(select 1 from jsonb_to_recordset(p_payload->'slots') r(session_code text) where r.session_code<>'HR') then raise exception 'No exam slots to import'; end if;
  if target_dates is null or array_position(target_dates,null) is not null or exists(select 1 from unnest(target_dates) d where d not between e.date_start and e.date_end) then raise exception 'Invalid import dates'; end if;
  if exists(select 1 from public.ejadwal_exam_sessions s where s.event_id=e.id and s.exam_date=any(target_dates)) and p_confirm_overwrite is distinct from true then raise exception 'Existing dates require overwrite confirmation'; end if;
  if coalesce(p_payload->>'supervisor_schema','')<>'2' and (exists(select 1 from jsonb_to_recordset(p_payload->'slots') r(supervisor_no integer) where coalesce(r.supervisor_no,1)<>1) or exists(select 1 from public.ejadwal_exam_slots s where s.event_id=e.id and s.supervisor_no=2 and s.exam_date=any(target_dates))) then raise exception 'Multiple supervisors exist; use updated EX06.1 importer'; end if;
  if coalesce(p_payload->>'split_session_schema','')='1' then p_payload:=public.ejadwal_exam_retain_split_import_v1(e.id,p_payload); end if;
  if coalesce(p_payload->>'split_session_schema','')<>'1' and (exists(select 1 from jsonb_to_recordset(p_payload->'sessions') r(session_code text) where r.session_code ~ '[IA]$') or exists(select 1 from public.ejadwal_exam_sessions s where s.event_id=e.id and s.deleted_at is null and s.session_code ~ '[IA]$' and s.exam_date=any(target_dates))) then raise exception 'Use updated split-session importer'; end if;
  -- Leave attaches to session identity, not clock time. Keep active referenced sessions.
  if exists(select 1 from public.ejadwal_exam_leave_requests l cross join lateral unnest(l.session_codes) as codes(code)
     where l.event_id=e.id and l.exam_date=any(target_dates) and l.deleted_at is null and l.status in ('PENDING','APPROVED')
     and not exists(select 1 from jsonb_to_recordset(p_payload->'sessions') r(exam_date date,session_code text) where r.exam_date=l.exam_date and r.session_code=codes.code)) then
    raise exception 'Import removes a session with active leave; correct the session manually'; end if;
  -- Keep the original identity and subjects of slots with any Badal history, including archived Badal.
  if exists(select 1 from public.ejadwal_exam_badal b join public.ejadwal_exam_slots s using(event_id,exam_date,session_code,room_code,supervisor_no)
    where b.event_id=e.id and b.exam_date=any(target_dates) and (
      (s.deleted_at is null and not exists(select 1 from jsonb_to_recordset(p_payload->'slots') r(exam_date date,session_code text,room_code text,teacher_id uuid,supervisor_no integer) where (r.exam_date,r.session_code,r.room_code,coalesce(r.supervisor_no,1))=(s.exam_date,s.session_code,s.room_code,s.supervisor_no) and r.teacher_id is not distinct from s.teacher_id))
      or (s.deleted_at is not null and exists(select 1 from jsonb_to_recordset(p_payload->'slots') r(exam_date date,session_code text,room_code text,supervisor_no integer) where (r.exam_date,r.session_code,r.room_code,coalesce(r.supervisor_no,1))=(s.exam_date,s.session_code,s.room_code,s.supervisor_no)))
      or (s.deleted_at is null and (select coalesce(jsonb_agg(jsonb_build_array(p.class_id,p.subject) order by p.class_id),'[]'::jsonb) from public.ejadwal_exam_slot_subjects p where (p.event_id,p.exam_date,p.session_code,p.room_code)=(s.event_id,s.exam_date,s.session_code,s.room_code)) is distinct from (select coalesce(jsonb_agg(jsonb_build_array(r.class_id,btrim(r.subject)) order by r.class_id),'[]'::jsonb) from jsonb_to_recordset(p_payload->'subjects') r(exam_date date,session_code text,room_code text,class_id uuid,subject text) where (r.exam_date,r.session_code,r.room_code)=(s.exam_date,s.session_code,s.room_code)))
    )) then raise exception 'Import changes a slot with Badal history; retain its original teacher and subjects or correct manually'; end if;
  if exists(select 1 from jsonb_to_recordset(p_payload->'subjects') r(exam_date date) where r.exam_date is null or not(r.exam_date=any(target_dates))) then raise exception 'Subject outside target dates'; end if;
  select jsonb_build_object('dates',to_jsonb(target_dates),'sessions',(select coalesce(jsonb_agg(to_jsonb(s)),'[]'::jsonb) from public.ejadwal_exam_sessions s where s.event_id=e.id and s.exam_date=any(target_dates)), 'slots',(select coalesce(jsonb_agg(to_jsonb(s)),'[]'::jsonb) from public.ejadwal_exam_slots s where s.event_id=e.id and s.exam_date=any(target_dates)), 'subjects',(select coalesce(jsonb_agg(to_jsonb(s)),'[]'::jsonb) from public.ejadwal_exam_slot_subjects s where s.event_id=e.id and s.exam_date=any(target_dates)), 'controlling',(select coalesce(jsonb_agg(to_jsonb(s)),'[]'::jsonb) from public.ejadwal_exam_controlling s where s.event_id=e.id and s.exam_date=any(target_dates))) into before_j;
  -- Keep archived controlling rows and session keys; archive the previous active duties.
  update public.ejadwal_exam_controlling set deleted_at=clock_timestamp(),updated_at=clock_timestamp(),updated_by=auth.uid() where event_id=e.id and exam_date=any(target_dates) and deleted_at is null;
  update public.ejadwal_exam_slots set deleted_at=clock_timestamp() where event_id=e.id and exam_date=any(target_dates) and deleted_at is null;
  update public.ejadwal_exam_sessions set deleted_at=clock_timestamp() where event_id=e.id and exam_date=any(target_dates) and deleted_at is null;
  insert into public.ejadwal_exam_sessions(event_id,exam_date,session_code,start_time,end_time)
  select p_event_id,r.exam_date,r.session_code,r.start_time,r.end_time from jsonb_to_recordset(p_payload->'sessions') as r(exam_date date,session_code text,start_time time,end_time time) where r.exam_date=any(target_dates)
  on conflict(event_id,exam_date,session_code) do update set start_time=excluded.start_time,end_time=excluded.end_time,deleted_at=null;
  if exists(select 1 from public.ejadwal_exam_sessions s where s.event_id=p_event_id and s.deleted_at is null and s.exam_date not between e.date_start and e.date_end) then raise exception 'Session outside exam period' using errcode='22023'; end if;
  if exists(select 1 from public.ejadwal_exam_sessions a join public.ejadwal_exam_sessions b on b.event_id=a.event_id and b.exam_date=a.exam_date and b.session_code>a.session_code and not exists(select 1 from public.ejadwal_exam_session_timing o where o.event_id=a.event_id and o.exam_date=a.exam_date and o.session_code in (a.session_code,b.session_code)) and not public.ejadwal_exam_sessions_compatible_v1(a.session_code,a.start_time,a.end_time,b.session_code,b.start_time,b.end_time) where a.event_id=p_event_id and a.exam_date=any(target_dates) and a.deleted_at is null and b.deleted_at is null) then raise exception 'Overlapping exam sessions' using errcode='22023'; end if;
  insert into public.ejadwal_exam_rooms(event_id,room_code,physical_room_id)
  select p_event_id,r.room_code,r.physical_room_id from jsonb_to_recordset(p_payload->'rooms') as r(room_code text,physical_room_id text) on conflict(event_id,room_code) do nothing;
  insert into public.ejadwal_exam_room_classes(event_id,room_code,class_id)
  select p_event_id,r.room_code,r.class_id from jsonb_to_recordset(p_payload->'room_classes') as r(room_code text,class_id uuid) on conflict do nothing;
  insert into public.ejadwal_exam_slots(event_id,exam_date,session_code,room_code,teacher_id,supervisor_no)
  select p_event_id,r.exam_date,r.session_code,r.room_code,r.teacher_id,coalesce(r.supervisor_no,1) from jsonb_to_recordset(p_payload->'slots') as r(exam_date date,session_code text,room_code text,teacher_id uuid,supervisor_no integer)
  on conflict(event_id,exam_date,session_code,room_code,supervisor_no) do update set teacher_id=excluded.teacher_id,deleted_at=null;
  delete from public.ejadwal_exam_slot_subjects p using public.ejadwal_exam_slots s where (p.event_id,p.exam_date,p.session_code,p.room_code)=(s.event_id,s.exam_date,s.session_code,s.room_code) and s.event_id=e.id and s.exam_date=any(target_dates) and s.deleted_at is null;
  insert into public.ejadwal_exam_slot_subjects(event_id,exam_date,session_code,room_code,class_id,subject)
  select p_event_id,r.exam_date,r.session_code,r.room_code,r.class_id,btrim(r.subject) from jsonb_to_recordset(p_payload->'subjects') as r(exam_date date,session_code text,room_code text,class_id uuid,subject text);
  if exists(select 1 from jsonb_to_recordset(p_payload->'subjects') r(exam_date date,session_code text,room_code text) where not exists(select 1 from public.ejadwal_exam_slots s where s.event_id=e.id and s.exam_date=r.exam_date and s.session_code=r.session_code and s.room_code=r.room_code and s.deleted_at is null)) then raise exception 'Subject references inactive slot'; end if;
  if exists(select 1 from public.ejadwal_exam_room_classes r join public.classes c on c.id=r.class_id where r.event_id=p_event_id and exists(select 1 from jsonb_to_recordset(p_payload->'room_classes') x(room_code text,class_id uuid) where x.room_code=r.room_code and x.class_id=r.class_id) and not c.is_active) then raise exception 'Inactive class in exam draft' using errcode='22023'; end if;
  if exists(select 1 from public.ejadwal_exam_slots s join public.ejadwal_exam_sessions j using(event_id,exam_date,session_code) where s.event_id=e.id and s.exam_date=any(target_dates) and s.deleted_at is null and j.deleted_at is not null) then raise exception 'Slot references inactive session'; end if;
  if exists(select 1 from public.ejadwal_exam_slots s join public.teachers t on t.id=s.teacher_id where s.event_id=p_event_id and s.exam_date=any(target_dates) and s.deleted_at is null and not t.is_active) then raise exception 'Inactive teacher in exam draft' using errcode='22023'; end if;
  if exists(select 1 from public.ejadwal_exam_rooms r join public.rooms m on m.id=r.physical_room_id where r.event_id=p_event_id and exists(select 1 from jsonb_to_recordset(p_payload->'rooms') x(room_code text) where x.room_code=r.room_code) and m.status<>'ACTIVE') then raise exception 'Inactive physical room in exam draft' using errcode='22023'; end if;
  if exists(select 1 from public.ejadwal_exam_slots s where s.event_id=p_event_id and s.exam_date=any(target_dates) and s.deleted_at is null and s.session_code<>'HR' and not exists(select 1 from public.ejadwal_exam_slot_subjects p where (p.event_id,p.exam_date,p.session_code,p.room_code)=(s.event_id,s.exam_date,s.session_code,s.room_code))) then raise exception 'Exam slot has no class/subject' using errcode='22023'; end if;
  -- Same class may be split into multiple rooms, but must have the same subject in a given session.
  if exists(select 1 from public.ejadwal_exam_slot_subjects p where p.event_id=p_event_id and p.exam_date=any(target_dates) and exists(select 1 from public.ejadwal_exam_slots s where (s.event_id,s.exam_date,s.session_code,s.room_code)=(p.event_id,p.exam_date,p.session_code,p.room_code) and s.deleted_at is null) group by exam_date,session_code,class_id having count(distinct lower(btrim(subject)))>1) then raise exception 'Conflicting subjects for split class' using errcode='22023'; end if;
  if exists(select 1 from jsonb_to_recordset(coalesce(p_payload->'controlling','[]'::jsonb)) as r(exam_date date,session_code text,teacher_id uuid,area text)
    where r.teacher_id is null or not exists(select 1 from public.teachers t where t.id=r.teacher_id and t.is_active)
      or r.area is null or char_length(btrim(r.area)) not between 1 and 120
      or not exists(select 1 from public.ejadwal_exam_sessions j where j.event_id=e.id and j.exam_date=r.exam_date and j.session_code=r.session_code and j.deleted_at is null)
      or exists(select 1 from public.ejadwal_exam_slots a where a.event_id=e.id and a.exam_date=r.exam_date and a.session_code=r.session_code and a.teacher_id=r.teacher_id and a.deleted_at is null)
      or public.ejadwal_exam_regular_full_day_v1(r.teacher_id,r.exam_date)) then raise exception 'Invalid or unavailable controlling assignment'; end if;
  insert into public.ejadwal_exam_controlling(event_id,exam_date,session_code,teacher_id,area,updated_by)
    select e.id,r.exam_date,r.session_code,r.teacher_id,btrim(r.area),auth.uid() from jsonb_to_recordset(coalesce(p_payload->'controlling','[]'::jsonb)) as r(exam_date date,session_code text,teacher_id uuid,area text);
  if exists(select 1 from public.ejadwal_exam_effective_v1 s where s.event_id=e.id and s.exam_date=any(target_dates) and s.deleted_at is null and s.effective_teacher_id is not null group by s.exam_date,s.session_code,s.effective_teacher_id having count(*)>1) then raise exception 'Import conflicts with existing Badal'; end if;
  if exists(select 1 from public.ejadwal_exam_controlling c join public.ejadwal_exam_effective_v1 s on (s.event_id,s.exam_date,s.session_code,s.effective_teacher_id)=(c.event_id,c.exam_date,c.session_code,c.teacher_id) where c.event_id=e.id and c.exam_date=any(target_dates) and c.deleted_at is null and s.deleted_at is null) then raise exception 'Controlling conflicts with existing Badal'; end if;
  if exists(select 1 from public.ejadwal_exam_controlling c join public.ejadwal_exam_leave_requests l on l.event_id=c.event_id and l.exam_date=c.exam_date and l.teacher_id=c.teacher_id and public.ejadwal_exam_codes_overlap_v1(c.event_id,c.exam_date,array[c.session_code],l.session_codes) where c.event_id=e.id and c.exam_date=any(target_dates) and c.deleted_at is null and l.deleted_at is null and l.status in ('PENDING','APPROVED')) then raise exception 'Controller has active exam leave'; end if;
  insert into public.ejadwal_exam_maintenance_audit(event_id,action,actor,before_data,after_data) values(e.id,'PUBLISHED_DATE_IMPORT',auth.uid(),before_j,p_payload||jsonb_build_object('dates',to_jsonb(target_dates)));
  update public.ejadwal_exam_events set updated_at=greatest(clock_timestamp(),e.updated_at+interval '1 microsecond'),updated_by=auth.uid() where id=p_event_id returning updated_at into stamp;
  perform public.ejadwal_exam_assert_split_v1(e.id,target_dates);
  return stamp;
end $$;
notify pgrst, 'reload schema';
COMMIT;
