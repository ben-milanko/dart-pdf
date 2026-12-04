// Regression test: round-capped hairlines must survive deep zoom on Impeller.
//
// `CanvasPdfDevice.strokeWidthFor` paints every sub-pixel stroke as a
// zero-width hairline, which is one device pixel at any replay scale. A CAD
// sheet that rules its tables in 0.36 pt `1 J` (round cap) lines therefore
// reaches the canvas as round-capped hairlines - and **Impeller paints nothing
// at all** for a zero-width round-capped stroke once the canvas scale passes
// about 5x. Butt and square caps are unaffected at every scale. On an iPad the
// table's row lines vanished from every zoomed tile while the closed outline
// rectangle (no caps) still drew. The device now paints a hairline's round cap
// as a square one, which reaches the same half pixel past each end.
//
// The rendering assertions pass on Skia either way, so this test earns its
// keep under `flutter test --enable-impeller` (see the CI job "Test
// dart_pdf_editor compositing on Impeller").
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';

const _pageHeight = 842.0;

Uint8List _pdf(String content) {
  final objects = <String>[
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 1191 $_pageHeight] '
        '/Contents 4 0 R /Resources << >> >>',
    '<< /Length ${content.length} >>\nstream\n$content\nendstream',
  ];
  final buffer = StringBuffer('%PDF-1.4\n');
  final offsets = <int>[];
  for (var i = 0; i < objects.length; i++) {
    offsets.add(buffer.length);
    buffer.write('${i + 1} 0 obj\n${objects[i]}\nendobj\n');
  }
  final xrefOffset = buffer.length;
  buffer
    ..write('xref\n0 ${objects.length + 1}\n')
    ..write('0000000000 65535 f \n');
  for (final offset in offsets) {
    buffer.write('${offset.toString().padLeft(10, '0')} 00000 n \n');
  }
  buffer
    ..write('trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\n')
    ..write('startxref\n$xrefOffset\n%%EOF\n');
  return ascii(buffer.toString());
}

/// Rows of the raster's middle column that carry ink.
Future<int> _inkedRows(ui.Image image) async {
  final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  final x = image.width ~/ 2;
  var rows = 0;
  for (var y = 0; y < image.height; y++) {
    if (data.getUint8((y * image.width + x) * 4) < 200) rows++;
  }
  return rows;
}

void main() {
  test('a hairline round cap is painted square; real widths keep it', () {
    expect(CanvasPdfDevice.strokeCapFor(1, 0), StrokeCap.square);
    expect(CanvasPdfDevice.strokeCapFor(1, 0.36), StrokeCap.round);
    expect(CanvasPdfDevice.strokeCapFor(0, 0), StrokeCap.butt);
    expect(CanvasPdfDevice.strokeCapFor(2, 0), StrokeCap.square);
  });

  // The PDF's own lines: 6 units under `0.06 cm` is 0.36 pt, round caps and
  // joins, one segment each, running well past both sides of the tile.
  for (final (label, content) in [
    ('0.36 pt', '0.06 0 0 0.06 0 0 cm 6 w 1 J 1 j'),
    ('0 w', '0 w 1 J 1 j'),
  ]) {
    testWidgets('$label round-capped rules survive a deep-zoom tile',
        (tester) async {
      await tester.runAsync(() async {
        final scale = label == '0 w' ? 1.0 : 1 / 0.06;
        String rule(double y) => '${190.8 * scale} ${y * scale} m '
            '${359.4 * scale} ${y * scale} l S';
        final page = PdfDocument.open(_pdf(
          'q $content ${rule(298.1)} ${rule(270.0)} Q',
        )).page(0);
        final scene = await PdfRetainedScene.record(page);
        addTearDown(scene.dispose);
        // A tile inside the rules' span: both endpoints are off the tile, the
        // way a viewer zoomed into a table row sees them.
        const tile = Rect.fromLTWH(250, _pageHeight - 300, 60, 40);
        for (final ratio in [2.0, 4.0, 6.0, 9.6, 16.0]) {
          final image = await scene.rasterizeRegion(tile, pixelRatio: ratio);
          expect(await _inkedRows(image), greaterThanOrEqualTo(2),
              reason: 'both rules must paint at ${ratio}x');
          image.dispose();
        }
      });
    });
  }
}
