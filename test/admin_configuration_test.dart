import 'dart:convert';

import 'package:chantipoint/admin_main.dart' show adminPublicConfiguration;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('browser accepts public publishable or legacy anon keys only', () {
    const url = 'https://fictional.example.test';
    expect(
      adminPublicConfiguration(url, 'sb_publishable_fictional_public_key'),
      isTrue,
    );
    String jwt(String role) =>
        'e30.${base64Url.encode(utf8.encode(jsonEncode({'role': role}))).replaceAll('=', '')}.c2ln';
    expect(adminPublicConfiguration(url, jwt('anon')), isTrue);
    expect(adminPublicConfiguration(url, jwt('service_role')), isFalse);
    expect(adminPublicConfiguration(url, 'sb_secret_do_not_bundle'), isFalse);
    expect(adminPublicConfiguration(url, ''), isFalse);
    expect(
      adminPublicConfiguration(
        'http://public.example.test',
        'sb_publishable_fictional_public_key',
      ),
      isFalse,
    );
  });
}
