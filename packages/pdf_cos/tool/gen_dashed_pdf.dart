// Generates a deterministic synthetic dashed-linework PDF: centre lines,
// hidden lines, boundaries and dotted runs, straight and with corners - the
// line types of a CAD plan, which plain linework corpora leave out. Cutting a
// stroke into dashes happens on every canvas replay, so this is a paint and
// zoom workload, not a parsing one.
//
//   fvm dart run packages/pdf_cos/tool/gen_dashed_pdf.dart <out.pdf> \
//       [pages] [linesPerPage] [seed]
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdf_cos/pdf_cos.dart';

void main(List<String> args) {
  final outPath = args.isNotEmpty ? args[0] : 'perf_dashed.pdf';
  final pageCount = args.length > 1 ? int.parse(args[1]) : 4;
  final linesPerPage = args.length > 2 ? int.parse(args[2]) : 2500;
  final seed = args.length > 3 ? int.parse(args[3]) : 20261222;

  // A1 landscape in points.
  const pageW = 2384, pageH = 1684;

  // Minimal standard LCG (31-bit): byte-stable everywhere.
  var state = seed % 2147483647;
  double unit() => (state = state * 48271 % 2147483647) / 2147483647;
  double range(double lo, double hi) => lo + unit() * (hi - lo);
  String n(double v) => v.toStringAsFixed(1);

  // Hidden, centre, phantom, dotted (round cap), boundary.
  const lineTypes = [
    '0.25 w 0 J [6 3] 0 d',
    '0.35 w 0 J [18 3 3 3] 0 d',
    '0.5 w 0 J [18 3 3 3 3 3] 4 d',
    '1.2 w 1 J [0 4] 0 d',
    '1.4 w 0 J [24 6] 0 d',
  ];

  final builder = CosDocumentBuilder();
  final zlib = ZLibCodec(level: 9);
  const treeRef = CosReference(2, 0);
  builder.add(CosDictionary({
    'Type': const CosName('Catalog'),
    'Pages': treeRef,
  })); // obj 1
  builder.add(CosDictionary({
    'Type': const CosName('Pages'),
    'Kids': CosArray([
      for (var i = 0; i < pageCount; i++) CosReference(4 + i * 2, 0),
    ]),
    'Count': CosInteger(pageCount),
  })); // obj 2

  for (var p = 0; p < pageCount; p++) {
    final content = StringBuffer('0 0 0 RG\n');
    for (var i = 0; i < linesPerPage; i++) {
      // Lines come in runs of one layer, as a CAD export writes them.
      if (i % 25 == 0) {
        content.writeln(lineTypes[(i ~/ 25) % lineTypes.length]);
      }
      var x = range(20, pageW - 20), y = range(20, pageH - 20);
      content.write('${n(x)} ${n(y)} m');
      final corners = i % 5 == 0 ? 6 : 1;
      for (var c = 0; c < corners; c++) {
        final length = corners > 1 ? range(20, 120) : range(40, 600);
        final sign = unit() < 0.5 ? -1 : 1;
        switch ((unit() * 5).floor()) {
          case 0 || 1:
            x += sign * length;
          case 2 || 3:
            y += sign * length;
          default:
            x += length;
            y += sign * length / 2;
        }
        x = math.min(pageW - 10, math.max(10, x));
        y = math.min(pageH - 10, math.max(10, y));
        content.write(' ${n(x)} ${n(y)} l');
      }
      content.writeln(' S');
    }
    final deflated =
        Uint8List.fromList(zlib.encode(content.toString().codeUnits));
    final contentRef = builder.add(CosStream(
      CosDictionary({
        'Filter': const CosName('FlateDecode'),
        'Length': CosInteger(deflated.length),
      }),
      deflated,
    ));
    builder.add(CosDictionary({
      'Type': const CosName('Page'),
      'Parent': treeRef,
      'MediaBox': CosArray(const [
        CosInteger(0),
        CosInteger(0),
        CosInteger(pageW),
        CosInteger(pageH),
      ]),
      'Resources': CosDictionary({}),
      'Contents': contentRef,
    }));
  }

  final bytes = builder.build(root: const CosReference(1, 0));
  File(outPath)
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(bytes);
  stderr.writeln('wrote $outPath: $pageCount pages, ${bytes.length} bytes');
}
