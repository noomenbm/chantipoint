import 'dart:async';
import 'dart:convert';

import 'package:chantipoint/src/admin/admin_app.dart';
import 'package:chantipoint/src/admin/admin_preferences.dart';
import 'package:chantipoint/src/auth/auth_controller.dart';
import 'package:chantipoint/src/auth/auth_repository.dart';
import 'package:chantipoint/src/auth/authorized_user.dart';
import 'package:chantipoint/src/employees/employee_management_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'employee_management_panel_test.dart' show EmployeesFixture;
import 'employee_management_repository_test.dart' show fictionalLink;
import 'support/admin_fixture.dart';
import 'support/fake_auth_repository.dart';

const _copyLabel = 'Copier le lien d’invitation';

class _Harness {
  final repository = FakeAuthRepository(restoredUser: dualAdminUser);
  late final auth = AuthController(repository);
  final employees = <EmployeesFixture>[];
  final storedWrites = <String?>[];
  String? stored, copied;

  Future<void> show(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1500, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
      repository.events.close();
    });
    await tester.pumpWidget(
      AdminApp(
        auth: auth,
        preferences: AdminPreferences(
          read: () => stored,
          write: (value) {
            stored = value;
            storedWrites.add(value);
          },
        ),
        repositoryFactory: (user, guard) =>
            FakeAdminRepository()..guard = guard,
        employeeRepositoryFactory: (user, guard) {
          final next = EmployeesFixture()..guard = guard;
          employees.add(next);
          return next;
        },
      ),
    );
    await tester.pumpAndSettle();
    await openEmployees(tester);
    await tester.tap(find.text('Ajouter un employé'));
    await tester.pump();
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'Employé fictif');
    await tester.enterText(fields.at(1), 'fictional@example.test');
    await tester.tap(find.text('Préparer l’invitation'));
    await tester.pumpAndSettle();
    expect(find.text(_copyLabel), findsOneWidget);
    expect(copied, isNull);
  }

  Future<void> openEmployees(WidgetTester tester) async {
    await tester.tap(find.text('Employés').first);
    await tester.pumpAndSettle();
  }

  Future<void> revalidate(WidgetTester tester) async {
    await auth.revalidateOnResume(preserveView: true);
    await tester.pumpAndSettle();
  }

  void expectNoDisclosure(WidgetTester tester, List<String> diagnostics) {
    expect(
      find.textContaining('token_hash=', skipOffstage: false),
      findsNothing,
    );
    expect(
      find.textContaining(fictionalLink(), skipOffstage: false),
      findsNothing,
    );
    for (final value in storedWrites.whereType<String>()) {
      // Browser preferences remain limited to filter state, never invitations.
      expect((jsonDecode(value) as Map).keys.toSet(), {
        'owner',
        'year',
        'month',
        'employee',
      });
      expect(value, isNot(contains('token_hash')));
      expect(value, isNot(contains(fictionalLink())));
    }
    expect(diagnostics.join('\n'), isNot(contains('token_hash')));
    expect(diagnostics.join('\n'), isNot(contains(fictionalLink())));
  }
}

void _testWidgets(
  String description,
  Future<void> Function(WidgetTester, List<String>) body,
) {
  testWidgets(description, (tester) async {
    final originalDebugPrint = debugPrint;
    final diagnostics = <String>[];
    try {
      debugPrint = (message, {wrapWidth}) => diagnostics.add(message ?? '');
      await runZoned(
        () => body(tester, diagnostics),
        zoneSpecification: ZoneSpecification(
          print: (self, parent, zone, line) => diagnostics.add(line),
        ),
      );
    } finally {
      debugPrint = originalDebugPrint;
    }
  });
}

void main() {
  _testWidgets(
    'same-user reauthorization retains invitation and explicit copy',
    (tester, diagnostics) async {
      final h = _Harness();
      await h.show(tester);
      final panel = tester.state(find.byType(EmployeeManagementPanel));
      await tester.pump(const Duration(minutes: 2));
      for (var i = 0; i < 3; i++) {
        final pending = Completer<AuthorizedUser?>();
        h.repository.onRestore = () => pending.future;
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();
        expect(h.employees.last.isCurrent, isFalse);
        // Even a callback invoked directly cannot copy during the access check.
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, _copyLabel))
            .onPressed!();
        await tester.pump();
        expect(h.copied, isNull);
        pending.complete(dualAdminUser);
        await tester.pumpAndSettle();
        expect(h.employees, hasLength(i + 2));
        expect(h.employees.last.isCurrent, isTrue);
        expect(tester.state(find.byType(EmployeeManagementPanel)), same(panel));
        expect(find.text(_copyLabel), findsOneWidget);
      }
      h.repository.onRestore = null;
      for (final event in [
        AuthSessionEvent.signedIn,
        AuthSessionEvent.userUpdated,
        AuthSessionEvent.tokenRefreshed,
      ]) {
        h.repository.events.add(event);
        await tester.pumpAndSettle();
        expect(tester.state(find.byType(EmployeeManagementPanel)), same(panel));
        expect(find.text(_copyLabel), findsOneWidget);
      }
      expect(h.employees.fold(0, (n, r) => n + r.invites.length), 1);
      h.expectNoDisclosure(tester, diagnostics);
      await tester.tap(find.text(_copyLabel));
      await tester.pumpAndSettle();
      expect(h.copied, fictionalLink());
      h.expectNoDisclosure(tester, diagnostics);
    },
  );

  _testWidgets('explicit hiding cannot be undone by reauthorization', (
    tester,
    diagnostics,
  ) async {
    final h = _Harness();
    await h.show(tester);
    await tester.tap(find.text('Masquer le lien'));
    await tester.pump();
    await h.revalidate(tester);
    expect(find.text(_copyLabel, skipOffstage: false), findsNothing);
    expect(h.copied, isNull);
    h.expectNoDisclosure(tester, diagnostics);
  });

  _testWidgets(
    'renewal removes the old link even when the response is uncertain',
    (tester, diagnostics) async {
      final h = _Harness();
      await h.show(tester);
      h.employees.last.pendingReissue = Completer<String>();
      await tester.ensureVisible(find.text('Renouveler le lien'));
      await tester.tap(find.text('Renouveler le lien'));
      await tester.pump();
      expect(find.text(_copyLabel), findsNothing);
      h.employees.last.pendingReissue!.completeError(
        Exception('Fictional network failure'),
      );
      await tester.pumpAndSettle();
      await h.revalidate(tester);
      expect(find.text(_copyLabel), findsNothing);
      expect(h.copied, isNull);
      h.expectNoDisclosure(tester, diagnostics);
    },
  );

  _testWidgets('leaving employee management discards its private link', (
    tester,
    diagnostics,
  ) async {
    final h = _Harness();
    await h.show(tester);
    await tester.tap(find.text('Présences').first);
    await tester.pumpAndSettle();
    expect(
      find.byType(EmployeeManagementPanel, skipOffstage: false),
      findsNothing,
    );
    await h.openEmployees(tester);
    expect(find.text(_copyLabel), findsNothing);
    h.expectNoDisclosure(tester, diagnostics);
  });

  _testWidgets(
    'ordinary editing, saving and cancelling do not discard the link',
    (tester, diagnostics) async {
      final h = _Harness();
      await h.show(tester);
      await tester.tap(find.text('Modifier').first);
      await tester.pump();
      expect(find.text(_copyLabel), findsOneWidget);
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();
      expect(find.text(_copyLabel), findsOneWidget);
      await tester.ensureVisible(find.text('Désactiver').first);
      await tester.tap(find.text('Désactiver').first);
      await tester.pump();
      await tester.tap(find.text('Annuler et actualiser'));
      await tester.pumpAndSettle();
      expect(find.text(_copyLabel), findsOneWidget);
      await h.revalidate(tester);
      expect(find.text(_copyLabel), findsOneWidget);
      h.expectNoDisclosure(tester, diagnostics);
    },
  );

  for (final boundary in [
    'logout',
    'session expiry',
    'revocation',
    'role loss',
    'administrator switch',
    'company switch',
  ]) {
    _testWidgets(
      '$boundary cannot expose the previous invitation after returning',
      (tester, diagnostics) async {
        final h = _Harness();
        await h.show(tester);
        final old = h.employees.last;
        final originalPanel = tester.state(
          find.byType(EmployeeManagementPanel),
        );
        switch (boundary) {
          case 'logout':
            await h.auth.signOut();
          case 'session expiry':
            h.repository.terminate(AuthSessionEvent.sessionExpired);
          case 'revocation':
            h.repository.events.add(AuthSessionEvent.accessDenied);
          case 'role loss':
            h.repository.restoredUser = employeeOnlyUser;
            await h.auth.revalidateOnResume(preserveView: true);
          case 'administrator switch':
          case 'company switch':
            h.repository.restoredUser = AuthorizedUser(
              profileId: boundary == 'administrator switch'
                  ? staffProfile
                  : adminProfile,
              companyId: boundary == 'company switch'
                  ? otherAdminCompany
                  : adminCompany,
              displayName: 'Autre administrateur fictif',
              email: 'other@example.test',
              roles: const {AuthorizedRole.administrator},
            );
            await h.auth.revalidateOnResume(preserveView: true);
        }
        expect(old.isCurrent, isFalse);
        // Return before rendering, exercising the gate's synchronous invalidation.
        h.repository.hasSession = true;
        h.repository.restoredUser = dualAdminUser;
        await h.auth.revalidateOnResume(preserveView: true);
        await tester.pumpAndSettle();
        await h.openEmployees(tester);
        expect(
          tester.state(find.byType(EmployeeManagementPanel)),
          isNot(same(originalPanel)),
        );
        expect(find.text(_copyLabel, skipOffstage: false), findsNothing);
        expect(h.copied, isNull);
        h.expectNoDisclosure(tester, diagnostics);
      },
    );
  }
}
