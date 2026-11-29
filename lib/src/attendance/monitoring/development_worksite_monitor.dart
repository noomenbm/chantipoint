import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../attendance_models.dart';
import '../attendance_operation_transport.dart';

final class WorksiteAnchor {
  const WorksiteAnchor(this.latitude, this.longitude, this.accuracyMeters);
  final double latitude, longitude, accuracyMeters;
  bool suitable(int radius) =>
      latitude.isFinite &&
      longitude.isFinite &&
      accuracyMeters.isFinite &&
      latitude.abs() <= 90 &&
      longitude.abs() <= 180 &&
      accuracyMeters > 0 &&
      accuracyMeters <= radius / 2;
}

abstract interface class WorksiteMonitorPlatform {
  /// Null removes monitoring. Reasons are fixed technical codes, never absence.
  Future<bool> reconcile(Map<String, Object>? registration, {String? reason});
}

/// Optional side effect of VERIFIED canonical attendance only. No attendance,
/// note, authentication or backend mutation API is available to this component.
final class DevelopmentWorksiteMonitor {
  DevelopmentWorksiteMonitor({
    required this.platform,
    required this.isCurrent,
    required this.readAnchor,
    this.enabled = false,
    this.radius = 100,
  }) {
    if (radius != 100 && radius != 150) throw ArgumentError.value(radius);
  }
  final WorksiteMonitorPlatform platform;
  final bool Function(AttendanceOperationIdentity) isCurrent;
  final Future<WorksiteAnchor?> Function(
    AttendanceOperationIdentity,
    WorkSession,
  )
  readAnchor;
  final bool enabled;
  final int radius;
  Future<void> _tail = Future.value();
  int _revision = 0;
  String? _selected;
  bool _closed = false;

  Future<void> _enqueue(Future<void> Function() action) {
    // Monitoring failure cannot reject attendance or block its durable journal.
    return _tail = _tail.then((_) => action()).catchError((Object _) {});
  }

  Future<void> invalidate() {
    ++_revision;
    _selected = null;
    if (!enabled) return Future.value();
    return _enqueue(() async {
      await platform.reconcile(null);
    });
  }

  Future<void> observe(
    AttendanceOperationIdentity identity,
    WorkSession? session,
  ) async {
    if (!enabled || _closed) return;
    if (!isCurrent(identity) ||
        session?.isActive != true ||
        session!.locationContext != 'external_worksite') {
      await invalidate();
      return;
    }
    final owner = sha256
        .convert(utf8.encode(identity.binding.storageIdentity))
        .toString();
    final selection = '$owner:${identity.generation}:${session.id}';
    if (_selected == selection) return;
    final revision = ++_revision;
    _selected = selection;
    await _enqueue(() async {
      await platform.reconcile(null);
    });
    bool current() => !_closed && revision == _revision && isCurrent(identity);
    if (!current()) return;
    WorksiteAnchor? anchor;
    try {
      anchor = await readAnchor(identity, session);
    } catch (_) {
      // Scoped read/network failure is an unavailable observation, never EXIT.
    }
    if (!current()) return;
    final registration = anchor?.suitable(radius) == true
        ? <String, Object>{
            'owner': owner,
            'session': session.id,
            'latitude': anchor!.latitude,
            'longitude': anchor.longitude,
            'accuracy': anchor.accuracyMeters,
            'radius': radius,
          }
        : null;
    await _enqueue(() async {
      if (!current()) return;
      var registered = false;
      try {
        registered = await platform.reconcile(
          registration,
          reason: registration == null ? 'check_in_evidence_unavailable' : null,
        );
      } finally {
        if (!registered && current()) {
          _selected = null; // Retry on a later canonical refresh only.
        }
      }
    });
  }

  Future<void> close() {
    _closed = true;
    return invalidate();
  }
}
