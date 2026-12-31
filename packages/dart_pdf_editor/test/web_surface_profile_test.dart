import 'dart:typed_data';

import 'package:dart_pdf_editor/src/font_substitution.dart';
import 'package:dart_pdf_editor/src/web_surface_profile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_cos/pdf_cos.dart';
import 'package:pdf_graphics/pdf_graphics.dart';

PdfTextRun _run({
  List<PdfGlyphPlacement>? glyphs,
  bool fill = true,
  PdfColor? strokeColor,
  String text = 'DartPDF',
  double width = 3.5,
  List<double>? charOffsets,
  String fontName = 'Helvetica',
  double letterSpacing = 0,
}) =>
    PdfTextRun(
      text: text,
      transform: PdfMatrix.identity,
      color: PdfColor.black,
      width: width,
      fontName: fontName,
      glyphs: glyphs,
      fill: fill,
      strokeColor: strokeColor,
      charOffsets: charOffsets,
      letterSpacing: letterSpacing,
    );

void main() {
  const path = PdfPath([
    PdfMoveTo(0, 0),
    PdfLineTo(10, 0),
    PdfCubicTo(12, 0, 12, 10, 10, 10),
    PdfClosePath(),
  ]);

  test('plain substituted text transcript fits the browser surface profile',
      () {
    expect(
      supportsPdfTextPageSurface([
        const PdfSaveCommand(),
        PdfDrawTextCommand(_run()),
        const PdfRestoreCommand(),
      ]),
      isTrue,
    );
    expect(supportsPdfTextPageSurface(const []), isTrue,
        reason: 'a blank page still needs its paper colour painted');
  });

  test('Canvas2D substituted glyphs use the PDF character advances', () {
    // The Century Gothic Bold run from the reported PDF. Canvas2D substitutes
    // Helvetica here; these are representative 100px Helvetica advances.
    const natural = <String, double>{
      'B': 72.2,
      'O': 77.8,
      'K': 72.2,
      '1': 55.6,
    };
    final layout = pdfCanvas2dTextLayout(
      _run(
        text: 'BOOK 1B',
        width: 4.3002916666666655,
        charOffsets: const [
          0,
          0.5800416666666666,
          1.4200833333333331,
          2.260125,
          2.8801666666666663,
          3.160208333333333,
          3.720249999999999,
          4.3002916666666655,
        ],
      ),
      (text) => natural[text] ?? 30,
    );

    expect(layout, isNotNull);
    expect(
      layout!.parts.map((part) => part.text),
      ['B', 'O', 'O', 'K', '1', 'B'],
      reason: 'mismatched words must not keep fallback-font distribution',
    );
    // Each glyph is painted inside the slot its PDF offsets give it: centred
    // when Helvetica draws it narrower than Century Gothic's width, squeezed
    // from the slot's start when wider - never flush left with the
    // difference left as a gap or an overlap inside the word.
    const slots = [
      (0.0, 0.5800416666666666),
      (0.5800416666666666, 1.4200833333333331),
      (1.4200833333333331, 2.260125),
      (2.260125, 2.8801666666666663),
      (3.160208333333333, 3.720249999999999),
      (3.720249999999999, 4.3002916666666655),
    ];
    for (var i = 0; i < slots.length; i++) {
      final part = layout.parts[i];
      final (start, end) = slots[i];
      final left = part.x / layout.unitsPerEm;
      final right =
          left + natural[part.text]! * part.scaleX / layout.unitsPerEm;
      if (part.scaleX < 1) {
        expect(left, closeTo(start, 1e-12), reason: 'squeezed glyph $i');
        expect(right, closeTo(end, 1e-12), reason: 'squeezed glyph $i');
      } else {
        expect(left, greaterThanOrEqualTo(start), reason: 'glyph $i');
        expect(left - start, closeTo(end - right, 1e-12),
            reason: 'glyph $i must be centred in its slot');
      }
    }
    expect(layout.parts.where((part) => part.scaleX < 1), isNotEmpty,
        reason: "Helvetica's B is wider than Century Gothic's");
  });

  test('Canvas2D keeps a word whole when its interior advances agree', () {
    final layout = pdfCanvas2dTextLayout(
      _run(
        text: 'BOOK',
        width: 4,
        charOffsets: const [0, 1, 2, 3, 4],
      ),
      (_) => 100,
    );
    expect(layout, isNotNull);
    expect(layout!.parts, hasLength(1));
    expect(layout.parts.single.text, 'BOOK');
    expect(layout.parts.single.x, 0);
  });

  test('Adventor keeps Century Gothic words whole without glyph distortion',
      () {
    // TeX Gyre Adventor Bold is metric-compatible with the reported PDF's
    // Century Gothic Bold /Widths. The tiny difference is the PDF's Tc.
    const natural = <String, double>{
      'T': 42,
      'e': 64,
      'r': 32,
      'i': 24,
      't': 30,
      'o': 64,
      'y': 58,
    };
    final layout = pdfCanvas2dTextLayout(
      _run(
        text: 'Territory',
        fontName: 'CenturyGothic-Bold',
        width: 3.785327868852459,
        charOffsets: const [
          0,
          0.4205919854280502,
          1.061183970856101,
          1.381775956284151,
          1.702367941712204,
          1.942959927140254,
          2.243551912568305,
          2.884143897996356,
          3.204735883424408,
          3.785327868852459,
        ],
      ),
      (text) => natural[text]!,
    );

    expect(layout, isNotNull);
    expect(layout!.parts, hasLength(1));
    expect(layout.parts.single.text, 'Territory');
    expect(layout.parts.single.x, 0);
  });

  test('Canvas2D sizes glyphs by the PDF width, not the spaced pen step', () {
    // `( 3)Tj` under a `15.137 Tc` at 9pt - a bridging-details table reaching
    // its column. The pen steps 2.24 em across a digit the PDF gives 0.556 em,
    // and scaling the glyph to the step drew it four times too wide.
    const tc = 15.137 / 9;
    const space = 0.278 + tc;
    const digit = 0.556 + tc;
    final layout = pdfCanvas2dTextLayout(
      _run(
        text: ' 3',
        width: space + digit,
        charOffsets: const [0, space, space + digit],
        letterSpacing: tc,
      ),
      (_) => 55.6,
    );

    expect(layout, isNotNull);
    expect(layout!.unitsPerEm, closeTo(100, 1e-9),
        reason: 'the digit is drawn at its own width, spacing left as a gap');
    expect(layout.parts.single.text, '3');
    expect(layout.parts.single.x / layout.unitsPerEm, closeTo(space, 1e-12),
        reason: 'the gap the Tc opens is still in front of the digit');
  });

  test('Canvas2D cuts a spaced word where its interior would drift', () {
    // A Tc the shaped text does not carry pushes the characters apart a
    // fortieth of an em at a time; the parts must be cut before any of them
    // sits more than the 0.02 em tolerance from its own offset.
    const tc = 0.025;
    final offsets = <double>[0];
    for (var i = 0; i < 4; i++) {
      offsets.add(offsets.last + 0.5 + tc);
    }
    final layout = pdfCanvas2dTextLayout(
      _run(
        text: 'BOOK',
        width: offsets.last,
        charOffsets: offsets,
        letterSpacing: tc,
      ),
      (_) => 50,
    );

    expect(layout, isNotNull);
    expect(layout!.unitsPerEm, closeTo(100, 1e-9));
    expect(layout.parts.length, greaterThan(1),
        reason: 'shaping the word whole would leave its tail 0.075 em short');
    expect(layout.parts.map((part) => part.text).join(), 'BOOK');
    var index = 0;
    for (final part in layout.parts) {
      expect(part.x / layout.unitsPerEm, closeTo(offsets[index], 1e-12),
          reason: 'every part starts on the PDF offset of its first character');
      index += part.text.length;
    }
  });

  test('a mismatched substitute splits a word where a matched one keeps it',
      () {
    // "Run JavaScript" at 12pt base-14 Helvetica, from the example app's demo
    // page. The PDF's advances are the Helvetica AFM table; the substitute's
    // are what it actually draws. TeX Gyre Heros is the metric-compatible
    // clone, so its numbers are the same ones - DejaVu Sans, the fallback
    // without it, draws J at 295/1000 em against the table's 500.
    const text = 'Run JavaScript';
    const width = 6.78;
    const offsets = <double>[
      0, 0.722, 1.278, 1.834, 2.112, 2.612, 3.168, 3.668, //
      4.224, 4.891, 5.391, 5.724, 5.946, 6.502, 6.78,
    ];
    const heros = <String, double>{
      'R': 72.2, 'u': 55.6, 'n': 55.6, ' ': 27.8, 'J': 50, 'a': 55.6, //
      'v': 50, 'S': 66.7, 'c': 50, 'r': 33.3, 'i': 22.2, 'p': 55.6, 't': 27.8,
    };
    const dejaVu = <String, double>{
      'R': 69.5, 'u': 63.4, 'n': 63.4, ' ': 31.8, 'J': 29.5, 'a': 61.3, //
      'v': 59.2, 'S': 63.5, 'c': 55, 'r': 41.1, 'i': 27.8, 'p': 63.5, 't': 39.2,
    };
    double measured(Map<String, double> face, String piece) =>
        piece.split('').fold(0, (sum, char) => sum + face[char]!);

    final matched = pdfCanvas2dTextLayout(
      _run(text: text, width: width, charOffsets: offsets),
      (piece) => measured(heros, piece),
    );
    expect(matched, isNotNull);
    expect(matched!.parts.map((part) => part.text), ['Run', 'JavaScript'],
        reason: 'a face carrying the PDF\'s own advances shapes each word '
            'whole, kerning intact');

    final mismatched = pdfCanvas2dTextLayout(
      _run(text: text, width: width, charOffsets: offsets),
      (piece) => measured(dejaVu, piece),
    );
    expect(mismatched, isNotNull);
    expect(mismatched!.parts.map((part) => part.text), contains('J'),
        reason: 'the 205/1000 em the substitute leaves over cuts the word '
            'after the J - the visible gap in "J avaScript"');
    // Ten pieces against two: every disagreement is spent as a cut, which
    // costs a draw call as well as the gap.
    expect(mismatched.parts.length, greaterThan(matched.parts.length));
  });

  test('Century Gothic routes to the metric-compatible Canvas2D family', () {
    expect(pdfUsesAdventorSubstitute('ABCDEF+CenturyGothic-Bold'), isTrue);
    expect(pdfUsesAdventorSubstitute('AvantGarde-Demi'), isTrue);
    expect(pdfUsesAdventorSubstitute('MS-Gothic'), isFalse);
    expect(
      pdfCanvas2dSubstituteFamily('CenturyGothic-Bold'),
      '"TeX Gyre Adventor", "Century Gothic", "URW Gothic L", '
      '"Avenir Next", Futura, sans-serif',
    );
  });

  test('the standard 14 route to their metric-compatible clones', () {
    expect(
        pdfBundledSubstituteFor('Helvetica-Bold'), PdfBundledSubstitute.heros);
    expect(pdfBundledSubstituteFor('ABCDEF+Arial,BoldItalic'),
        PdfBundledSubstitute.heros);
    expect(
        pdfBundledSubstituteFor('Times-Italic'), PdfBundledSubstitute.termes);
    expect(pdfBundledSubstituteFor('ABCDEF+TimesNewRoman'),
        PdfBundledSubstitute.termes);
    expect(pdfBundledSubstituteFor('Courier-BoldOblique'),
        PdfBundledSubstitute.cursor);
    expect(
        pdfBundledSubstituteFor('Consolas-Mono'), PdfBundledSubstitute.cursor);
    // Calibri is not one of the standard 14, but Office emits it unembedded
    // constantly and Helvetica's advances are far too wide for it.
    expect(pdfBundledSubstituteFor('Calibri'), PdfBundledSubstitute.carlito);
    expect(pdfBundledSubstituteFor('ABCDEF+Calibri-BoldItalic'),
        PdfBundledSubstitute.carlito);
    // An unembedded font we know nothing about stays a sans-serif, exactly as
    // the substitution switch has always assumed.
    expect(pdfBundledSubstituteFor('Whatever-Regular'),
        PdfBundledSubstitute.heros);
    expect(pdfBundledSubstituteFor(null), PdfBundledSubstitute.heros);
    expect(
      pdfCanvas2dSubstituteFamily('Helvetica-Bold'),
      '"TeX Gyre Heros", Helvetica, Arial, "Liberation Sans", '
      '"Nimbus Sans", sans-serif',
    );
    expect(
      pdfCanvas2dSubstituteFamily('Times-Roman'),
      '"TeX Gyre Termes", "Times New Roman", Times, "Liberation Serif", '
      '"Nimbus Roman", serif',
    );
    expect(
      pdfCanvas2dSubstituteFamily('Calibri-Bold'),
      'Carlito, Calibri, sans-serif',
    );
    expect(
      pdfCanvas2dSubstituteFamily('Courier'),
      '"TeX Gyre Cursor", "Courier New", Courier, "Liberation Mono", '
      '"Nimbus Mono PS", monospace',
    );
  });

  test('unembedded serif text routes to Termes by name or descriptor flag', () {
    // Adobe's MinionPro arrives unembedded with /Flags 32 - Nonsymbolic, the
    // Serif bit clear - so only its name says it is a serif.
    expect(pdfBundledSubstituteFor('MinionPro-Regular'),
        PdfBundledSubstitute.termes);
    expect(pdfBundledSubstituteFor('ABCDEF+Garamond,Bold'),
        PdfBundledSubstitute.termes);
    expect(
        pdfBundledSubstituteFor('Georgia-Italic'), PdfBundledSubstitute.termes);
    expect(pdfBundledSubstituteFor('BookAntiqua'), PdfBundledSubstitute.termes);
    expect(pdfBundledSubstituteFor('Cambria'), PdfBundledSubstitute.termes);
    // A descriptor that does set the Serif flag (§9.8.2) settles an unknown
    // name.
    expect(pdfBundledSubstituteFor('Whatever-Regular', serif: true),
        PdfBundledSubstitute.termes);
    expect(pdfCanvas2dSubstituteFamily('Whatever-Regular', serif: true),
        pdfCanvas2dSubstituteFamily('Times-Roman'));
    // A name we recognise wins over the flag.
    expect(pdfBundledSubstituteFor('Calibri', serif: true),
        PdfBundledSubstitute.carlito);
    expect(pdfBundledSubstituteFor('CourierNewPSMT', serif: true),
        PdfBundledSubstitute.cursor);
    expect(pdfBundledSubstituteFor('Arial-BoldMT'), PdfBundledSubstitute.heros);
    // "Sans" beats "Serif" in a name that carries both.
    expect(pdfBundledSubstituteFor('MicrosoftSansSerif'),
        PdfBundledSubstitute.heros);
    expect(pdfBundledSubstituteFor('PTSans-Serif', serif: true),
        PdfBundledSubstitute.heros);
    expect(pdfBundledSubstituteFor('MyriadPro-Regular'),
        PdfBundledSubstitute.heros);
  });

  test('a substituted piece is centred in a wider slot, squeezed in a narrower',
      () {
    // Within the cut tolerance: untouched, so a metric-compatible clone is
    // drawn exactly as before.
    expect(pdfFitSubstitutedPiece(slot: 0.5, drawn: 0.51),
        (shift: 0.0, scaleX: 1.0));
    // Helvetica's i (0.222) in Minion's slot (0.268), at a 0.86 run scale.
    final narrow = pdfFitSubstitutedPiece(slot: 0.268, drawn: 0.19);
    expect(narrow.scaleX, 1);
    expect(narrow.shift, closeTo(0.039, 1e-12));
    // Helvetica's e (0.556) in Minion's 0.425 slot at the same scale.
    final wide = pdfFitSubstitutedPiece(slot: 0.425, drawn: 0.478);
    expect(wide.shift, 0);
    expect(wide.scaleX, closeTo(0.425 / 0.478, 1e-12));
    // Degenerate measures never move anything.
    expect(
        pdfFitSubstitutedPiece(slot: 0, drawn: 0.5), (shift: 0.0, scaleX: 1.0));
    expect(
        pdfFitSubstitutedPiece(slot: 0.5, drawn: 0), (shift: 0.0, scaleX: 1.0));
  });

  test('Helvetica standing in for MinionPro leaves no gap inside a word', () {
    // "biased" from the heading of an unembedded-MinionPro relay datasheet:
    // `[(b)15(ia)6(s)-6(e)-7(d)]TJ` at 16.08pt, Minion /Widths, painted in
    // Helvetica's advances. Flush-left placement put 0.08 em of air after the
    // i - "bi ased".
    const minion = {'b': 508, 'i': 268, 'a': 439, 's': 367, 'e': 425, 'd': 528};
    const tj = {1: 15, 3: 6, 4: -6, 5: -7}; // kern before index, thousandths
    const helvetica = <String, double>{
      'b': 55.6, 'i': 22.2, 'a': 55.6, 's': 50, 'e': 55.6, 'd': 55.6, //
    };
    const text = 'biased';
    final offsets = <double>[0];
    for (var i = 0; i < text.length; i++) {
      offsets.add(offsets.last + (minion[text[i]]! - (tj[i + 1] ?? 0)) / 1000);
    }
    final layout = pdfCanvas2dTextLayout(
      _run(text: text, width: offsets.last, charOffsets: offsets),
      (piece) =>
          piece.split('').fold(0.0, (sum, char) => sum + helvetica[char]!),
    );
    expect(layout, isNotNull);
    var index = 0;
    for (final part in layout!.parts) {
      final last = index + part.text.length - 1;
      final start = offsets[index];
      final end = offsets[last] + (offsets[last + 1] - offsets[last]);
      final drawn =
          part.text.split('').fold(0.0, (sum, char) => sum + helvetica[char]!) *
              part.scaleX /
              layout.unitsPerEm;
      final left = part.x / layout.unitsPerEm - start;
      final right = end - (part.x / layout.unitsPerEm + drawn);
      expect(left, greaterThanOrEqualTo(-1e-12),
          reason: '"${part.text}" must not start before its slot');
      expect(right, greaterThanOrEqualTo(-1e-12),
          reason: '"${part.text}" must not run into the next letter');
      expect(left, closeTo(right, 1e-12),
          reason: '"${part.text}" must not sit flush left with a gap after it');
      index = last + 1;
    }
    expect(layout.parts.map((part) => part.text).join(), text);
    expect(layout.parts.any((part) => part.scaleX < 1), isTrue,
        reason: "Helvetica's a, s and e are wider than Minion's");
  });

  test('the weight and slant of a run come from its /BaseFont name', () {
    // The web worker picks which bundled file to fetch from these, and the
    // standard-14 names spell the style four different ways.
    expect(pdfSubstituteIsBold('Helvetica-Bold'), isTrue);
    expect(pdfSubstituteIsBold('ABCDEF+Arial,BoldItalic'), isTrue);
    expect(pdfSubstituteIsBold('Times-Italic'), isFalse);
    expect(pdfSubstituteIsBold(null), isFalse);
    expect(pdfSubstituteIsItalic('Times-Italic'), isTrue);
    expect(pdfSubstituteIsItalic('Helvetica-BoldOblique'), isTrue);
    expect(pdfSubstituteIsItalic('Courier-Bold'), isFalse);
    expect(pdfSubstituteIsItalic(null), isFalse);
  });

  test('a substitute names the file the requested weight and slant needs', () {
    const heros = PdfBundledSubstitute.heros;
    expect(
        heros.packageFamily, 'packages/dart_pdf_editor_assets/TeX Gyre Heros');
    expect(heros.assetFile(), 'TeXGyreHeros-Regular.otf');
    expect(heros.assetFile(bold: true), 'TeXGyreHeros-Bold.otf');
    expect(heros.assetFile(italic: true), 'TeXGyreHeros-Italic.otf');
    expect(heros.assetFile(bold: true, italic: true),
        'TeXGyreHeros-BoldItalic.otf');
    expect(heros.faces.map((face) => face.file), hasLength(4));
    // Adventor ships upright weights only; a slanted request takes the upright
    // file and the engine obliques it.
    const adventor = PdfBundledSubstitute.adventor;
    expect(adventor.assetFile(italic: true), 'TeXGyreAdventor-Regular.otf');
    expect(adventor.assetFile(bold: true, italic: true),
        'TeXGyreAdventor-Bold.otf');
    expect(adventor.faces, hasLength(2));
    // Carlito ships as TrueType upstream, and the worker has to declare the
    // matching CSS format hint or a strict engine rejects the face.
    const carlito = PdfBundledSubstitute.carlito;
    expect(carlito.assetFile(), 'Carlito-Regular.ttf');
    expect(
        carlito.assetFile(bold: true, italic: true), 'Carlito-BoldItalic.ttf');
    expect(carlito.faces, hasLength(4));
    expect(carlito.fontFaceFormat, 'truetype');
    expect(heros.fontFaceFormat, 'opentype');
  });

  test('Canvas2D exact placement declines complex and malformed runs', () {
    expect(
      pdfCanvas2dTextLayout(
        _run(
          text: 'مرحبا',
          width: 3,
          charOffsets: const [0, 0.6, 1.2, 1.8, 2.4, 3],
        ),
        (_) => 100,
      ),
      isNull,
      reason: 'Arabic must retain whole-run joining and shaping',
    );
    expect(
      pdfCanvas2dTextLayout(
        _run(text: 'AB', width: 2, charOffsets: const [0, 2]),
        (_) => 100,
      ),
      isNull,
      reason: 'one boundary per character plus the closing edge is required',
    );
    expect(
      pdfCanvas2dTextLayout(
        _run(
          text: 'AB',
          width: double.nan,
          charOffsets: const [0, 1, 2],
        ),
        (_) => 100,
      ),
      isNull,
      reason: 'non-finite run geometry must retain the safe fallback',
    );
    expect(
      pdfCanvas2dTextLayout(
        _run(text: 'AB', width: 2, charOffsets: const [0, 1, 0.5]),
        (_) => 100,
      ),
      isNull,
      reason: 'character boundaries must remain monotonic',
    );
  });

  test('solid path fills and strokes fit the browser surface profile', () {
    expect(
      supportsPdfTextPageSurface(const [
        PdfFillPathCommand(path, PdfColor.black, PdfFillRule.evenOdd, 0.5),
        PdfStrokePathCommand(
          path,
          PdfColor.black,
          PdfStroke(
            width: 0,
            cap: 2,
            join: 1,
            dashArray: [2, 1],
            dashPhase: 0.5,
          ),
          0.75,
        ),
      ]),
      isTrue,
    );
  });

  test('Canvas2D strokes use the same solid device hairline floor as Skia', () {
    expect(pdfCanvas2dStrokeWidth(0, 1), 1);
    expect(pdfCanvas2dStrokeWidth(0.2, 1), 1);
    expect(pdfCanvas2dStrokeWidth(0.99, 1), 1);
    expect(pdfCanvas2dStrokeWidth(1, 1), 1);
    expect(pdfCanvas2dStrokeWidth(2, 1), 2);
    expect(pdfCanvas2dStrokeWidth(0, 0.1), 0.1,
        reason: 'a zero-width hairline stays one device pixel at every zoom');
    expect(pdfCanvas2dStrokeWidth(0.05, 0.1), 0.1);
    expect(pdfCanvas2dStrokeWidth(0.72, 0.25), 0.72,
        reason: 'a 0.72 pt line is ~3 px at 4x, not a hairline');
  });

  test('focused worker surface tracks zoom while neighbours retain', () {
    expect(pdfWebSurfaceBasePixelRatio(0.75), 0.75);
    expect(pdfWebSurfaceBasePixelRatio(2), 2);
    expect(pdfWebSurfaceBasePixelRatio(3), 2,
        reason: 'deep zoom uses a viewport-sized region surface');
    expect(
      pdfRetainedWebSurfaceDimensions(null, (1200, 800), focused: false),
      (1200, 800),
    );
    expect(
      pdfRetainedWebSurfaceDimensions(
        (2400, 1600),
        (1200, 800),
        focused: true,
      ),
      (1200, 800),
      reason: 'CSS downsampling attenuates Canvas2D hairlines',
    );
    expect(
      pdfRetainedWebSurfaceDimensions(
        (1200, 800),
        (2400, 1600),
        focused: true,
      ),
      (2400, 1600),
    );
    expect(
      pdfRetainedWebSurfaceDimensions(
        (1200, 800),
        (2400, 1600),
        focused: false,
      ),
      (1200, 800),
      reason: 'cache-window neighbours do not repaint off-screen',
    );
  });

  test('ordinary decoded images fit but raw and stencil images decline', () {
    final stream = CosStream(CosDictionary(const {}), Uint8List(0));
    PdfDrawImageCommand image({
      PdfDecodedPixels? decoded,
      bool stencil = false,
    }) =>
        PdfDrawImageCommand(PdfImageRequest(
          stream: stream,
          transform: PdfMatrix.identity,
          decoded: decoded,
          isStencil: stencil,
        ));
    final pixels =
        PdfDecodedPixels(Uint8List.fromList([10, 20, 30, 255]), 1, 1);

    expect(supportsPdfTextPageSurface([image(decoded: pixels)]), isTrue);
    expect(supportsPdfTextPageSurface([image()]), isFalse);
    expect(
      supportsPdfTextPageSurface(
        [image()],
        allowUndecodedImages: true,
      ),
      isTrue,
      reason: 'the worker preflight decodes before strict presentation',
    );
    expect(
      supportsPdfTextPageSurface([image(decoded: pixels, stencil: true)]),
      isFalse,
    );
  });

  test('premultiplied image pixels convert to Canvas2D straight alpha', () {
    final straight = pdfCanvas2dStraightRgba(PdfDecodedPixels(
      Uint8List.fromList([
        100,
        50,
        25,
        128,
        17,
        18,
        19,
        255,
        9,
        8,
        7,
        0,
      ]),
      3,
      1,
    ));
    expect(straight, [199, 100, 50, 128, 17, 18, 19, 255, 0, 0, 0, 0]);
    expect(
      pdfCanvas2dPixelsAreOpaque(
        PdfDecodedPixels(Uint8List.fromList([1, 2, 3, 255]), 1, 1),
      ),
      isTrue,
    );
    expect(
      pdfCanvas2dPixelsAreOpaque(
        PdfDecodedPixels(Uint8List.fromList([1, 2, 3, 254]), 1, 1),
      ),
      isFalse,
    );
    expect(
      () => pdfCanvas2dStraightRgba(
        PdfDecodedPixels(Uint8List(3), 1, 1),
      ),
      throwsRangeError,
    );
    expect(
      pdfCanvas2dPixelsAreOpaque(
        PdfDecodedPixels(Uint8List(3), 1, 1),
      ),
      isFalse,
    );
  });

  test('embedded outlines fit the profile, gradient and stroked text do not',
      () {
    expect(
      supportsPdfTextPageSurface([
        PdfDrawTextCommand(
          _run(glyphs: const [PdfGlyphPlacement(offset: 0, outline: path)]),
        ),
      ]),
      isTrue,
    );
    expect(
      supportsPdfTextPageSurface([
        PdfDrawTextCommand(_run(
          glyphs: const [PdfGlyphPlacement(offset: 0, outline: path)],
          strokeColor: PdfColor.black,
        )),
      ]),
      isFalse,
    );
    expect(
      supportsPdfTextPageSurface([
        PdfDrawTextCommand(_run(strokeColor: PdfColor.black)),
      ]),
      isFalse,
    );
    expect(
      supportsPdfTextPageSurface([PdfDrawTextCommand(_run(fill: false))]),
      isFalse,
    );
  });

  test('only a clip that can sit on whole pixels fits the profile', () {
    List<PdfPathSegment> rect(double l, double b, double r, double t) => [
          PdfMoveTo(l, b),
          PdfLineTo(r, b),
          PdfLineTo(r, t),
          PdfLineTo(l, t),
          const PdfClosePath(),
        ];
    final one = PdfPath(rect(1, 2, 30, 40));
    final two = PdfPath([...rect(0, 0, 10, 10), ...rect(5, 5, 20, 20)]);
    expect(pdfCanvas2dClipRects(one, PdfFillRule.nonzero), [1, 2, 30, 40]);
    expect(pdfCanvas2dClipRects(one, PdfFillRule.evenOdd), [1, 2, 30, 40]);
    expect(pdfCanvas2dClipRects(two, PdfFillRule.nonzero), hasLength(8));
    // Even-odd leaves the overlap open; a union of rectangles would not.
    expect(pdfCanvas2dClipRects(two, PdfFillRule.evenOdd), isNull);
    expect(pdfCanvas2dClipRects(path, PdfFillRule.nonzero), isNull);
    expect(
      supportsPdfTextPageSurface([
        const PdfSaveCommand(),
        PdfClipPathCommand(one, PdfFillRule.nonzero),
        const PdfFillPathCommand(path, PdfColor.black, PdfFillRule.nonzero, 1),
        const PdfRestoreCommand(),
      ]),
      isTrue,
    );
  });

  test('state that changes no pixel fits, state that does declines', () {
    expect(
      supportsPdfTextPageSurface(const [
        PdfSetBlendModeCommand(PdfBlendMode.normal),
        PdfSetOverprintCommand(fill: false, stroke: false, mode: 1),
      ]),
      isTrue,
    );
    expect(
      supportsPdfTextPageSurface(const [
        PdfSetOverprintCommand(fill: true, stroke: false, mode: 1),
      ]),
      isFalse,
    );
  });

  test('unsupported graphics-state commands decline', () {
    expect(
      supportsPdfTextPageSurface([
        PdfDrawTextCommand(_run()),
        const PdfSetBlendModeCommand(PdfBlendMode.multiply),
      ]),
      isFalse,
    );
  });

  group('a raster the worker hands back', () {
    PdfDrawImageCommand image(int width, int height) =>
        PdfDrawImageCommand(PdfImageRequest(
          stream: CosStream(
              CosDictionary({
                'Width': CosInteger(width),
                'Height': CosInteger(height),
              }),
              Uint8List(0)),
          transform: PdfMatrix.identity,
        ));

    test('takes a page with logos', () {
      final profile =
          pdfWorkerRasterProfile([image(400, 200), image(480, 300)]);
      expect(profile?.hasImages, isTrue);
      expect(profile?.needsImageDecode, isTrue);
    });

    test('leaves a page with a scanned underlay to the engine', () {
      expect(pdfWorkerRasterProfile([image(4000, 4000)]), isNull);
    });

    test('counts every image on the page', () {
      expect(pdfWorkerRasterProfile([image(900, 900)]), isNotNull);
      expect(
          pdfWorkerRasterProfile([image(900, 900), image(900, 900)]), isNull);
    });

    test('leaves an image of unknown size to the engine', () {
      expect(
          pdfWorkerRasterProfile([
            PdfDrawImageCommand(PdfImageRequest(
              stream: CosStream(CosDictionary(const {}), Uint8List(0)),
              transform: PdfMatrix.identity,
            )),
          ]),
          isNull);
    });
  });

  group('clips and pattern cells', () {
    PdfPath rect(double w, double h) => PdfPath([
          const PdfMoveTo(0, 0),
          PdfLineTo(w, 0),
          PdfLineTo(w, h),
          PdfLineTo(0, h),
          const PdfClosePath(),
        ]);
    final triangle = PdfPath(const [
      PdfMoveTo(0, 0),
      PdfLineTo(50, 0),
      PdfLineTo(25, 40),
      PdfClosePath(),
    ]);
    PdfClipPathCommand clip(PdfPath path) =>
        PdfClipPathCommand(path, PdfFillRule.nonzero);
    final line = PdfStrokePathCommand(
        PdfPath(const [PdfMoveTo(0, 0), PdfLineTo(10, 10)]),
        PdfColor.black,
        const PdfStroke(width: 0.5),
        1);
    final image = PdfDrawImageCommand(PdfImageRequest(
      stream: CosStream(CosDictionary(const {}), Uint8List(0)),
      transform: PdfMatrix.identity,
    ));
    PdfDrawTiledCellCommand cell(List<PdfRenderCommand> content, PdfPath box) =>
        PdfDrawTiledCellCommand([
          const PdfSaveCommand(),
          clip(box),
          ...content,
          const PdfRestoreCommand(),
        ], Float64List.fromList([0, 10, 20]), Float64List(3));
    bool fits(List<PdfRenderCommand> commands) =>
        supportsPdfTextPageSurface(commands, allowUndecodedImages: true);

    test('a hatch inside any outline is painted', () {
      expect(
          fits([
            const PdfSaveCommand(),
            clip(triangle),
            cell([line], rect(10, 10)),
            const PdfRestoreCommand(),
          ]),
          isTrue);
    });

    test('a picture is not, because its cut edge would show', () {
      expect(
          fits([
            const PdfSaveCommand(),
            clip(triangle),
            image,
            const PdfRestoreCommand(),
          ]),
          isFalse);
      expect(
          fits([
            const PdfSaveCommand(),
            clip(triangle),
            const PdfRestoreCommand(),
            image,
          ]),
          isTrue,
          reason: 'the clip ended with its scope');
    });

    test('a cell with a picture, or an unmergeable odd outline, is not', () {
      expect(
          fits([
            cell([image], rect(10, 10))
          ]),
          isFalse);
      expect(
          fits([
            cell([line], triangle)
          ]),
          isFalse);
    });
  });
}
