import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';

import 'render_smoke_test.dart' show loadSystemFonts;

Future<PdfInkMap> _ink(Uint8List pdf, double ratio) async {
  final image = await PdfPageRenderer.renderImage(PdfDocument.open(pdf).page(0),
      pixelRatio: ratio);
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  final map = PdfInkMap.fromRgba(
      Uint8List.sublistView(data!), image.width, image.height, ratio);
  image.dispose();
  return map;
}

/// The furthest any part of the sheet is from where it should be, in points.
double _error(PdfPageAlignment found, PdfPageAlignment truth,
    [ui.Size size = const ui.Size(1191, 842)]) {
  var worst = 0.0;
  for (final p in [
    ui.Offset.zero,
    ui.Offset(size.width, 0),
    ui.Offset(0, size.height),
    ui.Offset(size.width, size.height),
  ]) {
    worst = math.max(worst, (found.apply(p) - truth.apply(p)).distance);
  }
  return worst;
}

void main() {
  test('trace', () async {
    await loadSystemFonts();
    const h = 842.0;
    for (final c in <(double, double, double, double)>[
      (1, 0, 0, 0),
      (1, 6, -4, 0),
      (1, 1, 0.6, 0),
      (.985, 9, 5, 0),
      (.97, -8, 14, 0),
      (1, 40, -30, 0),
      (.92, 20, 50, 0),
      (.707, 100, 50, 0),
      (.99, 3, 10, 0.4),
      (1, 3, 10, 1.3),
    ]) {
      final (s, dx, dy, turn) = c;
      final r = math.min(1.5, 1400 / 1191);
      final before = await _ink(buildDrawingRevision(DrawingRevision.a), r);
      final after = await _ink(
          buildDrawingRevision(DrawingRevision.b,
              scale: s, dx: dx, dy: dy, turn: turn),
          r);
      final clock = Stopwatch()..start();
      final e = await PdfAlignmentEstimator(before, after).estimate();
      // y-up plot transform as displayed
      final t = turn * math.pi / 180;
      final truth = PdfPageAlignment(
          scale: s,
          rotation: -t,
          dx: dx - s * math.sin(t) * h,
          dy: h - dy - s * math.cos(t) * h);
      print(
          '$c ${clock.elapsedMilliseconds}ms ${e.unalignedMatch.toStringAsFixed(3)}'
          '->${e.match.toStringAsFixed(3)} err ${_error(e.alignment, truth).toStringAsFixed(3)} ${e.alignment}');
    }
  });
}
