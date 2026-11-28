// Fictional attendance fixture; standalone Save is covered by the integrated coordinator tests.
import 'dart:async';

import 'package:chantipoint/src/attendance/attendance_operation_transport.dart';
import 'package:chantipoint/src/attendance/attendance_v2_requests.dart';
import 'package:chantipoint/src/attendance/journal/journal_json.dart';
import 'package:chantipoint/src/attendance/journal/journal_record.dart';
import 'package:chantipoint/src/ui/employee_attendance_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/employee_workflow_fixture.dart';
import 'support/journal_fixtures.dart';

final noteField = find.byKey(const ValueKey('active-session-note'));
Future<void> mount(WidgetTester tester, EmployeeWorkflowFixture f) async {
  await tester.pumpWidget(
    MaterialApp(home: EmployeeAttendanceScreen(workflow: f.workflow)),
  );
  await tester.pumpAndSettle();
}

Future<void> checkout(WidgetTester tester) async {
  await tester.ensureVisible(find.text('Pointer une sortie'));
  await tester.tap(find.text('Pointer une sortie'));
  await tester.pumpAndSettle();
}

void main() {
  late EmployeeWorkflowFixture f;
  setUp(() {
    f = EmployeeWorkflowFixture();
    f.setActive(workflowSession());
    f.operations.canonical.result = workflowSession(closed: true);
  });
  tearDown(() => f.workflow.dispose());
  testWidgets('single editable canonical field, no technical modes', (
    tester,
  ) async {
    await mount(tester, f);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.byType(RadioListTile<CheckoutNoteAction>), findsNothing);
    expect(
      tester.widget<TextField>(noteField).controller!.text,
      'Note canonique fictive',
    );
    expect(tester.widget<TextField>(noteField).enabled, isTrue);
    expect(
      find.text('Enregistrer la note'),
      findsNothing,
    ); // No coordinator in this fixture.
    expect(f.operations.transport.calls, isEmpty);
  });
  for (final action in CheckoutNoteAction.values) {
    testWidgets('checkout derives ${action.name} from the single field', (
      tester,
    ) async {
      await mount(tester, f);
      final draft = action == CheckoutNoteAction.clear
          ? ''
          : '  Travail termin\u00e9.  ';
      if (action != CheckoutNoteAction.preserve) {
        await tester.enterText(noteField, draft);
      }
      await checkout(tester);
      final p = f.operations.transport.calls.single.command.parameters;
      expect(p['p_note_action'], action.name);
      expect(
        p['p_employee_note'],
        action == CheckoutNoteAction.replace ? draft : null,
      );
      expect(f.operations.record!.phase, JournalPhase.empty);
      expect(f.workflow.canCheckIn, isTrue);
      expect(find.text('Terminer la v\u00e9rification'), findsNothing);
      expect(f.location.calls, 1);
    });
  }
  testWidgets('invalid draft stays editable and checkout cannot persist it', (
    tester,
  ) async {
    await mount(tester, f);
    final draft = 'e\u0301' * 501;
    await tester.enterText(noteField, draft);
    await checkout(tester);
    expect(f.operations.transport.calls, isEmpty);
    expect(tester.widget<TextField>(noteField).controller!.text, draft);
    expect(tester.widget<TextField>(noteField).enabled, isTrue);
    await tester.enterText(noteField, 'corrected');
    await checkout(tester);
    expect(f.operations.transport.calls, hasLength(1));
  });
  testWidgets('authorization change clears private draft', (tester) async {
    await mount(tester, f);
    await tester.enterText(noteField, 'private draft');
    f.invalidate();
    await tester.pumpAndSettle();
    expect(find.text('private draft'), findsNothing);
    expect(noteField, findsNothing);
    expect(f.operations.transport.calls, isEmpty);
  });
  testWidgets('session change does not carry a previous draft', (tester) async {
    await mount(tester, f);
    await tester.enterText(noteField, 'first draft');
    f.setActive(workflowSession(id: journalOtherId, note: 'other canonical'));
    await f.workflow.refresh();
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(noteField).controller!.text,
      'other canonical',
    );
    expect(f.operations.transport.calls, isEmpty);
  });
  testWidgets('submitted checkout freezes text and double tap sends once', (
    tester,
  ) async {
    await mount(tester, f);
    await tester.enterText(noteField, 'exact draft');
    final response = Completer<AttendanceTransportReply>();
    f.operations.transport.onDispatch = (_, _) => response.future;
    await tester.ensureVisible(find.text('Pointer une sortie'));
    await tester.tap(find.text('Pointer une sortie'));
    await tester.tap(find.text('Pointer une sortie'));
    await tester.pump();
    expect(f.workflow.canCheckOut, isFalse);
    final call = f.operations.transport.calls.single;
    expect(call.command.parameters['p_employee_note'], 'exact draft');
    response.complete(
      AttendanceTransportReply.acknowledged(
        JournalJson.encode(journalReceipt(call.command)),
      ),
    );
    await tester.pumpAndSettle();
    expect(f.operations.transport.calls, hasLength(1));
    expect(f.operations.record!.phase, JournalPhase.empty);
  });
  testWidgets('compact keyboard can reach the single note and checkout', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = const FakeViewPadding(bottom: 240);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    await mount(tester, f);
    await tester.ensureVisible(noteField);
    await tester.enterText(noteField, '\u00e9' * 1000);
    await tester.pump();
    expect(
      tester.widget<TextField>(noteField).controller!.text.runes.length,
      1000,
    );
    await tester.ensureVisible(find.text('Pointer une sortie'));
    expect(tester.takeException(), isNull);
  });
}
