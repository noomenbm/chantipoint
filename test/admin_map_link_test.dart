import 'package:chantipoint/src/admin/admin_map_link.dart';
import 'package:chantipoint/src/admin/admin_models.dart';
import 'package:chantipoint/src/admin/admin_session_details.dart';
import 'package:chantipoint/src/attendance/attendance_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/admin_fixture.dart';

class Locations extends FakeAdminRepository {
  @override
  Future<List<AdminLocation>> loadLocations(AdminSession session) async => [
    AdminLocation(
      type: 'check_in_location',
      receivedAt: DateTime.utc(2026, 11),
      latitude: 45.5017123,
      longitude: -73.5673123,
      accuracyMeters: 12.5,
    ),
    AdminLocation(
      type: 'checkout_location',
      receivedAt: DateTime.utc(2026, 11),
    ),
    AdminLocation(
      type: 'checkout_location',
      receivedAt: DateTime.utc(2026, 11),
      latitude: 91,
      longitude: 0,
      accuracyMeters: double.nan,
    ),
  ];
}

void main() {
  test(
    'OSM uses exact recorded latitude/longitude, including zero and edges',
    () {
      for (final (lat, lon) in [
        (45.5017123, -73.5673123),
        (0.0, 0.0),
        (-90.0, 180.0),
      ]) {
        final uri = recordedGpsMapUri(lat, lon)!;
        expect(uri.scheme, 'https');
        expect(uri.host, 'www.openstreetmap.org');
        expect(uri.queryParameters, {
          'mlat': lat.toString(),
          'mlon': lon.toString(),
        });
        expect(uri.fragment, 'map=18/$lat/$lon');
      }
    },
  );
  test('missing, out-of-range and non-finite coordinates have no link', () {
    for (final (lat, lon) in <(double?, double?)>[
      (null, 0),
      (0, null),
      (91, 0),
      (0, -181),
      (double.nan, 0),
      (0, double.infinity),
    ]) {
      expect(recordedGpsMapUri(lat, lon), isNull);
    }
  });
  testWidgets(
    'only click opens map; numeric coordinates and metres stay visible',
    (tester) async {
      final opened = <Uri>[];
      final repository = Locations();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: AdminSessionDetails(
                employee: repository.snapshot.employees.single,
                session: AdminSession(
                  employeeId: staffProfile,
                  monitoringStatus: 'stopped',
                  session: WorkSession.fromJson(adminSessionRow()),
                ),
                month: AdminMonth(2026, 11),
                repository: repository,
                onBack: () {},
                onOpenMap: opened.add,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(opened, isEmpty);
      expect(find.text('Ouvrir sur la carte'), findsOneWidget);
      expect(
        find.text('Coordonnées : 45.5017123, -73.5673123'),
        findsOneWidget,
      );
      expect(find.text('Précision annoncée : 12.5 m'), findsOneWidget);
      expect(find.text('Coordonnées indisponibles'), findsNWidgets(2));
      await tester.ensureVisible(find.text('Ouvrir sur la carte'));
      await tester.tap(find.text('Ouvrir sur la carte'));
      expect(opened.single, recordedGpsMapUri(45.5017123, -73.5673123));
      repository.current = false;
      await tester.tap(find.text('Ouvrir sur la carte'));
      expect(opened, hasLength(1));
    },
  );
}
