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
  group('PdfPageAlignment', () {
    const move = PdfPageAlignment.raw(.98, .02, 14, -9);

    test('two pairs of points give the shift, scale and turn between them', () {
      final truth = PdfPageAlignment(scale: .97, rotation: .02, dx: 12, dy: -7);
      const p1 = ui.Offset(100, 120), p2 = ui.Offset(900, 640);
      final found = PdfPageAlignment.fromPoints(
        before1: p1,
        after1: truth.apply(p1),
        before2: p2,
        after2: truth.apply(p2),
      )!;
      expect(found.scale, closeTo(.97, 1e-9));
      expect(found.rotation, closeTo(.02, 1e-9));
      expect(_error(found, truth), lessThan(1e-6));
    });

    test('points picked on top of each other say nothing', () {
      PdfPageAlignment? of(ui.Offset b2, ui.Offset a2) =>
          PdfPageAlignment.fromPoints(
            before1: const ui.Offset(10, 10),
            after1: const ui.Offset(10, 10),
            before2: b2,
            after2: a2,
          );
      expect(of(const ui.Offset(12, 10), const ui.Offset(500, 10)), isNull);
      expect(of(const ui.Offset(500, 10), const ui.Offset(12, 10)), isNull);
    });

    test('the inverse goes back, and a box keeps its corners inside', () {
      const p = ui.Offset(321, 654);
      expect((move.inverse.apply(move.apply(p)) - p).distance, lessThan(1e-9));
      const box = ui.Rect.fromLTWH(10, 20, 300, 200);
      final moved = move.applyRect(box);
      for (final corner in [box.topLeft, box.topRight, box.bottomLeft]) {
        expect(moved.inflate(1e-6).contains(move.apply(corner)), isTrue);
      }
      expect(move.nudged(1, 2).apply(p) - move.apply(p),
          within(distance: 1e-9, from: const ui.Offset(1, 2)));
    });
  });

  group('PdfAlignmentEstimator', () {
    const h = 842.0;
    final ratio = math.min(1.5, 1400 / 1191);
    late PdfInkMap before;

    setUpAll(() async {
      await loadSystemFonts();
      before = await _ink(buildDrawingRevision(DrawingRevision.a), ratio);
    });

    for (final (s, dx, dy, turn) in <(double, double, double, double)>[
      (1, 6, -4, 0),
      (1, 1, 0.6, 0),
      (.985, 9, 5, 0),
      (.97, -8, 14, 0),
      (.92, 20, 50, 0),
      (.707, 100, 50, 0), // A3 on A4
      (.99, 3, 10, 0.4),
      (1, 3, 10, 1.3),
    ]) {
      test('finds scale $s, move $dx, $dy, turn $turn in a revised drawing',
          () async {
        final after = await _ink(
            buildDrawingRevision(DrawingRevision.b,
                scale: s, dx: dx, dy: dy, turn: turn),
            ratio);
        final found = await PdfAlignmentEstimator(before, after).estimate();
        // the fixture's y-up plot transform, as displayed
        final t = turn * math.pi / 180;
        final truth = PdfPageAlignment(
            scale: s,
            rotation: -t,
            dx: dx - s * math.sin(t) * h,
            dy: h - dy - s * math.cos(t) * h);
        // a third of a point is an eighth of a millimetre on paper
        expect(_error(found.alignment, truth), lessThan(0.35),
            reason: '${found.alignment}');
        expect(found.match, greaterThan(found.unalignedMatch));
      });
    }

    test('leaves a drawing alone that already lines up', () async {
      final after = await _ink(buildDrawingRevision(DrawingRevision.b), ratio);
      final found = await PdfAlignmentEstimator(before, after).estimate();
      expect(found.alignment, PdfPageAlignment.identity);
    });

    test('leaves blank and unrelated sheets alone', () async {
      final blank = PdfInkMap.fromRgba(
          Uint8List(600 * 400 * 4)..fillRange(0, 600 * 400 * 4, 255),
          600,
          400,
          ratio);
      for (final other in [
        blank,
        await _ink(buildMultiPagePdf(1), ratio),
      ]) {
        final found = await PdfAlignmentEstimator(before, other).estimate();
        expect(found.alignment, PdfPageAlignment.identity);
      }
    });
  });
}
