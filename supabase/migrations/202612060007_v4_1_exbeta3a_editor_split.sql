-- EX-BETA.3A: explicit split sessions; existing S1/S2/HR are shared, no historical rewrite.
-- Deploy after EX06.1 migration; back up and test in staging first.
begin;
alter table public.ejadwal_exam_sessions drop constraint ejadwal_exam_sessions_session_code_check;
alter table public.ejadwal_exam_sessions add constraint ejadwal_exam_sessions_session_code_check check(session_code ~ '^(HR|S[1-9][0-9]?[IA]?)$');
create or replace function public.ejadwal_exam_class_suffix_v1(p_gender text,p_name text,p_code text) returns text
language sql immutable set search_path='' as $$
 with x as (select case when upper(btrim(coalesce(p_name,''))) ~ '(^|[[:space:]])(I|IKHWAN)$' then 'I' when upper(btrim(coalesce(p_name,''))) ~ '(^|[[:space:]])(A|AKHWAT)$' then 'A' end n,
 case when upper(btrim(coalesce(p_code,''))) ~ '(^|[[:space:]])(I|IKHWAN)$' then 'I' when upper(btrim(coalesce(p_code,''))) ~ '(^|[[:space:]])(A|AKHWAT)$' then 'A' end c,
 case p_gender when 'IKHWAN' then 'I' when 'AKHWAT' then 'A' end g)
 select case when (n is not null and c is not null and n<>c) or (g is not null and ((n is not null and n<>g) or (c is not null and c<>g))) then null else coalesce(g,n,c) end from x
$$;
create or replace function public.ejadwal_exam_area_suffix_v1(area text) returns text language sql immutable set search_path='' as $$
 select case when upper(coalesce(area,'')) ~ '(^|[^A-Z])IKHWAN([^A-Z]|$)' and upper(coalesce(area,'')) !~ '(^|[^A-Z])AKHWAT([^A-Z]|$)' then 'I' when upper(coalesce(area,'')) ~ '(^|[^A-Z])AKHWAT([^A-Z]|$)' and upper(coalesce(area,'')) !~ '(^|[^A-Z])IKHWAN([^A-Z]|$)' then 'A' end
$$;

create or replace function public.ejadwal_exam_group_v1(code text) returns text
language sql immutable strict set search_path='' as $$ select case right(code,1) when 'I' then 'IKHWAN' when 'A' then 'AKHWAT' else 'SHARED' end $$;
create or replace function public.ejadwal_exam_sessions_compatible_v1(a text,ast time,aen time,b text,bst time,ben time) returns boolean
language sql immutable strict set search_path='' as $$
 select not (regexp_replace(a,'[IA]$','')=regexp_replace(b,'[IA]$','') and (public.ejadwal_exam_group_v1(a)='SHARED' or public.ejadwal_exam_group_v1(b)='SHARED'))
 and (not (ast<ben and bst<aen) or (public.ejadwal_exam_group_v1(a)<>public.ejadwal_exam_group_v1(b) and public.ejadwal_exam_group_v1(a)<>'SHARED' and public.ejadwal_exam_group_v1(b)<>'SHARED'))
$$;
-- A leave selects a time interval; any overlapping session is affected, regardless of group.
create or replace function public.ejadwal_exam_codes_overlap_v1(ev uuid,dt date,a text[],b text[]) returns boolean
language sql stable set search_path='' as $$
 select case when coalesce(a&&b,false) then true when not exists(select 1 from unnest(a||b) as codes(code) where code ~ '[IA]$') then false else exists(select 1 from public.ejadwal_exam_sessions x join public.ejadwal_exam_sessions y on y.event_id=x.event_id and y.exam_date=x.exam_date where x.event_id=ev and x.exam_date=dt and x.deleted_at is null and y.deleted_at is null and x.session_code=any(a) and y.session_code=any(b) and x.start_time<y.end_time and y.start_time<x.end_time) end
$$;
-- Cross-code invariants checked once per write transaction, under existing event row lock.
-- Same-code constraints and existing RPC checks remain in effect.
create or replace function public.ejadwal_exam_assert_split_v1(ev uuid,days date[] default null) returns void
language plpgsql security definer set search_path='' as $$
begin
 if not exists(select 1 from public.ejadwal_exam_sessions where event_id=ev and deleted_at is null and session_code ~ '[IA]$' and (days is null or exam_date=any(days))) then return; end if;
 if exists(select 1 from public.ejadwal_exam_sessions a join public.ejadwal_exam_sessions b on b.event_id=a.event_id and b.exam_date=a.exam_date and b.session_code>a.session_code where a.event_id=ev and (days is null or a.exam_date=any(days)) and a.deleted_at is null and b.deleted_at is null and not public.ejadwal_exam_sessions_compatible_v1(a.session_code,a.start_time,a.end_time,b.session_code,b.start_time,b.end_time)) then raise exception 'Overlapping sessions for same group or mixed shared/split session'; end if;
 if exists(select 1 from public.ejadwal_exam_slot_subjects p join public.classes c on c.id=p.class_id join public.ejadwal_exam_slots s on (s.event_id,s.exam_date,s.session_code,s.room_code,s.supervisor_no)=(p.event_id,p.exam_date,p.session_code,p.room_code,1) where p.event_id=ev and (days is null or p.exam_date=any(days)) and p.session_code ~ '[IA]$' and s.deleted_at is null and public.ejadwal_exam_class_suffix_v1(c.gender,c.display_name,c.code) is distinct from right(p.session_code,1)) then raise exception 'Class gender does not match split session'; end if;
 if exists(select 1 from public.ejadwal_exam_slots a join public.ejadwal_exam_slots b on b.event_id=a.event_id and b.exam_date=a.exam_date and b.session_code>a.session_code and b.room_code=a.room_code join public.ejadwal_exam_sessions x on (x.event_id,x.exam_date,x.session_code)=(a.event_id,a.exam_date,a.session_code) join public.ejadwal_exam_sessions y on (y.event_id,y.exam_date,y.session_code)=(b.event_id,b.exam_date,b.session_code) where a.event_id=ev and (days is null or a.exam_date=any(days)) and a.deleted_at is null and b.deleted_at is null and x.deleted_at is null and y.deleted_at is null and x.start_time<y.end_time and y.start_time<x.end_time) then raise exception 'Room double-booked across split sessions'; end if;
 if exists(with duties as materialized (
  select s.exam_date,s.session_code,s.effective_teacher_id as teacher_id,j.start_time,j.end_time from public.ejadwal_exam_effective_v1 s join public.ejadwal_exam_sessions j using(event_id,exam_date,session_code) where s.event_id=ev and s.deleted_at is null and j.deleted_at is null and s.effective_teacher_id is not null and (days is null or s.exam_date=any(days))
  union all select c.exam_date,c.session_code,c.teacher_id,j.start_time,j.end_time from public.ejadwal_exam_controlling c join public.ejadwal_exam_sessions j using(event_id,exam_date,session_code) where c.event_id=ev and c.deleted_at is null and j.deleted_at is null and (days is null or c.exam_date=any(days))
 ) select 1 from duties a join duties b on b.exam_date=a.exam_date and b.teacher_id=a.teacher_id and b.session_code>a.session_code and a.start_time<b.end_time and b.start_time<a.end_time) then raise exception 'Teacher double-booked across split sessions'; end if;
 -- Original assignments must also be coherent, even when a Badal currently covers them.
 if exists(select 1 from public.ejadwal_exam_slots a join public.ejadwal_exam_slots b on b.event_id=a.event_id and b.exam_date=a.exam_date and b.session_code>a.session_code and b.teacher_id=a.teacher_id join public.ejadwal_exam_sessions x on (x.event_id,x.exam_date,x.session_code)=(a.event_id,a.exam_date,a.session_code) join public.ejadwal_exam_sessions y on (y.event_id,y.exam_date,y.session_code)=(b.event_id,b.exam_date,b.session_code) where a.event_id=ev and (days is null or a.exam_date=any(days)) and a.deleted_at is null and b.deleted_at is null and x.deleted_at is null and y.deleted_at is null and x.start_time<y.end_time and y.start_time<x.end_time) then raise exception 'Original supervisor double-booked across split sessions'; end if;
end $$;
revoke all on function public.ejadwal_exam_group_v1(text),public.ejadwal_exam_sessions_compatible_v1(text,time,time,text,time,time),public.ejadwal_exam_codes_overlap_v1(uuid,date,text[],text[]),public.ejadwal_exam_assert_split_v1(uuid,date[]) from public,anon,authenticated;


create or replace view public.ejadwal_exam_effective_v1 as
 select s.event_id,s.exam_date,s.session_code,s.room_code,s.teacher_id,s.deleted_at,
 coalesce(b.substitute_id,s.teacher_id) as effective_teacher_id,b.substitute_id is not null as is_badal,
 public.ejadwal_exam_regular_full_day_v1(coalesce(b.substitute_id,s.teacher_id),s.exam_date) or exists(select 1 from public.ejadwal_exam_leave_requests l where l.event_id=s.event_id and l.exam_date=s.exam_date and l.teacher_id=coalesce(b.substitute_id,s.teacher_id) and l.deleted_at is null and l.status='APPROVED' and public.ejadwal_exam_codes_overlap_v1(s.event_id,s.exam_date,array[s.session_code],l.session_codes)) as leave_approved,s.supervisor_no
 from public.ejadwal_exam_slots s left join public.ejadwal_exam_badal b on (b.event_id,b.exam_date,b.session_code,b.room_code,b.supervisor_no)=(s.event_id,s.exam_date,s.session_code,s.room_code,s.supervisor_no) and b.deleted_at is null;
revoke all on public.ejadwal_exam_effective_v1 from public,anon,authenticated;

create or replace function public.ejadwal_replace_exam_draft_data_v1(p_event_id uuid,p_expected_updated_at timestamptz,p_payload jsonb)
returns timestamptz language plpgsql security definer set search_path='' as $$
declare e public.ejadwal_exam_events%rowtype; k text; stamp timestamptz; previous_control jsonb; next_control jsonb;
begin
  if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
  select * into e from public.ejadwal_exam_events where id=p_event_id for update;
  if not found or e.deleted_at is not null or e.status<>'DRAFT' or e.updated_at is distinct from p_expected_updated_at then raise exception 'Draft changed or locked; reload before editing' using errcode='40001'; end if;
  if jsonb_typeof(p_payload) is distinct from 'object' or pg_column_size(p_payload)>4000000 then raise exception 'Invalid exam draft payload' using errcode='22023'; end if;
  foreach k in array array['sessions','rooms','room_classes','slots','subjects'] loop
    if jsonb_typeof(p_payload->k) is distinct from 'array' then raise exception 'Missing array: %',k using errcode='22023'; end if;
  end loop;
  if jsonb_array_length(p_payload->'sessions') not between 1 and 500 or jsonb_array_length(p_payload->'rooms') not between 1 and 200 or jsonb_array_length(p_payload->'room_classes')>3000 or jsonb_array_length(p_payload->'slots') not between 1 and 10000 or jsonb_array_length(p_payload->'subjects')>30000 then raise exception 'Exam draft exceeds limits or is empty' using errcode='22023'; end if;
  if p_payload ? 'controlling' then
    if jsonb_typeof(p_payload->'controlling') is distinct from 'array' then raise exception 'Invalid controlling array'; end if;
    if jsonb_array_length(p_payload->'controlling')>10000 then raise exception 'Too many controlling duties'; end if;
  elsif exists(select 1 from public.ejadwal_exam_controlling where event_id=e.id) then
    raise exception 'Controlling data exists; use updated importer';
  end if;
  if coalesce(p_payload->>'supervisor_schema','')<>'2' and (exists(select 1 from jsonb_to_recordset(p_payload->'slots') r(supervisor_no integer) where coalesce(r.supervisor_no,1)<>1) or exists(select 1 from public.ejadwal_exam_slots s where s.event_id=e.id and s.supervisor_no=2)) then raise exception 'Multiple supervisors exist; use updated EX06.1 importer'; end if;
  if coalesce(p_payload->>'split_session_schema','')='1' then p_payload:=public.ejadwal_exam_retain_split_import_v1(e.id,p_payload); end if;
  if coalesce(p_payload->>'split_session_schema','')<>'1' and (exists(select 1 from jsonb_to_recordset(p_payload->'sessions') r(session_code text) where r.session_code ~ '[IA]$') or exists(select 1 from public.ejadwal_exam_sessions s where s.event_id=e.id and s.deleted_at is null and s.session_code ~ '[IA]$')) then raise exception 'Use updated split-session importer'; end if;
  select coalesce(jsonb_agg(to_jsonb(c) order by c.id),'[]'::jsonb) into previous_control from public.ejadwal_exam_controlling c where c.event_id=e.id;
  -- Draft only: audit the old controlling rows, then replace before deleting referenced sessions.
  delete from public.ejadwal_exam_controlling where event_id=e.id;
  -- Any exception below rolls back deletions and insertions together.
  delete from public.ejadwal_exam_slots where event_id=p_event_id;
  delete from public.ejadwal_exam_room_classes where event_id=p_event_id;
  delete from public.ejadwal_exam_sessions where event_id=p_event_id;
  delete from public.ejadwal_exam_rooms where event_id=p_event_id;
  insert into public.ejadwal_exam_sessions(event_id,exam_date,session_code,start_time,end_time)
  select p_event_id,r.exam_date,r.session_code,r.start_time,r.end_time from jsonb_to_recordset(p_payload->'sessions') as r(exam_date date,session_code text,start_time time,end_time time);
  if exists(select 1 from public.ejadwal_exam_sessions s where s.event_id=p_event_id and s.exam_date not between e.date_start and e.date_end) then raise exception 'Session outside exam period' using errcode='22023'; end if;
  if exists(select 1 from public.ejadwal_exam_sessions a join public.ejadwal_exam_sessions b on b.event_id=a.event_id and b.exam_date=a.exam_date and b.session_code>a.session_code and not public.ejadwal_exam_sessions_compatible_v1(a.session_code,a.start_time,a.end_time,b.session_code,b.start_time,b.end_time) where a.event_id=p_event_id) then raise exception 'Overlapping exam sessions' using errcode='22023'; end if;
  insert into public.ejadwal_exam_rooms(event_id,room_code,physical_room_id)
  select p_event_id,r.room_code,r.physical_room_id from jsonb_to_recordset(p_payload->'rooms') as r(room_code text,physical_room_id text);
  insert into public.ejadwal_exam_room_classes(event_id,room_code,class_id)
  select p_event_id,r.room_code,r.class_id from jsonb_to_recordset(p_payload->'room_classes') as r(room_code text,class_id uuid);
  insert into public.ejadwal_exam_slots(event_id,exam_date,session_code,room_code,teacher_id,supervisor_no)
  select p_event_id,r.exam_date,r.session_code,r.room_code,r.teacher_id,coalesce(r.supervisor_no,1) from jsonb_to_recordset(p_payload->'slots') as r(exam_date date,session_code text,room_code text,teacher_id uuid,supervisor_no integer);
  insert into public.ejadwal_exam_slot_subjects(event_id,exam_date,session_code,room_code,class_id,subject)
  select p_event_id,r.exam_date,r.session_code,r.room_code,r.class_id,btrim(r.subject) from jsonb_to_recordset(p_payload->'subjects') as r(exam_date date,session_code text,room_code text,class_id uuid,subject text);
  if exists(select 1 from public.ejadwal_exam_room_classes r join public.classes c on c.id=r.class_id where r.event_id=p_event_id and not c.is_active) then raise exception 'Inactive class in exam draft' using errcode='22023'; end if;
  if exists(select 1 from public.ejadwal_exam_slots s join public.teachers t on t.id=s.teacher_id where s.event_id=p_event_id and not t.is_active) then raise exception 'Inactive teacher in exam draft' using errcode='22023'; end if;
  if exists(select 1 from public.ejadwal_exam_rooms r join public.rooms m on m.id=r.physical_room_id where r.event_id=p_event_id and m.status<>'ACTIVE') then raise exception 'Inactive physical room in exam draft' using errcode='22023'; end if;
  if exists(select 1 from public.ejadwal_exam_slots s where s.event_id=p_event_id and s.session_code<>'HR' and not exists(select 1 from public.ejadwal_exam_slot_subjects p where (p.event_id,p.exam_date,p.session_code,p.room_code)=(s.event_id,s.exam_date,s.session_code,s.room_code))) then raise exception 'Exam slot has no class/subject' using errcode='22023'; end if;
  -- Same class may be split into multiple rooms, but must have the same subject in a given session.
  if exists(select 1 from public.ejadwal_exam_slot_subjects where event_id=p_event_id group by exam_date,session_code,class_id having count(distinct lower(btrim(subject)))>1) then raise exception 'Conflicting subjects for split class' using errcode='22023'; end if;
  if exists(select 1 from jsonb_to_recordset(coalesce(p_payload->'controlling','[]'::jsonb)) as r(exam_date date,session_code text,teacher_id uuid,area text)
    where r.teacher_id is null or not exists(select 1 from public.teachers t where t.id=r.teacher_id and t.is_active)
      or r.area is null or char_length(btrim(r.area)) not between 1 and 120
      or not exists(select 1 from public.ejadwal_exam_sessions j where j.event_id=e.id and j.exam_date=r.exam_date and j.session_code=r.session_code and j.deleted_at is null)
      or exists(select 1 from public.ejadwal_exam_slots a where a.event_id=e.id and a.exam_date=r.exam_date and a.session_code=r.session_code and a.teacher_id=r.teacher_id and a.deleted_at is null)
      or public.ejadwal_exam_regular_full_day_v1(r.teacher_id,r.exam_date)) then raise exception 'Invalid or unavailable controlling assignment'; end if;
  insert into public.ejadwal_exam_controlling(event_id,exam_date,session_code,teacher_id,area,updated_by)
    select e.id,r.exam_date,r.session_code,r.teacher_id,btrim(r.area),auth.uid() from jsonb_to_recordset(coalesce(p_payload->'controlling','[]'::jsonb)) as r(exam_date date,session_code text,teacher_id uuid,area text);
  select coalesce(jsonb_agg(to_jsonb(c) order by c.id),'[]'::jsonb) into next_control from public.ejadwal_exam_controlling c where c.event_id=e.id;
  if previous_control<>'[]'::jsonb or next_control<>'[]'::jsonb then
    insert into public.ejadwal_exam_maintenance_audit(event_id,action,actor,before_data,after_data) values(e.id,'CONTROL_DRAFT_IMPORT',auth.uid(),previous_control,next_control);
  end if;
  update public.ejadwal_exam_events set updated_at=greatest(clock_timestamp(),e.updated_at+interval '1 microsecond'),updated_by=auth.uid() where id=p_event_id returning updated_at into stamp;
  perform public.ejadwal_exam_assert_split_v1(e.id,null);
  return stamp;
end $$;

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
  if exists(select 1 from public.ejadwal_exam_sessions s where s.event_id=p_event_id and s.exam_date not between e.date_start and e.date_end) then raise exception 'Session outside exam period' using errcode='22023'; end if;
  if exists(select 1 from public.ejadwal_exam_sessions a join public.ejadwal_exam_sessions b on b.event_id=a.event_id and b.exam_date=a.exam_date and b.session_code>a.session_code and not public.ejadwal_exam_sessions_compatible_v1(a.session_code,a.start_time,a.end_time,b.session_code,b.start_time,b.end_time) where a.event_id=p_event_id and a.exam_date=any(target_dates) and a.deleted_at is null and b.deleted_at is null) then raise exception 'Overlapping exam sessions' using errcode='22023'; end if;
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

create or replace function public.ejadwal_exam_badal_day_v1(p_event_id uuid,p_date date) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare e public.ejadwal_exam_events%rowtype;
begin
 if auth.uid() is null or not (coalesce(public.current_user_is_staff(),false) or coalesce(public.current_user_has_role('EXAM_COMMITTEE'),false)) then raise exception 'Exam read access required' using errcode='42501'; end if;
 select * into e from public.ejadwal_exam_events where id=p_event_id and deleted_at is null and status in ('PUBLISHED','FINALIZED');
 if not found or p_date is null or p_date not between e.date_start and e.date_end then raise exception 'Invalid exam date'; end if;
 return (with effective as materialized (select s.*,j.start_time,j.end_time from public.ejadwal_exam_effective_v1 s join public.ejadwal_exam_sessions j using(event_id,exam_date,session_code) where s.event_id=e.id and s.deleted_at is null and j.deleted_at is null),
 load as (select effective_teacher_id,count(*) filter(where session_code<>'HR' and not leave_approved) as total,count(*) filter(where exam_date=p_date and session_code<>'HR' and not leave_approved) as daily,count(*) filter(where is_badal and session_code<>'HR' and not leave_approved) as badal,coalesce(sum(extract(epoch from (end_time-start_time))/60) filter(where session_code<>'HR' and not leave_approved),0) as minutes from effective group by effective_teacher_id),
 sessions as (select session_code,start_time,end_time from public.ejadwal_exam_sessions where event_id=e.id and exam_date=p_date and deleted_at is null),
 teachers as (select t.id,t.full_name,t.gender,coalesce(l.total,0) total,coalesce(l.daily,0) daily,coalesce(l.badal,0) badal,coalesce(l.minutes,0) minutes, (select coalesce(jsonb_object_agg(j.session_code,case when public.ejadwal_exam_regular_full_day_v1(t.id,p_date) or exists(select 1 from public.ejadwal_exam_leave_requests q where q.event_id=e.id and q.exam_date=p_date and q.teacher_id=t.id and q.deleted_at is null and q.status in ('PENDING','APPROVED') and public.ejadwal_exam_codes_overlap_v1(e.id,p_date,array[j.session_code],q.session_codes)) then 'LEAVE' when exists(select 1 from effective s where s.exam_date=p_date and s.start_time<j.end_time and j.start_time<s.end_time and s.effective_teacher_id=t.id) then 'BUSY' when exists(select 1 from public.ejadwal_exam_controlling c where c.event_id=e.id and c.exam_date=p_date and public.ejadwal_exam_codes_overlap_v1(e.id,p_date,array[c.session_code],array[j.session_code]) and c.teacher_id=t.id and c.deleted_at is null) then 'BUSY' else 'FREE' end),'{}'::jsonb) from sessions j) states,
 (select coalesce(jsonb_object_agg(j.session_code,to_jsonb(array_remove(array[
 case when exists(select 1 from public.schedule_master m join public.schedule_master_teachers mt on mt.schedule_id=m.id where mt.teacher_id=t.id and m.is_active and m.deleted_at is null and m.day_of_week=extract(isodow from p_date) and m.start_time<j.end_time and j.start_time<m.end_time) then 'Indikasi bentrok jadwal master KBM' end,
 case when exists(select 1 from public.leave_requests l join public.leave_request_periods lp on lp.leave_request_id=l.id where l.teacher_id=t.id and l.deleted_at is null and l.status in ('PENDING','APPROVED') and l.request_type<>'FULL_DAY' and lp.schedule_date=p_date) then 'Izin sebagian JP pada tanggal ini' end,
 case when exists(select 1 from public.substitute_constraints sc where sc.teacher_id=t.id and sc.is_active and sc.deleted_at is null and ((sc.constraint_type='DATE' and sc.specific_date=p_date) or (sc.constraint_type='WEEKLY' and (sc.day_of_week is null or sc.day_of_week=extract(isodow from p_date)) and (sc.valid_from is null or sc.valid_from<=p_date) and (sc.valid_until is null or p_date<=sc.valid_until)))) then 'Restriksi reguler pada tanggal ini' end
 ]::text[],null))),'{}'::jsonb) from sessions j) review_flags, c.urgency as committee_urgency, (select coalesce(jsonb_agg(j.session_code order by j.session_code),'[]'::jsonb) from sessions j where exists(select 1 from public.ejadwal_exam_controlling cc where cc.event_id=e.id and cc.exam_date=p_date and cc.teacher_id=t.id and cc.deleted_at is null and public.ejadwal_exam_codes_overlap_v1(e.id,p_date,array[cc.session_code],array[j.session_code]))) controlling_sessions from public.teachers t left join load l on l.effective_teacher_id=t.id left join public.ejadwal_exam_committee c on c.event_id=e.id and c.teacher_id=t.id and c.deleted_at is null where t.is_active)
 select jsonb_build_object('updated_at',e.updated_at,'sessions',(select coalesce(jsonb_agg(to_jsonb(j) order by j.start_time),'[]'::jsonb) from sessions j),'teachers',(select coalesce(jsonb_agg(to_jsonb(t) order by t.full_name,t.id),'[]'::jsonb) from teachers t),'slots',(select coalesce(jsonb_agg(jsonb_build_object('session_code',s.session_code,'room_code',s.room_code,'supervisor_no',s.supervisor_no,'original_id',s.teacher_id,'original_name',o.full_name,'effective_id',s.effective_teacher_id,'effective_name',t.full_name,'is_badal',s.is_badal,'waiting',s.effective_teacher_id is null or s.leave_approved,'note',b.note) order by s.start_time,s.room_code,s.supervisor_no),'[]'::jsonb) from effective s left join public.teachers o on o.id=s.teacher_id left join public.teachers t on t.id=s.effective_teacher_id left join public.ejadwal_exam_badal b on (b.event_id,b.exam_date,b.session_code,b.room_code,b.supervisor_no)=(s.event_id,s.exam_date,s.session_code,s.room_code,s.supervisor_no) and b.deleted_at is null where s.exam_date=p_date)));
end $$;

create or replace function public.ejadwal_public_exam_schedule_v1(p_event_id uuid,p_date date,p_teacher uuid,p_class uuid,p_room text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
 if not exists(select 1 from public.ejadwal_exam_events where id=p_event_id and deleted_at is null and status in ('PUBLISHED','FINALIZED')) then raise exception 'Exam not published' using errcode='22023'; end if;
 if p_date is null and p_teacher is null and p_class is null and p_room is null then raise exception 'A date or specific schedule filter is required' using errcode='22023'; end if;
 select coalesce(jsonb_agg(jsonb_build_object('exam_date',s.exam_date,'session_code',s.session_code,'start_time',j.start_time,'end_time',j.end_time,'room_code',s.room_code,'supervisor_no',s.supervisor_no,'teacher_id',s.effective_teacher_id,'teacher_name',t.full_name,'original_teacher_id',s.teacher_id,'original_teacher_name',o.full_name,'is_badal',s.is_badal,
 'leave_approved',s.leave_approved,
 'original_whatsapp',case when p_teacher=s.effective_teacher_id and s.is_badal and not s.leave_approved and s.exam_date >= (now() at time zone 'Asia/Jakarta')::date and o.is_active then o.whatsapp_e164 else null end,
 'substitute_whatsapp',case when p_teacher=s.teacher_id and s.is_badal and not s.leave_approved and s.exam_date >= (now() at time zone 'Asia/Jakarta')::date and t.is_active then t.whatsapp_e164 else null end,
 'original_gender',case when p_teacher=s.effective_teacher_id and s.is_badal and not s.leave_approved and s.exam_date >= (now() at time zone 'Asia/Jakarta')::date and o.is_active then o.gender else null end,
 'substitute_gender',case when p_teacher=s.teacher_id and s.is_badal and not s.leave_approved and s.exam_date >= (now() at time zone 'Asia/Jakarta')::date and t.is_active then t.gender else null end,
 'subjects',(select coalesce(jsonb_agg(jsonb_build_object('class_id',p.class_id,'class_name',c.display_name,'subject',p.subject) order by c.display_name,p.class_id),'[]'::jsonb) from public.ejadwal_exam_slot_subjects p join public.classes c on c.id=p.class_id where (p.event_id,p.exam_date,p.session_code,p.room_code)=(s.event_id,s.exam_date,s.session_code,s.room_code))) order by s.exam_date,j.start_time,s.room_code,s.supervisor_no),'[]'::jsonb) into result
 from public.ejadwal_exam_effective_v1 s join public.ejadwal_exam_sessions j on (j.event_id,j.exam_date,j.session_code)=(s.event_id,s.exam_date,s.session_code) left join public.teachers t on t.id=s.effective_teacher_id left join public.teachers o on o.id=s.teacher_id
 where s.event_id=p_event_id and s.deleted_at is null and j.deleted_at is null and (p_date is null or s.exam_date=p_date) and (p_teacher is null or s.teacher_id=p_teacher or s.effective_teacher_id=p_teacher) and (p_room is null or s.room_code=p_room) and (p_class is null or exists(select 1 from public.ejadwal_exam_slot_subjects p where (p.event_id,p.exam_date,p.session_code,p.room_code)=(s.event_id,s.exam_date,s.session_code,s.room_code) and p.class_id=p_class));
 -- Control duties are returned only for teacher or management views, not class/physical-room filters.
 if p_class is null and p_room is null then
  result:=result||(select coalesce(jsonb_agg(jsonb_build_object('exam_date',c.exam_date,'session_code',c.session_code,'start_time',j.start_time,'end_time',j.end_time,'room_code','CONTROLLING — '||c.area,'teacher_id',c.teacher_id,'teacher_name',t.full_name,'duty_kind','CONTROLLING','control_id',c.id,'leave_approved',public.ejadwal_exam_regular_full_day_v1(c.teacher_id,c.exam_date) or exists(select 1 from public.ejadwal_exam_leave_requests l where l.event_id=c.event_id and l.exam_date=c.exam_date and l.teacher_id=c.teacher_id and l.deleted_at is null and l.status='APPROVED' and public.ejadwal_exam_codes_overlap_v1(c.event_id,c.exam_date,array[c.session_code],l.session_codes)),'subjects','[]'::jsonb) order by c.exam_date,j.start_time,c.area,c.id),'[]'::jsonb) from public.ejadwal_exam_controlling c join public.ejadwal_exam_sessions j using(event_id,exam_date,session_code) join public.teachers t on t.id=c.teacher_id where c.event_id=p_event_id and c.deleted_at is null and j.deleted_at is null and (p_date is null or c.exam_date=p_date) and (p_teacher is null or c.teacher_id=p_teacher));
 end if;
 return result;
end $$;

create or replace function public.ejadwal_exam_analytics_v1(p_event_id uuid,p_date date default null) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare e public.ejadwal_exam_events%rowtype;
begin
 if auth.uid() is null or not (coalesce(public.current_user_is_staff(),false) or coalesce(public.current_user_has_role('EXAM_COMMITTEE'),false)) then raise exception 'Exam read access required' using errcode='42501'; end if;
 select * into e from public.ejadwal_exam_events where id=p_event_id and deleted_at is null and status in ('PUBLISHED','FINALIZED');
 if not found or (p_date is not null and p_date not between e.date_start and e.date_end) then raise exception 'Invalid exam period/date'; end if;
 return (with slots as materialized (
  select s.teacher_id,s.effective_teacher_id,s.is_badal,coalesce(s.leave_approved,false) leave_approved,extract(epoch from (j.end_time-j.start_time))/60 as minutes
  from public.ejadwal_exam_effective_v1 s join public.ejadwal_exam_sessions j using(event_id,exam_date,session_code)
  where s.event_id=e.id and s.deleted_at is null and j.deleted_at is null and s.session_code<>'HR' and (p_date is null or s.exam_date=p_date)
 ), original as (select teacher_id,count(*) original,count(*) filter(where is_badal) replaced from slots where teacher_id is not null group by teacher_id),
 effective as (select effective_teacher_id,count(*) filter(where not leave_approved and not is_badal) regular,count(*) filter(where not leave_approved and is_badal) badal,count(*) filter(where not leave_approved) effective,coalesce(sum(minutes) filter(where not leave_approved),0) minutes,count(*) filter(where leave_approved) waiting from slots where effective_teacher_id is not null group by effective_teacher_id),
 control_load as (select c.teacher_id,count(*) controlling,coalesce(sum(extract(epoch from (j.end_time-j.start_time))/60),0) controlling_minutes
 from public.ejadwal_exam_controlling c join public.ejadwal_exam_sessions j using(event_id,exam_date,session_code)
 where c.event_id=e.id and c.deleted_at is null and j.deleted_at is null and (p_date is null or c.exam_date=p_date) and not public.ejadwal_exam_regular_full_day_v1(c.teacher_id,c.exam_date) and not exists(select 1 from public.ejadwal_exam_leave_requests l where l.event_id=c.event_id and l.exam_date=c.exam_date and l.teacher_id=c.teacher_id and l.deleted_at is null and l.status='APPROVED' and public.ejadwal_exam_codes_overlap_v1(c.event_id,c.exam_date,array[c.session_code],l.session_codes)) group by c.teacher_id),
 roster as (select t.id,t.full_name name,coalesce(t.gender::text,'UNKNOWN') gender,t.is_active active,coalesce(o.original,0) original,coalesce(o.replaced,0) replaced,coalesce(f.regular,0) regular,coalesce(f.badal,0) badal,coalesce(f.effective,0) effective,coalesce(f.minutes,0) minutes,coalesce(f.waiting,0) waiting,coalesce(cl.controlling,0) controlling,coalesce(cl.controlling_minutes,0) controlling_minutes from public.teachers t left join original o on o.teacher_id=t.id left join effective f on f.effective_teacher_id=t.id left join control_load cl on cl.teacher_id=t.id where t.is_active or o.teacher_id is not null or f.effective_teacher_id is not null or cl.teacher_id is not null)
 select jsonb_build_object('event_id',e.id,'date',p_date,'dates',(select coalesce(jsonb_agg(d.exam_date order by d.exam_date),'[]'::jsonb) from (select distinct exam_date from public.ejadwal_exam_sessions where event_id=e.id and deleted_at is null) d),
 'slots',(select count(*) from slots),'assigned',(select count(*) from slots where effective_teacher_id is not null and not leave_approved),'waiting',(select count(*) from slots where effective_teacher_id is null or leave_approved),'teachers',(select coalesce(jsonb_agg(to_jsonb(r) order by r.name,r.id),'[]'::jsonb) from roster r)));
end $$;

create or replace function public.ejadwal_list_exam_leave_v1(p_event_id uuid,p_offset integer default 0) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
 if p_offset is null or p_offset<0 then raise exception 'Invalid offset' using errcode='22023'; end if;
 return (select coalesce(jsonb_agg(to_jsonb(q) order by q.created_at desc,q.id),'[]'::jsonb) from (select l.id,l.teacher_id,l.updated_at,l.exam_date,l.session_codes,l.category,l.reason,l.status,l.created_at,l.decided_at,l.decision_note,t.full_name as teacher_name,
 (select coalesce(jsonb_agg(jsonb_build_object('session_code',s.session_code,'room_code',s.room_code) order by s.session_code,s.room_code),'[]'::jsonb) from public.ejadwal_exam_effective_v1 s where s.event_id=l.event_id and s.exam_date=l.exam_date and (s.effective_teacher_id=l.teacher_id or s.teacher_id=l.teacher_id) and public.ejadwal_exam_codes_overlap_v1(s.event_id,s.exam_date,array[s.session_code],l.session_codes) and s.deleted_at is null) as duties
 from public.ejadwal_exam_leave_requests l join public.teachers t on t.id=l.teacher_id where l.event_id=p_event_id and l.deleted_at is null order by l.created_at desc,l.id limit 50 offset p_offset) q);
end $$;

create or replace function public.ejadwal_exam_badal_write_v2(p_event_id uuid,p_expected_updated_at timestamptz,p_date date,p_session text,p_room text,p_substitute uuid,p_note text,p_reviewed boolean,p_archive boolean,p_supervisor_no integer) returns timestamptz
language plpgsql security definer set search_path='' as $$
declare e public.ejadwal_exam_events%rowtype; s public.ejadwal_exam_slots%rowtype; b public.ejadwal_exam_badal%rowtype; stamp timestamptz; before_j jsonb;
begin
 if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
 select * into e from public.ejadwal_exam_events where id=p_event_id for update;
 if not found or e.deleted_at is not null or e.status<>'PUBLISHED' or e.updated_at is distinct from p_expected_updated_at then raise exception 'Exam changed or locked; reload first' using errcode='40001'; end if;
 if p_supervisor_no is null or p_supervisor_no not in (1,2) or p_reviewed is distinct from true or p_archive is null then raise exception 'Review cross-context conflicts first'; end if;
 select * into s from public.ejadwal_exam_slots where (event_id,exam_date,session_code,room_code,supervisor_no)=(e.id,p_date,p_session,p_room,p_supervisor_no) and deleted_at is null;
 if not found or p_session='HR' or not exists(select 1 from public.ejadwal_exam_sessions j where (j.event_id,j.exam_date,j.session_code)=(e.id,p_date,p_session) and j.deleted_at is null) then raise exception 'Active exam slot required'; end if;
 select * into b from public.ejadwal_exam_badal where (event_id,exam_date,session_code,room_code,supervisor_no)=(e.id,p_date,p_session,p_room,p_supervisor_no);
 before_j:=coalesce(to_jsonb(b),'null'::jsonb);
 if p_archive then
  if b.event_id is null or b.deleted_at is not null then raise exception 'No active Badal'; end if;
  -- Returning the original teacher must not double-book an effective slot.
  if s.teacher_id is not null and exists(select 1 from public.ejadwal_exam_controlling c where c.event_id=e.id and c.exam_date=p_date and c.session_code=p_session and c.teacher_id=s.teacher_id and c.deleted_at is null) then raise exception 'Original teacher has controlling duty'; end if;
  if s.teacher_id is not null and exists(select 1 from public.ejadwal_exam_effective_v1 q where q.event_id=e.id and q.exam_date=p_date and q.session_code=p_session and (q.room_code,q.supervisor_no)<>(p_room,p_supervisor_no) and q.deleted_at is null and q.effective_teacher_id=s.teacher_id) then raise exception 'Original teacher is assigned elsewhere'; end if;
  update public.ejadwal_exam_badal set deleted_at=clock_timestamp(),updated_at=clock_timestamp(),updated_by=auth.uid() where (event_id,exam_date,session_code,room_code,supervisor_no)=(e.id,p_date,p_session,p_room,p_supervisor_no);
 else
  if p_substitute is null or p_substitute=s.teacher_id or not exists(select 1 from public.teachers where id=p_substitute and is_active) or p_note is null or char_length(btrim(p_note)) not between 1 and 1000 then raise exception 'Invalid substitute or note'; end if;
  if (b.event_id is null or b.deleted_at is not null) and s.teacher_id is not null and not exists(select 1 from public.ejadwal_exam_effective_v1 q where (q.event_id,q.exam_date,q.session_code,q.room_code,q.supervisor_no)=(e.id,p_date,p_session,p_room,p_supervisor_no) and q.leave_approved) then raise exception 'Slot is not waiting; use normal schedule editor'; end if;
  if exists(select 1 from public.ejadwal_exam_controlling c where c.event_id=e.id and c.exam_date=p_date and c.session_code=p_session and c.teacher_id=p_substitute and c.deleted_at is null) then raise exception 'Substitute has controlling duty'; end if;
  if exists(select 1 from public.ejadwal_exam_committee c where c.event_id=e.id and c.teacher_id=p_substitute and c.deleted_at is null and c.urgency='IMPORTANT') then raise exception 'Important exam committee duty: substitute unavailable'; end if;
  if public.ejadwal_exam_regular_full_day_v1(p_substitute,p_date) or exists(select 1 from public.ejadwal_exam_leave_requests l where l.event_id=e.id and l.exam_date=p_date and l.teacher_id=p_substitute and l.deleted_at is null and l.status in ('PENDING','APPROVED') and public.ejadwal_exam_codes_overlap_v1(e.id,p_date,array[p_session],l.session_codes)) then raise exception 'Substitute unavailable due to leave'; end if;
  if exists(select 1 from public.ejadwal_exam_effective_v1 q where q.event_id=e.id and q.exam_date=p_date and q.session_code=p_session and (q.room_code,q.supervisor_no)<>(p_room,p_supervisor_no) and q.deleted_at is null and q.effective_teacher_id=p_substitute) then raise exception 'Substitute already assigned'; end if;
  insert into public.ejadwal_exam_badal(event_id,exam_date,session_code,room_code,supervisor_no,substitute_id,note,updated_by) values(e.id,p_date,p_session,p_room,p_supervisor_no,p_substitute,btrim(p_note),auth.uid()) on conflict(event_id,exam_date,session_code,room_code,supervisor_no) do update set substitute_id=excluded.substitute_id,note=excluded.note,updated_by=auth.uid(),updated_at=clock_timestamp(),deleted_at=null;
 end if;
 insert into public.ejadwal_exam_maintenance_audit(event_id,action,actor,before_data,after_data) select e.id,case when p_archive then 'BADAL_DELETE' else 'BADAL_SAVE' end,auth.uid(),before_j,to_jsonb(x) from public.ejadwal_exam_badal x where (x.event_id,x.exam_date,x.session_code,x.room_code,x.supervisor_no)=(e.id,p_date,p_session,p_room,p_supervisor_no);
 update public.ejadwal_exam_events set updated_at=greatest(clock_timestamp(),e.updated_at+interval '1 microsecond'),updated_by=auth.uid() where id=e.id returning updated_at into stamp;
 perform public.ejadwal_exam_assert_split_v1(e.id,array[p_date]);
 return stamp;
end $$;

create or replace function public.ejadwal_exam_control_write_v1(p_event_id uuid,p_expected timestamptz,p_date date,p_id uuid,p_teacher uuid,p_session text,p_area text,p_archive boolean) returns timestamptz
language plpgsql security definer set search_path='' as $$
declare e public.ejadwal_exam_events%rowtype; old public.ejadwal_exam_controlling%rowtype; rid uuid; stamp timestamptz;
begin
 if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
 select * into e from public.ejadwal_exam_events where id=p_event_id for update;
 if not found or e.deleted_at is not null or e.status<>'PUBLISHED' or e.updated_at is distinct from p_expected then raise exception 'Exam changed or locked; reload first' using errcode='40001'; end if;
 if p_date is null or p_date not between e.date_start and e.date_end or p_archive is null then raise exception 'Invalid control input'; end if;
 if p_id is not null then
  select * into old from public.ejadwal_exam_controlling where id=p_id and event_id=e.id and exam_date=p_date and deleted_at is null;
  if not found then raise exception 'Active controlling duty not found'; end if;
 end if;
 if p_archive then
  if old.id is null then raise exception 'Active controlling duty required'; end if;
  update public.ejadwal_exam_controlling set deleted_at=clock_timestamp(),updated_at=clock_timestamp(),updated_by=auth.uid() where id=old.id; rid:=old.id;
 else
  if p_teacher is null or not exists(select 1 from public.teachers where id=p_teacher and is_active) or p_area is null or char_length(btrim(p_area)) not between 1 and 120 or not exists(select 1 from public.ejadwal_exam_sessions j where j.event_id=e.id and j.exam_date=p_date and j.session_code=p_session and j.deleted_at is null) then raise exception 'Invalid teacher, area or session'; end if;
  if public.ejadwal_exam_regular_full_day_v1(p_teacher,p_date) or exists(select 1 from public.ejadwal_exam_leave_requests l where l.event_id=e.id and l.exam_date=p_date and l.teacher_id=p_teacher and l.deleted_at is null and l.status in ('PENDING','APPROVED') and public.ejadwal_exam_codes_overlap_v1(e.id,p_date,array[p_session],l.session_codes)) then raise exception 'Controller unavailable due to leave'; end if;
  if exists(select 1 from public.ejadwal_exam_effective_v1 q where q.event_id=e.id and q.exam_date=p_date and q.session_code=p_session and q.deleted_at is null and q.effective_teacher_id=p_teacher) then raise exception 'Controller already assigned as supervisor'; end if;
  if exists(select 1 from public.ejadwal_exam_controlling c where c.event_id=e.id and c.exam_date=p_date and c.session_code=p_session and c.teacher_id=p_teacher and c.deleted_at is null and c.id is distinct from p_id) then raise exception 'Controller already assigned'; end if;
  if old.id is null then insert into public.ejadwal_exam_controlling(event_id,exam_date,session_code,teacher_id,area,updated_by) values(e.id,p_date,p_session,p_teacher,btrim(p_area),auth.uid()) returning id into rid;
  else update public.ejadwal_exam_controlling set session_code=p_session,teacher_id=p_teacher,area=btrim(p_area),updated_at=clock_timestamp(),updated_by=auth.uid() where id=old.id returning id into rid; end if;
 end if;
 insert into public.ejadwal_exam_maintenance_audit(event_id,action,actor,before_data,after_data) select e.id,case when p_archive then 'CONTROL_ARCHIVE' else 'CONTROL_SAVE' end,auth.uid(),coalesce(to_jsonb(old),'null'::jsonb),to_jsonb(c) from public.ejadwal_exam_controlling c where c.id=rid;
 update public.ejadwal_exam_events set updated_at=greatest(clock_timestamp(),e.updated_at+interval '1 microsecond'),updated_by=auth.uid() where id=e.id returning updated_at into stamp;
 perform public.ejadwal_exam_assert_split_v1(e.id,array[p_date]);
 return stamp;
end $$;

create or replace function public.ejadwal_exam_maintain_v1(p_event_id uuid,p_expected_updated_at timestamptz,p_action text,p_data jsonb) returns timestamptz
language plpgsql security definer set search_path='' as $$
declare e public.ejadwal_exam_events%rowtype; l public.ejadwal_exam_leave_requests%rowtype; s public.ejadwal_exam_sessions%rowtype; a public.ejadwal_exam_slots%rowtype;
 dt date; code text; room text; position_no integer; teacher uuid; st time; en time; sid uuid; codes text[]; cat text; reason text; before_j jsonb:='null'::jsonb; after_j jsonb:='null'::jsonb; stamp timestamptz; exists_row boolean;
begin
 if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
 select * into e from public.ejadwal_exam_events where id=p_event_id for update;
 if not found or e.deleted_at is not null or e.status='FINALIZED' or e.updated_at is distinct from p_expected_updated_at then raise exception 'Exam changed or locked; reload first' using errcode='40001'; end if;
 if jsonb_typeof(p_data) is distinct from 'object' or pg_column_size(p_data)>100000 then raise exception 'Invalid maintenance payload'; end if;
 if p_action='EVENT_DELETE' then
   if e.status<>'DRAFT' then raise exception 'Only draft events can be archived'; end if;
   before_j:=to_jsonb(e); update public.ejadwal_exam_events set deleted_at=clock_timestamp() where id=e.id;
   select to_jsonb(x) into after_j from public.ejadwal_exam_events x where id=e.id;
 elsif p_action in ('LEAVE_EDIT','LEAVE_DELETE','LEAVE_DECIDE') then
   if e.status<>'PUBLISHED' then raise exception 'Exam leave requires a published event'; end if;
   sid:=(p_data->>'id')::uuid;
   select * into l from public.ejadwal_exam_leave_requests where id=sid and event_id=e.id for update;
   if not found or l.deleted_at is not null or l.updated_at is distinct from (p_data->>'updated_at')::timestamptz then raise exception 'Leave changed; reload first' using errcode='40001'; end if;
   before_j:=to_jsonb(l);
   if p_action='LEAVE_DELETE' then
     update public.ejadwal_exam_leave_requests set deleted_at=clock_timestamp(),updated_at=greatest(clock_timestamp(),l.updated_at+interval '1 microsecond') where id=l.id;
   elsif p_action='LEAVE_DECIDE' then
     if l.status<>'PENDING' or coalesce(p_data->>'decision','') not in ('APPROVED','REJECTED') or char_length(coalesce(p_data->>'note',''))>1000 then raise exception 'Invalid leave decision'; end if;
     update public.ejadwal_exam_leave_requests set status=p_data->>'decision',decision_note=nullif(btrim(p_data->>'note'),''),decided_by=auth.uid(),decided_at=clock_timestamp(),updated_at=greatest(clock_timestamp(),l.updated_at+interval '1 microsecond') where id=l.id;
   else
     dt:=(p_data->>'date')::date; teacher:=(p_data->>'teacher_id')::uuid; cat:=p_data->>'category'; reason:=btrim(p_data->>'reason');
     select array_agg(x) into codes from jsonb_array_elements_text(p_data->'sessions') x;
     if dt is null or dt not between e.date_start and e.date_end or teacher is null or not exists(select 1 from public.teachers where id=teacher and is_active) or cat is null or cat not in ('PERSONAL','SCHOOL_DUTY') or reason is null or char_length(reason) not between 1 and 1000 or codes is null or cardinality(codes) not between 1 and 100 or array_position(codes,null) is not null or cardinality(codes)<>(select count(distinct x) from unnest(codes) x) then raise exception 'Invalid leave edit'; end if;
     if exists(select 1 from unnest(codes) x where not exists(select 1 from public.ejadwal_exam_sessions j where j.event_id=e.id and j.exam_date=dt and j.session_code=x and j.deleted_at is null)) then raise exception 'Unknown exam session'; end if;
     if exists(select 1 from public.ejadwal_exam_leave_requests q where q.event_id=e.id and q.id<>l.id and q.teacher_id=teacher and q.exam_date=dt and q.deleted_at is null and q.status in ('PENDING','APPROVED') and public.ejadwal_exam_codes_overlap_v1(e.id,dt,q.session_codes,codes)) then raise exception 'Overlapping exam leave'; end if;
     update public.ejadwal_exam_leave_requests set teacher_id=teacher,exam_date=dt,session_codes=codes,category=cat,reason=btrim(p_data->>'reason'),status='PENDING',decided_at=null,decided_by=null,decision_note=null,updated_at=greatest(clock_timestamp(),l.updated_at+interval '1 microsecond') where id=l.id;
   end if;
   select to_jsonb(x) into after_j from public.ejadwal_exam_leave_requests x where id=l.id;
 elsif p_action in ('SESSION_SAVE','SESSION_DELETE','SLOT_SAVE','SLOT_DELETE') then
   dt:=(p_data->>'date')::date; code:=p_data->>'session_code'; room:=p_data->>'room_code';
   if dt is null or dt not between e.date_start and e.date_end or code is null or code !~ '^(HR|S[1-9][0-9]?[IA]?)$' then raise exception 'Invalid session key'; end if;
   if e.status='PUBLISHED' and p_data->>'reviewed' is distinct from 'true' then raise exception 'Review cross-context conflicts first'; end if;
   select * into s from public.ejadwal_exam_sessions where event_id=e.id and exam_date=dt and session_code=code;
   if p_action like 'SESSION_%' then
     before_j:=coalesce(to_jsonb(s),'null'::jsonb);
     if p_action='SESSION_DELETE' then
       if s.event_id is null or s.deleted_at is not null then raise exception 'Session not found'; end if;
       if exists(select 1 from public.ejadwal_exam_controlling c where c.event_id=e.id and c.exam_date=dt and c.session_code=code and c.deleted_at is null) then raise exception 'Session has controlling duty; archive controlling first'; end if;
       if exists(select 1 from public.ejadwal_exam_slots q where q.event_id=e.id and q.exam_date=dt and q.session_code=code and q.deleted_at is null) or exists(select 1 from public.ejadwal_exam_leave_requests q where q.event_id=e.id and q.exam_date=dt and q.deleted_at is null and code=any(q.session_codes)) then raise exception 'Session has active duties or leave history; cannot archive'; end if;
       update public.ejadwal_exam_sessions set deleted_at=clock_timestamp() where event_id=e.id and exam_date=dt and session_code=code;
     else
       st:=(p_data->>'start_time')::time; en:=(p_data->>'end_time')::time;
       if st is null or en is null or st>=en or en='24:00:00'::time then raise exception 'Invalid session time'; end if;
       if exists(select 1 from public.ejadwal_exam_sessions j where j.event_id=e.id and j.exam_date=dt and j.session_code<>code and j.deleted_at is null and not public.ejadwal_exam_sessions_compatible_v1(j.session_code,j.start_time,j.end_time,code,st,en)) then raise exception 'Overlapping exam sessions'; end if;
       -- Leave remains tied to event/date/session code; keep its status and history.
       if s.event_id is not null and (s.start_time is distinct from st or s.end_time is distinct from en) and exists(select 1 from public.ejadwal_exam_leave_requests q where q.event_id=e.id and q.exam_date=dt and q.deleted_at is null and q.status in ('PENDING','APPROVED') and code=any(q.session_codes)) and (p_data->'acknowledge_session_time_change') is distinct from 'true'::jsonb then raise exception 'Confirm session time change with active leave' using errcode='22023'; end if;
       insert into public.ejadwal_exam_sessions(event_id,exam_date,session_code,start_time,end_time) values(e.id,dt,code,st,en) on conflict(event_id,exam_date,session_code) do update set start_time=excluded.start_time,end_time=excluded.end_time,deleted_at=null;
     end if;
     select to_jsonb(x) into after_j from public.ejadwal_exam_sessions x where x.event_id=e.id and x.exam_date=dt and x.session_code=code;
   else
     if s.event_id is null or s.deleted_at is not null or not exists(select 1 from public.ejadwal_exam_rooms r where r.event_id=e.id and r.room_code=room) then raise exception 'Unknown active session or room'; end if;
     position_no:=coalesce((p_data->>'supervisor_no')::integer,1);
     if position_no not in (1,2) then raise exception 'Invalid supervisor position'; end if;
     if not (p_data ? 'supervisor_no') and exists(select 1 from public.ejadwal_exam_slots q where (q.event_id,q.exam_date,q.session_code,q.room_code)=(e.id,dt,code,room) and q.supervisor_no=2) then raise exception 'Use updated schedule editor for multiple supervisors'; end if;
     if position_no=2 and not exists(select 1 from public.ejadwal_exam_slots q where (q.event_id,q.exam_date,q.session_code,q.room_code)=(e.id,dt,code,room) and q.supervisor_no=1 and q.deleted_at is null) then raise exception 'Save first supervisor position before adding second'; end if;
     if p_action='SLOT_DELETE' and position_no=1 and exists(select 1 from public.ejadwal_exam_slots q where (q.event_id,q.exam_date,q.session_code,q.room_code)=(e.id,dt,code,room) and q.supervisor_no=2 and q.deleted_at is null) then raise exception 'Archive second supervisor position first'; end if;
     select * into a from public.ejadwal_exam_slots where event_id=e.id and exam_date=dt and session_code=code and room_code=room and supervisor_no=position_no;
     exists_row:=found and a.deleted_at is null;
     before_j:=jsonb_build_object('slot',to_jsonb(a),'subjects',(select coalesce(jsonb_agg(to_jsonb(p)),'[]'::jsonb) from public.ejadwal_exam_slot_subjects p where (p.event_id,p.exam_date,p.session_code,p.room_code)=(e.id,dt,code,room)));
     teacher:=nullif(p_data->>'teacher_id','')::uuid;
     if exists_row and (p_action='SLOT_DELETE' or teacher is distinct from a.teacher_id) and exists(select 1 from public.ejadwal_exam_badal b where (b.event_id,b.exam_date,b.session_code,b.room_code,b.supervisor_no)=(e.id,dt,code,room,position_no) and b.deleted_at is null) then raise exception 'Active Badal; archive or edit Badal first'; end if;
     if exists_row and (p_action='SLOT_DELETE' or teacher is distinct from a.teacher_id) and (public.ejadwal_exam_regular_full_day_v1(a.teacher_id,dt) or exists(select 1 from public.ejadwal_exam_leave_requests q where q.event_id=e.id and q.exam_date=dt and q.teacher_id=a.teacher_id and q.deleted_at is null and q.status in ('PENDING','APPROVED') and public.ejadwal_exam_codes_overlap_v1(e.id,dt,array[code],q.session_codes))) then raise exception 'Original teacher has active leave; use Badal workflow when available'; end if;
     if p_action='SLOT_DELETE' then
       if not exists_row then raise exception 'Slot not found'; end if;
       if e.status='PUBLISHED' and code<>'HR' and (select count(*) from public.ejadwal_exam_slots q where q.event_id=e.id and q.deleted_at is null and q.session_code<>'HR')<=1 then raise exception 'Cannot archive last published exam slot'; end if;
       update public.ejadwal_exam_slots set deleted_at=clock_timestamp() where (event_id,exam_date,session_code,room_code,supervisor_no)=(e.id,dt,code,room,position_no);
     else
       if teacher is not null and exists(select 1 from public.ejadwal_exam_controlling c where c.event_id=e.id and c.exam_date=dt and c.session_code=code and c.teacher_id=teacher and c.deleted_at is null) then raise exception 'Teacher has controlling duty'; end if;
       if teacher is not null and (not exists(select 1 from public.teachers where id=teacher and is_active) or ((not exists_row or teacher is distinct from a.teacher_id) and (public.ejadwal_exam_regular_full_day_v1(teacher,dt) or exists(select 1 from public.ejadwal_exam_leave_requests q where q.event_id=e.id and q.exam_date=dt and q.teacher_id=teacher and q.deleted_at is null and q.status in ('PENDING','APPROVED') and public.ejadwal_exam_codes_overlap_v1(e.id,dt,array[code],q.session_codes))))) then raise exception 'Teacher inactive or unavailable'; end if;
       if jsonb_typeof(p_data->'subjects') is distinct from 'array' or jsonb_array_length(p_data->'subjects')>200 or (code<>'HR' and jsonb_array_length(p_data->'subjects')=0) then raise exception 'Invalid class/subject list'; end if;
       if exists(select 1 from jsonb_to_recordset(p_data->'subjects') as z(class_id uuid,subject text) where z.class_id is null or z.subject is null or char_length(btrim(z.subject)) not between 1 and 160 or not exists(select 1 from public.ejadwal_exam_room_classes r join public.classes c on c.id=r.class_id where r.event_id=e.id and r.room_code=room and r.class_id=z.class_id and c.is_active)) then raise exception 'Invalid room class or subject'; end if;
       if teacher is not null and exists(select 1 from public.ejadwal_exam_badal b where b.event_id=e.id and b.exam_date=dt and b.session_code=code and (b.room_code,b.supervisor_no)<>(room,position_no) and b.substitute_id=teacher and b.deleted_at is null) then raise exception 'Teacher already assigned as Badal'; end if;
       insert into public.ejadwal_exam_slots(event_id,exam_date,session_code,room_code,teacher_id,supervisor_no) values(e.id,dt,code,room,teacher,position_no) on conflict(event_id,exam_date,session_code,room_code,supervisor_no) do update set teacher_id=excluded.teacher_id,deleted_at=null;
       if position_no=1 then
       delete from public.ejadwal_exam_slot_subjects where (event_id,exam_date,session_code,room_code)=(e.id,dt,code,room);
       insert into public.ejadwal_exam_slot_subjects(event_id,exam_date,session_code,room_code,class_id,subject) select e.id,dt,code,room,z.class_id,btrim(z.subject) from jsonb_to_recordset(p_data->'subjects') z(class_id uuid,subject text);
       end if;
       if exists(select 1 from public.ejadwal_exam_slot_subjects p join public.ejadwal_exam_slots q using(event_id,exam_date,session_code,room_code) where p.event_id=e.id and p.exam_date=dt and p.session_code=code and q.deleted_at is null group by p.class_id having count(distinct lower(btrim(p.subject)))>1) then raise exception 'Conflicting subjects for split class'; end if;
     end if;
     select jsonb_build_object('slot',to_jsonb(x),'subjects',(select coalesce(jsonb_agg(to_jsonb(p)),'[]'::jsonb) from public.ejadwal_exam_slot_subjects p where (p.event_id,p.exam_date,p.session_code,p.room_code)=(e.id,dt,code,room))) into after_j from public.ejadwal_exam_slots x where (x.event_id,x.exam_date,x.session_code,x.room_code,x.supervisor_no)=(e.id,dt,code,room,position_no);
   end if;
 else raise exception 'Unknown maintenance action'; end if;
 insert into public.ejadwal_exam_maintenance_audit(event_id,action,actor,before_data,after_data) values(e.id,p_action,auth.uid(),coalesce(before_j,'null'::jsonb),coalesce(after_j,'null'::jsonb));
 update public.ejadwal_exam_events set updated_at=greatest(clock_timestamp(),e.updated_at+interval '1 microsecond'),updated_by=auth.uid() where id=e.id returning updated_at into stamp;
 if p_action in ('SESSION_SAVE','SESSION_DELETE','SLOT_SAVE','SLOT_DELETE') then perform public.ejadwal_exam_assert_split_v1(e.id,array[dt]); end if;
 return stamp;
end $$;

create or replace function public.ejadwal_submit_exam_leave_v1(p_event_id uuid,p_teacher_id uuid,p_date date,p_sessions text[],p_category text,p_reason text) returns uuid
language plpgsql security definer set search_path='' as $$
declare rid uuid;
begin
 -- Public teacher submission is separate from committee read-only administration.
 perform 1 from public.ejadwal_exam_events where id=p_event_id for update;
 if p_date is null or p_sessions is null or cardinality(p_sessions) not between 1 and 100 or array_position(p_sessions,null) is not null or cardinality(p_sessions)<>(select count(distinct x) from unnest(p_sessions) x) or p_category is null or p_category not in ('PERSONAL','SCHOOL_DUTY') or p_reason is null or char_length(btrim(p_reason)) not between 1 and 1000 then raise exception 'Invalid exam leave request' using errcode='22023'; end if;
 if not exists(select 1 from public.ejadwal_exam_events e where e.id=p_event_id and e.deleted_at is null and e.status='PUBLISHED' and p_date between e.date_start and e.date_end) or p_date<(now() at time zone 'Asia/Jakarta')::date then raise exception 'Exam leave requires a current or future published date' using errcode='22023'; end if;
 if not exists(select 1 from public.teachers where id=p_teacher_id and is_active) then raise exception 'Invalid active teacher' using errcode='22023'; end if;
 if exists(select 1 from unnest(p_sessions) x where not exists(select 1 from public.ejadwal_exam_sessions s where s.event_id=p_event_id and s.exam_date=p_date and s.session_code=x and s.deleted_at is null)) then raise exception 'Unknown exam session' using errcode='22023'; end if;
 perform pg_advisory_xact_lock(hashtextextended(p_event_id::text||':'||p_teacher_id::text||':'||p_date::text,0));
 if exists(select 1 from public.ejadwal_exam_leave_requests where event_id=p_event_id and teacher_id=p_teacher_id and exam_date=p_date and deleted_at is null and status in ('PENDING','APPROVED') and public.ejadwal_exam_codes_overlap_v1(p_event_id,p_date,session_codes,p_sessions)) then raise exception 'Overlapping pending or approved exam leave' using errcode='22023'; end if;
 insert into public.ejadwal_exam_leave_requests(event_id,teacher_id,exam_date,session_codes,category,reason) values(p_event_id,p_teacher_id,p_date,p_sessions,p_category,btrim(p_reason)) returning id into rid;
 return rid;
end $$;

create or replace function public.ejadwal_publish_exam_v1(p_event_id uuid,p_expected_updated_at timestamptz,p_reviewed boolean)
returns timestamptz language plpgsql security definer set search_path='' as $$
declare e public.ejadwal_exam_events%rowtype; stamp timestamptz;
begin
 if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
 if p_reviewed is distinct from true then raise exception 'Review cross-context conflicts before publishing' using errcode='22023'; end if;
 perform pg_advisory_xact_lock(20261204, 2);
 select * into e from public.ejadwal_exam_events where id=p_event_id for update;
 if not found or e.deleted_at is not null or e.status<>'DRAFT' or e.updated_at is distinct from p_expected_updated_at then raise exception 'Draft changed or locked; reload before publishing' using errcode='40001'; end if;
 if exists(select 1 from public.ejadwal_exam_events x where x.id<>e.id and x.status in ('PUBLISHED','FINALIZED') and x.date_start<=e.date_end and e.date_start<=x.date_end) then raise exception 'Published exam periods overlap' using errcode='22023'; end if;
 if not exists(select 1 from public.ejadwal_exam_slots where event_id=e.id and deleted_at is null and session_code<>'HR') then raise exception 'No exam slots to publish' using errcode='22023'; end if;
 if exists(select 1 from public.ejadwal_exam_slots s join public.teachers t on t.id=s.teacher_id where s.event_id=e.id and s.deleted_at is null and not t.is_active) or exists(select 1 from public.ejadwal_exam_room_classes r join public.classes c on c.id=r.class_id where r.event_id=e.id and not c.is_active) then raise exception 'Inactive master identity; review draft' using errcode='22023'; end if;
 if exists(select 1 from public.ejadwal_exam_controlling c join public.teachers t on t.id=c.teacher_id join public.ejadwal_exam_sessions j using(event_id,exam_date,session_code)
   where c.event_id=e.id and c.deleted_at is null and (not t.is_active or j.deleted_at is not null or public.ejadwal_exam_regular_full_day_v1(c.teacher_id,c.exam_date) or exists(select 1 from public.ejadwal_exam_slots a where a.event_id=e.id and a.exam_date=c.exam_date and a.session_code=c.session_code and a.teacher_id=c.teacher_id and a.deleted_at is null))) then raise exception 'Controlling conflict or inactive identity; review draft'; end if;
 perform public.ejadwal_exam_assert_split_v1(e.id,null);
 update public.ejadwal_exam_events set status='PUBLISHED',updated_at=greatest(clock_timestamp(),e.updated_at+interval '1 microsecond'),updated_by=auth.uid() where id=e.id returning updated_at into stamp;
 return stamp;
end $$;

create or replace function public.ejadwal_exam_log_day_v1(p_event_id uuid,p_date date) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not (coalesce(public.current_user_is_staff(),false) or coalesce(public.current_user_has_role('EXAM_COMMITTEE'),false)) then raise exception 'Exam read access required' using errcode='42501'; end if;
 if not exists(select 1 from public.ejadwal_exam_events e where e.id=p_event_id and e.deleted_at is null and e.status in ('PUBLISHED','FINALIZED') and p_date between e.date_start and e.date_end) then raise exception 'Invalid exam date'; end if;
 return jsonb_build_object('event_id',p_event_id,'date',p_date,'updated_at',(select updated_at from public.ejadwal_exam_events where id=p_event_id),
 'leaves',(select coalesce(jsonb_agg(jsonb_build_object('id',l.id,'record',jsonb_build_object('id',l.id,'teacher_id',l.teacher_id,'teacher_name',t.full_name,'exam_date',l.exam_date,'session_codes',l.session_codes,'category',l.category,'reason',l.reason,'status',l.status,'created_at',l.created_at,'updated_at',l.updated_at,'decided_at',l.decided_at,'decision_note',l.decision_note,'duties','[]'::jsonb),'name',t.full_name,'phone',t.whatsapp_e164,'sessions',l.session_codes,'status',l.status,'reason',l.reason,'deleted',l.deleted_at is not null) order by l.created_at desc,l.id),'[]'::jsonb) from public.ejadwal_exam_leave_requests l join public.teachers t on t.id=l.teacher_id where l.event_id=p_event_id and l.exam_date=p_date),
 'badal',(select coalesce(jsonb_agg(jsonb_build_object('session',b.session_code,'start_time',j.start_time,'end_time',j.end_time,'room',b.room_code,'supervisor_no',b.supervisor_no,'original',o.full_name,'substitute',t.full_name,'gender',coalesce(t.gender::text,'UNKNOWN'),'subjects',(select coalesce(jsonb_agg(jsonb_build_object('class_name',c.display_name,'subject',p.subject) order by c.display_name,p.class_id),'[]'::jsonb) from public.ejadwal_exam_slot_subjects p join public.classes c on c.id=p.class_id where (p.event_id,p.exam_date,p.session_code,p.room_code)=(b.event_id,b.exam_date,b.session_code,b.room_code)),'phone',t.whatsapp_e164,'original_phone',o.whatsapp_e164,'note',b.note,'deleted',b.deleted_at is not null,'waiting',coalesce(s.leave_approved,true)) order by b.session_code,b.room_code,b.supervisor_no),'[]'::jsonb) from public.ejadwal_exam_badal b join public.teachers t on t.id=b.substitute_id join public.ejadwal_exam_effective_v1 s using(event_id,exam_date,session_code,room_code,supervisor_no) join public.ejadwal_exam_sessions j using(event_id,exam_date,session_code) left join public.teachers o on o.id=s.teacher_id where b.event_id=p_event_id and b.exam_date=p_date));
end $$;

-- EX-BETA.3A: keep the standard matrix; split an existing shared session atomically.
-- The original shared code is archived, never repointed if leave/Badal history exists.
create or replace function public.ejadwal_exam_split_editor_v1(p_event_id uuid,p_expected timestamptz,p_date date,p_code text,p_i_start time,p_i_end time,p_a_start time,p_a_end time,p_control_groups jsonb,p_reviewed boolean) returns timestamptz
language plpgsql security definer set search_path='' as $$
declare e public.ejadwal_exam_events%rowtype; j public.ejadwal_exam_sessions%rowtype; r record; g text; room_groups jsonb:='{}'; before_j jsonb; stamp timestamptz;
begin
 if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
 select * into e from public.ejadwal_exam_events where id=p_event_id for update;
 if not found or e.deleted_at is not null or e.status not in ('DRAFT','PUBLISHED') or e.updated_at is distinct from p_expected then raise exception 'Exam changed or locked; reload first' using errcode='40001'; end if;
 if p_date is null or p_date not between e.date_start and e.date_end or p_code is null or p_code !~ '^S[1-9][0-9]?$' or p_i_start is null or p_i_end is null or p_a_start is null or p_a_end is null or p_i_start>=p_i_end or p_a_start>=p_a_end or p_i_end='24:00:00'::time or p_a_end='24:00:00'::time or jsonb_typeof(p_control_groups) is distinct from 'object' then raise exception 'Invalid split session input'; end if;
 if e.status='PUBLISHED' and p_reviewed is distinct from true then raise exception 'Review changes before splitting published session'; end if;
 select * into j from public.ejadwal_exam_sessions where event_id=e.id and exam_date=p_date and session_code=p_code and deleted_at is null;
 if not found then raise exception 'Shared session not found'; end if;
 if exists(select 1 from public.ejadwal_exam_sessions where event_id=e.id and exam_date=p_date and session_code in (p_code||'I',p_code||'A')) then raise exception 'Split session keys already exist; edit the existing group sessions'; end if;
 -- Even archived leave or Badal history must not be silently reassigned to a new identity.
 if exists(select 1 from public.ejadwal_exam_leave_requests where event_id=e.id and exam_date=p_date and p_code=any(session_codes)) or exists(select 1 from public.ejadwal_exam_badal where event_id=e.id and exam_date=p_date and session_code=p_code) then raise exception 'Session has leave or Badal history; split requires explicit history migration'; end if;
 for r in select distinct room_code from public.ejadwal_exam_slots where event_id=e.id and exam_date=p_date and session_code=p_code and deleted_at is null loop
  select case when count(*)>0 and count(*)=count(v.grp) and count(distinct v.grp)=1 then min(v.grp) end into g from (select public.ejadwal_exam_class_suffix_v1(c.gender,c.display_name,c.code) grp from public.ejadwal_exam_slot_subjects p join public.classes c on c.id=p.class_id where p.event_id=e.id and p.exam_date=p_date and p.session_code=p_code and p.room_code=r.room_code) v;
  if g is null then raise exception 'Mixed or unknown class group in room %',r.room_code; end if;
  room_groups:=room_groups||jsonb_build_object(r.room_code,g);
 end loop;
 for r in select id,area from public.ejadwal_exam_controlling where event_id=e.id and exam_date=p_date and session_code=p_code and deleted_at is null loop
  g:=public.ejadwal_exam_area_suffix_v1(r.area);
  if g is null then g:=p_control_groups->>r.id::text; end if;
  if g is null or g not in ('I','A') then raise exception 'Choose controlling group for % (%)',r.area,r.id; end if;
 end loop;
 select jsonb_build_object('session',to_jsonb(j),'slots',(select coalesce(jsonb_agg(to_jsonb(s)),'[]') from public.ejadwal_exam_slots s where s.event_id=e.id and s.exam_date=p_date and s.session_code=p_code),'subjects',(select coalesce(jsonb_agg(to_jsonb(s)),'[]') from public.ejadwal_exam_slot_subjects s where s.event_id=e.id and s.exam_date=p_date and s.session_code=p_code),'controlling',(select coalesce(jsonb_agg(to_jsonb(c)),'[]') from public.ejadwal_exam_controlling c where c.event_id=e.id and c.exam_date=p_date and c.session_code=p_code)) into before_j;
 insert into public.ejadwal_exam_sessions(event_id,exam_date,session_code,start_time,end_time) values(e.id,p_date,p_code||'I',p_i_start,p_i_end),(e.id,p_date,p_code||'A',p_a_start,p_a_end);
 insert into public.ejadwal_exam_slots(event_id,exam_date,session_code,room_code,teacher_id,supervisor_no) select s.event_id,s.exam_date,p_code||(room_groups->>s.room_code),s.room_code,s.teacher_id,s.supervisor_no from public.ejadwal_exam_slots s where s.event_id=e.id and s.exam_date=p_date and s.session_code=p_code and s.deleted_at is null;
 insert into public.ejadwal_exam_slot_subjects(event_id,exam_date,session_code,room_code,class_id,subject) select p.event_id,p.exam_date,p_code||(room_groups->>p.room_code),p.room_code,p.class_id,p.subject from public.ejadwal_exam_slot_subjects p where p.event_id=e.id and p.exam_date=p_date and p.session_code=p_code and room_groups ? p.room_code;
 update public.ejadwal_exam_controlling c set session_code=p_code||coalesce(public.ejadwal_exam_area_suffix_v1(c.area),p_control_groups->>c.id::text),updated_at=clock_timestamp(),updated_by=auth.uid() where c.event_id=e.id and c.exam_date=p_date and c.session_code=p_code and c.deleted_at is null;
 update public.ejadwal_exam_slots set deleted_at=clock_timestamp() where event_id=e.id and exam_date=p_date and session_code=p_code and deleted_at is null;
 update public.ejadwal_exam_sessions set deleted_at=clock_timestamp() where event_id=e.id and exam_date=p_date and session_code=p_code;
 perform public.ejadwal_exam_assert_split_v1(e.id,array[p_date]);
 insert into public.ejadwal_exam_maintenance_audit(event_id,action,actor,before_data,after_data) values(e.id,'SESSION_SPLIT',auth.uid(),before_j,jsonb_build_object('date',p_date,'code',p_code,'room_groups',room_groups,'controlling_groups',p_control_groups,'ikhwan',jsonb_build_array(p_i_start,p_i_end),'akhwat',jsonb_build_array(p_a_start,p_a_end)));
 update public.ejadwal_exam_events set updated_at=greatest(clock_timestamp(),e.updated_at+interval '1 microsecond'),updated_by=auth.uid() where id=e.id returning updated_at into stamp;
 return stamp;
end $$;
revoke all on function public.ejadwal_exam_class_suffix_v1(text,text,text),public.ejadwal_exam_area_suffix_v1(text),public.ejadwal_exam_split_editor_v1(uuid,timestamptz,date,text,time,time,time,time,jsonb,boolean) from public,anon,authenticated;
grant execute on function public.ejadwal_exam_split_editor_v1(uuid,timestamptz,date,text,time,time,time,time,jsonb,boolean) to authenticated;
-- Standard matrix imports retain group clocks already configured for matching logical sessions.
-- Called by existing locked, staff-only import RPCs, before any data is modified.
create or replace function public.ejadwal_exam_retain_split_import_v1(ev uuid,payload jsonb) returns jsonb
language plpgsql stable set search_path='' as $$
declare result jsonb:=payload; item jsonb; g text; cfg record; mapped jsonb; arr jsonb; targets jsonb:='{}'; rm text; key text; rec record;
begin
 if not exists(select 1 from public.ejadwal_exam_sessions s where s.event_id=ev and s.deleted_at is null and s.session_code ~ '[IA]$') then return payload; end if;
 -- Capture configured group sessions only when the incoming logical shared session is present.
 for item in select value from jsonb_array_elements(payload->'sessions') loop
  if (item->>'session_code') ~ '^S[1-9][0-9]?$' and exists(select 1 from public.ejadwal_exam_sessions s where s.event_id=ev and s.exam_date=(item->>'exam_date')::date and s.deleted_at is null and s.session_code in ((item->>'session_code')||'I',(item->>'session_code')||'A')) then
   key:=(item->>'exam_date')||':'||(item->>'session_code');
   if (select count(*) from public.ejadwal_exam_sessions s where s.event_id=ev and s.exam_date=(item->>'exam_date')::date and s.deleted_at is null and s.session_code in ((item->>'session_code')||'I',(item->>'session_code')||'A'))<>2 then raise exception 'Both configured group sessions required for standard matrix reimport'; end if;
   targets:=targets||jsonb_build_object(key,true);
  end if;
 end loop;
 if targets='{}'::jsonb then return payload; end if;
 arr:='[]';
 for item in select value from jsonb_array_elements(payload->'sessions') loop
  key:=(item->>'exam_date')||':'||(item->>'session_code');
  if targets ? key then
   for cfg in select s.session_code,s.start_time,s.end_time from public.ejadwal_exam_sessions s where s.event_id=ev and s.exam_date=(item->>'exam_date')::date and s.deleted_at is null and s.session_code in ((item->>'session_code')||'I',(item->>'session_code')||'A') order by s.session_code loop
    arr:=arr||jsonb_build_array(item||jsonb_build_object('session_code',cfg.session_code,'start_time',cfg.start_time,'end_time',cfg.end_time));
   end loop;
  else arr:=arr||jsonb_build_array(item); end if;
 end loop;
 result:=jsonb_set(result,'{sessions}',arr);
 -- Classify each room from actual subjects for that session, not the teacher or room number.
 mapped:='{}'; arr:='[]';
 for item in select value from jsonb_array_elements(payload->'slots') loop
  key:=(item->>'exam_date')||':'||(item->>'session_code'); rm:=item->>'room_code';
  if targets ? key then
   if not(mapped ? (key||':'||rm)) then
    select case when count(*)>0 and count(*)=count(v.grp) and count(distinct v.grp)=1 then min(v.grp) end into g from (select public.ejadwal_exam_class_suffix_v1(c.gender,c.display_name,c.code) grp from jsonb_to_recordset(payload->'subjects') p(exam_date date,session_code text,room_code text,class_id uuid) join public.classes c on c.id=p.class_id where p.exam_date=(item->>'exam_date')::date and p.session_code=item->>'session_code' and p.room_code=rm) v;
    if g is null then raise exception 'Mixed or unknown class group in imported room %',rm; end if;
    mapped:=mapped||jsonb_build_object(key||':'||rm,g);
   end if;
   item:=item||jsonb_build_object('session_code',(item->>'session_code')||(mapped->>(key||':'||rm)));
  end if;
  arr:=arr||jsonb_build_array(item);
 end loop;
 result:=jsonb_set(result,'{slots}',arr); arr:='[]';
 for item in select value from jsonb_array_elements(payload->'subjects') loop
  key:=(item->>'exam_date')||':'||(item->>'session_code'); rm:=item->>'room_code';
  if targets ? key then
   g:=mapped->>(key||':'||rm); if g is null then raise exception 'Subject has no matching imported room'; end if;
   item:=item||jsonb_build_object('session_code',(item->>'session_code')||g);
  end if;
  arr:=arr||jsonb_build_array(item);
 end loop;
 result:=jsonb_set(result,'{subjects}',arr); arr:='[]';
 for item in select value from jsonb_array_elements(coalesce(payload->'controlling','[]')) loop
  key:=(item->>'exam_date')||':'||(item->>'session_code');
  if targets ? key then
   g:=public.ejadwal_exam_area_suffix_v1(item->>'area');
   if g is null then
    select case when count(distinct right(c.session_code,1))=1 then min(right(c.session_code,1)) end into g from public.ejadwal_exam_controlling c where c.event_id=ev and c.exam_date=(item->>'exam_date')::date and c.session_code in ((item->>'session_code')||'I',(item->>'session_code')||'A') and c.deleted_at is null and lower(btrim(c.area))=lower(btrim(item->>'area')) and c.teacher_id=(item->>'teacher_id')::uuid;
    if g is null then select case when count(distinct right(c.session_code,1))=1 then min(right(c.session_code,1)) end into g from public.ejadwal_exam_controlling c where c.event_id=ev and c.exam_date=(item->>'exam_date')::date and c.session_code in ((item->>'session_code')||'I',(item->>'session_code')||'A') and c.deleted_at is null and lower(btrim(c.area))=lower(btrim(item->>'area')); end if;
   end if;
   if g is null then raise exception 'Unknown controlling group: %; identify area as Ikhwan or Akhwat',item->>'area'; end if;
   item:=item||jsonb_build_object('session_code',(item->>'session_code')||g);
  end if;
  arr:=arr||jsonb_build_array(item);
 end loop;
 return jsonb_set(result,'{controlling}',arr)||jsonb_build_object('split_session_schema',1);
end $$;
revoke all on function public.ejadwal_exam_retain_split_import_v1(uuid,jsonb) from public,anon,authenticated;

create or replace function public.ejadwal_exam_edit_day_v1(p_event_id uuid,p_date date) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare e public.ejadwal_exam_events%rowtype;
begin
 if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'ADMIN/WAKASEK required' using errcode='42501'; end if;
 select * into e from public.ejadwal_exam_events where id=p_event_id and deleted_at is null;
 if not found or p_date is null or p_date not between e.date_start and e.date_end then raise exception 'Invalid exam day'; end if;
 return jsonb_build_object('supervisor_schema',2,'updated_at',e.updated_at,
 'sessions',(select coalesce(jsonb_agg(jsonb_build_object('exam_date',s.exam_date,'session_code',s.session_code,'start_time',s.start_time,'end_time',s.end_time) order by s.start_time),'[]'::jsonb) from public.ejadwal_exam_sessions s where s.event_id=e.id and s.exam_date=p_date and s.deleted_at is null),
 'rooms',(select coalesce(jsonb_agg(r.room_code order by r.room_code),'[]'::jsonb) from public.ejadwal_exam_rooms r where r.event_id=e.id),
 'teachers',(select coalesce(jsonb_agg(jsonb_build_object('id',t.id,'name',t.full_name) order by t.full_name),'[]'::jsonb) from public.teachers t where t.is_active),
 'room_classes',(select coalesce(jsonb_agg(jsonb_build_object('room_code',r.room_code,'id',c.id,'name',c.display_name,'group',public.ejadwal_exam_class_suffix_v1(c.gender,c.display_name,c.code)) order by c.display_name),'[]'::jsonb) from public.ejadwal_exam_room_classes r join public.classes c on c.id=r.class_id where r.event_id=e.id and c.is_active),
 'controls',(select coalesce(jsonb_agg(jsonb_build_object('id',c.id,'session_code',c.session_code,'area',c.area,'teacher_name',t.full_name,'group',public.ejadwal_exam_area_suffix_v1(c.area)) order by c.area,t.full_name),'[]'::jsonb) from public.ejadwal_exam_controlling c join public.teachers t on t.id=c.teacher_id where c.event_id=e.id and c.exam_date=p_date and c.deleted_at is null),
 'protected_sessions',(select coalesce(jsonb_agg(distinct k),'[]'::jsonb) from (select unnest(l.session_codes) k from public.ejadwal_exam_leave_requests l where l.event_id=e.id and l.exam_date=p_date union select b.session_code from public.ejadwal_exam_badal b where b.event_id=e.id and b.exam_date=p_date) q),
 'slots',(select coalesce(jsonb_agg(jsonb_build_object('session_code',s.session_code,'room_code',s.room_code,'supervisor_no',s.supervisor_no,'teacher_id',s.teacher_id,'subjects',(select coalesce(jsonb_agg(jsonb_build_object('class_id',p.class_id,'subject',p.subject) order by p.class_id),'[]'::jsonb) from public.ejadwal_exam_slot_subjects p where (p.event_id,p.exam_date,p.session_code,p.room_code)=(s.event_id,s.exam_date,s.session_code,s.room_code))) order by s.session_code,s.room_code,s.supervisor_no),'[]'::jsonb) from public.ejadwal_exam_slots s where s.event_id=e.id and s.exam_date=p_date and s.deleted_at is null));
end $$;


commit;
