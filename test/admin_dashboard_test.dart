import 'dart:async';

import 'package:chantipoint/src/admin/admin_app.dart';
import 'package:chantipoint/src/admin/admin_dashboard.dart';
import 'package:chantipoint/src/admin/admin_models.dart';
import 'package:chantipoint/src/admin/admin_repository.dart';
import 'package:chantipoint/src/attendance/attendance_models.dart';
import 'package:chantipoint/src/auth/auth_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/admin_fixture.dart';
import 'support/fake_auth_repository.dart';

void main() {
  Future<void> size(WidgetTester tester, {double width = 1280}) async {
    tester.view.physicalSize = Size(width, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets(
    'restores dual-role administrator; logout removes administrator content',
    (tester) async {
      await size(tester);
      final auth = FakeAuthRepository(restoredUser: dualAdminUser);
      final data = FakeAdminRepository();
      await tester.pumpWidget(
        AdminApp(
          auth: AuthController(auth),
          repositoryFactory: (user, guard) => data..guard = guard,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Récapitulatif par employé'), findsOneWidget);
      expect(find.text('Alice Exemple'), findsOneWidget);
      await tester.tap(find.byTooltip('Se déconnecter'));
      await tester.pumpAndSettle();
      expect(find.text('Se connecter'), findsOneWidget);
      expect(find.text('Alice Exemple'), findsNothing);
    },
  );
  testWidgets(
    'employee-only login never constructs the administrator repository',
    (tester) async {
      final auth = FakeAuthRepository(restoredUser: employeeOnlyUser);
      var calls = 0;
      await tester.pumpWidget(
        AdminApp(
          auth: AuthController(auth),
          repositoryFactory: (user, guard) {
            calls++;
            return FakeAdminRepository();
          },
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Accès réservé aux administrateurs de votre entreprise.'),
        findsOneWidget,
      );
      expect(calls, 0);
    },
  );
  testWidgets(
    'session restoration without login displays existing French login form',
    (tester) async {
      final auth = FakeAuthRepository(signInUser: adminUser);
      await tester.pumpWidget(
        AdminApp(
          auth: AuthController(auth),
          repositoryFactory: (user, guard) =>
              FakeAdminRepository()..guard = guard,
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Adresse courriel'),
        'admin@example.test',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Mot de passe'),
        'fictional',
      );
      await tester.tap(find.text('Se connecter'));
      await tester.pumpAndSettle();
      expect(auth.signInCount, 1);
      expect(find.text('Récapitulatif par employé'), findsOneWidget);
    },
  );
  testWidgets(
    'month selection, employee filter, session details and staff view work',
    (tester) async {
      await size(tester);
      final data = FakeAdminRepository();
      data.snapshot = AdminSnapshot(
        companyName: 'Entreprise Exemple',
        employees: [
          ...data.snapshot.employees,
          const AdminEmployee(
            id: 'bob',
            name: 'Bob Exemple',
            email: 'bob@example.test',
            status: 'disabled',
          ),
        ],
        sessions: [
          AdminSession(
            employeeId: staffProfile,
            monitoringStatus: 'pending',
            session: WorkSession.fromJson(adminSessionRow()),
          ),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: AdminDashboard(
            user: adminUser,
            repository: data,
            onSignOut: () async {},
            initialMonth: AdminMonth(2026, 11),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('8 h 00'), findsWidgets);
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bob Exemple').last);
      await tester.pumpAndSettle();
      expect(find.text('Aucune session pour cette période.'), findsOneWidget);
      await tester.tap(find.byType(DropdownButtonFormField<int>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Octobre').last);
      await tester.pumpAndSettle();
      expect(
        data.loads,
        2,
      ); // Refreshing with a selected employee must not assert.
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tous les employés').last);
      await tester.pumpAndSettle();
      // Fixture still returns its session so the details controls can be exercised.
      await tester.ensureVisible(find.text('Voir'));
      await tester.tap(find.text('Voir'));
      await tester.pumpAndSettle();
      expect(find.text('Note privée exemple'), findsOneWidget);
      expect(find.text('Chantier Exemple'), findsOneWidget);
      expect(find.text('Aucune observation disponible.'), findsOneWidget);
      await tester.tap(find.text('Retour aux présences'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Employés').first);
      await tester.pumpAndSettle();
      expect(find.text('bob@example.test'), findsOneWidget);
      expect(find.text('Désactivé'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'responsive narrow screen supports loading, error, retry and empty state',
    (tester) async {
      await size(tester, width: 400);
      final data = FakeAdminRepository();
      final pending = Completer<AdminSnapshot>();
      data.handler = (_) => pending.future;
      await tester.pumpWidget(
        MaterialApp(
          home: AdminDashboard(
            user: adminUser,
            repository: data,
            onSignOut: () async {},
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      pending.completeError(const AdminFailure());
      await tester.pumpAndSettle();
      expect(find.text(const AdminFailure().message), findsOneWidget);
      data.handler = null;
      await tester.tap(find.text('Réessayer'));
      await tester.pumpAndSettle();
      expect(find.text('Aucune session pour cette période.'), findsOneWidget);
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('late data cannot reappear after logout', (tester) async {
    final auth = FakeAuthRepository(restoredUser: adminUser);
    final pending = Completer<AdminSnapshot>();
    final data = FakeAdminRepository()..handler = (_) => pending.future;
    await tester.pumpWidget(
      AdminApp(
        auth: AuthController(auth),
        repositoryFactory: (user, guard) => data..guard = guard,
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.tap(find.byTooltip('Se déconnecter'));
    await tester.pumpAndSettle();
    pending.complete(data.snapshot);
    await tester.pumpAndSettle();
    expect(find.text('Se connecter'), findsOneWidget);
    expect(find.text('Alice Exemple'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
