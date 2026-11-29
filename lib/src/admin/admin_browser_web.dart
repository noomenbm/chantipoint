import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

const _preferencesKey = 'chantipoint.admin.filters.v1';

Uri? takeEmployeeInvitationLocation() {
  final uri = Uri.parse(web.window.location.href);
  if (!uri.fragment.split('&').any((s) => s.startsWith('invitation='))) {
    return null;
  }
  // Tokens stay in memory only; remove them from the address/history before
  // initializing Auth. URL fragments are never sent to Pages or as referrers.
  web.window.history.replaceState(
    null,
    '',
    '${web.window.location.pathname}${web.window.location.search}',
  );
  return uri;
}

void openAdminMap(Uri uri) {
  final anchor = web.HTMLAnchorElement()
    ..href = uri.toString()
    ..target = '_blank'
    ..rel = 'noopener noreferrer'
    ..referrerPolicy = 'no-referrer';
  anchor.click();
}

String? readAdminPreferences() =>
    web.window.sessionStorage.getItem(_preferencesKey);

void writeAdminPreferences(String? value) {
  if (value == null) {
    web.window.sessionStorage.removeItem(_preferencesKey);
  } else {
    web.window.sessionStorage.setItem(_preferencesKey, value);
  }
}

void downloadAdminWorkbook(Uint8List bytes, String filename) {
  final blob = web.Blob(
    [bytes.toJS].toJS,
    web.BlobPropertyBag(
      type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    ),
  );
  final url = web.URL.createObjectURL(blob);
  final anchor = web.HTMLAnchorElement()
    ..href = url
    ..download = filename;
  try {
    web.document.body!.appendChild(anchor);
    anchor.click();
  } finally {
    anchor.remove();
    // Allow Chrome to start consuming the Blob before releasing the URL.
    Timer(const Duration(seconds: 30), () => web.URL.revokeObjectURL(url));
  }
}
