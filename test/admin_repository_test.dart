import 'package:chantipoint/src/admin/admin_models.dart';
import 'package:chantipoint/src/admin/admin_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/admin_fixture.dart';

void main() {
  late AdminHttpFixture f;
  final month = AdminMonth(2026, 11);
  setUp(() async {
    f = AdminHttpFixture();
    await f.login();
  });
  tearDown(() => f.client.dispose());
  final fails = throwsA(isA<AdminFailure>());

  for (final user in [adminUser, dualAdminUser]) {
    test(
      'administrator reads real REST contract with roles ${user.roles}',
      () async {
        final data = await f.repository(user).loadMonth(month);
        expect(data.employees.single.name, 'Alice Exemple');
        expect(
          data.sessions.single.session.employeeNote,
          'Note privée exemple',
        );
        expect(f.authorizationReads, 2);
        expect(f.requests.every((r) => r.method == 'GET'), isTrue);
        expect(
          f.requests.every(
            (r) => r.url.queryParameters['company_id'] == 'eq.$adminCompany',
          ),
          isTrue,
        );
        final q = f.requests
            .firstWhere((r) => r.url.path.endsWith('/work_sessions'))
            .url
            .queryParameters;
        expect(q['started_at'], 'lt.${month.untilUtc.toIso8601String()}');
        expect(
          q['or'],
          contains(
            'ended_at.gt.${month.fromUtc.toIso8601String()},ended_at.is.null',
          ),
        );
      },
    );
  }
  test(
    'employee-only role denied before any administrator data request',
    () async {
      await expectLater(f.repository(employeeOnlyUser).loadMonth(month), fails);
      expect(f.requests, isEmpty);
    },
  );
  test(
    'missing server administrator role is a denial, not empty success',
    () async {
      f.allow = false;
      await expectLater(f.repository().loadMonth(month), fails);
      expect(f.requests.length, 1);
    },
  );
  test(
    'keyset paging survives server cap lower than requested page size',
    () async {
      f.serverPageCap = 1;
      f.sessions.add(adminSessionRow(2));
      final data = await f.repository().loadMonth(month);
      expect(data.sessions.length, 2);
      expect(
        AttendanceTotals.calculate(month, data.sessions).duration,
        const Duration(hours: 16),
      );
      final pages = f.requests
          .where((r) => r.url.path.endsWith('/work_sessions'))
          .toList();
      expect(pages.length, 3);
      expect(
        pages[1].url.queryParameters['id'],
        'gt.${adminSessionRow()['id']}',
      );
    },
  );
  for (final table in [
    'user_profiles',
    'work_sessions',
    'location_observations',
  ]) {
    test('rejects a foreign company response from $table', () async {
      if (table == 'user_profiles') {
        f.staff.first['company_id'] = otherAdminCompany;
      }
      if (table == 'work_sessions') {
        f.sessions.first['company_id'] = otherAdminCompany;
      }
      if (table == 'location_observations') {
        f.locations.first['company_id'] = otherAdminCompany;
      }
      if (table != 'location_observations') {
        await expectLater(f.repository().loadMonth(month), fails);
      } else {
        final repository = f.repository();
        final snapshot = await repository.loadMonth(month);
        await expectLater(
          repository.loadLocations(snapshot.sessions.single),
          fails,
        );
      }
    });
  }
  test('revocation during load withholds previously fetched data', () async {
    f.handler = (r) {
      if (r.url.path.endsWith('/work_sessions')) f.allow = false;
      return f.respond(r);
    };
    await expectLater(f.repository().loadMonth(month), fails);
  });
  test(
    'a new login invalidates the old repository even for the same user',
    () async {
      final repository = f.repository();
      await f.login(generation: 2);
      expect(repository.isCurrent, isFalse);
      await expectLater(repository.loadMonth(month), fails);
    },
  );
  test(
    'location read checks company, employee and session; excludes raw metadata',
    () async {
      final repository = f.repository();
      final snapshot = await repository.loadMonth(month);
      final locations = await repository.loadLocations(
        snapshot.sessions.single,
      );
      expect(locations.single.accuracyMeters, 18);
      final requests = f.requests.where(
        (r) => r.url.path.endsWith('/location_observations'),
      );
      expect(requests, isNotEmpty);
      for (final r in requests) {
        expect(r.url.queryParameters['company_id'], 'eq.$adminCompany');
        expect(
          r.url.queryParameters['employee_profile_id'],
          'eq.$staffProfile',
        );
        expect(
          r.url.queryParameters['work_session_id'],
          'eq.${adminSessionRow()['id']}',
        );
        expect(
          r.url.queryParameters['select'],
          isNot(contains('raw_metadata')),
        );
      }
    },
  );
  test('a backend error never becomes successful empty data', () async {
    f.handler = (_) =>
        AdminHttpFixture.json({'message': 'private provider details'}, 403);
    await expectLater(f.repository().loadMonth(month), fails);
  });
}
