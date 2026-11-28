// Fictional HTTP and widget fixtures only. Production has no mock-data mode.
import 'dart:convert';

import 'package:chantipoint/src/admin/admin_models.dart';
import 'package:chantipoint/src/admin/admin_repository.dart';
import 'package:chantipoint/src/admin/supabase_admin_repository.dart';
import 'package:chantipoint/src/auth/authorized_user.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const adminCompany = '20000000-0000-4000-8000-000000000001';
const otherAdminCompany = '20000000-0000-4000-8000-000000000002';
const adminAuthId = '30000000-0000-4000-8000-000000000001';
const adminProfile = '10000000-0000-4000-8000-000000000001';
const staffProfile = '10000000-0000-4000-8000-000000000002';
const adminUser = AuthorizedUser(
  profileId: adminProfile,
  companyId: adminCompany,
  displayName: 'Admin Exemple',
  email: 'admin@example.test',
  roles: {AuthorizedRole.administrator},
);
const dualAdminUser = AuthorizedUser(
  profileId: adminProfile,
  companyId: adminCompany,
  displayName: 'Admin Exemple',
  email: 'admin@example.test',
  roles: {AuthorizedRole.employee, AuthorizedRole.administrator},
);
const employeeOnlyUser = AuthorizedUser(
  profileId: adminProfile,
  companyId: adminCompany,
  displayName: 'Employé Exemple',
  email: 'employee@example.test',
  roles: {AuthorizedRole.employee},
);

Map<String, dynamic> adminAuthorizationRow({bool allow = true}) => {
  'id': adminProfile,
  'auth_user_id': adminAuthId,
  'company_id': adminCompany,
  'status': 'active',
  'company': {
    'id': adminCompany,
    'name': 'Entreprise Exemple',
    'status': 'active',
  },
  'admin_roles': [
    if (allow)
      {
        'user_profile_id': adminProfile,
        'company_id': adminCompany,
        'role': 'administrator',
        'status': 'active',
      },
  ],
};
Map<String, dynamic> adminStaffRow({
  String id = staffProfile,
  String name = 'Alice Exemple',
}) => {
  'id': id,
  'company_id': adminCompany,
  'display_name': name,
  'email': 'alice@example.test',
  'status': 'active',
  'employee_roles': [
    {
      'user_profile_id': id,
      'company_id': adminCompany,
      'role': 'employee',
      'status': 'active',
    },
  ],
};
Map<String, dynamic> adminSessionRow([int index = 1]) => {
  'id': '40000000-0000-4000-8000-${index.toString().padLeft(12, '0')}',
  'company_id': adminCompany,
  'employee_profile_id': staffProfile,
  'location_context': 'external_worksite',
  'site_description': 'Chantier Exemple',
  'started_at': '2026-11-10T13:00:00Z',
  'ended_at': '2026-11-10T21:00:00Z',
  'lifecycle_status': 'closed_manual',
  'review_status': 'anomaly_open',
  'employee_note': 'Note privée exemple',
  'current_monitoring_status': 'pending',
};
Map<String, dynamic> adminLocationRow() => {
  'id': '50000000-0000-4000-8000-000000000001',
  'company_id': adminCompany,
  'employee_profile_id': staffProfile,
  'work_session_id': adminSessionRow()['id'],
  'observation_type': 'check_in_location',
  'latitude': 45.5,
  'longitude': -73.5,
  'accuracy_meters': 18.0,
  'provider': 'fused',
  'server_received_at': '2026-11-10T13:00:01Z',
};

class AdminHttpFixture {
  AdminHttpFixture() {
    client = SupabaseClient(
      'https://fictional.example.test',
      'fictional-public-key',
      httpClient: MockClient((request) async {
        requests.add(request);
        final response = handler != null ? handler!(request) : respond(request);
        return http.Response.bytes(
          response.bodyBytes,
          response.statusCode,
          headers: response.headers,
          request: request,
        );
      }),
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      postgrestOptions: const PostgrestClientOptions(retryEnabled: false),
    );
  }
  late final SupabaseClient client;
  final requests = <http.Request>[];
  final staff = [adminStaffRow()];
  final sessions = [adminSessionRow()];
  final locations = [adminLocationRow()];
  bool current = true, allow = true;
  int authorizationReads = 0, serverPageCap = 200;
  http.Response Function(http.Request request)? handler;

  http.Response respond(http.Request request) {
    final q = request.url.queryParameters;
    if (request.url.path.endsWith('/user_profiles') &&
        q['select']!.contains('admin_roles:')) {
      authorizationReads++;
      return json([adminAuthorizationRow(allow: allow)]);
    }
    if (request.url.path.endsWith('/work_sessions') &&
        (q['id']?.startsWith('eq.') ?? false)) {
      final row = sessions.first;
      return json({
        for (final k in ['id', 'company_id', 'employee_profile_id']) k: row[k],
      });
    }
    final rows = request.url.path.endsWith('/user_profiles')
        ? staff
        : request.url.path.endsWith('/work_sessions')
        ? sessions
        : locations;
    final after = q['id']?.substring(3);
    final page = rows
        .where((r) => after == null || (r['id'] as String).compareTo(after) > 0)
        .toList();
    // Honor the generated REST order instead of masking an SDK default with
    // fixture insertion order. Malformed IDs remain available to guard tests.
    if (page.every((row) => row['id'] is String)) {
      final descending = q['order']?.startsWith('id.desc') ?? false;
      page.sort((a, b) {
        final comparison = (a['id'] as String).compareTo(b['id'] as String);
        return descending ? -comparison : comparison;
      });
    }
    return json(page.take(serverPageCap).toList());
  }

  static http.Response json(Object data, [int status = 200]) => http.Response(
    jsonEncode(data),
    status,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
  Future<void> login({int generation = 1}) async {
    String part(Object value) =>
        base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
    final exp = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600;
    await client.auth.setInitialSession(
      jsonEncode({
        'access_token':
            '${part({'alg': 'HS256'})}.${part({'sub': adminAuthId, 'exp': exp, 'session_id': '60000000-0000-4000-8000-${generation.toString().padLeft(12, '0')}'})}.c2ln',
        'refresh_token': 'fictional-refresh',
        'token_type': 'bearer',
        'user': {
          'id': adminAuthId,
          'aud': 'authenticated',
          'app_metadata': {},
          'user_metadata': {},
          'created_at': '2026-01-01T00:00:00Z',
        },
      }),
    );
  }

  SupabaseAdminRepository repository([AuthorizedUser user = adminUser]) =>
      SupabaseAdminRepository(client, user, () => current);
}

class FakeAdminRepository implements AdminRepository {
  bool current = true;
  bool Function()? guard;
  @override
  bool get isCurrent => current && (guard?.call() ?? true);
  int loads = 0;
  Future<AdminSnapshot> Function(AdminMonth)? handler;
  AdminSnapshot snapshot = AdminSnapshot(
    companyName: 'Entreprise Exemple',
    employees: const [
      AdminEmployee(
        id: staffProfile,
        name: 'Alice Exemple',
        email: 'alice@example.test',
        status: 'active',
      ),
    ],
    sessions: [],
  );
  @override
  Future<AdminSnapshot> loadMonth(AdminMonth month) async {
    loads++;
    return handler == null ? snapshot : handler!(month);
  }

  @override
  Future<List<AdminLocation>> loadLocations(AdminSession session) async => [];
}
