// PdfInterpreter.coalesceHairlineStrokes must not change a pixel: a run of
// hairline subpaths stroked as one path paints what the separate strokes
// painted, because each hairline subpath is rasterized on its own. Checked on
// the raster-to-vector scan shape (tens of thousands of `m l S` pixel runs),
// through the worker's wire format, at several replay scales.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_graphics/pdf_graphics.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';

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
}
