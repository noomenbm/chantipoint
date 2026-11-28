// Fictional auth, HTTP and storage only. No hosted account or attendance writes.
import 'package:chantipoint/src/attendance/attendance_operation_transport.dart';
import 'package:chantipoint/src/attendance/employee_attendance_workflow.dart';
import 'package:chantipoint/src/attendance/integration/attendance_integration_guard.dart';
import 'package:chantipoint/src/attendance/integration/pilot_attendance_authority.dart';
import 'package:chantipoint/src/attendance/journal/journal_command.dart';
import 'package:chantipoint/src/attendance/journal/journal_record.dart';
import 'package:flutter_test/flutter_test.dart';

import 'normal_attendance_integration_test.dart' show Harness;
import 'support/journal_fixtures.dart';

class Installation implements PilotInstallationEvidence {
  JournalBinding? owner;
  int initialized = 0, verified = 0;
  bool broken = false;
  Future<void> Function()? during;
  @override
  Future<void> ensure(JournalBinding binding) async {
    initialized++;
    await during?.call();
    if (broken || (owner != null && !owner!.matches(binding))) {
      throw StateError('fixture retained evidence');
    }
    owner ??= binding;
  }

  @override
  Future<void> verify(JournalBinding binding) async {
    verified++;
    if (broken || owner?.matches(binding) != true) {
      throw StateError('fixture wrong owner');
    }
  }
}

void main() {
  test('capability precedes initialization; routine admission verifies without reinitializing', () async {
    final installation = Installation();
    var capabilities = 0;
    final identity = AttendanceOperationIdentity(journalBinding(), 1);
    final authority = PilotAttendanceAuthority(
      installation: installation,
      isCurrent: (i) => identical(i, identity),
      requireCapability: (_) async {
        if (capabilities == 0) expect(installation.initialized, 0);
        capabilities++;
      },
    );
    expect(authority.isApproved(identity), isFalse);
    await authority.verify(identity);
    expect(authority.isApproved(identity), isTrue);
    await authority.verify(identity);
    expect(installation.initialized, 1);
    expect(installation.verified, 2);
    expect(capabilities, 2);
  });
  for (final reason in ['gate', 'epoch', 'offline', 'disabled employee']) {
    test('$reason cannot initialize native storage', () async {
      final installation = Installation();
      final identity = AttendanceOperationIdentity(journalBinding(), 1);
      final authority = PilotAttendanceAuthority(
        installation: installation,
        isCurrent: (_) => reason != 'disabled employee',
        requireCapability: (_) async => throw StateError('fixture unavailable'),
      );
      await expectLater(
        authority.verify(identity),
        throwsA(isA<AttendanceIntegrationFailure>()),
      );
      expect(installation.initialized, 0);
      expect(authority.isApproved(identity), isFalse);
    });
  }
  test('logout or newer admission during initialization cannot approve the old login', () async {
    final installation = Installation();
    var current = AttendanceOperationIdentity(journalBinding(), 1);
    final authority = PilotAttendanceAuthority(
      installation: installation,
      isCurrent: (i) => identical(i, current),
      requireCapability: (_) async {},
    );
    installation.during = () async {
      current = AttendanceOperationIdentity(journalBinding(), 2);
    };
    final old = current;
    await expectLater(
      authority.verify(old),
      throwsA(isA<AttendanceIntegrationFailure>()),
    );
    expect(authority.isApproved(old), isFalse);
    expect(authority.isApproved(current), isFalse);
  });
  test(
    'another account/company cannot adopt a retained installation',
    () async {
      final installation = Installation()..owner = journalBinding();
      final other = AttendanceOperationIdentity(
        journalBinding(auth: journalOtherId),
        2,
      );
      final authority = PilotAttendanceAuthority(
        installation: installation,
        isCurrent: (_) => true,
        requireCapability: (_) async {},
      );
      await expectLater(
        authority.verify(other),
        throwsA(isA<AttendanceIntegrationFailure>()),
      );
      expect(installation.owner!.matches(journalBinding()), isTrue);
      expect(authority.isApproved(other), isFalse);
    },
  );

  group('normal pilot composition', () {
    late Harness h;
    setUp(() => h = Harness());
    tearDown(() => h.close());
    for (final active in [false, true]) {
      test(
        'normal pilot login selects ${active ? "existing active session" : "no session"} without signing',
        () async {
          final installation = Installation();
          await h.start(pilotInstallation: installation);
          h.active = active;
          await h.workflow.initialize();
          expect(h.workflow.state.status, EmployeeAttendanceStatus.ready);
          expect(h.workflow.canCheckIn, !active);
          expect(h.workflow.canCheckOut, active);
          expect(installation.initialized, 1);
          expect(h.requests.where((r) => r.method == 'POST'), isEmpty);
        },
      );
    }
    test('normal pilot check-in, note, checkout and restart preserve existing contracts', () async {
      final installation = Installation();
      await h.start(pilotInstallation: installation);
      await h.workflow.initialize();
      await h.workflow.checkIn(siteDescription: 'Atelier fictif');
      await h.workflow.saveNote('Travail terminé.');
      await h.workflow.checkOut();
      expect(h.workflow.canCheckIn, isTrue);
      expect(h.description, 'Atelier fictif');
      expect(h.note, 'Travail terminé.');
      expect(h.requests.where((r) => r.method == 'POST'), hasLength(3));
      final bytes = h.operations.disk.snapshot(journalBinding());
      await h.composition.close();
      await h.start(pilotInstallation: installation);
      await h.workflow.initialize();
      expect(h.workflow.canCheckIn, isTrue);
      expect(h.operations.disk.snapshot(journalBinding()), bytes);
      expect(h.requests.where((r) => r.method == 'POST'), hasLength(3));
    });
    test(
      'pending command remains byte-identical with no automatic POST',
      () async {
        final installation = Installation();
        h.operations.inject(recordAt(JournalPhase.uncertain));
        final bytes = h.operations.disk.snapshot(journalBinding());
        await h.start(pilotInstallation: installation);
        await h.workflow.initialize();
        expect(h.workflow.canCheckIn, isFalse);
        expect(h.operations.disk.snapshot(journalBinding()), bytes);
        expect(h.requests.where((r) => r.method == 'POST'), isEmpty);
      },
    );
    test(
      'wrong deployment gate denies pilot before initialization or GPS',
      () async {
        final installation = Installation();
        h.capabilityGate = 1;
        await h.start(pilotInstallation: installation);
        await h.workflow.initialize();
        expect(installation.initialized, 0);
        expect(h.workflow.canCheckIn, isFalse);
        expect(h.location.calls, 0);
        expect(h.requests.where((r) => r.method == 'POST'), isEmpty);
      },
    );
  });
}
