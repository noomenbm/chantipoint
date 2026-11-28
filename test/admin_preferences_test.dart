import 'dart:convert';

import 'package:chantipoint/src/admin/admin_models.dart';
import 'package:chantipoint/src/admin/admin_preferences.dart';
import 'package:chantipoint/src/auth/authorized_user.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/admin_fixture.dart';

void main() {
  String? stored;
  AdminPreferences preferences() =>
      AdminPreferences(read: () => stored, write: (value) => stored = value);
  setUp(() => stored = null);
  test(
    'month/year/employee survive recreation without names or attendance',
    () {
      preferences().save(adminUser, AdminMonth(2026, 10), staffProfile);
      final restored = preferences().restore(adminUser)!;
      expect(restored.month.year, 2026);
      expect(restored.month.month, 10);
      expect(restored.employeeId, staffProfile);
      expect((jsonDecode(stored!) as Map).keys, [
        'owner',
        'year',
        'month',
        'employee',
      ]);
      expect(stored, isNot(contains(adminUser.email)));
      expect(stored, isNot(contains(adminUser.profileId)));
    },
  );
  test('another account or company clears the previous employee filter', () {
    for (final user in [
      const AuthorizedUser(
        profileId: staffProfile,
        companyId: adminCompany,
        displayName: 'Autre',
        email: 'other@example.test',
        roles: {AuthorizedRole.administrator},
      ),
      const AuthorizedUser(
        profileId: adminProfile,
        companyId: otherAdminCompany,
        displayName: 'Autre',
        email: 'other@example.test',
        roles: {AuthorizedRole.administrator},
      ),
    ]) {
      preferences().save(adminUser, AdminMonth(2026, 10), staffProfile);
      expect(preferences().restore(user), isNull);
      expect(stored, isNull);
    }
  });
  test(
    'logout clears selection; corrupt and out-of-range state is discarded',
    () {
      final prefs = preferences();
      prefs.save(adminUser, AdminMonth(2026, 10), staffProfile);
      prefs.clear();
      expect(prefs.restore(adminUser), isNull);
      for (final raw in ['not json', '[]', 'x' * 513]) {
        stored = raw;
        expect(prefs.restore(adminUser), isNull);
        expect(stored, isNull);
      }
      prefs.save(adminUser, AdminMonth(2026, 10), staffProfile);
      final raw = jsonDecode(stored!) as Map<String, dynamic>;
      raw['month'] = 13;
      stored = jsonEncode(raw);
      expect(prefs.restore(adminUser), isNull);
    },
  );
  test('disabled browser storage uses only a clearable in-memory fallback', () {
    final prefs = AdminPreferences(
      read: () => throw StateError('disabled'),
      write: (_) => throw StateError('disabled'),
    );
    prefs.save(adminUser, AdminMonth(2026, 10), staffProfile);
    expect(prefs.restore(adminUser)!.month.month, 10);
    prefs.clear();
    expect(prefs.restore(adminUser), isNull);
  });
}
