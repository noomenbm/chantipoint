import 'dart:math';

final employeeUuid = RegExp(r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$');

String employeeRequestId() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  final h = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

final class ManagedEmployee {
  const ManagedEmployee({
    required this.id,
    required this.name,
    required this.email,
    required this.status,
    required this.updatedAt,
    this.number,
    this.isAdministrator = false,
    this.managedInvitation = false,
  });
  final String id, name, email, status, updatedAt;
  final String? number;
  final bool isAdministrator, managedInvitation;
}

abstract interface class EmployeeManagementRepository {
  bool get isCurrent;
  Future<List<ManagedEmployee>> load();
  Future<void> change(Map<String, Object?> request);
  Future<String> invite({
    required String name,
    required String email,
    String? number,
  });
  Future<String> reissue(String profileId);
}

final class EmployeeManagementFailure implements Exception {
  const EmployeeManagementFailure([this.code = 'management_unavailable']);
  final String code;
  String get message => switch (code) {
    'management_denied' => 'Votre accès doit être vérifié. Reconnectez-vous.',
    'administrator_protected' =>
      'Les comptes administrateurs sont protégés dans cette section.',
    'employee_duplicate' => 'Ce courriel ou numéro est déjà utilisé. Actualisez la liste avant de réessayer.',
    'employee_session_active' => 'Terminez et synchronisez la session de travail avant de désactiver ce compte.',
    'management_conflict' =>
      'Ce compte a changé. Actualisez la liste avant de le modifier.',
    'invitation_busy' =>
      'Une invitation est en préparation. Réessayez dans 90 secondes.',
    'invitation_unavailable' => 'Cette invitation n’est plus disponible. Actualisez la liste ou demandez un nouveau lien.',
    'management_invalid' =>
      'Vérifiez le nom, le courriel et le numéro de l’employé.',
    _ => 'Opération non confirmée. Réessayez la même opération ou actualisez la liste avant de la modifier.',
  };
}
