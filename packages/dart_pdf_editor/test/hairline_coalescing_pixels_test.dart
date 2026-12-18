// PdfInterpreter.coalesceHairlineStrokes must not change a pixel: a run of
// hairline subpaths stroked as one path paints what the separate strokes
// painted, because each hairline subpath is rasterized on its own. Checked on
// the raster-to-vector scan shape (tens of thousands of `m l S` pixel runs),
// through the worker's wire format, at several replay scales.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf_graphics/pdf_graphics.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';

class _BaseRasterRecordingBackend extends PdfCanvasTileRasterBackend {
  int baseRasterCalls = 0;

  @override
  bool get supportsBaseRaster => true;

  @override
  PdfTileRasterSession createSession(PdfRetainedScene scene) =>
      _BaseRasterRecordingSession(this, super.createSession(scene));
}

class _BaseRasterRecordingSession implements PdfTileRasterSession {
  _BaseRasterRecordingSession(this.backend, this.delegate);

  final _BaseRasterRecordingBackend backend;
  final PdfTileRasterSession delegate;

  @override
  PdfRetainedScene get scene => delegate.scene;

  @override
  Future<ui.Image> rasterizeRegion(
    Rect region, {
    required double pixelRatio,
    int? tracePage,
  }) {
    if (region.left == 0 && region.top == 0 && region.size == scene.pageSize) {
      backend.baseRasterCalls++;
    }
    return delegate.rasterizeRegion(
      region,
      pixelRatio: pixelRatio,
      tracePage: tracePage,
    );
  }

  @override
  void dispose() => delegate.dispose();
}

void main() {
  tearDown(() => PdfInterpreter.coalesceHairlineStrokes = true);

  testWidgets('merged hairline runs paint the same pixels', (tester) async {
    await tester.runAsync(() async {
      final doc = PdfDocument.open(buildSyntheticLineArtScan(lines: 60));
      final page = doc.page(0);
      final size = PdfPageRenderPlan().pageSize(page);

      List<PdfRenderCommand> record(bool coalesce) {
        PdfInterpreter.coalesceHairlineStrokes = coalesce;
        final writer = PdfStreamingCommandWriter(cos: doc.cos);
        PdfInterpreter(cos: doc.cos, device: writer).drawPage(page);
        return deserializeCommands(writer.snapshot());
      }

      final separate = record(false);
      final merged = record(true);
      expect(separate.whereType<PdfStrokePathCommand>().length,
          greaterThan(50000));
      expect(merged.length, lessThan(separate.length ~/ 100));

      Future<Uint8List> raster(
          List<PdfRenderCommand> commands, double ratio) async {
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(recorder)..scale(ratio);
        PdfPageRenderer.preparePageCanvas(canvas, page, PdfPageRenderPlan());
        replayCommands(commands, CanvasPdfDevice(canvas, pixelRatio: ratio));
        final picture = recorder.endRecording();
        final image = await picture.toImage(
            (size.width * ratio).ceil(), (size.height * ratio).ceil());
        try {
          return (await image.toByteData())!.buffer.asUint8List();
        } finally {
          image.dispose();
          picture.dispose();
        }
      }

      for (final ratio in [0.5, 1.0, 2.0]) {
        final a = await raster(separate, ratio);
        final b = await raster(merged, ratio);
        var differing = 0;
        for (var i = 0; i < a.length; i++) {
          if (a[i] != b[i]) differing++;
        }
        expect(differing, 0, reason: 'at ${ratio}x');
      }
    });
  });

  testWidgets('region replay culls wide hairline runs identically to full draw',
      (tester) async {
    await tester.runAsync(() async {
      final doc =
          PdfDocument.open(buildMultiPagePdf(1, width: 2048, height: 400));
      final page = doc.page(0);
      final ops = <PdfPathSegment>[];
      for (var row = 0; row < 8; row++) {
        final y = 40.0 + row * 40.0;
        for (var col = 0; col < 64; col++) {
          final x = 16.0 + col * 31.0;
          ops
            ..add(PdfMoveTo(x, y))
            ..add(PdfLineTo(x + 20.0, y));
        }
      }
      final cmd = PdfStrokePathCommand(
        PdfPath(ops),
        const PdfColor(0, 0, 0),
        const PdfStroke(width: 0, cap: 0, join: 2),
        1,
      );
      final scene = await PdfRetainedScene.fromCommands(page, [cmd]);
      addTearDown(scene.dispose);
      expect(scene.pathSegmentCount, ops.length);

      const region = Rect.fromLTWH(700, 60, 256, 256);
      final culled = await scene.rasterizeRegion(region, pixelRatio: 1);
      addTearDown(culled.dispose);

      // Reference: replay the whole path with no cullBounds onto the same crop.
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder)..translate(-region.left, -region.top);
      PdfPageRenderer.preparePageCanvas(canvas, page, PdfPageRenderPlan());
      replayCommands([cmd], CanvasPdfDevice(canvas));
      final pic = recorder.endRecording();
      final full = await pic.toImage(256, 256);
      pic.dispose();
      addTearDown(full.dispose);

      final a = (await culled.toByteData())!.buffer.asUint8List();
      final b = (await full.toByteData())!.buffer.asUint8List();
      expect(a, b);
    });
  });

  testWidgets(
      'high-segment coalesced hairline page skips directPicture and uses base raster backend',
      (tester) async {
    final doc = PdfDocument.open(buildSyntheticLineArtScan(lines: 60));
    final page = doc.page(0);
    final backend = _BaseRasterRecordingBackend();

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 400,
          height: 300,
          child: PdfPageView(
            page: page,
            previewIndex: 0,
            tileRasterBackend: backend,
          ),
        ),
      ),
    ));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    });
    await tester.pumpAndSettle();

    expect(
      backend.baseRasterCalls,
      greaterThan(0),
      reason: 'coalesced hairline sheets exceed '
          'directPicturePresentationMaxPathSegments and must rasterize via '
          'the accelerated base-raster route instead of presenting a live '
          'direct ui.Picture',
    );
  });
}
