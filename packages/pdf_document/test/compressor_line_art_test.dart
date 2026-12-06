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

CosStream _image(PdfDocument document, String name) {
  final xobjects = document.cos.resolve(document.page(0).resources['XObject'])
      as CosDictionary;
  return document.cos.resolve(xobjects[name]) as CosStream;
}

Uint8List _pdf(String content) {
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
  String horizontalRuns() {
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
        final cy = _g(x0 + 1.5 * x);
        out.write('${_g(y0 + 1.5 * start)} $cy m '
            '${_g(y0 + 1.5 * y)} $cy l S\n');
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
