import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The "Page N" label each page draws.
List<String> labelsOf(PdfDocument doc) => [
      for (var i = 0; i < doc.pageCount; i++)
        RegExp(r'\((Page \d+)\)')
                .firstMatch(String.fromCharCodes(doc.page(i).contentBytes()))
                ?.group(1) ??
            '',
    ];

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('PdfEditingController.arrangePages', () {
    test('reverses the selection in place and keeps it selected', () {
      final editing = PdfEditingController(buildMultiPagePdf(5));
      addTearDown(editing.dispose);
      editing.selectPage(1);
      editing.togglePageSelection(2);
      editing.togglePageSelection(4);

      expect(editing.arrangeSelectedPages(PdfPageArrangement.reverse), isTrue);
      expect(labelsOf(editing.document),
          ['Page 1', 'Page 5', 'Page 3', 'Page 4', 'Page 2']);
      // same slots, so the selection survives for a follow-up arrangement
      expect(editing.selectedPages, [1, 2, 4]);
      expect(editing.pageSelectionAnchor, 4);

      // one edit, one undo
      editing.undo();
      expect(labelsOf(editing.document),
          ['Page 1', 'Page 2', 'Page 3', 'Page 4', 'Page 5']);
    });

    test('interleaves a duplex scan whose backs came out reversed', () {
      final editing = PdfEditingController(buildMultiPagePdf(6));
      addTearDown(editing.dispose);
      expect(
        editing.arrangePages(
            [0, 1, 2, 3, 4, 5], PdfPageArrangement.interleaveReversed),
        isTrue,
      );
      expect(labelsOf(editing.document),
          ['Page 1', 'Page 6', 'Page 2', 'Page 5', 'Page 3', 'Page 4']);
    });

    test('arranging other pages clears an unrelated selection', () {
      final editing = PdfEditingController(buildMultiPagePdf(4));
      addTearDown(editing.dispose);
      editing.selectPage(0);
      expect(
          editing.arrangePages([1, 2, 3], PdfPageArrangement.separate), isTrue);
      expect(
          labelsOf(editing.document), ['Page 1', 'Page 2', 'Page 4', 'Page 3']);
      expect(editing.hasPageSelection, isFalse);
    });

    test('a no-op is refused without an edit', () {
      final editing = PdfEditingController(buildMultiPagePdf(4));
      addTearDown(editing.dispose);
      editing.selectPage(0);
      editing.togglePageSelection(1);
      expect(
          editing.arrangeSelectedPages(PdfPageArrangement.interleave), isFalse);
      expect(editing.arrangePages([2, 9], PdfPageArrangement.reverse), isFalse);
      expect(editing.canUndo, isFalse);
      expect(editing.selectedPages, [0, 1]);
    });
  });

  group('reorder pages dialog', () {
    Future<PdfEditingController> pumpStrip(WidgetTester tester,
        {int count = 4, void Function(Uint8List bytes)? onExportPages}) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final editing = PdfEditingController(buildMultiPagePdf(count));
      final viewer = PdfViewerController();
      addTearDown(editing.dispose);
      addTearDown(viewer.dispose);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Row(children: [
            PdfThumbnailSidebar(
              controller: editing,
              viewerController: viewer,
              onExportPages: onExportPages,
            ),
            const Expanded(child: SizedBox()),
          ]),
        ),
      ));
      await tester.pump();
      return editing;
    }

    Future<void> openFromMenu(WidgetTester tester, String label) async {
      await tester.tap(find.text(label),
          buttons: kSecondaryMouseButton, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      await tester
          .tap(find.byKey(const ValueKey('pdf-thumbnail-menu-arrange')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pdf-page-arrange-dialog')),
          findsOneWidget);
    }

    String preview(WidgetTester tester) => tester
        .widget<Text>(find.byKey(const ValueKey('pdf-page-arrange-preview')))
        .data!;

    testWidgets('a single right-clicked page arranges the whole document',
        (tester) async {
      final editing = await pumpStrip(tester);
      await openFromMenu(tester, 'Page 2');

      // no selection to scope to: every page, reversed by default
      expect(
          find.byKey(const ValueKey('pdf-page-arrange-scope')), findsNothing);
      expect(preview(tester), 'New order: 4, 3, 2, 1');

      await tester.tap(find.byKey(const ValueKey('pdf-page-arrange-separate')));
      await tester.pump();
      expect(preview(tester), 'New order: 1, 3, 2, 4');

      await tester.tap(find.byKey(const ValueKey('pdf-page-arrange-confirm')));
      await tester.pumpAndSettle();
      expect(
          labelsOf(editing.document), ['Page 1', 'Page 3', 'Page 2', 'Page 4']);
      await tester.pump(const Duration(seconds: 2)); // drain tile renders
    });

    testWidgets('a multi-page selection scopes the dialog to it',
        (tester) async {
      final editing = await pumpStrip(tester, count: 5);
      editing.selectPage(1);
      editing.selectPageRange(3);
      await openFromMenu(tester, 'Page 3');

      expect(find.text('3 selected pages'), findsOneWidget);
      expect(preview(tester), 'New order: 4, 3, 2');

      // the whole document is one tap away
      await tester.tap(find.text('All pages'));
      await tester.pump();
      expect(preview(tester), 'New order: 5, 4, 3, 2, 1');
      await tester.tap(find.text('3 selected pages'));
      await tester.pump();

      await tester.tap(find.byKey(const ValueKey('pdf-page-arrange-confirm')));
      await tester.pumpAndSettle();
      expect(labelsOf(editing.document),
          ['Page 1', 'Page 4', 'Page 3', 'Page 2', 'Page 5']);
      expect(editing.selectedPages, [1, 2, 3]);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('an arrangement that changes nothing cannot be confirmed',
        (tester) async {
      final editing = await pumpStrip(tester);
      editing.selectPage(0);
      editing.togglePageSelection(2);
      await openFromMenu(tester, 'Page 1');

      await tester
          .tap(find.byKey(const ValueKey('pdf-page-arrange-interleave')));
      await tester.pump();
      expect(preview(tester), 'Nothing to change for these pages.');
      final confirm = tester.widget<FilledButton>(
          find.byKey(const ValueKey('pdf-page-arrange-confirm')));
      expect(confirm.onPressed, isNull);

      await tester.tap(find.byKey(const ValueKey('pdf-page-arrange-cancel')));
      await tester.pumpAndSettle();
      expect(editing.canUndo, isFalse);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('a long preview elides the middle', (tester) async {
      await pumpStrip(tester, count: 20);
      await openFromMenu(tester, 'Page 1');
      expect(
        preview(tester),
        'New order: 20, 19, 18, 17, 16, 15, 14, 13, 12, 11, 10, 9, 8, 7, 6, '
        '…, 1',
      );
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('Enter cannot submit an arrangement that changes nothing',
        (tester) async {
      final editing = await pumpStrip(tester);
      editing.selectPage(0);
      editing.togglePageSelection(1);
      await openFromMenu(tester, 'Page 1');
      await tester
          .tap(find.byKey(const ValueKey('pdf-page-arrange-interleave')));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      // still open, nothing committed
      expect(find.byKey(const ValueKey('pdf-page-arrange-dialog')),
          findsOneWidget);
      expect(editing.canUndo, isFalse);
      await tester.tap(find.byKey(const ValueKey('pdf-page-arrange-cancel')));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('the page-actions menu opens it for the whole document',
        (tester) async {
      // the page-actions button shows once the host wires a document action
      final editing = await pumpStrip(tester, count: 3, onExportPages: (_) {});
      await tester
          .tap(find.byKey(const ValueKey('pdf-thumbnail-page-actions')));
      await tester.pumpAndSettle();
      await tester
          .tap(find.byKey(const ValueKey('pdf-thumbnail-arrange-pages')));
      await tester.pumpAndSettle();
      expect(preview(tester), 'New order: 3, 2, 1');
      await tester.tap(find.byKey(const ValueKey('pdf-page-arrange-confirm')));
      await tester.pumpAndSettle();
      expect(labelsOf(editing.document), ['Page 3', 'Page 2', 'Page 1']);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('the selection bar opens it too', (tester) async {
      final editing = await pumpStrip(tester, count: 6);
      editing.selectAllPages();
      await tester.pump();

      final action =
          find.byKey(const ValueKey('pdf-thumbnail-arrange-selected'));
      await tester.ensureVisible(action);
      await tester.tap(action);
      await tester.pumpAndSettle();

      await tester
          .tap(find.byKey(const ValueKey('pdf-page-arrange-interleave')));
      await tester.pump();
      expect(preview(tester), 'New order: 1, 4, 2, 5, 3, 6');
      await tester.tap(find.byKey(const ValueKey('pdf-page-arrange-confirm')));
      await tester.pumpAndSettle();
      expect(labelsOf(editing.document),
          ['Page 1', 'Page 4', 'Page 2', 'Page 5', 'Page 3', 'Page 6']);
      await tester.pump(const Duration(seconds: 2));
    });
  });
}
