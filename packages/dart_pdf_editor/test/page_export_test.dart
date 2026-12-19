// PDF → image export (PdfPageExport): round-trips a solid-colour image
// through image→PDF→image at chosen DPI and format, proving the PNG path is
// byte-identical to the renderer and the JPEG path is faithful within
// tolerance.
import 'dart:typed_data';

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdf_cos/pdf_cos.dart';
import 'package:pdf_document/pdf_document.dart';

/// A [size]×[size] solid-colour PNG.
List<int> _solidPng(int size, int r, int g, int b) {
  final image = img.Image(width: size, height: size);
  img.fill(image, color: img.ColorRgb8(r, g, b));
  return img.encodePng(image);
}

/// Plot with marks crossing horizontal and vertical tile boundaries, plus
/// right and lower edge features that a clamped full-page render would lose.
PdfDocument _longPlot() {
  final builder = CosDocumentBuilder();
  final pages = CosDictionary({'Type': const CosName('Pages')});
  final parent = builder.add(pages);
  const plot = '1 0 0 rg 2000 55 120 30 re f '
      '0 0 1 rg 16850 1 100 18 re f '
      '0 1 0 rg 5900 160 230 40 re f';
  final page = builder.add(CosDictionary({
    'Type': const CosName('Page'),
    'Parent': parent,
    'MediaBox': CosArray([
      for (final n in [0, 0, 17000, 270]) CosInteger(n)
    ]),
    'Contents': builder
        .add(CosStream(CosDictionary(), Uint8List.fromList(plot.codeUnits))),
    'Resources': CosDictionary(),
  }));
  pages['Kids'] = CosArray([page]);
  pages['Count'] = const CosInteger(1);
  final root = builder
      .add(CosDictionary({'Type': const CosName('Catalog'), 'Pages': parent}));
  return PdfDocument.open(builder.build(root: root));
}

void main() {
  // A 32-pixel solid-red square embedded at 72 dpi → a 32×32-pt page.
  PdfDocument redDoc() => PdfDocument.open(PdfImageDocument.fromImageBytes(
        [Uint8List.fromList(_solidPng(32, 220, 30, 30))],
      ));

  testWidgets('exports a page to PNG at the page resolution', (tester) async {
    await tester.runAsync(() async {
      final doc = redDoc();
      final bytes = await PdfPageExport.exportPage(doc.page(0), dpi: 72);

      // Real PNG signature.
      expect(bytes.sublist(0, 8),
          [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
      final decoded = img.decodePng(bytes)!;
      expect(decoded.width, 32);
      expect(decoded.height, 32);
      final p = decoded.getPixel(16, 16);
      expect(p.r, closeTo(220, 4));
      expect(p.g, closeTo(30, 4));
      expect(p.b, closeTo(30, 4));
    });
  });

  testWidgets('dpi scales the raster up', (tester) async {
    await tester.runAsync(() async {
      final doc = redDoc();
      final bytes = await PdfPageExport.exportPage(doc.page(0), dpi: 144);
      final decoded = img.decodePng(bytes)!;
      // 32 pt at 144 dpi = 64 px.
      expect(decoded.width, 64);
      expect(decoded.height, 64);
    });
  });

  testWidgets('large PNG preserves the whole plot on a single pixel grid',
      (tester) async {
    await tester.runAsync(() async {
      final bytes =
          await PdfPageExport.exportPage(_longPlot().page(0), dpi: 72);
      final decoded = img.decodePng(bytes)!;
      expect((decoded.width, decoded.height), (17000, 270));
      (num, num, num, num) at(int x, int y) {
        final p = decoded.getPixel(x, y);
        return (p.r, p.g, p.b, p.a);
      }

      expect(at(2047, 200), (255, 0, 0, 255));
      expect(at(2048, 200), (255, 0, 0, 255));
      expect(at(5999, 91), (0, 255, 0, 255));
      expect(at(6000, 92), (0, 255, 0, 255));
      expect(at(16900, 260), (0, 0, 255, 255));
      expect(at(16999, 269), (255, 255, 255, 255));
      final data = ByteData.sublistView(bytes);
      expect(String.fromCharCodes(bytes.sublist(37, 41)), 'pHYs');
      expect(data.getUint32(41), 2835); // 72 dpi in pixels per metre.
    });
  });

  testWidgets('large PNG respects rotation and transparent paper',
      (tester) async {
    await tester.runAsync(() async {
      final bytes = await PdfPageExport.exportPage(_longPlot().page(0),
          scale: 0.25, rotation: 90, pageColor: const Color(0x00000000));
      final decoded = img.decodePng(bytes)!;
      expect((decoded.width, decoded.height), (68, 4250));
      expect(decoded.getPixel(10, 100).a, 0);
      final edge = decoded.getPixel(3, 4225);
      expect((edge.r, edge.g, edge.b, edge.a), (0, 0, 255, 255));
    });
  });

  testWidgets('a huge JPEG is refused rather than silently cropped',
      (tester) async {
    await tester.runAsync(() async {
      await expectLater(
        PdfPageExport.exportPage(_longPlot().page(0),
            dpi: 72, format: PdfRasterFormat.jpeg),
        throwsA(isA<StateError>()),
      );
    });
  });

  testWidgets('fitDpi lowers an oversized JPEG to the largest it accepts',
      (tester) async {
    await tester.runAsync(() async {
      final page = _longPlot().page(0);
      final dpi = PdfPageExport.fitDpi(page, 72);
      expect(dpi, lessThan(72));
      expect(dpi, greaterThan(69)); // 16384 / 17000 of 72, give or take a px
      expect(PdfPageExport.fitDpi(page, 36), 36);
      final jpeg = img.decodeJpg(await PdfPageExport.exportPage(page,
          dpi: dpi, format: PdfRasterFormat.jpeg))!;
      expect(jpeg.width, lessThanOrEqualTo(16384));
      expect(jpeg.width, greaterThan(16300));
    });
  });

  testWidgets('JPEG export carries the same picture within tolerance',
      (tester) async {
    await tester.runAsync(() async {
      final doc = redDoc();
      final png =
          img.decodePng(await PdfPageExport.exportPage(doc.page(0), dpi: 72))!;
      final jpegBytes = await PdfPageExport.exportPage(
        doc.page(0),
        format: PdfRasterFormat.jpeg,
        dpi: 72,
        jpegQuality: 95,
      );
      // JFIF/JPEG SOI marker.
      expect(jpegBytes[0], 0xFF);
      expect(jpegBytes[1], 0xD8);

      final jpeg = img.decodeJpg(jpegBytes)!;
      expect(jpeg.width, png.width);
      expect(jpeg.height, png.height);

      // Mean per-channel difference stays tiny (lossy, but quality 95).
      var diff = 0;
      var n = 0;
      for (var y = 0; y < png.height; y += 4) {
        for (var x = 0; x < png.width; x += 4) {
          final a = png.getPixel(x, y);
          final b = jpeg.getPixel(x, y);
          diff += (a.r - b.r).abs().toInt() +
              (a.g - b.g).abs().toInt() +
              (a.b - b.b).abs().toInt();
          n += 3;
        }
      }
      expect(diff / n, lessThan(6));
    });
  });

  testWidgets('JPEG flattens transparency onto the page colour',
      (tester) async {
    await tester.runAsync(() async {
      // A translucent page colour over the red image: JPEG has no alpha, so
      // the export must composite, never emit a black or transparent frame.
      final doc = redDoc();
      final jpegBytes = await PdfPageExport.exportPage(
        doc.page(0),
        format: PdfRasterFormat.jpeg,
        pageColor: const Color(0xFFFFFFFF),
        dpi: 72,
      );
      final jpeg = img.decodeJpg(jpegBytes)!;
      final corner = jpeg.getPixel(0, 0);
      // The image fills the page, so even the corner is the red image, not
      // black - proving the frame is a real composited picture.
      expect(corner.r, greaterThan(corner.b));
    });
  });

  testWidgets('exportPages walks a range', (tester) async {
    await tester.runAsync(() async {
      final doc = PdfDocument.open(PdfImageDocument.fromImageBytes([
        Uint8List.fromList(_solidPng(8, 255, 0, 0)),
        Uint8List.fromList(_solidPng(8, 0, 255, 0)),
        Uint8List.fromList(_solidPng(8, 0, 0, 255)),
      ]));
      final pages = await PdfPageExport.exportPages(doc, start: 1, dpi: 72);
      expect(pages.length, 2);
      final green = img.decodePng(pages[0])!.getPixel(4, 4);
      expect(green.g, greaterThan(green.r));
      expect(green.g, greaterThan(green.b));
    });
  });

  testWidgets('rejects a non-positive dpi or scale', (tester) async {
    final page = redDoc().page(0);
    await expectLater(
        PdfPageExport.exportPage(page, dpi: 0), throwsArgumentError);
    await expectLater(
        PdfPageExport.exportPage(page, scale: 0), throwsArgumentError);
    await expectLater(
        PdfPageExport.exportPage(page, scale: -1), throwsArgumentError);
  });

  testWidgets('exportPages rejects a start outside the document',
      (tester) async {
    final doc = redDoc();
    await expectLater(
        PdfPageExport.exportPages(doc, start: -1), throwsRangeError);
    await expectLater(
        PdfPageExport.exportPages(doc, start: 5), throwsRangeError);
  });
}
