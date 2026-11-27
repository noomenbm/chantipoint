import 'package:timezone/timezone.dart' as tz;

import '../attendance/attendance_models.dart' show WorkSession;
import '../time/business_time.dart';

/// Calendar bounds in Montréal, represented as authoritative UTC instants.
final class AdminMonth {
  AdminMonth(this.year, this.month) {
    if (year < 2000 || year > 2100 || month < 1 || month > 12) {
      throw ArgumentError('Invalid business month');
    }
  }
  factory AdminMonth.now() {
    final now = toBusinessTime(DateTime.now());
    return AdminMonth(now.year, now.month);
  }
  final int year, month;
  DateTime get fromUtc =>
      tz.TZDateTime(businessTimeLocation(), year, month).toUtc();
  DateTime get untilUtc =>
      tz.TZDateTime(businessTimeLocation(), year, month + 1).toUtc();

  bool overlaps(WorkSession session) =>
      session.startedAt.isBefore(untilUtc) &&
      (session.endedAt == null || session.endedAt!.isAfter(fromUtc));

  /// Exact durations, clipped to the month; never extrapolate open/voided work.
  Duration contribution(WorkSession session) {
    if (!overlaps(session) ||
        session.isActive ||
        session.lifecycleStatus == 'voided') {
      return Duration.zero;
    }
    final start = session.startedAt.isBefore(fromUtc)
        ? fromUtc
        : session.startedAt;
    final end = session.endedAt!.isAfter(untilUtc)
        ? untilUtc
        : session.endedAt!;
    return end.difference(start);
  }
}

final class AdminEmployee {
  const AdminEmployee({
    required this.id,
    required this.name,
    required this.email,
    required this.status,
  });
  final String id, name, email, status;
}

final class AdminSession {
  const AdminSession({
    required this.employeeId,
    required this.session,
    required this.monitoringStatus,
  });
  final String employeeId, monitoringStatus;
  final WorkSession session;
  bool get needsReview => const {
    'anomaly_open',
    'correction_pending',
    'disputed',
  }.contains(session.reviewStatus);
}

final class AdminLocation {
  const AdminLocation({
    required this.type,
    required this.receivedAt,
    this.provider,
    this.latitude,
    this.longitude,
    this.accuracyMeters,
  });
  final String type;
  final DateTime receivedAt;
  final String? provider;
  final double? latitude, longitude, accuracyMeters;
}

final class AdminSnapshot {
  AdminSnapshot({
    required this.companyName,
    required List<AdminEmployee> employees,
    required List<AdminSession> sessions,
  }) : employees = List.unmodifiable(employees),
       sessions = List.unmodifiable(sessions);
  final String companyName;
  final List<AdminEmployee> employees;
  final List<AdminSession> sessions;
}

/// Export-ready: sum exact durations before presentation rounding.
final class AttendanceTotals {
  const AttendanceTotals({
    this.completed = 0,
    this.incomplete = 0,
    this.voided = 0,
    this.needingReview = 0,
    this.duration = Duration.zero,
  });
  factory AttendanceTotals.calculate(
    AdminMonth month,
    Iterable<AdminSession> sessions,
  ) {
    var complete = 0, incomplete = 0, voided = 0, review = 0;
    var duration = Duration.zero;
    for (final row in sessions) {
      final s = row.session;
      if (!month.overlaps(s)) continue;
      if (row.needsReview) review++;
      if (s.isActive) {
        incomplete++;
      } else if (s.lifecycleStatus == 'voided') {
        voided++;
      } else {
        complete++;
        duration += month.contribution(s);
      }
    }
    return AttendanceTotals(
      completed: complete,
      incomplete: incomplete,
      voided: voided,
      needingReview: review,
      duration: duration,
    );
  }
  final int completed, incomplete, voided, needingReview;
  final Duration duration;
}

String attendanceDuration(Duration value) =>
    '${value.inHours} h ${(value.inMinutes % 60).toString().padLeft(2, '0')}';

String adminLabel(String value) => switch (value) {
  'active' => 'En cours',
  'closed_manual' => 'Terminée manuellement',
  'closed_automatic' => 'Terminée automatiquement',
  'closed_admin' => 'Terminée par un administrateur',
  'voided' => 'Annulée',
  'normal' => 'Normal',
  'anomaly_open' => 'À examiner',
  'correction_pending' => 'Correction en attente',
  'reviewed' => 'Examinée',
  'corrected' => 'Corrigée',
  'disputed' => 'Contestée',
  'factory' => 'Usine',
  'external_worksite' => 'Chantier extérieur',
  'location_unverified' => 'Lieu non vérifié',
  'not_applicable' => 'Sans objet',
  'pending' => 'En attente',
  'enabled' => 'Activé',
  'disabled_detected' => 'Désactivation détectée',
  'permission_revoked_detected' => 'Permission retirée',
  'unavailable' => 'Indisponible',
  'inconclusive' => 'Non concluant',
  'stopped' => 'Arrêté',
  'check_in_location' => 'Localisation à l’entrée',
  'checkout_location' => 'Localisation à la sortie',
  'geofence_exit' => 'Sortie de zone',
  'geofence_enter' => 'Entrée dans la zone',
  'periodic_observation' => 'Observation périodique',
  'gps' => 'GPS',
  'network' => 'Réseau',
  'fused' => 'Localisation combinée',
  'geofence' => 'Zone géographique',
  'platform_event' => 'Événement système',
  'emulator' => 'Émulateur',
  _ => 'Non renseigné',
};

String employeeStatus(String value) => switch (value) {
  'active' => 'Actif',
  'disabled' => 'Désactivé',
  'invited' => 'Invité',
  'archived' => 'Archivé',
  _ => 'Inconnu',
};
