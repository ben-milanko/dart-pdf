import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image/image.dart' as img;
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_cos/pdf_cos.dart';
import 'package:dart_pdf_editor/src/canvas_device.dart';
import 'package:dart_pdf_editor/src/image_decoder.dart';
import 'package:dart_pdf_editor/src/image_readback.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:pdf_graphics/pdf_graphics.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';

Future<Uint8List> pixelsOf(ui.Image image) async {
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  return data!.buffer.asUint8List();
}

Future<ui.Image> solidGrayImage(int width, int height) {
  final pixels = Uint8List(width * height * 4);
  for (var i = 0; i < pixels.length; i += 4) {
    pixels[i] = pixels[i + 1] = pixels[i + 2] = 128;
    pixels[i + 3] = 255;
  }
  final completer = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    pixels,
    width,
    height,
    ui.PixelFormat.rgba8888,
    completer.complete,
  );
  return completer.future;
}

/// Wraps a stream the way the interpreter hands images to the decoder.
PdfImageRequest req(CosStream stream) =>
    PdfImageRequest(stream: stream, transform: PdfMatrix.identity);

void main() {
  late CosDocument cos;

  setUp(() => cos = CosDocument.open(buildClassicPdf()));
  tearDown(() => debugAppleJpxDecoder = null);

  test('inline image key survives the worker-pixel handoff', () {
    final stream = CosStream(
      CosDictionary({
        'Width': const CosInteger(1),
        'Height': const CosInteger(1),
      }),
      Uint8List.fromList([0]),
    );
    final request = PdfImageRequest(
      stream: stream,
      transform: PdfMatrix.identity,
      isInline: true,
      decoded: PdfDecodedPixels(Uint8List.fromList([255, 0, 0, 255]), 1, 1),
    );
    final before = pdfImageKey(request);

    request.releaseDecodedPixels();

    expect(request.decoded, isNull);
    expect(request.decodedWidth, 1);
    expect(request.decodedHeight, 1);
    expect(pdfImageKey(request), before);
  });

  testWidgets('a released worker image is found at the size it was cached at',
      (tester) async {
    await tester.runAsync(() async {
      // A worker sizes an image by its own budget (2x2 here), then the scene
      // uploads the pixels and releases them. A command buffer kept in the
      // record cache is replayed later with a different local cap: it must
      // draw the live image, not decode the 8x8 source again.
      final stream = CosStream(
        CosDictionary({
          'Width': const CosInteger(8),
          'Height': const CosInteger(8),
          'BitsPerComponent': const CosInteger(8),
          'ColorSpace': const CosName('DeviceGray'),
        }),
        Uint8List(64),
      );
      final request = PdfImageRequest(
        stream: stream,
        transform: const PdfMatrix(4, 0, 0, 4, 0, 0),
        decoded: PdfDecodedPixels(
            Uint8List.fromList([
              for (var i = 0; i < 4; i++) ...[255, 0, 0, 255]
            ]),
            2,
            2),
      );
      final cache = PdfImageCache();
      addTearDown(cache.dispose);
      await decodeImages(cos, [request], cache: cache, maxImagePixelRatio: 1);
      request.releaseDecodedPixels();

      final again = await decodeImages(cos, [request],
          cache: cache, maxImagePixelRatio: 1);
      expect(cache.debugHits, 1);
      final image = again[pdfImageKey(request)]!;
      expect((image.width, image.height), (2, 2));
      expect((await pixelsOf(image)).take(4), [255, 0, 0, 255]);

      // Evicted since: decoded here, but still at the worker's size.
      cache.clear();
      final redecoded = await decodeImages(cos, [request],
          cache: cache, maxImagePixelRatio: 1);
      final fresh = redecoded[pdfImageKey(request)]!;
      expect((fresh.width, fresh.height), (2, 2));
      expect((await pixelsOf(fresh)).take(4), [0, 0, 0, 255]);
    });
  });

  testWidgets('stencil masks decode to alpha coverage', (tester) async {
    await tester.runAsync(() async {
      final stencil = CosStream(
        CosDictionary({
          'Subtype': const CosName('Image'),
          'ImageMask': const CosBoolean(true),
          'Width': const CosInteger(2),
          'Height': const CosInteger(1),
          'BitsPerComponent': const CosInteger(1),
        }),
        // bits: 0 (paint), 1 (skip)
        Uint8List.fromList([0x40]),
      );
      final images = await decodeImages(cos, [req(stencil)]);
      final pixels = await pixelsOf(images[stencil]!);
      expect(pixels[3], 255); // first pixel painted
      expect(pixels[7], 0); // second pixel transparent
    });
  });

  testWidgets('stencil /Decode [1 0] inverts polarity', (tester) async {
    await tester.runAsync(() async {
      final stencil = CosStream(
        CosDictionary({
          'ImageMask': const CosBoolean(true),
          'Width': const CosInteger(2),
          'Height': const CosInteger(1),
          'BitsPerComponent': const CosInteger(1),
          'Decode': CosArray([const CosInteger(1), const CosInteger(0)]),
        }),
        Uint8List.fromList([0x40]),
      );
      final images = await decodeImages(cos, [req(stencil)]);
      final pixels = await pixelsOf(images[stencil]!);
      expect(pixels[3], 0);
      expect(pixels[7], 255);
    });
  });

  testWidgets('SMask samples become the alpha channel', (tester) async {
    await tester.runAsync(() async {
      final smask = CosStream(
        CosDictionary({
          'Width': const CosInteger(2),
          'Height': const CosInteger(1),
          'BitsPerComponent': const CosInteger(8),
          'ColorSpace': const CosName('DeviceGray'),
        }),
        Uint8List.fromList([255, 0]),
      );
      final image = CosStream(
        CosDictionary({
          'Width': const CosInteger(2),
          'Height': const CosInteger(1),
          'BitsPerComponent': const CosInteger(8),
          'ColorSpace': const CosName('DeviceRGB'),
          'SMask': smask,
        }),
        Uint8List.fromList([255, 0, 0, 0, 255, 0]),
      );
      final images = await decodeImages(cos, [req(image)]);
      final pixels = await pixelsOf(images[image]!);
      expect(pixels.sublist(0, 4), [255, 0, 0, 255]); // opaque red
      expect(pixels[7], 0); // green pixel fully masked out
    });
  });

  testWidgets('a DCT soft mask is composited through luminance alpha',
      (tester) async {
    await tester.runAsync(() async {
      const width = 16;
      final gray = img.Image(width: width, height: 1);
      for (final pixel in gray) {
        final value = pixel.x < width ~/ 2 ? 255 : 0;
        pixel
          ..r = value
          ..g = value
          ..b = value;
      }
      final jpeg = Uint8List.fromList(img.encodeJpg(gray, quality: 100));
      final smask = CosStream(
        CosDictionary({
          'Width': const CosInteger(width),
          'Height': const CosInteger(1),
          'BitsPerComponent': const CosInteger(8),
          'ColorSpace': const CosName('DeviceGray'),
          'Filter': const CosName('DCTDecode'),
        }),
        jpeg,
      );
      final image = CosStream(
        CosDictionary({
          'Width': const CosInteger(width),
          'Height': const CosInteger(1),
          'BitsPerComponent': const CosInteger(8),
          'ColorSpace': const CosName('DeviceRGB'),
          'SMask': smask,
        }),
        Uint8List.fromList([
          for (var i = 0; i < width; i++) ...[255, 0, 0],
        ]),
      );

      final request = req(image);
      final images = await decodeImages(
        cos,
        [request],
        maxImagePixelRatio: 4,
        imageDecodeHeadroom: 1,
      );
      expect(images[image]!.width, 4,
          reason: 'the composite must retain the display-resolution cap');
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder)..scale(4, 1);
      CanvasPdfDevice(canvas, images: images).drawImage(request);
      final picture = recorder.endRecording();
      final rendered = await picture.toImage(4, 1);
      final pixels = await pixelsOf(rendered);
      expect(pixels[0 * 4 + 3], greaterThan(240));
      expect(pixels[3 * 4 + 3], lessThan(15));
      rendered.dispose();
      picture.dispose();
      for (final image in images.values) {
        disposePdfDecodedImage(image);
      }
    });
  });

  // LibreOffice exports a transparent PNG as a DCT colour base under a soft
  // mask written with /Decode [1 0]: sample 0 is opaque. Reading the samples
  // raw painted each icon as its matte with the artwork punched out.
  for (final dctMask in [false, true]) {
    testWidgets(
        'an inverted /SMask (/Decode [1 0]) under a JPEG base '
        '(DCT mask: $dctMask)', (tester) async {
      await tester.runAsync(() async {
        // Left half sample 0 (opaque once inverted), right half 255.
        final samples = Uint8List.fromList([
          for (var y = 0; y < 8; y++)
            for (var x = 0; x < 8; x++) x < 4 ? 0 : 255,
        ]);
        final CosStream smask;
        if (dctMask) {
          final gray = img.Image(width: 8, height: 8);
          for (final pixel in gray) {
            final value = samples[pixel.y * 8 + pixel.x];
            pixel
              ..r = value
              ..g = value
              ..b = value;
          }
          smask = CosStream(
            CosDictionary({
              'Width': const CosInteger(8),
              'Height': const CosInteger(8),
              'BitsPerComponent': const CosInteger(8),
              'ColorSpace': const CosName('DeviceGray'),
              'Filter': const CosName('DCTDecode'),
              'Decode': CosArray([const CosInteger(1), const CosInteger(0)]),
            }),
            Uint8List.fromList(img.encodeJpg(gray, quality: 100)),
          );
        } else {
          smask = CosStream(
            CosDictionary({
              'Width': const CosInteger(8),
              'Height': const CosInteger(8),
              'BitsPerComponent': const CosInteger(8),
              'ColorSpace': const CosName('DeviceGray'),
              'Decode': CosArray([const CosInteger(1), const CosInteger(0)]),
            }),
            samples,
          );
        }
        final image = CosStream(
          CosDictionary({
            'Width': const CosInteger(8),
            'Height': const CosInteger(8),
            'BitsPerComponent': const CosInteger(8),
            'ColorSpace': const CosName('DeviceRGB'),
            'Filter': const CosName('DCTDecode'),
            'SMask': smask,
          }),
          buildTestJpeg(),
        );
        final request = req(image);
        final images = await decodeImages(cos, [request]);
        // Draw it, so a mask kept as a GPU companion is judged too.
        final recorder = ui.PictureRecorder();
        CanvasPdfDevice(ui.Canvas(recorder)..scale(8, 8), images: images)
            .drawImage(request);
        final picture = recorder.endRecording();
        final rendered = await picture.toImage(8, 8);
        final pixels = await pixelsOf(rendered);
        for (var y = 1; y < 7; y++) {
          expect(pixels[(y * 8 + 1) * 4 + 3], greaterThan(240),
              reason: 'row $y left half is opaque');
          expect(pixels[(y * 8 + 6) * 4 + 3], lessThan(15),
              reason: 'row $y right half is transparent');
        }
        rendered.dispose();
        picture.dispose();
        for (final image in images.values) {
          disposePdfDecodedImage(image);
        }
      });
    });
  }

  testWidgets('an accelerated grayscale DCT mask stays on the GPU path',
      (tester) async {
    pdfDctGrayDecoder = (
      _, {
      int? targetWidth,
      int? targetHeight,
    }) =>
        PdfDctGraySamples(Uint8List.fromList([255, 0]), 2, 1);
    addTearDown(() => pdfDctGrayDecoder = null);

    await tester.runAsync(() async {
      final smask = CosStream(
        CosDictionary({
          'Width': const CosInteger(2),
          'Height': const CosInteger(1),
          'BitsPerComponent': const CosInteger(8),
          'ColorSpace': const CosName('DeviceGray'),
          'Filter': const CosName('DCTDecode'),
        }),
        Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]),
      );
      final stream = CosStream(
        CosDictionary({
          'Width': const CosInteger(2),
          'Height': const CosInteger(1),
          'BitsPerComponent': const CosInteger(8),
          'ColorSpace': const CosName('DeviceRGB'),
          'SMask': smask,
        }),
        Uint8List.fromList([255, 0, 0, 255, 0, 0]),
      );
      final request = req(stream);
      final decoded = (await decodeImages(cos, [request]))[stream]!;
      expect(pdfGpuSoftMaskOf(decoded), isNotNull);

      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder)..scale(2, 1);
      CanvasPdfDevice(canvas, images: {stream: decoded}).drawImage(request);
      final picture = recorder.endRecording();
      final rendered = await picture.toImage(2, 1);
      final pixels = await pixelsOf(rendered);
      expect(pixels[3], greaterThan(240));
      expect(pixels[7], lessThan(15));

      rendered.dispose();
      picture.dispose();
      disposePdfDecodedImage(decoded);
    });
  });

  testWidgets('a cached DCT soft mask survives clone and master eviction',
      (tester) async {
    await tester.runAsync(() async {
      const width = 16;
      final gray = img.Image(width: width, height: 1);
      for (final pixel in gray) {
        final value = pixel.x < width ~/ 2 ? 255 : 0;
        pixel
          ..r = value
          ..g = value
          ..b = value;
      }
      final smask = CosStream(
        CosDictionary({
          'Width': const CosInteger(width),
          'Height': const CosInteger(1),
          'BitsPerComponent': const CosInteger(8),
          'ColorSpace': const CosName('DeviceGray'),
          'Filter': const CosName('DCTDecode'),
        }),
        Uint8List.fromList(img.encodeJpg(gray, quality: 100)),
      );
      final stream = CosStream(
        CosDictionary({
          'Width': const CosInteger(width),
          'Height': const CosInteger(1),
          'BitsPerComponent': const CosInteger(8),
          'ColorSpace': const CosName('DeviceRGB'),
          'SMask': smask,
        }),
        Uint8List.fromList([
          for (var i = 0; i < width; i++) ...[255, 0, 0],
        ]),
      );
      final request = req(stream);
      final cache = PdfImageCache();
      final first = (await decodeImages(cos, [request], cache: cache))[stream]!;
      expect(pdfGpuSoftMaskOf(first), isNotNull);
      expect(cache.bytes, width * 1 * 4 * 2,
          reason: 'the cache budget must count the base and mask surfaces');
      disposePdfDecodedImage(first);

      final clone = (await decodeImages(cos, [request], cache: cache))[stream]!;
      expect(pdfGpuSoftMaskOf(clone), isNotNull,
          reason: 'a cache hit must clone the companion mask too');
      cache.clear();
      expect(cache.bytes, 0);

      // Clearing the cached masters must not pull either surface out from
      // under the outstanding clone that a page picture is about to record.
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder)..scale(width.toDouble(), 1);
      CanvasPdfDevice(canvas, images: {stream: clone}).drawImage(request);
      final picture = recorder.endRecording();
      final rendered = await picture.toImage(width, 1);
      final pixels = await pixelsOf(rendered);
      expect(pixels[3], greaterThan(240));
      expect(pixels[(width - 1) * 4 + 3], lessThan(15));

      rendered.dispose();
      picture.dispose();
      disposePdfDecodedImage(clone);
      cache.dispose();
    });
  });

  testWidgets('DCT soft masks can be materialized for raw-image consumers',
      (tester) async {
    await tester.runAsync(() async {
      const width = 16;
      final gray = img.Image(width: width, height: 1);
      for (final pixel in gray) {
        final value = pixel.x < width ~/ 2 ? 255 : 0;
        pixel
          ..r = value
          ..g = value
          ..b = value;
      }
      final smask = CosStream(
        CosDictionary({
          'Width': const CosInteger(width),
          'Height': const CosInteger(1),
          'BitsPerComponent': const CosInteger(8),
          'ColorSpace': const CosName('DeviceGray'),
          'Filter': const CosName('DCTDecode'),
        }),
        Uint8List.fromList(img.encodeJpg(gray, quality: 100)),
      );
      final stream = CosStream(
        CosDictionary({
          'Width': const CosInteger(width),
          'Height': const CosInteger(1),
          'BitsPerComponent': const CosInteger(8),
          'ColorSpace': const CosName('DeviceRGB'),
          'SMask': smask,
        }),
        Uint8List.fromList([
          for (var i = 0; i < width; i++) ...[255, 0, 0],
        ]),
      );
      final decoded = (await decodeImages(
        cos,
        [req(stream)],
        deferSimpleDctSoftMasks: false,
      ))[stream]!;
      expect(pdfGpuSoftMaskOf(decoded), isNull);
      final pixels = await pixelsOf(decoded);
      expect(pixels[3], greaterThan(240));
      expect(pixels[(width - 1) * 4 + 3], lessThan(15));
      disposePdfDecodedImage(decoded);
    });
  });

  testWidgets('SMask resamples when dimensions differ', (tester) async {
    await tester.runAsync(() async {
      final smask = CosStream(
        CosDictionary({
          'Width': const CosInteger(1),
          'Height': const CosInteger(1),
          'BitsPerComponent': const CosInteger(8),
        }),
        Uint8List.fromList([128]),
      );
      final image = CosStream(
        CosDictionary({
          'Width': const CosInteger(2),
          'Height': const CosInteger(2),
          'BitsPerComponent': const CosInteger(8),
          'ColorSpace': const CosName('DeviceGray'),
          'SMask': smask,
        }),
        Uint8List.fromList([10, 20, 30, 40]),
      );
      final images = await decodeImages(cos, [req(image)]);
      final pixels = await pixelsOf(images[image]!);
      for (var i = 0; i < 4; i++) {
        expect(pixels[i * 4 + 3], 128);
      }
    });
  });

  testWidgets('a higher-res /Mask stencil keeps its resolution (issue4246)',
      (tester) async {
    await tester.runAsync(() async {
      // A tiny colour image carrying its detail in a much larger stencil - the
      // mask must NOT be crushed down to the base grid (that produced blocky
      // letters). Base 1x1 red, mask 4x1 paint/skip/paint/skip.
      final mask = CosStream(
        CosDictionary({
          'ImageMask': const CosBoolean(true),
          'Width': const CosInteger(4),
          'Height': const CosInteger(1),
          'BitsPerComponent': const CosInteger(1),
        }),
        // bits 0,1,0,1 -> paint,skip,paint,skip
        Uint8List.fromList([0x50]),
      );
      final image = CosStream(
        CosDictionary({
          'Width': const CosInteger(1),
          'Height': const CosInteger(1),
          'BitsPerComponent': const CosInteger(8),
          'ColorSpace': const CosName('DeviceRGB'),
          'Mask': mask,
        }),
        Uint8List.fromList([255, 0, 0]),
      );
      final images = await decodeImages(cos, [req(image)]);
      final decoded = images[image]!;
      // Output is built at the MASK's resolution, not the 1x1 base.
      expect(decoded.width, 4);
      expect(decoded.height, 1);
      final pixels = await pixelsOf(decoded);
      expect(pixels.sublist(0, 4), [255, 0, 0, 255]); // crisp painted red
      expect(pixels.sublist(4, 8), [0, 0, 0, 0]); // crisp cutout
      expect(pixels.sublist(8, 12), [255, 0, 0, 255]);
      expect(pixels.sublist(12, 16), [0, 0, 0, 0]);
    });
  });

  testWidgets(
      'Apple JPX codec preserves and antialiases a higher-res MRC stencil',
      (tester) async {
    final calls = <(int?, int?, bool)>[];
    debugAppleJpxDecoder = (
      bytes, {
      targetWidth,
      targetHeight,
      required allowUpscaling,
    }) async {
      expect(bytes, grayJpxCodestream);
      calls.add((targetWidth, targetHeight, allowUpscaling));
      return solidGrayImage(targetWidth ?? 16, targetHeight ?? 16);
    };
    await tester.runAsync(() async {
      const maskWidth = 32;
      const height = 16;
      final mask = CosStream(
        CosDictionary({
          'ImageMask': const CosBoolean(true),
          'Width': const CosInteger(maskWidth),
          'Height': const CosInteger(height),
          'BitsPerComponent': const CosInteger(1),
        }),
        Uint8List.fromList(List.filled(height * 4, 0x55)),
      );
      final stream = CosStream(
        CosDictionary({
          'Width': const CosInteger(16),
          'Height': const CosInteger(height),
          'BitsPerComponent': const CosInteger(8),
          'ColorSpace': const CosName('DeviceGray'),
          'Filter': const CosName('JPXDecode'),
          'Mask': mask,
        }),
        grayJpxCodestream,
      );

      // Without a display cap, the colour plane is promoted to the stencil's
      // native resolution instead of flattening its 300-DPI detail to the
      // scanner's lower-resolution colour grid.
      final full = (await decodeImages(cos, [req(stream)]))[stream]!;
      expect((full.width, full.height), (maskWidth, height));
      expect(pdfGpuSoftMaskOf(full), isNotNull);
      disposePdfDecodedImage(full);

      // At a 16px display footprint every adjacent paint/skip pair becomes a
      // half-covered edge. The companion mask must upload coverage as opaque
      // grayscale: storing it in both RGB and alpha makes the canvas colour
      // filter unpremultiply every partial sample back to fully opaque.
      final request = PdfImageRequest(
        stream: stream,
        transform: const PdfMatrix(16, 0, 0, 16, 0, 0),
      );
      final decoded = (await decodeImages(
        cos,
        [request],
        maxImagePixelRatio: 1,
        imageDecodeHeadroom: 1,
      ))[stream]!;
      expect((decoded.width, decoded.height), (16, height));
      expect(pdfGpuSoftMaskOf(decoded), isNotNull);

      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      CanvasPdfDevice(canvas, images: {stream: decoded}).drawImage(request);
      final picture = recorder.endRecording();
      final rendered = await picture.toImage(16, height);
      final pixels = await pixelsOf(rendered);
      for (var i = 3; i < pixels.length; i += 4) {
        expect(pixels[i], inInclusiveRange(120, 135));
      }

      rendered.dispose();
      picture.dispose();
      disposePdfDecodedImage(decoded);
    });
    expect(calls, [(32, 16, true), (16, 16, true)]);
  });

  testWidgets('/Decode [1 0] inverts gray samples', (tester) async {
    await tester.runAsync(() async {
      final image = CosStream(
        CosDictionary({
          'Width': const CosInteger(2),
          'Height': const CosInteger(1),
          'BitsPerComponent': const CosInteger(8),
          'ColorSpace': const CosName('DeviceGray'),
          'Decode': CosArray([const CosInteger(1), const CosInteger(0)]),
        }),
        Uint8List.fromList([0, 200]),
      );
      final images = await decodeImages(cos, [req(image)]);
      final pixels = await pixelsOf(images[image]!);
      expect(pixels[0], 255); // 0 inverted
      expect(pixels[4], 55); // 200 inverted
    });
  });

  testWidgets('/Decode inverts 1-bit gray polarity', (tester) async {
    await tester.runAsync(() async {
      final image = CosStream(
        CosDictionary({
          'Width': const CosInteger(2),
          'Height': const CosInteger(1),
          'BitsPerComponent': const CosInteger(1),
          'ColorSpace': const CosName('DeviceGray'),
          'Decode': CosArray([const CosInteger(1), const CosInteger(0)]),
        }),
        Uint8List.fromList([0x40]), // bits: 0, 1
      );
      final images = await decodeImages(cos, [req(image)]);
      final pixels = await pixelsOf(images[image]!);
      expect(pixels[0], 255); // bit 0 → decode min 1 → white
      expect(pixels[4], 0); // bit 1 → decode max 0 → black
    });
  });

  testWidgets('color-key /Mask ranges knock samples transparent',
      (tester) async {
    await tester.runAsync(() async {
      final image = CosStream(
        CosDictionary({
          'Width': const CosInteger(2),
          'Height': const CosInteger(1),
          'BitsPerComponent': const CosInteger(8),
          'ColorSpace': const CosName('DeviceRGB'),
          // green-screen: kill pure green
          'Mask': CosArray([
            const CosInteger(0), const CosInteger(5), //
            const CosInteger(250), const CosInteger(255),
            const CosInteger(0), const CosInteger(5),
          ]),
        }),
        Uint8List.fromList([0, 255, 0, 200, 30, 40]),
      );
      final images = await decodeImages(cos, [req(image)]);
      final pixels = await pixelsOf(images[image]!);
      expect(pixels[3], 0); // green pixel keyed out
      expect(pixels[7], 255); // other pixel opaque
      expect(pixels.sublist(4, 7), [200, 30, 40]);
    });
  });

  testWidgets('an explicit /Mask stencil stream hides 1-samples',
      (tester) async {
    await tester.runAsync(() async {
      final mask = CosStream(
        CosDictionary({
          'Width': const CosInteger(2),
          'Height': const CosInteger(1),
          'BitsPerComponent': const CosInteger(1),
          'ImageMask': const CosBoolean(true),
        }),
        Uint8List.fromList([0x80]), // bits: 1 (mask out), 0 (keep)
      );
      final image = CosStream(
        CosDictionary({
          'Width': const CosInteger(2),
          'Height': const CosInteger(1),
          'BitsPerComponent': const CosInteger(8),
          'ColorSpace': const CosName('DeviceGray'),
          'Mask': mask,
        }),
        Uint8List.fromList([100, 100]),
      );
      final images = await decodeImages(cos, [req(image)]);
      final pixels = await pixelsOf(images[image]!);
      expect(pixels[3], 0);
      expect(pixels[7], 255);
    });
  });

  testWidgets('masked-out pixels premultiply to transparent black',
      (tester) async {
    await tester.runAsync(() async {
      // a white image whose SMask hides the first pixel: rgba8888 is
      // premultiplied, so (255,255,255,0) would composite as additive
      // white instead of disappearing
      final smask = CosStream(
        CosDictionary({
          'Width': const CosInteger(2),
          'Height': const CosInteger(1),
          'BitsPerComponent': const CosInteger(8),
        }),
        Uint8List.fromList([0, 255]),
      );
      final image = CosStream(
        CosDictionary({
          'Width': const CosInteger(2),
          'Height': const CosInteger(1),
          'BitsPerComponent': const CosInteger(8),
          'ColorSpace': const CosName('DeviceRGB'),
          'SMask': smask,
        }),
        Uint8List.fromList([255, 255, 255, 255, 255, 255]),
      );
      final images = await decodeImages(cos, [req(image)]);
      final pixels = await pixelsOf(images[image]!);
      expect(pixels.sublist(0, 4), [0, 0, 0, 0]);
      expect(pixels.sublist(4, 8), [255, 255, 255, 255]);
    });
  });

  testWidgets('indexed palettes resolve through an ICCBased base',
      (tester) async {
    await tester.runAsync(() async {
      // a 3-component ICC profile stream standing in for sRGB; the decoder
      // only reads /N
      final profile =
          CosStream(CosDictionary({'N': const CosInteger(3)}), Uint8List(0));
      final image = CosStream(
        CosDictionary({
          'Width': const CosInteger(2),
          'Height': const CosInteger(1),
          'BitsPerComponent': const CosInteger(8),
          'ColorSpace': CosArray([
            const CosName('Indexed'),
            CosArray([const CosName('ICCBased'), profile]),
            const CosInteger(1),
            CosString(Uint8List.fromList([255, 0, 0, 0, 255, 0])),
          ]),
        }),
        Uint8List.fromList([0, 1]),
      );
      final images = await decodeImages(cos, [req(image)]);
      final pixels = await pixelsOf(images[image]!);
      expect(pixels.sublist(0, 4), [255, 0, 0, 255]); // red
      expect(pixels.sublist(4, 8), [0, 255, 0, 255]); // green
    });
  });

  testWidgets('a plain grayscale DCT image uses the installed accelerator',
      (tester) async {
    var calls = 0;
    pdfDctGrayDecoder = (
      _, {
      int? targetWidth,
      int? targetHeight,
    }) {
      calls++;
      return PdfDctGraySamples(Uint8List.fromList([12, 200]), 2, 1);
    };
    addTearDown(() => pdfDctGrayDecoder = null);

    await tester.runAsync(() async {
      final stream = CosStream(
        CosDictionary({
          'Width': const CosInteger(2),
          'Height': const CosInteger(1),
          'BitsPerComponent': const CosInteger(8),
          'ColorSpace': const CosName('DeviceGray'),
          'Filter': const CosName('DCTDecode'),
        }),
        Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]),
      );
      final image = (await decodeImages(cos, [req(stream)]))[stream]!;
      final pixels = await pixelsOf(image);
      expect(calls, 1);
      expect(pixels, [12, 12, 12, 255, 200, 200, 200, 255]);
      disposePdfDecodedImage(image);
    });
  });

  testWidgets('a plain RGB DCT image uses the installed accelerator',
      (tester) async {
    var calls = 0;
    pdfDctRgbaDecoder = (
      _, {
      int? targetWidth,
      int? targetHeight,
    }) {
      calls++;
      return PdfDctRgbaSamples(
        Uint8List.fromList([12, 34, 56, 255, 200, 150, 100, 255]),
        2,
        1,
      );
    };
    addTearDown(() => pdfDctRgbaDecoder = null);

    await tester.runAsync(() async {
      final stream = CosStream(
        CosDictionary({
          'Width': const CosInteger(2),
          'Height': const CosInteger(1),
          'BitsPerComponent': const CosInteger(8),
          'ColorSpace': const CosName('DeviceRGB'),
          'Filter': const CosName('DCTDecode'),
        }),
        Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]),
      );
      final image = (await decodeImages(cos, [req(stream)]))[stream]!;
      expect(calls, 1);
      expect(await pixelsOf(image), [12, 34, 56, 255, 200, 150, 100, 255]);
      disposePdfDecodedImage(image);
    });
  });

  testWidgets('a grayscale DCT reused as a soft mask decodes once per batch',
      (tester) async {
    var calls = 0;
    pdfDctGrayDecoder = (
      _, {
      int? targetWidth,
      int? targetHeight,
    }) {
      calls++;
      return PdfDctGraySamples(Uint8List.fromList([255, 0]), 2, 1);
    };
    addTearDown(() => pdfDctGrayDecoder = null);

    await tester.runAsync(() async {
      final smask = CosStream(
        CosDictionary({
          'Width': const CosInteger(2),
          'Height': const CosInteger(1),
          'BitsPerComponent': const CosInteger(8),
          'ColorSpace': const CosName('DeviceGray'),
          'Filter': const CosName('DCTDecode'),
        }),
        Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]),
      );
      final base = CosStream(
        CosDictionary({
          'Width': const CosInteger(2),
          'Height': const CosInteger(1),
          'BitsPerComponent': const CosInteger(8),
          'ColorSpace': const CosName('DeviceRGB'),
          'SMask': smask,
        }),
        Uint8List.fromList([255, 0, 0, 0, 0, 255]),
      );
      final decoded = await decodeImages(cos, [req(smask), req(base)]);
      expect(calls, 1);
      expect(decoded.keys, containsAll([smask, base]));
      expect(pdfGpuSoftMaskOf(decoded[base]!), isNotNull);
      disposePdfDecodedImage(decoded[base]!);
      disposePdfDecodedImage(decoded[smask]!);
    });
  });

  testWidgets('a DCT base with a plain gray soft mask stays on the GPU path',
      (tester) async {
    await tester.runAsync(() async {
      final smask = CosStream(
        CosDictionary({
          'Width': const CosInteger(8),
          'Height': const CosInteger(8),
          'BitsPerComponent': const CosInteger(8),
          'ColorSpace': const CosName('DeviceGray'),
        }),
        Uint8List.fromList([
          for (var y = 0; y < 8; y++)
            for (var x = 0; x < 8; x++) x < 4 ? 255 : 0,
        ]),
      );
      final stream = CosStream(
        CosDictionary({
          'Width': const CosInteger(8),
          'Height': const CosInteger(8),
          'BitsPerComponent': const CosInteger(8),
          'ColorSpace': const CosName('DeviceRGB'),
          'Filter': const CosName('DCTDecode'),
          'SMask': smask,
        }),
        buildTestJpeg(),
      );
      final request = req(stream);
      final decoded = (await decodeImages(cos, [request]))[stream]!;
      expect(pdfGpuSoftMaskOf(decoded), isNotNull);

      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder)..scale(8, 8);
      CanvasPdfDevice(canvas, images: {stream: decoded}).drawImage(request);
      final picture = recorder.endRecording();
      final rendered = await picture.toImage(8, 8);
      final pixels = await pixelsOf(rendered);
      expect(pixels[(2 * 4) + 3], greaterThan(240));
      expect(pixels[(6 * 4) + 3], lessThan(15));

      rendered.dispose();
      picture.dispose();
      disposePdfDecodedImage(decoded);
    });
  });

  testWidgets('indexed CMYK palettes convert to RGB', (tester) async {
    await tester.runAsync(() async {
      final image = CosStream(
        CosDictionary({
          'Width': const CosInteger(2),
          'Height': const CosInteger(1),
          'BitsPerComponent': const CosInteger(8),
          'ColorSpace': CosArray([
            const CosName('Indexed'),
            const CosName('DeviceCMYK'),
            const CosInteger(1),
            // pure cyan, pure black
            CosString(Uint8List.fromList([255, 0, 0, 0, 0, 0, 0, 255])),
          ]),
        }),
        Uint8List.fromList([0, 1]),
      );
      final images = await decodeImages(cos, [req(image)]);
      final pixels = await pixelsOf(images[image]!);
      // pure cyan through pdf.js's DeviceCMYK polynomial ≈ (0, 185, 242)
      expect(pixels.sublist(0, 4), [0, 185, 242, 255]);
      // pure K is the SWOP profile's dark grey, not a perfect black
      expect(pixels.sublist(4, 8), [44, 46, 53, 255]);
    });
  });

  testWidgets('indexed Lab palettes decode through the CIE conversion',
      (tester) async {
    await tester.runAsync(() async {
      // Two palette entries as L*a*b* bytes: white (L*=100, a*=b*=0) and
      // black (L*=0). Before the Lab base was handled, the palette fell
      // through to DeviceGray and the L/a/b triples were read as separate
      // gray samples, so index 1 decoded to mid-gray (128) - banding a smooth
      // gradient into diagonal stripes (issue2761.pdf).
      final image = CosStream(
        CosDictionary({
          'Width': const CosInteger(2),
          'Height': const CosInteger(1),
          'BitsPerComponent': const CosInteger(8),
          'ColorSpace': CosArray([
            const CosName('Indexed'),
            CosArray([
              const CosName('Lab'),
              CosDictionary({
                'WhitePoint': CosArray([
                  const CosReal(0.9642),
                  const CosInteger(1),
                  const CosReal(0.8249),
                ]),
                'Range': CosArray([
                  const CosInteger(-128),
                  const CosInteger(127),
                  const CosInteger(-128),
                  const CosInteger(127),
                ]),
              }),
            ]),
            const CosInteger(1),
            // L*=100 a*=0 b*=0 (white), then L*=0 a*=0 b*=0 (black)
            CosString(Uint8List.fromList([255, 128, 128, 0, 128, 128])),
          ]),
        }),
        Uint8List.fromList([0, 1]),
      );
      final images = await decodeImages(cos, [req(image)]);
      final pixels = await pixelsOf(images[image]!);
      // index 0: near-white and neutral (R≈G≈B)
      expect(pixels[0], greaterThan(230));
      expect((pixels[0] - pixels[1]).abs(), lessThan(16));
      expect((pixels[1] - pixels[2]).abs(), lessThan(16));
      // index 1: near-black - the discriminator (the old gray fallback gave 128)
      expect(pixels[4], lessThan(30));
      expect(pixels[5], lessThan(30));
      expect(pixels[6], lessThan(30));
    });
  });

  testWidgets('color-key /Mask applies to platform-decoded JPEGs',
      (tester) async {
    await tester.runAsync(() async {
      final image = CosStream(
        CosDictionary({
          'Width': const CosInteger(8),
          'Height': const CosInteger(8),
          'BitsPerComponent': const CosInteger(8),
          'ColorSpace': const CosName('DeviceRGB'),
          'Filter': const CosName('DCTDecode'),
          // key out red, with slack for JPEG loss
          'Mask': CosArray([
            const CosInteger(200), const CosInteger(255), //
            const CosInteger(0), const CosInteger(50),
            const CosInteger(0), const CosInteger(50),
          ]),
        }),
        buildTestJpeg(),
      );
      final images = await decodeImages(cos, [req(image)]);
      final pixels = await pixelsOf(images[image]!);
      for (var i = 0; i < pixels.length; i += 4) {
        expect(pixels[i + 3], 0, reason: 'pixel $i should be keyed out');
      }
    });
  });

  testWidgets('/Decode inverts platform-decoded JPEG samples', (tester) async {
    await tester.runAsync(() async {
      final image = CosStream(
        CosDictionary({
          'Width': const CosInteger(8),
          'Height': const CosInteger(8),
          'BitsPerComponent': const CosInteger(8),
          'ColorSpace': const CosName('DeviceRGB'),
          'Filter': const CosName('DCTDecode'),
          'Decode': CosArray([
            const CosInteger(1), const CosInteger(0), //
            const CosInteger(1), const CosInteger(0),
            const CosInteger(1), const CosInteger(0),
          ]),
        }),
        buildTestJpeg(),
      );
      final images = await decodeImages(cos, [req(image)]);
      final pixels = await pixelsOf(images[image]!);
      // solid red inverts to cyan (chroma subsampling costs ~40 levels)
      expect(pixels[0], lessThan(60));
      expect(pixels[1], greaterThan(200));
      expect(pixels[2], greaterThan(200));
      expect(pixels[3], 255);
    });
  });

  testWidgets('the raster-thread readback leaves JPEG post-processing exact',
      (tester) async {
    await tester.runAsync(() async {
      // /Decode and a color key both read the engine-decoded JPEG back; on
      // Windows/Linux that goes through the raster copy (#1353, #1369).
      CosStream jpeg() => CosStream(
            CosDictionary({
              'Width': const CosInteger(8),
              'Height': const CosInteger(8),
              'BitsPerComponent': const CosInteger(8),
              'ColorSpace': const CosName('DeviceRGB'),
              'Filter': const CosName('DCTDecode'),
              'Decode': CosArray([
                const CosInteger(1), const CosInteger(0), //
                const CosInteger(1), const CosInteger(0),
                const CosInteger(1), const CosInteger(0),
              ]),
              // Keys match raw samples (red), before /Decode inverts them.
              'Mask': CosArray([
                const CosInteger(200), const CosInteger(255), //
                const CosInteger(0), const CosInteger(50),
                const CosInteger(0), const CosInteger(50),
              ]),
            }),
            buildTestJpeg(),
          );
      Future<Uint8List> decode({required bool rasterCopy}) async {
        debugReadbackThroughRasterCopy = rasterCopy;
        final image = jpeg();
        final images = await decodeImages(cos, [req(image)]);
        return pixelsOf(images[image]!);
      }

      try {
        final direct = await decode(rasterCopy: false);
        final copied = await decode(rasterCopy: true);
        // Keyed out, so the readback really fed the post-processing.
        expect(direct[3], 0);
        expect(copied, equals(direct));
      } finally {
        debugReadbackThroughRasterCopy = null;
      }
    });
  });

  testWidgets('DeviceCMYK DCT images decode in PDF sample polarity',
      (tester) async {
    await tester.runAsync(() async {
      final doc = PdfDocument.open(
          File('../../test_corpora/pdfjs/cmykjpeg.pdf').readAsBytesSync());
      final collector = ImageCollector();
      PdfInterpreter(cos: doc.cos, device: collector).drawPage(doc.page(0));
      expect(collector.streams, hasLength(1));

      final request = collector.streams.single;
      final images = await decodeImages(doc.cos, [request]);
      final image = images[pdfImageKey(request)]!;
      expect(image.width, 200);
      expect(image.height, 150);

      final pixels = await pixelsOf(image);
      // The embedded Adobe CMYK JPEG starts with a light sky pixel.
      // Platform RGB conversion rendered this nearly black.
      expect(pixels[0], greaterThan(90));
      expect(pixels[1], greaterThan(140));
      expect(pixels[2], greaterThan(170));
      expect(pixels[3], 255);
    });
  });

  testWidgets('ICCBased images convert through the real profile',
      (tester) async {
    await tester.runAsync(() async {
      final profile = CosStream(
          CosDictionary({'N': const CosInteger(3)}), adobeRgb1998Icc());
      final image = CosStream(
        CosDictionary({
          'Width': const CosInteger(1),
          'Height': const CosInteger(1),
          'BitsPerComponent': const CosInteger(8),
          'ColorSpace': CosArray([const CosName('ICCBased'), profile]),
        }),
        Uint8List.fromList([128, 64, 200]),
      );
      final images = await decodeImages(cos, [req(image)]);
      final pixels = await pixelsOf(images[image]!);
      // AdobeRGB (128,64,200) in sRGB per littleCMS: (146,62,205)
      expect(pixels[0], closeTo(146, 3));
      expect(pixels[1], closeTo(62, 3));
      expect(pixels[2], closeTo(205, 3));
    });
  });

  testWidgets('ICCBased CMYK images use the LUT profile', (tester) async {
    await tester.runAsync(() async {
      final profile = CosStream(
          CosDictionary({'N': const CosInteger(4)}), genericCmykIcc());
      final image = CosStream(
        CosDictionary({
          'Width': const CosInteger(1),
          'Height': const CosInteger(1),
          'BitsPerComponent': const CosInteger(8),
          'ColorSpace': CosArray([const CosName('ICCBased'), profile]),
        }),
        Uint8List.fromList([255, 0, 0, 0]), // pure cyan
      );
      final images = await decodeImages(cos, [req(image)]);
      final pixels = await pixelsOf(images[image]!);
      // littleCMS: (0,164,219) - the naive cmyk() heuristic gives
      // (0,158,224), so this proves the profile path ran... barely;
      // the black test separates them decisively
      expect(pixels[0], closeTo(0, 3));
      expect(pixels[1], closeTo(164, 3));
      expect(pixels[2], closeTo(219, 3));
    });
  });

  testWidgets('DeviceN images evaluate the tint transform', (tester) async {
    await tester.runAsync(() async {
      final tint = CosStream(
        CosDictionary({
          'FunctionType': const CosInteger(4),
          'Domain': CosArray([
            const CosInteger(0),
            const CosInteger(1),
            const CosInteger(0),
            const CosInteger(1),
            const CosInteger(0),
            const CosInteger(1),
          ]),
          'Range': CosArray([
            const CosInteger(0),
            const CosInteger(1),
            const CosInteger(0),
            const CosInteger(1),
            const CosInteger(0),
            const CosInteger(1),
          ]),
          'Length': const CosInteger(2),
        }),
        Uint8List.fromList('{}'.codeUnits),
      );
      final image = CosStream(
        CosDictionary({
          'Width': const CosInteger(2),
          'Height': const CosInteger(1),
          'BitsPerComponent': const CosInteger(8),
          'ColorSpace': CosArray([
            const CosName('DeviceN'),
            CosArray([
              const CosName('X'),
              const CosName('Y'),
              const CosName('Z'),
            ]),
            const CosName('DeviceRGB'),
            tint,
          ]),
        }),
        Uint8List.fromList([255, 128, 0, 0, 64, 255]),
      );
      final images = await decodeImages(cos, [req(image)]);
      final pixels = await pixelsOf(images[image]!);
      expect(pixels.sublist(0, 4), [255, 128, 0, 255]);
      expect(pixels.sublist(4, 8), [0, 64, 255, 255]);
    });
  });

  testWidgets('CCITT Group 4 images decode to 1-bit gray', (tester) async {
    await tester.runAsync(() async {
      // a libtiff-encoded 64x24 G4 strip (same data as the pdf_cos KAT):
      // black rectangle at x4..20 on rows 4..12 among other shapes
      final image = CosStream(
        CosDictionary({
          'Width': const CosInteger(64),
          'Height': const CosInteger(24),
          'BitsPerComponent': const CosInteger(1),
          'ColorSpace': const CosName('DeviceGray'),
          'Filter': const CosName('CCITTFaxDecode'),
          'DecodeParms': CosDictionary({
            'K': const CosInteger(-1),
            'Columns': const CosInteger(64),
            'Rows': const CosInteger(24),
          }),
        }),
        Uint8List.fromList(const [
          200, 25, 156, 93, 148, 12, 216, 49, 178, 139, 251, 40, 71, 143, //
          254, 72, 95, 101, 107, 236, 173, 61, 148, 31, 178, 136, 29, 148,
          141, 148, 124, 127, 32, 215, 101, 102, 202, 189, 130, 136, 240,
          1, 0, 16,
        ]),
      );
      final images = await decodeImages(cos, [req(image)]);
      final pixels = await pixelsOf(images[image]!);
      int grayAt(int x, int y) => pixels[(y * 64 + x) * 4];
      expect(grayAt(0, 0), 255); // background white
      expect(grayAt(10, 8), 0); // inside the black rectangle
      expect(grayAt(60, 23), 255);
    });
  });

  testWidgets('JBIG2 images decode with globals', (tester) async {
    await tester.runAsync(() async {
      // jbig2enc symbol-mode output: globals carry the symbol
      // dictionary, the page stream the text region (64x24 image with a
      // black rectangle at x4..20 rows 4..12 among other shapes)
      final globals = CosStream(
        CosDictionary({}),
        Uint8List.fromList(const [
          0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 41, 0, 0, 3, 255, 253, 255, 2, //
          254, 254, 254, 0, 0, 0, 4, 0, 0, 0, 4, 85, 82, 55, 183, 56, 30,
          214, 116, 64, 103, 36, 66, 172, 231, 67, 88, 194, 157, 165, 26,
          123, 255, 172,
        ]),
      );
      final image = CosStream(
        CosDictionary({
          'Width': const CosInteger(64),
          'Height': const CosInteger(24),
          'BitsPerComponent': const CosInteger(1),
          'ColorSpace': const CosName('DeviceGray'),
          'Filter': const CosName('JBIG2Decode'),
          'DecodeParms': CosDictionary({'JBIG2Globals': globals}),
        }),
        Uint8List.fromList(const [
          0, 0, 0, 1, 48, 0, 1, 0, 0, 0, 19, 0, 0, 0, 64, 0, 0, 0, 24, //
          0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2, 6, 34, 0, 1, 0, 0,
          0, 38, 0, 0, 0, 64, 0, 0, 0, 24, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
          0, 0, 0, 0, 5, 159, 117, 238, 240, 241, 108, 197, 150, 89, 20,
          32, 28, 127, 255, 172,
        ]),
      );
      final images = await decodeImages(cos, [req(image)]);
      final pixels = await pixelsOf(images[image]!);
      int grayAt(int x, int y) => pixels[(y * 64 + x) * 4];
      expect(grayAt(0, 0), 255); // background white
      expect(grayAt(10, 8), 0); // inside the black rectangle
      expect(grayAt(63, 23), 255);
    });
  });

  testWidgets('4-bit indexed samples unpack two pixels per byte',
      (tester) async {
    await tester.runAsync(() async {
      final image = CosStream(
        CosDictionary({
          'Width': const CosInteger(3),
          'Height': const CosInteger(2),
          'BitsPerComponent': const CosInteger(4),
          'ColorSpace': CosArray([
            const CosName('Indexed'),
            const CosName('DeviceRGB'),
            const CosInteger(2),
            CosString(Uint8List.fromList([255, 0, 0, 0, 255, 0, 0, 0, 255])),
          ]),
        }),
        // rows are byte-aligned: 0,1,2 then 2,1,0
        Uint8List.fromList([0x01, 0x20, 0x21, 0x00]),
      );
      final images = await decodeImages(cos, [req(image)]);
      final pixels = await pixelsOf(images[image]!);
      List<int> at(int x, int y) =>
          pixels.sublist((y * 3 + x) * 4, (y * 3 + x) * 4 + 3);
      expect(at(0, 0), [255, 0, 0]);
      expect(at(1, 0), [0, 255, 0]);
      expect(at(2, 0), [0, 0, 255]);
      expect(at(0, 1), [0, 0, 255]);
      expect(at(1, 1), [0, 255, 0]);
      expect(at(2, 1), [255, 0, 0]);
    });
  });

  // The per-pixel decode fast paths (no colour management, identity /Decode,
  // no colour key) copy samples straight through and leave the image opaque,
  // so the premultiply scan is skipped. These pin that the fast paths produce
  // exactly the same pixels as the general path would.
  testWidgets('DeviceRGB 8-bit samples decode straight through, opaque',
      (tester) async {
    await tester.runAsync(() async {
      final image = CosStream(
        CosDictionary({
          'Width': const CosInteger(2),
          'Height': const CosInteger(1),
          'BitsPerComponent': const CosInteger(8),
          'ColorSpace': const CosName('DeviceRGB'),
        }),
        Uint8List.fromList([12, 34, 56, 200, 100, 50]),
      );
      final images = await decodeImages(cos, [req(image)]);
      final pixels = await pixelsOf(images[image]!);
      expect(pixels.sublist(0, 4), [12, 34, 56, 255]);
      expect(pixels.sublist(4, 8), [200, 100, 50, 255]);
    });
  });

  testWidgets('DeviceGray 8-bit samples replicate to RGB, opaque',
      (tester) async {
    await tester.runAsync(() async {
      final image = CosStream(
        CosDictionary({
          'Width': const CosInteger(2),
          'Height': const CosInteger(1),
          'BitsPerComponent': const CosInteger(8),
          'ColorSpace': const CosName('DeviceGray'),
        }),
        Uint8List.fromList([40, 210]),
      );
      final images = await decodeImages(cos, [req(image)]);
      final pixels = await pixelsOf(images[image]!);
      expect(pixels.sublist(0, 4), [40, 40, 40, 255]);
      expect(pixels.sublist(4, 8), [210, 210, 210, 255]);
    });
  });

  testWidgets('raw DeviceCMYK converts through PdfColor.cmyk exactly',
      (tester) async {
    await tester.runAsync(() async {
      // A representative process colour, fed both to the decoder and to
      // PdfColor.cmyk directly - the inlined per-pixel path must match the
      // canonical conversion byte-for-byte (no hardcoded RGB constants).
      const c = 30, m = 90, y = 200, k = 60;
      final image = CosStream(
        CosDictionary({
          'Width': const CosInteger(1),
          'Height': const CosInteger(1),
          'BitsPerComponent': const CosInteger(8),
          'ColorSpace': const CosName('DeviceCMYK'),
        }),
        Uint8List.fromList([c, m, y, k]),
      );
      final images = await decodeImages(cos, [req(image)]);
      final pixels = await pixelsOf(images[image]!);
      final expected = PdfColor.cmyk(c / 255, m / 255, y / 255, k / 255);
      expect(pixels[0], (expected.red * 255).round());
      expect(pixels[1], (expected.green * 255).round());
      expect(pixels[2], (expected.blue * 255).round());
      expect(pixels[3], 255);
    });
  });

  testWidgets('DeviceRGB /Decode inverts through the LUT path', (tester) async {
    await tester.runAsync(() async {
      final image = CosStream(
        CosDictionary({
          'Width': const CosInteger(1),
          'Height': const CosInteger(1),
          'BitsPerComponent': const CosInteger(8),
          'ColorSpace': const CosName('DeviceRGB'),
          'Decode': CosArray([
            const CosInteger(1), const CosInteger(0), //
            const CosInteger(1), const CosInteger(0),
            const CosInteger(1), const CosInteger(0),
          ]),
        }),
        Uint8List.fromList([0, 64, 255]),
      );
      final images = await decodeImages(cos, [req(image)]);
      final pixels = await pixelsOf(images[image]!);
      // 0→255, 255→0, 64→191 (the same LUT the general path builds).
      expect(pixels.sublist(0, 4), [255, 191, 0, 255]);
    });
  });

  group('display-resolution decode cap', () {
    // One full-bleed underlay + gray soft mask on an A1-ish sheet, decoded
    // through the real interpreter so the request carries the true page-space
    // transform the cap reads its footprint from.
    Future<(CosDocument, List<PdfImageRequest>)> underlay(
        int nativeW, int nativeH) async {
      final bytes = buildSyntheticRasterUnderlaySheet(
        underlays: [PdfUnderlaySpec(width: nativeW, height: nativeH)],
        layers: 4,
        ops: 50,
      );
      final doc = CosDocument.open(bytes);
      final page = PdfDocument.open(bytes).page(0);
      final collector = ImageCollector();
      PdfInterpreter(cos: doc, device: collector)
          .drawPageContent(page, page.contentBytes());
      // The base underlay, not its mask (masks are referenced via /SMask, not
      // drawn), is the one image the page draws.
      return (doc, collector.streams);
    }

    testWidgets('a huge underlay decodes at display size, not native',
        (tester) async {
      await tester.runAsync(() async {
        final (doc, requests) = await underlay(4000, 2600);
        // ratio 0.5 px/pt over a ~2384pt-wide sheet -> ~1192px on screen; the
        // 2x headroom caps near 2384px, well under the 4000px native width.
        final images =
            await decodeImages(doc, requests, maxImagePixelRatio: 0.5);
        final image = images.values.single;
        expect(image.width, lessThan(4000));
        expect(image.width, greaterThan(1192)); // sharper than 1:1
        // The soft mask was fitted to the base, so the composite kept the cap
        // instead of ballooning back to the mask's native 4000x2600.
        expect(image.height, lessThan(2600));
      });
    });

    testWidgets('no ratio still clamps past the GPU max texture size',
        (tester) async {
      await tester.runAsync(() async {
        final (doc, requests) = await underlay(9460, 2918);
        // No display ratio: only the hard ceilings apply. 9460 > 8192 must be
        // brought within the common GPU max texture dimension.
        final images = await decodeImages(doc, requests);
        final image = images.values.single;
        expect(image.width, lessThanOrEqualTo(8192));
        expect(image.width * image.height, lessThanOrEqualTo(1 << 24));
      });
    });

    testWidgets('a small image is untouched by the cap', (tester) async {
      await tester.runAsync(() async {
        final (doc, requests) = await underlay(64, 48);
        final images =
            await decodeImages(doc, requests, maxImagePixelRatio: 2.0);
        final image = images.values.single;
        expect(image.width, 64);
        expect(image.height, 48);
      });
    });

    testWidgets(
        'a DCTDecode base under a non-DCT soft mask caps on the '
        'platform-codec path', (tester) async {
      await tester.runAsync(() async {
        // The #458 shape: a non-CMYK JPEG base (platform codec, not the
        // pure-Dart path) with a Flate gray /SMask. Exercises
        // instantiateImageCodec(targetWidth:) and the _fitMask step that keeps
        // the composite at the capped base size instead of ballooning back to
        // the mask's native resolution.
        const w = 512, h = 384;
        final rgb = img.Image(width: w, height: h);
        for (final p in rgb) {
          p
            ..r = (p.x * 255 ~/ w)
            ..g = (p.y * 255 ~/ h)
            ..b = 128;
        }
        final jpeg = img.encodeJpg(rgb, quality: 90);
        // A fully-opaque Flate gray mask at the base's native size: if _fitMask
        // did not shrink it, pdfApplyImageAlpha would upsize the capped base
        // back to 512x384.
        final maskBytes = Uint8List.fromList(ZLibCodec(level: 6)
            .encode(Uint8List(w * h)..fillRange(0, w * h, 0xFF)));
        final base = CosStream(
          CosDictionary({
            'Subtype': const CosName('Image'),
            'Width': const CosInteger(w),
            'Height': const CosInteger(h),
            'BitsPerComponent': const CosInteger(8),
            'ColorSpace': const CosName('DeviceRGB'),
            'Filter': const CosName('DCTDecode'),
            'SMask': CosStream(
              CosDictionary({
                'Subtype': const CosName('Image'),
                'Width': const CosInteger(w),
                'Height': const CosInteger(h),
                'BitsPerComponent': const CosInteger(8),
                'ColorSpace': const CosName('DeviceGray'),
                'Filter': const CosName('FlateDecode'),
                'Length': CosInteger(maskBytes.length),
              }),
              maskBytes,
            ),
          }),
          Uint8List.fromList(jpeg),
        );
        // Unit square -> a 300x225 pt page footprint; at ratio 0.4 the 2x
        // headroom targets ~240px wide, well under the 512px native JPEG.
        final request = PdfImageRequest(
          stream: base,
          transform: PdfMatrix(300, 0, 0, 225, 0, 0),
        );
        final images =
            await decodeImages(cos, [request], maxImagePixelRatio: 0.4);
        final image = images.values.single;
        expect(image.width, lessThan(w));
        expect(image.height, lessThan(h));
        // Base and (fitted) mask agree, so the composite is the capped size,
        // not the mask's native 512x384.
        expect(image.width, greaterThan(0));
      });
    });
  });

  group('concurrent decode (#454)', () {
    CosStream rgbPixel(int r, int g, int b) => CosStream(
          CosDictionary({
            'Width': const CosInteger(1),
            'Height': const CosInteger(1),
            'BitsPerComponent': const CosInteger(8),
            'ColorSpace': const CosName('DeviceRGB'),
          }),
          Uint8List.fromList([r, g, b]),
        );

    testWidgets('decodes every distinct image in one batch', (tester) async {
      await tester.runAsync(() async {
        final streams = [
          rgbPixel(10, 20, 30),
          rgbPixel(40, 50, 60),
          rgbPixel(70, 80, 90),
          rgbPixel(100, 110, 120),
        ];
        final images =
            await decodeImages(cos, [for (final s in streams) req(s)]);
        expect(images.length, 4);
        for (final s in streams) {
          expect(images[s], isNotNull);
        }
        expect(
            (await pixelsOf(images[streams[0]]!)).sublist(0, 3), [10, 20, 30]);
        expect((await pixelsOf(images[streams[3]]!)).sublist(0, 3),
            [100, 110, 120]);
      });
    });

    testWidgets('a repeated image is decoded once across the batch',
        (tester) async {
      await tester.runAsync(() async {
        final shared = rgbPixel(11, 22, 33);
        final other = rgbPixel(44, 55, 66);
        // shared appears three times; the map must collapse to two entries
        // (proving the dedup happens before the concurrent decodes launch).
        final images = await decodeImages(
            cos, [req(shared), req(other), req(shared), req(shared)]);
        expect(images.length, 2);
        expect(images[shared], isNotNull);
        expect(images[other], isNotNull);
      });
    });

    testWidgets('a warm cache serves the second batch without re-decoding',
        (tester) async {
      await tester.runAsync(() async {
        final cache = PdfImageCache();
        final stream = rgbPixel(7, 8, 9);
        final first = await decodeImages(cos, [req(stream)], cache: cache);
        final cold = await pixelsOf(first[stream]!);
        // Second call with the same cache must return the same pixels; the
        // hit is resolved in the synchronous planning pass, before any decode.
        final second = await decodeImages(cos, [req(stream)], cache: cache);
        final warm = await pixelsOf(second[stream]!);
        expect(warm, cold);
      });
    });
  });

  // The shared cache used to key worker-decoded pixels and locally-decoded
  // pixels by different *shapes*: a request carrying pixels produced a bare
  // content key, while a capped local decode produced a sized one. The same
  // image could therefore occupy two entries, and a record whose pixels were
  // dropped would miss the entry its own decode had populated. The two shapes
  // coincided whenever the resolution cap happened to be a no-op, which is why
  // it went unnoticed - so these pin both directions (#451).
  group('cache key shape (#451)', () {
    // A 2x2 image, and "worker" pixels for it in a colour a real decode of
    // that stream would never produce. If a later local decode returns this
    // colour, it resolved through the cache rather than decoding again -
    // which is exactly what a shared key buys.
    CosStream red2x2() => CosStream(
          CosDictionary({
            'Width': const CosInteger(2),
            'Height': const CosInteger(2),
            'BitsPerComponent': const CosInteger(8),
            'ColorSpace': const CosName('DeviceRGB'),
          }),
          Uint8List.fromList([
            for (var i = 0; i < 4; i++) ...[255, 0, 0],
          ]),
        );

    PdfDecodedPixels marker(int w, int h) => PdfDecodedPixels(
          Uint8List.fromList([
            for (var i = 0; i < w * h; i++) ...[0, 255, 0, 255],
          ]),
          w,
          h,
        );

    // A big image drawn small, so the resolution cap genuinely binds. That
    // matters: for an image the cap leaves alone, `_decodeTarget` returns null
    // and the old and new key shapes coincide - so a test on a small image
    // passes either way and proves nothing.
    CosStream big() => CosStream(
          CosDictionary({
            'Width': const CosInteger(64),
            'Height': const CosInteger(64),
            'BitsPerComponent': const CosInteger(8),
            'ColorSpace': const CosName('DeviceRGB'),
          }),
          Uint8List.fromList([
            for (var i = 0; i < 64 * 64; i++) ...[255, 0, 0],
          ]),
        );

    testWidgets('worker-decoded and locally-decoded pixels share one entry',
        (tester) async {
      await tester.runAsync(() async {
        final stream = big();
        // 64x64 native drawn into an 8x8pt box at 0.5 px/pt.
        final small = PdfMatrix(8, 0, 0, 8, 0, 0);
        const ratio = 0.5;

        // Discover the size the cap lands on rather than hard-coding the
        // headroom arithmetic, then confirm it really did bind.
        final probe = await decodeImages(
            cos, [PdfImageRequest(stream: stream, transform: small)],
            maxImagePixelRatio: ratio);
        final capped = probe[stream]!;
        expect(capped.width, lessThan(64),
            reason: 'the cap must bind, or this test proves nothing');
        final (cw, ch) = (capped.width, capped.height);

        // The worker path: a record carrying pixels already decoded to that
        // same capped size.
        final cache = PdfImageCache();
        final fromWorker = await decodeImages(
            cos,
            [
              PdfImageRequest(
                  stream: stream, transform: small, decoded: marker(cw, ch)),
            ],
            cache: cache);
        expect(await pixelsOf(fromWorker[stream]!), marker(cw, ch).rgba);

        // Then the same image with no pixels attached - the shape a record
        // takes once its RGBA has been dropped. It must find the entry the
        // worker path populated instead of decoding the stream afresh.
        final local = await decodeImages(
            cos, [PdfImageRequest(stream: stream, transform: small)],
            cache: cache, maxImagePixelRatio: ratio);
        expect(await pixelsOf(local[stream]!), marker(cw, ch).rgba,
            reason: 'a local decode should hit the entry worker pixels stored');
      });
    });

    testWidgets('two resolutions of one image still cache separately',
        (tester) async {
      await tester.runAsync(() async {
        // The other direction: unifying the shape must not let a sharp decode
        // and a small one stand in for each other. Distinct sizes, distinct
        // marker pixels; each must come back as itself.
        final cache = PdfImageCache();
        final stream = red2x2();

        final sharp = await decodeImages(
            cos,
            [
              PdfImageRequest(
                  stream: stream,
                  transform: PdfMatrix.identity,
                  decoded: marker(2, 2)),
            ],
            cache: cache);
        expect(await pixelsOf(sharp[stream]!), marker(2, 2).rgba);

        final tiny = await decodeImages(
            cos,
            [
              PdfImageRequest(
                  stream: stream,
                  transform: PdfMatrix.identity,
                  decoded: marker(1, 1)),
            ],
            cache: cache);
        final tinyPixels = tiny[stream]!;
        expect(tinyPixels.width, 1,
            reason: 'the 1x1 decode must not be served the 2x2 entry');
        expect(await pixelsOf(tinyPixels), marker(1, 1).rgba);

        // And the sharp one must still be intact afterwards.
        final again = await decodeImages(
            cos,
            [
              PdfImageRequest(
                  stream: stream,
                  transform: PdfMatrix.identity,
                  decoded: marker(2, 2)),
            ],
            cache: cache);
        expect(again[stream]!.width, 2);
      });
    });
  });

  // The shared cache once keyed a worker-wire request by its bare
  // [CosReference], which has no document identity: two scans from the same
  // scanner, each one 3507x2480 JPEG at `5 0 R`, met on one entry and the
  // second file painted the first file's page. These pin the fix: the key is
  // the stream the reference resolves to *in its own document*.
  group('cross-document cache isolation', () {
    const side = 4;
    final ref = CosReference(5, 0);

    // A one-page-free document whose only image is [rgb] at exactly `5 0 R`.
    CosDocument docWithImageAt5(List<int> rgb) {
      final b = CosDocumentBuilder();
      final root = b.add(CosDictionary({'Type': const CosName('Catalog')}));
      while (b.add(const CosInteger(0)).objectNumber < 4) {}
      final image = b.add(CosStream(
        CosDictionary({
          'Width': const CosInteger(side),
          'Height': const CosInteger(side),
          'BitsPerComponent': const CosInteger(8),
          'ColorSpace': const CosName('DeviceRGB'),
        }),
        Uint8List.fromList([for (var i = 0; i < side * side; i++) ...rgb]),
      ));
      expect(image, ref, reason: 'both images must share one object number');
      return CosDocument.open(b.build(root: root));
    }

    PdfDecodedPixels solid(List<int> rgb) => PdfDecodedPixels(
          Uint8List.fromList([
            for (var i = 0; i < side * side; i++) ...[...rgb, 255]
          ]),
          side,
          side,
        );

    // The shape a render-worker record decodes to on the UI side: stream bytes
    // left out (a placeholder stands in) and only the reference carried.
    PdfImageRequest wire({PdfDecodedPixels? decoded}) => PdfImageRequest(
          stream: CosStream(CosDictionary(), Uint8List(0)),
          transform: PdfMatrix.identity,
          decoded: decoded,
          sourceReference: ref,
        );

    const red = [255, 0, 0];
    const blue = [0, 0, 255];

    testWidgets('a referenced image never hits another document\'s entry',
        (tester) async {
      await tester.runAsync(() async {
        final a = docWithImageAt5(red);
        final b = docWithImageAt5(blue);
        final cache = PdfImageCache();

        final fromA = await decodeImages(a, [wire()], cache: cache);
        expect((await pixelsOf(fromA[ref]!)).sublist(0, 3), red);
        expect(cache.debugMisses, 1);

        cache.debugResetCounters();
        final fromB = await decodeImages(b, [wire()], cache: cache);
        expect((await pixelsOf(fromB[ref]!)).sublist(0, 3), blue,
            reason: 'document B must paint its own pixels, not A\'s');
        expect(cache.debugHits, 0);
        expect(cache.debugMisses, 1);
        expect(cache.debugLength, 2);
      });
    });

    testWidgets('worker-decoded pixels never hit another document\'s entry',
        (tester) async {
      await tester.runAsync(() async {
        final a = docWithImageAt5(red);
        final b = docWithImageAt5(blue);
        final cache = PdfImageCache();

        await decodeImages(a, [wire(decoded: solid(red))], cache: cache);
        cache.debugResetCounters();
        final fromB =
            await decodeImages(b, [wire(decoded: solid(blue))], cache: cache);
        expect((await pixelsOf(fromB[ref]!)).sublist(0, 3), blue);
        expect(cache.debugHits, 0);
        expect(cache.debugMisses, 1);

        // And a later B record whose pixels were dropped finds B's entry,
        // never A's.
        cache.debugResetCounters();
        final again = await decodeImages(b, [wire()], cache: cache);
        expect((await pixelsOf(again[ref]!)).sublist(0, 3), blue);
        expect(cache.debugHits, 1);
      });
    });

    testWidgets('worker and local requests in one document share an entry',
        (tester) async {
      await tester.runAsync(() async {
        final a = docWithImageAt5(red);
        final stream = a.resolve(ref) as CosStream;
        expect(identical(a.resolve(ref), stream), isTrue,
            reason: 'the xref cache must hand back one stream instance');
        // Marker pixels a real decode of the red stream never produces, so a
        // marker result proves the local request was served from the cache.
        const green = [0, 255, 0];
        final cache = PdfImageCache();

        await decodeImages(a, [wire(decoded: solid(green))], cache: cache);
        cache.debugResetCounters();
        final local = await decodeImages(
            a, [PdfImageRequest(stream: stream, transform: PdfMatrix.identity)],
            cache: cache);
        expect((await pixelsOf(local[stream]!)).sublist(0, 3), green);
        expect(cache.debugHits, 1);
        expect(cache.debugLength, 1);

        // The other direction: a local decode first, then a worker record.
        final other = docWithImageAt5(red);
        final otherStream = other.resolve(ref) as CosStream;
        final cache2 = PdfImageCache();
        await decodeImages(
            other,
            [
              PdfImageRequest(
                  stream: otherStream, transform: PdfMatrix.identity)
            ],
            cache: cache2);
        cache2.debugResetCounters();
        await decodeImages(other, [wire()], cache: cache2);
        expect(cache2.debugHits, 1);
        expect(cache2.debugLength, 1);
      });
    });

    test('content keys are document-scoped', () {
      final a = docWithImageAt5(red);
      final b = docWithImageAt5(blue);
      expect(pdfDocumentImageContentKey(a, wire()),
          isNot(pdfDocumentImageContentKey(b, wire())));
      expect(identical(pdfDocumentImageContentKey(a, wire()), a.resolve(ref)),
          isTrue);
      // An unresolvable reference is scoped to its document too.
      final dangling = PdfImageRequest(
          stream: CosStream(CosDictionary(), Uint8List(0)),
          transform: PdfMatrix.identity,
          sourceReference: CosReference(99, 0));
      expect(pdfDocumentImageContentKey(a, dangling),
          pdfDocumentImageContentKey(a, dangling));
      expect(pdfDocumentImageContentKey(a, dangling),
          isNot(pdfDocumentImageContentKey(b, dangling)));
      expect(
          pdfDocumentImageContentKey(a, dangling), isNot(CosReference(99, 0)));
    });

    test('document-scoped keys hash consistently and keep the mask flag', () {
      final a = docWithImageAt5(red);
      final b = docWithImageAt5(blue);
      PdfImageRequest dangling() => PdfImageRequest(
          stream: CosStream(CosDictionary(), Uint8List(0)),
          transform: PdfMatrix.identity,
          sourceReference: CosReference(99, 0));
      // Usable as hash keys: equal keys collapse, other documents' don't.
      final keys = {
        pdfDocumentImageContentKey(a, dangling()),
        pdfDocumentImageContentKey(a, dangling()),
        pdfDocumentImageContentKey(b, dangling()),
      };
      expect(keys, hasLength(2));

      // A luminosity-mask draw of a referenced image is a different picture
      // of the same stream, so it keeps its own key.
      final mask = PdfImageRequest(
          stream: CosStream(CosDictionary(), Uint8List(0)),
          transform: PdfMatrix.identity,
          isLuminosityMask: true,
          sourceReference: ref);
      expect(pdfDocumentImageContentKey(a, mask), (a.resolve(ref), true));
      expect(pdfDocumentImageContentKey(a, mask),
          isNot(pdfDocumentImageContentKey(a, wire())));
    });

    testWidgets('an unresolvable reference stays scoped to its document',
        (tester) async {
      await tester.runAsync(() async {
        final a = docWithImageAt5(red);
        final b = docWithImageAt5(blue);
        final missing = CosReference(99, 0);
        PdfImageRequest dangling({PdfDecodedPixels? decoded}) =>
            PdfImageRequest(
              stream: CosStream(CosDictionary(), Uint8List(0)),
              transform: PdfMatrix.identity,
              decoded: decoded,
              sourceReference: missing,
            );
        final cache = PdfImageCache();

        // Without pixels there is nothing to decode: no entry, no crash.
        expect(await decodeImages(a, [dangling()], cache: cache), isEmpty);
        expect(cache.debugLength, 0);

        // With worker pixels it caches, but only for its own document.
        await decodeImages(a, [dangling(decoded: solid(red))], cache: cache);
        cache.debugResetCounters();
        final fromB = await decodeImages(b, [dangling(decoded: solid(blue))],
            cache: cache);
        expect((await pixelsOf(fromB[missing]!)).sublist(0, 3), blue);
        expect(cache.debugHits, 0);
        expect(cache.debugLength, 2);
      });
    });
  });
}
