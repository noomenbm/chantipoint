import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:chantipoint/src/admin/admin_app.dart';
import 'package:chantipoint/src/admin/admin_dashboard.dart';
import 'package:chantipoint/src/admin/admin_models.dart';
import 'package:chantipoint/src/admin/admin_preferences.dart';
import 'package:chantipoint/src/admin/admin_session_details.dart';
import 'package:chantipoint/src/attendance/attendance_models.dart';
import 'package:chantipoint/src/auth/auth_controller.dart';
import 'package:chantipoint/src/auth/auth_repository.dart';
import 'package:chantipoint/src/auth/authorized_user.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/admin_fixture.dart';
import 'support/fake_auth_repository.dart';

class _Repository extends FakeAdminRepository {
  _Repository() {
    snapshot = AdminSnapshot(
      companyName: snapshot.companyName,
      employees: snapshot.employees,
      sessions: [
        AdminSession(
          employeeId: staffProfile,
          monitoringStatus: 'pending',
          session: WorkSession.fromJson(adminSessionRow()),
        ),
      ],
    );
  }
  int locationLoads = 0;
  @override
  Future<List<AdminLocation>> loadLocations(AdminSession session) async {
    locationLoads++;
    return [
      AdminLocation(
        type: 'check_in_location',
        receivedAt: DateTime.utc(2026, 11, 10, 13),
        latitude: 45.5,
        longitude: -73.5,
        accuracyMeters: 18,
      ),
    ];
  }
}

void main() {
  Future<void> size(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  void background(WidgetTester tester) {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    // Flutter returns from hidden through inactive before receiving focus.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  }

  testWidgets(
    'repeated tab returns retain scroll, detail, filters and loaded data',
    (tester) async {
      await size(tester);
      String? stored;
      final prefs = AdminPreferences(
        read: () => stored,
        write: (value) => stored = value,
      )..save(adminUser, AdminMonth(2026, 11), staffProfile);
      final auth = FakeAuthRepository(restoredUser: adminUser);
      final repositories = <_Repository>[];
      await tester.pumpWidget(
        AdminApp(
          auth: AuthController(auth),
          preferences: prefs,
          repositoryFactory: (user, guard) {
            final repository = _Repository()..guard = guard;
            repositories.add(repository);
            return repository;
          },
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Voir'));
      await tester.tap(find.text('Voir'));
      await tester.pumpAndSettle();
      final dashboard = tester.state(find.byType(AdminDashboard));
      final detail = tester.state(find.byType(AdminSessionDetails));
      final scroll = tester
          .stateList<ScrollableState>(
            find.descendant(
              of: find.byType(SelectionArea),
              matching: find.byType(Scrollable),
            ),
          )
          .firstWhere((s) => s.widget.axisDirection == AxisDirection.down);
      scroll.position.jumpTo(160);
      await tester.pump();
      final offset = scroll.position.pixels;
      expect(offset, greaterThan(0));
      for (var i = 0; i < 3; i++) {
        final pending = Completer<AuthorizedUser?>();
        auth.onRestore = () => pending.future;
        background(tester);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();
        expect(repositories.last.isCurrent, isFalse);
        expect(find.text('Détails de la session'), findsOneWidget);
        expect(find.byType(LinearProgressIndicator), findsOneWidget);
        // Cached content is visible, but cannot navigate or invoke data actions.
        await tester.tap(
          find.text('Retour aux présences'),
          warnIfMissed: false,
        );
        await tester.pump();
        expect(find.text('Détails de la session'), findsOneWidget);
        expect(scroll.position.pixels, offset);
        pending.complete(adminUser);
        await tester.pumpAndSettle();
        expect(repositories.last.isCurrent, isTrue);
        expect(tester.state(find.byType(AdminDashboard)), same(dashboard));
        expect(tester.state(find.byType(AdminSessionDetails)), same(detail));
        expect(scroll.position.pixels, offset);
        expect(find.byType(LinearProgressIndicator), findsNothing);
      }
      expect(
        auth.restoreCount,
        4,
      ); // Revalidation remains mandatory each return.
      expect(repositories.fold(0, (n, r) => n + r.loads), 1);
      expect(repositories.fold(0, (n, r) => n + r.locationLoads), 1);
      expect(prefs.restore(adminUser)!.month.month, 11);
      expect(prefs.restore(adminUser)!.month.year, 2026);
      expect(prefs.restore(adminUser)!.employeeId, staffProfile);
    },
  );

  testWidgets('account events conceal cache and invalidate a pending resume', (
    tester,
  ) async {
    await size(tester);
    final repository = FakeAuthRepository(restoredUser: adminUser);
    final auth = AuthController(repository);
    final data = _Repository();
    await tester.pumpWidget(
      AdminApp(
        auth: auth,
        repositoryFactory: (user, guard) => data..guard = guard,
      ),
    );
    await tester.pumpAndSettle();
    final pending = Completer<AuthorizedUser?>();
    repository.onRestore = () => pending.future;
    background(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(find.text('Alice Exemple'), findsWidgets);
    repository.events.add(AuthSessionEvent.userUpdated);
    await tester.pump();
    expect(find.text('Alice Exemple'), findsNothing);
    repository.terminate();
    await tester.pump();
    expect(data.isCurrent, isFalse);
    pending.complete(adminUser);
    await tester.pumpAndSettle();
    expect(find.byType(AdminDashboard, skipOffstage: false), findsNothing);
    expect(find.text('Se connecter'), findsOneWidget);
  });

  testWidgets(
    'token refresh does not blank the dashboard or reload attendance',
    (tester) async {
      final repository = FakeAuthRepository(restoredUser: adminUser);
      final data = _Repository();
      await tester.pumpWidget(
        AdminApp(
          auth: AuthController(repository),
          repositoryFactory: (user, guard) => data..guard = guard,
        ),
      );
      await tester.pumpAndSettle();
      for (var i = 0; i < 3; i++) {
        repository.events.add(AuthSessionEvent.tokenRefreshed);
        await tester.pumpAndSettle();
      }
      expect(repository.restoreCount, 1);
      expect(data.loads, 1);
      expect(data.isCurrent, isTrue);
      expect(find.byType(LinearProgressIndicator), findsNothing);
    },
  );

  testWidgets('company changes between frames cannot revive the old cache', (
    tester,
  ) async {
    final repository = FakeAuthRepository(restoredUser: adminUser);
    final auth = AuthController(repository);
    final data = <_Repository>[];
    await tester.pumpWidget(
      AdminApp(
        auth: auth,
        repositoryFactory: (user, guard) {
          final next = _Repository()..guard = guard;
          data.add(next);
          return next;
        },
      ),
    );
    await tester.pumpAndSettle();
    final original = tester.state(find.byType(AdminDashboard));
    repository.restoredUser = const AuthorizedUser(
      profileId: staffProfile,
      companyId: otherAdminCompany,
      displayName: 'Autre administrateur',
      email: 'other@example.test',
      roles: {AuthorizedRole.administrator},
    );
    await auth.revalidateOnResume(preserveView: true);
    expect(data.first.isCurrent, isFalse);
    repository.restoredUser = adminUser;
    await auth.revalidateOnResume(preserveView: true);
    await tester.pumpAndSettle();
    expect(tester.state(find.byType(AdminDashboard)), isNot(same(original)));
    expect(data.last.isCurrent, isTrue);
    expect(data.last.loads, 1);
  });

  testWidgets(
    'mouse selection copies table text and detail notes to clipboard',
    (tester) async {
      await size(tester);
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
      final data = _Repository();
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

      Future<void> copyText(String text) async {
        final finder = find.text(text).first;
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        final rich = find.descendant(
          of: finder,
          matching: find.byType(RichText),
        );
        // SelectableText renders an EditableText; ordinary table Text registers
        // its RenderParagraph with the enclosing SelectionArea.
        if (rich.evaluate().isNotEmpty) {
          final paragraph = tester.renderObject<RenderParagraph>(rich.first);
          final start = paragraph.localToGlobal(
            paragraph.getOffsetForCaret(
                  const TextPosition(offset: 0),
                  Rect.zero,
                ) +
                const Offset(0, 8),
          );
          final end = paragraph.localToGlobal(
            paragraph.getOffsetForCaret(
                  TextPosition(offset: text.length),
                  Rect.zero,
                ) +
                const Offset(1, 8),
          );
          final mouse = await tester.startGesture(
            start,
            kind: PointerDeviceKind.mouse,
          );
          await mouse.moveTo(end);
          await mouse.up();
          await mouse.removePointer();
        } else {
          await tester.tap(finder);
          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        }
        await tester.pump();
        copied = null;
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        expect(copied, text);
      }

      await copyText('Alice Exemple');
      await tester.ensureVisible(find.text('Voir'));
      await tester.tap(find.text('Voir'));
      await tester.pumpAndSettle();
      await copyText('Note privée exemple');
      await copyText('Coordonnées : 45.5, -73.5');
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );
}
