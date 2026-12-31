import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  // runSigstoreSignIn listens on loopback for the browser redirect.
  for (final profile in ['Release', 'AdHoc']) {
    test('macOS $profile allows the email signing callback', () {
      final plist =
          File('macos/Runner/$profile.entitlements').readAsStringSync();
      expect(
        plist,
        matches(RegExp(
            r'<key>com\.apple\.security\.network\.server</key>\s*<true\s*/>')),
      );
    });
  }
}
