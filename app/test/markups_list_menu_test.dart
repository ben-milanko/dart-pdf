// The markups list in the DartPDF app: the menu row and the palette open it,
// and its CSV goes through the app's own save path.
import 'dart:io';

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:dart_pdf_editor/src/ui_pause.dart';
import 'package:dart_pdf_editor_app/editor_screen.dart';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SaveDialog extends FileSelectorPlatform {
  _SaveDialog(this.path);

  /// Where the person chooses to save, or null when they cancel.
  final String? path;
  final suggested = <String?>[];

  @override
  Future<FileSaveLocation?> getSaveLocation({
    List<XTypeGroup>? acceptedTypeGroups,
    SaveDialogOptions options = const SaveDialogOptions(),
  }) async {
    suggested.add(options.suggestedName);
    return path == null ? null : FileSaveLocation(path!);
  }
}

void main() {
  late PdfEditingPreferences prefs;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    prefs = PdfEditingPreferences();
    // a cold test process is slow enough to split even a small read
    PdfUiPause.debugSlice = const Duration(minutes: 1);
  });
  tearDown(() {
    PdfUiPause.debugSlice = null;
    prefs.dispose();
  });

  final desktop = TargetPlatformVariant.only(TargetPlatform.linux);

  Future<void> pump(WidgetTester tester, {bool withDocument = true}) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: EditorScreen(
        prefs: prefs,
        initialDocument: withDocument
            ? (bytes: buildMarkedUpDrawing(), title: 'Level 1.pdf')
            : null,
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
  }

  testWidgets('the menu opens and closes the list', (tester) async {
    await pump(tester);
    for (final open in [true, false]) {
      await tester.tap(find.byTooltip('DartPDF menu'));
      await tester.pumpAndSettle();
      final row = find.byKey(const ValueKey('menu-markups-list'));
      if (row.evaluate().isEmpty) {
        final more = find.byKey(const ValueKey('menu-group-more-tools'));
        await tester.ensureVisible(more);
        await tester.tap(more);
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(
          find.byType(PdfMarkupsPanel), open ? findsOneWidget : findsNothing);
      expect(prefs.showMarkupsPanel, open);
    }
  }, variant: desktop);

  testWidgets('no document, no menu row', (tester) async {
    await pump(tester, withDocument: false);
    await tester.tap(find.byTooltip('DartPDF menu'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('menu-markups-list')), findsNothing);
  }, variant: desktop);

  testWidgets('the palette finds it once, by what people call it',
      (tester) async {
    await pump(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    for (final query in ['markups list', 'csv']) {
      await tester.enterText(find.byType(TextField).last, query);
      await tester.pumpAndSettle();
      expect(find.text('Markups list'), findsOneWidget, reason: query);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(PdfMarkupsPanel), findsOneWidget);
  }, variant: desktop);

  for (final (name, folder, message) in [
    ('saves', 'ok', 'Saved'),
    ('says when it could not', 'missing', 'fail'),
    ('is quiet when cancelled', null, null),
  ]) {
    testWidgets('export $name', (tester) async {
      final directory = Directory.systemTemp.createTempSync('markups-csv');
      addTearDown(() => directory.deleteSync(recursive: true));
      Directory('${directory.path}/ok').createSync();
      final original = FileSelectorPlatform.instance;
      addTearDown(() => FileSelectorPlatform.instance = original);
      final file = File('${directory.path}/$folder/list.csv');
      final dialog = _SaveDialog(folder == null ? null : file.path);
      FileSelectorPlatform.instance = dialog;
      prefs.showMarkupsPanel = true;
      await pump(tester);
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('pdf-markups-export')));
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(dialog.suggested, ['Level 1-markups.csv']);
      expect(file.existsSync(), folder == 'ok');
      if (folder == 'ok') {
        final bytes = file.readAsBytesSync();
        expect(bytes.take(3), [0xEF, 0xBB, 0xBF]);
        expect(String.fromCharCodes(bytes), contains('Priya Nair'));
      }
      expect(
          find.textContaining(
              RegExp(message ?? 'saved|fail|could', caseSensitive: false)),
          message == null ? findsNothing : findsWidgets);
      expect(prefs.showMarkupsPanel, isTrue);
      await tester.pump(const Duration(seconds: 10));
    }, variant: desktop);
  }
}
