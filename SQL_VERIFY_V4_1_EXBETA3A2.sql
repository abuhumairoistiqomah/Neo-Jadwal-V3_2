-- Read-only verification of additive metadata and prior SQL hotfix.
-- Run as postgres after migration; no schedule mutation.
DO $$
DECLARE
  ev uuid;
  payload jsonb;
  expected jsonb;
BEGIN
  IF position('scheduled_dates' in pg_get_functiondef('public.ejadwal_public_exam_directory_v1(uuid)'::regprocedure))=0 THEN
    RAISE EXCEPTION 'Missing scheduled_dates projection';
  END IF;
  IF position('$3' in pg_get_functiondef('public.ejadwal_exam_room_group_v1(uuid,date,text,text)'::regprocedure))=0 THEN
    RAISE EXCEPTION 'Missing room group positional parameter hotfix';
  END IF;
  IF NOT has_function_privilege('anon','public.ejadwal_public_exam_directory_v1(uuid)','EXECUTE') OR
     NOT has_function_privilege('authenticated','public.ejadwal_public_exam_directory_v1(uuid)','EXECUTE') THEN
    RAISE EXCEPTION 'Existing public directory read grant missing';
  END IF;
  FOR ev IN SELECT id FROM public.ejadwal_exam_events WHERE deleted_at IS NULL AND status IN ('PUBLISHED','FINALIZED') LOOP
    payload := public.ejadwal_public_exam_directory_v1(ev);
    SELECT coalesce(jsonb_agg(d.exam_date ORDER BY d.exam_date),'[]'::jsonb) INTO expected
    FROM (SELECT exam_date FROM public.ejadwal_exam_slots WHERE event_id=ev AND deleted_at IS NULL
          UNION SELECT exam_date FROM public.ejadwal_exam_controlling WHERE event_id=ev AND deleted_at IS NULL) d;
    IF payload->'scheduled_dates' IS DISTINCT FROM expected THEN RAISE EXCEPTION 'Unexpected scheduled dates: %',ev; END IF;
    IF EXISTS (SELECT 1 FROM jsonb_array_elements(payload->'teachers') AS t(x) WHERE jsonb_typeof(t.x->'gender') IS DISTINCT FROM 'string') THEN
      RAISE EXCEPTION 'Missing teacher gender metadata: %',ev;
    END IF;
  END LOOP;
END $$;
SELECT 'PASS: EX-BETA.3A.2 directory metadata and hotfix' AS result;
