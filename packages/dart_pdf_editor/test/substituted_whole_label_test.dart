// Exact placement (#649) draws each word of a substituted run at the PDF's own
// offset. A drawing's labels are nearly all unique, so each costs its own
// paragraphs to shape and - what a replay pays again every time - its own draw
// calls. A label the substitute agrees with is therefore shaped and drawn as
// one paragraph, spaces included. That is only allowed where it lands every
// word where the word-by-word layout would: a face that kerns across the label,
// word spacing, or a TJ gap all keep the words separate. These tests register
// real faces, which is process-wide, so they live in a file of their own.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_graphics/pdf_graphics.dart';

const _fonts = '../dart_pdf_editor_assets/assets/fonts';

Future<void> _register(String family, String file) async {
  final bytes = File('$_fonts/$file').readAsBytesSync();
  await (FontLoader(family)..addFont(Future.value(ByteData.sublistView(bytes))))
      .load();
}

/// Counts the paragraphs a device draws; everything else is ignored.
class _CountingCanvas implements ui.Canvas {
  int paragraphs = 0;

  @override
  void drawParagraph(ui.Paragraph paragraph, ui.Offset offset) => paragraphs++;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      invocation.memberName == #getSaveCount ? 1 : null;
}

/// Draws [runs] from cold and returns the paragraphs shaped and drawn.
({int shaped, int drawn}) _cost(Iterable<PdfTextRun> runs) {
  CanvasPdfDevice.clearTextLayoutCache();
  CanvasPdfDevice.debugResetTextShape();
  final canvas = _CountingCanvas();
  final device = CanvasPdfDevice(canvas);
  runs.forEach(device.drawText);
  return (
    shaped: CanvasPdfDevice.debugTextPainterBuilds,
    drawn: canvas.paragraphs
  );
}

PdfTextRun _placed(String text, String fontName, double Function(int) em,
    {double x = 20, double spaceGap = 0}) {
  final offsets = <double>[0];
  for (final cu in text.codeUnits) {
    offsets.add(offsets.last + em(cu) + (cu == 0x20 ? spaceGap : 0));
  }
  return PdfTextRun(
    text: text,
    charOffsets: offsets,
    transform: PdfMatrix(24, 0, 0, 24, x, 60),
    color: const PdfColor(0, 0, 0),
    width: offsets.last,
    fontName: fontName,
    fontSize: 24,
  );
}

/// The natural advance of each character in [family], in em - what a face
/// that agrees with the PDF would put there, so no piece is cut short.
double Function(int) _advancesOf(String family) {
  final cache = <int, double>{};
  return (cu) => cache.putIfAbsent(cu, () {
        final painter = TextPainter(
          text: TextSpan(
              text: String.fromCharCode(cu),
              style: TextStyle(fontFamily: family, fontSize: 100)),
          textDirection: TextDirection.ltr,
        )..layout();
        final width = painter.width / 100;
        painter.dispose();
        return width;
      });
}

double _shapedWidth(String family, String text) {
  final painter = TextPainter(
    text: TextSpan(
        text: text, style: TextStyle(fontFamily: family, fontSize: 100)),
    textDirection: TextDirection.ltr,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

Future<Uint8List> _raster(PdfTextRun run) async {
  CanvasPdfDevice.clearTextLayoutCache();
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder)
    ..drawColor(const Color(0xFFFFFFFF), BlendMode.src);
  CanvasPdfDevice(canvas).drawText(run);
  final image = await recorder.endRecording().toImage(640, 90);
  try {
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    return Uint8List.fromList(data!.buffer.asUint8List());
  } finally {
    image.dispose();
  }
}

/// Unique two-word labels, as a coordinate or dimension schedule has them.
final _labels = [
  for (var i = 0; i < 40; i++) 'N${1234 + i}.${567 - i} E${7654 + 3 * i}.1',
];

void main() {
  setUpAll(() async {
    // As the app registers them: under the package-qualified family the
    // renderer asks for first.
    await _register(PdfBundledSubstitute.heros.packageFamily,
        PdfBundledSubstitute.heros.assetFile());
    await _register(PdfBundledSubstitute.adventor.packageFamily,
        PdfBundledSubstitute.adventor.assetFile());
    // A face that kerns, answering for Times where the bundled Termes would -
    // what a host that leaves the assets out gets from its own fonts. It has
    // to take Termes' own name: the test engine answers any family it doesn't
    // know with its kern-free test font, so a fallback name is never reached.
    await _register(PdfBundledSubstitute.termes.packageFamily,
        PdfBundledSubstitute.adventor.assetFile());
  });

  tearDown(() {
    CanvasPdfDevice.debugWholeLabels = true;
    CanvasPdfDevice.clearTextLayoutCache();
  });

  final heros = PdfBundledSubstitute.heros.packageFamily;

  testWidgets('a label the substitute agrees with is one paragraph',
      (tester) async {
    await tester.runAsync(() async {
      final em = _advancesOf(heros);
      final runs = [for (final l in _labels) _placed(l, 'Helvetica', em)];
      final whole = _cost(runs);
      expect(whole.drawn, _labels.length);
      // One each, plus the alphabet and the measured space.
      expect(whole.shaped, lessThan(_labels.length + 20));

      CanvasPdfDevice.debugWholeLabels = false;
      expect(_cost(runs).drawn, 2 * _labels.length,
          reason: 'the premise: word by word is two draws a label');
    });
  });

  testWidgets('a whole label is pixel-identical to its words placed apart',
      (tester) async {
    await tester.runAsync(() async {
      final em = _advancesOf(heros);
      for (final label in [
        _labels.first,
        '12/48 - 3.5% (7) #10',
        'A3 B7',
        ' D-5591 4010mm ',
        '3 x 450 = 1350',
      ]) {
        final run = _placed(label, 'Helvetica', em);
        expect(_cost([run]).drawn, 1, reason: label);
        final whole = await _raster(run);
        CanvasPdfDevice.debugWholeLabels = false;
        final words = await _raster(run);
        CanvasPdfDevice.debugWholeLabels = true;
        expect(whole, equals(words), reason: label);
      }
    });
  });

  testWidgets('a label whose spaces are not the face\'s own keeps its words',
      (tester) async {
    await tester.runAsync(() async {
      // What Tw or a TJ adjustment leaves in the offsets: 0.05 em more at each
      // space, which one paragraph would close up.
      final em = _advancesOf(heros);
      final run = _placed(_labels.first, 'Helvetica', em, spaceGap: 0.05);
      expect(_cost([run]).drawn, 2);
    });
  });

  testWidgets('a label that kerns keeps its words', (tester) async {
    await tester.runAsync(() async {
      // Adventor (Century Gothic / Avant Garde) kerns '7.', and so does the
      // face standing in for Times here. The shaped label comes out narrower
      // than the PDF's offsets, so its second word would be drawn early.
      for (final (font, family) in [
        ('CenturyGothic', PdfBundledSubstitute.adventor.packageFamily),
        ('Times-Roman', PdfBundledSubstitute.termes.packageFamily),
      ]) {
        expect(_shapedWidth(family, '7.'),
            lessThan(_shapedWidth(family, '7') + _shapedWidth(family, '.')));
        final run = _placed('N1237.5 E7654.1', font, _advancesOf(family));
        expect(_cost([run]).drawn, greaterThanOrEqualTo(2), reason: font);
      }
    });
  });

  testWidgets('prose stays with the word cache', (tester) async {
    await tester.runAsync(() async {
      final em = _advancesOf(heros);
      final cost = _cost([
        _placed('see detail 4', 'Helvetica', em),
        _placed('see detail 5', 'Helvetica', em),
      ]);
      expect(cost.drawn, 6, reason: 'three words a line');
    });
  });
}
