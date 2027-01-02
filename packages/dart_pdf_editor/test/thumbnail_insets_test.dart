import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final grid in [true, false]) {
    for (final hosted in [false, true]) {
      for (final editable in [true, false]) {
        testWidgets(
            '${grid ? "grid" : "strip"} hosted=$hosted editable=$editable clears navigation',
            (tester) async {
          SharedPreferences.setMockInitialValues({});
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final editing = PdfEditingController(buildMultiPagePdf(12));
          final viewer = PdfViewerController();
          addTearDown(editing.dispose);
          addTearDown(viewer.dispose);
          await editing.preferences.ready;
          editing.preferences
            ..showThumbnailView = grid
            ..showThumbnailSidebar = !grid;
          final child = hosted
              ? PdfEditorView(
                  controller: editing,
                  viewerController: viewer,
                  features: PdfEditorFeatures(pageEditing: editable))
              : grid
                  ? PdfThumbnailView(
                      controller: editing,
                      viewerController: viewer,
                      allowPageEditing: editable)
                  : PdfThumbnailSidebar(
                      controller: editing,
                      viewerController: viewer,
                      allowPageEditing: editable);
          (double, double, double, double)? stripBounds;
          for (final (landscape, left, right, bottom)
              in const <(bool, double, double, double)>[
            (false, 0, 0, 0),
            (false, 0, 0, 48),
            (false, 0, 0, 24),
            (false, 0, 0, 34),
            (true, 0, 0, 0),
            (true, 59, 59, 21),
            (true, 48, 0, 0),
            (true, 0, 48, 0)
          ]) {
            final size =
                landscape ? const Size(844, 390) : const Size(390, 844);
            tester.view.physicalSize = size;
            tester.view.padding = tester.view.viewPadding =
                FakeViewPadding(bottom: bottom, left: left, right: right);
            await tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));
            await tester.pumpAndSettle();
            final footer = find.byKey(ValueKey(grid
                ? 'pdf-thumbnail-view-add-page'
                : 'pdf-thumbnail-add-page'));
            if (landscape && !grid) {
              final strip = tester.getRect(find.byType(PdfThumbnailSidebar));
              final list = tester
                  .getRect(find.byKey(const ValueKey('pdf-thumbnail-list')));
              final bounds = (strip.left, strip.width, list.left, list.width);
              stripBounds ??= bounds;
              expect(bounds, stripBounds);
            }
            if (editable) {
              expect(tester.getBottomLeft(footer).dy, size.height - bottom - 4);
            } else {
              expect(footer, findsNothing);
              final list = find
                  .descendant(
                      of: find.byType(
                          grid ? PdfThumbnailView : PdfThumbnailSidebar),
                      matching: find.byWidgetPredicate((w) =>
                          w is Scrollable &&
                          w.axisDirection == AxisDirection.down))
                  .last;
              final position = tester.state<ScrollableState>(list).position;
              position.jumpTo(position.maxScrollExtent);
              await tester.pumpAndSettle();
              final last = find.byKey(ValueKey(grid
                  ? 'pdf-thumbnail-grid-cell-11'
                  : 'pdf-thumbnail-tile-chip-11'));
              expect(tester.getBottomLeft(last).dy,
                  lessThanOrEqualTo(size.height - bottom));
              if (grid) {
                expect(tester.getTopLeft(last).dx, greaterThanOrEqualTo(left));
                expect(tester.getTopRight(last).dx,
                    lessThanOrEqualTo(size.width - right));
              }
            }
          }
        });
      }
    }
  }

  testWidgets('only a panel at the bottom reserves navigation space',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1024, 768);
    tester.view.padding =
        tester.view.viewPadding = const FakeViewPadding(bottom: 34);
    addTearDown(tester.view.reset);
    final prefs = PdfEditingPreferences();
    addTearDown(prefs.dispose);
    await prefs.ready;
    prefs
      ..showThumbnailSidebar = true
      ..toolbarDock = PdfPanelDock.bottom;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: PdfEditorView(
                bytes: buildMultiPagePdf(4), preferences: prefs))));
    await tester.pumpAndSettle();
    final button = find.byKey(const ValueKey('pdf-thumbnail-add-page'));
    double gap() =>
        tester.getBottomLeft(find.byType(PdfThumbnailSidebar)).dy -
        tester.getBottomLeft(button).dy;
    expect(gap(), 4);
    // A notice launched from the viewer still needs the device inset.
    expect(pdfFloatingToastMargin(tester.element(find.byType(PdfViewer))),
        pdfFloatingToastMargin(tester.element(find.byType(PdfEditorView))));
    prefs.toolbarFloating = true;
    await tester.pumpAndSettle();
    expect(gap(), 38);
    prefs
      ..annotationSidebarDock = PdfPanelDock.bottom
      ..showAnnotationSidebar = true;
    await tester.pumpAndSettle();
    expect(gap(), 4);
    // On a phone the two panels stack as sheets, pages first.
    tester.view.physicalSize = const Size(390, 960);
    await tester.pumpAndSettle();
    expect(gap(), 4);
    prefs.showAnnotationSidebar = false;
    await tester.pumpAndSettle();
    expect(gap(), 38);
  });

  for (final editable in [false, true]) {
    testWidgets(
        'a two-page spread fits a 200 px tab group beside a side inset, editable=$editable',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(844, 390);
      tester.view.padding =
          tester.view.viewPadding = const FakeViewPadding(left: 59, bottom: 21);
      addTearDown(tester.view.reset);
      final prefs = PdfEditingPreferences();
      addTearDown(prefs.dispose);
      await prefs.ready;
      // Give editable cells room for both 28 px page actions. Read-only
      // spreads use the default 160 px strip in the same 200 px group.
      if (editable) prefs.thumbnailSidebarWidth = 180;
      final group = prefs.panelGroup(PdfDockablePanel.thumbnails);
      prefs
        ..showThumbnailSidebar = true
        ..showBookmarkSidebar = true
        ..twoPageView = true
        ..setPanelGroup(PdfDockablePanel.bookmarks, group)
        ..setPanelGroupWidth(PdfPanelDock.left, 200);
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: PdfEditorView(
                  bytes: buildMultiPagePdf(6),
                  features: PdfEditorFeatures(pageEditing: editable),
                  preferences: prefs))));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
          tester
              .getSize(find.byKey(ValueKey('pdf-panel-tabgroup-left-$group')))
              .width,
          200);
      expect(find.byKey(const ValueKey('pdf-thumbnail-spread-list')),
          findsOneWidget);
    });
  }
}
