// Fictional in-memory journals and auth only. No hosted or device writes.
import 'dart:async';

import 'package:chantipoint/src/attendance/attendance_operation_coordinator.dart';
import 'package:chantipoint/src/attendance/employee_attendance_workflow.dart';
import 'package:chantipoint/src/attendance/journal/journal_command.dart';
import 'package:chantipoint/src/attendance/journal/journal_json.dart';
import 'package:chantipoint/src/attendance/journal/journal_record.dart';
import 'package:chantipoint/src/attendance/journal/journal_verifier.dart';
import 'package:chantipoint/src/ui/employee_attendance_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/employee_workflow_fixture.dart';
import 'support/journal_fixtures.dart';

class _Verifier implements JournalVerifier {
  int calls = 0;
  JournalIssue? issue;
  Future<void> Function()? during;
  @override
  Future<JournalIssue?> verify(JournalBinding binding, List<int> bytes) async {
    calls++;
    await during?.call();
    return issue;
  }
}

void main() {
  late EmployeeWorkflowFixture f;
  late _Verifier verifier;
  setUp(() {
    verifier = _Verifier();
    f = EmployeeWorkflowFixture(verifier: verifier);
  });
  tearDown(() => f.workflow.dispose());

  JournalRecord checkpoint() => JournalRecord.fromJson({
    ...JournalRecord.absent(f.operations.binding).toJson(),
    'revision': 1,
  });

  EmployeeAttendanceWorkflow restart() {
    final workflow = EmployeeAttendanceWorkflow(
      issueContext: f.operations.issuer.context,
      authorizationChanges: f.changes,
      activeSessions: f.active,
      capture: f.capture,
      coordinator: AttendanceOperationCoordinator(
        storage: f.operations.storage,
        transport: f.operations.transport,
        canonical: f.operations.canonical,
        verifier: verifier,
      ),
    );
    addTearDown(workflow.dispose);
    return workflow;
  }

  test(
    'empty checkpoint is verified once before the single active read',
    () async {
      f.operations.inject(checkpoint());
      final bytes = f.operations.disk.snapshot(f.operations.binding)!;
      await f.workflow.initialize();
      expect(f.workflow.canCheckIn, isTrue);
      expect(verifier.calls, 1);
      expect(f.active.calls, hasLength(1));
      expect(f.operations.disk.snapshot(f.operations.binding), bytes);
      expect(f.operations.storage.attempts, isEmpty);
      expect(f.operations.transport.calls, isEmpty);
      expect(f.keys.calls, 0);
      expect(f.location.calls, 0);
      await f.workflow.initialize();
      expect(f.active.calls, hasLength(1));
      await f.workflow.refresh();
      expect(verifier.calls, 1);
      expect(f.active.calls, hasLength(2));
    },
  );

  test(
    'absent storage retains existing authorized selection semantics',
    () async {
      await f.workflow.initialize();
      expect(f.workflow.canCheckIn, isTrue);
      expect(verifier.calls, 0);
      expect(f.operations.storage.attempts, isEmpty);
      expect(f.operations.transport.calls, isEmpty);
    },
  );

  for (final closed in [false, true]) {
    test('cold restart after completed ${closed ? "checkout" : "check-in"} '
        'restores selection without another submission', () async {
      await f.workflow.initialize();
      await f.workflow.checkIn(siteDescription: 'Atelier fictif');
      if (closed) {
        f.operations.canonical.result = workflowSession(closed: true);
        await f.workflow.checkOut();
      }
      final bytes = f.operations.disk.snapshot(f.operations.binding)!;
      final attempts = f.operations.storage.attempts.length;
      final reads = f.active.calls.length;
      final writes = f.operations.transport.calls.length;
      for (var i = 0; i < 2; i++) {
        final workflow = restart();
        await workflow.initialize();
        expect(workflow.state.status, EmployeeAttendanceStatus.ready);
        expect(workflow.canCheckIn, closed);
        expect(workflow.canCheckOut, !closed);
      }
      expect(verifier.calls, 2);
      expect(f.active.calls.length, reads + 2);
      expect(f.operations.transport.calls.length, writes);
      expect(f.operations.storage.attempts.length, attempts);
      expect(f.operations.disk.snapshot(f.operations.binding), bytes);
      expect(f.keys.calls, writes);
      expect(f.location.calls, writes);
    });
  }

  test(
    'verification failure stays blocked, with no automatic retry loop',
    () async {
      f.operations.inject(checkpoint());
      verifier.issue = JournalIssue.synchronizationFailure;
      await f.workflow.initialize();
      expect(
        f.workflow.state.status,
        EmployeeAttendanceStatus.consumptionUnresolved,
      );
      expect(f.workflow.canCheckIn, isFalse);
      expect(f.active.calls, isEmpty);
      await f.workflow.initialize();
      await f.workflow.refresh();
      expect(verifier.calls, 1);
      expect(f.workflow.state.recovery, AttendanceRecoveryAction.recoverEmpty);
      verifier.issue = null;
      await f.workflow.recover();
      expect(f.workflow.canCheckIn, isTrue);
      expect(verifier.calls, 2);
      expect(f.operations.transport.calls, isEmpty);
    },
  );

  test('changed bytes during verification cannot enable attendance', () async {
    final original = checkpoint();
    f.operations.inject(original);
    verifier.during = () async => f.operations.inject(
      JournalRecord.fromJson({...original.toJson(), 'revision': 2}),
    );
    await f.workflow.initialize();
    expect(f.workflow.canCheckIn, isFalse);
    expect(f.active.calls, isEmpty);
    expect(f.operations.record!.revision, 2);
    expect(f.operations.storage.attempts, isEmpty);
    expect(f.operations.transport.calls, isEmpty);
  });

  test(
    'logout during native verification cannot publish a selection',
    () async {
      f.operations.inject(checkpoint());
      verifier.during = () async => f.invalidate();
      await f.workflow.initialize();
      expect(f.workflow.canCheckIn, isFalse);
      expect(f.workflow.state.session, isNull);
      expect(f.active.calls, isEmpty);
      expect(f.operations.transport.calls, isEmpty);
      expect(f.contexts.every((c) => c.releaseCalls == 1), isTrue);
    },
  );

  test(
    'actions remain excluded while startup verification is pending',
    () async {
      f.operations.inject(checkpoint());
      final entered = Completer<void>(), finish = Completer<void>();
      verifier.during = () async {
        entered.complete();
        await finish.future;
      };
      final startup = f.workflow.initialize();
      await entered.future;
      await f.workflow.initialize();
      await f.workflow.checkIn();
      await f.workflow.refresh();
      expect(f.workflow.isBusy, isTrue);
      expect(f.keys.calls, 0);
      expect(f.active.calls, isEmpty);
      finish.complete();
      await startup;
      expect(f.workflow.canCheckIn, isTrue);
      expect(verifier.calls, 1);
    },
  );

  for (final phase in [
    JournalPhase.prepared,
    JournalPhase.mayHaveSent,
    JournalPhase.uncertain,
    JournalPhase.confirmed,
    JournalPhase.blocked,
  ]) {
    test(
      'startup never auto-recovers retained ${phase.name} commands',
      () async {
        f.operations.inject(recordAt(phase));
        final bytes = f.operations.disk.snapshot(f.operations.binding)!;
        await f.workflow.initialize();
        expect(f.workflow.canCheckIn, isFalse);
        expect(f.workflow.canCheckOut, isFalse);
        expect(f.operations.disk.snapshot(f.operations.binding), bytes);
        expect(f.operations.storage.attempts, isEmpty);
        expect(f.operations.transport.calls, isEmpty);
        expect(verifier.calls, 0);
        expect(f.active.calls, isEmpty);
      },
    );
  }

  test('corrupt journal bytes remain untouched and blocked', () async {
    f.operations.disk.inject(f.operations.binding, [1, 2, 3]);
    await f.workflow.initialize();
    expect(f.workflow.state.status, EmployeeAttendanceStatus.blocked);
    expect(f.operations.disk.snapshot(f.operations.binding), [1, 2, 3]);
    expect(f.operations.storage.attempts, isEmpty);
    expect(verifier.calls, 0);
    expect(f.operations.transport.calls, isEmpty);
  });

  test('missing native verifier cannot authorize a checkpoint', () async {
    final noVerifier = EmployeeWorkflowFixture();
    addTearDown(noVerifier.workflow.dispose);
    noVerifier.operations.inject(recordAt(JournalPhase.empty));
    await noVerifier.workflow.initialize();
    expect(noVerifier.workflow.canCheckIn, isFalse);
    expect(noVerifier.active.calls, isEmpty);
    expect(noVerifier.operations.transport.calls, isEmpty);
  });

  test(
    'unavailable canonical selection cannot imply no active session',
    () async {
      f.operations.inject(checkpoint());
      f.active.onRead = () async =>
          throw StateError('fictional unavailable read');
      await f.workflow.initialize();
      expect(verifier.calls, 1);
      expect(f.workflow.canCheckIn, isFalse);
      expect(f.workflow.canCheckOut, isFalse);
      await f.workflow.refresh();
      expect(verifier.calls, 1);
      expect(f.operations.transport.calls, isEmpty);
    },
  );

  testWidgets('screen starts an empty checkpoint without a technical button', (
    tester,
  ) async {
    f.operations.inject(checkpoint());
    await tester.pumpWidget(
      MaterialApp(home: EmployeeAttendanceScreen(workflow: f.workflow)),
    );
    await tester.pumpAndSettle();
    expect(f.workflow.canCheckIn, isTrue);
    expect(
      find.text('Réessayer la vérification sur cet appareil'),
      findsNothing,
    );
    expect(find.text('Terminer la vérification'), findsNothing);
    expect(find.text('Lieu de travail (facultatif)'), findsOneWidget);
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey('worksite-description')),
    );
    expect(
      field.decoration!.floatingLabelBehavior,
      FloatingLabelBehavior.always,
    );
    expect(
      field.decoration!.hintText,
      'Chantier rue Principale, atelier JMService, etc.',
    );
    expect(verifier.calls, 1);
    expect(f.operations.transport.calls, isEmpty);
  });
}
