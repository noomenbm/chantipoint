import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'src/attendance/monitoring/geofence_field_test_app.dart';

/// Deliberately independent from normal composition, Auth and Supabase.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  const enabled = bool.fromEnvironment('DEVELOPMENT_GEOFENCING_FIELD_TEST');
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
      home:
          kDebugMode &&
              !kIsWeb &&
              defaultTargetPlatform == TargetPlatform.android &&
              enabled
          ? const GeofenceFieldTestPage()
          : const Scaffold(
              body: Center(child: Text('Test isolé indisponible.')),
            ),
    ),
  );
}
