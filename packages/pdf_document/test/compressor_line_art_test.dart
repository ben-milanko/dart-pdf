import 'dart:convert';
import 'dart:typed_data';

import 'package:pdf_cos/pdf_cos.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:pdf_document/src/compressor_line_art.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';
import 'package:test/test.dart';

const _lineArt = PdfCompressionOptions(convertScannedLineArt: true);

void main() {
  test('rebuilds a scan stored as hairline runs as an exact image mask', () {
    final scan = _Scan.drawing();
    final input = _pdf('q 0.12 0 0 0.12 0 0 cm\n0 w\n0.5 0 0 RG\n'
        '${scan.verticalRuns()}'
        // Off the pixel lattice, and a curve: both must stay vectors.
        '10.1 20.05 m 10.1 30 l S\n'
        '5 5 m 10 10 20 20 30 5 c S\n'
        'Q\n');
    final result =
        PdfCompressor.optimize(PdfDocument.open(input), options: _lineArt);
    expect(result.lineArtConverted, 1);
    expect(result.bytesAfter, lessThan(result.bytesBefore ~/ 3));
    expect(
        result.steps.map((s) => s.kind), contains(PdfCompressionKind.lineArt));
    expect(result.warnings, isEmpty);
    expect(result.unconvertedLineArtStrokes, 0);

    final output = PdfDocument.open(result.bytes);
    final content = latin1.decode(output.page(0).contentBytes());
    expect(content, contains('0.5 0 0 rg'),
        reason: 'the stroke colour paints the stencil');
    expect(content, contains('/DartPdfLineArt0 Do'));
    expect(content, contains('10.1 20.05 m 10.1 30 l S'));
    expect(content, contains('30 5 c S'));
    expect(RegExp(r'\bS\b').allMatches(content), hasLength(2));
    expect(content, startsWith('q 0.12 0 0 0.12 0 0 cm\n0 w\n0.5 0 0 RG'));

    final image = _image(output, 'DartPdfLineArt0');
    expect(image.dictionary['ImageMask'], const CosBoolean(true));
    expect(output.cos.decodeStreamData(image), scan.expectedMask(),
        reason: 'every pixel the runs painted, and no other');
    final matrix = RegExp(r'([-\d.]+) 0 0 ([-\d.]+) ([-\d.]+) ([-\d.]+) cm\n/D')
        .firstMatch(content)!;
    final bounds = scan.bounds;
    expect(double.parse(matrix[1]!), closeTo(bounds.columns * 1.5, 1e-3));
    expect(double.parse(matrix[2]!), closeTo(bounds.rows * 1.5, 1e-3));
    expect(double.parse(matrix[3]!),
        closeTo(_Scan.x0 + 1.5 * bounds.minColumn - 0.75, 1e-3));
    expect(double.parse(matrix[4]!),
        closeTo(_Scan.y0 + 1.5 * bounds.minRow, 1e-3));
  });

  test('horizontal runs build the same mask', () {
    final scan = _Scan.drawing();
    final result = PdfCompressor.optimize(
        PdfDocument.open(_pdf('0 w\n${scan.horizontalRuns()}')),
        options: _lineArt);
    expect(result.lineArtConverted, 1);
    final output = PdfDocument.open(result.bytes);
    expect(output.cos.decodeStreamData(_image(output, 'DartPdfLineArt0')),
        scan.transposed().expectedMask());
  });

  test('a wide scan tolerates six-digit rounding of large endpoints', () {
    final scan = _Scan.drawing();
    final runs = scan.horizontalRuns(pitch: 0.4375, edgeOrigin: 9970.003);
    final doc = PdfDocument.open(_pdf('0 w\n$runs'));
    final result = PdfCompressor.optimize(doc, options: _lineArt);
    expect(result.lineArtConverted, 1);
    final out = PdfDocument.open(result.bytes);
    expect(out.cos.decodeStreamData(_image(out, 'DartPdfLineArt0')),
        scan.transposed().expectedMask());
  });

  test('wide scan retains runs quantized across a half-decimal boundary', () {
    final scan = _Scan.drawing();
    final runs = scan.horizontalRuns(
      pitch: 0.4375,
      edgeOrigin: 9970.002,
      roundAcrossDecimalBoundary: true,
    );
    final result = PdfCompressor.optimize(PdfDocument.open(_pdf('0 w\n$runs')),
        options: _lineArt);
    expect(result.lineArtConverted, 1);
    final out = PdfDocument.open(result.bytes);
    expect(out.cos.decodeStreamData(_image(out, 'DartPdfLineArt0')),
        scan.transposed().expectedMask());
    final content = latin1.decode(out.page(0).contentBytes());
    expect(RegExp(r'\bS\b').allMatches(content), isEmpty,
        reason: 'no scan runs are left as individual hairlines');
  });

  test('extra-wide scan keeps exact ink across a coarse decimal grid', () {
    final scan = _Scan.drawing();
    final runs = scan.horizontalRuns(
      pitch: 0.39470852,
      edgeOrigin: 9960.003,
    );
    final result = PdfCompressor.optimize(PdfDocument.open(_pdf('0 w\n$runs')),
        options: _lineArt);
    expect(result.lineArtConverted, 1);
    final out = PdfDocument.open(result.bytes);
    expect(out.cos.decodeStreamData(_image(out, 'DartPdfLineArt0')),
        scan.transposed().expectedMask());
    expect(
        RegExp(r'\bS\b').allMatches(latin1.decode(out.page(0).contentBytes())),
        isEmpty);
  });

  test('near-grid offsets not on the print quantum stay vectors', () {
    final scan = _Scan.drawing();
    final runs =
        scan.horizontalRuns(pitch: 0.4375, edgeOrigin: 9970.003, offGrid: true);
    final result = PdfCompressor.optimize(PdfDocument.open(_pdf('0 w\n$runs')),
        options: _lineArt);
    expect(result.lineArtConverted, 0);
  });

  test('coalesces translated scan paths in balanced graphics scopes', () {
    final scan = _Scan.drawing();
    const post = 'q 0.8 0 0 RG 450 450 m 470 460 l S Q\n';
    final ordinary = PdfCompressor.optimize(
      PdfDocument.open(_pdf('0 w\n${scan.verticalRuns()}')),
      options: _lineArt,
    );
    final source = _pdf(
      '1 w 1 J\n${_translatedRuns(scan, residual: true)}$post',
      annotation: true,
    );
    final converted = PdfCompressor.optimize(
      PdfDocument.open(source),
      options: _lineArt,
    );
    expect(converted.lineArtConverted, 1);
    expect(converted.unconvertedLineArtStrokes, 0);
    final direct = PdfDocument.open(ordinary.bytes);
    final out = PdfDocument.open(converted.bytes);
    final mask = _image(out, 'DartPdfLineArt0');
    expect(out.cos.decodeStreamData(mask), scan.expectedMask());
    expect(
        _maskMatrix(out),
        orderedEquals(_maskMatrix(direct).map(
          (value) => closeTo(value, 1e-7),
        )));
    final content = latin1.decode(out.page(0).contentBytes());
    final streamOps = ContentStreamParser.parse(
      Uint8List.fromList(latin1.encode(content)),
    );
    expect(streamOps.where((op) => op.operator == 'S'), hasLength(2),
        reason: 'only the translated residual curve and the later mark remain');
    final residual = RegExp(
      r'1 0 0 1 400.25 409.75 cm\s+0 0 m 4 9 8 0 12 7 c S',
    );
    expect(content, contains(residual));
    expect(content, endsWith(post));
    final annotation = out.cos.resolve(
      (out.page(0).dict['Annots'] as CosArray).items.single,
    ) as CosDictionary;
    expect(annotation['Subtype'], const CosName('Text'));
    expect(annotation['Contents'], isA<CosString>());
    expect(out.page(0).annotations, hasLength(1));
  });

  for (final (label, setup, between) in [
    ('rotation', '0 1 -1 0 300 0 cm\n', ''),
    ('scale', '2 0 0 2 0 0 cm\n', ''),
    ('clip', '0 0 120 120 re W n\n', ''),
    ('dash', '[3 1] 0 d\n', ''),
    ('transparency', '/Half gs\n', ''),
    ('paint boundaries', '', '0.5 0 0 RG\n'),
    ('excessively wide round caps', '1 J 1.4 w\n', ''),
  ]) {
    test('translated runs do not cross $label', () {
      final scan = _Scan.drawing();
      final content = '0 w\n$setup${_translatedRuns(scan, between: between)}';
      final doc = PdfDocument.open(_pdf(content));
      expect(convertPdfScannedLineArt(doc).drawingsConverted, 0);
      expect(latin1.decode(doc.page(0).contentBytes()), content);
    });
  }

  test('translated candidate leaves regular hatch patterns alone', () {
    final hatch = _Scan(
        260,
        320,
        List.generate(
            320, (y) => List.generate(260, (x) => y % 8 < 3 && x % 5 == 0)));
    final content = '0 w\n${_translatedRuns(hatch)}';
    final doc = PdfDocument.open(_pdf(content));
    expect(convertPdfScannedLineArt(doc).drawingsConverted, 0);
    expect(latin1.decode(doc.page(0).contentBytes()), content);
  });

  test('a drawing past the tile limits is written as abutting tiles', () {
    // Page 61 of a real Rasterex pack is a 6443 x 22546 px (145 MP) scan:
    // one image would exceed what readers will draw, so it must tile.
    final scan = _Scan.drawing();
    final document = PdfDocument.open(
        _pdf('q 0.12 0 0 0.12 0 0 cm\n0 w\n${scan.verticalRuns()}Q\n'));
    const maxEdge = 64, maxPixels = 64 * 40;
    final stats = convertPdfScannedLineArt(document,
        maxTilePixels: maxPixels, maxTileEdge: maxEdge);
    expect(stats.drawingsConverted, 1);

    final content = latin1.decode(document.page(0).contentBytes());
    final placements =
        RegExp(r'q ([-\d.]+) 0 0 ([-\d.]+) ([-\d.]+) ([-\d.]+) cm /(\w+) Do Q')
            .allMatches(content)
            .toList();
    expect(placements.length, greaterThan(4));
    expect(RegExp(r'\bS\b').hasMatch(content), isFalse);

    // Reassemble the tiles by their placement; the result is the mask a
    // single image would have carried.
    final bounds = scan.bounds;
    final rowBytes = (bounds.columns + 7) >> 3;
    final mask = Uint8List(rowBytes * bounds.rows)
      ..fillRange(0, rowBytes * bounds.rows, 0xFF);
    final left = _Scan.x0 + 1.5 * bounds.minColumn - 0.75;
    final top = _Scan.y0 + 1.5 * (bounds.minRow + bounds.rows);
    for (final m in placements) {
      final image = _image(document, m[5]!);
      final w = (image.dictionary['Width'] as CosInteger).value;
      final h = (image.dictionary['Height'] as CosInteger).value;
      expect(w, lessThanOrEqualTo(maxEdge));
      expect(w * h, lessThanOrEqualTo(maxPixels));
      expect(double.parse(m[1]!), closeTo(w * 1.5, 1e-3));
      expect(double.parse(m[2]!), closeTo(h * 1.5, 1e-3));
      final col = ((double.parse(m[3]!) - left) / 1.5).round();
      final row =
          ((top - double.parse(m[4]!) - double.parse(m[2]!)) / 1.5).round();
      expect(col % 8, 0, reason: 'columns split on byte boundaries');
      final samples = document.cos.decodeStreamData(image);
      final tileBytes = (w + 7) >> 3;
      expect(samples.every((b) => b == 0xFF), isFalse,
          reason: 'empty tiles are dropped');
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          if (samples[y * tileBytes + (x >> 3)] & (0x80 >> (x & 7)) == 0) {
            final c = col + x;
            mask[(row + y) * rowBytes + (c >> 3)] &= ~(0x80 >> (c & 7));
          }
        }
      }
    }
    expect(mask, scan.expectedMask());
  });

  test('lossless defaults leave scans as vectors but say so', () {
    final input = _pdf('0 w\n${_Scan.drawing().verticalRuns()}');
    final result = PdfCompressor.optimize(PdfDocument.open(input));
    expect(result.lineArtConverted, 0);
    expect(result.unconvertedLineArtStrokes, greaterThan(2000));
    expect(result.warnings, isEmpty);
    expect(latin1.decode(PdfDocument.open(result.bytes).page(0).contentBytes()),
        isNot(contains('Do')));
    for (final preset in PdfCompressionPreset.values) {
      expect(preset.options.convertScannedLineArt,
          preset != PdfCompressionPreset.lossless);
    }
  });

  test('countScannedLineArtStrokes surveys without changing the document', () {
    final input = _pdf('0 w\n${_Scan.drawing().verticalRuns()}');
    final document = PdfDocument.open(input);
    final survey = PdfCompressor.countScannedLineArtStrokes(document);
    expect(survey, greaterThan(2000));
    expect(
        survey,
        PdfCompressor.optimize(PdfDocument.open(input))
            .unconvertedLineArtStrokes);
    expect(
        latin1.decode(document.page(0).contentBytes()), isNot(contains('Do')),
        reason: 'a survey leaves the strokes where they are');

    final plain = PdfDocument.open(_pdf('0 0 m 10 10 l S\n'));
    expect(PdfCompressor.countScannedLineArtStrokes(plain), 0);
  });

  test('regular vector hatching is not mistaken for a scan', () {
    final hatch = StringBuffer('0 w\n');
    for (var i = 0; i < 1500; i++) {
      final x = 6 * i + 0.5;
      hatch.write('$x 10 m $x 400 l S\n');
    }
    final result = PdfCompressor.optimize(PdfDocument.open(_pdf('$hatch')),
        options: _lineArt);
    expect(result.lineArtConverted, 0);
    expect(result.unconvertedLineArtStrokes, 0);
  });

  test('dense CAD linework is not mistaken for a scan', () {
    final input = buildSyntheticCadStrip(ops: 60000, streams: 2);
    final result =
        PdfCompressor.optimize(PdfDocument.open(input), options: _lineArt);
    expect(result.lineArtConverted, 0);
  });

  for (final (label, prefix) in [
    ('transparent', '/Half gs\n0 w\n'),
    ('dashed', '[3 1] 0 d\n0 w\n'),
    ('wider than a pixel', '4 w\n'),
    ('pattern-coloured', '/Pattern CS /P0 SCN\n0 w\n'),
  ]) {
    test('$label strokes are left alone', () {
      final input = _pdf('$prefix${_Scan.drawing().verticalRuns()}');
      final result =
          PdfCompressor.optimize(PdfDocument.open(input), options: _lineArt);
      expect(result.lineArtConverted, 0);
    });
  }

  test('a state change splits runs; too few strokes per block are kept', () {
    final runs = _Scan.drawing().verticalRuns().trim().split('\nS\n');
    expect(runs.length, greaterThan(2000));
    // The drawing qualifies whole, but a colour change every 900 runs means
    // no block reaches the minimum.
    final content = StringBuffer('0 w\n');
    for (var i = 0; i < runs.length; i++) {
      if (i % 900 == 0) content.write('0 G\n');
      content.write('${runs[i]}\nS\n');
    }
    final result = PdfCompressor.optimize(PdfDocument.open(_pdf('$content')),
        options: _lineArt);
    expect(result.lineArtConverted, 0);
  });
}

List<double> _maskMatrix(PdfDocument doc) {
  final content = latin1.decode(doc.page(0).contentBytes());
  final matrix = RegExp(
    r'([-\d.]+) 0 0 ([-\d.]+) ([-\d.]+) ([-\d.]+) cm\n/DartPdfLineArt0 Do',
  ).firstMatch(content)!;
  return [for (var i = 1; i <= 4; i++) double.parse(matrix[i]!)];
}

/// Re-express the same synthetic ink with a cumulative translation per path,
/// reset at a small balanced batch boundary.
String _translatedRuns(_Scan scan,
    {bool residual = false, String between = ''}) {
  final strokes = RegExp(r'([-\d.]+) ([-\d.]+) m [-\d.]+ ([-\d.]+) l\s+S')
      .allMatches(scan.verticalRuns())
      .toList();
  final out = StringBuffer();
  if (residual) {
    out.write('q 1 0 0 1 400.25 409.75 cm\n0 0 m 4 9 8 0 12 7 c S Q\n');
  }
  for (var i = 0; i < strokes.length; i += 79) {
    if (i != 0) out.write(between);
    out.write('q\n');
    double x = 0, y = 0;
    final end = i + 79 < strokes.length ? i + 79 : strokes.length;
    for (var j = i; j < end; j++) {
      final m = strokes[j];
      final cx = double.parse(m[1]!);
      final cy = double.parse(m[2]!);
      final length = double.parse(m[3]!) - cy;
      out.write('1 0 0 1 ${(cx - x).toStringAsFixed(8)} '
          '${(cy - y).toStringAsFixed(8)} cm\n'
          '0 0 m 0 ${length.toStringAsFixed(8)} l S\n');
      x = cx;
      y = cy;
    }
    out.write('Q\n');
  }
  return '$out';
}

CosStream _image(PdfDocument document, String name) {
  final xobjects = document.cos.resolve(document.page(0).resources['XObject'])
      as CosDictionary;
  return document.cos.resolve(xobjects[name]) as CosStream;
}

Uint8List _pdf(String content, {bool annotation = false}) {
  final builder = CosDocumentBuilder();
  final stream = builder.add(CosStream(
      CosDictionary({'Length': CosInteger(content.length)}),
      Uint8List.fromList(latin1.encode(content))));
  final pagesDict = CosDictionary({'Type': const CosName('Pages')});
  final pages = builder.add(pagesDict);
  final page = builder.add(CosDictionary({
    'Type': const CosName('Page'),
    'Parent': pages,
    'MediaBox': CosArray([
      const CosInteger(0),
      const CosInteger(0),
      const CosInteger(842),
      const CosInteger(1191),
    ]),
    'Contents': stream,
    if (annotation)
      'Annots': CosArray([
        builder.add(CosDictionary({
          'Type': const CosName('Annot'),
          'Subtype': const CosName('Text'),
          'Rect': CosArray([2, 6, 20, 24].map(CosInteger.new).toList()),
          'Contents': CosString(Uint8List.fromList(latin1.encode('Test note'))),
        })),
      ]),
    'Resources': CosDictionary({
      'ExtGState': CosDictionary({
        'Half': CosDictionary({'CA': const CosReal(0.5)}),
      }),
    }),
  }));
  pagesDict['Kids'] = CosArray([page]);
  pagesDict['Count'] = const CosInteger(1);
  final root = builder
      .add(CosDictionary({'Type': const CosName('Catalog'), 'Pages': pages}));
  return builder.build(root: root);
}

/// A 1-bit drawing on a 1.5-unit pixel grid, written the way scan
/// vectorizers write it: one hairline stroke per run of set pixels, with
/// coordinates printed to six significant digits.
class _Scan {
  _Scan(this.width, this.height, this.pixels);

  factory _Scan.drawing() {
    const width = 220, height = 160;
    final pixels = List.generate(height, (_) => List.filled(width, false));
    void set(int x, int y) {
      if (x >= 0 && x < width && y >= 0 && y < height) pixels[y][x] = true;
    }

    // Table rules three pixels thick, a box border and a ring.
    for (var y = 6; y < height - 6; y += 11) {
      for (var x = 4; x < width - 4; x++) {
        for (var t = 0; t < 3; t++) {
          set(x, y + t);
        }
      }
    }
    for (var x = 4; x < width - 4; x += 23) {
      for (var y = 6; y < height - 6; y++) {
        for (var t = 0; t < 2; t++) {
          set(x + t, y);
        }
      }
    }
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final d = (x - 150) * (x - 150) + (y - 80) * (y - 80);
        if (d >= 30 * 30 && d < 34 * 34) set(x, y);
      }
    }
    return _Scan(width, height, pixels);
  }

  static const x0 = 0.496094;
  static const y0 = 3.73047;

  final int width;
  final int height;

  /// [row][column], row 0 at the bottom.
  final List<List<bool>> pixels;

  _Scan transposed() => _Scan(height, width, [
        for (var x = 0; x < width; x++)
          [for (var y = 0; y < height; y++) pixels[y][x]],
      ]);

  static String _g(double v) {
    final text = v.toStringAsPrecision(6);
    return text.contains('.')
        ? text.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '')
        : text;
  }

  String verticalRuns() {
    final out = StringBuffer();
    for (var x = 0; x < width; x++) {
      var y = 0;
      while (y < height) {
        if (!pixels[y][x]) {
          y++;
          continue;
        }
        final start = y;
        while (y < height && pixels[y][x]) {
          y++;
        }
        final cx = _g(x0 + 1.5 * x);
        out.write('$cx ${_g(y0 + 1.5 * start)} m '
            '$cx ${_g(y0 + 1.5 * y)} l\nS\n');
      }
    }
    return '$out';
  }

  /// The same drawing transposed, written as horizontal runs.
  String horizontalRuns({
    double pitch = 1.5,
    double edgeOrigin = y0,
    bool offGrid = false,
    bool roundAcrossDecimalBoundary = false,
  }) {
    final out = StringBuffer();
    for (var x = 0; x < width; x++) {
      var y = 0;
      while (y < height) {
        if (!pixels[y][x]) {
          y++;
          continue;
        }
        final start = y;
        while (y < height && pixels[y][x]) {
          y++;
        }
        final cy = _g(x0 + pitch * x);
        String edge(int i) {
          final v = edgeOrigin + pitch * i;
          if (offGrid && x % 7 == 0) return (v + 0.052).toStringAsFixed(6);
          if (roundAcrossDecimalBoundary &&
              v >= 10000 &&
              ((v * 10) % 1 - 0.52).abs() < 1e-4) {
            // Sub-pixel drift before exporting 6 significant digits can
            // push a few endpoints to the other side of a decimal tie.
            return _g(v - 0.003);
          }
          return _g(v);
        }

        out.write('${edge(start)} $cy m ${edge(y)} $cy l S\n');
      }
    }
    return '$out';
  }

  ({int minColumn, int minRow, int columns, int rows}) get bounds {
    var minX = width, maxX = -1, minY = height, maxY = -1;
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        if (!pixels[y][x]) continue;
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
    }
    return (
      minColumn: minX,
      minRow: minY,
      columns: maxX - minX + 1,
      rows: maxY - minY + 1,
    );
  }

  /// Stencil samples: rows top first, 0 = paint, rows padded to a byte.
  Uint8List expectedMask() {
    final b = bounds;
    final rowBytes = (b.columns + 7) >> 3;
    final out = Uint8List(rowBytes * b.rows)
      ..fillRange(0, rowBytes * b.rows, 0xFF);
    for (var row = 0; row < b.rows; row++) {
      final y = b.minRow + b.rows - 1 - row;
      for (var col = 0; col < b.columns; col++) {
        if (pixels[y][b.minColumn + col]) {
          out[row * rowBytes + (col >> 3)] &= ~(0x80 >> (col & 7));
        }
      }
    }
    return out;
  }
}
