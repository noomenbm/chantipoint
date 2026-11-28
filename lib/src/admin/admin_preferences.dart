import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../auth/authorized_user.dart';
import 'admin_browser.dart' as browser;
import 'admin_models.dart';

final class AdminSelection {
  const AdminSelection(this.month, this.employeeId);
  final AdminMonth month;
  final String? employeeId;
}

/// One tab-scoped selection, never credentials, names or attendance data.
/// A different account/company discards the previous owner's selection.
final class AdminPreferences {
  AdminPreferences({String? Function()? read, void Function(String?)? write})
    : _read = read ?? browser.readAdminPreferences,
      _write = write ?? browser.writeAdminPreferences;
  final String? Function() _read;
  final void Function(String?) _write;
  String? _fallback;
  bool _useFallback = false;
  static final _uuid = RegExp(r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$');

  String _owner(AuthorizedUser user) => sha256
      .convert(utf8.encode(jsonEncode([user.companyId, user.profileId])))
      .toString();

  AdminSelection? restore(AuthorizedUser user) {
    try {
      String? raw;
      try {
        raw = _useFallback ? _fallback : _read();
      } catch (_) {
        _useFallback = true;
        raw = _fallback; // Storage can be disabled by browser policy.
      }
      if (raw == null) return null;
      if (raw.length > 512) throw const FormatException();
      final value = jsonDecode(raw);
      if (value is! Map || value['owner'] != _owner(user)) {
        clear();
        return null;
      }
      final year = value['year'],
          month = value['month'],
          id = value['employee'];
      if (year is! int ||
          month is! int ||
          (id != null && (id is! String || !_uuid.hasMatch(id)))) {
        throw const FormatException();
      }
      return AdminSelection(AdminMonth(year, month), id as String?);
    } catch (_) {
      clear();
      return null;
    }
  }

  void save(AuthorizedUser user, AdminMonth month, String? employeeId) {
    final value = jsonEncode({
      'owner': _owner(user),
      'year': month.year,
      'month': month.month,
      'employee': employeeId != null && _uuid.hasMatch(employeeId)
          ? employeeId
          : null,
    });
    _fallback = value;
    try {
      _write(value);
      _useFallback = false;
    } catch (_) {
      _useFallback = true;
      /* Keep this instance's memory fallback. */
    }
  }

  void clear() {
    _fallback = null;
    try {
      _write(null);
      _useFallback = false;
    } catch (_) {
      _useFallback = true;
      /* No storage available. */
    }
  }
}
