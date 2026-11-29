import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth/auth_session_evidence.dart';
import '../auth/authorized_user.dart';
import 'employee_management_repository.dart';
import 'invitation_setup.dart' show InvitationTicket;

final class SupabaseEmployeeManagementRepository
    implements EmployeeManagementRepository {
  SupabaseEmployeeManagementRepository(
    this.client,
    this.user,
    this.scopeCurrent,
    this.site,
  ) : _session = client.auth.currentSession == null
          ? null
          : AuthSessionEvidence(client.auth.currentSession!);
  final SupabaseClient client;
  final AuthorizedUser user;
  final bool Function() scopeCurrent;
  final Uri site;
  final AuthSessionEvidence? _session;
  @override
  bool get isCurrent {
    final session = client.auth.currentSession;
    return scopeCurrent() &&
        _session != null &&
        session != null &&
        user.roles.contains(AuthorizedRole.administrator) &&
        (_session.sameSession(AuthSessionEvidence(session)) ||
            _session.sameLogin(AuthSessionEvidence(session))) &&
        (session.expiresAt == null ||
            session.expiresAt! * 1000 > DateTime.now().millisecondsSinceEpoch);
  }

  void _check() {
    if (!isCurrent) throw const EmployeeManagementFailure('management_denied');
  }

  Future<Map<String, dynamic>> _call(Map<String, Object?> body) async {
    _check();
    try {
      final response = await client.functions.invoke(
        'employee-management',
        body: body,
      );
      _check();
      if (response.status != 200 || response.data is! Map) {
        throw const EmployeeManagementFailure();
      }
      return Map<String, dynamic>.from(response.data as Map);
    } on EmployeeManagementFailure {
      rethrow;
    } on FunctionException catch (e) {
      _check();
      final code = e.details is Map ? (e.details as Map)['error'] : null;
      const known = {
        'management_denied',
        'administrator_protected',
        'employee_duplicate',
        'employee_session_active',
        'management_conflict',
        'invitation_busy',
        'invitation_unavailable',
        'management_invalid',
      };
      throw EmployeeManagementFailure(
        known.contains(code) ? code as String : 'management_unavailable',
      );
    } catch (_) {
      throw const EmployeeManagementFailure();
    }
  }

  @override
  Future<List<ManagedEmployee>> load() async {
    final all = <ManagedEmployee>[];
    String? after;
    try {
      while (true) {
        final data = await _call({'action': 'list', 'after': ?after});
        if (data['company_id'] != user.companyId ||
            data['employees'] is! List) {
          throw const FormatException();
        }
        final rows = data['employees'] as List;
        if (rows.isEmpty) break;
        for (final value in rows) {
          final row = Map<String, dynamic>.from(value as Map);
          final id = row['id'];
          if (id is! String ||
              !employeeUuid.hasMatch(id) ||
              (after != null && id.compareTo(after) <= 0) ||
              row['company_id'] != user.companyId ||
              row['display_name'] is! String ||
              row['email'] is! String ||
              !const {
                'active',
                'invited',
                'disabled',
                'archived',
              }.contains(row['status']) ||
              row['updated_at'] is! String ||
              DateTime.tryParse(row['updated_at'] as String) == null ||
              (row['employee_number'] != null &&
                  row['employee_number'] is! String) ||
              row['is_administrator'] is! bool ||
              row['managed_invitation'] is! bool) {
            throw const FormatException();
          }
          after = id;
          all.add(
            ManagedEmployee(
              id: id,
              name: row['display_name'],
              email: row['email'],
              status: row['status'],
              number: row['employee_number'],
              updatedAt: row['updated_at'],
              isAdministrator: row['is_administrator'],
              managedInvitation: row['managed_invitation'],
            ),
          );
        }
      }
      _check();
      all.sort((a, b) => a.name.compareTo(b.name));
      return List.unmodifiable(all);
    } on EmployeeManagementFailure {
      rethrow;
    } catch (_) {
      throw const EmployeeManagementFailure();
    }
  }

  @override
  Future<void> change(Map<String, Object?> request) async {
    if ((await _call(request))['status'] != 'ok') {
      throw const EmployeeManagementFailure();
    }
  }

  String _link(Map<String, dynamic> data, {String? profile}) {
    try {
      final id = data['profile_id'], raw = data['invitation_url'];
      if (id is! String ||
          !employeeUuid.hasMatch(id) ||
          (profile != null && profile != id) ||
          raw is! String) {
        throw const FormatException();
      }
      final url = Uri.parse(raw);
      if (url.origin != site.origin ||
          url.userInfo.isNotEmpty ||
          url.hasQuery ||
          InvitationTicket.parse(url.fragment) == null) {
        throw const FormatException();
      }
      return raw;
    } catch (_) {
      throw const EmployeeManagementFailure();
    }
  }

  @override
  Future<String> invite({
    required String name,
    required String email,
    String? number,
  }) async => _link(
    await _call({
      'action': 'create_invitation',
      'display_name': name,
      'email': email,
      'employee_number': number,
    }),
  );
  @override
  Future<String> reissue(String profileId) async => _link(
    await _call({'action': 'reissue_invitation', 'profile_id': profileId}),
    profile: profileId,
  );
}
