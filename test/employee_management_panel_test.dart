import 'dart:async';

import 'package:chantipoint/src/employees/employee_management_panel.dart';
import 'package:chantipoint/src/employees/employee_management_repository.dart';
import 'package:chantipoint/src/admin/admin_dashboard.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'employee_management_repository_test.dart' show fictionalLink;
import 'support/admin_fixture.dart';

const activeId = '80000000-0000-4000-8000-000000000001';
const invitedId = '80000000-0000-4000-8000-000000000002';

class EmployeesFixture implements EmployeeManagementRepository {
  bool current = true, failChange = false;
  bool Function()? guard;
  final changes = <Map<String, Object?>>[];
  final invites = <List<String?>>[];
  Completer<String>? pendingInvite;
  Completer<String>? pendingReissue;
  @override
  bool get isCurrent => current && (guard?.call() ?? true);
  @override
  Future<List<ManagedEmployee>> load() async => const [
    ManagedEmployee(
      id: '80000000-0000-4000-8000-000000000003',
      name: 'Admin fictif',
      email: 'admin@example.test',
      status: 'active',
      updatedAt: '2026-11-29T10:00:00Z',
      isAdministrator: true,
    ),
    ManagedEmployee(
      id: activeId,
      name: 'Employé actif',
      email: 'active@example.test',
      status: 'active',
      updatedAt: '2026-11-29T10:00:00Z',
    ),
    ManagedEmployee(
      id: invitedId,
      name: 'Employé invité',
      email: 'invite@example.test',
      status: 'invited',
      updatedAt: '2026-11-29T10:00:00Z',
      managedInvitation: true,
    ),
    ManagedEmployee(
      id: '80000000-0000-4000-8000-000000000004',
      name: 'Employé désactivé',
      email: 'disabled@example.test',
      status: 'disabled',
      updatedAt: '2026-11-29T10:00:00Z',
    ),
  ];
  @override
  Future<void> change(Map<String, Object?> request) async {
    changes.add(Map.of(request));
    if (failChange) throw const EmployeeManagementFailure();
  }

  @override
  Future<String> invite({
    required String name,
    required String email,
    String? number,
  }) async {
    invites.add([name, email, number]);
    return pendingInvite?.future ?? fictionalLink();
  }

  @override
  Future<String> reissue(String profileId) async {
    expect(profileId, invitedId);
    return pendingReissue?.future ?? fictionalLink();
  }
}

void main() {
  testWidgets(
    'existing dashboard navigation exposes management without reloading attendance',
    (tester) async {
      final attendance = FakeAdminRepository(), employees = EmployeesFixture();
      tester.view.physicalSize = const Size(1500, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: AdminDashboard(
            user: dualAdminUser,
            repository: attendance,
            employeeRepository: employees,
            onSignOut: () async {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Employés').first);
      await tester.pumpAndSettle();
      expect(find.text('Ajouter un employé'), findsOneWidget);
      await tester.tap(find.text('Présences').first);
      await tester.pumpAndSettle();
      expect(find.text('Exporter Excel'), findsOneWidget);
      expect(attendance.loads, 1);
    },
  );
  Future<void> show(WidgetTester tester, EmployeesFixture repo) async {
    tester.view.physicalSize = const Size(1500, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: EmployeeManagementPanel(repository: repo),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.byWidgetPredicate(
    (w) => w is TextField && w.decoration?.labelText == label,
  );
  testWidgets(
    'French directory displays statuses and protects administrator accounts',
    (tester) async {
      await show(tester, EmployeesFixture());
      expect(find.text('Administrateur — compte protégé'), findsOneWidget);
      expect(find.text('Invité'), findsOneWidget);
      expect(find.text('Désactivé'), findsOneWidget);
      expect(find.text('Modifier'), findsNWidgets(3));
    },
  );
  testWidgets(
    'administrator creates employee and copies private link only on an explicit click',
    (tester) async {
      final repo = EmployeesFixture();
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await show(tester, repo);
      await tester.tap(find.text('Ajouter un employé'));
      await tester.pump();
      await tester.enterText(field('Nom complet'), 'Employé fictif');
      await tester.enterText(field('Courriel'), 'fictional@example.test');
      await tester.enterText(field('Numéro d’employé (facultatif)'), 'F-01');
      await tester.tap(find.text('Préparer l’invitation'));
      await tester.pumpAndSettle();
      expect(repo.invites.single, [
        'Employé fictif',
        'fictional@example.test',
        'F-01',
      ]);
      expect(copied, isNull);
      expect(find.textContaining('token_hash='), findsNothing);
      await tester.tap(find.text('Copier le lien d’invitation'));
      await tester.pumpAndSettle();
      expect(copied, fictionalLink());
    },
  );
  testWidgets(
    'disable needs confirmation and retry retains the exact idempotency key',
    (tester) async {
      final repo = EmployeesFixture()..failChange = true;
      await show(tester, repo);
      await tester.tap(find.text('Désactiver').first);
      await tester.pump();
      expect(repo.changes, isEmpty);
      expect(find.textContaining('aucune session'), findsOneWidget);
      await tester.tap(find.text('Confirmer'));
      await tester.pumpAndSettle();
      expect(repo.changes, hasLength(1));
      repo.failChange = false;
      await tester.tap(find.text('Confirmer'));
      await tester.pumpAndSettle();
      expect(repo.changes, hasLength(2));
      expect(repo.changes.first, repo.changes.last);
      expect(repo.changes.first['profile_id'], activeId);
    },
  );
  testWidgets(
    'reactivation needs confirmation and sends no role or company assignment',
    (tester) async {
      final repo = EmployeesFixture();
      await show(tester, repo);
      await tester.tap(find.text('Réactiver'));
      await tester.pump();
      expect(repo.changes, isEmpty);
      await tester.tap(find.text('Confirmer'));
      await tester.pumpAndSettle();
      expect(repo.changes.single['action'], 'reactivate');
      expect(repo.changes.single.keys.toSet(), {
        'action',
        'profile_id',
        'request_id',
      });
    },
  );
  testWidgets(
    'basic profile editing preserves login email and uses version guard',
    (tester) async {
      final repo = EmployeesFixture();
      await show(tester, repo);
      await tester.tap(find.text('Modifier').first);
      await tester.pump();
      expect(tester.widget<TextField>(field('Courriel')).enabled, isFalse);
      await tester.enterText(field('Nom complet'), 'Nouveau nom fictif');
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();
      expect(repo.changes.single['display_name'], 'Nouveau nom fictif');
      expect(
        repo.changes.single['expected_updated_at'],
        '2026-11-29T10:00:00Z',
      );
      expect(repo.changes.single.containsKey('email'), isFalse);
    },
  );
  testWidgets(
    'late invitation response from invalidated account never exposes a copy link',
    (tester) async {
      final old = EmployeesFixture()..pendingInvite = Completer<String>();
      await show(tester, old);
      await tester.tap(find.text('Ajouter un employé'));
      await tester.pump();
      await tester.enterText(field('Nom complet'), 'Fictif');
      await tester.enterText(field('Courriel'), 'fictional@example.test');
      await tester.tap(find.text('Préparer l’invitation'));
      await tester.pump();
      old.current = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: EmployeeManagementPanel(repository: EmployeesFixture()),
            ),
          ),
        ),
      );
      old.pendingInvite!.complete(fictionalLink());
      await tester.pumpAndSettle();
      expect(find.text('Copier le lien d’invitation'), findsNothing);
    },
  );
}
