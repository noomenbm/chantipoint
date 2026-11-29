import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'src/admin/admin_app.dart';
import 'src/admin/supabase_admin_repository.dart';
import 'src/auth/auth_controller.dart';
import 'src/auth/supabase_auth_repository.dart';
import 'src/admin/admin_browser.dart' as browser;
import 'src/employees/invitation_setup.dart';
import 'src/employees/invitation_setup_screen.dart';
import 'src/employees/supabase_employee_management_repository.dart';

/// Only the hosted public URL/key are needed; no Android attendance composition.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final invitationLocation = browser.takeEmployeeInvitationLocation();
  const url = String.fromEnvironment('SUPABASE_URL');
  const publishable = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  const legacyAnon = String.fromEnvironment('SUPABASE_ANON_KEY');
  const key = publishable != '' ? publishable : legacyAnon;
  if (!adminPublicConfiguration(url, key)) {
    runApp(
      const MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Administration ChantiPoint\nConfigurez SUPABASE_URL et '
                'SUPABASE_PUBLISHABLE_KEY avec la clé publique du projet.',
              ),
            ),
          ),
        ),
      ),
    );
    return;
  }
  if (invitationLocation != null) {
    final isolated = SupabaseClient(
      url,
      key,
      authOptions: const AuthClientOptions(
        autoRefreshToken: false,
        authFlowType: AuthFlowType.implicit,
      ),
    );
    runApp(
      InvitationSetupApp(
        setup: InvitationSetup(
          InvitationTicket.parse(invitationLocation.fragment),
          SupabaseInvitationBackend(isolated),
        ),
      ),
    );
    return;
  }
  await Supabase.initialize(url: url, publishableKey: key);
  final client = Supabase.instance.client;
  final controller = AuthController(SupabaseAuthRepository(client));
  runApp(
    AdminApp(
      auth: controller,
      repositoryFactory: (user, isCurrent) =>
          SupabaseAdminRepository(client, user, isCurrent),
      employeeRepositoryFactory:
          const bool.fromEnvironment('EMPLOYEE_MANAGEMENT_ENABLED')
          ? (user, isCurrent) => SupabaseEmployeeManagementRepository(
              client,
              user,
              isCurrent,
              Uri.base,
            )
          : null,
    ),
  );
}

/// Reject privileged keys at startup. Build inputs must still be public-only:
/// any value passed to a Dart define can be embedded in the browser bundle.
/// This is configuration validation, never evidence of user authorization.
bool adminPublicConfiguration(String url, String key) {
  final uri = Uri.tryParse(url);
  if (uri == null ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      (uri.scheme != 'https' &&
          !(uri.scheme == 'http' &&
              const {'localhost', '127.0.0.1'}.contains(uri.host)))) {
    return false;
  }
  if (key.startsWith('sb_publishable_')) return key.length > 20;
  try {
    final parts = key.split('.');
    if (parts.length != 3) return false;
    final payload = jsonDecode(
      utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
    );
    return payload is Map && payload['role'] == 'anon';
  } catch (_) {
    return false;
  }
}
