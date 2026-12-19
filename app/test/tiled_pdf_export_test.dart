import 'dart:async';

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:dart_pdf_editor_app/editor_screen.dart';
import 'package:dart_pdf_editor_app/file_io.dart';
import 'package:dart_pdf_editor_app/tiled_pdf_export.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf_graphics/pdf_graphics.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_finders.dart';

Future<void> _tapKey(WidgetTester tester, String key) async {
  final target = find.byKey(ValueKey(key));
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _openTool(WidgetTester tester) async {
  await tester.tap(find.byTooltip('DartPDF menu'));
  await tester.pumpAndSettle();
  await _tapKey(tester, 'menu-export-tiled-pdf');
}

Future<void> _pick(WidgetTester tester, String key, String label) async {
  await _tapKey(tester, key);
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

PdfEditorView _active(WidgetTester tester) =>
    tester.widget<PdfEditorView>(find.byType(PdfEditorView));

Finder _tab(String title) => find.descendant(
      of: find.byKey(const ValueKey('tab-strip')),
      matching: findMiddleEllipsisText(title),
    );

void main() {
  late PdfEditingPreferences prefs;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    prefs = PdfEditingPreferences();
  });
  tearDown(() => prefs.dispose());

  testWidgets('tile settings count sheets live and reject invalid overlap',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: EditorScreen(
        prefs: prefs,
        initialDocument: (bytes: buildMultiPagePdf(1), title: 'Plot.pdf'),
      ),
    ));
    await tester.pumpAndSettle();
    await _openTool(tester);
    // Best fit picks portrait: a letter page fits one A3 sheet at 100%.
    expect(find.text('Sheets: 1 (1 across × 1 down) at 100%'), findsOneWidget);
    expect(
        find.textContaining('Visible markups are flattened'), findsOneWidget);

    await _pick(tester, 'tiled-pdf-orientation', 'Landscape');
    expect(find.text('Sheets: 2 (1 across × 2 down) at 100%'), findsOneWidget);
    await _pick(tester, 'tiled-pdf-paper', 'A4');
    expect(find.text('Sheets: 2 (1 across × 2 down) at 100%'), findsOneWidget);
    await _pick(tester, 'tiled-pdf-orientation', 'Portrait');
    expect(find.text('Sheets: 4 (2 across × 2 down) at 100%'), findsOneWidget);
    final scale = find.byKey(const ValueKey('tiled-pdf-scale'));
    await tester.ensureVisible(scale);
    await tester.enterText(scale, '50');
    await tester.pumpAndSettle();
    expect(find.text('Sheets: 1 (1 across × 1 down) at 50%'), findsOneWidget);
    final overlap = find.byKey(const ValueKey('tiled-pdf-overlap'));
    await tester.ensureVisible(overlap);
    await tester.enterText(overlap, '999');
    await tester.pumpAndSettle();
    expect(find.textContaining('Check the scale'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
              find.byKey(const ValueKey('tiled-pdf-export-confirm')))
          .onPressed,
      isNull,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tiled-pdf-dialog')), findsNothing);
    expect(_active(tester).documentId, 'Plot.pdf');
  });

  testWidgets(
      'tiled export saves the current page and opens the named copy without printing',
      (tester) async {
    const savedPath = r'C:\Drawings\Tiled.pdf';
    final saved = Completer<({PdfDocument document, String name})>();
    var printCalls = 0;
    await tester.pumpWidget(MaterialApp(
      home: EditorScreen(
        prefs: prefs,
        initialDocument: (bytes: buildMultiPagePdf(2), title: 'Plot.pdf'),
        saveDocumentAs: (_, bytes, suggestedName) async {
          saved.complete((
            document: PdfDocument.open(bytes),
            name: suggestedName,
          ));
          return SaveResult.saved(savedPath);
        },
        printDocument: ({required bytes, required title}) async {
          printCalls++;
        },
      ),
    ));
    await tester.pumpAndSettle();
    final source = _active(tester).controller!;
    final viewer = tester.widget<PdfViewer>(find.byType(PdfViewer)).controller!;
    unawaited(viewer.jumpToPage(1));
    await tester.pumpAndSettle();
    expect(viewer.currentPage, 1);
    source.inkCommitDelay = null;
    source.addInkStroke(1, [(70, 400), (95, 410)]);
    expect(source.hasPendingInk, isTrue);

    await _openTool(tester);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('tiled-pdf-dialog')),
        matching: find.text('Page 2'),
      ),
      findsOneWidget,
    );
    expect(source.hasPendingInk, isFalse);
    expect(source.document.page(1).annotations, hasLength(1));
    final scale = find.byKey(const ValueKey('tiled-pdf-scale'));
    await tester.ensureVisible(scale);
    await tester.enterText(scale, '50');

    final confirm = find.byKey(const ValueKey('tiled-pdf-export-confirm'));
    await tester.ensureVisible(confirm);
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    for (var i = 0; i < 80 && !saved.isCompleted; i++) {
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(
            const Duration(milliseconds: 25),
          ));
    }
    expect(saved.isCompleted, isTrue);
    final result = await saved.future;
    await tester.pumpAndSettle();
    expect(result.name, 'Plot-p2-tiled.pdf');
    expect(result.document.pageCount, 1);
    expect(PdfTextExtractor.extract(result.document, 0).text, 'Page 2');
    expect(result.document.page(0).annotations, isEmpty);
    expect(source.canUndo, isTrue);
    expect(source.document.pageCount, 2);
    expect(source.document.page(1).annotations, hasLength(1));
    expect(printCalls, 0);
    expect(_tab('Plot.pdf'), findsOneWidget);
    expect(_tab('Tiled.pdf'), findsOneWidget);
    expect(_active(tester).documentId, savedPath);
  });

  testWidgets('fit to sheets sizes the plot to the sheet budget and exports it',
      (tester) async {
    final saved = Completer<PdfDocument>();
    await tester.pumpWidget(MaterialApp(
      home: EditorScreen(
        prefs: prefs,
        initialDocument: (bytes: buildMultiPagePdf(1), title: 'Plot.pdf'),
        saveDocumentAs: (_, bytes, suggestedName) async {
          saved.complete(PdfDocument.open(bytes));
          return SaveResult.saved('/tmp/$suggestedName');
        },
      ),
    ));
    await tester.pumpAndSettle();
    await _openTool(tester);
    await _pick(tester, 'tiled-pdf-size-mode', 'Fit to a number of sheets');
    expect(find.byKey(const ValueKey('tiled-pdf-scale')), findsNothing);
    // Four A3 sheets: a portrait 2 x 2 grid prints a letter page largest
    // (the width limits it: 2 x 277mm less one 10mm overlap, over 8.5in, is
    // 252%).
    expect(find.text('Sheets: 4 (2 across × 2 down) at 252%'), findsOneWidget);
    // The preview draws the same plan the summary describes.
    final preview = find.byKey(const ValueKey('tiled-pdf-preview'));
    expect(preview, findsOneWidget);
    final plan = tester.widget<TiledPdfPreview>(preview).plan!;
    expect((plan.columns, plan.rows), (2, 2));
    expect(tester.getSize(preview).height, lessThanOrEqualTo(220));

    final sheets = find.byKey(const ValueKey('tiled-pdf-sheets'));
    await tester.ensureVisible(sheets);
    await tester.enterText(sheets, '2');
    await tester.pumpAndSettle();
    expect(find.textContaining('Sheets: 2 ('), findsOneWidget);
    await tester.enterText(sheets, '0');
    await tester.pumpAndSettle();
    expect(find.textContaining('Check the scale'), findsOneWidget);
    await tester.enterText(sheets, '2');
    await tester.pumpAndSettle();

    final confirm = find.byKey(const ValueKey('tiled-pdf-export-confirm'));
    await tester.ensureVisible(confirm);
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    for (var i = 0; i < 80 && !saved.isCompleted; i++) {
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(
            const Duration(milliseconds: 25),
          ));
    }
    expect(saved.isCompleted, isTrue);
    final output = await saved.future;
    await tester.pumpAndSettle();
    expect(output.pageCount, 2);
    expect(PdfTextExtractor.extract(output, 0).text, contains('Page'));
  });
}
