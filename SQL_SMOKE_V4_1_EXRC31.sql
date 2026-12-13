-- STAGING ONLY: synthetic audit records on an existing published/finalized event; rollback.
-- Requires a staff user, one published/finalized event and two teachers. No schedule rows are changed.
BEGIN;
DO $$
DECLARE actor_id uuid; ev uuid; dt date; t1 uuid; t2 uuid; n1 text; n2 text; s1 jsonb; s2 jsonb; a1 bigint; a2 bigint; a3 bigint; a4 bigint; a5 bigint; a6 bigint; result jsonb; baseline jsonb;
BEGIN
 SELECT user_id INTO actor_id FROM public.user_roles WHERE role IN ('ADMIN','WAKASEK') ORDER BY user_id LIMIT 1;
 SELECT id,date_start INTO ev,dt FROM public.ejadwal_exam_events WHERE deleted_at IS NULL AND status IN ('PUBLISHED','FINALIZED') ORDER BY date_start LIMIT 1;
 SELECT id,full_name INTO t1,n1 FROM public.teachers ORDER BY id LIMIT 1;
 SELECT id,full_name INTO t2,n2 FROM public.teachers WHERE id<>t1 ORDER BY id LIMIT 1;
 IF actor_id IS NULL OR ev IS NULL OR t2 IS NULL THEN RAISE EXCEPTION 'Staging staff, published/finalized event and two teachers required'; END IF;
 PERFORM set_config('request.jwt.claim.sub',actor_id::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',actor_id::text,'role','authenticated')::text,true);
 baseline:=public.ejadwal_exam_log_day_v1(ev,dt);
 s1:=jsonb_build_object('event_id',ev,'exam_date',dt,'session_code','S1','room_code','RC31 TEST ROOM 1','supervisor_no',1,'teacher_id',t1,'deleted_at',null);
 s2:=s1||jsonb_build_object('room_code','RC31 TEST ROOM 2','supervisor_no',2,'teacher_id',t2);
 INSERT INTO public.ejadwal_exam_maintenance_audit(event_id,action,actor,before_data,after_data) VALUES(ev,'SLOT_SAVE',actor_id,jsonb_build_object('slot',s1),jsonb_build_object('slot',s1||jsonb_build_object('teacher_id',t2))) RETURNING id INTO a1;
 INSERT INTO public.ejadwal_exam_maintenance_audit(event_id,action,actor,before_data,after_data) VALUES(ev,'SLOT_SWAP',actor_id,jsonb_build_object('target',s1,'source',s2),jsonb_build_object('target',s1||jsonb_build_object('teacher_id',t2),'source',s2||jsonb_build_object('teacher_id',t1))) RETURNING id INTO a2;
 INSERT INTO public.ejadwal_exam_maintenance_audit(event_id,action,actor,before_data,after_data) VALUES(ev,'SLOT_SAVE',actor_id,jsonb_build_object('slot',s1),jsonb_build_object('slot',s1)) RETURNING id INTO a3;
 INSERT INTO public.ejadwal_exam_maintenance_audit(event_id,action,actor,before_data,after_data) VALUES(ev,'SLOT_SAVE',actor_id,jsonb_build_object('slot',null),jsonb_build_object('slot',s1)) RETURNING id INTO a4;
 INSERT INTO public.ejadwal_exam_maintenance_audit(event_id,action,actor,before_data,after_data) VALUES(ev,'SLOT_DELETE',actor_id,jsonb_build_object('slot',s1),jsonb_build_object('slot',s1||jsonb_build_object('deleted_at',clock_timestamp()))) RETURNING id INTO a5;
 INSERT INTO public.ejadwal_exam_maintenance_audit(event_id,action,actor,before_data,after_data) VALUES(ev,'SLOT_SAVE',actor_id,jsonb_build_object('slot',s1),jsonb_build_object('slot',s1||jsonb_build_object('teacher_id',t2,'exam_date',dt+1))) RETURNING id INTO a6;
 result:=public.ejadwal_exam_log_day_v1(ev,dt);
 IF result->'badal' IS DISTINCT FROM baseline->'badal' OR result->'leaves' IS DISTINCT FROM baseline->'leaves' THEN RAISE EXCEPTION 'Badal or leave projection changed'; END IF;
 IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(result->'schedule_changes') x WHERE x->>'id'=a1::text||':slot' AND x->>'original'=n1 AND x->>'replacement'=n2) THEN RAISE EXCEPTION 'Replacement missing'; END IF;
 IF (SELECT count(*) FROM jsonb_array_elements(result->'schedule_changes') x WHERE x->>'id' IN (a2::text||':source',a2::text||':target'))<>2 THEN RAISE EXCEPTION 'Swap entries missing'; END IF;
 IF EXISTS(SELECT 1 FROM jsonb_array_elements(result->'schedule_changes') x WHERE x->>'id' IN (a3::text||':slot',a6::text||':slot')) THEN RAISE EXCEPTION 'No-op or unrelated date leaked'; END IF;
 IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(result->'schedule_changes') x WHERE x->>'id'=a4::text||':slot' AND x->>'original' IS NULL AND x->>'replacement'=n1) THEN RAISE EXCEPTION 'New assignment missing'; END IF;
 IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(result->'schedule_changes') x WHERE x->>'id'=a5::text||':slot' AND x->>'original'=n1 AND x->>'replacement' IS NULL) THEN RAISE EXCEPTION 'Archived assignment missing'; END IF;
END $$;
SELECT 'PASS — audit projection, swap, no-op, date isolation, add/remove and unchanged Badal/leave' result;
ROLLBACK;
