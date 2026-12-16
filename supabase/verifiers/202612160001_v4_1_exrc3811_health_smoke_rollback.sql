-- STAGING ONLY. Synthetic validation and role checks; no real teacher data.
BEGIN;
DO $$ DECLARE a jsonb := '{"q1": ["Demam"], "q2": "Hari ini", "q3": "Ringan", "q4": "Tidak", "q5": "Tidak", "q6": "Tidak", "q7": "Belum", "q8": ["Beristirahat"], "q9": "Mulai membaik", "q10": ["Beristirahat di rumah"], "q11": "Hari ini, setelah JP izin selesai", "q13": "Jakarta Pusat", "q14": ["Jalan kaki"], "q15": "Sendiri", "q16": "Kurang dari 15 menit", "q17": "Ya, tersedia"}'::jsonb;
BEGIN
 IF NOT public.ejadwal_health_answers_valid(a,true) THEN RAISE EXCEPTION 'valid fixture rejected'; END IF;
 IF public.ejadwal_health_answers_valid(a-'q1',true) THEN RAISE EXCEPTION 'missing q1 accepted'; END IF;
 IF NOT public.ejadwal_health_answers_valid('{}',false) THEN RAISE EXCEPTION 'partial draft rejected'; END IF;
 IF public.ejadwal_health_answers_valid(a||'{"q3":"invalid"}',true) THEN RAISE EXCEPTION 'invalid severity accepted'; END IF;
END $$;
SET LOCAL ROLE anon;
DO $$ BEGIN
 BEGIN
  PERFORM public.ejadwal_submit_health_leave_v1('SYNTHETIC TEST',current_date,'FULL_DAY','Sakit','test','[]','[]','[]','PERSONAL','SICK','{}',true,true,NULL,true);
  RAISE EXCEPTION 'anonymous bypass accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
  PERFORM public.ejadwal_health_detail_v1(NULL,NULL,NULL);
  RAISE EXCEPTION 'anonymous detail accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
SET LOCAL ROLE authenticated;
DO $$ BEGIN
 BEGIN
  PERFORM public.ejadwal_health_list_v1('',NULL,NULL,NULL,0);
  RAISE EXCEPTION 'unauthorized list accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
ROLLBACK;
