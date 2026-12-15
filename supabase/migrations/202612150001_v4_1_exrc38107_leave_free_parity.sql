-- EX-RC.3.8.10.7: normal-mode leave JP FREE / TEACHING parity.
-- Requires migrations through 202612140001; no schedule/leave data rewrite.
BEGIN;
create or replace function public.ejadwal_teacher_scheduled_for_leave_slot(
  p_teacher_id uuid,
  p_schedule_date date,
  p_class_id uuid,
  p_period smallint
)
returns boolean
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_teacher_name text;
  v_master_id uuid;
  v_incidental_id uuid;
  v_has_teacher_override boolean := false;
  v_found boolean := false;
  v_homeroom boolean := false;
begin
  select t.full_name into v_teacher_name
  from public.teachers t
  where t.id = p_teacher_id and t.is_active = true;

  if v_teacher_name is null then return false; end if;

  IF p_schedule_date IS NULL OR p_period IS NULL OR p_period NOT BETWEEN 0 AND 6
    OR NOT EXISTS (SELECT 1 FROM public.classes c WHERE c.id=p_class_id AND c.is_active
      AND (c.active_from IS NULL OR p_schedule_date BETWEEN c.active_from AND c.active_until)) THEN
    RETURN false;
  END IF;

  -- JP0 remains a virtual homeroom duty even if there is no master JP0 row.
  -- Retain the multi-class homeroom parsing from RC3.4.5.
  if p_period = 0 and exists (
    select 1
    from public.teachers t
    join public.classes c on c.id = p_class_id and c.is_active = true and c.active_from IS NULL
    where t.id = p_teacher_id
      and t.is_active = true
      and (
        lower(coalesce(t.additional_task, '')) like '%wali%'
        or lower(coalesce(t.additional_task, '')) like '%pendamping%'
      )
      and exists (
        select 1
        from regexp_split_to_table(
          coalesce(t.notes, ''),
          '(?i)([+,;&|/\n]+|[[:space:]]+dan[[:space:]]+)'
        ) as assigned(class_label)
        where public.ejadwal_normalize_class_label(
          regexp_replace(trim(assigned.class_label),
            '^(wali[[:space:]]+kelas|pendamping[[:space:]]+kelas|kelas)[[:space:]]*[:=-]?[[:space:]]*',
            '', 'i')
        ) in (
          public.ejadwal_normalize_class_label(c.display_name),
          public.ejadwal_normalize_class_label(c.code)
        )
      )
  ) then v_homeroom := true; end if;

  select sm.id into v_master_id
  from public.schedule_master sm
  where sm.class_id = p_class_id
    and sm.day_of_week = extract(isodow from p_schedule_date)::smallint
    and sm.period = p_period
    and sm.is_active = true and sm.deleted_at is null
  order by sm.id limit 1;

  select si.id into v_incidental_id
  from public.schedule_incidentals si
  where si.schedule_date = p_schedule_date
    and si.class_id = p_class_id and si.period = p_period
    and si.deleted_at is null
  order by si.updated_at desc, si.id limit 1;

  -- Apply the calendar before class membership is returned. Dated explicit
  -- teaching may override a general activity, never a holiday or import blank.
  IF EXISTS (
    SELECT 1 FROM public.academic_events ae
    WHERE ae.status='ACTIVE' AND p_schedule_date BETWEEN ae.date_start AND ae.date_end
      AND (ae.scope='ALL' OR (ae.scope='CLASS' AND ae.class_id=p_class_id))
      AND ((ae.period_start IS NULL AND ae.period_end IS NULL)
           OR p_period BETWEEN ae.period_start AND ae.period_end)
      AND (p_period=0 AND v_homeroom
        OR concat_ws(' ',ae.event_name,ae.event_type) ~* 'libur|holiday|cuti bersama'
        OR (ae.event_name='JP kosong — Impor Jadwal' AND ae.event_type='Perubahan Jadwal'
            AND ae.scope='CLASS' AND ae.date_start=ae.date_end AND ae.period_start=ae.period_end)
        OR v_incidental_id IS NULL
        OR NOT EXISTS (SELECT 1 FROM public.schedule_incidental_teacher_overrides ito
          WHERE ito.incidental_id=v_incidental_id AND ito.action='SET'
            AND (ito.teacher_id IS NOT NULL OR nullif(btrim(ito.teacher_name_snapshot),'') IS NOT NULL)))
  ) THEN RETURN false; END IF;
  IF v_homeroom THEN RETURN true; END IF;
  if v_master_id is null and v_incidental_id is null then return false; end if;

  select exists (
    select 1 from public.schedule_incidental_teacher_overrides ito
    where ito.incidental_id = v_incidental_id
  ) into v_has_teacher_override;

  -- A dated team override replaces the ENTIRE team. When any row is present,
  -- master teachers that are not explicitly SET must no longer count as
  -- assigned for FREE/TEACHING leave validation. CLEAR is also not teaching.
  if v_has_teacher_override then
    select exists (
      select 1
      from public.schedule_incidental_teacher_overrides ito
      where ito.incidental_id = v_incidental_id
        and ito.action = 'SET'
        and (
          ito.teacher_id = p_teacher_id
          or (
            ito.teacher_id is null
            and lower(trim(coalesce(ito.teacher_name_snapshot, ''))) = lower(trim(v_teacher_name))
          )
        )
    ) into v_found;
    return coalesce(v_found, false);
  end if;

  -- Room / time / mapel-only incidental: all master teachers are inherited.
  -- Standalone incidental with no explicit teacher team has no assigned teacher.
  if v_master_id is null then return false; end if;
  select exists (
    select 1
    from public.schedule_master_teachers smt
    join public.schedule_master sm on sm.id=smt.schedule_id
    where sm.class_id=p_class_id AND sm.day_of_week=extract(isodow from p_schedule_date)::smallint
      AND sm.period=p_period AND sm.is_active AND sm.deleted_at IS NULL
      AND (v_incidental_id IS NULL OR sm.id=v_master_id)
      and (
        smt.teacher_id = p_teacher_id
        or (
          smt.teacher_id is null
          and lower(trim(coalesce(smt.teacher_name_snapshot, ''))) = lower(trim(v_teacher_name))
        )
      )
  ) into v_found;
  return coalesce(v_found, false);
end;
$$;

REVOKE ALL ON FUNCTION public.ejadwal_teacher_scheduled_for_leave_slot(uuid,date,uuid,smallint) FROM PUBLIC,anon,authenticated;
COMMENT ON FUNCTION public.ejadwal_teacher_scheduled_for_leave_slot(uuid,date,uuid,smallint) IS 'EX-RC.3.8.10.7: effective dated team, active class, calendar and JP0 resolver for normal leave.';

-- The aggregate uses exactly the class-level resolver, not a second calendar rule.
CREATE OR REPLACE FUNCTION public.ejadwal_teacher_has_active_teaching_at_period(
  p_teacher_id uuid,p_schedule_date date,p_period smallint
) RETURNS boolean LANGUAGE sql SECURITY DEFINER SET search_path=public,pg_temp AS $$
  SELECT EXISTS (SELECT 1 FROM public.classes c WHERE c.is_active
    AND public.ejadwal_teacher_scheduled_for_leave_slot(p_teacher_id,p_schedule_date,c.id,p_period));
$$;
REVOKE ALL ON FUNCTION public.ejadwal_teacher_has_active_teaching_at_period(uuid,date,smallint) FROM PUBLIC,anon,authenticated;

-- Recreate the original core with shared calendar validation and matching master-row provenance.
-- CREATE OR REPLACE preserves ACL; do not restore any old public grants.
create or replace function public.ejadwal_submit_public_leave_request(
  p_teacher_name text,
  p_schedule_date date,
  p_request_type text,
  p_reason text,
  p_detail text default null,
  p_slots jsonb default '[]'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_teacher_id uuid;
  v_teacher_name text;
  v_reason text := trim(coalesce(p_reason, ''));
  v_detail text := nullif(trim(coalesce(p_detail, '')), '');
  v_request_type text := upper(trim(coalesce(p_request_type, '')));
  v_request_id uuid;
  v_audit_request_id uuid := gen_random_uuid();
  v_request_code text;
  v_slot jsonb;
  v_class_code text;
  v_class_id uuid;
  v_class_name text;
  v_period smallint;
  v_subject text;
  v_authoritative_subject text;
  v_incidental_subject text;
  v_master_id uuid;
  v_incidental_id uuid;
  v_slot_count integer := 0;
  v_seen text[] := '{}'::text[];
  v_identity text;
begin
  if p_schedule_date is null then
    raise exception 'SCHEDULE_DATE_REQUIRED';
  end if;

  if trim(coalesce(p_teacher_name, '')) = '' then
    raise exception 'TEACHER_NAME_REQUIRED';
  end if;

  if v_request_type not in ('FULL_DAY', 'PARTIAL') then
    raise exception 'INVALID_REQUEST_TYPE';
  end if;

  if v_reason = '' then
    raise exception 'LEAVE_REASON_REQUIRED';
  end if;

  if p_slots is null or jsonb_typeof(p_slots) <> 'array' or jsonb_array_length(p_slots) = 0 then
    raise exception 'LEAVE_SLOTS_REQUIRED';
  end if;

  if jsonb_array_length(p_slots) > 32 then
    raise exception 'TOO_MANY_LEAVE_SLOTS';
  end if;

  select t.id, t.full_name
    into v_teacher_id, v_teacher_name
  from public.teachers t
  where t.is_active = true
    and (
      lower(trim(t.full_name)) = lower(trim(p_teacher_name))
      or lower(trim(coalesce(t.legacy_name, ''))) = lower(trim(p_teacher_name))
    )
  order by case when lower(trim(t.full_name)) = lower(trim(p_teacher_name)) then 0 else 1 end, t.id
  limit 1;

  if v_teacher_id is null then
    raise exception 'TEACHER_NOT_FOUND';
  end if;

  if exists (
    select 1
    from public.leave_requests lr
    where lr.teacher_id = v_teacher_id
      and p_schedule_date between lr.date_start and lr.date_end
      and lr.status in ('SUBMITTED', 'APPROVED')
  ) then
    raise exception 'DUPLICATE_ACTIVE_LEAVE_REQUEST';
  end if;

  loop
    v_request_code := 'IZN-' || to_char(p_schedule_date, 'YYYYMMDD') || '-' ||
      upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 6));
    exit when not exists (
      select 1 from public.leave_requests lr where lr.request_code = v_request_code
    );
  end loop;

  insert into public.leave_requests (
    teacher_id,
    date_start,
    date_end,
    reason,
    detail,
    status,
    submitted_by,
    request_code,
    request_type,
    source
  ) values (
    v_teacher_id,
    p_schedule_date,
    p_schedule_date,
    v_reason,
    v_detail,
    'SUBMITTED',
    null,
    v_request_code,
    v_request_type,
    'PUBLIC_FORM'
  ) returning id into v_request_id;

  for v_slot in select value from jsonb_array_elements(p_slots)
  loop
    v_class_code := trim(coalesce(v_slot->>'class_code', ''));
    v_period := nullif(trim(coalesce(v_slot->>'period', '')), '')::smallint;
    v_subject := trim(coalesce(v_slot->>'subject', ''));

    if v_class_code = '' or v_period is null or v_period < 0 or v_period > 6 then
      raise exception 'INVALID_LEAVE_SLOT';
    end if;

    v_identity := lower(v_class_code) || '|' || v_period::text;
    if v_identity = any(v_seen) then
      raise exception 'DUPLICATE_LEAVE_SLOT';
    end if;
    v_seen := array_append(v_seen, v_identity);

    select c.id, c.display_name
      into v_class_id, v_class_name
    from public.classes c
    where c.is_active = true
      and (
        lower(trim(c.code)) = lower(v_class_code)
        or lower(trim(c.display_name)) = lower(v_class_code)
      )
    order by case when lower(trim(c.code)) = lower(v_class_code) then 0 else 1 end, c.id
    limit 1;

    if v_class_id is null then
      raise exception 'CLASS_NOT_FOUND: %', v_class_code;
    end if;

    -- Calendar and team membership are checked together in the shared resolver.
    if not public.ejadwal_teacher_scheduled_for_leave_slot(
      v_teacher_id,
      p_schedule_date,
      v_class_id,
      v_period
    ) then
      raise exception 'TEACHER_NOT_SCHEDULED_FOR_SLOT: % JP %', v_class_code, v_period;
    end if;

    if exists (
      select 1
      from public.coverage_slots cs
      where cs.schedule_date = p_schedule_date
        and cs.class_id = v_class_id
        and cs.period = v_period
        and cs.absent_teacher_id = v_teacher_id
        and cs.deleted_at is null
        and cs.status <> 'CANCELLED'
    ) then
      raise exception 'SLOT_ALREADY_HAS_ACTIVE_COVERAGE';
    end if;

    select si.id, si.override_subject
      into v_incidental_id, v_incidental_subject
    from public.schedule_incidentals si
    where si.schedule_date = p_schedule_date
      and si.class_id = v_class_id
      and si.period = v_period
      and si.deleted_at is null
    order by si.updated_at desc, si.id
    limit 1;

    select sm.id, sm.subject
      into v_master_id, v_authoritative_subject
    from public.schedule_master sm
    where sm.class_id = v_class_id
      and sm.day_of_week = extract(isodow from p_schedule_date)::smallint
      and sm.period = v_period
      and sm.is_active = true
      and sm.deleted_at is null
    -- No dated override: prefer the actual teacher's master row when legacy
    -- data has multiple rows for one class/JP. With an override keep the
    -- original deterministic master inheritance.
    order by case when v_incidental_id is null and exists (
      select 1 from public.schedule_master_teachers mt where mt.schedule_id=sm.id
        and (mt.teacher_id=v_teacher_id or (mt.teacher_id is null and lower(btrim(mt.teacher_name_snapshot))=lower(btrim(v_teacher_name))))
    ) then 0 else 1 end, sm.id
    limit 1;

    if v_incidental_id is not null and nullif(trim(coalesce(v_incidental_subject, '')), '') is not null then
      v_authoritative_subject := v_incidental_subject;
    end if;

    insert into public.leave_request_slots (
      leave_request_id,
      schedule_date,
      class_id,
      class_name_snapshot,
      period,
      subject_snapshot,
      schedule_master_id,
      schedule_incidental_id
    ) values (
      v_request_id,
      p_schedule_date,
      v_class_id,
      coalesce(v_class_name, v_class_code),
      v_period,
      coalesce(nullif(trim(coalesce(v_authoritative_subject, '')), ''), v_subject, ''),
      v_master_id,
      v_incidental_id
    );

    v_slot_count := v_slot_count + 1;
    v_master_id := null;
    v_incidental_id := null;
    v_authoritative_subject := null;
    v_incidental_subject := null;
  end loop;

  insert into public.audit_logs (
    actor_user_id,
    action,
    entity_type,
    entity_id,
    before_data,
    after_data,
    request_id
  ) values (
    null,
    'LEAVE_SUBMIT_PUBLIC',
    'leave_request',
    v_request_id::text,
    null,
    jsonb_build_object(
      'request_code', v_request_code,
      'teacher_id', v_teacher_id,
      'teacher_name', v_teacher_name,
      'schedule_date', p_schedule_date,
      'request_type', v_request_type,
      'status', 'SUBMITTED',
      'source', 'PUBLIC_FORM',
      'slot_count', v_slot_count
    ),
    v_audit_request_id
  );

  return jsonb_build_object(
    'request_id', v_request_id,
    'request_code', v_request_code,
    'status', 'SUBMITTED',
    'slot_count', v_slot_count
  );
end;
$$;


REVOKE EXECUTE ON FUNCTION public.ejadwal_submit_public_leave_request(text,date,text,text,text,jsonb) FROM PUBLIC,anon,authenticated;

-- Read-only scoped projection, same public timetable fields as existing leave-day RPC.
-- No private reasons, contacts, leave records or approval access.
CREATE OR REPLACE FUNCTION public.ejadwal_leave_day_assignments_v1(p_teacher_name text,p_schedule_date date)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE v_teacher_id uuid; v_rows jsonb;
BEGIN
  IF p_schedule_date IS NULL OR NOT isfinite(p_schedule_date) THEN RAISE EXCEPTION 'SCHEDULE_DATE_REQUIRED'; END IF;
  SELECT t.id INTO v_teacher_id FROM public.teachers t WHERE t.is_active AND
    (lower(btrim(t.full_name))=lower(btrim(p_teacher_name)) OR lower(btrim(coalesce(t.legacy_name,'')))=lower(btrim(p_teacher_name)))
    ORDER BY CASE WHEN lower(btrim(t.full_name))=lower(btrim(p_teacher_name)) THEN 0 ELSE 1 END,t.id LIMIT 1;
  IF v_teacher_id IS NULL THEN RAISE EXCEPTION 'TEACHER_NOT_FOUND'; END IF;
  WITH candidate AS (
    SELECT sm.class_id,sm.period FROM public.schedule_master sm WHERE sm.is_active AND sm.deleted_at IS NULL AND sm.day_of_week=extract(isodow FROM p_schedule_date)::smallint
    UNION SELECT si.class_id,si.period FROM public.schedule_incidentals si WHERE si.schedule_date=p_schedule_date AND si.deleted_at IS NULL
    UNION SELECT c.id,0::smallint FROM public.classes c WHERE c.is_active AND c.active_from IS NULL
  ), assigned AS (
    SELECT x.period,c.display_name AS class_code,
      coalesce(nullif(btrim(si.override_subject),''),sm.subject,CASE WHEN x.period=0 THEN 'Homeroom Session' ELSE '' END) AS subject,
      CASE WHEN si.id IS NULL THEN 'MASTER' WHEN sm.id IS NULL THEN 'INCIDENTAL_ADDITIONAL' ELSE 'INCIDENTAL_OVERRIDE' END AS source
    FROM candidate x JOIN public.classes c ON c.id=x.class_id AND c.is_active
    LEFT JOIN LATERAL (SELECT i.id,i.override_subject FROM public.schedule_incidentals i WHERE i.class_id=x.class_id AND i.period=x.period AND i.schedule_date=p_schedule_date AND i.deleted_at IS NULL ORDER BY i.updated_at DESC,i.id LIMIT 1) si ON true
    LEFT JOIN LATERAL (SELECT m.id,m.subject FROM public.schedule_master m WHERE m.class_id=x.class_id AND m.period=x.period AND m.day_of_week=extract(isodow FROM p_schedule_date)::smallint AND m.is_active AND m.deleted_at IS NULL
      ORDER BY CASE WHEN si.id IS NULL AND EXISTS (SELECT 1 FROM public.schedule_master_teachers mt JOIN public.teachers t ON t.id=v_teacher_id WHERE mt.schedule_id=m.id AND (mt.teacher_id=v_teacher_id OR (mt.teacher_id IS NULL AND lower(btrim(mt.teacher_name_snapshot))=lower(btrim(t.full_name))))) THEN 0 ELSE 1 END,m.id LIMIT 1) sm ON true
    WHERE public.ejadwal_teacher_scheduled_for_leave_slot(v_teacher_id,p_schedule_date,x.class_id,x.period)
  ) SELECT coalesce(jsonb_agg(to_jsonb(a) ORDER BY a.period,a.class_code),'[]'::jsonb) INTO v_rows FROM assigned a;
  RETURN jsonb_build_object('schedule_date',p_schedule_date,'assignments',v_rows);
END;
$$;
REVOKE ALL ON FUNCTION public.ejadwal_leave_day_assignments_v1(text,date) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.ejadwal_leave_day_assignments_v1(text,date) TO anon,authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;
