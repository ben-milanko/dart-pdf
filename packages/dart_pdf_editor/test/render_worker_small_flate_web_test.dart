// Small Flate images skip the web worker's DecompressionStream path: setting
// one up costs far more than inflating a few kilobytes, so a page tiled from
// hundreds of them took seconds. Build the real worker before running, as CI's
// worker-compiles job does:
// dart run dart_pdf_editor:build_web_worker --out lib/src/sparse_test_worker.js
// flutter test --platform chrome --no-cross-origin-isolation \
//   test/render_worker_small_flate_web_test.dart
// Delete the generated lib/src/sparse_test_worker.js after the run.
@TestOn('browser')
library;

import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_cos/pdf_cos.dart';
import 'package:pdf_document/pdf_document.dart' show PdfRect;

const _workerUrl = '/packages/dart_pdf_editor/src/sparse_test_worker.js';

void main() {
  late String? oldUrl;
  late bool oldPerf;
  setUp(() {
    oldUrl = pdfRenderWorkerScriptUrl;
    pdfRenderWorkerScriptUrl = '${Uri.base.origin}$_workerUrl';
    // The worker only tallies its image decodes while perf logging is on.
    oldPerf = PdfPerfLog.enabled;
    PdfPerfLog.enabled = true;
  });
  tearDown(() {
    pdfRenderWorkerScriptUrl = oldUrl;
    PdfPerfLog.enabled = oldPerf;
  });

  test('only images large enough to repay it use the stream inflater',
      () async {
    const small = 800;
    final worker = PdfRenderWorker.startUncached(_tiledPage(small: small));
    addTearDown(worker.dispose);
    final watch = Stopwatch()..start();
    final commands = await worker.record(0, imagePixelRatio: 1);
    watch.stop();
    expect(commands, isNotNull);
    final summary = worker.lastRenderTrace!.imageDecodeSummary!;
    printOnFailure(summary);
    // ignore: avoid_print
    print('recorded $small small images in ${watch.elapsedMilliseconds} ms '
        '($summary)');
    // The one large image, and none of the small ones.
    expect(summary, contains('flate=1 '));

    // Zooming in records the tiles again for a region. The small ones are
    // not in the worker's sample cache, and must not each open a stream
    // there either.
    final detail = await worker.record(
      0,
      imageDecodeRegion: const PdfRect(0, 0, 595, 500),
    );
    expect(detail, isNotNull);
    final detailSummary = worker.lastRenderTrace!.imageDecodeSummary!;
    printOnFailure(detailSummary);
    expect(detailSummary, isNot(contains('regionFlate=')));
  });

  test('a small stream that inflates large still uses the stream inflater',
      () async {
    // 600x600 RGB of one colour: ~1 MB of samples in a ~2 KB stream.
    final worker = PdfRenderWorker.startUncached(_singleImagePage(
      (builder) => _flateImage(builder, 600, Uint8List(600 * 600 * 3)),
    ));
    addTearDown(worker.dispose);
    expect(await worker.record(0, imagePixelRatio: 1), isNotNull);
    final summary = worker.lastRenderTrace!.imageDecodeSummary!;
    printOnFailure(summary);
    expect(summary, contains('flate=1'));
  });

  test('a small image with a large /Mask still uses the stream inflater',
      () async {
    final random = Random(2);
    final worker = PdfRenderWorker.startUncached(_singleImagePage((builder) {
      // A 1-bit 1024x1024 stencil of noise: ~128 KB compressed.
      final mask = Uint8List(128 * 1024);
      for (var i = 0; i < mask.length; i++) {
        mask[i] = random.nextInt(256);
      }
      final maskData = const ZLibEncoder().encodeBytes(mask);
      final maskRef = builder.add(CosStream(
        CosDictionary({
          'Type': CosName('XObject'),
          'Subtype': CosName('Image'),
          'Width': const CosInteger(1024),
          'Height': const CosInteger(1024),
          'ImageMask': const CosBoolean(true),
          'BitsPerComponent': const CosInteger(1),
          'Filter': CosName('FlateDecode'),
          'Length': CosInteger(maskData.length),
        }),
        maskData,
      ));
      // A 256x256 Indexed underlay of a single palette entry: tiny.
      final base = const ZLibEncoder().encodeBytes(Uint8List(256 * 256));
      return builder.add(CosStream(
        CosDictionary({
          'Type': CosName('XObject'),
          'Subtype': CosName('Image'),
          'Width': const CosInteger(256),
          'Height': const CosInteger(256),
          'ColorSpace': CosArray([
            CosName('Indexed'),
            CosName('DeviceRGB'),
            const CosInteger(1),
            CosString(Uint8List.fromList([0, 0, 0, 255, 0, 0])),
          ]),
          'BitsPerComponent': const CosInteger(8),
          'Mask': maskRef,
          'Filter': CosName('FlateDecode'),
          'Length': CosInteger(base.length),
        }),
        base,
      ));
    }));
    addTearDown(worker.dispose);
    expect(await worker.record(0, imagePixelRatio: 1), isNotNull);
    final summary = worker.lastRenderTrace!.imageDecodeSummary!;
    printOnFailure(summary);
    expect(summary, contains('flate=1'));
  });
}

/// A FlateDecode RGB image [size] pixels square holding [samples].
CosReference _flateImage(
    CosDocumentBuilder builder, int size, Uint8List samples) {
  final data = const ZLibEncoder().encodeBytes(samples);
  return builder.add(CosStream(
    CosDictionary({
      'Type': CosName('XObject'),
      'Subtype': CosName('Image'),
      'Width': CosInteger(size),
      'Height': CosInteger(size),
      'ColorSpace': CosName('DeviceRGB'),
      'BitsPerComponent': const CosInteger(8),
      'Filter': CosName('FlateDecode'),
      'Length': CosInteger(data.length),
    }),
    data,
  ));
}

/// One page drawing the image [add] creates across most of the page.
Uint8List _singleImagePage(
    CosReference Function(CosDocumentBuilder builder) add) {
  final builder = CosDocumentBuilder();
  final images = CosDictionary({'Im': add(builder)});
  return _page(builder, images, 'q 500 0 0 500 40 300 cm /Im Do Q\n');
}

/// One page drawing [small] 32x32 images and a single 128x128 one, all RGB and
/// FlateDecode. The pixels are noise, so the large stream stays far above the
/// threshold and each small one (3 KB of samples) stays below it.
Uint8List _tiledPage({required int small}) {
  final random = Random(1);
  final builder = CosDocumentBuilder();
  CosReference image(int size) {
    final samples = Uint8List(size * size * 3);
    for (var i = 0; i < samples.length; i++) {
      samples[i] = random.nextInt(256);
    }
    return _flateImage(builder, size, samples);
  }

  final images = CosDictionary({'Large': image(128)});
  final content = StringBuffer('q 128 0 0 128 0 600 cm /Large Do Q\n');
  for (var i = 0; i < small; i++) {
    images['I$i'] = image(32);
    content
        .write('q 16 0 0 16 ${(i % 32) * 18} ${(i ~/ 32) * 18} cm /I$i Do Q\n');
  }
  return _page(builder, images, content.toString());
}

/// Finishes [builder] as a one-page document drawing [content] with
/// [images] as its XObjects.
Uint8List _page(
    CosDocumentBuilder builder, CosDictionary images, String content) {
  final bytes = Uint8List.fromList(content.codeUnits);
  final pages = CosDictionary({
    'Type': CosName('Pages'),
    'Count': const CosInteger(1),
  });
  final pagesRef = builder.add(pages);
  pages['Kids'] = CosArray([
    builder.add(CosDictionary({
      'Type': CosName('Page'),
      'Parent': pagesRef,
      'MediaBox': CosArray(const [
        CosInteger(0),
        CosInteger(0),
        CosInteger(595),
        CosInteger(842),
      ]),
      'Resources': CosDictionary({'XObject': images}),
      'Contents': builder.add(CosStream(
        CosDictionary({'Length': CosInteger(bytes.length)}),
        bytes,
      )),
    })),
  ]);
  return builder.build(
    root: builder.add(CosDictionary({
      'Type': CosName('Catalog'),
      'Pages': pagesRef,
    })),
  );
}
