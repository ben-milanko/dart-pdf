import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdf_document/pdf_document.dart';
import 'package:pdf_graphics/pdf_graphics.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';
import 'package:test/test.dart';

/// Builds a one-page PDF whose single content stream is [content], on a
/// [width]x[height] MediaBox with a Helvetica /F1 font resource.
Uint8List buildContentPdf(String content,
    {double width = 612,
    double height = 792,
    int rotate = 0,
    String fontName = "Helvetica"}) {
  final rotateEntry = rotate == 0 ? '' : ' /Rotate $rotate';
  final objects = <String>[
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 $width $height]$rotateEntry '
        '/Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>',
    '<< /Length ${content.length} >>\nstream\n$content\nendstream',
    '<< /Type /Font /Subtype /Type1 /BaseFont /$fontName >>',
  ];
  final buffer = StringBuffer('%PDF-1.4\n');
  final offsets = <int>[];
  for (var i = 0; i < objects.length; i++) {
    offsets.add(buffer.length);
    buffer.write('${i + 1} 0 obj\n${objects[i]}\nendobj\n');
  }
  final xrefOffset = buffer.length;
  buffer
    ..write('xref\n0 ${objects.length + 1}\n')
    ..write('0000000000 65535 f \n');
  for (final offset in offsets) {
    buffer.write('${offset.toString().padLeft(10, '0')} 00000 n \n');
  }
  buffer
    ..write('trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\n')
    ..write('startxref\n$xrefOffset\n%%EOF\n');
  return Uint8List.fromList(buffer.toString().codeUnits);
}

/// Like [buildContentPdf] but adds a /GS0 ExtGState resource carrying [blend]
/// (default Multiply), so [content] can select it with `/GS0 gs`. Used to
/// exercise the print device's blend-mode alpha approximation.
Uint8List buildBlendPdf(String content,
    {String blend = 'Multiply',
    String extra = '',
    double width = 100,
    double height = 100}) {
  final objects = <String>[
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 $width $height] '
        '/Contents 4 0 R /Resources << /ExtGState << /GS0 << /Type /ExtGState '
        '/BM /$blend >> $extra >> >> >>',
    '<< /Length ${content.length} >>\nstream\n$content\nendstream',
  ];
  final buffer = StringBuffer('%PDF-1.4\n');
  final offsets = <int>[];
  for (var i = 0; i < objects.length; i++) {
    offsets.add(buffer.length);
    buffer.write('${i + 1} 0 obj\n${objects[i]}\nendobj\n');
  }
  final xrefOffset = buffer.length;
  buffer
    ..write('xref\n0 ${objects.length + 1}\n')
    ..write('0000000000 65535 f \n');
  for (final offset in offsets) {
    buffer.write('${offset.toString().padLeft(10, '0')} 00000 n \n');
  }
  buffer
    ..write('trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\n')
    ..write('startxref\n$xrefOffset\n%%EOF\n');
  return Uint8List.fromList(buffer.toString().codeUnits);
}

/// A one-page PDF whose content draws a form XObject (which sets Multiply and
/// fills), then draws [after] in page content once the form returns. Lets a
/// test assert the form's blend does not leak past its implicit q/Q.
Uint8List buildFormBlendPdf(String after) {
  const form = '/GS0 gs 1 1 0 rg 0 0 20 20 re f';
  final content = '/Fm0 Do $after';
  final objects = <String>[
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 100 100] /Contents 4 0 R '
        '/Resources << /XObject << /Fm0 5 0 R >> >> >>',
    '<< /Length ${content.length} >>\nstream\n$content\nendstream',
    '<< /Type /XObject /Subtype /Form /BBox [0 0 100 100] /Resources << '
        '/ExtGState << /GS0 << /BM /Multiply >> >> >> /Length ${form.length} >>'
        '\nstream\n$form\nendstream',
  ];
  final buffer = StringBuffer('%PDF-1.4\n');
  final offsets = <int>[];
  for (var i = 0; i < objects.length; i++) {
    offsets.add(buffer.length);
    buffer.write('${i + 1} 0 obj\n${objects[i]}\nendobj\n');
  }
  final xrefOffset = buffer.length;
  buffer
    ..write('xref\n0 ${objects.length + 1}\n')
    ..write('0000000000 65535 f \n');
  for (final offset in offsets) {
    buffer.write('${offset.toString().padLeft(10, '0')} 00000 n \n');
  }
  buffer
    ..write('trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\n')
    ..write('startxref\n$xrefOffset\n%%EOF\n');
  return Uint8List.fromList(buffer.toString().codeUnits);
}

Future<VectorPrintPage> encodeAndDecode(Uint8List pdf, {int? rotation}) async {
  final doc = PdfDocument.open(pdf);
  final bytes = await encodeVectorPrintPage(doc.page(0), rotation: rotation);
  return decodeVectorPrint(bytes);
}

void main() {
  group('header', () {
    test('carries the device page size in points', () async {
      final page =
          await encodeAndDecode(buildContentPdf('', width: 400, height: 300));
      expect(page.widthPt, closeTo(400, 0.01));
      expect(page.heightPt, closeTo(300, 0.01));
    });

    test('rejects a stream with the wrong magic', () {
      expect(() => decodeVectorPrint(Uint8List.fromList([1, 2, 3, 4, 5])),
          throwsFormatException);
    });

    test('rejects a truncated stream with FormatException, not RangeError',
        () async {
      // A valid page, cut off partway through its first op.
      final full = await encodeVectorPrintPage(PdfDocument.open(
              buildContentPdf('0 0 10 10 re f', width: 50, height: 50))
          .page(0));
      final truncated = Uint8List.sublistView(full, 0, 14); // header + a byte
      expect(() => decodeVectorPrint(truncated), throwsFormatException);
    });

    test('rejects an unknown op tag', () async {
      // A valid header ('V','P','R',1 + two f32 sizes) followed by a bogus op.
      final valid = await encodeVectorPrintPage(
          PdfDocument.open(buildContentPdf('', width: 10, height: 10)).page(0));
      final header = Uint8List.sublistView(valid, 0, 12); // magic + w + h
      final bad = Uint8List.fromList([...header, 0x7f]); // 0x7f is no op
      expect(() => decodeVectorPrint(bad), throwsFormatException);
    });

    test('a /Rotate 90 page swaps width and height', () async {
      final page = await encodeAndDecode(
          buildContentPdf('', width: 400, height: 300, rotate: 90));
      expect(page.widthPt, closeTo(300, 0.01));
      expect(page.heightPt, closeTo(400, 0.01));
    });

    test('a /Rotate 90 page rotates content into the device box', () async {
      // A dot near the page-space origin (bottom-left). Under a clockwise 90°
      // display rotation of a 400x300 page (device box 300x400), the
      // bottom-left corner maps to the top-left of the rotated view.
      final page = await encodeAndDecode(
          buildContentPdf('0 0 4 4 re f', width: 400, height: 300, rotate: 90));
      final fill = page.ops.whereType<VpFillPath>().single;
      final pts = <(double, double)>[];
      for (final s in fill.path.segments) {
        if (s is VpMove) pts.add((s.x, s.y));
        if (s is VpLine) pts.add((s.x, s.y));
      }
      // Every emitted point must land inside the 300x400 device box.
      for (final (x, y) in pts) {
        expect(x, inInclusiveRange(-0.5, 300.5));
        expect(y, inInclusiveRange(-0.5, 400.5));
      }
      // The page-space origin corner sits at the top-left after a CW rotation.
      final minX = pts.map((p) => p.$1).reduce((a, b) => a < b ? a : b);
      final minY = pts.map((p) => p.$2).reduce((a, b) => a < b ? a : b);
      expect(minX, closeTo(0, 1.0));
      expect(minY, closeTo(0, 1.0));
    });
  });

  group('paths', () {
    test('a filled rectangle becomes a fill op in device points (y-down)',
        () async {
      // Red rectangle from (100,200) to (150,260) in page space.
      final page =
          await encodeAndDecode(buildContentPdf('1 0 0 rg 100 200 50 60 re f'));
      final fills = page.ops.whereType<VpFillPath>().toList();
      expect(fills, hasLength(1));
      final fill = fills.single;
      expect(fill.color, const VpColor(255, 0, 0, 255));
      expect(fill.evenOdd, isFalse);

      // Collect the extreme corner points and check the y-flip (612x792 page):
      // page-space y 200/260 -> device 592/532.
      final xs = <double>[];
      final ys = <double>[];
      for (final seg in fill.path.segments) {
        switch (seg) {
          case VpMove(:final x, :final y):
          case VpLine(:final x, :final y):
            xs.add(x);
            ys.add(y);
          default:
            break;
        }
      }
      expect(xs.reduce((a, b) => a < b ? a : b), closeTo(100, 0.5));
      expect(xs.reduce((a, b) => a > b ? a : b), closeTo(150, 0.5));
      expect(ys.reduce((a, b) => a < b ? a : b), closeTo(792 - 260, 0.5));
      expect(ys.reduce((a, b) => a > b ? a : b), closeTo(792 - 200, 0.5));
    });

    test('a stroked line becomes a stroke op with its width', () async {
      final page = await encodeAndDecode(
          buildContentPdf('0 0 1 RG 3 w 100 100 m 300 400 l S'));
      final strokes = page.ops.whereType<VpStrokePath>().toList();
      expect(strokes, hasLength(1));
      expect(strokes.single.color, const VpColor(0, 0, 255, 255));
      expect(strokes.single.width, closeTo(3, 0.01));
      expect(strokes.single.path.segments.whereType<VpMove>(), hasLength(1));
      expect(strokes.single.path.segments.whereType<VpLine>(), hasLength(1));
    });

    test('a clip becomes a clip op', () async {
      final page = await encodeAndDecode(
          buildContentPdf('0 0 100 100 re W n 0 0 50 50 re f'));
      expect(page.ops.whereType<VpClipPath>(), hasLength(1));
    });

    test('q/Q bracket the content as save/restore ops', () async {
      final page = await encodeAndDecode(
          buildContentPdf('q 0 0 10 10 re f Q', width: 100, height: 100));
      expect(page.ops.whereType<VpSave>(), isNotEmpty);
      expect(page.ops.whereType<VpRestore>(), isNotEmpty);
    });

    test('a dashed stroke is pre-cut into solid dash segments', () async {
      // 80pt line, [4 2] with phase 1: the first dash is 3pt (10..13), then
      // dashes start every 6pt (15, 21, ...). The consumer sees no pattern.
      final page = await encodeAndDecode(buildContentPdf(
          '[4 2] 1 d 2 w 10 10 m 90 10 l S',
          width: 100,
          height: 100));
      final stroke = page.ops.whereType<VpStrokePath>().single;
      expect(stroke.dashes, isEmpty);
      expect(stroke.width, closeTo(2, 0.01));
      final dashes = _subpaths(stroke.path);
      expect(dashes, hasLength(14));
      expect(dashes.first.first.x, closeTo(10, 1e-3));
      expect(dashes.first.last.x, closeTo(13, 1e-3));
      expect(dashes[1].first.x, closeTo(15, 1e-3));
      expect(dashes[1].last.x, closeTo(19, 1e-3));
      expect(dashes.last.last.x, closeTo(90, 1e-3));
      for (final dash in dashes) {
        for (final p in dash) {
          expect(p.y, closeTo(90, 1e-3)); // y-down device space
        }
      }
    });

    test('a dashed curve is dashed along its length', () async {
      // A quarter circle (radius 50) - arc length ~78.5pt, [10 10] dashes.
      final page = await encodeAndDecode(buildContentPdf(
          '[10 10] 0 d 0 50 m 27.6 50 50 27.6 50 0 c S',
          width: 100,
          height: 100));
      final stroke = page.ops.whereType<VpStrokePath>().single;
      expect(stroke.dashes, isEmpty);
      final dashes = _subpaths(stroke.path);
      expect(dashes, hasLength(4)); // 0-10, 20-30, 40-50, 60-70
      for (final dash in dashes) {
        var length = 0.0;
        for (var i = 1; i < dash.length; i++) {
          length += (dash[i] - dash[i - 1]).distance;
        }
        expect(length, closeTo(10, 0.05));
      }
    });

    test('a zero-length dash keeps a point so round caps print dots', () async {
      final page = await encodeAndDecode(buildContentPdf(
          '1 J [0 5] 0 d 10 10 m 30 10 l S',
          width: 100,
          height: 100));
      final dashes = _subpaths(page.ops.whereType<VpStrokePath>().single.path);
      expect(dashes, hasLength(5)); // dots at 10, 15, 20, 25, 30
      for (final dash in dashes) {
        expect(dash, hasLength(2));
        expect(dash.first.x, closeTo(dash.last.x, 1e-6));
      }
    });

    test('an all-zero dash pattern strokes solid, unflattened', () async {
      final page = await encodeAndDecode(buildContentPdf(
          '[0 0] 0 d 0 50 m 27.6 50 50 27.6 50 0 c S',
          width: 100,
          height: 100));
      final stroke = page.ops.whereType<VpStrokePath>().single;
      expect(stroke.dashes, isEmpty);
      expect(stroke.path.segments.whereType<VpCubic>(), hasLength(1));
    });

    test('an opaque fill has a fully-opaque alpha channel', () async {
      final page = await encodeAndDecode(
          buildContentPdf('0 0 0 rg 0 0 10 10 re f', width: 100, height: 100));
      final fill = page.ops.whereType<VpFillPath>().first;
      expect(fill.color.a, 255);
    });

    test('a Multiply fill lowers to a translucent alpha (highlight print)',
        () async {
      // A highlight draws opaque paint whose translucency is entirely the /BM
      // Multiply blend. The op set has no blend modes, so without approximation
      // this would print as a solid block hiding the content underneath; it
      // must lower to a see-through alpha (0.4) instead.
      final page = decodeVectorPrint(await encodeVectorPrintPage(
          PdfDocument.open(buildBlendPdf('/GS0 gs 1 1 0 rg 0 0 50 50 re f'))
              .page(0)));
      final fill = page.ops.whereType<VpFillPath>().single;
      expect(fill.color, const VpColor(255, 255, 0, 102)); // 0.4 * 255
    });

    test('a Multiply stroke lowers to a translucent alpha', () async {
      // An InkHighlight paints its strokes under a Multiply blend - the same
      // approximation must apply on the stroke path.
      final page = decodeVectorPrint(await encodeVectorPrintPage(
          PdfDocument.open(
                  buildBlendPdf('/GS0 gs 1 1 0 RG 4 w 5 5 m 45 45 l S'))
              .page(0)));
      final stroke = page.ops.whereType<VpStrokePath>().single;
      expect(stroke.color.a, 102); // 0.4 * 255
    });

    test('the Multiply approximation is reset by a following Normal blend',
        () async {
      // /BM /Normal after the highlight restores opaque painting, so a later
      // fill is not dimmed.
      final page = decodeVectorPrint(
          await encodeVectorPrintPage(PdfDocument.open(buildBlendPdf(
                  '/GS0 gs 1 1 0 rg 0 0 20 20 re f '
                  '/GS1 gs 0 0 1 rg 30 30 20 20 re f',
                  extra: '/GS1 << /Type /ExtGState /BM /Normal >>'))
              .page(0)));
      final fills = page.ops.whereType<VpFillPath>().toList();
      expect(fills, hasLength(2));
      expect(fills[0].color.a, 102); // Multiply highlight, dimmed
      expect(fills[1].color.a, 255); // back to Normal, opaque
    });

    test('a Multiply set inside a form does not leak past it', () async {
      // A form Do is an implicit q/Q: the Multiply the form sets must not dim
      // the Normal-blend blue fill drawn in page content after the form
      // returns. The interpreter brackets the form with device save/restore, so
      // the device must pop the blend on restore (it restores its own graphics
      // state without re-issuing setBlendMode).
      final page = decodeVectorPrint(await encodeVectorPrintPage(
          PdfDocument.open(buildFormBlendPdf('0 0 1 rg 60 60 20 20 re f'))
              .page(0)));
      final fills = page.ops.whereType<VpFillPath>().toList();
      final yellow = fills.firstWhere((f) => f.color.g > 150 && f.color.b < 80);
      final blue = fills.firstWhere((f) => f.color.b > 200 && f.color.r < 80);
      expect(yellow.color.a, 102); // inside the form: Multiply, dimmed
      expect(blue.color.a, 255); // after the form: Normal, opaque - no leak
    });
  });

  group('text', () {
    test('a non-embedded (substituted) font emits selectable text', () async {
      final page =
          await encodeAndDecode(buildClassicPdf()); // Helvetica "Hello, world!"
      final texts = page.ops.whereType<VpText>().toList();
      expect(texts, isNotEmpty);
      expect(texts.map((t) => t.text).join(), contains('Hello, world!'));
    });

    test('substituted text carries a non-degenerate baseline transform',
        () async {
      final page = await encodeAndDecode(buildClassicPdf());
      final text = page.ops.whereType<VpText>().first;
      // The em->device transform must be invertible (real placement).
      final m = text.matrix;
      final det = m[0] * m[3] - m[1] * m[2];
      expect(det.abs(), greaterThan(1e-6));
    });

    test('GDI text preserves fragment, glyph, and table-column origins',
        () async {
      final doc = PdfDocument.open(buildContentPdf(
        'BT /F1 12 Tf 40 200 Td (Busb) Tj (ar) Tj '
        '1 0 0 1 40 180 Tm 12 Tw (0.12 0.) Tj (05) Tj ET',
        fontName: 'Verdana-Bold',
      ));
      final source = doc.page(0);
      final recorder = RecordingPdfDevice();
      PdfInterpreter(cos: doc.cos, device: recorder)
          .drawPageContent(source, source.contentBytes());
      final expected = <(String, double, double)>[];
      for (final c in recorder.commands.whereType<PdfDrawTextCommand>()) {
        final run = c.run;
        for (var i = 0; i < run.text.length; i++) {
          if (run.text[i] == ' ') continue;
          expected.add((
            run.text[i],
            run.transform.e + run.transform.a * run.charOffsets![i],
            792 - run.transform.f - run.transform.b * run.charOffsets![i],
          ));
        }
      }
      final encoded = decodeVectorPrint(
          await encodeVectorPrintPage(source, preserveGdiTextPositions: true));
      final positioned = encoded.ops.whereType<VpText>().toList();
      expect(positioned.map((op) => op.text).join(), 'Busbar0.120.05');
      expect(positioned, hasLength(expected.length));
      for (var i = 0; i < expected.length; i++) {
        final (char, x, y) = expected[i];
        expect(positioned[i].text, char);
        expect(positioned[i].matrix[4], closeTo(x, 0.001));
        expect(positioned[i].matrix[5], closeTo(y, 0.001));
        expect(positioned[i].verdana, isTrue);
        expect(positioned[i].bold, isTrue);
      }
      // Linux and older Windows runners keep their existing stream.
      final legacy = decodeVectorPrint(await encodeVectorPrintPage(source))
          .ops
          .whereType<VpText>()
          .toList();
      expect(legacy.first.text, 'Busb');
      expect(legacy.every((op) => !op.verdana), isTrue);
    });

    test('stroke-only (mode 1) substituted text still emits selectable text',
        () async {
      // Render mode 1 strokes the glyphs; a non-embedded font has no outlines,
      // so the run must still emit a selectable text op (in the stroke colour).
      final page = await encodeAndDecode(buildContentPdf(
          'BT /F1 24 Tf 1 Tr 1 0 0 RG 40 200 Td (Outline) Tj ET'));
      final texts = page.ops.whereType<VpText>().toList();
      expect(texts.map((t) => t.text).join(), contains('Outline'));
      expect(texts.first.color, const VpColor(255, 0, 0, 255)); // stroke red
    });

    test('an embedded font emits glyph-outline fills, not a text op', () async {
      // A DejaVu-embedded free-text annotation: the interpreter exposes real
      // outlines, so we vectorise the glyphs rather than fall back to a system
      // font. No selectable text op, but crisp resolution-independent fills.
      final fontBytes =
          File('../pdf_document/test/fonts/DejaVuSans.ttf').readAsBytesSync();
      final editor = PdfEditor(PdfDocument.open(buildClassicPdf()))
        ..addFreeText(0, const PdfRect(72, 600, 320, 680), 'Ag',
            font: PdfEmbeddedFont.parse(fontBytes));
      final doc = PdfDocument.open(editor.save());
      final page = decodeVectorPrint(await encodeVectorPrintPage(doc.page(0)));

      // The embedded 'Ag' contributes filled glyph outlines (curved paths).
      final fills = page.ops.whereType<VpFillPath>().toList();
      expect(fills, isNotEmpty);
      final hasCurves =
          fills.any((f) => f.path.segments.any((s) => s is VpCubic));
      expect(hasCurves, isTrue,
          reason: 'glyph outlines should carry cubic bezier segments');
    });
  });

  test('a raw image draws as an image op carrying RGBA pixels', () async {
    // A 2x1 DeviceRGB image (red, green), placed by a cm matrix. Built with
    // exact byte offsets so the raw sample bytes survive verbatim.
    final image = <int>[0xFF, 0x00, 0x00, 0x00, 0xFF, 0x00]; // R, G
    final content = 'q 200 0 0 100 20 30 cm /Im0 Do Q';
    final objects = <List<int>>[
      '<< /Type /Catalog /Pages 2 0 R >>'.codeUnits,
      '<< /Type /Pages /Kids [3 0 R] /Count 1 >>'.codeUnits,
      ('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 300] /Contents 4 0 R '
              '/Resources << /XObject << /Im0 5 0 R >> >> >>')
          .codeUnits,
      '<< /Length ${content.length} >>\nstream\n$content\nendstream'.codeUnits,
      [
        ...'<< /Type /XObject /Subtype /Image /Width 2 /Height 1 '
                '/ColorSpace /DeviceRGB /BitsPerComponent 8 /Length ${image.length} >>\n'
                'stream\n'
            .codeUnits,
        ...image,
        ...'\nendstream'.codeUnits,
      ],
    ];
    final buffer = <int>[];
    void write(String s) => buffer.addAll(s.codeUnits);
    void writeBytes(List<int> b) => buffer.addAll(b);
    write('%PDF-1.4\n');
    final offsets = <int>[];
    for (var i = 0; i < objects.length; i++) {
      offsets.add(buffer.length);
      write('${i + 1} 0 obj\n');
      writeBytes(objects[i]);
      write('\nendobj\n');
    }
    final xrefOffset = buffer.length;
    write('xref\n0 ${objects.length + 1}\n0000000000 65535 f \n');
    for (final offset in offsets) {
      write('${offset.toString().padLeft(10, '0')} 00000 n \n');
    }
    write('trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\n'
        'startxref\n$xrefOffset\n%%EOF\n');

    final page = await encodeAndDecode(Uint8List.fromList(buffer));
    final images = page.ops.whereType<VpImage>().toList();
    expect(images, hasLength(1));
    expect(images.single.width, 2);
    expect(images.single.height, 1);
    expect(images.single.rgba, hasLength(2 * 1 * 4)); // premultiplied RGBA
  });

  group('stencil masks', () {
    // A 2x1 /ImageMask, data 0x40 = 0b01...: sample 0 (bit 0) paints under the
    // default /Decode, sample 1 (bit 1) is a hole.
    Uint8List stencilPdf(String fill, {String gs = ''}) {
      final content = '$fill q 200 0 0 100 20 30 cm /Im0 Do Q';
      final extGState = gs.isEmpty ? '' : '/ExtGState << /GS0 $gs >> ';
      final objects = <String>[
        '<< /Type /Catalog /Pages 2 0 R >>',
        '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
        '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 300] /Contents 4 0 R '
            '/Resources << $extGState/XObject << /Im0 5 0 R >> >> >>',
        '<< /Length ${content.length} >>\nstream\n$content\nendstream',
        '<< /Type /XObject /Subtype /Image /Width 2 /Height 1 /ImageMask true '
            '/BitsPerComponent 1 /Length 1 >>\nstream\n\x40\nendstream',
      ];
      final buffer = StringBuffer('%PDF-1.4\n');
      final offsets = <int>[];
      for (var i = 0; i < objects.length; i++) {
        offsets.add(buffer.length);
        buffer.write('${i + 1} 0 obj\n${objects[i]}\nendobj\n');
      }
      final xrefOffset = buffer.length;
      buffer.write('xref\n0 ${objects.length + 1}\n0000000000 65535 f \n');
      for (final offset in offsets) {
        buffer.write('${offset.toString().padLeft(10, '0')} 00000 n \n');
      }
      buffer
        ..write('trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\n')
        ..write('startxref\n$xrefOffset\n%%EOF\n');
      return Uint8List.fromList(buffer.toString().codeUnits);
    }

    test('paints in the fill colour, not the decoder\'s white coverage',
        () async {
      // A scanned drawing stored as black CCITT stencil strips printed blank:
      // the white coverage went out untinted, white on white paper.
      final page = await encodeAndDecode(stencilPdf('0 0 0 rg'));
      final image = page.ops.whereType<VpImage>().single;
      expect(image.rgba.sublist(0, 4), [0, 0, 0, 255]);
      expect(image.rgba[7], 0, reason: 'unpainted sample stays a hole');

      final red = await encodeAndDecode(stencilPdf('1 0 0 rg'));
      expect(red.ops.whereType<VpImage>().single.rgba.sublist(0, 4),
          [255, 0, 0, 255]);
    });

    test('carries the fill alpha', () async {
      final page = await encodeAndDecode(
          stencilPdf('/GS0 gs 0 0 1 rg', gs: '<< /ca 0.5 >>'));
      final rgba = page.ops.whereType<VpImage>().single.rgba;
      expect(rgba.sublist(0, 3), [0, 0, 255]);
      expect(rgba[3], closeTo(128, 1));
    });

    test('tinting reads only coverage and leaves the shared input alone', () {
      // Premultiplied white (what a dart:ui readback yields) and straight
      // white tint the same; the input buffer may back other draws.
      final input = PdfDecodedPixels(
          Uint8List.fromList(
              [255, 255, 255, 255, 0, 0, 0, 0, 128, 128, 128, 128]),
          3,
          1);
      final before = Uint8List.fromList(input.rgba);
      final tinted =
          tintVectorPrintStencil(input, const PdfColor(0, 0.5, 1), 1);
      expect(tinted.rgba, [0, 128, 255, 255, 0, 0, 0, 0, 0, 128, 255, 128]);
      expect(input.rgba, before);
    });
  });

  group('image placement', () {
    // A 2x3 image whose pixels are all distinct, so any mis-mapping shows.
    final source = PdfDecodedPixels(
        Uint8List.fromList([
          for (var i = 0; i < 6; i++) ...[i * 40, i, 7, 255]
        ]),
        2,
        3);

    // The source pixel a placement shows at device point (x, y), or null.
    int? sampleAt(PdfMatrix m, PdfDecodedPixels px, double x, double y) {
      final inv = m.inverted()!;
      final u = inv.transformX(x, y), v = inv.transformY(x, y);
      if (u < 0 || u > 1 || v < 0 || v > 1) return null;
      final col = (u * px.width).floor().clamp(0, px.width - 1).toInt();
      final row = ((1 - v) * px.height).floor().clamp(0, px.height - 1).toInt();
      return px.rgba[(row * px.width + col) * 4];
    }

    // Every quarter turn, with and without a mirror, at a non-square size.
    final placements = <String, PdfMatrix>{
      'upright': const PdfMatrix(20, 0, 0, -30, 5, 40),
      'flipped vertically': const PdfMatrix(20, 0, 0, 30, 5, 10),
      'mirrored': const PdfMatrix(-20, 0, 0, -30, 25, 40),
      'rotated 180': const PdfMatrix(-20, 0, 0, 30, 25, 10),
      'rotated 90': const PdfMatrix(0, 20, 30, 0, 5, 10),
      'rotated 270': const PdfMatrix(0, -20, -30, 0, 35, 30),
      'rotated 90, mirrored': const PdfMatrix(0, 20, -30, 0, 35, 10),
      'rotated 270, mirrored': const PdfMatrix(0, -20, 30, 0, 5, 30),
    };
    for (final MapEntry(key: name, value: m) in placements.entries) {
      test('$name becomes an upright blit showing the same pixels', () {
        final placed = uprightVectorPrintImage(m, source);
        final out = placed.matrix;
        expect(out.a, greaterThan(0));
        expect(out.d, lessThan(0));
        expect(out.b, 0);
        expect(out.c, 0);
        for (var y = 0.5; y < 50; y += 1) {
          for (var x = 0.5; x < 50; x += 1) {
            expect(
                sampleAt(out, placed.pixels, x, y), sampleAt(m, source, x, y),
                reason: 'device ($x, $y)');
          }
        }
      });
    }

    test('a skewed placement is left for the consumer', () {
      const m = PdfMatrix(20, 5, 0, -30, 5, 40);
      final placed = uprightVectorPrintImage(m, source);
      expect(placed.matrix, same(m));
      expect(placed.pixels, same(source));
    });

    test('a logo under a rotated page CTM prints upright (DCN letterhead)',
        () async {
      // The shape of a Word-exported letterhead: the page content runs under
      // a 90deg CTM and the image is drawn flipped (negative d). A 1x2 image
      // (red over blue) must land as a 2x1 rectangle in device space.
      final page = await encodeAndDecode(_imagePdf(
          'q 0 -1 1 0 0 100 cm q 40 0 0 -20 10 50 cm /Im0 Do Q Q',
          width: 1,
          height: 2,
          samples: [0xFF, 0, 0, 0, 0, 0xFF]));
      final image = page.ops.whereType<VpImage>().single;
      final m = image.matrix;
      expect(m[0], greaterThan(0));
      expect(m[1], 0);
      expect(m[2], 0);
      expect(m[3], lessThan(0));
      expect(image.width, 2);
      expect(image.height, 1);
      expect(m[0], closeTo(20, 1e-3)); // 20pt wide
      expect(m[3], closeTo(-40, 1e-3)); // 40pt tall
    });
  });

  test('round-trips: re-encoding a decoded stream is byte-identical', () async {
    final doc = PdfDocument.open(buildClassicPdf());
    final a = await encodeVectorPrintPage(doc.page(0));
    final b = await encodeVectorPrintPage(doc.page(0));
    expect(b, equals(a));
    // And it decodes without error.
    expect(() => decodeVectorPrint(a), returnsNormally);
  });
}

/// The decoded subpaths of [path] as point lists (moves start a new one).
List<List<Offset2>> _subpaths(VpPath path) {
  final out = <List<Offset2>>[];
  for (final seg in path.segments) {
    switch (seg) {
      case VpMove(:final x, :final y):
        out.add([Offset2(x, y)]);
      case VpLine(:final x, :final y):
        out.last.add(Offset2(x, y));
      default:
        fail('unexpected segment $seg in a pre-dashed path');
    }
  }
  return out;
}

class Offset2 {
  const Offset2(this.x, this.y);
  final double x;
  final double y;
  Offset2 operator -(Offset2 o) => Offset2(x - o.x, y - o.y);
  double get distance => math.sqrt(x * x + y * y);
}

/// A one-page 100x100 PDF drawing [content] with a raw DeviceRGB /Im0 of
/// [width]x[height] [samples].
Uint8List _imagePdf(String content,
    {required int width, required int height, required List<int> samples}) {
  final objects = <List<int>>[
    '<< /Type /Catalog /Pages 2 0 R >>'.codeUnits,
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>'.codeUnits,
    ('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 100 100] /Contents 4 0 R '
            '/Resources << /XObject << /Im0 5 0 R >> >> >>')
        .codeUnits,
    '<< /Length ${content.length} >>\nstream\n$content\nendstream'.codeUnits,
    [
      ...'<< /Type /XObject /Subtype /Image /Width $width /Height $height '
              '/ColorSpace /DeviceRGB /BitsPerComponent 8 '
              '/Length ${samples.length} >>\nstream\n'
          .codeUnits,
      ...samples,
      ...'\nendstream'.codeUnits,
    ],
  ];
  final buffer = <int>[...'%PDF-1.4\n'.codeUnits];
  final offsets = <int>[];
  for (var i = 0; i < objects.length; i++) {
    offsets.add(buffer.length);
    buffer
      ..addAll('${i + 1} 0 obj\n'.codeUnits)
      ..addAll(objects[i])
      ..addAll('\nendobj\n'.codeUnits);
  }
  final xrefOffset = buffer.length;
  buffer
      .addAll('xref\n0 ${objects.length + 1}\n0000000000 65535 f \n'.codeUnits);
  for (final offset in offsets) {
    buffer.addAll('${offset.toString().padLeft(10, '0')} 00000 n \n'.codeUnits);
  }
  buffer.addAll(('trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\n'
          'startxref\n$xrefOffset\n%%EOF\n')
      .codeUnits);
  return Uint8List.fromList(buffer);
}
