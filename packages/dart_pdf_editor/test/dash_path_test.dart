import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:dart_pdf_editor/src/dash_path.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_document/pdf_document.dart' show PdfRect;
import 'package:pdf_graphics/pdf_graphics.dart';

PdfPath _polyline(List<double> xy, {bool close = false}) => PdfPath([
      PdfMoveTo(xy[0], xy[1]),
      for (var i = 2; i < xy.length; i += 2) PdfLineTo(xy[i], xy[i + 1]),
      if (close) const PdfClosePath(),
    ]);

const _side = 100;

Future<ByteData> _render(PdfPath path, PdfStroke stroke,
    {required bool direct,
    double alpha = 1,
    double scale = 4,
    PdfRect? cull}) async {
  CanvasPdfDevice.debugDashLinesDirectly = direct;
  try {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..drawColor(const Color(0xFFFFFFFF), BlendMode.src)
      ..scale(scale);
    CanvasPdfDevice(canvas, pixelRatio: scale, cullBounds: cull)
        .strokePath(path, const PdfColor(0, 0, 0), stroke, alpha);
    final picture = recorder.endRecording();
    final side = (_side * scale).round();
    final image = await picture.toImage(side, side);
    final data = await image.toByteData();
    image.dispose();
    picture.dispose();
    return data!;
  } finally {
    CanvasPdfDevice.debugDashLinesDirectly = true;
  }
}

/// Pixels whose red channel differs by more than [by].
int _differing(ByteData a, ByteData b, {int by = 48}) {
  var n = 0;
  for (var i = 0; i < a.lengthInBytes; i += 4) {
    if ((a.getUint8(i) - b.getUint8(i)).abs() > by) n++;
  }
  return n;
}

int _inked(ByteData a, {int below = 128}) {
  var n = 0;
  for (var i = 0; i < a.lengthInBytes; i += 4) {
    if (a.getUint8(i) < below) n++;
  }
  return n;
}

void main() {
  test('cuts a line into its on dashes', () {
    final dashes = dashStraightLines(_polyline([0, 0, 20, 0]), [5, 3], 0)!;
    expect(dashes.joined, isNull);
    expect(dashes.pairs, [0, 0, 5, 0, 8, 0, 13, 0, 16, 0, 20, 0]);
  });

  test('phase starts inside the pattern', () {
    expect(dashStraightLines(_polyline([0, 0, 10, 0]), [5, 3], 2)!.pairs,
        [0, 0, 3, 0, 6, 0, 10, 0]);
    // Inside the gap.
    expect(dashStraightLines(_polyline([0, 0, 10, 0]), [5, 3], 6)!.pairs,
        [2, 0, 7, 0]);
  });

  test('an odd pattern repeats doubled', () {
    expect(dashStraightLines(_polyline([0, 0, 12, 0]), [3], 0)!.pairs,
        [0, 0, 3, 0, 6, 0, 9, 0]);
  });

  test('a dash that turns a corner and meets the end stays one stroke', () {
    // Off from 5 to 8, then on across the corner at 10 to the end at 12.
    final dashes =
        dashStraightLines(_polyline([0, 0, 10, 0, 10, 2]), [5, 3], 0)!;
    expect(dashes.pairs, [0, 0, 5, 0]);
    expect(dashes.joined!.getBounds(), const Rect.fromLTRB(8, 0, 10, 2));
    expect(dashes.joined!.computeMetrics().single.length, closeTo(4, 1e-6));
  });

  test('each subpath restarts the pattern', () {
    final path = PdfPath(const [
      PdfMoveTo(0, 0),
      PdfLineTo(4, 0),
      PdfMoveTo(0, 9),
      PdfLineTo(4, 9),
    ]);
    expect(dashStraightLines(path, [3, 3], 0)!.pairs, [0, 0, 3, 0, 0, 9, 3, 9]);
  });

  test('declines curves and unusable patterns', () {
    final curve = PdfPath(const [
      PdfMoveTo(0, 0),
      PdfCubicTo(1, 1, 2, 1, 3, 0),
    ]);
    expect(dashStraightLines(curve, [3, 3], 0), isNull);
    expect(dashStraightLines(_polyline([0, 0, 9, 0]), [0, 0], 0), isNull);
    expect(dashStraightLines(_polyline([0, 0, 1e9, 0]), [1e-3], 0), isNull,
        reason: 'too many dashes to cut');
  });

  test('a visible window costs only the dashes in it', () {
    // A million dashes long, a window ten wide.
    final all = dashStraightLines(_polyline([0, 0, 6e6, 0]), [4, 2], 0,
        visible: const PdfRect(2999990, -5, 3000050, 5))!;
    expect(all.pairs.length ~/ 4, inInclusiveRange(10, 12));
    expect(
        all.pairs.every((v) => v == 0 || (v > 2999900 && v < 3000100)), isTrue);
    expect(
        dashStraightLines(_polyline([0, 50, 6e6, 50]), [4, 2], 0,
                visible: const PdfRect(0, -5, 60, 5))!
            .pairs,
        isEmpty);
  });

  testWidgets('paints what the engine dasher paints', (tester) async {
    await tester.runAsync(() async {
      final random = math.Random(3);
      const patterns = [
        [6.0, 3.0],
        [5.0],
        [12.0, 3.0, 2.0, 3.0],
        [9.0, 4.0, 0.0, 4.0],
        [0.0, 4.0],
        [40.0, 7.0, 1.0],
      ];
      for (var i = 0; i < 60; i++) {
        final points = 2 + random.nextInt(5);
        final path = _polyline([
          for (var p = 0; p < 2 * points; p++) random.nextDouble() * _side,
        ], close: random.nextInt(3) == 0);
        final stroke = PdfStroke(
          width: const [0.1, 1.0, 3.0][i % 3],
          cap: random.nextInt(3),
          join: random.nextInt(3),
          dashArray: patterns[i % patterns.length],
          dashPhase: random.nextInt(3) * 3.7,
        );
        final alpha = i % 4 == 0 ? 0.4 : 1.0;
        final ours = await _render(path, stroke, direct: true, alpha: alpha);
        final engine = await _render(path, stroke, direct: false, alpha: alpha);
        expect(_differing(ours, engine), lessThan(12), reason: 'case $i');

        // Culled, the window itself must not change.
        const cull = PdfRect(35, 35, 65, 65);
        final culled =
            await _render(path, stroke, direct: true, alpha: alpha, cull: cull);
        var wrong = 0;
        for (var y = 35 * 4; y < 65 * 4; y++) {
          for (var x = 35 * 4; x < 65 * 4; x++) {
            final at = (y * _side * 4 + x) * 4;
            if ((culled.getUint8(at) - ours.getUint8(at)).abs() > 48) wrong++;
          }
        }
        expect(wrong, 0, reason: 'case $i, culled');
      }
    });
  });

  testWidgets('dots of a hairline dash-dot line survive', (tester) async {
    await tester.runAsync(() async {
      final data = await _render(_polyline([10, 50.1, 90, 50.1]),
          const PdfStroke(width: 0.1, cap: 1, dashArray: [0, 4]),
          direct: true);
      expect(_inked(data, below: 240), greaterThanOrEqualTo(20));
    });
  });
}
