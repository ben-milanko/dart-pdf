import 'dart:io';
import 'dart:ui' as ui;

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_cos/pdf_cos.dart';
import 'package:pdf_graphics/pdf_graphics.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';

const _family = 'packages/dart_pdf_editor_assets/DejaVu Sans';

// A 16pt box at 4x, with the 14pt mark on a baseline 3pt above the bottom.
Future<Set<int>> _ink(String text, double width) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder)..scale(4);
  CanvasPdfDevice(canvas).drawText(PdfTextRun(
    text: text,
    fontName: 'ZapfDingbats',
    fontSize: 14,
    color: const PdfColor(0, 0, 0),
    transform: const PdfMatrix(14, 0, 0, -14, 2, 13),
    width: width,
    charOffsets: [0, width],
  ));
  final picture = recorder.endRecording();
  final image = await picture.toImage(64, 64);
  picture.dispose();
  final pixels = await image.toByteData();
  image.dispose();
  return {
    for (var i = 0; i < 4096; i++)
      if (pixels!.getUint8(i * 4 + 3) > 127) i
  };
}

void main() {
  test('symbol fallback includes the registered package family', () {
    expect(CanvasPdfDevice.debugSymbolFontFallbacks, contains(_family));
  });
  test('worker prefers native symbols and can use its bundled face', () {
    expect(pdfCanvas2dSubstituteFamily('ZapfDingbats'),
        startsWith('"Zapf Dingbats", "DejaVu Sans"'));
    expect(pdfCanvas2dSubstituteFamily('Symbol'),
        startsWith('Symbol, "DejaVu Sans"'));
  });
  setUpAll(_loadFont);
  for (final mark in ['4', '8', 'l', 'n', 'u', 'H']) {
    testWidgets(
        'Zapf "$mark" paints a centred form mark instead of a missing glyph',
        (tester) async {
      await tester.runAsync(() async {
        final font = PdfFontInfo.load(
            CosDocument.open(buildClassicPdf()),
            CosDictionary({
              'Subtype': const CosName('Type1'),
              'BaseFont': const CosName('ZapfDingbats'),
            }));
        final code = mark.codeUnitAt(0);
        final width = font.widthOf(code);
        final ink = await _ink(font.charFor(code), width);
        final missing = await _ink('\u0378', width);
        expect(ink.difference(missing).length + missing.difference(ink).length,
            greaterThan(100));
        final xs = ink.map((i) => i % 64).toList()..sort();
        final ys = ink.map((i) => i ~/ 64).toList()..sort();
        for (final axis in [xs, ys]) {
          expect(axis.last - axis.first, inInclusiveRange(24, 54));
          expect((axis.first + axis.last) / 2, closeTo(31.5, 6));
        }
      });
    });
  }
}

Future<void> _loadFont() async {
  final bytes = File('../dart_pdf_editor_assets/assets/fonts/DejaVuSans.ttf')
      .readAsBytesSync();
  await (FontLoader(_family)
        ..addFont(Future.value(ByteData.sublistView(bytes))))
      .load();
}
