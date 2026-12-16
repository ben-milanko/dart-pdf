// Non-English locales under a material_ui MaterialApp. Before Flutter 3.50.2
// the generated DartPdfEditorLocalizations.localizationsDelegates listed the
// legacy flutter_localizations delegates, so an app that registered it got no
// material_ui MaterialLocalizations for, say, Ukrainian (material_ui's own
// defaults are English-only): before the wrapper filled them in, the editor
// crashed there. 3.50.2's gen-l10n lists material_ui's delegates instead
// (flutter/flutter#197319); the test accepts either generation, since the
// package still supports 3.50.0. PdfEditorLocalizations.delegates is the list
// to register.

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/pump_host.dart';

Future<void> _pump(WidgetTester tester, Widget child,
    {required Locale locale,
    required List<LocalizationsDelegate<dynamic>> delegates}) async {
  tester.view.physicalSize = const Size(1000, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addTearDown(() => tester.pumpWidget(const SizedBox()));
  await tester.pumpWidget(MaterialApp(
    locale: locale,
    localizationsDelegates: delegates,
    supportedLocales: DartPdfEditorLocalizations.supportedLocales,
    home: Scaffold(body: child),
  ));
  await tester.pumpAndSettle();
}

/// Opens a stock dialog from the editor (running [check] on its context),
/// its text field's context menu, and a notice with Undo.
Future<void> _exercise(WidgetTester tester,
    {void Function(BuildContext dialog)? check}) async {
  final context = pdfEditorContext(tester);
  showPdfTextPrompt(context, title: 'Name', initial: 'hello');
  await tester.pumpAndSettle();
  final field = find.byKey(const ValueKey('pdf-text-prompt-field'));
  expect(field, findsOneWidget);
  await tester.tap(field,
      kind: PointerDeviceKind.mouse, buttons: kSecondaryMouseButton);
  await tester.pumpAndSettle();
  expect(find.byKey(const ValueKey('pdf-text-context-menu')), findsOneWidget);
  check?.call(tester.element(field));
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await tester.pumpAndSettle();
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await tester.pumpAndSettle();
  PdfEditorPresenter.of(context)
      .notice(context, PdfEditorNotice('x', onUndo: () {}));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
      'uk with the generated (legacy) delegate list: the editor builds and '
      'its dialogs, menus and notices work', (tester) async {
    await _pump(tester, PdfEditorView(bytes: buildMultiPagePdf(2)),
        locale: const Locale('uk'),
        delegates: DartPdfEditorLocalizations.localizationsDelegates);
    // A list generated before 3.50.2 is the host's own misconfiguration,
    // reported once by its Localizations (material_ui's app defaults are
    // English-only) - not an editor error. 3.50.2's list reports nothing.
    final hostError = tester.takeException();
    if (hostError != null) {
      expect('$hostError', contains('is not supported'));
    }
    expectNoHostErrors(tester);
    await _exercise(tester, check: (dialog) {
      // the wrapper supplied material_ui's Ukrainian strings
      expect(MaterialLocalizations.of(dialog).cancelButtonLabel,
          isNot(const DefaultMaterialLocalizations().cancelButtonLabel));
      expect(pdfL10n(dialog).localeName, 'uk');
    });
    expectNoHostErrors(tester);
  });

  testWidgets('de with PdfEditorLocalizations.delegates', (tester) async {
    await _pump(tester, PdfEditorView(bytes: buildMultiPagePdf(2)),
        locale: const Locale('de'),
        delegates: PdfEditorLocalizations.delegates);
    expectNoHostErrors(tester);
    // a host that registers the list needs no wrapper at all
    final hostElement = tester.element(find.byType(PdfMaterialHost).first);
    Element? child;
    hostElement.visitChildren((c) => child = c);
    expect(child!.widget, isA<Builder>());

    await _exercise(tester, check: (dialog) {
      expect(MaterialLocalizations.of(dialog).cancelButtonLabel, 'Abbrechen');
    });
    expect(find.text('Rückgängig'), findsOneWidget); // the notice's Undo
    expectNoHostErrors(tester);
  });

  testWidgets('ar (right-to-left) with PdfEditorLocalizations.delegates',
      (tester) async {
    await _pump(tester, PdfReader(bytes: buildMultiPagePdf(2)),
        locale: const Locale('ar'),
        delegates: PdfEditorLocalizations.delegates);
    expect(Directionality.of(pdfEditorContext(tester)), TextDirection.rtl);
    await _exercise(tester);
    expectNoHostErrors(tester);
  });

  testWidgets(
      'ckb (right-to-left, no framework translation) with '
      'PdfEditorLocalizations.delegates', (tester) async {
    await _pump(tester, PdfReader(bytes: buildMultiPagePdf(2)),
        locale: const Locale('ckb'),
        delegates: PdfEditorLocalizations.delegates);
    // the fallbacks resolve every type, so the host's Localizations reports
    // no unsupported delegate, and lay the editor out right to left
    expectNoHostErrors(tester);
    final context = pdfEditorContext(tester);
    expect(Directionality.of(context), TextDirection.rtl);
    expect(pdfL10n(context).localeName, 'ckb');
    await _exercise(tester, check: (dialog) {
      expect(MaterialLocalizations.of(dialog).cancelButtonLabel,
          const DefaultMaterialLocalizations().cancelButtonLabel);
    });
    expectNoHostErrors(tester);
  });
}
