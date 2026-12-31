// flutter run -d windows -t tool/crash_note_preview.dart
//   --dart-define=LOCALE=zh_Hant --dart-define=DARK=true
import 'dart:convert';

import 'package:dart_pdf_editor_app/app_theme.dart';
import 'package:dart_pdf_editor_app/crash_note.dart';
import 'package:dart_pdf_editor_app/crash_note_dialog.dart';
import 'package:dart_pdf_editor_app/l10n/app_delegates.dart';
import 'package:dart_pdf_editor_app/l10n/app_localizations.dart';
import 'package:dart_pdf_editor_app/recents.dart';
import 'package:dart_pdf_editor_app/welcome_screen.dart';
import 'package:material_ui/material_ui.dart';

const example = '''DartPDF crash note 1
App: 16.7.1 (65), Microsoft Store
System: Windows 10.0.26100.2894, x64
Graphics: NVIDIA 10de:2504, driver 31.0.15.3623
Stopped: c0000005
Where:
flutter_windows.dll+0x12ab34
dart_pdf_editor_app.exe+0x1f20''';

void main() {
  const tag = String.fromEnvironment('LOCALE', defaultValue: 'en');
  const dark = bool.fromEnvironment('DARK');
  final recents = RecentsStore();
  var shown = false;
  runApp(MaterialApp(
    localizationsDelegates: appLocalizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: AppLocalizations.supportedLocales.firstWhere(
        (locale) => locale.toLanguageTag() == tag.replaceAll('_', '-')),
    theme: appTheme(dark ? Brightness.dark : Brightness.light),
    home: Builder(builder: (context) {
      if (!shown) {
        shown = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) {
            showCrashNote(context, CrashNote.parse(ascii.encode(example))!,
                (send) async => send ? CrashAnswer.sent : CrashAnswer.declined);
          }
        });
      }
      return Scaffold(
          body: WelcomeScreen(
              recents: recents, onOpen: () {}, onOpenRecent: (_) {}));
    }),
  ));
}
