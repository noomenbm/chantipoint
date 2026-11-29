import 'dart:async';
import 'dart:convert';

import 'package:chantipoint/src/attendance/attendance_models.dart';
import 'package:chantipoint/src/attendance/attendance_operation_transport.dart';
import 'package:chantipoint/src/attendance/monitoring/development_worksite_monitor.dart';
import 'package:chantipoint/src/attendance/monitoring/android_worksite_monitor.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/employee_workflow_fixture.dart';
import 'support/fake_attendance_operation_ports.dart';
import 'support/fake_attendance_request_authority.dart';
import 'support/journal_fixtures.dart';

class _Platform implements WorksiteMonitorPlatform {
  final registrations = <Map<String, Object>?>[];
  final reasons = <String?>[];
  Completer<void>? registering;
  bool fail = false;
  bool available = true;
  @override
  Future<bool> reconcile(
    Map<String, Object>? registration, {
    String? reason,
  }) async {
    registrations.add(registration);
    reasons.add(reason);
    if (fail) throw StateError('Fictional monitoring failure');
    if (registration != null) await registering?.future;
    return available && registration != null && reason == null;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Platform platform;
  late FictionalAttendanceIssuer issuer;
  AttendanceOperationIdentity identity() =>
      AttendanceOperationIdentity(issuer.binding, issuer.generation);
  bool current(AttendanceOperationIdentity id) =>
      id.generation == issuer.generation && id.binding.matches(issuer.binding);
  setUp(() {
    platform = _Platform();
    issuer = FictionalAttendanceIssuer(journalBinding());
  });
  DevelopmentWorksiteMonitor monitor({
    bool enabled = true,
    int radius = 100,
    Future<WorksiteAnchor?> Function(AttendanceOperationIdentity, WorkSession)?
    read,
  }) => DevelopmentWorksiteMonitor(
    platform: platform,
    isCurrent: current,
    enabled: enabled,
    radius: radius,
    readAnchor: read ?? (_, _) async => const WorksiteAnchor(45.5, -73.5, 10),
  );

  test(
    'monitoring is OFF by default and does not touch native services',
    () async {
      final m = DevelopmentWorksiteMonitor(
        platform: platform,
        isCurrent: current,
        readAnchor: (_, _) async => throw StateError('must not read'),
      );
      await m.observe(
        identity(),
        workflowSession(context: 'external_worksite'),
      );
      await m.invalidate();
      await m.close();
      expect(platform.registrations, isEmpty);
    },
  );
  for (final radius in [100, 150]) {
    test(
      'confirmed external worksite registers original anchor at $radius metres',
      () async {
        final m = monitor(radius: radius),
            session = workflowSession(context: 'external_worksite');
        await m.observe(identity(), session);
        await m.observe(identity(), session);
        final registration = platform.registrations
            .whereType<Map<String, Object>>()
            .single;
        expect(registration['radius'], radius);
        expect(registration['latitude'], 45.5);
        expect(registration['owner'], matches(RegExp(r'^[0-9a-f]{64}$')));
        expect(
          jsonEncode(registration),
          isNot(contains(issuer.binding.authUserId)),
        );
        await m.observe(
          identity(),
          workflowSession(context: 'external_worksite', closed: true),
        );
        expect(platform.registrations.last, isNull);
      },
    );
  }
  for (final context in ['factory', 'location_unverified']) {
    test(
      '$context cannot silently become an external monitored session',
      () async {
        final m = monitor(
          read: (_, _) async => throw StateError('must not request location'),
        );
        await m.observe(identity(), workflowSession(context: context));
        expect(platform.registrations.whereType<Map>(), isEmpty);
      },
    );
  }
  test('absent or inaccurate anchor is unavailable, never an exit', () async {
    final m = monitor(
      read: (_, _) async => const WorksiteAnchor(45.5, -73.5, 300),
    );
    await m.observe(identity(), workflowSession(context: 'external_worksite'));
    expect(platform.registrations.whereType<Map>(), isEmpty);
    expect(platform.reasons.last, 'check_in_evidence_unavailable');
  });
  test(
    'logout while anchor is loading cannot register a stale employee',
    () async {
      final pending = Completer<WorksiteAnchor?>();
      final m = monitor(read: (_, _) => pending.future);
      final running = m.observe(
        identity(),
        workflowSession(context: 'external_worksite'),
      );
      await Future<void>.delayed(Duration.zero);
      issuer.relogin();
      await m.invalidate();
      pending.complete(const WorksiteAnchor(45.5, -73.5, 5));
      await running;
      expect(platform.registrations.whereType<Map>(), isEmpty);
    },
  );
  test(
    'unavailable registration retries on a later canonical refresh only',
    () async {
      final m = monitor();
      final session = workflowSession(context: 'external_worksite');
      platform.available = false;
      await m.observe(identity(), session);
      expect(platform.registrations.whereType<Map>(), hasLength(1));
      platform.available = true;
      await m.observe(identity(), session);
      await m.observe(identity(), session);
      expect(platform.registrations.whereType<Map>(), hasLength(2));
    },
  );
  test(
    'checkout during registration queues cleanup after late native completion',
    () async {
      platform.registering = Completer<void>();
      final m = monitor();
      final running = m.observe(
        identity(),
        workflowSession(context: 'external_worksite'),
      );
      await Future<void>.delayed(Duration.zero);
      final closed = m.observe(identity(), null);
      platform.registering!.complete();
      await running;
      await closed;
      expect(platform.registrations.last, isNull);
    },
  );
  test('account, company, deployment and generation changes never reuse a registration', () async {
    final m = monitor();
    await m.observe(identity(), workflowSession(context: 'external_worksite'));
    var previous = platform.registrations.last!['owner'];
    for (final binding in [
      journalBinding(auth: '00000000-0000-4000-8000-000000000044'),
      journalBinding(company: '00000000-0000-4000-8000-000000000044'),
      journalBinding(environment: '00000000-0000-4000-8000-000000000044'),
    ]) {
      await m.invalidate();
      issuer.relogin(asBinding: binding);
      await m.observe(
        identity(),
        workflowSession(context: 'external_worksite'),
      );
      expect(platform.registrations.last!['owner'], isNot(previous));
      previous = platform.registrations.last!['owner'];
    }
    await m.close();
    expect(platform.registrations.last, isNull);
  });
  test(
    'monitoring errors cannot reject canonical attendance settlement',
    () async {
      platform.fail = true;
      final m = monitor();
      await m.observe(
        identity(),
        workflowSession(context: 'external_worksite'),
      );
      await m.close();
      final observations = <WorkSession?>[];
      final f = EmployeeWorkflowFixture(
        onCanonicalSession: (_, session) {
          observations.add(session);
          throw StateError('optional observer');
        },
      );
      addTearDown(f.workflow.dispose);
      await f.workflow.refresh();
      expect(observations, [null]);
      await f.workflow.checkIn();
      expect(f.workflow.canCheckOut, isTrue);
      expect(observations.last?.isActive, isTrue);
      f.invalidate();
      final count = observations.length;
      f.changes.changed();
      expect(observations, hasLength(count));
    },
  );
  test('scoped recovery reads original check-in evidence and rejects stale ownership', () async {
    final authority = FictionalRequestAuthority(issuer);
    final session = workflowSession(context: 'external_worksite');
    bool revoke = false;
    final client = MockClient((r) async {
      expect(r.method, 'GET');
      expect(r.url.queryParameters['work_session_id'], 'eq.${session.id}');
      expect(
        r.url.queryParameters['employee_profile_id'],
        'eq.${issuer.binding.profileId}',
      );
      if (revoke) issuer.relogin();
      return http.Response(
        jsonEncode([
          {
            'work_session_id': session.id,
            'company_id': issuer.binding.companyId,
            'employee_profile_id': issuer.binding.profileId,
            'latitude': 45.5,
            'longitude': -73.5,
            'accuracy_meters': 10,
            'device_observed_at': session.startedAt.toIso8601String(),
          },
        ]),
        200,
      );
    });
    addTearDown(client.close);
    final reader = ScopedWorksiteAnchorReader(authority, client);
    expect((await reader.read(identity(), session))?.latitude, 45.5);
    revoke = true;
    expect(await reader.read(identity(), session), isNull);
  });
  test(
    'Android channel sends evidence only; no credentials or checkout intent',
    () async {
      MethodCall? sent;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(AndroidWorksiteMonitor.channel, (
            call,
          ) async {
            sent = call;
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(AndroidWorksiteMonitor.channel, null),
      );
      await const AndroidWorksiteMonitor().reconcile(
        null,
        reason: 'check_in_evidence_unavailable',
      );
      expect(sent!.method, 'reconcile');
      expect(sent!.arguments, {
        'registration': null,
        'reason': 'check_in_evidence_unavailable',
      });
    },
  );
}
