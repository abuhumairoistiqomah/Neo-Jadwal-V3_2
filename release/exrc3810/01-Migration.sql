-- EX-RC.3.8.10 — parent schedule broadcasts. Apply after EX-RC.3.8.7.5.
begin;
create table if not exists public.schedule_broadcasts (
 id uuid primary key default gen_random_uuid(),
 body text not null check (length(btrim(body)) > 0),
 expires_on date not null check (isfinite(expires_on)),
 enabled boolean not null default true,
 created_by uuid references auth.users(id) on delete set null,
 updated_by uuid references auth.users(id) on delete set null,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create table if not exists public.schedule_broadcast_classes (
 broadcast_id uuid not null references public.schedule_broadcasts(id) on delete cascade,
 class_id uuid not null references public.classes(id) on delete cascade,
 primary key(broadcast_id,class_id)
);
create index if not exists schedule_broadcast_classes_class_idx on public.schedule_broadcast_classes(class_id,broadcast_id);
alter table public.schedule_broadcasts enable row level security;
alter table public.schedule_broadcast_classes enable row level security;
-- No direct client access, including staff. All reads/writes use bounded RPCs below.
revoke all on public.schedule_broadcasts,public.schedule_broadcast_classes from public,anon,authenticated;
create or replace function public.ejadwal_parent_broadcasts_v1(p_class_name text)
returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(jsonb_build_object('id',b.id,'body',b.body,'expires_on',b.expires_on,'enabled',b.enabled,'updated_at',b.updated_at) order by b.updated_at desc,b.id),'[]'::jsonb)
 from public.schedule_broadcasts b
 where b.enabled and b.expires_on >= (now() at time zone 'Asia/Jakarta')::date
 and exists(select 1 from public.schedule_broadcast_classes x join public.classes c on c.id=x.class_id
 where x.broadcast_id=b.id and c.is_active and btrim(c.display_name)=btrim(p_class_name)
 and (c.active_until is null or c.active_until >= (now() at time zone 'Asia/Jakarta')::date))
 -- Do not resolve ambiguous display names to a different class.
 and (select count(*) from public.classes c where c.is_active and btrim(c.display_name)=btrim(p_class_name))=1;
$$;
create or replace function public.ejadwal_manage_broadcasts_v1()
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'Staff access required' using errcode='42501'; end if;
 return jsonb_build_object(
 'classes',(select coalesce(jsonb_agg(jsonb_build_object('id',c.id,'name',c.display_name,'grade_level',c.grade_level,'program',c.program,'available',c.is_active and (c.active_until is null or c.active_until >= (now() at time zone 'Asia/Jakarta')::date)) order by c.display_name,c.id),'[]'::jsonb) from public.classes c where c.is_active or exists(select 1 from public.schedule_broadcast_classes x where x.class_id=c.id)),
 'broadcasts',(select coalesce(jsonb_agg(jsonb_build_object('id',b.id,'body',b.body,'expires_on',b.expires_on,'enabled',b.enabled,'updated_at',b.updated_at,'class_ids',(select coalesce(jsonb_agg(x.class_id order by x.class_id),'[]'::jsonb) from public.schedule_broadcast_classes x where x.broadcast_id=b.id)) order by b.updated_at desc,b.id),'[]'::jsonb) from public.schedule_broadcasts b));
end $$;
create or replace function public.ejadwal_save_broadcast_v1(p_id uuid,p_body text,p_expires_on date,p_class_ids uuid[],p_enabled boolean,p_expected_updated_at timestamptz)
returns uuid language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); bid uuid; old_row jsonb; new_row jsonb; previous_stamp timestamptz;
begin
 if actor is null or not coalesce(public.current_user_is_staff(),false) then raise exception 'Staff access required' using errcode='42501'; end if;
 if nullif(btrim(p_body),'') is null or p_expires_on is null or not isfinite(p_expires_on) or p_enabled is null or coalesce(cardinality(p_class_ids),0)=0 or array_position(p_class_ids,null) is not null then raise exception 'Format BC, tanggal dan kelas wajib diisi' using errcode='22023'; end if;
 if exists(select 1 from unnest(p_class_ids) as u(id) where not exists(select 1 from public.classes c where c.id=u.id)) then raise exception 'Kelas tidak ditemukan, muat ulang daftar'; end if;
 if p_id is null then
  insert into public.schedule_broadcasts(body,expires_on,enabled,created_by,updated_by) values(p_body,p_expires_on,p_enabled,actor,actor) returning id into bid;
 else
  select b.updated_at into previous_stamp from public.schedule_broadcasts b where b.id=p_id for update;
  if not found then raise exception 'BC tidak ditemukan'; end if;
  if previous_stamp is distinct from p_expected_updated_at then raise exception 'BC telah berubah. Muat ulang sebelum mengedit.'; end if;
  select to_jsonb(b)||jsonb_build_object('class_ids',(select jsonb_agg(x.class_id order by x.class_id) from public.schedule_broadcast_classes x where x.broadcast_id=b.id)) into old_row from public.schedule_broadcasts b where b.id=p_id;
  update public.schedule_broadcasts set body=p_body,expires_on=p_expires_on,enabled=p_enabled,updated_by=actor,updated_at=clock_timestamp() where id=p_id returning id into bid;
  delete from public.schedule_broadcast_classes where broadcast_id=bid;
 end if;
 insert into public.schedule_broadcast_classes(broadcast_id,class_id) select bid,u.id from (select distinct unnest(p_class_ids) as id) u;
 select to_jsonb(b)||jsonb_build_object('class_ids',(select jsonb_agg(x.class_id order by x.class_id) from public.schedule_broadcast_classes x where x.broadcast_id=b.id)) into new_row from public.schedule_broadcasts b where b.id=bid;
 insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,before_data,after_data) values(actor,case when p_id is null then 'BROADCAST_CREATE' else 'BROADCAST_UPDATE' end,'SCHEDULE_BROADCAST',bid::text,old_row,new_row);
 return bid;
end $$;
revoke all on function public.ejadwal_parent_broadcasts_v1(text) from public,anon,authenticated;
revoke all on function public.ejadwal_manage_broadcasts_v1() from public,anon,authenticated;
revoke all on function public.ejadwal_save_broadcast_v1(uuid,text,date,uuid[],boolean,timestamptz) from public,anon,authenticated;
grant execute on function public.ejadwal_parent_broadcasts_v1(text) to anon,authenticated;
grant execute on function public.ejadwal_manage_broadcasts_v1(),public.ejadwal_save_broadcast_v1(uuid,text,date,uuid[],boolean,timestamptz) to authenticated;
commit;
