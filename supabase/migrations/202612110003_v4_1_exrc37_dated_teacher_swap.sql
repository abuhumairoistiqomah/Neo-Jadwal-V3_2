begin;
-- Atomic teacher-only swap of dated slots. Existing lessons and master remain intact.
create or replace function public.ejadwal_swap_dated_teachers_v1(p_date date,p_changes jsonb)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
declare
 r record; v_inc uuid; v_master uuid; v_current uuid[]; v_next uuid[];
 v_pairs uuid[]; v_before jsonb; v_written uuid[] := '{}';
begin
 if auth.uid() is null or not coalesce(public.current_user_has_role('ADMIN'),false) then raise exception 'ADMIN_REQUIRED'; end if;
 if p_date is null or jsonb_typeof(p_changes) is distinct from 'array' or jsonb_array_length(p_changes)<2 then raise exception 'SWAP_ROWS_REQUIRED'; end if;
 if exists(select 1 from jsonb_to_recordset(p_changes) as x(class_id uuid,period smallint) group by class_id,period having count(*)>1) then raise exception 'DUPLICATE_SWAP_SLOT'; end if;
 select array_agg(distinct t) into v_pairs from jsonb_to_recordset(p_changes) as x(from_teacher_id uuid,to_teacher_id uuid) cross join lateral unnest(array[x.from_teacher_id,x.to_teacher_id]) t;
 if cardinality(v_pairs) is distinct from 2 or array_position(v_pairs,null::uuid) is not null or (select count(distinct x.from_teacher_id) from jsonb_to_recordset(p_changes) as x(from_teacher_id uuid))<>2 then raise exception 'INVALID_SWAP_PAIR'; end if;
 -- Same lock ordering as the existing dated import writer.
 for r in select distinct period from jsonb_to_recordset(p_changes) as x(period smallint) order by period loop
   perform pg_advisory_xact_lock(hashtext(p_date::text||':'||r.period::text));
 end loop;
 lock table public.schedule_incidentals in share row exclusive mode;
 -- Validate every row before writing. Locks cover existing rows and prevent lost updates by other dated editors.
 for r in select * from jsonb_to_recordset(p_changes) as x(class_id uuid,period smallint,incidental_id uuid,master_id uuid,expected_teacher_ids uuid[],from_teacher_id uuid,to_teacher_id uuid) order by period,class_id loop
   if r.class_id is null or r.period is null or r.period not between 0 and 6 or r.from_teacher_id is null or r.to_teacher_id is null or r.from_teacher_id=r.to_teacher_id then raise exception 'INVALID_SWAP_SLOT'; end if;
   if not exists(select 1 from public.classes where id=r.class_id and is_active) or not exists(select 1 from public.teachers where id=r.to_teacher_id and is_active) then raise exception 'SWAP_MASTER_DATA_CHANGED'; end if;
   v_inc:=null; v_master:=null;
   select id into v_inc from public.schedule_incidentals where schedule_date=p_date and class_id=r.class_id and period=r.period and deleted_at is null for update;
   if (select count(*) from public.schedule_incidentals where schedule_date=p_date and class_id=r.class_id and period=r.period and deleted_at is null)>1 then raise exception 'AMBIGUOUS_INCIDENTAL_SLOT'; end if;
   if v_inc is distinct from r.incidental_id then raise exception 'STALE_SWAP_SLOT'; end if;
   if r.master_id is not null then
     select id into v_master from public.schedule_master where id=r.master_id and class_id=r.class_id and day_of_week=extract(isodow from p_date) and period=r.period and is_active and deleted_at is null for update;
     if v_master is null then raise exception 'STALE_MASTER_SLOT'; end if;
   elsif v_inc is null then raise exception 'STALE_SWAP_SLOT'; end if;
   if v_inc is not null and exists(select 1 from public.schedule_incidental_teacher_overrides where incidental_id=v_inc) then
     select array_agg(teacher_id order by position) into v_current from public.schedule_incidental_teacher_overrides where incidental_id=v_inc and action='SET';
   else
     select array_agg(teacher_id order by position) into v_current from public.schedule_master_teachers where schedule_id=v_master;
   end if;
   if r.expected_teacher_ids is null or v_current is null or array_position(v_current,null::uuid) is not null or cardinality(v_current)<>cardinality(r.expected_teacher_ids) or not (v_current @> r.expected_teacher_ids and v_current <@ r.expected_teacher_ids) or not (r.from_teacher_id=any(v_current)) or r.to_teacher_id=any(v_current) then raise exception 'STALE_OR_INVALID_SWAP_TEAM'; end if;
   if cardinality(v_current)<>(select count(distinct t) from unnest(v_current) t) then raise exception 'DUPLICATE_TEACHER_TEAM'; end if;
 end loop;
 for r in select * from jsonb_to_recordset(p_changes) as x(class_id uuid,period smallint,incidental_id uuid,master_id uuid,expected_teacher_ids uuid[],from_teacher_id uuid,to_teacher_id uuid) order by period,class_id loop
   v_inc:=r.incidental_id;
   if v_inc is not null and exists(select 1 from public.schedule_incidental_teacher_overrides where incidental_id=v_inc) then
     select array_agg(teacher_id order by position) into v_current from public.schedule_incidental_teacher_overrides where incidental_id=v_inc and action='SET';
   else select array_agg(teacher_id order by position) into v_current from public.schedule_master_teachers where schedule_id=r.master_id; end if;
   v_next:=array_replace(v_current,r.from_teacher_id,r.to_teacher_id);
   v_before:=jsonb_build_object('incidental_id',v_inc,'teacher_ids',v_current,'master_id',r.master_id);
   if v_inc is null then
     insert into public.schedule_incidentals(schedule_date,class_id,period,kind,reason,incidental_type) values(p_date,r.class_id,r.period,'OVERRIDE',null,'Perubahan Jadwal') returning id into v_inc;
   else update public.schedule_incidentals set updated_at=now() where id=v_inc; end if;
   delete from public.schedule_incidental_teacher_overrides where incidental_id=v_inc;
   insert into public.schedule_incidental_teacher_overrides(incidental_id,position,action,teacher_id,teacher_name_snapshot)
   select v_inc,t.ordinality::smallint,'SET',q.id,q.full_name from unnest(v_next) with ordinality t(id,ordinality) join public.teachers q on q.id=t.id;
   v_written:=array_append(v_written,v_inc);
   insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,before_data,after_data) values(auth.uid(),case when r.incidental_id is null then 'SCHEDULE_INCIDENTAL_INSERT' else 'SCHEDULE_INCIDENTAL_UPDATE' end,'SCHEDULE_INCIDENTAL',v_inc::text,v_before,jsonb_build_object('mode','TEACHER_SWAP','schedule_date',p_date,'class_id',r.class_id,'period',r.period,'teacher_ids',v_next));
 end loop;
 insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_data) values(auth.uid(),'SCHEDULE_DATED_TEACHER_SWAP','SCHEDULE_INCIDENTAL',v_written[1]::text,jsonb_build_object('date',p_date,'ids',v_written,'changes',p_changes));
end $$;
revoke all on function public.ejadwal_swap_dated_teachers_v1(date,jsonb) from public,anon,authenticated;
grant execute on function public.ejadwal_swap_dated_teachers_v1(date,jsonb) to authenticated;
notify pgrst,'reload schema';
commit;
