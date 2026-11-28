import 'package:chantipoint/src/admin/admin_models.dart';
import 'package:chantipoint/src/admin/admin_repository.dart';
import 'package:flutter/foundation.dart';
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
        pages.every(
          (r) => r.url.queryParameters['order'] == 'id.asc.nullslast',
        ),
        isTrue,
      );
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
        expect(r.url.queryParameters['order'], 'id.asc.nullslast');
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
  test(
    'an empty attendance month loads successfully with its employees',
    () async {
      f.sessions.clear();
      final data = await f.repository().loadMonth(month);
      expect(data.sessions, isEmpty);
      expect(data.employees, hasLength(1));
      expect(f.authorizationReads, 2);
    },
  );
  test(
    'employee directory loads two employees from the same ascending page',
    () async {
      f.staff.add(
        adminStaffRow(
          id: '10000000-0000-4000-8000-000000000003',
          name: 'Bob Exemple',
        ),
      );
      final data = await f.repository().loadMonth(month);
      expect(data.employees, hasLength(2));
      expect(data.sessions, hasLength(1));
      for (final request in f.requests.where(
        (request) =>
            request.url.queryParameters['select']!.contains('employee_roles:'),
      )) {
        expect(request.url.queryParameters['order'], 'id.asc.nullslast');
      }
    },
  );
  test(
    'employee directory pages through multiple employees to an empty page',
    () async {
      f.staff.add(
        adminStaffRow(
          id: '10000000-0000-4000-8000-000000000003',
          name: 'Bob Exemple',
        ),
      );
      f.serverPageCap = 1;
      final data = await f.repository().loadMonth(month);
      expect(data.employees.map((e) => e.name), [
        'Alice Exemple',
        'Bob Exemple',
      ]);
      final pages = f.requests
          .where(
            (r) =>
                r.url.path.endsWith('/user_profiles') &&
                r.url.queryParameters['select']!.contains('employee_roles:'),
          )
          .toList();
      expect(pages, hasLength(3));
      expect(
        pages.every(
          (r) => r.url.queryParameters['order'] == 'id.asc.nullslast',
        ),
        isTrue,
      );
      expect(pages[1].url.queryParameters['id'], 'gt.$staffProfile');
      expect(
        pages[2].url.queryParameters['id'],
        'gt.10000000-0000-4000-8000-000000000003',
      );
    },
  );
  for (final failure in [
    'company_mismatch',
    'id_not_string',
    'id_invalid',
    'id_not_increasing',
  ]) {
    test('HTTP 200 employee page identifies local $failure without row contents', () async {
      final messages = <String?>[];
      final previous = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) => messages.add(message);
      addTearDown(() => debugPrint = previous);
      switch (failure) {
        case 'company_mismatch':
          f.staff.single['company_id'] = otherAdminCompany;
        case 'id_not_string':
          f.staff.single['id'] = null;
        case 'id_invalid':
          f.staff.single['id'] = 'private-invalid-identifier';
        case 'id_not_increasing':
          f.handler = (request) =>
              request.url.queryParameters['select']!.contains('employee_roles:')
              ? AdminHttpFixture.json(f.staff)
              : f.respond(request);
      }
      await expectLater(f.repository().loadMonth(month), fails);
      expect(messages, [
        'Admin loadMonth stage=employees.request error=_AdminValidationFailure'
            ' reason=pages.$failure point=pages.response'
            ' page=${failure == 'id_not_increasing' ? 2 : 1} row=1',
      ]);
    });
  }
  for (final changeLogin in [false, true]) {
    test('employee page identifies ${changeLogin ? 'login' : 'scope'} change after HTTP 200', () async {
      final messages = <String?>[];
      final previous = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) => messages.add(message);
      addTearDown(() => debugPrint = previous);
      f.handler = (request) {
        if (request.url.queryParameters['select']!.contains(
          'employee_roles:',
        )) {
          if (changeLogin) {
            // setInitialSession replaces the session synchronously before its
            // completed future returns; the page is accepted only afterward.
            f.login(generation: 2);
          } else {
            f.current = false;
          }
        }
        return f.respond(request);
      };
      await expectLater(f.repository().loadMonth(month), fails);
      expect(messages, [
        'Admin loadMonth stage=employees.request error=_AdminValidationFailure'
            ' reason=${changeLogin ? 'session.login_changed' : 'scope.changed'}'
            ' point=pages.after_fetch page=1',
      ]);
    });
  }
  test(
    'PostgREST UTC offsets and microseconds parse without losing precision',
    () async {
      f.sessions.single['started_at'] = '2026-11-10T13:00:00.123456+00:00';
      f.sessions.single['ended_at'] = '2026-11-10T21:00:00.654321+00:00';
      final data = await f.repository().loadMonth(month);
      final session = data.sessions.single.session;
      expect(session.startedAt, DateTime.utc(2026, 11, 10, 13, 0, 0, 123, 456));
      expect(session.endedAt, DateTime.utc(2026, 11, 10, 21, 0, 0, 654, 321));
    },
  );
  test(
    'development diagnostics identify stage and code without provider data',
    () async {
      final messages = <String?>[];
      final previous = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) => messages.add(message);
      addTearDown(() => debugPrint = previous);
      f.handler = (request) => request.url.path.endsWith('/work_sessions')
          ? AdminHttpFixture.json({
              'code': '42501',
              'message': 'private provider details',
              'details': 'private row contents',
              'hint': 'private credential',
            }, 403)
          : f.respond(request);
      await expectLater(f.repository().loadMonth(month), fails);
      expect(messages, [
        'Admin loadMonth stage=sessions.request error=PostgrestException code=42501',
      ]);
    },
  );
}
