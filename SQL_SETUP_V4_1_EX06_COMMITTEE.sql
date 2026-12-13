-- OPTIONAL: provision a dedicated Auth user in Supabase Dashboard first (Authentication > Users).
-- Replace the UUID below with that user's real Auth UID. Do not assign ADMIN or WAKASEK.
-- Run as project administrator in SQL Editor, never in browser client.
begin;
do $$
declare target uuid := '00000000-0000-0000-0000-000000000000';
begin
 if target='00000000-0000-0000-0000-000000000000'::uuid or not exists(select 1 from auth.users where id=target) then raise exception 'Set actual Auth user UUID first'; end if;
 if exists(select 1 from public.user_roles where user_id=target and role<>'EXAM_COMMITTEE') then raise exception 'Use a dedicated account without other roles'; end if;
 insert into public.user_profiles(user_id,display_name) values(target,'Panitia Ujian') on conflict(user_id) do nothing;
 insert into public.user_roles(user_id,role) values(target,'EXAM_COMMITTEE') on conflict do nothing;
end $$;
commit;
-- To revoke later, delete only the EXAM_COMMITTEE row for the actual UID, then sign out the user.
