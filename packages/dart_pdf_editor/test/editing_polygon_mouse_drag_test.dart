import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const windows = TargetPlatformVariant({TargetPlatform.windows});
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<(PdfEditingController, PdfViewerController)> open(
      WidgetTester tester, PdfEditTool tool, double zoom) async {
    final editing = PdfEditingController(buildMultiPagePdf(2));
    final viewer = PdfViewerController();
    addTearDown(editing.dispose);
    addTearDown(viewer.dispose);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ListenableBuilder(
          listenable: editing,
          builder: (_, __) => PdfViewer(
            document: editing.document,
            controller: viewer,
            editing: editing,
            initialFit: PdfViewerFit.width,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    viewer.setZoom(zoom);
    editing.tool = tool;
    await tester.pumpAndSettle();
    return (editing, viewer);
  }

  Future<void> drag(WidgetTester tester) async {
    final gesture = await tester.startGesture(const Offset(215, 365),
        kind: PointerDeviceKind.mouse, buttons: kPrimaryMouseButton);
    for (var i = 1; i <= 6; i++) {
      await gesture.moveTo(Offset(215 + 22.0 * i, 365 - 26.0 * i));
      await tester.pump();
    }
    await gesture.up();
    await tester.pumpAndSettle();
  }

  for (final (tool, cloudy) in [
    (PdfEditTool.polygon, false),
    (PdfEditTool.cloudPolygon, true),
  ]) {
    for (final zoom in [1.0, 2.5]) {
      testWidgets('$tool draws on primary mouse drag at zoom $zoom',
          (tester) async {
        final (editing, viewer) = await open(tester, tool, zoom);
        final before = viewer.visiblePageRegion(0);
        expect(before, isNotNull);
        await drag(tester);
        expect(viewer.visiblePageRegion(0), before,
            reason: 'an editing drag must not pan the viewport');
        expect(editing.document.page(0).annotations, hasLength(1));
        final result = editing.document.page(0).annotations.single;
        expect(result.subtype, 'Polygon');
        expect(result.hasCloudyBorder, cloudy);
        expect(result.vertices, hasLength(4));
        expect(result.rect.width, greaterThan(0));
        expect(result.rect.height, greaterThan(0));
        expect(editing.hasPlacementDraft, isFalse);
        await tester.pumpWidget(const SizedBox());
      }, variant: windows);
    }

    testWidgets('Control-wheel zooms with $tool armed', (tester) async {
      final (editing, viewer) = await open(tester, tool, 1);
      viewer.requestKeyboardFocus();
      await tester.pump();
      final before = viewer.zoom;
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      try {
        await tester.pump();
        final mouse = TestPointer(7, PointerDeviceKind.mouse);
        await tester.sendEventToBinding(mouse.hover(const Offset(400, 300)));
        await tester.sendEventToBinding(mouse.scroll(const Offset(0, -80)));
        await tester.pumpAndSettle();
        expect(viewer.zoom, greaterThan(before));
        expect(editing.document.page(0).annotations, isEmpty);
      } finally {
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      }
    }, variant: windows);
  }

  testWidgets('Control does not hand a cloud drag to the viewer',
      (tester) async {
    final (editing, viewer) = await open(tester, PdfEditTool.cloudPolygon, 2.5);
    viewer.requestKeyboardFocus();
    await tester.pump();
    final before = viewer.visiblePageRegion(0);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    try {
      await tester.pump();
      await drag(tester);
      expect(viewer.visiblePageRegion(0), before);
      expect(editing.document.page(0).annotations, hasLength(1));
    } finally {
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    }
    await tester.pumpWidget(const SizedBox());
  }, variant: windows);

  testWidgets('primary drag does not pan or restart a clicked cloud outline',
      (tester) async {
    final (editing, viewer) = await open(tester, PdfEditTool.cloudPolygon, 2.5);
    await tester.tapAt(const Offset(150, 300), kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 400));
    expect(editing.hasPlacementDraft, isTrue);
    final before = viewer.visiblePageRegion(0);
    await drag(tester);
    expect(viewer.visiblePageRegion(0), before);
    expect(editing.hasPlacementDraft, isTrue);
    expect(editing.document.page(0).annotations, isEmpty);
    await tester.pumpWidget(const SizedBox());
  }, variant: windows);
}
