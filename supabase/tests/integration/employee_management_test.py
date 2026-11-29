"""M3.9 controlled PostgreSQL tests. Local fictional Auth schema, NOT Auth E2E.

Requires the dedicated .dart_tool/m39-postgres loopback cluster. Creates a NEW
database; never resets/reuses/deletes retained or hosted data. PII-free output.
"""
import argparse
import concurrent.futures
import json
import pathlib
import re
import subprocess
import uuid

ROOT = pathlib.Path(__file__).resolve().parents[3]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--port', type=int, required=True)
    parser.add_argument('--database', default='cp_employee_m39_validation')
    args = parser.parse_args()
    assert re.fullmatch(r'cp_employee_m39_validation(?:_[a-z0-9]+)?', args.database)
    assert 1024 < args.port < 65536
    command = ['psql', '-X', '-qAt', '-h', '127.0.0.1', '-p', str(args.port), '-U', 'postgres', '-v', 'ON_ERROR_STOP=1']

    def sql(statement, db=args.database, error=None):
        p = subprocess.run(command + ['-d', db], input=statement, text=True, encoding='utf-8', capture_output=True, timeout=20)
        if error:
            assert p.returncode and error in p.stderr, 'Expected guarded SQL denial: ' + error
            return None
        if p.returncode:
            (ROOT / '.dart_tool/m39-sql-error.log').write_text(p.stderr, encoding='utf-8')
            raise RuntimeError('Controlled SQL failed; technical evidence in ignored local log')
        return p.stdout.strip()

    data_dir = pathlib.Path(sql("select current_setting('data_directory');", db='postgres')).resolve()
    assert data_dir == (ROOT / '.dart_tool/m39-postgres').resolve(), 'Wrong cluster: stop'
    assert sql(f"select count(*) from pg_database where datname='{args.database}';", db='postgres') == '0', 'Existing database: preserve it, use a new fixture name'
    sql(f'create database {args.database};', db='postgres')
    # Roles belong to this NEW local cluster; no hosted Auth emulation is claimed.
    for role, flags in [('anon', ''), ('authenticated', ''), ('service_role', 'bypassrls')]:
        if sql(f"select count(*) from pg_roles where rolname='{role}';", db='postgres') == '0':
            sql(f'create role {role} nologin {flags};', db='postgres')
    sql("""create schema auth;
create table auth.users(id uuid primary key, email text unique, aud text default 'authenticated', role text default 'authenticated',
 encrypted_password text default '', email_confirmed_at timestamptz, raw_app_meta_data jsonb default '{}'::jsonb,
 banned_until timestamptz, created_at timestamptz default now(), updated_at timestamptz default now());
create function auth.uid() returns uuid language sql stable as $$
 select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
grant usage on schema auth to anon, authenticated, service_role;""")
    migrations = sorted((ROOT / 'supabase/migrations').glob('*.sql'))
    assert len(migrations) == 8
    for path in migrations[:-1]:
        sql(path.read_text(encoding='utf-8-sig'))
    sql('update private.attendance_deployment set write_contract=2;')
    before_epoch = sql('select row_to_json(d)::text from private.attendance_deployment d;')
    rpc_snapshot = sql("select md5(string_agg(pg_get_functiondef(p.oid),'' order by p.oid)) from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public';")
    sql(migrations[-1].read_text(encoding='utf-8-sig'))
    # Compare the definitions of all pre-existing public functions (new RPC excluded).
    assert rpc_snapshot == sql("select md5(string_agg(pg_get_functiondef(p.oid),'' order by p.oid)) from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.proname <> 'employee_management';")

    def uid(): return str(uuid.uuid4())
    def literal(value): return "'" + str(value).replace("'", "''") + "'"
    company_a, company_b = uid(), uid()
    sql(f"insert into public.companies(id,name) values('{company_a}','Fictional M39 A'),('{company_b}','Fictional M39 B');")
    actors = {}
    for label, company, roles in [('admin', company_a, ['employee','administrator']), ('other_admin', company_b, ['administrator']),
                                  ('employee', company_a, ['employee']), ('active', company_a, ['employee']), ('foreign', company_b, ['employee'])]:
        auth, profile = uid(), uid()
        actors[label] = (auth, profile)
        sql(f"insert into auth.users(id,email,email_confirmed_at) values('{auth}','{label}@example.test',now());"
            f"insert into public.user_profiles(id,auth_user_id,company_id,display_name,email) values('{profile}','{auth}','{company}','Fictional {label}','{label}@example.test');" +
            ''.join(f"insert into public.role_assignments(user_profile_id,company_id,role) values('{profile}','{company}','{role}');" for role in roles))
    admin, admin_profile = actors['admin']

    def call(actor, action, payload, error=None, role='service_role'):
        value = sql(f"set role {role}; select public.employee_management('{actor}',{literal(action)},{literal(json.dumps(payload))}::jsonb);", error=error)
        return json.loads(value) if value is not None else None

    checks = 0
    def check(condition, label):
        nonlocal checks
        assert condition, label
        checks += 1

    for role in ['anon','authenticated']:
        call(admin,'list',{},error='permission denied for function employee_management',role=role)
        checks += 1
    call(actors['employee'][0],'list',{},error='management_denied'); checks += 1
    rows = call(admin,'list',{})
    check(rows['company_id'] == company_a and len(rows['employees']) == 3, 'directory company isolation')
    check(all(r['company_id'] == company_a for r in rows['employees']), 'directory no foreign rows')
    for action in ['disable','edit','reactivate']:
        call(admin,action,{'profile_id':admin_profile,'request_id':uid()},error='administrator_protected'); checks += 1
    call(admin,'disable',{'profile_id':actors['foreign'][1],'request_id':uid()},error='management_denied'); checks += 1

    payload = {'display_name':'Fictional invited employee','email':'invite@example.test','employee_number':'M39-01'}
    # Actual overlapping reservations: no duplicate Auth identity may be allocated.
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        reserved = list(pool.map(lambda _: call(admin,'reserve_invitation',payload), range(2)))
    invitation = reserved[0]
    check(invitation == reserved[1], 'concurrent reservation identity stable')
    call(actors['other_admin'][0],'reserve_invitation',payload,error='employee_duplicate'); checks += 1
    call(admin,'reserve_invitation',{**payload,'email':'employee@example.test'},error='employee_duplicate'); checks += 1
    call(admin,'reserve_invitation',{**payload,'email':'new@example.test'},error='duplicate key'); checks += 1
    stamp = json.dumps({'chantipoint_invitation_id': invitation['invitation_id']})
    sql(f"insert into auth.users(id,email,encrypted_password,raw_app_meta_data) values('{invitation['auth_user_id']}','invite@example.test','unknown-generated-password-hash',{literal(stamp)}::jsonb);")
    invite_id = {'invitation_id':invitation['invitation_id']}
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        list(pool.map(lambda _: call(admin,'prepare_invitation',invite_id),range(2)))
    profile = invitation['profile_id']
    check(sql(f"select count(*) from public.user_profiles where id='{profile}' and status='invited';") == '1','one invited profile')
    check(sql(f"select count(*) from public.role_assignments where user_profile_id='{profile}' and role='employee' and status='active';") == '1','one employee role')
    check(sql(f"select count(*) from public.role_assignments where user_profile_id='{profile}' and role='administrator';") == '0','no administrator granted')

    def capability(auth, denied=False):
        return sql(f"set role authenticated; set request.jwt.claim.sub='{auth}'; select public.attendance_capability();", error='employee_role_required' if denied else None)
    capability(invitation['auth_user_id'],True); checks += 1
    lease = call(admin,'begin_link',invite_id)
    call(admin,'begin_link',invite_id,error='invitation_busy'); checks += 1
    ticket = {**invite_id, 'issuance_id':lease['issuance_id']}
    call(admin,'finish_link',ticket)
    sql(f"update auth.users set email_confirmed_at=now() where id='{invitation['auth_user_id']}';")
    call(actors['foreign'][0],'check_invitation',ticket,error='invitation_unavailable'); checks += 1
    call(invitation['auth_user_id'],'check_invitation',{**ticket,'issuance_id':uid()},error='invitation_unavailable'); checks += 1
    check(call(invitation['auth_user_id'],'check_invitation',ticket)['status']=='invited','correct binding before password update')
    call(invitation['auth_user_id'],'complete_invitation',ticket,error='invitation_password_required'); checks += 1
    sql(f"update private.employee_invitations set issued_at=now()-interval '25 hours' where id='{invitation['invitation_id']}';")
    call(invitation['auth_user_id'],'check_invitation',ticket,error='invitation_unavailable'); checks += 1
    # A new link invalidates even an already verified older ChantiPoint ticket.
    lease2 = call(admin,'begin_link',invite_id)
    ticket2 = {**invite_id,'issuance_id':lease2['issuance_id']}
    call(admin,'finish_link',ticket2)
    call(invitation['auth_user_id'],'check_invitation',ticket,error='invitation_unavailable'); checks += 1
    sql(f"update auth.users set encrypted_password='new-user-selected-password-hash' where id='{invitation['auth_user_id']}';")
    check(call(invitation['auth_user_id'],'complete_invitation',ticket2)['status']=='active','activation after actual Auth password change')
    check(call(invitation['auth_user_id'],'complete_invitation',ticket2)['status']=='active','completion retry idempotent')
    check(sql(f"select count(*) from public.admin_audit_events where target_profile_id='{profile}' and action='employee_invitation_completed';")=='1','one completion audit')
    check(json.loads(capability(invitation['auth_user_id']))['write_contract']==2,'activated employee admitted by unchanged capability')
    call(admin,'invitation_for_profile',{'profile_id':profile},error='invitation_unavailable'); checks += 1

    employee_auth, employee = actors['employee']
    active = actors['active'][1]
    sql(f"""insert into public.work_sessions(employee_profile_id,company_id,location_context,started_at,ended_at,lifecycle_status,check_in_idempotency_key,check_in_request_hash,employee_note)
values('{employee}','{company_a}','factory',now()-interval '1 hour',now(),'closed_manual','m39-history-fixture',repeat('a',64),'Fictional historical note');
insert into public.work_sessions(employee_profile_id,company_id,location_context,check_in_idempotency_key,check_in_request_hash)
values('{active}','{company_a}','factory','m39-active-fixture',repeat('b',64));""")
    history_sql = "select coalesce(jsonb_agg(to_jsonb(s) order by id),'[]') from public.work_sessions s;"
    history = sql(history_sql)
    call(admin,'disable',{'profile_id':active,'request_id':uid()},error='employee_session_active'); checks += 1
    disable = {'profile_id':employee,'request_id':uid()}
    call(admin,'disable',disable); call(admin,'disable',disable)
    capability(employee_auth, True); checks += 1
    check(sql(f"select count(*) from public.admin_audit_events where target_profile_id='{employee}' and action='user_profile_disabled';")=='1','one disable audit after retry')
    check(sql(history_sql)==history,'disabled history and active session unchanged')
    check(sql(f"set role authenticated; set request.jwt.claim.sub='{employee_auth}'; select count(*) from public.work_sessions;")=='0','disabled employee RLS denied')
    call(admin,'reactivate',{'profile_id':employee,'request_id':uid()})
    call(admin,'disable',disable)
    check(sql(f"select status from public.user_profiles where id='{employee}';")=='active','late retry cannot undo reactivation')
    check(json.loads(capability(employee_auth))['v2_available'] is True,'reactivated employee authorization')
    check(sql(f"set role authenticated; set request.jwt.claim.sub='{employee_auth}'; select count(*) from public.work_sessions;")=='1','employee sees only own history')
    row = next(r for r in call(admin,'list',{})['employees'] if r['id']==employee)
    edit = {'profile_id':employee,'request_id':uid(),'display_name':'Fictional renamed','employee_number':'M39-02','expected_updated_at':row['updated_at']}
    call(admin,'edit',edit); call(admin,'edit',edit)
    call(admin,'edit',{**edit,'request_id':uid(),'display_name':'Stale edit'},error='management_conflict'); checks += 1
    check(sql(f"select display_name from public.user_profiles where id='{employee}';")=='Fictional renamed','profile edit retained')
    check(sql(f"select email from auth.users where id='{employee_auth}';")=='employee@example.test','login email unchanged')
    check(sql(history_sql)==history,'notes and attendance byte-equivalent after management')
    check(before_epoch==sql('select row_to_json(d)::text from private.attendance_deployment d;'),'gate and epoch unchanged')
    check(sql("select count(*) from public.admin_audit_events where action_details::text like '%token_hash%' or action_details::text like '%password%' or action_details::text like '%@example.test%';")=='0','audit excludes credentials and contact text')
    check(sql(f"select count(*) from public.role_assignments where user_profile_id='{admin_profile}' and status='active';")=='2','administrator roles unchanged')
    # Interrupted issuance expires closed; disable/reactivate cannot activate
    # an employee whose invitation/password setup has not completed.
    pending = call(admin,'reserve_invitation',{'display_name':'Fictional pending','email':'pending@example.test'})
    pending_stamp=json.dumps({'chantipoint_invitation_id':pending['invitation_id']})
    sql(f"insert into auth.users(id,email,raw_app_meta_data) values('{pending['auth_user_id']}','pending@example.test',{literal(pending_stamp)}::jsonb);")
    p_id={'invitation_id':pending['invitation_id']}
    call(admin,'prepare_invitation',p_id)
    p_lease=call(admin,'begin_link',p_id)
    sql(f"update private.employee_invitations set lease_until=now()-interval '1 second' where id='{pending['invitation_id']}';")
    call(admin,'finish_link',{**p_id,'issuance_id':p_lease['issuance_id']},error='invitation_unavailable'); checks += 1
    p_new=call(admin,'begin_link',p_id)
    check(p_new['issuance_id']!=p_lease['issuance_id'],'lease recovery uses new ticket')
    call(admin,'finish_link',{**p_id,'issuance_id':p_new['issuance_id']})
    call(admin,'disable',{'profile_id':pending['profile_id'],'request_id':uid()})
    call(admin,'reactivate',{'profile_id':pending['profile_id'],'request_id':uid()})
    check(sql(f"select status from public.user_profiles where id='{pending['profile_id']}';")=='invited','reactivation preserves incomplete setup')
    capability(pending['auth_user_id'],True); checks += 1
    wrong=call(admin,'reserve_invitation',{'display_name':'Fictional wrong stamp','email':'wrongstamp@example.test'})
    sql(f"insert into auth.users(id,email,raw_app_meta_data) values('{wrong['auth_user_id']}','wrongstamp@example.test','{{}}');")
    call(admin,'prepare_invitation',{'invitation_id':wrong['invitation_id']},error='invitation_unavailable'); checks += 1
    check(sql(f"select count(*) from public.user_profiles where id='{wrong['profile_id']}';")=='0','untrusted Auth stamp never provisioned')
    print(f'M3.9 SQL: {checks} checks passed; isolated fictional database retained. No hosted connections.')


if __name__ == '__main__':
    main()
