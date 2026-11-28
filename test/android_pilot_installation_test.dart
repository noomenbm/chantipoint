import 'package:chantipoint/src/attendance/integration/pilot_attendance_authority.dart';
import 'package:chantipoint/src/attendance/integration/attendance_integration_guard.dart';
import 'package:chantipoint/src/attendance/journal/command_journal.dart';
import 'package:chantipoint/src/attendance/journal/journal_record.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/journal_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('fictional/pilot');
  final binding = journalBinding();
  final calls = <MethodCall>[];
  Object? response;
  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    calls.clear();
    response = {
      'status': 'ready',
      'binding': binding.toJson(),
      'mode': 'pilot',
    };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return response;
        });
  });
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });
  const adapter = AndroidPilotInstallation(channel: channel);
  test('initializer sends only original binding and exact format-2 empty checkpoint', () async {
    await adapter.ensure(binding);
    expect(calls.single.method, 'initializePilotInstallationV1');
    final args = calls.single.arguments as Map;
    expect(args.keys.toSet(), {
      'api_version',
      'binding',
      'operator_public_key',
      'empty_record',
    });
    expect(args['binding'], binding.toJson());
    final record = JournalCodec.decode(
      args['empty_record'] as Uint8List,
      binding,
    ).record!;
    expect(record.phase, JournalPhase.empty);
    expect(record.revision, 1);
    expect(record.command, isNull);
  });
  test('routine verification never requests initialization or includes a journal replacement', () async {
    await adapter.verify(binding);
    expect(calls.single.method, 'readPilotInstallationV1');
    expect(
      (calls.single.arguments as Map).containsKey('empty_record'),
      isFalse,
    );
  });
  for (final value in [
    null,
    {'status': 'absent'},
    {
      'status': 'ready',
      'binding': journalBinding(auth: journalOtherId).toJson(),
      'mode': 'pilot',
    },
    {'status': 'ready', 'binding': binding.toJson(), 'mode': 'unknown'},
    {
      'status': 'ready',
      'binding': binding.toJson(),
      'mode': 'pilot',
      'extra': true,
    },
  ]) {
    test(
      'malformed or wrong-owner response fails closed ${value.runtimeType}',
      () async {
        response = value;
        await expectLater(
          adapter.ensure(binding),
          throwsA(isA<AttendanceIntegrationFailure>()),
        );
      },
    );
  }
  test('existing signed development compatibility response is accepted without signing calls', () async {
    response = {
      'status': 'ready',
      'binding': binding.toJson(),
      'mode': 'development',
    };
    await adapter.ensure(binding);
    await adapter.verify(binding);
    expect(calls.map((c) => c.method), [
      'initializePilotInstallationV1',
      'readPilotInstallationV1',
    ]);
  });
}
