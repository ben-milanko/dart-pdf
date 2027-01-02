import 'dart:async';

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:dart_pdf_editor/src/ui_pause.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PdfUiPause.debugSlice = const Duration(minutes: 1);
  });
  tearDown(() => PdfUiPause.debugSlice = null);

  testWidgets('PdfPageView is isolated in its own RepaintBoundary',
      (tester) async {
    final editing = PdfEditingController(buildMultiPagePdf(1));
    addTearDown(editing.dispose);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PdfViewer(
          editing: editing,
          initialFit: PdfViewerFit.width,
        ),
      ),
    ));
    await tester.pump();

    final pageViewFinder = find.byType(PdfPageView);
    expect(pageViewFinder, findsOneWidget);
    final ancestorBoundary = find.ancestor(
      of: pageViewFinder,
      matching: find.byType(RepaintBoundary),
    );
    expect(ancestorBoundary, findsWidgets);
    // The direct parent of PdfPageView is a RepaintBoundary.
    final element = tester.element(pageViewFinder);
    late Widget directParent;
    element.visitAncestorElements((ancestor) {
      directParent = ancestor.widget;
      return false;
    });
    expect(directParent, isA<RepaintBoundary>());
  });

  testWidgets('hover cursor changes in PdfViewer do not rebuild page overlays',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 900);
    addTearDown(tester.view.reset);

    final editing = PdfEditingController(buildMultiPagePdf(1))
      ..addRectangle(0, const PdfRect(100, 500, 220, 600));
    addTearDown(editing.dispose);

    var overlayBuilds = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PdfViewer(
          editing: editing,
          initialFit: PdfViewerFit.width,
          pageOverlayBuilder: (context, index, geometry) {
            overlayBuilds++;
            return const [];
          },
        ),
      ),
    ));
    await tester.pump();
    final buildsAfterMount = overlayBuilds;

    // 800px wide viewport over 612pt page => scale = 800/612.
    const scale = 800 / 612;
    Offset pageToView(double x, double y) =>
        Offset(x * scale, (792 - y) * scale);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: pageToView(400, 400));
    await tester.pump();

    // Move onto the rectangle (cursor changes to click) and back off (cursor
    // changes back to grab). Neither transition should rebuild PdfViewer.
    await mouse.moveTo(pageToView(160, 550));
    await tester.pump();
    await mouse.moveTo(pageToView(400, 400));
    await tester.pump();

    expect(overlayBuilds, buildsAfterMount);
    await mouse.removePointer();
  });

  testWidgets(
      'PdfEditingToolbar ignores viewer page changes while still reacting to '
      'text selection and custom leading/trailing viewer updates',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 900);
    addTearDown(tester.view.reset);

    final editing = PdfEditingController(buildMultiPagePdf(4));
    final viewer = PdfViewerController();
    addTearDown(editing.dispose);
    addTearDown(viewer.dispose);

    var trailingBuilds = 0;
    int? trailingSeenPage;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(children: [
          PdfEditingToolbar(
            controller: editing,
            viewerController: viewer,
            trailing: [
              (context, _, vc) {
                trailingBuilds++;
                trailingSeenPage = vc.currentPage;
                return Text('p${vc.currentPage}',
                    key: const ValueKey('custom-page-readout'));
              },
            ],
          ),
          Expanded(
            child: PdfViewer(
              editing: editing,
              controller: viewer,
              initialFit: PdfViewerFit.width,
            ),
          ),
        ]),
      ),
    ));
    await tester.pump();

    // Count stock toolbar undo-button builds indirectly via Element reuse:
    // jumping pages updates the custom trailing builder without rebuilding
    // the toolbar's own ListenableBuilder.
    final undoElementBefore =
        tester.element(find.byKey(const ValueKey('pdf-undo')));
    final trailingBefore = trailingBuilds;

    unawaited(viewer.jumpToPage(2));
    await tester.pumpAndSettle();

    expect(viewer.currentPage, 2);
    expect(trailingSeenPage, 2);
    expect(trailingBuilds, greaterThan(trailingBefore));
    expect(tester.element(find.byKey(const ValueKey('pdf-undo'))),
        same(undoElementBefore));
  });

  testWidgets('PdfAnnotationSidebar lazily builds only visible rows',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 500);
    addTearDown(tester.view.reset);

    final editor = PdfEditor(PdfDocument.open(buildMultiPagePdf(1)));
    for (var i = 0; i < 80; i++) {
      final y = 60.0 + (i % 20) * 30;
      editor.addSquare(0, PdfRect(40, y, 80, y + 20));
    }
    final editing = PdfEditingController(editor.save());
    final viewer = PdfViewerController();
    addTearDown(editing.dispose);
    addTearDown(viewer.dispose);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PdfAnnotationSidebar(
          controller: editing,
          viewerController: viewer,
        ),
      ),
    ));
    await tester.pump();

    // First row is built, last row (slot 79) is far below the 500px viewport
    // and must NOT be eagerly materialized by SliverChildBuilderDelegate.
    expect(
        find.byKey(const ValueKey('pdf-annotation-row-0-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('pdf-annotation-row-0-79')), findsNothing);

    // Scrolling to the bottom brings row 79 into view cleanly.
    await tester.drag(
      find.byKey(const ValueKey('pdf-annotation-scroll-view')),
      const Offset(0, -6000),
    );
    await tester.pumpAndSettle();
    expect(
        find.byKey(const ValueKey('pdf-annotation-row-0-79')), findsOneWidget);
  });

  testWidgets(
      'PdfMarkupsPanel stays stable on unrelated tool/style preference changes '
      'and updates on selection and sort changes', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 600);
    addTearDown(tester.view.reset);

    final editor = PdfEditor(PdfDocument.open(buildMultiPagePdf(1)))
      ..addSquare(0, const PdfRect(40, 40, 120, 120))
      ..addCircle(0, const PdfRect(200, 200, 280, 280));
    final editing = PdfEditingController(editor.save());
    final viewer = PdfViewerController();
    addTearDown(editing.dispose);
    addTearDown(viewer.dispose);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PdfMarkupsPanel(
          controller: editing,
          viewerController: viewer,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('pdf-markups-row-0-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('pdf-markups-row-0-1')), findsOneWidget);

    // Unrelated edits to tool / color / strokeWidth do not mark the panel dirty.
    final panelElement = tester.element(find.byType(PdfMarkupsPanel));
    editing.tool = PdfEditTool.ink;
    editing.color = const Color(0xFF00AA00);
    editing.preferences.strokeWidth = 5;
    expect(panelElement.dirty, isFalse);

    // Selection change DOES mark the panel dirty and updates selection state.
    editing.selectAnnotation(0, 1);
    expect(panelElement.dirty, isTrue);
    await tester.pump();
    expect(editing.isAnnotationSelected(0, 1), isTrue);
  });

  testWidgets(
      'EditingPageOverlay gates eyedropper chip and ruler painter stays healthy '
      'across repeated frames', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 900);
    addTearDown(tester.view.reset);

    final editing = PdfEditingController(buildMultiPagePdf(1))
      ..tool = PdfEditTool.select;
    addTearDown(editing.dispose);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PdfViewer(
          editing: editing,
          initialFit: PdfViewerFit.width,
        ),
      ),
    ));
    await tester.pump();

    expect(find.byKey(const ValueKey('pdf-eyedropper-chip')), findsNothing);

    // Enable rulers and move mouse across page repeatedly to exercise the
    // bounded LRU TextPainter cache and ensure clean disposal on unmount.
    editing.preferences.showPageRulers = true;
    await tester.pump();
    expect(find.byKey(const ValueKey('pdf-page-rulers')), findsOneWidget);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(100, 100));
    await tester.pump();
    for (var i = 0; i < 10; i++) {
      await mouse.moveTo(Offset(120 + i * 25.0, 120 + i * 20.0));
      await tester.pump();
    }
    await mouse.removePointer();

    // Unmounting cleanly disposes the ruler TextPainter cache without errors.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  test(
      'selectableAnnotationAt O(1) /Rect pre-reject preserves cloud, arrow, '
      'callout, and highlight hits while rejecting distant points', () {
    final editing = PdfEditingController(buildMultiPagePdf(1));
    addTearDown(editing.dispose);

    editing
      ..preferences.lineEndEnding = PdfLineEnding.closedArrow
      ..addPolyLine(0, [(100, 100), (200, 100), (300, 100)])
      ..addCloudPolygon(0, const PdfRect(100, 200, 260, 320))
      ..addCallout(0, const PdfRect(340, 500, 440, 540), 'Callout', (280, 460))
      ..addMarkup(PdfMarkupKind.highlight, {
        0: const [
          PdfRect(60, 680, 180, 695),
          PdfRect(60, 650, 160, 665),
        ],
      });

    // Arrowhead barb outside bare line segment.
    expect(editing.selectableAnnotationAt(0, 296, 108)?.$1, 0);
    // Cloud puff outside polygon /Rect.
    expect(editing.selectableAnnotationAt(0, 180, 192)?.$1, 1);
    // Callout leader tip.
    expect(editing.selectableAnnotationAt(0, 280, 460)?.$1, 2);
    // Highlight upper quad hits, inter-line gap misses.
    expect(editing.selectableAnnotationAt(0, 100, 688)?.$1, 3);
    expect(editing.selectableAnnotationAt(0, 100, 672), isNull);
    // Distant empty point misses all.
    expect(editing.selectableAnnotationAt(0, 550, 50), isNull);
  });
}
