import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:pdf_graphics/pdf_graphics.dart';

import 'fixtures/high_zoom_pdf.dart';

void main() {
  testWidgets('a worker that cannot paint a page is asked once',
      (tester) async {
    final worker = await _show(tester, enabled: true);
    expect(worker.requests, hasLength(1),
        reason: 'the decline must stick, not repeat for every raster');
    final (index, region, color) = worker.requests.single;
    expect(index, 0);
    expect((region.left, region.top), (0, 0));
    expect(region.width, greaterThan(0));
    expect(region.pixelRatio, greaterThan(0));
    expect(color, 0xFFFFFFFF);
  });

  testWidgets('the worker is not asked unless the option is on',
      (tester) async {
    final worker = await _show(tester, enabled: false);
    expect(worker.requests, isEmpty);
  });
}

/// Shows one page that needs a base raster and waits until it is painted.
Future<_DecliningWorker> _show(WidgetTester tester,
    {required bool enabled}) async {
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetDevicePixelRatio);
  final oldRaster = PdfPageView.webWorkerRaster;
  final oldDirect = PdfPageView.directPicturePresentation;
  PdfPageView.webWorkerRaster = enabled;
  PdfPageView.directPicturePresentation = false;
  final worker = _DecliningWorker();
  // The wrapper every host gets, so its forwarding is covered too.
  final caching = PdfCachingRenderWorker(worker);
  addTearDown(() {
    PdfPageView.webWorkerRaster = oldRaster;
    PdfPageView.directPicturePresentation = oldDirect;
    caching.dispose();
  });
  var ready = 0;
  final page = PdfDocument.open(buildHighZoomPagePdf()).page(0);
  await tester.pumpWidget(MediaQuery.fromView(
    view: tester.view,
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: RepaintBoundary(
          key: const ValueKey('page'),
          child: SizedBox(
            width: 400,
            child: PdfPageView(
              page: page,
              renderWorker: caching,
              onRasterReady: () => ready++,
            ),
          ),
        ),
      ),
    ),
  ));
  for (var i = 0; i < 300 && ready == 0; i++) {
    await tester.pump();
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
  }
  expect(ready, greaterThan(0), reason: 'the page still gets its raster');
  expect(tester.takeException(), isNull);
  await tester.pump();
  // With the option on, the page's own picture is not recorded until the
  // worker has declined; an empty stand-in must never reach the screen.
  final boundary = tester
      .renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('page')));
  final blue = await tester.runAsync(() async {
    final image = await boundary.toImage();
    final data = (await image.toByteData())!.buffer.asUint8List();
    image.dispose();
    var count = 0;
    for (var i = 0; i < data.length; i += 4) {
      if (data[i] < 64 && data[i + 1] < 64 && data[i + 2] > 192) count++;
    }
    return count;
  });
  expect(blue, greaterThan(500), reason: 'the triangle must be painted');
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 300));
  return worker;
}

class _DecliningWorker extends PdfRenderWorker {
  final requests = <(int, PdfPageSurfaceRegion, int)>[];
  bool _active = true;

  @override
  bool get isActive => _active;

  @override
  bool get supportsRegionRaster => true;

  @override
  Future<Object?> rasterizeRegion(
    int pageIndex, {
    required bool annotations,
    Set<String> hiddenAnnotationSubtypes = const {},
    required PdfPageSurfaceRegion region,
    required int pageColor,
    int? rotation,
    int priority = 0,
  }) async {
    requests.add((pageIndex, region, pageColor));
    return null;
  }

  @override
  Future<List<PdfRenderCommand>?> record(int pageIndex,
          {bool annotations = true,
          Set<String> hiddenAnnotationSubtypes = const {},
          int priority = 0,
          double? imagePixelRatio,
          bool decodeImages = true,
          int? commandLimit,
          PdfRect? imageDecodeRegion,
          PdfPartialRecordSink? onPartial,
          PdfRecordDecodeGate? decodeGate}) async =>
      const [
        PdfFillPathCommand(
          PdfPath([
            PdfMoveTo(30, 30),
            PdfLineTo(120, 30),
            PdfLineTo(120, 120),
            PdfClosePath(),
          ]),
          PdfColor(0, 0, 1),
          PdfFillRule.nonzero,
          1,
        ),
      ];

  @override
  void cancel(int pageIndex, {int priority = 0}) {}

  @override
  void dispose() => _active = false;
}
