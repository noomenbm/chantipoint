import 'dart:convert';

import 'package:chantipoint/src/employees/employee_management_repository.dart';
import 'package:chantipoint/src/employees/supabase_employee_management_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/admin_fixture.dart';

const invitationId = '70000000-0000-4000-8000-000000000001';
const issuanceId = '70000000-0000-4000-8000-000000000002';
final invitationSite = Uri.parse('https://admin.example.test/');
String fictionalLink({String site = 'https://admin.example.test/'}) =>
    '$site#invitation=1&invitation_id=$invitationId&issuance_id=$issuanceId&token_hash=fictional-00000000000000000000000000000000000&type=invite';
Map<String, dynamic> managedRow([String id = staffProfile]) => {
  'id': id,
  'company_id': adminCompany,
  'display_name': 'Employé fictif',
  'email': 'fictional@example.test',
  'employee_number': 'F-01',
  'status': 'invited',
  'updated_at': '2026-11-29T10:00:00.123456+00:00',
  'is_administrator': false,
  'managed_invitation': true,
};
void main() {
  late AdminHttpFixture f;
  late SupabaseEmployeeManagementRepository repo;
  setUp(() async {
    f = AdminHttpFixture();
    await f.login();
    repo = SupabaseEmployeeManagementRepository(
      f.client,
      dualAdminUser,
      () => f.current,
      invitationSite,
    );
    f.handler = (r) {
      final input = jsonDecode(r.body) as Map;
      return AdminHttpFixture.json({
        'company_id': adminCompany,
        'employees': input['after'] == null ? [managedRow()] : [],
      });
    };
  });
  tearDown(() => f.client.dispose());
  test('loads paginated employee metadata through the authenticated Edge endpoint only', () async {
    final employees = await repo.load();
    expect(employees.single.number, 'F-01');
    expect(employees.single.status, 'invited');
    expect(f.requests, hasLength(2));
    for (final r in f.requests) {
      expect(r.url.path, '/functions/v1/employee-management');
      expect(
        r.headers['Authorization'] ?? r.headers['authorization'],
        startsWith('Bearer '),
      );
      final input = jsonDecode(r.body) as Map;
      expect(input.containsKey('company_id'), isFalse);
      expect(input.containsKey('actor_auth_id'), isFalse);
    }
    expect(jsonDecode(f.requests.last.body)['after'], staffProfile);
  });
  test('employee-only access is denied before any request', () async {
    final denied = SupabaseEmployeeManagementRepository(
      f.client,
      employeeOnlyUser,
      () => true,
      invitationSite,
    );
    await expectLater(denied.load(), throwsA(isA<EmployeeManagementFailure>()));
    expect(f.requests, isEmpty);
  });
  test('old login cannot operate after another login or logout', () async {
    await f.login(generation: 2);
    expect(repo.isCurrent, isFalse);
    await expectLater(
      repo.invite(name: 'Fictif', email: 'fictional@example.test'),
      throwsA(isA<EmployeeManagementFailure>()),
    );
    expect(f.requests, isEmpty);
  });
  test(
    'late account-invalidated response cannot publish employee data',
    () async {
      f.handler = (r) {
        f.current = false;
        return AdminHttpFixture.json({
          'company_id': adminCompany,
          'employees': [managedRow()],
        });
      };
      await expectLater(repo.load(), throwsA(isA<EmployeeManagementFailure>()));
    },
  );
  for (final change in [
    {'company_id': otherAdminCompany},
    {'is_administrator': 'false'},
    {'updated_at': 'invalid'},
    {'id': 'invalid'},
  ]) {
    test(
      'malformed or foreign employee rows fail closed: ${change.keys.single}',
      () async {
        f.handler = (r) => AdminHttpFixture.json({
          'company_id': adminCompany,
          'employees': [
            {...managedRow(), ...change},
          ],
        });
        await expectLater(
          repo.load(),
          throwsA(isA<EmployeeManagementFailure>()),
        );
      },
    );
  }
  test(
    'repeated/out-of-order pagination cannot return partial directory',
    () async {
      f.handler = (r) => AdminHttpFixture.json({
        'company_id': adminCompany,
        'employees': [managedRow()],
      });
      await expectLater(repo.load(), throwsA(isA<EmployeeManagementFailure>()));
    },
  );
  test(
    'invite returns validated private link, no Auth Admin call from Flutter',
    () async {
      f.handler = (r) => AdminHttpFixture.json({
        'profile_id': staffProfile,
        'invitation_url': fictionalLink(),
      });
      expect(
        await repo.invite(name: 'Fictif', email: 'fictional@example.test'),
        fictionalLink(),
      );
      expect(f.requests.single.url.path, '/functions/v1/employee-management');
      expect(jsonDecode(f.requests.single.body)['action'], 'create_invitation');
    },
  );
  test('foreign origin or wrong reissue target is rejected', () async {
    f.handler = (r) => AdminHttpFixture.json({
      'profile_id': staffProfile,
      'invitation_url': fictionalLink(site: 'https://attacker.example.test/'),
    });
    await expectLater(
      repo.reissue(staffProfile),
      throwsA(isA<EmployeeManagementFailure>()),
    );
    f.handler = (r) => AdminHttpFixture.json({
      'profile_id': adminProfile,
      'invitation_url': fictionalLink(),
    });
    await expectLater(
      repo.reissue(staffProfile),
      throwsA(isA<EmployeeManagementFailure>()),
    );
  });
  test('technical provider details and invitation credentials never become error text', () async {
    f.handler = (r) => AdminHttpFixture.json({
      'error': 'PRIVATE ${fictionalLink()}',
      'details': 'PRIVATE JWT',
    }, 503);
    try {
      await repo.load();
      fail('Expected failure');
    } on EmployeeManagementFailure catch (e) {
      expect(e.message, isNot(contains('PRIVATE')));
      expect(e.message, isNot(contains('token_hash')));
    }
  });
  test(
    'server active-session conflict has actionable French feedback',
    () async {
      f.handler = (r) =>
          AdminHttpFixture.json({'error': 'employee_session_active'}, 409);
      await expectLater(
        repo.change({
          'action': 'disable',
          'profile_id': staffProfile,
          'request_id': employeeRequestId(),
        }),
        throwsA(
          isA<EmployeeManagementFailure>().having(
            (e) => e.message,
            'message',
            contains('session de travail'),
          ),
        ),
      );
    },
  );
}
