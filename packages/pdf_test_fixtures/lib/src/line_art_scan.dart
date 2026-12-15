import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:pdf_cos/pdf_cos.dart';

/// Deterministic 64-bit LCG, as in `cad_strip.dart` (VM-only).
class _Lcg {
  _Lcg(this._state);
  int _state;

  int _next() => _state =
      (_state * 6364136223846793005 + 1442695040888963407) & 0x7FFFFFFFFFFFFFFF;

  double unit() => (_next() >> 11) * (1.0 / (1 << 52));

  double range(double lo, double hi) => lo + unit() * (hi - lo);

  int intBelow(int n) => (unit() * n).floor();
}

/// Builds a deterministic one-page PDF in the shape a raster-to-vector scan
/// product writes: a scanned drawing stored as **one hairline stroke per run
/// of black pixels**, column by column - `x y m x y' l S` hundreds of
/// thousands of times, under one `0 w`.
///
/// The shape is profiled from a real (unredistributable) single-page A3
/// correlation sheet: a `0.12` CTM over a lattice 1.5 units apart (400 dpi),
/// x offsets of `0.496094 + 1.5k`, six-significant-digit coordinates, a
/// `2 w` frame stroked first, then `0 w 2 j 0 G` and ~300k vertical runs. That
/// page cost a viewer one device call, render command, codec record, replay
/// step and raster draw per pixel run until the interpreter learned to merge
/// hairline runs (`PdfInterpreter.coalesceHairlineStrokes`); it is also the
/// input of the optimiser's scanned-line-art pass.
///
/// The drawing is a frame, a title block, table rules, rings, and many thick
/// lines at random angles (a slanted line is what turns into one short run
/// per column it crosses), plus some glyph-sized blobs standing in for
/// lettering. [lines] scales the stroke count: the default 800 gives about
/// 320k runs in 11.1 MB of content (the profiled page: 299k in 10.4 MB). The page is [widthPt] x [heightPt] (A3 portrait by default).
/// FlateDecode-compressed, no timestamps: byte-identical across runs.
Uint8List buildSyntheticLineArtScan({
  int lines = 800,
  int seed = 20261204,
  double widthPt = 841.89,
  double heightPt = 1190.55,
}) {
  // Lattice: 1.5 units under a 0.12 CTM is 0.18 pt per pixel (400 dpi).
  const pitch = 1.5, scale = 0.12, x0 = 0.496094, y0 = 3.73047;
  final width = (widthPt / scale / pitch).floor() - 2;
  final height = (heightPt / scale / pitch).floor() - 3;
  final pixels = Uint8List(width * height); // row-major, row 0 at the bottom
  void set(int x, int y) {
    if (x >= 0 && x < width && y >= 0 && y < height) pixels[y * width + x] = 1;
  }

  void block(int x, int y, int w, int h) {
    for (var j = 0; j < h; j++) {
      for (var i = 0; i < w; i++) {
        set(x + i, y + j);
      }
    }
  }

  void line(double ax, double ay, double bx, double by, int thickness) {
    final steps = math.max((bx - ax).abs(), (by - ay).abs()).ceil();
    for (var s = 0; s <= steps; s++) {
      final t = steps == 0 ? 0.0 : s / steps;
      block((ax + (bx - ax) * t).round(), (ay + (by - ay) * t).round(),
          thickness, thickness);
    }
  }

  void ring(int cx, int cy, int r, int thickness) {
    final outer = (r + thickness) * (r + thickness), inner = r * r;
    for (var y = cy - r - thickness; y <= cy + r + thickness; y++) {
      for (var x = cx - r - thickness; x <= cx + r + thickness; x++) {
        final d = (x - cx) * (x - cx) + (y - cy) * (y - cy);
        if (d >= inner && d < outer) set(x, y);
      }
    }
  }

  final random = _Lcg(seed);
  // Frame and title block.
  const margin = 60;
  line(margin + 0, margin + 0, width - margin - 4.0, margin + 0, 4);
  line(margin + 0, height - margin - 4.0, width - margin - 4.0,
      height - margin - 4.0, 4);
  line(margin + 0, margin + 0, margin + 0, height - margin - 4.0, 4);
  line(width - margin - 4.0, margin + 0, width - margin - 4.0,
      height - margin - 4.0, 4);
  final titleTop = margin + 520;
  final titleLeft = width - margin - 1900;
  line(titleLeft + 0, margin + 0, titleLeft + 0, titleTop + 0, 3);
  for (var y = margin + 104; y <= titleTop; y += 104) {
    line(titleLeft + 0, y + 0, width - margin - 4.0, y + 0, 3);
  }
  for (var x = titleLeft + 475; x < width - margin; x += 475) {
    line(x + 0, margin + 0, x + 0, titleTop - 104.0, 2);
  }
  // A table in the upper left.
  final tableTop = height - margin - 200, tableLeft = margin + 200;
  for (var r = 0; r <= 24; r++) {
    final y = tableTop - r * 60;
    line(tableLeft + 0, y + 0, tableLeft + 1600.0, y + 0, r % 6 == 0 ? 3 : 2);
  }
  for (final dx in const [0, 300, 700, 1100, 1600]) {
    line(tableLeft + dx + 0, tableTop + 0, tableLeft + dx + 0,
        tableTop - 1440.0, 2);
  }
  // Lettering: glyph-sized clusters of strokes in the table and title block.
  void word(int x, int y, int letters) {
    for (var i = 0; i < letters; i++) {
      final gx = x + i * 26;
      for (var k = 0; k < 4; k++) {
        final ax = gx + random.intBelow(18), ay = y + random.intBelow(34);
        final bx = gx + random.intBelow(18), by = y + random.intBelow(34);
        line(ax + 0, ay + 0, bx + 0, by + 0, 3);
      }
    }
  }

  for (var r = 0; r < 24; r++) {
    for (final dx in const [0, 300, 700, 1100]) {
      word(tableLeft + dx + 20, tableTop - r * 60 - 48, 3 + random.intBelow(8));
    }
  }
  for (var y = margin + 30; y < titleTop - 60; y += 104) {
    for (var x = titleLeft + 30; x < width - margin - 300; x += 475) {
      word(x, y, 4 + random.intBelow(10));
    }
  }
  // The drawing: rings and many thick slanted lines.
  final drawTop = tableTop - 1600, drawBottom = titleTop + 120;
  for (var i = 0; i < lines ~/ 40; i++) {
    ring(
        margin + 300 + random.intBelow(width - 2 * margin - 600),
        drawBottom + 200 + random.intBelow(drawTop - drawBottom - 400),
        20 + random.intBelow(160),
        2 + random.intBelow(3));
  }
  for (var i = 0; i < lines; i++) {
    final ax = random.range(margin + 100, width - margin - 100.0);
    final ay = random.range(drawBottom + 0.0, drawTop + 0.0);
    final length = random.range(80, 900);
    final angle = random.range(0, math.pi);
    var dx = length * math.cos(angle), dy = length * math.sin(angle);
    // Turn back from an edge rather than pile lines up along it.
    if (ax + dx < margin + 10 || ax + dx > width - margin - 10) dx = -dx;
    if (ay + dy > drawTop) dy = -dy;
    line(
        ax,
        ay,
        (ax + dx).clamp(margin + 10, width - margin - 10),
        (ay + dy).clamp(drawBottom + 0.0, drawTop + 0.0),
        2 + random.intBelow(3));
  }

  String g(double v) {
    final text = v.toStringAsPrecision(6);
    if (!text.contains('.')) return text;
    return text
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }

  final frameW = width * pitch, frameH = height * pitch;
  final out = StringBuffer()
    ..write('q $scale 0 0 $scale 0 0 cm\nq\n')
    ..write('0 3 m\n0 ${g(frameH + 4)} l\n${g(frameW + 1)} ${g(frameH + 4)} l\n'
        '${g(frameW + 1)} 3 l\nh\nW n\n2 w\n2 j\n1 i\n0 G\n')
    ..write('$x0 $y0 ${g(frameW)} ${g(frameH)} re\nS\nQ\n0 w\n2 j\n0 G\n');
  for (var x = 0; x < width; x++) {
    final cx = g(x0 + pitch * x);
    var y = 0;
    while (y < height) {
      if (pixels[y * width + x] == 0) {
        y++;
        continue;
      }
      final start = y;
      while (y < height && pixels[y * width + x] != 0) {
        y++;
      }
      out.write('$cx ${g(y0 + pitch * start)} m\n'
          '$cx ${g(y0 + pitch * y)} l\nS\n');
    }
  }
  out.write('Q\n');

  final builder = CosDocumentBuilder();
  const pageRef = CosReference(3, 0);
  builder.add(CosDictionary({
    'Type': const CosName('Catalog'),
    'Pages': const CosReference(2, 0),
  })); // obj 1
  builder.add(CosDictionary({
    'Type': const CosName('Pages'),
    'Kids': CosArray([pageRef]),
    'Count': const CosInteger(1),
  })); // obj 2
  builder.add(CosDictionary({
    'Type': const CosName('Page'),
    'Parent': const CosReference(2, 0),
    'MediaBox': CosArray([
      const CosInteger(0),
      const CosInteger(0),
      CosReal(widthPt),
      CosReal(heightPt),
    ]),
    'Resources': CosDictionary({}),
    'Contents': const CosReference(4, 0),
  })); // obj 3
  final deflated = Uint8List.fromList(
      const ZLibEncoder().encode(Uint8List.fromList(out.toString().codeUnits)));
  builder.add(CosStream(
    CosDictionary({
      'Filter': const CosName('FlateDecode'),
      'Length': CosInteger(deflated.length),
    }),
    deflated,
  )); // obj 4
  return builder.build(root: const CosReference(1, 0));
}
