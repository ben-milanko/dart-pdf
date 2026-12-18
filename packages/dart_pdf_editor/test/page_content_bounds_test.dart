import 'dart:convert';
import 'dart:typed_data';

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_cos/pdf_cos.dart';
import 'package:pdf_document/pdf_document.dart';

CosArray _box(int l, int b, int r, int t) =>
    CosArray([CosInteger(l), CosInteger(b), CosInteger(r), CosInteger(t)]);

PdfDocument _page(String content,
    {int rotation = 0,
    int width = 600,
    int height = 800,
    bool scan = false,
    List<CosDictionary> annots = const []}) {
  final objects = CosDocumentBuilder();
  final pageTree = CosDictionary({'Type': const CosName('Pages')});
  final tree = objects.add(pageTree);
  final resources = CosDictionary();
  if (scan) {
    // A white-backed scan covers the entire sheet, but only a small group of
    // its grayscale pixels have printed matter.
    final pixels = Uint8List(30 * 40)..fillRange(0, 30 * 40, 255);
    for (var y = 5; y < 9; y++) {
      for (var x = 10; x < 15; x++) {
        pixels[y * 30 + x] = 80;
      }
    }
    final image = objects.add(CosStream(
        CosDictionary({
          'Type': const CosName('XObject'),
          'Subtype': const CosName('Image'),
          'Width': const CosInteger(30),
          'Height': const CosInteger(40),
          'ColorSpace': const CosName('DeviceGray'),
          'BitsPerComponent': const CosInteger(8),
          'Length': CosInteger(pixels.length),
        }),
        pixels));
    resources['XObject'] = CosDictionary({'Scan': image});
  }
  final bytes = Uint8List.fromList(ascii.encode(content));
  final stream = objects.add(
      CosStream(CosDictionary({'Length': CosInteger(bytes.length)}), bytes));
  final page = objects.add(CosDictionary({
    'Type': const CosName('Page'),
    'Parent': tree,
    'MediaBox': _box(-20, -20, width + 20, height + 20),
    'CropBox': _box(0, 0, width, height),
    'Rotate': CosInteger(rotation),
    'Resources': resources,
    'Contents': stream,
    if (annots.isNotEmpty)
      'Annots': CosArray([for (final a in annots) objects.add(a)]),
  }));
  pageTree['Kids'] = CosArray([page]);
  pageTree['Count'] = const CosInteger(1);
  final root = objects
      .add(CosDictionary({'Type': const CosName('Catalog'), 'Pages': tree}));
  return PdfDocument.open(objects.build(root: root));
}

void main() {
  testWidgets('retains drawing, blue notes, stamp, ink and faint marks',
      (tester) async {
    await tester.runAsync(() async {
      final source = _page('0 g 50 490 370 240 re f\n'
          '0.99 g 520 535 8 8 re f\n');
      final setup = PdfEditor(source)
        ..addFreeText(
          0,
          const PdfRect(47, 410, 268, 459),
          'CHECK TERMINALS',
          color: 0x0011DD,
        )
        ..addStamp(0, const PdfRect(290, 411, 465, 460), 'CORRELATION COPY')
        ..addInk(0, [
          [(140, 481), (250, 470)]
        ]);
      final page = PdfDocument.open(setup.save()).page(0);
      final box = (await detectPdfPageContentBounds(page))!;
      expect(box.left, lessThan(47));
      expect(box.bottom, lessThan(410));
      expect(box.bottom, greaterThan(390));
      expect(box.right, greaterThan(528));
      expect(box.right, lessThan(550));
      expect(box.top, greaterThan(730));
    });
  });

  testWidgets('crops the white margins of a scan without resampling output',
      (tester) async {
    await tester.runAsync(() async {
      final source = _page('q 600 0 0 800 0 0 cm /Scan Do Q', scan: true);
      final page = source.page(0);
      final box = (await detectPdfPageContentBounds(page))!;
      expect(box.left, inInclusiveRange(160, 200));
      expect(box.right, inInclusiveRange(300, 345));
      expect(box.bottom, inInclusiveRange(580, 625));
      expect(box.top, inInclusiveRange(700, 740));
      final cropped = PdfDocument.open(
          (PdfEditor(source)..cropPagesToBounds({0: box})).save());
      expect(
          cropped.page(0).contentBytes(), orderedEquals(page.contentBytes()));
      expect(cropped.page(0).resources['XObject'], isNotNull);
    });
  });

  testWidgets('reports the same PDF coordinates at every page rotation',
      (tester) async {
    await tester.runAsync(() async {
      for (final rotation in [0, 90, 180, 270]) {
        final page =
            _page('0 g 70 130 230 345 re f', rotation: rotation).page(0);
        final box = (await detectPdfPageContentBounds(page, paddingPoints: 0))!;
        expect(box.left, closeTo(70, 1));
        expect(box.bottom, closeTo(130, 1));
        expect(box.right, closeTo(300, 1));
        expect(box.top, closeTo(475, 1));
      }
    });
  });

  testWidgets('does not propose a crop for blank or unsafely large pages',
      (tester) async {
    await tester.runAsync(() async {
      expect(await detectPdfPageContentBounds(_page('').page(0)), isNull);
      // Past 32768pt (8192 px at a quarter pixel per point) on an edge.
      final huge = _page('0 g 40 40 8 8 re f', width: 40000);
      expect(await detectPdfPageContentBounds(huge.page(0)), isNull);
    });
  });

  testWidgets('samples a long plot below one pixel per point', (tester) async {
    await tester.runAsync(() async {
      // A 0.1pt rule near the far end must survive the coarser sampling.
      final longPlot =
          _page('0 g 40 40 8 8 re f 11000 700 300 0.1 re f', width: 12000);
      final bounds = (await detectPdfPageContentBounds(longPlot.page(0)))!;
      expect(bounds.left, inInclusiveRange(25, 40));
      expect(bounds.bottom, inInclusiveRange(25, 40));
      expect(bounds.right, inInclusiveRange(11300, 11315));
      expect(bounds.top, inInclusiveRange(700.1, 715));
    });
  });

  testWidgets('a closed popup or link in the margin does not block the crop',
      (tester) async {
    await tester.runAsync(() async {
      CosDictionary annot(String subtype, PdfRect r) => CosDictionary({
            'Type': const CosName('Annot'),
            'Subtype': CosName(subtype),
            'Rect': _box(r.left.toInt(), r.bottom.toInt(), r.right.toInt(),
                r.top.toInt()),
          });
      final page = _page('0 g 200 300 100 100 re f', annots: [
        annot('Popup', const PdfRect(560, 700, 600, 790)),
        annot('Link', const PdfRect(10, 10, 60, 30)),
      ]);
      final bounds = (await detectPdfPageContentBounds(page.page(0)))!;
      expect(bounds.left, greaterThan(180));
      expect(bounds.bottom, greaterThan(280));
      expect(bounds.right, lessThan(320));
      expect(bounds.top, lessThan(420));
    });
  });
}
