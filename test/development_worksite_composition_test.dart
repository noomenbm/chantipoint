import 'dart:async';

import 'package:chantipoint/src/attendance/monitoring/android_worksite_monitor.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'normal_attendance_integration_test.dart' show Harness;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const enabled = bool.fromEnvironment('DEVELOPMENT_GEOFENCING_ENABLED');
  for (final ending in ['canonical checkout', 'authorization loss']) {
    test(
      'opt-in composition registers external session and stops after $ending',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        final h = Harness()..locationContext = 'external_worksite';
        final plans = <Map?>[];
        final armed = Completer<void>();
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(AndroidWorksiteMonitor.channel, (
          call,
        ) async {
          final plan = (call.arguments as Map)['registration'] as Map?;
          plans.add(plan);
          if (plan != null && !armed.isCompleted) armed.complete();
          return plan != null;
        });
        try {
          await h.start();
          h.active = true;
          await h.workflow.refresh();
          await armed.future.timeout(const Duration(seconds: 3));
          expect(plans.last!['radius'], 100);
          expect(
            h.requests.where(
              (r) => r.url.path.endsWith('/location_observations'),
            ),
            hasLength(1),
          );
          if (ending == 'canonical checkout') {
            h.active = false;
            h.closed = true;
            await h.workflow.refresh();
          } else {
            await h.auth.controller.signOut();
          }
          await Future<void>.delayed(Duration.zero);
          expect(plans.last, isNull);
          expect(h.requests.where((r) => r.method == 'POST'), isEmpty);
        } finally {
          await h.close();
          messenger.setMockMethodCallHandler(
            AndroidWorksiteMonitor.channel,
            null,
          );
          debugDefaultTargetPlatformOverride = null;
        }
      },
      skip: !enabled,
    );
  }
}
