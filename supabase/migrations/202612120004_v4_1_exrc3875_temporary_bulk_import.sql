-- EX-RC.3.8.7.5: atomic creation of dated temporary classes. Requires 3.8.7.3.
begin;
create or replace function public.ejadwal_import_temporary_classes_v1(p_classes jsonb,p_version jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); c record; r record; cid uuid; label text; payload jsonb:='[]'::jsonb; created integer:=0; inserted integer:=0; result jsonb;
begin
 if actor is null or not coalesce(public.current_user_has_role('ADMIN'),false) then raise exception 'ADMIN required' using errcode='42501'; end if;
 if jsonb_typeof(p_classes) is distinct from 'array' then raise exception 'INVALID_TEMPORARY_IMPORT' using errcode='22023'; end if;
 if jsonb_array_length(p_classes)=0 then raise exception 'EMPTY_TEMPORARY_IMPORT' using errcode='22023'; end if;
 for c in select * from jsonb_to_recordset(p_classes) as x(name text,gender text,start date,"end" date,rows jsonb) loop
  if c.gender is null or c.gender not in ('IKHWAN','AKHWAT') or nullif(btrim(c.name),'') is null or c.start is null or c."end" is null or not isfinite(c.start) or not isfinite(c."end") or c.start>c."end" or jsonb_typeof(c.rows) is distinct from 'array' then raise exception 'INVALID_TEMPORARY_CLASS' using errcode='22023'; end if;
  if jsonb_array_length(c.rows)=0 then raise exception 'EMPTY_TEMPORARY_CLASS' using errcode='22023'; end if;
  if exists(select 1 from jsonb_to_recordset(c.rows) a(schedule_date date,period smallint,start_time time,end_time time,subject text,teacher_ids uuid[],room_id text) where a.schedule_date is null or a.schedule_date not between c.start and c."end" or a.period is null or a.period not between 1 and 6 or a.start_time is null or a.end_time is null or a.start_time>=a.end_time or nullif(btrim(a.subject),'') is null or coalesce(cardinality(a.teacher_ids),0) not between 1 and 6 or array_position(a.teacher_ids,null) is not null or a.room_id is not null) then raise exception 'INVALID_TEMPORARY_SLOT' using errcode='22023'; end if;
 end loop;
 -- Use the same advisory locking order as existing dated writers, across the complete import.
 for r in select distinct a.schedule_date,g.period from jsonb_to_recordset(p_classes) as batch_class(rows jsonb) cross join lateral jsonb_to_recordset(batch_class.rows) as a(schedule_date date) cross join generate_series(0,6) g(period) order by a.schedule_date,g.period loop
  perform pg_advisory_xact_lock(hashtext(r.schedule_date::text||':'||r.period::text));
 end loop;
 lock table public.classes in share row exclusive mode;
 lock table public.schedule_incidentals in share row exclusive mode;
 lock table public.academic_events in share row exclusive mode;
 if p_version is null or public.ejadwal_schedule_read_versions_v1() is distinct from p_version then raise exception 'STALE_TEMPORARY_IMPORT — Muat ulang jadwal dan periksa guru kembali'; end if;
 for c in select * from jsonb_to_recordset(p_classes) as x(name text,gender text,start date,"end" date,rows jsonb) loop
  label:=regexp_replace(btrim(c.name),'\s+',' ','g');
  if upper(label) !~ ('(^|\s)'||c.gender||'$') then raise exception 'Nama kelas harus berakhiran gender yang dipilih'; end if;
  if label ~* '[;,/|&+]|\mand\M' then raise exception 'Nama kelas mengandung pemisah kelas gabung'; end if;
  if exists(select 1 from public.classes cl where lower(regexp_replace(btrim(cl.display_name),'\s+',' ','g'))=lower(label) or lower(cl.code)=lower(label)) then raise exception 'Nama kelas sudah digunakan: %',label; end if;
  insert into public.classes(code,display_name,gender,grade_level,program,active_from,active_until,is_active)
  values('TMP-'||gen_random_uuid()::text,label,c.gender,null,'TEMPORARY',c.start,c."end",true) returning id into cid;
  payload:=payload||(select jsonb_agg(jsonb_build_object('schedule_date',a.schedule_date,'class_id',cid,'period',a.period,'start_time',a.start_time,'end_time',a.end_time,'subject',a.subject,'teacher_ids',a.teacher_ids,'is_combined',false)) from jsonb_to_recordset(c.rows) a(schedule_date date,period smallint,start_time time,end_time time,subject text,teacher_ids uuid[]));
  inserted:=inserted+jsonb_array_length(c.rows);created:=created+1;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_data) values(actor,'TEMPORARY_CLASS_CREATE','CLASS',cid::text,jsonb_build_object('display_name',label,'active_from',c.start,'active_until',c."end",'slots',jsonb_array_length(c.rows),'source','BULK_IMPORT'));
 end loop;
 -- One publish validates cross-class teacher overlaps, active teachers, duplicates, and inserts the full batch.
 result:=public.ejadwal_publish_dated_schedule_import_v4(payload,'[]'::jsonb,'Kelas Sementara',true,'Kelas Sementara','CLEAR');
 if (result->>'inserted')::integer is distinct from inserted then raise exception 'TEMPORARY_IMPORT_COUNT_MISMATCH'; end if;
 return jsonb_build_object('classes',created,'inserted',inserted);
end $$;
revoke all on function public.ejadwal_import_temporary_classes_v1(jsonb,jsonb) from public,anon,authenticated;
grant execute on function public.ejadwal_import_temporary_classes_v1(jsonb,jsonb) to authenticated;
commit;
