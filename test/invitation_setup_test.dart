import 'dart:async';
import 'dart:convert';

import 'package:chantipoint/src/employees/invitation_setup.dart';
import 'package:chantipoint/src/employees/invitation_setup_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'employee_management_repository_test.dart' show fictionalLink;
import 'support/admin_fixture.dart';
import 'support/attendance_auth_backend.dart';

const testPassword = 'Fictional password 123!';

class InvitationFixture implements InvitationBackend {
  final calls = <String>[];
  bool expired = false, foreign = false, failCompletion = false, active = false;
  Completer<void>? verification;
  @override
  Future<void> verify(InvitationTicket t) async {
    calls.add('verify');
    if (expired) throw StateError('PRIVATE token');
    await verification?.future;
  }

  @override
  Future<bool> isActive(InvitationTicket t) async {
    calls.add('check');
    if (foreign) throw StateError('PRIVATE company');
    return active;
  }

  @override
  Future<void> password(String value) async {
    calls.add('password');
    expect(value, testPassword);
  }

  @override
  Future<void> complete(InvitationTicket t) async {
    calls.add('complete');
    if (failCompletion) throw StateError('PRIVATE pending');
  }

  @override
  Future<void> close() async {
    calls.add('close');
  }
}

void main() {
  InvitationTicket ticket() =>
      InvitationTicket.parse(Uri.parse(fictionalLink()).fragment)!;
  test('strict private fragment rejects duplicate fields, unsupported type and missing binding', () {
    final original = Uri.parse(fictionalLink()).fragment;
    expect(InvitationTicket.parse(original), isNotNull);
    for (final value in [
      '$original&type=invite',
      original.replaceAll('type=invite', 'type=magiclink'),
      original.replaceAll('issuance_id=', 'wrong='),
      '$original&company_id=foreign',
    ]) {
      expect(InvitationTicket.parse(value), isNull);
    }
  });
  test('binding is verified before password update; activation only after password succeeds', () async {
    final backend = InvitationFixture();
    final flow = InvitationSetup(ticket(), backend);
    await flow.submit(testPassword, testPassword);
    expect(backend.calls, ['verify', 'check', 'password', 'complete', 'close']);
    expect(flow.done, isTrue);
    expect(flow.ticket, isNull);
    flow.dispose();
    expect(backend.calls.where((c) => c == 'close'), hasLength(1));
  });
  test('foreign identity/company cannot change any password', () async {
    final b = InvitationFixture()..foreign = true,
        flow = InvitationSetup(ticket(), b);
    await flow.submit(testPassword, testPassword);
    expect(b.calls, ['verify', 'check']);
    expect(flow.done, isFalse);
    flow.dispose();
  });
  test('expired invitation reveals no provider error or credential and cannot activate', () async {
    final b = InvitationFixture()..expired = true,
        flow = InvitationSetup(ticket(), b);
    await flow.submit(testPassword, testPassword);
    expect(b.calls, ['verify']);
    expect(flow.message, contains('expiré'));
    expect(flow.message, isNot(contains('PRIVATE')));
    flow.dispose();
  });
  test('completion timeout retries same isolated session without consuming link or updating password twice', () async {
    final b = InvitationFixture()..failCompletion = true,
        flow = InvitationSetup(ticket(), b);
    await flow.submit(testPassword, testPassword);
    expect(flow.passwordSaved, isTrue);
    expect(flow.done, isFalse);
    b.failCompletion = false;
    await flow.submit('', '');
    expect(flow.done, isTrue);
    expect(b.calls.where((c) => c == 'verify'), hasLength(1));
    expect(b.calls.where((c) => c == 'password'), hasLength(1));
    flow.dispose();
  });
  test('disposing during link verification prevents later password/activation work', () async {
    final b = InvitationFixture()..verification = Completer<void>(),
        flow = InvitationSetup(ticket(), b);
    final pending = flow.submit(testPassword, testPassword);
    flow.dispose();
    b.verification!.complete();
    await pending;
    expect(b.calls, ['verify', 'close']);
  });
  test('password mismatch or too short does not consume token', () async {
    final b = InvitationFixture();
    final setup = InvitationSetup(ticket(), b);
    await setup.submit('short', 'short');
    await setup.submit(testPassword, 'other');
    expect(b.calls, isEmpty);
    setup.dispose();
  });
  test(
    'SDK invitation client stays separate from persisted administrator session',
    () async {
      final admin = AdminHttpFixture();
      await admin.login();
      final original = admin.client.auth.currentSession;
      final authFixture = AttendanceAuthBackend();
      final requests = <String>[];
      final isolated = SupabaseClient(
        'https://fixture.invalid',
        'fictional-public-key',
        authOptions: const AuthClientOptions(
          autoRefreshToken: false,
          authFlowType: AuthFlowType.implicit,
        ),
        httpClient: MockClient((r) async {
          requests.add('${r.method} ${r.url.path}');
          if (r.url.path.endsWith('/verify')) {
            expect(jsonDecode(r.body)['type'], 'invite');
            return json(authFixture.session());
          }
          if (r.url.path.endsWith('/user')) {
            expect(jsonDecode(r.body)['password'], testPassword);
            return json(authFixture.session()['user']);
          }
          final action = jsonDecode(r.body)['action'];
          return json({
            'status': action == 'check_invitation' ? 'invited' : 'active',
          });
        }),
      );
      final flow = InvitationSetup(
        ticket(),
        SupabaseInvitationBackend(isolated),
      );
      await flow.submit(testPassword, testPassword);
      expect(flow.done, isTrue, reason: requests.join(', '));
      expect(identical(admin.client.auth.currentSession, original), isTrue);
      expect(requests, [
        'POST /auth/v1/verify',
        'POST /functions/v1/employee-management',
        'PUT /auth/v1/user',
        'POST /functions/v1/employee-management',
      ]);
      flow.dispose();
      await authFixture.close();
      await admin.client.dispose();
    },
  );
  testWidgets(
    'French setup works without administrator gate and never displays the private link',
    (tester) async {
      final flow = InvitationSetup(ticket(), InvitationFixture());
      await tester.pumpWidget(InvitationSetupApp(setup: flow));
      expect(find.text('Bienvenue dans ChantiPoint'), findsOneWidget);
      expect(find.textContaining('token_hash'), findsNothing);
      await tester.enterText(find.byType(TextField).first, testPassword);
      await tester.enterText(find.byType(TextField).last, testPassword);
      await tester.tap(find.text('Activer mon compte'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Votre compte est actif'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
    },
  );
}
