import 'dart:io';

import 'package:dart_pdf_editor_app/l10n/app_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

/// The App Store reads an app's languages from CFBundleLocalizations. Without
/// it the listing says English only, whatever the app itself can show.
void main() {
  for (final platform in ['ios', 'macos']) {
    test('$platform declares every shipped language', () {
      final plist = File('$platform/Runner/Info.plist').readAsStringSync();
      final array = RegExp(
              r'<key>CFBundleLocalizations</key>\s*<array>(.*?)</array>',
              dotAll: true)
          .firstMatch(plist)!
          .group(1)!;
      final declared = RegExp('<string>(.*?)</string>')
          .allMatches(array)
          .map((m) => m.group(1)!)
          .toSet();
      expect(declared, {
        for (final locale in AppLocalizations.supportedLocales)
          locale.toLanguageTag() == 'zh' ? 'zh-Hans' : locale.toLanguageTag(),
      });
    });
  }
}
