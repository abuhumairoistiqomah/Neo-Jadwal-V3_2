-- RC1.7.1 HF7.4 | Lengkapi Tugas: reuse one request password across all JP of a selected date.
-- No new password table. Existing HF7 per-request password remains authoritative.
-- Extends the already-issued upload window from 4 hours to 24 hours on unlock;
-- staff/admin bypass, per-request validation and revoke-on-password-change remain unchanged.
-- Apply AFTER 202611110003_v3_20_rc1_7_1_hf7_3_free_period_team_override_parity.sql.
begin;

create or replace function public.ejadwal_unlock_leave_task_hf7(
 p_teacher_name text, p_schedule_date date, p_period smallint,
 p_password text default null
) returns jsonb language plpgsql security definer set search_path=public as $$
declare
  v_request public.leave_requests%rowtype;
  v_password public.leave_task_passwords%rowtype;
  v_matches int;
  v_staff boolean;
  v_token text;
  v_expiry timestamptz;
begin
  if p_schedule_date is null or p_period not between 1 and 6
  then raise exception 'VALID_DATE_AND_PERIOD_REQUIRED'; end if;
  v_staff := auth.uid() is not null and exists(
    select 1 from public.user_roles where user_id=auth.uid() and role in ('ADMIN','WAKASEK')
  );
  select count(*) into v_matches
  from public.leave_requests lr join public.teachers t on t.id=lr.teacher_id
  where lower(trim(t.full_name))=lower(trim(coalesce(p_teacher_name,'')))
    and lr.status='APPROVED' and lr.deleted_at is null
    and exists (select 1 from public.leave_request_periods lp
      where lp.leave_request_id=lr.id and lp.schedule_date=p_schedule_date
      and lp.period=p_period and lp.period_type='TEACHING');
  if v_matches=0 then raise exception 'TASK_LEAVE_REQUEST_NOT_FOUND'; end if;
  if v_matches<>1 then raise exception 'AMBIGUOUS_TASK_LEAVE_REQUEST'; end if;
  select lr.* into v_request
  from public.leave_requests lr join public.teachers t on t.id=lr.teacher_id
  where lower(trim(t.full_name))=lower(trim(coalesce(p_teacher_name,'')))
    and lr.status='APPROVED' and lr.deleted_at is null
    and exists (select 1 from public.leave_request_periods lp
      where lp.leave_request_id=lr.id and lp.schedule_date=p_schedule_date
      and lp.period=p_period and lp.period_type='TEACHING')
  limit 1 for update of lr;
  if not v_staff then
    select * into v_password from public.leave_task_passwords
    where leave_request_id=v_request.id for update;
    if not found then raise exception 'TASK_PASSWORD_NOT_INITIALIZED'; end if;
    if v_password.locked_until is not null and v_password.locked_until>now()
    then return jsonb_build_object('error','TASK_PASSWORD_TEMPORARILY_LOCKED'); end if;
    if upper(trim(coalesce(p_password,''))) is distinct from v_password.password_text then
      update public.leave_task_passwords
        set failed_attempts=failed_attempts+1,
            locked_until=case when failed_attempts>=9 then now()+interval '10 minutes' else null end
      where leave_request_id=v_request.id;
      return jsonb_build_object('error','INVALID_TASK_PASSWORD');
    end if;
    update public.leave_task_passwords set failed_attempts=0,locked_until=null
    where leave_request_id=v_request.id;
  end if;
  v_token := replace(gen_random_uuid()::text,'-','') || replace(gen_random_uuid()::text,'-','');
  v_expiry := now()+ interval '24 hours';
  update public.leave_requests set task_upload_token=v_token,
    task_upload_expires_at=v_expiry,updated_at=now() where id=v_request.id;
  return jsonb_build_object('request_code',v_request.request_code,
    'teacher_name',p_teacher_name,'schedule_date',p_schedule_date,
    'upload_token',v_token,'expires_at',v_expiry);
end; $$;
revoke all on function public.ejadwal_unlock_leave_task_hf7(text,date,smallint,text) from public;
grant execute on function public.ejadwal_unlock_leave_task_hf7(text,date,smallint,text) to anon, authenticated;

commit;
