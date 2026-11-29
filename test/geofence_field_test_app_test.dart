import 'dart:convert';

import 'package:chantipoint/src/attendance/monitoring/geofence_field_test_app.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const channel = MethodChannel('chantipoint/geofence_field_test');
  final calls = <MethodCall>[];
  var active = false;
  String? failure;
  var events = <Map<String, Object?>>[];
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    calls.clear();
    active = false;
    failure = null;
    events = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          if (call.method == 'start' && failure != null) {
            throw PlatformException(code: failure!);
          }
          if (call.method == 'start') active = true;
          if (call.method == 'stop') active = false;
          return jsonEncode({
            'format': 'ChantiPoint-field-test-v1',
            'registration_active_locally': active,
            'precise_permission': true,
            'background_permission': true,
            'location_services': true,
            'run': <String, Object?>{},
            'events': events,
          });
        });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });
  Future<void> open(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1500));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: GeofenceFieldTestPage()));
    await tester.pumpAndSettle();
  }

  testWidgets('opening, rebuilding and resuming only inspect; no auto start', (
    tester,
  ) async {
    await open(tester);
    for (var i = 0; i < 3; i++) {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
    }
    expect(calls, isNotEmpty);
    expect(calls.every((c) => c.method == 'status'), isTrue);
    expect(
      find.text('Aucun callback Android observé pour ce test.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'explicit start uses selected radius, remains active on resume, stops',
    (tester) async {
      await open(tester);
      await tester.tap(find.byType(DropdownButtonFormField<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('150 m').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Démarrer le test ici (30 min)'));
      await tester.pumpAndSettle();
      expect(calls.singleWhere((c) => c.method == 'start').arguments, {
        'radius': 150,
      });
      expect(
        find.text('Enregistrement Android accepté · état local actif'),
        findsOneWidget,
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(calls.where((c) => c.method == 'start'), hasLength(1));
      await tester.tap(find.text('Arrêter et retirer la zone'));
      await tester.pumpAndSettle();
      expect(active, isFalse);
      expect(calls.where((c) => c.method == 'stop'), hasLength(1));
    },
  );

  testWidgets(
    'GPS failure remains inconclusive and never displays a departure',
    (tester) async {
      failure = 'gps_inconclusive';
      await open(tester);
      await tester.tap(find.text('Démarrer le test ici (30 min)'));
      await tester.pumpAndSettle();
      expect(active, isFalse);
      expect(
        find.textContaining('Position absente, trop ancienne'),
        findsOneWidget,
      );
      expect(find.textContaining('EXIT · sortie'), findsNothing);
    },
  );

  testWidgets(
    'callbacks, mock positions and injections are distinctly labelled; summary copies',
    (tester) async {
      events = [
        {
          'source': 'platform_callback',
          'observation_type': 'geofence_exit',
          'is_mock': true,
        },
        {'source': 'injected_test', 'observation_type': 'geofence_enter'},
      ];
      String? copied;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              copied = (call.arguments as Map)['text'] as String;
            }
            return null;
          });
      await open(tester);
      expect(
        find.textContaining('Callback Android · position simulée'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Injection de test (pas un callback Android)'),
        findsOneWidget,
      );
      await tester.ensureVisible(
        find.text('Copier le résumé sans coordonnées'),
      );
      events.add({
        'source': 'platform_callback',
        'observation_type': 'geofence_enter',
      });
      await tester.tap(find.text('Copier le résumé sans coordonnées'));
      await tester.pumpAndSettle();
      expect(jsonDecode(copied!)['events'], hasLength(3));
      expect(copied, isNot(contains('latitude')));
      expect(copied, isNot(contains('longitude')));
    },
  );
}
