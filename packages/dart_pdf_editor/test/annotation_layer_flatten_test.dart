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
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(700, 900);
    addTearDown(tester.view.reset);
    final editing = PdfEditingController(bytes);
    addTearDown(editing.dispose);
    await tester.pumpWidget(const SizedBox());
    events.clear();
    await tester.pumpWidget(MaterialApp(
      home: RepaintBoundary(
        key: boundary,
        child: PdfViewer(
            editing: editing,
            controller: controller,
            initialFit: PdfViewerFit.width),
      ),
    ));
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
}
