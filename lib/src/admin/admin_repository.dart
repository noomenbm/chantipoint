import 'admin_models.dart';

abstract interface class AdminRepository {
  bool get isCurrent;
  Future<AdminSnapshot> loadMonth(AdminMonth month);
  Future<List<AdminLocation>> loadLocations(AdminSession session);
}

final class AdminFailure implements Exception {
  const AdminFailure();
  String get message =>
      'Les données ne peuvent pas être chargées. Vérifiez votre accès '
      'administrateur et votre connexion, puis réessayez.';
}
