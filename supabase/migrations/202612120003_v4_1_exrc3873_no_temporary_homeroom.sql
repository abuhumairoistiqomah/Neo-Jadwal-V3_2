-- EX-RC.3.8.7.3: requires EX-RC.3.8.7; no changes to regular Homeroom or existing data.
begin;
create or replace function public.ejadwal_create_temporary_class_v1(p_name text,p_gender text,p_from date,p_until date,p_rows jsonb,p_version jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); cid uuid; label text; payload jsonb; inserted int:=0; r record;
begin
 if actor is null or not coalesce(public.current_user_has_role('ADMIN'),false) then raise exception 'ADMIN required' using errcode='42501'; end if;
 if p_gender is null or p_gender not in ('IKHWAN','AKHWAT') or nullif(btrim(p_name),'') is null or p_from is null or p_until is null or not isfinite(p_from) or not isfinite(p_until) or p_from>p_until or jsonb_typeof(p_rows) is distinct from 'array' then raise exception 'INVALID_TEMPORARY_CLASS' using errcode='22023'; end if;
 label:=regexp_replace(btrim(p_name),'\s+',' ','g');
 if upper(label) !~ ('(^|\s)'||p_gender||'$') then label:=label||' '||p_gender; end if;
 -- Label must identify one class in the existing name-based timetable; no ambiguous combined delimiter.
 if label ~* '[;,/|&+]|\mand\M' then raise exception 'Nama kelas mengandung pemisah kelas gabung'; end if;
 if exists(select 1 from jsonb_to_recordset(p_rows) a(schedule_date date,period smallint,start_time time,end_time time,subject text,teacher_ids uuid[],room_id text) where a.schedule_date is null or a.schedule_date not between p_from and p_until or a.period is null or a.period not between 1 and 6 or a.start_time is null or a.end_time is null or a.start_time>=a.end_time or nullif(btrim(a.subject),'') is null or coalesce(cardinality(a.teacher_ids),0) not between 1 and 6 or array_position(a.teacher_ids,null) is not null or (a.room_id is not null and not exists(select 1 from public.rooms rm where rm.id=a.room_id and rm.status='ACTIVE'))) then raise exception 'INVALID_TEMPORARY_SLOT'; end if;
 -- Same lock ordering as the dated importer; version validates the reviewed snapshot.
 for r in select distinct a.schedule_date,g.period from jsonb_to_recordset(p_rows) a(schedule_date date) cross join generate_series(0,6) g(period) order by a.schedule_date,g.period loop
  perform pg_advisory_xact_lock(hashtext(r.schedule_date::text||':'||r.period::text));
 end loop;
 lock table public.classes in share row exclusive mode;
 lock table public.schedule_incidentals in share row exclusive mode;
 lock table public.academic_events in share row exclusive mode;
 if p_version is null or public.ejadwal_schedule_read_versions_v1() is distinct from p_version then raise exception 'STALE_TEMPORARY_CLASS — Muat ulang jadwal dan periksa guru kembali'; end if;
 if exists(select 1 from public.classes c where lower(regexp_replace(btrim(c.display_name),'\s+',' ','g'))=lower(label) or lower(c.code)=lower(label)) then raise exception 'Nama kelas sudah digunakan; gunakan nama yang unik'; end if;
 insert into public.classes(code,display_name,gender,grade_level,program,active_from,active_until,is_active)
 values('TMP-'||gen_random_uuid()::text,label,p_gender,null,'TEMPORARY',p_from,p_until,true) returning id into cid;
 if jsonb_array_length(p_rows)>0 then
  select jsonb_agg(jsonb_build_object('schedule_date',a.schedule_date,'class_id',cid,'period',a.period,'start_time',a.start_time,'end_time',a.end_time,'subject',a.subject,'teacher_ids',a.teacher_ids,'is_combined',false)) into payload from jsonb_to_recordset(p_rows) a(schedule_date date,period smallint,start_time time,end_time time,subject text,teacher_ids uuid[]);
  -- Existing import RPC performs team/slot validation and creates ADDITIONAL rows only.
  perform public.ejadwal_publish_dated_schedule_import_v4(payload,'[]'::jsonb,'Kelas Sementara',true,'Kelas Sementara','CLEAR');
  update public.schedule_incidentals si set override_room_id=a.room_id,override_room_cleared=false
   from jsonb_to_recordset(p_rows) a(schedule_date date,period smallint,room_id text)
   where si.class_id=cid and si.schedule_date=a.schedule_date and si.period=a.period and si.deleted_at is null and a.room_id is not null;
  inserted:=jsonb_array_length(p_rows);
 end if;
 insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_data) values(actor,'TEMPORARY_CLASS_CREATE','CLASS',cid::text,jsonb_build_object('display_name',label,'active_from',p_from,'active_until',p_until,'slots',inserted));
 return jsonb_build_object('class_id',cid,'display_name',label,'inserted',inserted);
end $$;
revoke all on function public.ejadwal_create_temporary_class_v1(text,text,date,date,jsonb,jsonb) from public,anon,authenticated;
grant execute on function public.ejadwal_create_temporary_class_v1(text,text,date,date,jsonb,jsonb) to authenticated;

-- Do not create new JP0 sessions for temporary classes through other dated writers.
-- Existing rows are not rewritten; soft deletion and unchanged historical keys remain allowed.
create or replace function public.ejadwal_guard_temporary_no_jp0_v1() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 if new.period<>0 or new.deleted_at is not null then return new; end if;
 if tg_op='UPDATE' then
  if old.deleted_at is null and old.period=new.period and old.class_id=new.class_id and old.schedule_date=new.schedule_date then return new; end if;
 end if;
 if exists(select 1 from public.classes c where c.id=new.class_id and c.active_from is not null) then
  raise exception 'TEMPORARY_CLASS_NO_JP0 — Kelas sementara dimulai dari JP 1' using errcode='22023';
 end if;
 return new;
end $$;
revoke all on function public.ejadwal_guard_temporary_no_jp0_v1() from public,anon,authenticated;
drop trigger if exists trg_temporary_no_jp0_v1 on public.schedule_incidentals;
create trigger trg_temporary_no_jp0_v1 before insert or update of class_id,schedule_date,period,deleted_at on public.schedule_incidentals for each row execute function public.ejadwal_guard_temporary_no_jp0_v1();

commit;
