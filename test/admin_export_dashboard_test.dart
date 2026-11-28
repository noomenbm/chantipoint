import 'dart:async';

import 'package:chantipoint/src/admin/admin_app.dart';
import 'package:chantipoint/src/admin/admin_dashboard.dart';
import 'package:chantipoint/src/admin/admin_excel.dart';
import 'package:chantipoint/src/admin/admin_models.dart';
import 'package:chantipoint/src/admin/admin_preferences.dart';
import 'package:chantipoint/src/attendance/attendance_models.dart';
import 'package:chantipoint/src/auth/auth_controller.dart';
import 'package:excel/excel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/admin_fixture.dart';
import 'support/fake_auth_repository.dart';

void main() {
  String? stored;
  late AdminPreferences prefs;
  setUp(() {
    stored = null;
    prefs = AdminPreferences(
      read: () => stored,
      write: (value) => stored = value,
    );
  });
  Future<void> size(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  AdminSnapshot october(FakeAdminRepository data, {int rows = 1}) =>
      AdminSnapshot(
        companyName: data.snapshot.companyName,
        employees: data.snapshot.employees,
        sessions: [
          for (var i = 1; i <= rows; i++)
            AdminSession(
              employeeId: staffProfile,
              monitoringStatus: 'not_applicable',
              session: WorkSession.fromJson({
                ...adminSessionRow(i),
                'started_at': '2026-10-25T12:00:00Z',
                'ended_at': '2026-10-25T12:07:40Z',
              }),
            ),
        ],
      );

  testWidgets(
    'Excel button refreshes all authorized data using restored filters',
    (tester) async {
      await size(tester);
      prefs.save(adminUser, AdminMonth(2026, 10), staffProfile);
      final data = FakeAdminRepository();
      data.snapshot = october(data);
      final months = <AdminMonth>[];
      data.handler = (month) async {
        months.add(month);
        return data.snapshot;
      };
      AdminWorkbook? downloaded;
      await tester.pumpWidget(
        MaterialApp(
          home: AdminDashboard(
            user: adminUser,
            repository: data,
            preferences: prefs,
            onSignOut: () async {},
            onDownload: (report) => downloaded = report,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Octobre'), findsOneWidget);
      data.snapshot = october(data, rows: 3); // A fresh export must read again.
      await tester.tap(find.text('Exporter Excel'));
      await tester.pumpAndSettle();
      expect(data.loads, 2);
      expect(months.every((m) => m.year == 2026 && m.month == 10), isTrue);
      expect(downloaded!.filename, 'ChantiPoint-presences-2026-10.xlsx');
      final book = Excel.decodeBytes(downloaded!.bytes);
      expect(
        (book['Récapitulatif'].rows[8][1]!.value as IntCellValue).value,
        3,
      );
      expect(
        (book['Récapitulatif'].rows[8][2]!.value as IntCellValue).value,
        23,
      );
      expect(
        book['Récapitulatif'].rows[3][1]!.value.toString(),
        'Alice Exemple',
      );
    },
  );
  testWidgets('empty month can download a valid report', (tester) async {
    await size(tester);
    final data = FakeAdminRepository();
    AdminWorkbook? downloaded;
    await tester.pumpWidget(
      MaterialApp(
        home: AdminDashboard(
          user: adminUser,
          repository: data,
          onSignOut: () async {},
          initialMonth: AdminMonth(2026, 11),
          onDownload: (report) => downloaded = report,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Exporter Excel'));
    await tester.pumpAndSettle();
    expect(downloaded!.filename, 'ChantiPoint-presences-2026-11.xlsx');
    expect(Excel.decodeBytes(downloaded!.bytes).tables, hasLength(2));
  });
  testWidgets(
    'export withholds bytes when scope changes during the fresh read',
    (tester) async {
      await size(tester);
      final data = FakeAdminRepository();
      var downloads = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: AdminDashboard(
            user: adminUser,
            repository: data,
            onSignOut: () async {},
            onDownload: (_) => downloads++,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final pending = Completer<AdminSnapshot>();
      data.handler = (_) => pending.future;
      await tester.tap(find.text('Exporter Excel'));
      await tester.pump();
      expect(find.text('Préparation…'), findsOneWidget);
      data.current = false;
      pending.complete(data.snapshot);
      await tester.pumpAndSettle();
      expect(downloads, 0);
    },
  );
  testWidgets('an export finishing after logout cannot download a file', (
    tester,
  ) async {
    await size(tester);
    final data = FakeAdminRepository();
    final auth = AuthController(FakeAuthRepository(restoredUser: adminUser));
    await tester.pumpWidget(
      AdminApp(
        auth: auth,
        preferences: prefs,
        repositoryFactory: (user, guard) => data..guard = guard,
      ),
    );
    await tester.pumpAndSettle();
    final pending = Completer<AdminSnapshot>();
    data.handler = (_) => pending.future;
    await tester.tap(find.text('Exporter Excel'));
    await tester.pump();
    await tester.tap(find.byTooltip('Se déconnecter'));
    await tester.pumpAndSettle();
    expect(stored, isNull);
    pending.complete(data.snapshot);
    await tester.pumpAndSettle();
    expect(find.text('Se connecter'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'focus revalidation restores selected month and employee, then logout clears them',
    (tester) async {
      await size(tester);
      prefs.save(adminUser, AdminMonth(2026, 10), staffProfile);
      final data = FakeAdminRepository();
      final auth = AuthController(FakeAuthRepository(restoredUser: adminUser));
      await tester.pumpWidget(
        AdminApp(
          auth: auth,
          preferences: prefs,
          repositoryFactory: (user, guard) => data..guard = guard,
        ),
      );
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Octobre'), findsOneWidget);
      expect(prefs.restore(adminUser)!.employeeId, staffProfile);
      expect(data.loads, 2);
      await tester.tap(find.text('Employés').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Présences').first);
      await tester.pumpAndSettle();
      expect(find.text('Octobre'), findsOneWidget);
      await tester.tap(find.byTooltip('Se déconnecter'));
      await tester.pumpAndSettle();
      expect(stored, isNull);
    },
  );
  testWidgets(
    'restored employee missing from the authorized directory is cleared',
    (tester) async {
      await size(tester);
      prefs.save(
        adminUser,
        AdminMonth(2026, 10),
        '10000000-0000-4000-8000-000000000099',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: AdminDashboard(
            user: adminUser,
            repository: FakeAdminRepository(),
            preferences: prefs,
            onSignOut: () async {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(prefs.restore(adminUser)!.employeeId, isNull);
      expect(find.text('Tous les employés'), findsOneWidget);
    },
  );
}
