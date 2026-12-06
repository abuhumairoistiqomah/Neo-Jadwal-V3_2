-- STAGING ONLY, postgres, no durable writes. No staff impersonation.
BEGIN;
DO $$
DECLARE ev uuid:=gen_random_uuid(); actor uuid:=gen_random_uuid(); dt date:='2099-12-07'; tid uuid; a jsonb; b jsonb; lid uuid; blocked boolean:=false;
BEGIN
 SELECT id INTO tid FROM public.teachers WHERE is_active ORDER BY id LIMIT 1;
 IF tid IS NULL THEN RAISE EXCEPTION 'Fixture needs an active teacher'; END IF;
 INSERT INTO public.ejadwal_exam_events(id,title,date_start,date_end,status,created_by,updated_by) VALUES(ev,'ROLLBACK ONLY unified leave smoke',dt,dt+1,'PUBLISHED',actor,actor);
 INSERT INTO public.ejadwal_exam_sessions(event_id,exam_date,session_code,start_time,end_time) VALUES(ev,dt,'S1','08:00','10:00'),(ev,dt,'S2','10:30','11:50'),(ev,dt+1,'S1','08:00','10:00');
 a:=public.ejadwal_exam_public_leave_status_v1(ev,tid,dt);
 IF a->>'status'<>'NEW' OR (a->>'previousRejected')::boolean THEN RAISE EXCEPTION 'Unexpected initial status %',a; END IF;
 a:=public.ejadwal_submit_exam_leave_wa_v1(ev,tid,dt,array['S1'],'PERSONAL','Fixture confidential reason');
 IF a->>'status'<>'PENDING' OR (a->>'reused')::boolean IS DISTINCT FROM false THEN RAISE EXCEPTION 'New request mismatch %',a; END IF;
 SELECT id INTO lid FROM public.ejadwal_exam_leave_requests WHERE event_id=ev AND status='PENDING';
 b:=public.ejadwal_submit_exam_leave_wa_v1(ev,tid,dt+1,array['S1'],'SCHOOL_DUTY','Changed draft');
 IF b->>'status'<>'PENDING' OR (b->>'reused')::boolean IS DISTINCT FROM true OR b->>'date'<>dt::text OR (SELECT count(*) FROM public.ejadwal_exam_leave_requests WHERE event_id=ev)<>1 THEN RAISE EXCEPTION 'Duplicate created or wrong receipt %',b; END IF;
 IF (SELECT reason FROM public.ejadwal_exam_leave_requests WHERE id=lid)<>'Fixture confidential reason' THEN RAISE EXCEPTION 'Duplicate mutated original'; END IF;
 BEGIN
  INSERT INTO public.ejadwal_exam_leave_requests(event_id,teacher_id,exam_date,session_codes,category,reason) VALUES(ev,tid,dt,array['S2'],'PERSONAL','Guard test');
 EXCEPTION WHEN unique_violation THEN blocked:=true;
 END;
 IF NOT blocked THEN RAISE EXCEPTION 'Pending guard failed'; END IF;
 -- Fixture simulates management decisions; actual management RPC/browser tested separately.
 UPDATE public.ejadwal_exam_leave_requests SET status='REJECTED',decided_at=clock_timestamp(),decision_note='Confidential' WHERE id=lid;
 a:=public.ejadwal_exam_public_leave_status_v1(ev,tid,dt);
 IF a->>'status'<>'REJECTED' OR (a->>'previousRejected')::boolean IS DISTINCT FROM true OR a ? 'reason' OR a ? 'decision_note' OR a ? 'id' THEN RAISE EXCEPTION 'Rejected/public privacy mismatch %',a; END IF;
 a:=public.ejadwal_submit_exam_leave_wa_v1(ev,tid,dt,array['S2'],'PERSONAL','Retry');
 IF a->>'status'<>'PENDING' OR (a->>'previousRejected')::boolean IS DISTINCT FROM true OR (SELECT count(*) FROM public.ejadwal_exam_leave_requests WHERE event_id=ev)<>2 THEN RAISE EXCEPTION 'Retry mismatch %',a; END IF;
 UPDATE public.ejadwal_exam_leave_requests SET status='APPROVED',decided_at=clock_timestamp() WHERE event_id=ev AND status='PENDING';
 a:=public.ejadwal_exam_public_leave_status_v1(ev,tid,dt);
 IF a->>'status'<>'APPROVED' OR (a->>'previousRejected')::boolean IS DISTINCT FROM false THEN RAISE EXCEPTION 'Approval mismatch %',a; END IF;
 a:=public.ejadwal_submit_exam_leave_wa_v1(ev,tid,dt,array['S1'],'PERSONAL','Repeat approved date');
 IF a->>'status'<>'APPROVED' OR (a->>'reused')::boolean IS DISTINCT FROM true OR (SELECT count(*) FROM public.ejadwal_exam_leave_requests WHERE event_id=ev)<>2 THEN RAISE EXCEPTION 'Approved repeat mismatch %',a; END IF;
 -- Simulate a previous-day rejection without removing history.
 UPDATE public.ejadwal_exam_leave_requests SET decided_at=(date_trunc('day',now() at time zone 'Asia/Jakarta') at time zone 'Asia/Jakarta')-interval '2 seconds' WHERE event_id=ev AND status='APPROVED';
 UPDATE public.ejadwal_exam_leave_requests SET decided_at=(date_trunc('day',now() at time zone 'Asia/Jakarta') at time zone 'Asia/Jakarta')-interval '1 second' WHERE id=lid;
 a:=public.ejadwal_exam_public_leave_status_v1(ev,tid,dt+1);
 IF a->>'status'<>'NEW' OR (a->>'previousRejected')::boolean IS DISTINCT FROM false THEN RAISE EXCEPTION 'WIB rollover mismatch %',a; END IF;
END $$;
SELECT 'PASS — public receipt, duplicate guard, rejected retry, privacy and approval' AS result;
ROLLBACK;
