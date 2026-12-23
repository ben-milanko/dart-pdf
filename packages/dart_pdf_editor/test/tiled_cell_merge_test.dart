import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:dart_pdf_editor/src/tiled_cell_merge.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_document/pdf_document.dart' show PdfRect;
import 'package:pdf_graphics/pdf_graphics.dart';

const _ink = PdfColor(0, 0, 0);
const _red = PdfColor(1, 0, 0);

/// A cell clipped to `[0, step]²` (turned by [turn] radians), repeated
/// [columns] x [rows].
PdfDrawTiledCellCommand _cell(List<PdfRenderCommand> paint,
    {double step = 10,
    double pitch = 10,
    int columns = 6,
    int rows = 6,
    double turn = 0}) {
  final c = math.cos(turn), s = math.sin(turn);
  return PdfDrawTiledCellCommand(
    [
      const PdfSaveCommand(),
      PdfClipPathCommand(
          _path([0, 0, step, 0, step, step, 0, step], turn: turn, close: true),
          PdfFillRule.nonzero),
      ...paint,
      const PdfRestoreCommand(),
    ],
    Float64List.fromList([
      for (var j = 0; j < rows; j++)
        for (var i = 0; i < columns; i++) (i * c - j * s) * pitch,
    ]),
    Float64List.fromList([
      for (var j = 0; j < rows; j++)
        for (var i = 0; i < columns; i++) (i * s + j * c) * pitch,
    ]),
  );
}

PdfPath _path(List<double> xy, {double turn = 0, bool close = false}) {
  final c = math.cos(turn), s = math.sin(turn);
  return PdfPath([
    for (var i = 0; i < xy.length; i += 2)
      if (i == 0)
        PdfMoveTo(xy[0] * c - xy[1] * s, xy[0] * s + xy[1] * c)
      else
        PdfLineTo(xy[i] * c - xy[i + 1] * s, xy[i] * s + xy[i + 1] * c),
    if (close) const PdfClosePath(),
  ]);
}

PdfStrokePathCommand _line(List<double> xy,
        {double width = 2, int cap = 0, double turn = 0, double alpha = 1}) =>
    PdfStrokePathCommand(
        _path(xy, turn: turn), _ink, PdfStroke(width: width, cap: cap), alpha);

/// A circle round (5, 5), the middle of the cell.
PdfPath _circle(double r) {
  final k = r * 0.5522847498;
  return PdfPath([
    PdfMoveTo(5 + r, 5),
    PdfCubicTo(5 + r, 5 + k, 5 + k, 5 + r, 5, 5 + r),
    PdfCubicTo(5 - k, 5 + r, 5 - r, 5 + k, 5 - r, 5),
    PdfCubicTo(5 - r, 5 - k, 5 - k, 5 - r, 5, 5 - r),
    PdfCubicTo(5 + k, 5 - r, 5 + r, 5 - k, 5 + r, 5),
    const PdfClosePath(),
  ]);
}

PdfMergedCell? _merge(PdfDrawTiledCellCommand command, {double ratio = 8}) {
  final device =
      CanvasPdfDevice(Canvas(ui.PictureRecorder()), pixelRatio: ratio);
  return mergeTiledCell(command,
      paintedWidth: device.strokeWidthFor, needsFloor: (_) => false);
}

Future<ByteData> _render(PdfDrawTiledCellCommand command,
    {required bool merged, double ratio = 8, PdfRect? cull}) async {
  CanvasPdfDevice.debugMergeTiledCells = merged;
  try {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..drawColor(const Color(0xFFFFFFFF), BlendMode.src)
      ..scale(ratio)
      ..translate(20, 5);
    CanvasPdfDevice(canvas, pixelRatio: ratio, cullBounds: cull)
        .drawTiledCell(command);
    final picture = recorder.endRecording();
    final image =
        await picture.toImage((85 * ratio).round(), (85 * ratio).round());
    final data = await image.toByteData();
    image.dispose();
    picture.dispose();
    return data!;
  } finally {
    CanvasPdfDevice.debugMergeTiledCells = true;
  }
}

/// Fraction of pixels whose red channel differs by more than [by].
double _differing(ByteData a, ByteData b, {int by = 96}) {
  var n = 0;
  for (var i = 0; i < a.lengthInBytes; i += 4) {
    if ((a.getUint8(i) - b.getUint8(i)).abs() > by ||
        (a.getUint8(i + 1) - b.getUint8(i + 1)).abs() > by) {
      n++;
    }
  }
  return n / (a.lengthInBytes / 4);
}

void main() {
  final fixtures = <String, PdfDrawTiledCellCommand>{
    'diagonal': _cell([
      _line([0, 0, 10, 10]),
    ]),
    'diagonal, square cap': _cell([
      _line([0, 0, 10, 10], cap: 2),
    ]),
    'edge line keeps only the half inside the box': _cell([
      _line([0, 0, 10, 0], width: 4),
    ]),
    'cross in one path': _cell([
      PdfStrokePathCommand(
          PdfPath(const [
            PdfMoveTo(0, 0),
            PdfLineTo(10, 10),
            PdfMoveTo(0, 10),
            PdfLineTo(10, 0),
          ]),
          _ink,
          const PdfStroke(width: 2),
          0.5),
    ]),
    'line overrunning the box, spaced apart': _cell([
      _line([-20, 5, 30, 5]),
    ], pitch: 13),
    'fill filling the box under a line': _cell([
      PdfFillPathCommand(_path([0, 0, 10, 0, 10, 10, 0, 10], close: true), _red,
          PdfFillRule.nonzero, 1),
      _line([0, 0, 10, 10]),
    ]),
    'turned 30 degrees': _cell([
      _line([0, 0, 10, 10], turn: math.pi / 6),
    ], turn: math.pi / 6),
    'circle outlines and dots': _cell([
      PdfStrokePathCommand(
          _circle(3), _ink, const PdfStroke(width: 1, join: 1), 1),
      PdfFillPathCommand(_circle(1.5), _red, PdfFillRule.nonzero, 1),
    ]),
    'stroke clear of the box, translucent': _cell([
      _line([3, 3, 7, 6], cap: 1, alpha: 0.5),
    ]),
  };

  test('a curve that leaves the box is stamped', () {
    expect(
        _merge(_cell([
          PdfStrokePathCommand(
              _circle(6), _ink, const PdfStroke(width: 1, join: 1), 1),
        ])),
        isNull);
    expect(
        _merge(_cell([
          PdfFillPathCommand(_circle(6), _red, PdfFillRule.nonzero, 1),
        ])),
        isNull);
  });

  for (final MapEntry(:key, :value) in fixtures.entries) {
    testWidgets('merged = stamped: $key', (tester) async {
      await tester.runAsync(() async {
        expect(_merge(value), isNotNull, reason: 'has to take the merged path');
        final merged = await _render(value, merged: true);
        final stamped = await _render(value, merged: false);
        // The stamped clip is hard-edged, so single pixels along cell edges
        // round differently; no area may.
        expect(_differing(merged, stamped), lessThan(0.004));
      });
    });
  }

  test('hairlines crossing cells become one line per run', () {
    final command = _cell([
      _line([0, 0, 10, 10], width: 0),
    ], columns: 6, rows: 4);
    final merged = _merge(command)!;
    final segments = merged.layers.single.segments!;
    final pairs = repeatHairlines(segments, command, merged.columns);
    expect(pairs.length ~/ 4, 6 + 4 - 1, reason: 'one per grid diagonal');
    var length = 0.0;
    for (var i = 0; i < pairs.length; i += 4) {
      length += pairs[i + 2] - pairs[i];
    }
    expect(length, closeTo(24 * 10, 1e-3), reason: 'every repeat covered once');
  });

  test('hairlines that stay in their cell are repeated one by one', () {
    final command = _cell([
      _line([2, 2, 8, 2], width: 0),
    ]);
    final merged = _merge(command)!;
    final pairs = repeatHairlines(
        merged.layers.single.segments!, command, merged.columns);
    expect(pairs.length ~/ 4, 36);
  });

  test('lines along the grid run its whole length', () {
    for (final (columns, rows, line) in [
      (6, 1, [0.0, 5.0, 10.0, 5.0]),
      (6, 2, [0.0, 5.0, 10.0, 5.0]),
      (3, 6, [5.0, 0.0, 5.0, 10.0]),
      (1, 6, [5.0, 10.0, 5.0, 0.0]),
    ]) {
      final command =
          _cell([_line(line, width: 0)], columns: columns, rows: rows);
      final merged = _merge(command)!;
      final pairs = repeatHairlines(
          merged.layers.single.segments!, command, merged.columns);
      expect(pairs.length ~/ 4, line[1] == line[3] ? rows : columns);
      expect((pairs[2] - pairs[0]).abs() + (pairs[3] - pairs[1]).abs(), 60);
    }
  });

  test('anything not provably the same picture is stamped', () {
    PdfFillPathCommand fill(List<double> xy) => PdfFillPathCommand(
        _path(xy, close: true), _red, PdfFillRule.nonzero, 1);
    final refused = <String, PdfDrawTiledCellCommand>{
      'repeats overlap': _cell([
        _line([0, 0, 10, 10]),
      ], pitch: 7),
      'fill leaves the box': _cell([
        fill([-5, -5, 5, -5, 5, 5]),
      ]),
      'round cap shows inside the box': _cell([
        _line([5, 5, 30, 5], cap: 1),
      ]),
      'joined stroke crosses the box': _cell([
        _line([0, 0, 5, 10, 10, 0]),
      ]),
      'blend mode': _cell([
        const PdfSetBlendModeCommand(PdfBlendMode.multiply),
        _line([2, 2, 8, 2]),
      ]),
      'nested clip': _cell([
        const PdfSaveCommand(),
        PdfClipPathCommand(
            _path([0, 0, 5, 0, 5, 5, 0, 5], close: true), PdfFillRule.nonzero),
        _line([2, 2, 8, 2]),
        const PdfRestoreCommand(),
      ]),
    };
    refused.forEach((name, command) {
      expect(_merge(command), isNull, reason: name);
    });
    final whole = fixtures['diagonal']!;
    expect(
        _merge(PdfDrawTiledCellCommand(
            whole.cellCommands,
            Float64List.fromList([...whole.originsX.take(35), 53.0]),
            whole.originsY)),
        isNull,
        reason: 'origins off the grid');
  });

  testWidgets('a cull region drops only repeats it cannot see', (tester) async {
    await tester.runAsync(() async {
      // y-down here, so page space and canvas space agree up to the offset.
      const cull = PdfRect(12, 12, 31, 31);
      for (final command in [
        fixtures['fill filling the box under a line']!,
        // Refused by the merge, so culling runs in the stamping loop.
        _cell([
          _line([0, 0, 5, 10, 10, 0]),
        ]),
      ]) {
        final all = await _render(command, merged: true);
        final culled = await _render(command, merged: true, cull: cull);
        const ratio = 8, side = 85 * ratio;
        var outside = 0;
        for (var y = 0; y < side; y++) {
          for (var x = 0; x < side; x++) {
            final px = x / ratio - 20, py = y / ratio - 5;
            final at = (y * side + x) * 4;
            final same = all.getUint32(at) == culled.getUint32(at);
            if (cull.contains(px, py)) {
              expect(same, isTrue, reason: 'pixel ($x, $y) is in view');
            } else if (!same) {
              outside++;
            }
          }
        }
        expect(outside, greaterThan(1000), reason: 'far repeats are skipped');
      }
    });
  });
}
