import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// [PdfViewerController.visiblePages]: a page filter that lays out only the
/// pages it names, without renumbering any of them.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  // The default test surface is 800×600 and pages are 612×792. At fit width
  // a page fills the 800px width, so it is 792 × 800/612 tall.
  const pageHeight = 792 * 800 / 612;
  const spacing = 12.0; // PdfViewer.pageSpacing's default
  const viewWidth = 800.0;
  const spine = viewWidth / 2;
  const facingHeight = 792 * spine / 612;

  Finder page(int index) => find.byKey(ValueKey('page-$index'));

  // Every page carries a full-size overlay, so a page's on-screen rect is the
  // overlay's rect.
  Rect pageRect(WidgetTester tester, int index) => tester.getRect(page(index));

  Future<PdfViewerController> pumpViewer(
    WidgetTester tester, {
    int pages = 8,
    Set<int>? visiblePages,
    PdfPageLayout layout = const PdfPageLayout.verticalContinuous(),
    bool tall = false,
  }) async {
    if (tall) {
      // tall enough to hold three pages, so the closed-up layout is on screen
      tester.view.physicalSize = const Size(viewWidth, 3200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
    }
    final controller = PdfViewerController()..visiblePages = visiblePages;
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PdfViewer(
          document: PdfDocument.open(buildMultiPagePdf(pages)),
          controller: controller,
          pageLayout: layout,
          initialFit: PdfViewerFit.width,
          pageOverlayBuilder: (context, pageIndex, geometry) => [
            Positioned.fill(
              child: IgnorePointer(
                child: SizedBox(key: ValueKey('page-$pageIndex')),
              ),
            ),
          ],
        ),
      ),
    ));
    await tester.pump();
    return controller;
  }

  Future<void> settle(WidgetTester tester) =>
      tester.pumpAndSettle(const Duration(milliseconds: 300));

  testWidgets('lays out only the shown pages, closed up in page order',
      (tester) async {
    final controller =
        await pumpViewer(tester, visiblePages: {6, 1, 4}, tall: true);
    expect(page(0), findsNothing);
    expect(pageRect(tester, 1).top, moreOrLessEquals(0, epsilon: 0.5));
    // page 4 follows page 1 directly: pages 2-3 take no space
    expect(pageRect(tester, 4).top,
        moreOrLessEquals(pageHeight + spacing, epsilon: 0.5));
    expect(page(2), findsNothing);
    expect(page(3), findsNothing);
    // indices are never renumbered
    expect(controller.pageCount, 8);
    expect(controller.hasPageFilter, isTrue);
    expect(controller.isPageVisible(4), isTrue);
    expect(controller.isPageVisible(5), isFalse);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the scroll range covers only the shown pages', (tester) async {
    final controller = await pumpViewer(tester, visiblePages: {1, 4, 6});
    controller.jumpToNormalized(1);
    await settle(tester);
    final metrics = controller.scrollMetrics!;
    // three pages and the two gaps between them
    expect(metrics.maxPixels + metrics.viewportPixels,
        moreOrLessEquals(3 * pageHeight + 3 * spacing, epsilon: 1));
    expect(controller.currentPage, 6);
  });

  testWidgets('a jump to a hidden page lands on the next shown page',
      (tester) async {
    final controller = await pumpViewer(tester, visiblePages: {1, 4, 6});
    controller.jumpToPage(2);
    await settle(tester);
    expect(controller.currentPage, 4);
    expect(pageRect(tester, 4).top, moreOrLessEquals(0, epsilon: 0.5));
    // past the last shown page: the last shown page
    controller.jumpToPage(7);
    await settle(tester);
    expect(controller.currentPage, 6);
    // before the first: the first
    controller.jumpToPage(0);
    await settle(tester);
    expect(controller.currentPage, 1);
  });

  testWidgets('setting the filter keeps the reader on their page',
      (tester) async {
    final controller = await pumpViewer(tester);
    controller.jumpToPage(5);
    await settle(tester);
    expect(controller.currentPage, 5);

    controller.visiblePages = {2, 5, 7};
    await settle(tester);
    expect(controller.currentPage, 5);
    expect(pageRect(tester, 5).top, moreOrLessEquals(0, epsilon: 0.5));

    // clearing it puts every page back, still on the same page
    controller.visiblePages = null;
    await settle(tester);
    expect(controller.hasPageFilter, isFalse);
    expect(controller.currentPage, 5);
    expect(pageRect(tester, 5).top, moreOrLessEquals(0, epsilon: 0.5));
    expect(controller.isPageVisible(4), isTrue);
  });

  testWidgets('hiding the page in view moves to the next shown one',
      (tester) async {
    final controller = await pumpViewer(tester);
    controller.jumpToPage(3);
    await settle(tester);

    controller.visiblePages = {1, 5};
    await settle(tester);
    expect(page(3), findsNothing);
    expect(controller.currentPage, 5);
    expect(pageRect(tester, 5).top, moreOrLessEquals(0, epsilon: 0.5));
  });

  testWidgets('a set naming no page of the document shows every page',
      (tester) async {
    final controller = await pumpViewer(tester, visiblePages: {}, tall: true);
    expect(controller.hasPageFilter, isFalse);
    expect(page(0), findsOneWidget);
    expect(pageRect(tester, 1).top,
        moreOrLessEquals(pageHeight + spacing, epsilon: 0.5));

    controller.visiblePages = {-1, 40};
    await tester.pump();
    expect(controller.hasPageFilter, isFalse);
    expect(controller.isPageVisible(3), isTrue);
    expect(page(0), findsOneWidget);
  });

  testWidgets('the filter is copied when set', (tester) async {
    final pages = {1, 4};
    final controller = await pumpViewer(tester, visiblePages: pages);
    pages.add(2);
    await tester.pump();
    expect(controller.visiblePages, {1, 4});
    expect(controller.isPageVisible(2), isFalse);
  });

  testWidgets('a facing layout pairs the shown pages into spreads',
      (tester) async {
    final controller = await pumpViewer(tester,
        pages: 10,
        layout: const PdfPageLayout.facing(),
        visiblePages: {0, 3, 5, 6, 8, 9});
    // pages 1 and 4 form the first spread...
    final left = pageRect(tester, 0);
    final right = pageRect(tester, 3);
    expect(left.right, moreOrLessEquals(spine, epsilon: 0.5));
    expect(right.left, moreOrLessEquals(spine, epsilon: 0.5));
    expect(right.top, moreOrLessEquals(left.top, epsilon: 0.5));
    // ...and pages 6 and 7 the next
    expect(pageRect(tester, 5).top,
        moreOrLessEquals(facingHeight + spacing, epsilon: 0.5));
    expect(pageRect(tester, 6).left, moreOrLessEquals(spine, epsilon: 0.5));
    expect(page(1), findsNothing);

    // a hidden page lands on its spread's replacement
    controller.jumpToPage(4);
    await settle(tester);
    expect(pageRect(tester, 5).top, moreOrLessEquals(0, epsilon: 0.5));
  });

  group('thumbnail strip', () {
    Future<(PdfEditingController, PdfViewerController)> pumpStrip(
      WidgetTester tester, {
      int pages = 6,
      Set<int>? visiblePages,
    }) async {
      tester.view.physicalSize = const Size(1000, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final editing = PdfEditingController(buildMultiPagePdf(pages));
      final viewer = PdfViewerController()..visiblePages = visiblePages;
      addTearDown(editing.dispose);
      addTearDown(viewer.dispose);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Row(children: [
            PdfThumbnailSidebar(
              controller: editing,
              viewerController: viewer,
              width: 240,
              allowPageEditing: true,
            ),
            const Expanded(child: SizedBox()),
          ]),
        ),
      ));
      await tester.pump();
      return (editing, viewer);
    }

    Finder chip(int page) =>
        find.byKey(ValueKey('pdf-thumbnail-tile-chip-$page'));

    testWidgets('lists only the shown pages', (tester) async {
      final (_, viewer) = await pumpStrip(tester, visiblePages: {1, 3});
      expect(chip(0), findsNothing);
      expect(chip(1), findsOneWidget);
      expect(chip(2), findsNothing);
      expect(chip(3), findsOneWidget);
      // closed up: page 4's tile sits where page 2's would
      final gap = tester.getRect(chip(3)).top - tester.getRect(chip(1)).bottom;
      expect(gap, lessThan(40));

      viewer.visiblePages = null;
      await tester.pump();
      await tester.pump();
      for (var i = 0; i < 4; i++) {
        expect(chip(i), findsOneWidget, reason: 'page ${i + 1}');
      }
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('arrow keys step over the hidden pages', (tester) async {
      final (editing, _) = await pumpStrip(tester, visiblePages: {1, 3, 4});
      await tester.tap(chip(1));
      await tester.pump(const Duration(milliseconds: 400));
      expect(editing.selectedPages, [1]);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(editing.selectedPages, [3]);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(editing.selectedPages, [1]);

      // nothing shown before page 2: stays put
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(editing.selectedPages, [1]);
      await tester.pump(const Duration(seconds: 2));
    });
  });
}
