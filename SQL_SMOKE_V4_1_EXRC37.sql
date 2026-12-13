-- STAGING ONLY. Requires ADMIN and >=2 active classes and >=3 active teachers. Rolls back.
begin;
do $$
declare actor uuid; cls uuid[]; ts uuid[]; d date; a uuid; b uuid; payload jsonb; baseline text; before_slots jsonb; after_slots jsonb; stale_rejected boolean:=false;
begin
 select user_id into actor from public.user_roles where role='ADMIN' limit 1;
 select array_agg(id) into cls from (select id from public.classes where is_active order by id limit 2) q;
 select array_agg(id) into ts from (select id from public.teachers where is_active order by id limit 3) q;
 if actor is null or coalesce(cardinality(cls),0)<2 or coalesce(cardinality(ts),0)<3 then raise exception 'Staging fixtures missing'; end if;
 perform set_config('request.jwt.claim.sub',actor::text,true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated')::text,true);
 select greatest(current_date,coalesce((select max(schedule_date) from public.schedule_incidentals),current_date),coalesce((select max(date_end) from public.academic_events),current_date))+30 into d;
 select md5(coalesce(string_agg(to_jsonb(m)::text,',' order by id),'')) into baseline from public.schedule_master m;
 -- Fixture creation via existing importer; two different lessons and a team member on side A.
 perform public.ejadwal_publish_dated_schedule_import_v2(jsonb_build_array(
  jsonb_build_object('schedule_date',d,'class_id',cls[1],'period',1,'start_time','07:40','end_time','08:40','subject','TRACE A','is_combined',false,'teacher_ids',jsonb_build_array(ts[1],ts[3])),
  jsonb_build_object('schedule_date',d,'class_id',cls[2],'period',1,'start_time','07:40','end_time','08:40','subject','TRACE B','is_combined',false,'teacher_ids',jsonb_build_array(ts[2]))),'[]'::jsonb,'staging swap',true);
 select id into a from public.schedule_incidentals where schedule_date=d and class_id=cls[1] and period=1 and deleted_at is null;
 select id into b from public.schedule_incidentals where schedule_date=d and class_id=cls[2] and period=1 and deleted_at is null;
 select jsonb_agg(to_jsonb(si)-'updated_at' order by id) into before_slots from public.schedule_incidentals si where id in (a,b);
 payload:=jsonb_build_array(
 jsonb_build_object('class_id',cls[1],'period',1,'incidental_id',a,'master_id',null,'expected_teacher_ids',jsonb_build_array(ts[1],ts[3]),'from_teacher_id',ts[1],'to_teacher_id',ts[2]),
 jsonb_build_object('class_id',cls[2],'period',1,'incidental_id',b,'master_id',null,'expected_teacher_ids',jsonb_build_array(ts[2]),'from_teacher_id',ts[2],'to_teacher_id',ts[1]));
 perform public.ejadwal_swap_dated_teachers_v1(d,payload);
 if (select array_agg(teacher_id order by position) from public.schedule_incidental_teacher_overrides where incidental_id=a) is distinct from array[ts[2],ts[3]] then raise exception 'A team incorrect'; end if;
 if (select array_agg(teacher_id order by position) from public.schedule_incidental_teacher_overrides where incidental_id=b) is distinct from array[ts[1]] then raise exception 'B team incorrect'; end if;
 select jsonb_agg(to_jsonb(si)-'updated_at' order by id) into after_slots from public.schedule_incidentals si where id in (a,b);
 if before_slots is distinct from after_slots then raise exception 'Non-teacher metadata changed'; end if;
 begin perform public.ejadwal_swap_dated_teachers_v1(d,payload); exception when raise_exception then if sqlerrm='STALE_OR_INVALID_SWAP_TEAM' then stale_rejected:=true; else raise; end if; end;
 if not stale_rejected then raise exception 'Stale request accepted'; end if;
 if (select array_agg(teacher_id order by position) from public.schedule_incidental_teacher_overrides where incidental_id=a) is distinct from array[ts[2],ts[3]] then raise exception 'Stale swap changed data'; end if;
 if (select md5(coalesce(string_agg(to_jsonb(m)::text,',' order by id),'')) from public.schedule_master m) is distinct from baseline then raise exception 'Master changed'; end if;
 if not exists(select 1 from public.audit_logs where action='SCHEDULE_DATED_TEACHER_SWAP' and after_data->>'date'=d::text) then raise exception 'Audit missing'; end if;
 raise notice 'EX-RC.3.7 staging smoke passed; rollback follows';
end $$;
set constraints all immediate;
rollback;
