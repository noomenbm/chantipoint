import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../attendance/attendance_models.dart' show WorkSession;
import '../attendance/journal/journal_command.dart' show journalTimestamp;
import '../auth/auth_session_evidence.dart';
import '../auth/authorized_user.dart';
import 'admin_models.dart';
import 'admin_repository.dart';

/// Fixed internal labels only: never retain identifiers or response values.
final class _AdminValidationFailure implements Exception {
  const _AdminValidationFailure(
    this.reason, {
    required this.point,
    this.page,
    this.row,
  });
  final String reason, point;
  final int? page, row;
}

/// Browser-safe SELECTs only. Existing company-admin RLS remains authoritative.
final class SupabaseAdminRepository implements AdminRepository {
  SupabaseAdminRepository(this.client, this.user, this._isCurrent)
    : _session = client.auth.currentSession == null
          ? null
          : AuthSessionEvidence(client.auth.currentSession!);
  final SupabaseClient client;
  final AuthorizedUser user;
  final bool Function() _isCurrent;
  final AuthSessionEvidence? _session;
  static const pageSize = 200;
  static final _uuid = RegExp(r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$');

  @override
  bool get isCurrent {
    final session = client.auth.currentSession;
    if (!_isCurrent() ||
        _session == null ||
        session == null ||
        !user.roles.contains(AuthorizedRole.administrator)) {
      return false;
    }
    final current = AuthSessionEvidence(session);
    return (_session.sameSession(current) || _session.sameLogin(current)) &&
        (session.expiresAt == null ||
            session.expiresAt! * 1000 > DateTime.now().millisecondsSinceEpoch);
  }

  void _check({String point = 'scope', int? page}) {
    if (!isCurrent) {
      // Explain the failed guard without changing its authorization decision.
      final session = client.auth.currentSession;
      final String reason;
      if (!_isCurrent()) {
        reason = 'scope.changed';
      } else if (_session == null) {
        reason = 'session.not_captured';
      } else if (session == null) {
        reason = 'session.missing';
      } else if (!user.roles.contains(AuthorizedRole.administrator)) {
        reason = 'administrator.missing';
      } else if (!_session.sameSession(AuthSessionEvidence(session)) &&
          !_session.sameLogin(AuthSessionEvidence(session))) {
        reason = 'session.login_changed';
      } else {
        reason = 'session.expired';
      }
      throw _AdminValidationFailure(reason, point: point, page: page);
    }
    if (!_uuid.hasMatch(user.companyId)) {
      throw _AdminValidationFailure(
        'scope.company_id_invalid',
        point: point,
        page: page,
      );
    }
    if (!_uuid.hasMatch(user.profileId)) {
      throw _AdminValidationFailure(
        'scope.profile_id_invalid',
        point: point,
        page: page,
      );
    }
  }

  /// A hidden/revoked admin produces an error, never a misleading empty list.
  Future<String> _authorize() async {
    _check();
    final rows = await client
        .from('user_profiles')
        .select(
          'id,auth_user_id,company_id,status,'
          'company:companies!user_profiles_company_id_fkey(id,name,status),'
          'admin_roles:role_assignments!role_assignments_profile_company_fk'
          '(user_profile_id,company_id,role,status)',
        )
        .eq('id', user.profileId)
        .eq('auth_user_id', _session!.authUserId)
        .eq('company_id', user.companyId)
        .eq('status', 'active')
        .eq('admin_roles.role', 'administrator')
        .eq('admin_roles.status', 'active')
        .limit(2, referencedTable: 'admin_roles')
        .limit(2);
    _check();
    if (rows.length != 1) throw const AdminFailure();
    final p = rows.single;
    final c = p['company'], roles = p['admin_roles'];
    if (p['id'] != user.profileId ||
        p['auth_user_id'] != _session.authUserId ||
        p['company_id'] != user.companyId ||
        p['status'] != 'active' ||
        c is! Map ||
        c['id'] != user.companyId ||
        c['status'] != 'active' ||
        c['name'] is! String ||
        roles is! List ||
        roles.length != 1) {
      throw const AdminFailure();
    }
    final r = roles.single;
    if (r is! Map ||
        r['user_profile_id'] != user.profileId ||
        r['company_id'] != user.companyId ||
        r['role'] != 'administrator' ||
        r['status'] != 'active') {
      throw const AdminFailure();
    }
    return c['name'] as String;
  }

  /// Keyset paging to an empty page avoids truncating totals at API row limits.
  Future<List<Map<String, dynamic>>> _pages(
    Future<List<Map<String, dynamic>>> Function(String? after) fetch,
  ) async {
    final all = <Map<String, dynamic>>[];
    String? after;
    var pageNumber = 0;
    while (true) {
      pageNumber++;
      _check(point: 'pages.before_fetch', page: pageNumber);
      final page = await fetch(after);
      _check(point: 'pages.after_fetch', page: pageNumber);
      if (page.isEmpty) return all;
      var rowNumber = 0;
      for (final row in page) {
        rowNumber++;
        final id = row['id'];
        Never reject(String reason) => throw _AdminValidationFailure(
          reason,
          point: 'pages.response',
          page: pageNumber,
          row: rowNumber,
        );
        if (row['company_id'] != user.companyId) {
          reject('pages.company_mismatch');
        }
        if (id is! String) reject('pages.id_not_string');
        if (!_uuid.hasMatch(id)) reject('pages.id_invalid');
        if (after != null && id.compareTo(after) <= 0) {
          reject('pages.id_not_increasing');
        }
        after = id;
        all.add(row);
      }
    }
  }

  @override
  Future<AdminSnapshot> loadMonth(AdminMonth month) async {
    var stage = 'authorize.initial';
    try {
      final company = await _authorize();
      stage = 'employees.request';
      final profiles = await _pages((after) async {
        var q = client
            .from('user_profiles')
            .select(
              'id,company_id,display_name,email,status,'
              'employee_roles:role_assignments!role_assignments_profile_company_fk'
              '(user_profile_id,company_id,role,status)',
            )
            .eq('company_id', user.companyId)
            .eq('employee_roles.role', 'employee');
        if (after != null) q = q.gt('id', after);
        return await q.order('id', ascending: true).limit(pageSize);
      });
      stage = 'employees.response';
      final employees = <AdminEmployee>[];
      for (final p in profiles) {
        final roles = p['employee_roles'];
        if (roles is! List) throw const AdminFailure();
        if (roles.isEmpty) {
          continue; // Administrator-only accounts are not staff.
        }
        for (final r in roles) {
          if (r is! Map ||
              r['user_profile_id'] != p['id'] ||
              r['company_id'] != user.companyId ||
              r['role'] != 'employee' ||
              !const {'active', 'revoked'}.contains(r['status'])) {
            throw const AdminFailure();
          }
        }
        if (p['display_name'] is! String ||
            p['email'] is! String ||
            !const {
              'active',
              'disabled',
              'invited',
              'archived',
            }.contains(p['status'])) {
          throw const AdminFailure();
        }
        employees.add(
          AdminEmployee(
            id: p['id'] as String,
            name: p['display_name'] as String,
            email: p['email'] as String,
            status: p['status'] as String,
          ),
        );
      }
      stage = 'sessions.request';
      final rows = await _pages((after) async {
        var q = client
            .from('work_sessions')
            .select(
              'id,company_id,employee_profile_id,location_context,site_description,'
              'started_at,ended_at,lifecycle_status,review_status,employee_note,'
              'current_monitoring_status',
            )
            .eq('company_id', user.companyId)
            .lt('started_at', month.untilUtc.toIso8601String())
            .or(
              'ended_at.gt.${month.fromUtc.toIso8601String()},ended_at.is.null',
            );
        if (after != null) q = q.gt('id', after);
        return await q.order('id', ascending: true).limit(pageSize);
      });
      stage = 'sessions.response';
      final employeeIds = employees.map((e) => e.id).toSet();
      final sessions =
          rows.map((row) {
            if (!employeeIds.contains(row['employee_profile_id']) ||
                !WorkSession.reviewStatuses.contains(row['review_status']) ||
                row['current_monitoring_status'] is! String) {
              throw const AdminFailure();
            }
            journalTimestamp(row['started_at']);
            if (row['ended_at'] != null) journalTimestamp(row['ended_at']);
            final session = WorkSession.fromJson(row);
            if (!month.overlaps(session)) throw const AdminFailure();
            return AdminSession(
              employeeId: row['employee_profile_id'] as String,
              session: session,
              monitoringStatus: row['current_monitoring_status'] as String,
            );
          }).toList()..sort(
            (a, b) => b.session.startedAt.compareTo(a.session.startedAt),
          );
      stage = 'authorize.recheck';
      await _authorize();
      employees.sort((a, b) => a.name.compareTo(b.name));
      return AdminSnapshot(
        companyName: company,
        employees: employees,
        sessions: sessions,
      );
    } catch (error) {
      if (kDebugMode) {
        // Provider messages/details can contain identifiers or row contents.
        // Emit only a fixed stage, exception type and validated technical code.
        final code =
            error is PostgrestException &&
                RegExp(r'^(?:PGRST\d{3}|[0-9A-Z]{5})$')
                    .hasMatch(error.code ?? '')
            ? ' code=${error.code}'
            : '';
        final validation = error is _AdminValidationFailure
            ? ' reason=${error.reason} point=${error.point}'
                  '${error.page == null ? '' : ' page=${error.page}'}'
                  '${error.row == null ? '' : ' row=${error.row}'}'
            : '';
        debugPrint(
          'Admin loadMonth stage=$stage error=${error.runtimeType}$code$validation',
        );
      }
      throw const AdminFailure(); // No provider messages or row data in errors.
    }
  }

  @override
  Future<List<AdminLocation>> loadLocations(AdminSession session) async {
    try {
      await _authorize();
      if (!_uuid.hasMatch(session.session.id) ||
          !_uuid.hasMatch(session.employeeId)) {
        throw const AdminFailure();
      }
      final parent = await client
          .from('work_sessions')
          .select('id,company_id,employee_profile_id')
          .eq('company_id', user.companyId)
          .eq('id', session.session.id)
          .eq('employee_profile_id', session.employeeId)
          .maybeSingle();
      _check();
      if (parent == null ||
          parent['company_id'] != user.companyId ||
          parent['id'] != session.session.id ||
          parent['employee_profile_id'] != session.employeeId) {
        throw const AdminFailure();
      }
      final rows = await _pages((after) async {
        var q = client
            .from('location_observations')
            .select(
              'id,company_id,employee_profile_id,work_session_id,observation_type,'
              'latitude,longitude,accuracy_meters,provider,server_received_at',
            )
            .eq('company_id', user.companyId)
            .eq('employee_profile_id', session.employeeId)
            .eq('work_session_id', session.session.id);
        if (after != null) q = q.gt('id', after);
        return await q.order('id', ascending: true).limit(pageSize);
      });
      final locations = rows.map((r) {
        if (r['employee_profile_id'] != session.employeeId ||
            r['work_session_id'] != session.session.id ||
            r['observation_type'] is! String ||
            (r['provider'] != null && r['provider'] is! String)) {
          throw const AdminFailure();
        }
        double? number(String field) {
          final value = r[field];
          if (value == null) return null;
          if (value is! num || !value.isFinite) throw const AdminFailure();
          return value.toDouble();
        }

        final lat = number('latitude'), lon = number('longitude');
        final accuracy = number('accuracy_meters');
        if ((lat == null) != (lon == null) ||
            (lat != null && (lat.abs() > 90 || lon!.abs() > 180)) ||
            (accuracy != null && accuracy < 0)) {
          throw const AdminFailure();
        }
        return AdminLocation(
          type: r['observation_type'] as String,
          provider: r['provider'] as String?,
          receivedAt: journalTimestamp(r['server_received_at']),
          latitude: lat,
          longitude: lon,
          accuracyMeters: accuracy,
        );
      }).toList()..sort((a, b) => a.receivedAt.compareTo(b.receivedAt));
      await _authorize();
      return locations;
    } catch (_) {
      throw const AdminFailure();
    }
  }
}
