import 'package:dart_pdf_editor_app/l10n/app_localizations.dart';
import 'package:dart_pdf_editor_app/language_names.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('regional English choices have distinct language-picker labels', () {
    expect(
        AppLocalizations.supportedLocales, contains(const Locale('en', 'AU')));
    expect(
        AppLocalizations.supportedLocales, contains(const Locale('en', 'GB')));
    expect(
        languageDisplayName(const Locale('en', 'AU')), 'English (Australia)');
    expect(languageDisplayName(const Locale('en', 'GB')),
        'English (United Kingdom)');
    expect(languageDisplayName(const Locale('en')), 'English');
  });
}
