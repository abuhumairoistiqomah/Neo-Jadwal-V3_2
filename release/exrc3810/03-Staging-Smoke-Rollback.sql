-- STAGING ONLY. Synthetic BCs, existing class IDs, no schedule mutation. Always rollback.
begin;
do $$
declare actor uuid; c1 uuid; c2 uuid; n1 text; n2 text; d date:=(now() at time zone 'Asia/Jakarta')::date; bid uuid; second_id uuid; stamp timestamptz; rejected boolean; payload text:='TRACE BC '||gen_random_uuid()::text;
begin
 select user_id into actor from public.user_roles where role in ('ADMIN','WAKASEK') order by role,user_id limit 1;
 select c.id,c.display_name into c1,n1 from public.classes c where c.is_active and c.active_until is null and (select count(*) from public.classes z where z.is_active and z.display_name=c.display_name)=1 order by c.id limit 1;
 select c.id,c.display_name into c2,n2 from public.classes c where c.is_active and c.active_until is null and c.id<>c1 and (select count(*) from public.classes z where z.is_active and z.display_name=c.display_name)=1 order by c.id limit 1;
 if actor is null or c1 is null or c2 is null then raise exception 'Staging needs staff and two distinct active regular classes'; end if;
 perform set_config('request.jwt.claim.sub',actor::text,true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated')::text,true);
 bid:=public.ejadwal_save_broadcast_v1(null,payload,d,array[c1],true,null);
 second_id:=public.ejadwal_save_broadcast_v1(null,payload||' duplicate',d,array[c1,c2],true,null);
 if not exists(select 1 from jsonb_array_elements(public.ejadwal_parent_broadcasts_v1(n1)) a where a->>'id'=bid::text) then raise exception 'Target class BC missing'; end if;
 if exists(select 1 from jsonb_array_elements(public.ejadwal_parent_broadcasts_v1(n2)) a where a->>'id'=bid::text) then raise exception 'BC leaked to another class'; end if;
 if (select count(*) from jsonb_array_elements(public.ejadwal_parent_broadcasts_v1(n1)) a where a->>'id' in (bid::text,second_id::text))<>2 then raise exception 'Multiple active BC missing'; end if;
 select updated_at into stamp from public.schedule_broadcasts where id=bid;
 perform public.ejadwal_save_broadcast_v1(bid,payload,d-1,array[c1],true,stamp);
 if exists(select 1 from jsonb_array_elements(public.ejadwal_parent_broadcasts_v1(n1)) a where a->>'id'=bid::text) then raise exception 'Expired BC visible'; end if;
 rejected:=false;
 begin perform public.ejadwal_save_broadcast_v1(bid,payload,d,array[c1],true,stamp); exception when others then if sqlerrm not like 'BC telah berubah%' then raise; end if; rejected:=true; end;
 if not rejected then raise exception 'Stale edit accepted'; end if;
 select updated_at into stamp from public.schedule_broadcasts where id=bid;
 perform public.ejadwal_save_broadcast_v1(bid,payload,d,array[c1],false,stamp);
 if exists(select 1 from jsonb_array_elements(public.ejadwal_parent_broadcasts_v1(n1)) a where a->>'id'=bid::text) then raise exception 'Disabled BC visible'; end if;
 if not exists(select 1 from public.audit_logs where entity_type='SCHEDULE_BROADCAST' and entity_id=bid::text and action='BROADCAST_UPDATE') then raise exception 'Missing audit'; end if;
 -- Emulate a guest/nonstaff claim. Public read still works, management must reject.
 perform set_config('request.jwt.claim.sub','',true);
 perform set_config('request.jwt.claims','{"role":"anon"}',true);
 if not exists(select 1 from jsonb_array_elements(public.ejadwal_parent_broadcasts_v1(n2)) a where a->>'id'=second_id::text) then raise exception 'Public reader failed'; end if;
 rejected:=false;
 begin perform public.ejadwal_manage_broadcasts_v1(); exception when insufficient_privilege then rejected:=true; end;
 if not rejected then raise exception 'Unauthorized management allowed'; end if;
 rejected:=false;
 begin perform public.ejadwal_save_broadcast_v1(null,payload,d,array[c1],true,null); exception when insufficient_privilege then rejected:=true; end;
 if not rejected then raise exception 'Unauthorized write allowed'; end if;
 raise notice 'EX-RC.3.8.10 smoke PASS; rollback follows';
end $$;
rollback;
