-- Room reservations: a teacher asks without login, ADMIN/WAKASEK accepts or rejects.
-- Extends room_event_reservations. Existing rows and existing functions are not changed:
-- they only read status 'ACTIVE', so a waiting request never counts as an official event.
-- Teacher requests are stored by JP (period_start..period_end). start_time/end_time keep the
-- real school hours of those JPs, so the existing event/lesson clash checks see them too.
BEGIN;

ALTER TABLE public.room_event_reservations
  ADD COLUMN IF NOT EXISTS period_start smallint,
  ADD COLUMN IF NOT EXISTS period_end smallint,
  ADD COLUMN IF NOT EXISTS teacher_id uuid REFERENCES public.teachers(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS class_label text;
ALTER TABLE public.room_event_reservations DROP CONSTRAINT IF EXISTS room_event_reservations_status_check;
ALTER TABLE public.room_event_reservations ADD CONSTRAINT room_event_reservations_status_check
  CHECK (status IN ('ACTIVE','CANCELLED','PENDING','REJECTED'));
ALTER TABLE public.room_event_reservations DROP CONSTRAINT IF EXISTS room_event_period_ck;
ALTER TABLE public.room_event_reservations ADD CONSTRAINT room_event_period_ck
  CHECK ((period_start IS NULL AND period_end IS NULL AND status IN ('ACTIVE','CANCELLED'))
    OR (period_start IS NOT NULL AND period_end IS NOT NULL
        AND period_start BETWEEN 0 AND 6 AND period_end BETWEEN period_start AND 6));
CREATE INDEX IF NOT EXISTS room_event_reservations_requests_idx
  ON public.room_event_reservations(event_date) WHERE period_start IS NOT NULL AND status IN ('PENDING','ACTIVE');

-- Hours of one JP on one date: the hours most classes have that weekday, else the old defaults.
CREATE OR REPLACE FUNCTION public.ejadwal_jp_hours_v1(p_date date, p_period smallint, OUT starts time, OUT ends time)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public,pg_temp AS $$
  SELECT coalesce(h.s, public.ejadwal_period_start_rc17(p_period::int)),
         coalesce(h.e, public.ejadwal_period_end_rc17(p_period::int))
  FROM (SELECT 1) one LEFT JOIN LATERAL (
    SELECT sm.start_time AS s, sm.end_time AS e
    FROM public.schedule_master sm
    WHERE sm.is_active AND sm.deleted_at IS NULL AND sm.period=p_period
      AND sm.day_of_week=extract(isodow FROM p_date)::smallint AND sm.start_time < sm.end_time
    GROUP BY sm.start_time, sm.end_time
    ORDER BY count(*) DESC, sm.start_time, sm.end_time LIMIT 1
  ) h ON true;
$$;

-- A request nobody answered stops holding the room once its last JP is over.
CREATE OR REPLACE FUNCTION public.ejadwal_room_request_holds_v1(p_status text, p_date date, p_end time)
RETURNS boolean LANGUAGE sql STABLE SET search_path=public,pg_temp AS $$
  SELECT p_status='ACTIVE' OR (p_status='PENDING' AND p_date + p_end > (now() AT TIME ZONE 'Asia/Jakarta'));
$$;

-- What already uses this room in these JPs? NULL = free. Same rules as the room table on screen:
-- a dated change replaces the weekly lesson, and a calendar holiday/activity frees the room.
CREATE OR REPLACE FUNCTION public.ejadwal_room_jp_user_v1(
  p_room_id text, p_date date, p_from smallint, p_to smallint, p_exclude uuid DEFAULT NULL
) RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public,pg_temp AS $$
  WITH jp AS (
    SELECT g::smallint AS period, h.starts, h.ends
    FROM generate_series(p_from::int, p_to::int) g, LATERAL public.ejadwal_jp_hours_v1(p_date, g::smallint) h
  ), dated AS (
    SELECT DISTINCT ON (si.class_id, si.period) si.*
    FROM public.schedule_incidentals si
    WHERE si.schedule_date=p_date AND si.period BETWEEN p_from AND p_to AND si.deleted_at IS NULL
    ORDER BY si.class_id, si.period, si.updated_at DESC, si.id DESC
  ), lessons AS (
    SELECT sm.class_id, sm.period, coalesce(d.override_subject, sm.subject) AS subject, d.id AS dated_id,
      CASE WHEN d.override_room_cleared THEN NULL ELSE coalesce(d.override_room_id, sm.room_id) END AS room_id
    FROM public.schedule_master sm LEFT JOIN dated d ON d.class_id=sm.class_id AND d.period=sm.period
    WHERE sm.is_active AND sm.deleted_at IS NULL AND sm.period BETWEEN p_from AND p_to
      AND sm.day_of_week=extract(isodow FROM p_date)::smallint
    UNION ALL
    SELECT d.class_id, d.period, coalesce(d.override_subject,'Kegiatan'), d.id, d.override_room_id
    FROM dated d WHERE NOT EXISTS (SELECT 1 FROM public.schedule_master sm
      WHERE sm.class_id=d.class_id AND sm.period=d.period AND sm.is_active AND sm.deleted_at IS NULL
        AND sm.day_of_week=extract(isodow FROM p_date)::smallint)
  )
  SELECT q.label FROM (
    SELECT 1 AS rank, concat(CASE WHEN r.status='PENDING' THEN 'Menunggu persetujuan: ' END, r.title) AS label
    FROM public.room_event_reservations r
    WHERE r.room_id=p_room_id AND r.event_date=p_date AND r.id IS DISTINCT FROM p_exclude
      AND public.ejadwal_room_request_holds_v1(r.status, r.event_date, r.end_time)
      AND CASE WHEN r.period_start IS NOT NULL THEN r.period_start<=p_to AND r.period_end>=p_from
        ELSE EXISTS (SELECT 1 FROM jp WHERE r.start_time<jp.ends AND r.end_time>jp.starts) END
    UNION ALL
    SELECT 2, concat(c.code,' JP ',l.period,' ',l.subject)
    FROM lessons l JOIN public.classes c ON c.id=l.class_id
    WHERE l.room_id=p_room_id AND NOT EXISTS (
      SELECT 1 FROM public.academic_events ae
      WHERE ae.status='ACTIVE' AND p_date BETWEEN ae.date_start AND ae.date_end
        AND (ae.scope='ALL' OR ae.class_id=l.class_id)
        AND (ae.period_start IS NULL OR l.period BETWEEN ae.period_start AND ae.period_end)
        AND (l.dated_id IS NULL
          OR concat_ws(' ',ae.event_name,ae.event_type) ~* 'libur|holiday|cuti bersama'
          OR (ae.event_name='JP kosong — Impor Jadwal' AND ae.event_type='Perubahan Jadwal' AND ae.scope='CLASS')
          OR NOT EXISTS (SELECT 1 FROM public.schedule_incidental_teacher_overrides o
            WHERE o.incidental_id=l.dated_id AND o.action='SET'
              AND (o.teacher_id IS NOT NULL OR nullif(btrim(o.teacher_name_snapshot),'') IS NOT NULL))))
    UNION ALL
    SELECT 3, coalesce(ru.reason,'Ruangan tidak tersedia')
    FROM public.room_unavailability ru
    WHERE ru.room_id=p_room_id AND p_date BETWEEN ru.date_start AND ru.date_end
      AND ru.status='ACTIVE' AND ru.deleted_at IS NULL
      AND (ru.period_start IS NULL OR (ru.period_start<=p_to AND ru.period_end>=p_from))
  ) q ORDER BY q.rank, q.label LIMIT 1;
$$;

-- Teacher request, no login. It only creates a waiting row; nothing becomes official here.
CREATE OR REPLACE FUNCTION public.ejadwal_request_room_v1(
  p_room_id text, p_date date, p_from smallint, p_to smallint,
  p_teacher_name text, p_title text, p_class_label text DEFAULT NULL, p_note text DEFAULT NULL
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE
  v_now timestamp := now() AT TIME ZONE 'Asia/Jakarta';
  v_teacher public.teachers%ROWTYPE; v_start time; v_end time; v_user text; v_id uuid;
BEGIN
  IF p_room_id IS NULL OR NOT EXISTS (SELECT 1 FROM public.rooms WHERE id=p_room_id AND status='ACTIVE') THEN
    RAISE EXCEPTION 'ROOM_NOT_FOUND'; END IF;
  IF p_date IS NULL OR p_from IS NULL OR p_to IS NULL OR p_from NOT BETWEEN 0 AND 6 OR p_to NOT BETWEEN p_from AND 6
    OR extract(isodow FROM p_date)>5 THEN RAISE EXCEPTION 'SLOT_INVALID'; END IF;
  IF p_date > v_now::date + 30 THEN RAISE EXCEPTION 'TOO_FAR'; END IF;
  IF length(btrim(coalesce(p_title,''))) NOT BETWEEN 3 AND 120 OR length(coalesce(p_class_label,''))>60
    OR length(coalesce(p_note,''))>300 THEN RAISE EXCEPTION 'DETAILS_INVALID'; END IF;
  SELECT * INTO v_teacher FROM public.teachers
    WHERE is_active AND lower(btrim(full_name))=lower(btrim(coalesce(p_teacher_name,''))) ORDER BY id LIMIT 1;
  IF v_teacher.id IS NULL THEN RAISE EXCEPTION 'TEACHER_NOT_FOUND'; END IF;
  SELECT starts INTO v_start FROM public.ejadwal_jp_hours_v1(p_date, p_from);
  SELECT ends INTO v_end FROM public.ejadwal_jp_hours_v1(p_date, p_to);
  IF p_date + v_end <= v_now THEN RAISE EXCEPTION 'SLOT_PASSED'; END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('room-request|'||v_teacher.id::text,31701));
  IF (SELECT count(*) FROM public.room_event_reservations r WHERE r.teacher_id=v_teacher.id AND r.status='PENDING'
      AND public.ejadwal_room_request_holds_v1(r.status, r.event_date, r.end_time)) >= 5 THEN
    RAISE EXCEPTION 'TOO_MANY_WAITING'; END IF;
  -- Same lock as the existing event writer: two people can never take one room together.
  PERFORM pg_advisory_xact_lock(hashtextextended(p_room_id||'|'||p_date::text,31700));
  v_user := public.ejadwal_room_jp_user_v1(p_room_id, p_date, p_from, p_to);
  IF v_user IS NOT NULL THEN RAISE EXCEPTION 'ROOM_TAKEN: %', v_user; END IF;

  INSERT INTO public.room_event_reservations(room_id,event_date,start_time,end_time,title,organizer,description,status,
    period_start,period_end,teacher_id,class_label)
  VALUES (p_room_id,p_date,v_start,v_end,btrim(p_title),v_teacher.full_name,nullif(btrim(coalesce(p_note,'')),''),'PENDING',
    p_from,p_to,v_teacher.id,nullif(btrim(coalesce(p_class_label,'')),'')) RETURNING id INTO v_id;
  INSERT INTO public.audit_logs(actor_user_id,action,entity_type,entity_id,before_data,after_data,request_id)
  SELECT auth.uid(),'ROOM_REQUEST_SUBMITTED','room_event_reservation',v_id::text,NULL,to_jsonb(r),gen_random_uuid()
  FROM public.room_event_reservations r WHERE r.id=v_id;
  RETURN v_id;
END; $$;

-- Room table: waiting and accepted teacher requests. Same kind of data the public schedule already shows.
CREATE OR REPLACE FUNCTION public.ejadwal_room_requests_v1(p_from date, p_to date)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=public,pg_temp AS $$
BEGIN
  IF p_from IS NULL OR p_to IS NULL OR p_to<p_from OR p_to-p_from>7 THEN RAISE EXCEPTION 'DATE_RANGE_INVALID'; END IF;
  RETURN (SELECT coalesce(jsonb_agg(jsonb_build_object('id',r.id,'room_id',r.room_id,'event_date',r.event_date,
      'period_start',r.period_start,'period_end',r.period_end,'title',r.title,'organizer',r.organizer,
      'class_label',r.class_label,'description',r.description,'status',r.status) ORDER BY r.event_date,r.period_start,r.id),'[]'::jsonb)
    FROM public.room_event_reservations r
    WHERE r.period_start IS NOT NULL AND r.event_date BETWEEN p_from AND p_to
      AND public.ejadwal_room_request_holds_v1(r.status, r.event_date, r.end_time));
END; $$;

-- Admin list: every waiting request in all rooms, plus what blocks it now (if anything).
CREATE OR REPLACE FUNCTION public.ejadwal_room_requests_waiting_v1()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=public,pg_temp AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT EXISTS (SELECT 1 FROM public.user_roles WHERE user_id=auth.uid() AND role IN ('ADMIN','WAKASEK'))
  THEN RAISE EXCEPTION 'ADMIN_OR_WAKASEK_REQUIRED'; END IF;
  RETURN (SELECT coalesce(jsonb_agg(jsonb_build_object('id',r.id,'room_id',r.room_id,'event_date',r.event_date,
      'period_start',r.period_start,'period_end',r.period_end,'title',r.title,'organizer',r.organizer,
      'class_label',r.class_label,'description',r.description,'status',r.status,
      'blocked_by',public.ejadwal_room_jp_user_v1(r.room_id,r.event_date,r.period_start,r.period_end,r.id))
      ORDER BY r.event_date,r.period_start,r.created_at),'[]'::jsonb)
    FROM public.room_event_reservations r
    WHERE r.status='PENDING' AND public.ejadwal_room_request_holds_v1(r.status, r.event_date, r.end_time));
END; $$;

CREATE OR REPLACE FUNCTION public.ejadwal_decide_room_request_v1(p_id uuid, p_action text)
RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE v_old public.room_event_reservations%ROWTYPE; v_user text; v_status text;
BEGIN
  IF auth.uid() IS NULL OR NOT EXISTS (SELECT 1 FROM public.user_roles WHERE user_id=auth.uid() AND role IN ('ADMIN','WAKASEK'))
  THEN RAISE EXCEPTION 'ADMIN_OR_WAKASEK_REQUIRED'; END IF;
  v_status := CASE p_action WHEN 'ACCEPT' THEN 'ACTIVE' WHEN 'REJECT' THEN 'REJECTED' WHEN 'CANCEL' THEN 'CANCELLED' END;
  IF v_status IS NULL THEN RAISE EXCEPTION 'ACTION_INVALID'; END IF;
  SELECT * INTO v_old FROM public.room_event_reservations WHERE id=p_id AND period_start IS NOT NULL;
  IF v_old.id IS NULL THEN RAISE EXCEPTION 'REQUEST_NOT_FOUND'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(v_old.room_id||'|'||v_old.event_date::text,31700));
  SELECT * INTO v_old FROM public.room_event_reservations WHERE id=p_id FOR UPDATE;
  IF v_old.status IS DISTINCT FROM (CASE WHEN p_action='CANCEL' THEN 'ACTIVE' ELSE 'PENDING' END) THEN
    RAISE EXCEPTION 'ALREADY_DECIDED'; END IF;
  IF p_action='ACCEPT' THEN
    IF NOT public.ejadwal_room_request_holds_v1(v_old.status, v_old.event_date, v_old.end_time) THEN RAISE EXCEPTION 'SLOT_PASSED'; END IF;
    v_user := public.ejadwal_room_jp_user_v1(v_old.room_id, v_old.event_date, v_old.period_start, v_old.period_end, p_id);
    IF v_user IS NOT NULL THEN RAISE EXCEPTION 'ROOM_TAKEN: %', v_user; END IF;
  END IF;
  UPDATE public.room_event_reservations SET status=v_status, updated_by=auth.uid(), updated_at=now() WHERE id=p_id;
  INSERT INTO public.audit_logs(actor_user_id,action,entity_type,entity_id,before_data,after_data,request_id)
  VALUES (auth.uid(),'ROOM_REQUEST_'||p_action,'room_event_reservation',p_id::text,to_jsonb(v_old),
    to_jsonb(v_old)||jsonb_build_object('status',v_status),gen_random_uuid());
  RETURN v_status;
END; $$;

-- Supabase grants new functions to everybody by default, so name every role here.
REVOKE ALL ON FUNCTION public.ejadwal_jp_hours_v1(date,smallint) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.ejadwal_room_request_holds_v1(text,date,time) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.ejadwal_room_jp_user_v1(text,date,smallint,smallint,uuid) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.ejadwal_request_room_v1(text,date,smallint,smallint,text,text,text,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.ejadwal_room_requests_v1(date,date) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.ejadwal_room_requests_waiting_v1() FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.ejadwal_decide_room_request_v1(uuid,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.ejadwal_request_room_v1(text,date,smallint,smallint,text,text,text,text) TO anon,authenticated;
GRANT EXECUTE ON FUNCTION public.ejadwal_room_requests_v1(date,date) TO anon,authenticated;
GRANT EXECUTE ON FUNCTION public.ejadwal_room_requests_waiting_v1() TO authenticated;
GRANT EXECUTE ON FUNCTION public.ejadwal_decide_room_request_v1(uuid,text) TO authenticated;
NOTIFY pgrst, 'reload schema';
COMMIT;
