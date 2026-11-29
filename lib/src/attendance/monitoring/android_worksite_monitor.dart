import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../attendance_models.dart';
import '../attendance_operation_transport.dart';
import '../attendance_request_authority.dart';
import 'development_worksite_monitor.dart';

final class AndroidWorksiteMonitor implements WorksiteMonitorPlatform {
  const AndroidWorksiteMonitor();
  static const channel = MethodChannel('chantipoint/development_geofencing');
  @override
  Future<bool> reconcile(
    Map<String, Object>? registration, {
    String? reason,
  }) async =>
      await channel.invokeMethod<bool>('reconcile', {
        'registration': registration,
        'reason': reason,
      }) ??
      false;
}

/// Reuses the CURRENT attendance authority and existing owner-scoped SELECT/RLS.
/// The center is the original check-in evidence, never a new/recent GPS fix.
final class ScopedWorksiteAnchorReader {
  const ScopedWorksiteAnchorReader(this.authority, this.client);
  final AttendanceRequestAuthority authority;
  final http.Client client;
  Future<WorksiteAnchor?> read(
    AttendanceOperationIdentity identity,
    WorkSession session,
  ) async {
    final scope = await authority.acquire(identity);
    if (!scope.isCurrent || !authority.isCurrent(identity)) return null;
    final binding = identity.binding;
    final uri = scope.projectUrl.replace(
      path: '/rest/v1/location_observations',
      queryParameters: {
        'select': 'work_session_id,company_id,employee_profile_id,latitude,longitude,accuracy_meters,device_observed_at',
        'work_session_id': 'eq.${session.id}',
        'company_id': 'eq.${binding.companyId}',
        'employee_profile_id': 'eq.${binding.profileId}',
        'observation_type': 'eq.check_in_location',
        'limit': '2',
      },
    );
    final response = await client.get(
      uri,
      headers: {
        'apikey': scope.publishableKey,
        'Authorization': 'Bearer ${scope.accessToken}',
      },
    );
    if (!scope.isCurrent ||
        !authority.isCurrent(identity) ||
        response.statusCode != 200 ||
        response.bodyBytes.length > 8192) {
      return null;
    }
    final rows = jsonDecode(response.body);
    if (rows is! List || rows.length != 1 || rows.single is! Map) return null;
    final r = rows.single as Map;
    if (r['work_session_id'] != session.id ||
        r['company_id'] != binding.companyId ||
        r['employee_profile_id'] != binding.profileId) {
      return null;
    }
    final time = DateTime.tryParse(r['device_observed_at'] as String? ?? '');
    if (time == null ||
        time.difference(session.startedAt).abs() > const Duration(minutes: 2)) {
      return null;
    }
    if (r['latitude'] is! num ||
        r['longitude'] is! num ||
        r['accuracy_meters'] is! num) {
      return null;
    }
    return WorksiteAnchor(
      (r['latitude'] as num).toDouble(),
      (r['longitude'] as num).toDouble(),
      (r['accuracy_meters'] as num).toDouble(),
    );
  }
}
