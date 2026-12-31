// A stroke thinner than one device pixel is floored at a solid pixel, but
// only *while* it is thinner than a pixel: a 0.72 pt CAD stroke must still
// grow to ~3 px at 4x instead of staying a 1 px hairline.
//
// Fixed-scale recordings (PdfRetainedScene, PdfPageRenderer.renderImage,
// tiles, detail patches) pass their real pixelRatio to CanvasPdfDevice and
// decide in a single draw (zero overlay overhead). Scale-free pictures
// (PdfPageRenderer.renderPicture without a target pixelRatio) keep the
// hairline overlay on the [thinStrokeTrueWidthMin, 1) band so one recorded
// picture still works at any replay scale.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_graphics/pdf_graphics.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';

const pageHeight = 792.0;

/// Assembles [bodies] (1-indexed, in order) into a one-page PDF with a correct
/// xref table - offsets are computed, never hand-written.
Uint8List _assemble(List<Uint8List> bodies) {
  final out = BytesBuilder()..add(ascii('%PDF-1.7\n'));
  final offsets = <int>[];
  for (var i = 0; i < bodies.length; i++) {
    offsets.add(out.length);
    out
      ..add(ascii('${i + 1} 0 obj\n'))
      ..add(bodies[i])
      ..add(ascii('\nendobj\n'));
  }
  final xrefOffset = out.length;
  final trailer = StringBuffer()
    ..write('xref\n0 ${bodies.length + 1}\n')
    ..write('0000000000 65535 f \n');
  for (final offset in offsets) {
    trailer.write('${offset.toString().padLeft(10, '0')} 00000 n \n');
  }
  trailer
    ..write('trailer\n<< /Size ${bodies.length + 1} /Root 1 0 R >>\n')
    ..write('startxref\n$xrefOffset\n%%EOF\n');
  out.add(ascii(trailer.toString()));
  return out.takeBytes();
}

Uint8List _page(String content) => _assemble([
      ascii('<< /Type /Catalog /Pages 2 0 R >>'),
      ascii('<< /Type /Pages /Kids [3 0 R] /Count 1 >>'),
      ascii('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] '
          '/Contents 4 0 R /Resources << /ExtGState << /GS1 << /CA 0.5 >> '
          '>> >> >>'),
      ascii('<< /Length ${content.length} >>\nstream\n$content\nendstream'),
    ]);

Future<(double, double)> _measureColumn(ui.Image image) async {
  final data = (await image.toByteData())!;
  final column = image.width ~/ 2;
  var peak = 0.0, total = 0.0;
  for (var row = 0; row < image.height; row++) {
    final ink =
        (255 - data.getUint8((row * image.width + column) * 4 + 1)) / 255;
    total += ink;
    if (ink > peak) peak = ink;
  }
  return (peak, total);
}

/// Scale-free path: record one picture with `PdfPageRenderer.renderPicture`
/// and replay it at every scale in [scales].
Future<List<(double, double)>> _pictureColumnInk(
    String content, double yBottom, double yTop, List<double> scales) async {
  final picture = await PdfPageRenderer.renderPicture(
      PdfDocument.open(_page(content)).page(0));
  final results = <(double, double)>[];
  for (final scale in scales) {
    final image = await PdfPageRenderer.rasterizeRegion(
        picture,
        Rect.fromLTRB(198, pageHeight - yTop, 202, pageHeight - yBottom),
        scale);
    results.add(await _measureColumn(image));
    image.dispose();
  }
  picture.dispose();
  return results;
}

/// Retained-scene fixed-scale path (tiles / detail patches / zoom settles).
Future<List<(double, double)>> _sceneColumnInk(
    String content, double yBottom, double yTop, List<double> scales) async {
  final scene =
      await PdfRetainedScene.record(PdfDocument.open(_page(content)).page(0));
  final results = <(double, double)>[];
  try {
    final region =
        Rect.fromLTRB(198, pageHeight - yTop, 202, pageHeight - yBottom);
    for (final scale in scales) {
      final image = await scene.rasterizeRegion(region, pixelRatio: scale);
      results.add(await _measureColumn(image));
      image.dispose();
    }
  } finally {
    scene.dispose();
  }
  return results;
}

void main() {
  group('fixed-scale retained scene (single draw, no overlay)', () {
    test('a sub-point stroke grows with the zoom', () async {
      final [(_, at1), (_, at2), (_, at4)] = await _sceneColumnInk(
          '0 G 0.72 w 100 400 m 300 400 l S', 396, 404, [1, 2, 4]);
      expect(at1, closeTo(1.0, 0.35), reason: 'floored at one device pixel');
      expect(at2, closeTo(1.44, 0.35), reason: '0.72 pt at 2x is ~1.44 px');
      expect(at4, closeTo(2.88, 0.4), reason: '0.72 pt at 4x is ~2.88 px');
    });

    test('zoomed out the stroke is still a solid device pixel', () async {
      for (final y in [400.0, 400.4, 400.8]) {
        final [(peak, total)] = await _sceneColumnInk(
            '0 G 0.72 w 100 $y m 300 $y l S', 390, 410, [1 / 3]);
        expect(peak, greaterThan(0.5),
            reason: 'at 1/3 px/pt the line must read as ink, not haze');
        expect(total, closeTo(1, 0.35));
      }
    });

    test('a zero-width stroke stays one device pixel at every zoom', () async {
      final results = await _sceneColumnInk(
          '0 G 0 w 100 400 m 300 400 l S', 396, 404, [1 / 3, 1, 4, 12]);
      for (final (peak, total) in results) {
        expect(peak, greaterThan(0.5));
        expect(total, closeTo(1, 0.35));
      }
    });

    test('parallel sub-point strokes fuse into a band zoomed in', () async {
      final runs = [
        for (var i = 0; i < 7; i++)
          '100 ${400 + i * 0.6} m 300 ${400 + i * 0.6} l',
      ].join(' ');
      final [(_, total)] =
          await _sceneColumnInk('0 G 0.72 w $runs S', 396, 408, [4]);
      expect(total, closeTo(17.3, 1));
    });

    test('a dashed sub-point stroke grows too', () async {
      final [(_, total)] = await _sceneColumnInk(
          '0 G 0.72 w [400 10] 0 d 100 400 m 300 400 l S', 396, 404, [4]);
      expect(total, closeTo(2.88, 0.4));
    });

    test('a translucent thin stroke grows cleanly without double-alpha',
        () async {
      final [(_, total)] = await _sceneColumnInk(
          '/GS1 gs 0 G 0.72 w 100 400 m 300 400 l S', 396, 404, [4]);
      // 0.5 alpha * 2.88 px = ~1.44 total ink
      expect(total, closeTo(1.44, 0.3));
    });

    test('a very thin stroke stays hairline until zoom passes 1 px', () async {
      // 0.12 pt is < 1 px at 1x and 4x, and 1.44 px at 12x
      final [(_, at1), (_, at4), (_, at12)] = await _sceneColumnInk(
          '0 G 0.12 w 100 400 m 300 400 l S', 396, 404, [1, 4, 12]);
      expect(at1, closeTo(1, 0.35));
      expect(at4, closeTo(1, 0.35));
      expect(at12, closeTo(1.44, 0.35));
    });

    test('renderImage respects pixelRatio for sub-point strokes', () async {
      final page =
          PdfDocument.open(_page('0 G 0.72 w 100 400 m 300 400 l S')).page(0);
      final img4 = await PdfPageRenderer.renderImage(page, pixelRatio: 4);
      try {
        final data = (await img4.toByteData())!;
        final col = (200 * 4).round();
        final yStart = ((pageHeight - 404) * 4).round();
        final yEnd = ((pageHeight - 396) * 4).round();
        var total = 0.0;
        for (var row = yStart; row < yEnd; row++) {
          total +=
              (255 - data.getUint8((row * img4.width + col) * 4 + 1)) / 255;
        }
        expect(total, closeTo(2.88, 0.4));
      } finally {
        img4.dispose();
      }
    });

    test('layer-scaled replay with matching devicePixelRatio matches rasterize',
        () async {
      final page =
          PdfDocument.open(_page('0 G 0.72 w 100 400 m 300 400 l S')).page(0);
      final scene = await PdfRetainedScene.record(page);
      addTearDown(scene.dispose);
      for (final ratio in [0.5, 1.0, 2.0, 4.0]) {
        final flat = await scene.rasterize(pixelRatio: ratio);
        final pic = scene.replay(pixelRatio: 1, devicePixelRatio: ratio);
        final layered =
            await PdfPageRenderer.rasterizeViaLayer(pic, scene.pageSize, ratio);
        try {
          final a = (await flat.toByteData(format: ui.ImageByteFormat.rawRgba))!
              .buffer
              .asUint8List();
          final b =
              (await layered.toByteData(format: ui.ImageByteFormat.rawRgba))!
                  .buffer
                  .asUint8List();
          expect(b, a, reason: 'byte mismatch at ratio $ratio');
        } finally {
          flat.dispose();
          layered.dispose();
          pic.dispose();
        }
      }
    });

    test('tiled cell picture cache isolates distinct pixelRatios', () async {
      final cellCommands = <PdfRenderCommand>[
        const PdfStrokePathCommand(
          PdfPath([PdfMoveTo(0, 5), PdfLineTo(10, 5)]),
          PdfColor.black,
          PdfStroke(width: 0.72),
          1,
        ),
      ];
      final cmd = PdfDrawTiledCellCommand(
        cellCommands,
        Float64List.fromList([195]),
        Float64List.fromList([395]),
      );
      final page = PdfDocument.open(_page('')).page(0);
      final scene = await PdfRetainedScene.fromCommands(page, [cmd]);
      addTearDown(scene.dispose);
      final region =
          Rect.fromLTRB(198, pageHeight - 404, 202, pageHeight - 396);
      final img1 = await scene.rasterizeRegion(region, pixelRatio: 1);
      final img4 = await scene.rasterizeRegion(region, pixelRatio: 4);
      try {
        final (_, total1) = await _measureColumn(img1);
        final (_, total4) = await _measureColumn(img4);
        expect(total1, closeTo(1.0, 0.35));
        expect(total4, closeTo(2.88, 0.4));
      } finally {
        img1.dispose();
        img4.dispose();
      }
    });

    testWidgets(
        'direct-picture PdfPageView refreshes strokes when zoom crosses 1 px',
        (tester) async {
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetDevicePixelRatio);
      final oldDirect = PdfPageView.directPicturePresentation;
      PdfPageView.directPicturePresentation = true;
      addTearDown(() => PdfPageView.directPicturePresentation = oldDirect);

      final page =
          PdfDocument.open(_page('0 G 0.72 w 100 400 m 300 400 l S')).page(0);

      Widget buildAt(double scale) => Center(
            child: SizedBox(
              width: 612,
              child: PdfPageView(page: page, scale: scale),
            ),
          );

      await tester.pumpWidget(buildAt(1));
      for (var i = 0; i < 100; i++) {
        await tester.pump();
        if (find
            .byKey(const ValueKey('pdf-page-direct-picture'))
            .evaluate()
            .isNotEmpty) {
          break;
        }
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }

      CustomPaint directPaint() => tester.widget<CustomPaint>(
          find.byKey(const ValueKey('pdf-page-direct-picture')));
      final painterAt1 = directPaint().painter!;

      await tester.pumpWidget(buildAt(4));
      for (var i = 0; i < 100; i++) {
        await tester.pump();
        if (!identical(directPaint().painter, painterAt1)) break;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }

      expect(identical(directPaint().painter, painterAt1), isFalse,
          reason:
              '0.72 pt crosses 1 device pixel between 1x and 4x, so the direct picture must re-replay');
    });
  });

  group('scale-free renderPicture (single picture replayed at any zoom)', () {
    test('a sub-point stroke grows with the zoom from one recorded picture',
        () async {
      final [(_, at1), (_, at4)] = await _pictureColumnInk(
          '0 G 0.72 w 100 400 m 300 400 l S', 396, 404, [1, 4]);
      expect(at4, closeTo(2.88, 0.4), reason: '0.72 pt at 4 px/pt is ~2.9 px');
      expect(at1, inInclusiveRange(0.85, 1.5),
          reason: 'floored at one device pixel');
    });

    test('zoomed out the stroke is still a solid device pixel', () async {
      for (final y in [400.0, 400.4, 400.8]) {
        final [(peak, total)] = await _pictureColumnInk(
            '0 G 0.72 w 100 $y m 300 $y l S', 390, 410, [1 / 3]);
        expect(peak, greaterThan(0.5),
            reason: 'at 1/3 px/pt the line must read as ink, not haze');
        expect(total, closeTo(1, 0.35));
      }
    });

    test('a zero-width stroke stays one device pixel at every zoom', () async {
      final results = await _pictureColumnInk(
          '0 G 0 w 100 400 m 300 400 l S', 396, 404, [1, 4]);
      for (final (peak, total) in results) {
        expect(peak, greaterThan(0.5));
        expect(total, closeTo(1, 0.35));
      }
    });

    test('parallel sub-point strokes fuse into a band zoomed in', () async {
      final runs = [
        for (var i = 0; i < 7; i++)
          '100 ${400 + i * 0.6} m 300 ${400 + i * 0.6} l',
      ].join(' ');
      final [(_, total)] =
          await _pictureColumnInk('0 G 0.72 w $runs S', 396, 408, [4]);
      expect(total, closeTo(17.3, 1));
    });

    test('a dashed sub-point stroke grows too', () async {
      final [(_, total)] = await _pictureColumnInk(
          '0 G 0.72 w [400 10] 0 d 100 400 m 300 400 l S', 396, 404, [4]);
      expect(total, closeTo(2.88, 0.4));
    });

    test('a translucent thin stroke keeps the plain hairline', () async {
      final [(_, total)] = await _pictureColumnInk(
          '/GS1 gs 0 G 0.72 w 100 400 m 300 400 l S', 396, 404, [4]);
      expect(total, closeTo(0.5, 0.2));
    });

    test('a stroke under the true-width band stays a plain hairline', () async {
      final results = await _pictureColumnInk(
          '0 G 0.12 w 100 400 m 300 400 l S', 396, 404, [1, 4]);
      for (final (peak, total) in results) {
        expect(peak, greaterThan(0.5));
        expect(total, closeTo(1, 0.35));
      }
    });

    test('the band starts at thinStrokeTrueWidthMin', () async {
      final [(_, total)] = await _pictureColumnInk(
          '0 G 0.3 w 100 400.125 m 300 400.125 l S', 396, 404, [4]);
      expect(total, closeTo(1.2, 0.3));
    });
  });
}
