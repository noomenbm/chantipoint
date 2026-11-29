-- M3.9 REVIEW ARTIFACT. Apply locally only until explicit hosted approval.
-- No attendance RPC, RLS policy, deployment gate or epoch changes.
begin;

create table private.employee_invitations (
  id uuid primary key default extensions.gen_random_uuid(),
  company_id uuid not null references public.companies(id),
  created_by_profile_id uuid not null references public.user_profiles(id),
  auth_user_id uuid not null unique default extensions.gen_random_uuid(),
  profile_id uuid not null unique default extensions.gen_random_uuid(),
  email text not null unique check (email = lower(btrim(email))),
  display_name text not null,
  employee_number text null,
  created_at timestamptz not null default statement_timestamp(),
  issuance_id uuid null,
  lease_until timestamptz null,
  issued_at timestamptz null,
  password_fingerprint text null,
  completed_at timestamptz null
);
create unique index employee_invitations_company_number_key
  on private.employee_invitations(company_id, employee_number) where employee_number is not null;
revoke all on private.employee_invitations from public, anon, authenticated, service_role;

alter table public.admin_audit_events drop constraint admin_audit_events_action_check;
alter table public.admin_audit_events add constraint admin_audit_events_action_check
  check (action in ('role_assignment_revoked', 'user_profile_disabled',
    'employee_invited', 'employee_profile_updated', 'user_profile_reactivated',
    'employee_invitation_link_generated', 'employee_invitation_completed'));
create unique index admin_audit_events_employee_request_key
  on public.admin_audit_events(actor_profile_id, (action_details->>'request_id'))
  where action_details ? 'request_id';

-- Called ONLY by the trusted Edge Function after auth.getUser(token). Never
-- accept an actor/company supplied by a browser as authenticated evidence.
create function public.employee_management(p_actor_auth_id uuid, p_action text, p_payload jsonb)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
  v_actor public.user_profiles%rowtype;
  v_target public.user_profiles%rowtype;
  v_inv private.employee_invitations%rowtype;
  v_auth auth.users%rowtype;
  v_company uuid;
  v_id uuid;
  v_name text;
  v_email text;
  v_number text;
  v_status text;
  v_action text;
  v_details jsonb;
  v_result jsonb;
  v_request uuid;
  v_fingerprint text;
  v_old_request jsonb;
begin
  if p_actor_auth_id is null or jsonb_typeof(p_payload) <> 'object' or p_payload is null then
    raise exception 'management_invalid' using errcode = '22023';
  end if;
  select company_id into v_company from public.user_profiles where auth_user_id = p_actor_auth_id;
  if v_company is null then raise exception 'management_denied' using errcode = '42501'; end if;
  -- SHARE is compatible with attendance's company lock. Attendance and status
  -- changes serialize on the existing employee profile FOR UPDATE lock.
  perform 1 from public.companies where id = v_company and status = 'active' for share;
  if not found then raise exception 'management_denied' using errcode = '42501'; end if;

  if p_action in ('check_invitation', 'complete_invitation') then
    v_id := (p_payload->>'invitation_id')::uuid;
    perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('cp_invite:' || v_id::text, 0));
    select * into v_target from public.user_profiles where auth_user_id = p_actor_auth_id for update;
    select * into v_inv from private.employee_invitations where id = v_id for update;
    if v_inv.id is null or v_inv.company_id <> v_company or v_inv.auth_user_id <> p_actor_auth_id
      or v_inv.profile_id <> v_target.id or v_inv.email <> lower(v_target.email)
      or v_inv.issuance_id is distinct from (p_payload->>'issuance_id')::uuid or v_inv.issued_at is null
      or v_target.status not in ('invited', 'active') then
      raise exception 'invitation_unavailable' using errcode = '42501';
    end if;
    if v_inv.completed_at is null and v_inv.issued_at <= statement_timestamp() - interval '24 hours' then
      raise exception 'invitation_unavailable' using errcode = '42501';
    end if;
    if not exists (select 1 from public.role_assignments where user_profile_id = v_target.id
      and company_id = v_company and role = 'employee' and status = 'active')
      or exists (select 1 from public.role_assignments where user_profile_id = v_target.id
        and role = 'administrator' and status = 'active') then
      raise exception 'invitation_unavailable' using errcode = '42501';
    end if;
    select * into v_auth from auth.users where id = p_actor_auth_id for share;
    if v_auth.id is null or lower(v_auth.email) <> v_inv.email or v_auth.email_confirmed_at is null
      or v_auth.raw_app_meta_data->>'chantipoint_invitation_id' is distinct from v_inv.id::text
      or v_auth.banned_until > statement_timestamp() then
      raise exception 'invitation_unavailable' using errcode = '42501';
    end if;
    if v_inv.completed_at is not null then
      if v_target.status <> 'active' then raise exception 'invitation_unavailable' using errcode = '42501'; end if;
      return jsonb_build_object('status', 'active');
    end if;
    if v_target.status <> 'invited' then raise exception 'invitation_unavailable' using errcode = '42501'; end if;
    if p_action = 'check_invitation' then return jsonb_build_object('status', 'invited'); end if;
    -- Auth Admin createUser may generate an unknown random password. Require
    -- a DIFFERENT Auth password hash after this link was issued, not merely a
    -- nonempty password or a client assertion that setup succeeded.
    if coalesce(v_auth.encrypted_password, '') = '' or v_inv.password_fingerprint is null
      or encode(extensions.digest(v_auth.encrypted_password, 'sha256'), 'hex') = v_inv.password_fingerprint then
      raise exception 'invitation_password_required' using errcode = '42501';
    end if;
    update public.user_profiles set status = 'active' where id = v_target.id;
    update private.employee_invitations set completed_at = statement_timestamp() where id = v_inv.id;
    insert into public.admin_audit_events(company_id, actor_profile_id, action, target_profile_id)
      values (v_company, v_target.id, 'employee_invitation_completed', v_target.id);
    return jsonb_build_object('status', 'active');
  end if;

  select * into v_actor from public.user_profiles where auth_user_id = p_actor_auth_id and status = 'active' for share;
  if v_actor.id is null then raise exception 'management_denied' using errcode = '42501'; end if;
  perform 1 from public.role_assignments where user_profile_id = v_actor.id and company_id = v_company
    and role = 'administrator' and status = 'active' for share;
  if not found then raise exception 'management_denied' using errcode = '42501'; end if;

  if p_action = 'list' then
    select coalesce(jsonb_agg(row_to_json(e) order by e.id), '[]'::jsonb) into v_result from (
      select up.id, up.company_id, up.display_name, up.email, up.employee_number, up.status, up.updated_at,
        exists(select 1 from public.role_assignments ra where ra.user_profile_id = up.id
          and ra.role = 'administrator' and ra.status = 'active') as is_administrator,
        exists(select 1 from private.employee_invitations i where i.profile_id = up.id
          and i.completed_at is null) as managed_invitation
      from public.user_profiles up where up.company_id = v_company
        and (p_payload->>'after' is null or up.id > (p_payload->>'after')::uuid)
        and exists(select 1 from public.role_assignments ra where ra.user_profile_id = up.id
          and ra.company_id = v_company and ra.role = 'employee' and ra.status = 'active')
      order by up.id limit 200
    ) e;
    return jsonb_build_object('company_id', v_company, 'employees', v_result);
  end if;

  if p_action = 'reserve_invitation' then
    v_email := lower(btrim(p_payload->>'email'));
    v_name := btrim(p_payload->>'display_name');
    v_number := nullif(btrim(p_payload->>'employee_number'), '');
    if v_email is null or length(v_email) > 255 or v_email !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
      or v_name is null or length(v_name) not between 1 and 200
      or (v_number is not null and length(v_number) > 64) then
      raise exception 'management_invalid' using errcode = '22023';
    end if;
    perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('cp_invite_email:' || v_email, 0));
    select * into v_inv from private.employee_invitations where email = v_email for update;
    if v_inv.id is not null then
      if v_inv.company_id <> v_company or v_inv.completed_at is not null
        or v_inv.display_name <> v_name or v_inv.employee_number is distinct from v_number then
        raise exception 'employee_duplicate' using errcode = '23505';
      end if;
    else
      if exists(select 1 from auth.users where lower(email) = v_email)
        or exists(select 1 from public.user_profiles where lower(email) = v_email)
        or (v_number is not null and exists(select 1 from public.user_profiles
          where company_id = v_company and employee_number = v_number)) then
        raise exception 'employee_duplicate' using errcode = '23505';
      end if;
      insert into private.employee_invitations(company_id, created_by_profile_id, email, display_name, employee_number)
        values(v_company, v_actor.id, v_email, v_name, v_number) returning * into v_inv;
    end if;
    -- Stable preallocated IDs; an interrupted Auth creation can only resume the
    -- same service-stamped identity. An existing account is never adopted.
    return jsonb_build_object('invitation_id', v_inv.id, 'auth_user_id', v_inv.auth_user_id,
      'profile_id', v_inv.profile_id, 'email', v_inv.email);
  end if;

  if p_action in ('prepare_invitation', 'begin_link', 'finish_link') then
    v_id := (p_payload->>'invitation_id')::uuid;
    perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('cp_invite:' || v_id::text, 0));
    select * into v_inv from private.employee_invitations where id = v_id and company_id = v_company;
    if not found or v_inv.completed_at is not null then raise exception 'invitation_unavailable' using errcode = '42501'; end if;
    select * into v_target from public.user_profiles where id = v_inv.profile_id for update;
    -- Same order as profile editing/completion: target profile, then invitation.
    select * into v_inv from private.employee_invitations where id = v_id and company_id = v_company for update;
    select * into v_auth from auth.users where id = v_inv.auth_user_id for share;
    if v_auth.id is null or lower(v_auth.email) <> v_inv.email
      or v_auth.raw_app_meta_data->>'chantipoint_invitation_id' is distinct from v_inv.id::text
      or v_auth.banned_until > statement_timestamp() then
      raise exception 'invitation_unavailable' using errcode = '42501';
    end if;
    if p_action = 'prepare_invitation' and v_target.id is null then
      if exists(select 1 from public.user_profiles where auth_user_id = v_inv.auth_user_id) then
        raise exception 'employee_duplicate' using errcode = '23505';
      end if;
      insert into public.user_profiles(id, auth_user_id, company_id, display_name, email, employee_number, status)
        values(v_inv.profile_id, v_inv.auth_user_id, v_company, v_inv.display_name, v_inv.email, v_inv.employee_number, 'invited')
        returning * into v_target;
      insert into public.role_assignments(user_profile_id, company_id, role, created_by_profile_id)
        values(v_target.id, v_company, 'employee', v_actor.id);
      insert into public.admin_audit_events(company_id, actor_profile_id, action, target_profile_id)
        values(v_company, v_actor.id, 'employee_invited', v_target.id);
    end if;
    if v_target.id is null or v_target.auth_user_id <> v_inv.auth_user_id or v_target.company_id <> v_company
      or lower(v_target.email) <> v_inv.email or v_target.status <> 'invited'
      or exists(select 1 from public.role_assignments where user_profile_id = v_target.id and role = 'administrator' and status = 'active')
      or not exists(select 1 from public.role_assignments where user_profile_id = v_target.id and company_id = v_company
        and role = 'employee' and status = 'active') then
      raise exception 'invitation_unavailable' using errcode = '42501';
    end if;
    if p_action = 'begin_link' then
      if v_inv.lease_until > statement_timestamp() then raise exception 'invitation_busy' using errcode = '55P03'; end if;
      update private.employee_invitations set issuance_id = extensions.gen_random_uuid(), issued_at = null,
        lease_until = statement_timestamp() + interval '90 seconds',
        password_fingerprint = encode(extensions.digest(coalesce(v_auth.encrypted_password, ''), 'sha256'), 'hex')
        where id = v_inv.id returning * into v_inv;
    elsif p_action = 'finish_link' then
      if v_inv.issuance_id is distinct from (p_payload->>'issuance_id')::uuid or v_inv.lease_until is null
        or v_inv.lease_until <= statement_timestamp() then
        raise exception 'invitation_unavailable' using errcode = '42501';
      end if;
      update private.employee_invitations set lease_until = null, issued_at = statement_timestamp() where id = v_inv.id;
      insert into public.admin_audit_events(company_id, actor_profile_id, action, target_profile_id)
        values(v_company, v_actor.id, 'employee_invitation_link_generated', v_target.id);
    end if;
    return jsonb_build_object('invitation_id', v_inv.id, 'issuance_id', v_inv.issuance_id,
      'auth_user_id', v_inv.auth_user_id, 'profile_id', v_inv.profile_id, 'email', v_inv.email,
      'confirmed', v_auth.email_confirmed_at is not null);
  end if;

  if p_action not in ('edit', 'disable', 'reactivate', 'invitation_for_profile') then
    raise exception 'management_invalid' using errcode = '22023';
  end if;
  v_id := (p_payload->>'profile_id')::uuid;
  select * into v_target from public.user_profiles where id = v_id and company_id = v_company for update;
  if not found then raise exception 'management_denied' using errcode = '42501'; end if;
  -- ALL active administrators are protected, not just the last administrator.
  if exists(select 1 from public.role_assignments where user_profile_id = v_target.id and role = 'administrator' and status = 'active') then
    raise exception 'administrator_protected' using errcode = '42501';
  end if;
  if not exists(select 1 from public.role_assignments where user_profile_id = v_target.id and company_id = v_company
    and role = 'employee' and status = 'active') then raise exception 'management_denied' using errcode = '42501'; end if;
  if p_action = 'invitation_for_profile' then
    select * into v_inv from private.employee_invitations where profile_id = v_target.id and completed_at is null;
    if v_inv.id is null or v_target.status <> 'invited' then raise exception 'invitation_unavailable' using errcode = '42501'; end if;
    return jsonb_build_object('invitation_id', v_inv.id);
  end if;

  v_request := (p_payload->>'request_id')::uuid;
  if v_request is null then raise exception 'management_invalid' using errcode = '22023'; end if;
  v_fingerprint := encode(extensions.digest(p_action || ':' || p_payload::text, 'sha256'), 'hex');
  -- Serialize a repeated request across different target profiles as well.
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_actor.id::text || ':' || v_request::text, 0));
  select action_details into v_old_request from public.admin_audit_events where actor_profile_id = v_actor.id
    and action_details->>'request_id' = v_request::text;
  if found then
    if v_old_request->>'request_fingerprint' <> v_fingerprint then raise exception 'management_conflict' using errcode = '23505'; end if;
    return jsonb_build_object('status', 'ok');
  end if;
  v_details := jsonb_build_object('request_id', v_request, 'request_fingerprint', v_fingerprint);
  if v_target.status not in ('active', 'invited', 'disabled') then raise exception 'management_denied' using errcode = '42501'; end if;
  if p_action = 'edit' then
    v_name := btrim(p_payload->>'display_name');
    v_number := nullif(btrim(p_payload->>'employee_number'), '');
    if v_name is null or length(v_name) not between 1 and 200 or (v_number is not null and length(v_number) > 64) then
      raise exception 'management_invalid' using errcode = '22023';
    end if;
    if v_target.updated_at is distinct from (p_payload->>'expected_updated_at')::timestamptz then
      raise exception 'management_conflict' using errcode = '23505';
    end if;
    update public.user_profiles set display_name = v_name, employee_number = v_number where id = v_target.id;
    update private.employee_invitations set display_name = v_name, employee_number = v_number where profile_id = v_target.id;
    v_action := 'employee_profile_updated';
    v_details := v_details || jsonb_build_object('fields', jsonb_build_array('display_name', 'employee_number'));
  else
    if p_action = 'disable' then
      if exists(select 1 from public.work_sessions where employee_profile_id = v_target.id
        and company_id = v_company and lifecycle_status = 'active') then
        raise exception 'employee_session_active' using errcode = '55000';
      end if;
      v_status := 'disabled'; v_action := 'user_profile_disabled';
    else
      if v_target.status <> 'disabled' then raise exception 'management_conflict' using errcode = '23505'; end if;
      v_status := case when exists(select 1 from private.employee_invitations
        where profile_id = v_target.id and completed_at is null) then 'invited' else 'active' end;
      v_action := 'user_profile_reactivated';
    end if;
    update public.user_profiles set status = v_status where id = v_target.id;
    v_details := v_details || jsonb_build_object('previous_status', v_target.status, 'status', v_status);
  end if;
  insert into public.admin_audit_events(company_id, actor_profile_id, action, target_profile_id, action_details)
    values(v_company, v_actor.id, v_action, v_target.id, v_details);
  return jsonb_build_object('status', 'ok');
end;
$$;
revoke all on function public.employee_management(uuid, text, jsonb) from public, anon, authenticated;
grant execute on function public.employee_management(uuid, text, jsonb) to service_role;

commit;
