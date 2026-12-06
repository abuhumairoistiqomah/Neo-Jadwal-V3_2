-- Optional functional smoke test. STAGING only. Always execute the entire script together.
-- Uses existing active master IDs, creates only a temporary exam event, and rolls back.
begin;
do $$
declare
  actor uuid; teacher uuid; c1 uuid; c2 uuid; event_id uuid; rev timestamptz; old_rev timestamptz;
  payload jsonb; bad jsonb; summary jsonb;
begin
  select user_id into actor from public.user_roles where role in ('ADMIN','WAKASEK') limit 1;
  select id into teacher from public.teachers where is_active order by id limit 1;
  select id into c1 from public.classes where is_active order by id limit 1;
  select id into c2 from public.classes where is_active and id<>c1 order by id limit 1;
  if actor is null or teacher is null or c1 is null or c2 is null then raise exception 'Smoke requires one staff account, one active teacher and two active classes'; end if;
  perform set_config('request.jwt.claim.sub',actor::text,true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',actor::text,'role','authenticated')::text,true);
  if auth.uid() is distinct from actor then raise exception 'Cannot simulate authenticated user in this SQL environment'; end if;
  event_id:=public.ejadwal_save_exam_draft_v1(null,'EX01B rollback-only smoke',date '2099-12-01',date '2099-12-02',null);
  select updated_at into rev from public.ejadwal_exam_events where id=event_id;
  old_rev:=rev;
  payload:=jsonb_build_object(
    'sessions',jsonb_build_array(jsonb_build_object('exam_date','2099-12-01','session_code','S1','start_time','08:00','end_time','10:00')),
    'rooms',jsonb_build_array(jsonb_build_object('room_code','ROOM 1'),jsonb_build_object('room_code','ROOM 2')),
    'room_classes',jsonb_build_array(jsonb_build_object('room_code','ROOM 1','class_id',c1),jsonb_build_object('room_code','ROOM 1','class_id',c2),jsonb_build_object('room_code','ROOM 2','class_id',c1)),
    'slots',jsonb_build_array(jsonb_build_object('exam_date','2099-12-01','session_code','S1','room_code','ROOM 1','teacher_id',teacher),jsonb_build_object('exam_date','2099-12-01','session_code','S1','room_code','ROOM 2','teacher_id',null)),
    'subjects',jsonb_build_array(jsonb_build_object('exam_date','2099-12-01','session_code','S1','room_code','ROOM 1','class_id',c1,'subject','MATH'),jsonb_build_object('exam_date','2099-12-01','session_code','S1','room_code','ROOM 1','class_id',c2,'subject','ARABIC'),jsonb_build_object('exam_date','2099-12-01','session_code','S1','room_code','ROOM 2','class_id',c1,'subject','MATH')));
  rev:=public.ejadwal_replace_exam_draft_data_v1(event_id,rev,payload);
  summary:=public.ejadwal_exam_draft_summary_v1(event_id);
  if (summary->>'exam_slots')::int<>2 or (summary->>'assigned')::int<>1 or (summary->>'waiting')::int<>1 or (summary->>'subjects')::int<>3 then raise exception 'Unexpected summary: %',summary; end if;
  -- Stale draft version rejected.
  begin
    perform public.ejadwal_replace_exam_draft_data_v1(event_id,old_rev,payload);
    raise exception 'FAIL: stale version accepted';
  exception when serialization_failure then null; end;
  -- Duplicate teacher across rooms rejected; earlier data survives.
  bad:=jsonb_set(payload,'{slots,1,teacher_id}',to_jsonb(teacher));
  begin
    perform public.ejadwal_replace_exam_draft_data_v1(event_id,rev,bad);
    raise exception 'FAIL: duplicate teacher accepted';
  exception when unique_violation then null; end;
  if public.ejadwal_exam_draft_summary_v1(event_id) is distinct from summary then raise exception 'FAIL: failed replacement changed draft'; end if;
  -- Date range shrink rejected by trigger.
  begin
    perform public.ejadwal_save_exam_draft_v1(event_id,'EX01B rollback-only smoke',date '2099-12-02',date '2099-12-02',rev);
    raise exception 'FAIL: existing session excluded';
  exception when invalid_parameter_value then null; end;
  -- Unauthenticated invocation rejected (even if editor runs as privileged DB role).
  perform set_config('request.jwt.claim.sub','',true);
  perform set_config('request.jwt.claims','{}',true);
  begin
    perform public.ejadwal_exam_draft_summary_v1(event_id);
    raise exception 'FAIL: unauthenticated read accepted';
  exception when insufficient_privilege then null; end;
end $$;
select 'PASS: atomic replacement, summary, stale version, duplicate teacher, date guard and unauthenticated access; rollback follows' as status;
rollback;
