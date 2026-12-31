// The resting annotation layer flattens into one image once it has been still
// for a moment, so a sheet with hundreds of markups does not replay them all on
// every frame. The image must look like the pictures it replaces, highlights
// must keep blending with the page, and any change must drop it at once.
import 'dart:async';
import 'dart:typed_data';

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final events = <(int?, int?)>[];
  final budget = PdfPageRenderScheduler.appearanceFrameBudget;
  setUp(() {
    // Draw every markup in one grant, so "before" is the whole layer.
    PdfPageRenderScheduler.appearanceFrameBudget = const Duration(minutes: 1);
    events.clear();
    PdfViewer.debugAnnotationFlattenObserver =
        (flattened, direct) => events.add((flattened, direct));
  });
  tearDown(() {
    PdfPageRenderScheduler.appearanceFrameBudget = budget;
    PdfViewer.debugAnnotationFlattenObserver = null;
  });

  final boundary = GlobalKey();

  /// Shows the viewer [pumpViewer] built, again.
  late Future<void> Function({Set<String> hidden}) show;

  Uint8List markedUp(int count, {int pages = 1}) {
    final editor = PdfEditor(PdfDocument.open(buildMultiPagePdf(pages)));
    for (var i = 0; i < count; i++) {
      final x = 40.0 + (i % 10) * 50, y = 60.0 + (i ~/ 10) * 40;
      if (i.isEven) {
        editor.addSquare(0, PdfRect(x, y, x + 34, y + 22));
      } else {
        editor.addFreeText(0, PdfRect(x, y, x + 44, y + 16), 'N$i');
      }
    }
    return editor.save();
  }

  Future<PdfEditingController> pumpViewer(
    WidgetTester tester,
    Uint8List bytes, {
    PdfViewerController? controller,
    PdfViewerFit fit = PdfViewerFit.width,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(700, 900);
    addTearDown(tester.view.reset);
    final editing = PdfEditingController(bytes);
    addTearDown(editing.dispose);
    await tester.pumpWidget(const SizedBox());
    events.clear();
    show = ({Set<String> hidden = const {}}) => tester.pumpWidget(MaterialApp(
          home: RepaintBoundary(
            key: boundary,
            child: PdfViewer(
                editing: editing,
                controller: controller,
                hiddenAnnotationSubtypes: hidden,
                initialFit: fit),
          ),
        ));
    await show();
    return editing;
  }

  /// Runs real async work (image rasters) and frames for a while, without
  /// letting the fake clock reach the flatten delay unless [settle].
  Future<void> advance(WidgetTester tester, {required bool settle}) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(Duration(milliseconds: settle ? 40 : 2));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)));
    }
    await tester.pump();
  }

  Future<Uint8List> pixels(WidgetTester tester) async {
    final render =
        boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    return (await tester.runAsync(() async {
      final image = await render.toImage();
      final data = (await image.toByteData())!;
      image.dispose();
      return Uint8List.fromList(data.buffer.asUint8List());
    }))!;
  }

  void expectSamePicture(Uint8List a, Uint8List b) {
    expect(a.length, b.length);
    var worst = 0, differing = 0;
    for (var i = 0; i < a.length; i++) {
      final d = (a[i] - b[i]).abs();
      if (d > worst) worst = d;
      if (d > 0) differing++;
    }
    expect(worst, lessThanOrEqualTo(2), reason: '$differing bytes differ');
  }

  /// What the layer looks like when it draws every picture: hiding a kind of
  /// markup and showing it again drops the image until the layer has rested.
  Future<Uint8List> picturePixels(WidgetTester tester) async {
    await show(hidden: const {'FreeText'});
    await advance(tester, settle: false);
    await show(hidden: const {});
    events.clear();
    await advance(tester, settle: false);
    expect(events, isEmpty, reason: 'the pictures must still be drawn');
    return pixels(tester);
  }

  /// Checks the image now on screen against the pictures it stands for.
  Future<void> expectMatchesPictures(WidgetTester tester) async {
    // Hiding and showing also redraws the page beneath; do that once first, so
    // only the markups can differ.
    await picturePixels(tester);
    await advance(tester, settle: true);
    expect(events, isNotEmpty);
    final flat = await pixels(tester);
    expectSamePicture(flat, await picturePixels(tester));
  }

  testWidgets('the flattened layer looks like the pictures it replaces',
      (tester) async {
    final base = PdfEditor(PdfDocument.open(markedUp(120)));
    // A highlight across several markups (it multiplies with them and the
    // page), then an opaque box on top of the highlight.
    base
      ..addHighlight(0, const [PdfRect(30, 50, 300, 130)], color: 0xFFFF00)
      ..addSquare(0, const PdfRect(100, 90, 200, 120),
          strokeColor: 0x0000FF, fillColor: 0x88CCFF);
    await pumpViewer(tester, base.save());
    await advance(tester, settle: false);
    expect(events, isEmpty);
    final before = await pixels(tester);

    await advance(tester, settle: true);
    // The highlight and the box over it stay pictures; the rest are one image.
    expect(events, [(120, 2)]);
    expectSamePicture(await pixels(tester), before);
  });

  testWidgets('an edit drops the image at once and it comes back',
      (tester) async {
    final editing = await pumpViewer(tester, markedUp(100));
    await advance(tester, settle: true);
    expect(events, [(100, 0)]);

    events.clear();
    editing.selectAnnotation(0, 0);
    editing.deleteSelected();
    await tester.pump();
    expect(events, [(null, null)]);

    await advance(tester, settle: true);
    expect(events.last, (99, 0));
  });

  testWidgets('a zoom rasters the image again at the new resolution',
      (tester) async {
    final controller = PdfViewerController();
    addTearDown(controller.dispose);
    await pumpViewer(tester, markedUp(100), controller: controller);
    await advance(tester, settle: true);
    expect(events, [(100, 0)]);

    controller.setZoom(1.5);
    await advance(tester, settle: true);
    expect(events, [(100, 0), (100, 0)]);

    // Past the size limit the pictures are drawn directly again.
    controller.setZoom(8);
    await advance(tester, settle: true);
    expect(events.last, (null, null));
  });

  testWidgets('memory pressure drops an off-screen image, not a visible one',
      (tester) async {
    final controller = PdfViewerController();
    addTearDown(controller.dispose);
    await pumpViewer(tester, markedUp(100, pages: 2), controller: controller);
    await advance(tester, settle: true);
    expect(events, [(100, 0)]);

    PdfLiveRasterBudget.instance.evictReclaimable();
    expect(events, [(100, 0)], reason: 'the page is on screen');

    unawaited(controller.jumpToPage(1));
    await advance(tester, settle: true);
    events.clear();
    PdfLiveRasterBudget.instance.evictReclaimable();
    expect(events, [(null, null)]);

    unawaited(controller.jumpToPage(0));
    await advance(tester, settle: true);
    expect(events.last, (100, 0));
  });

  testWidgets('a lightly marked page never spends an image', (tester) async {
    await pumpViewer(tester, markedUp(20));
    await advance(tester, settle: true);
    expect(events, isEmpty);
  });

  /// [markedUp], and markups that hang over every edge of the page.
  Uint8List overhanging({int rotation = 0}) {
    final editor = PdfEditor(PdfDocument.open(markedUp(100)));
    for (final rect in const [
      PdfRect(-25, 300, 30, 340),
      PdfRect(590, 500, 640, 540),
      PdfRect(200, -20, 260, 18),
      PdfRect(300, 770, 360, 815),
    ]) {
      editor.addSquare(0, rect, strokeColor: 0xFF0000, fillColor: 0x88CCFF);
    }
    if (rotation != 0) editor.rotatePage(0, rotation);
    return editor.save();
  }

  for (final rotation in const [0, 90]) {
    testWidgets(
        'markups over the page edge keep their overhang, page turned $rotation',
        (tester) async {
      final controller = PdfViewerController();
      addTearDown(controller.dispose);
      await pumpViewer(tester, overhanging(rotation: rotation),
          controller: controller, fit: PdfViewerFit.page);
      controller.setZoom(0.8);
      await advance(tester, settle: true);
      expect(events.last, (104, 0));
      await expectMatchesPictures(tester);
    });
  }

  testWidgets('a markup far off the page is drawn by itself', (tester) async {
    final editor = PdfEditor(PdfDocument.open(markedUp(100)))
      ..addSquare(0, const PdfRect(-2000, 300, -1900, 340));
    await pumpViewer(tester, editor.save());
    await advance(tester, settle: true);
    expect(events, [(100, 1)]);
  });

  testWidgets('markups are as sharp as the pictures after a zoom',
      (tester) async {
    final controller = PdfViewerController();
    addTearDown(controller.dispose);
    await pumpViewer(tester, markedUp(100), controller: controller);
    await advance(tester, settle: true);
    // Leaves the page's corner part-way across a screen pixel.
    for (final zoom in const [1.37, 1.13]) {
      controller.setZoom(zoom);
      await advance(tester, settle: true);
      await expectMatchesPictures(tester);
      await advance(tester, settle: true);
    }
  });

  testWidgets('a scroll redoes the image only when it lands between pixels',
      (tester) async {
    await pumpViewer(tester, markedUp(100, pages: 2));
    await advance(tester, settle: true);
    final position = tester
        .stateList<ScrollableState>(find.byType(Scrollable))
        .first
        .position;

    events.clear();
    position.jumpTo(position.pixels + 40);
    await advance(tester, settle: true);
    await advance(tester, settle: true);
    expect(events, isEmpty);

    position.jumpTo(position.pixels + 0.4);
    await advance(tester, settle: true);
    await advance(tester, settle: true);
    expect(events, [(100, 0)]);
    await expectMatchesPictures(tester);
  });

  testWidgets('flattening never reaches the file', (tester) async {
    final bytes = overhanging();
    final editing = await pumpViewer(tester, bytes);
    await advance(tester, settle: true);
    expect(events.last, (104, 0));
    expect(editing.bytes, bytes);

    editing.selectAnnotation(0, 0);
    editing.deleteSelected();
    await advance(tester, settle: true);
    expect(events.last, (103, 0));
    final saved = PdfDocument.open(editing.bytes).page(0).annotations;
    expect(saved, hasLength(103));
    expect(
        saved.map((a) => a.rect),
        containsAll(const [
          PdfRect(-25, 300, 30, 340),
          PdfRect(300, 770, 360, 815),
        ]));
  });
}
