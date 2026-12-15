// Writes the deterministic synthetic raster-to-vector scan (one hairline
// `m l S` per pixel run, ~320k of them on one A3 page) to a file. The drawing
// lives in `buildSyntheticLineArtScan` (package:pdf_test_fixtures).
//
//   fvm dart run packages/pdf_test_fixtures/tool/gen_line_art_scan_pdf.dart \
//       <out.pdf> [lines] [seed]
//
// FlateDecode-compressed, no timestamps - reproducible byte-for-byte.
import 'dart:io';

import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';

void main(List<String> args) {
  final outPath = args.isNotEmpty ? args[0] : 'line-art-scan-1p.pdf';
  final lines = args.length > 1 ? int.parse(args[1]) : 800;
  final seed = args.length > 2 ? int.parse(args[2]) : 20261204;

  final bytes = buildSyntheticLineArtScan(lines: lines, seed: seed);
  File(outPath)
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(bytes);
  stderr.writeln('wrote $outPath: 1 A3 page, $lines slanted lines, '
      '${(bytes.length / (1 << 20)).toStringAsFixed(2)} MB, seed $seed');
}
