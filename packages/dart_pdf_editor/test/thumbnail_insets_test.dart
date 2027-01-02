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
          for (final (left, right, bottom) in const <(double, double, double)>[
            (0, 0, 0),
            (0, 0, 48),
            (0, 0, 24),
            (0, 0, 34),
            (59, 59, 21),
            (48, 0, 0),
            (0, 48, 0)
          ]) {
            final landscape = left + right > 0;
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
              expect(tester.getTopLeft(last).dx, greaterThanOrEqualTo(left));
              expect(tester.getTopRight(last).dx,
                  lessThanOrEqualTo(size.width - right));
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
}
