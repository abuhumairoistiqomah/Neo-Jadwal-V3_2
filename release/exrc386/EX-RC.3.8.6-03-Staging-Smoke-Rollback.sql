-- STAGING ONLY. Select real fixture IDs, write only synthetic future dated rows, then rollback.
BEGIN;
DO $$
DECLARE actor uuid; c uuid; t uuid; rm text; d date; d2 date; dayno int; jp smallint; lesson jsonb; slots jsonb; result jsonb; i uuid; before_row jsonb; before_team jsonb; before_master text; before_coverage text; before_reservations text; payload jsonb; public_rows jsonb;
BEGIN
 SELECT user_id INTO actor FROM public.user_roles WHERE role='ADMIN' LIMIT 1;
 SELECT m.class_id,m.room_id,m.day_of_week,m.period INTO c,rm,dayno,jp FROM public.schedule_master m JOIN public.classes q ON q.id=m.class_id AND q.is_active JOIN public.rooms r ON r.id=m.room_id AND r.status='ACTIVE' WHERE m.is_active AND m.deleted_at IS NULL AND m.period BETWEEN 1 AND 6 ORDER BY m.id LIMIT 1;
 SELECT id INTO t FROM public.teachers WHERE is_active ORDER BY id LIMIT 1;
 IF actor IS NULL OR c IS NULL OR t IS NULL OR rm IS NULL THEN RAISE EXCEPTION 'Staging fixtures missing'; END IF;
 PERFORM set_config('request.jwt.claim.sub',actor::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated')::text,true);
 SELECT greatest(current_date,coalesce((SELECT max(schedule_date) FROM public.schedule_incidentals),current_date),coalesce((SELECT max(date_end) FROM public.academic_events),current_date))+30 INTO d;
 d:=d+((dayno-extract(isodow from d)::int+7)%7); d2:=d+7;
 SELECT md5(coalesce(string_agg(to_jsonb(m)::text,',' ORDER BY m.id),'')) INTO before_master FROM public.schedule_master m;
 SELECT md5(coalesce(string_agg(to_jsonb(x)::text,',' ORDER BY x.id),'')) INTO before_coverage FROM public.coverage_slots x;
 SELECT md5(coalesce(string_agg(to_jsonb(x)::text,',' ORDER BY x.id),'')) INTO before_reservations FROM public.room_event_reservations x;
 lesson:=jsonb_build_object('schedule_date',d,'class_id',c,'period',jp,'start_time','07:40','end_time','08:40','subject','TRACE ROOM','is_combined',false,'teacher_ids',jsonb_build_array(t));
 slots:=jsonb_build_array(jsonb_build_object('schedule_date',d,'class_id',c,'period',jp));
 PERFORM public.ejadwal_publish_dated_schedule_import_v4(jsonb_build_array(lesson),'[]','staging room',true,'Pengayaan','CLEAR');
 PERFORM public.ejadwal_publish_dated_schedule_import_v4(jsonb_build_array(lesson||jsonb_build_object('schedule_date',d2)),'[]','staging room',true,'Pengayaan','INHERIT');
 SELECT id INTO i FROM public.schedule_incidentals WHERE schedule_date=d AND class_id=c AND period=jp AND deleted_at IS NULL AND override_room_cleared AND override_room_id IS NULL;
 IF i IS NULL THEN RAISE EXCEPTION 'CLEAR failed'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.schedule_incidentals WHERE schedule_date=d2 AND class_id=c AND period=jp AND deleted_at IS NULL AND NOT override_room_cleared) THEN RAISE EXCEPTION 'INHERIT failed'; END IF;
 public_rows:=public.ejadwal_public_schedule_scope_v5(d,d,false)->'scheduleIncidentals';
 IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(public_rows) v WHERE v->>'id'=i::text AND v->>'override_room_cleared'='true') THEN RAISE EXCEPTION 'public projection failed'; END IF;
 -- A set room must reset CLEAR. Subsequent room-only update must not change teachers or non-room fields.
 UPDATE public.schedule_incidentals SET override_room_id=rm WHERE id=i;
 IF EXISTS(SELECT 1 FROM public.schedule_incidentals WHERE id=i AND override_room_cleared) THEN RAISE EXCEPTION 'SET did not reset flag'; END IF;
 SELECT to_jsonb(x)-'override_room_id'-'override_room_cleared'-'updated_at' INTO before_row FROM public.schedule_incidentals x WHERE id=i;
 SELECT jsonb_agg(to_jsonb(x) ORDER BY x.position) INTO before_team FROM public.schedule_incidental_teacher_overrides x WHERE incidental_id=i;
 result:=public.ejadwal_clear_dated_rooms_v1(slots);
 IF (result->>'changed')::int<>1 OR (result->>'matched')::int<>1 THEN RAISE EXCEPTION 'room clear count wrong %',result; END IF;
 IF (SELECT to_jsonb(x)-'override_room_id'-'override_room_cleared'-'updated_at' FROM public.schedule_incidentals x WHERE id=i) IS DISTINCT FROM before_row OR (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.position) FROM public.schedule_incidental_teacher_overrides x WHERE incidental_id=i) IS DISTINCT FROM before_team THEN RAISE EXCEPTION 'non-room data changed'; END IF;
 result:=public.ejadwal_clear_dated_rooms_v1(slots); IF (result->>'changed')::int<>0 THEN RAISE EXCEPTION 'not idempotent'; END IF;
 payload:=jsonb_build_array((lesson-'is_combined')||jsonb_build_object('clear',false,'class_mode','NORMAL','room_id',null,'room_cleared',true,'reason','Pengayaan','special_note',''));
 PERFORM public.ejadwal_publish_weekly_draft_v1(payload,public.ejadwal_schedule_read_versions_v1());
 IF NOT EXISTS(SELECT 1 FROM public.schedule_incidentals WHERE schedule_date=d AND class_id=c AND period=jp AND deleted_at IS NULL AND override_room_cleared AND override_room_id IS NULL) THEN RAISE EXCEPTION 'weekly save lost flag'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.schedule_incidentals WHERE schedule_date=d2 AND class_id=c AND period=jp AND deleted_at IS NULL AND NOT override_room_cleared) THEN RAISE EXCEPTION 'out of scope changed'; END IF;
 IF (SELECT md5(coalesce(string_agg(to_jsonb(m)::text,',' ORDER BY m.id),'')) FROM public.schedule_master m) IS DISTINCT FROM before_master OR (SELECT md5(coalesce(string_agg(to_jsonb(x)::text,',' ORDER BY x.id),'')) FROM public.coverage_slots x) IS DISTINCT FROM before_coverage OR (SELECT md5(coalesce(string_agg(to_jsonb(x)::text,',' ORDER BY x.id),'')) FROM public.room_event_reservations x) IS DISTINCT FROM before_reservations THEN RAISE EXCEPTION 'protected data mutated'; END IF;
 RAISE NOTICE 'EX-RC.3.8.6 smoke PASS; rollback follows';
END $$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
