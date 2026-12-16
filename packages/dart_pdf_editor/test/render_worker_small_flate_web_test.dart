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
  });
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

  final images = CosDictionary({'Large': image(128)});
  final content = StringBuffer('q 128 0 0 128 0 600 cm /Large Do Q\n');
  for (var i = 0; i < small; i++) {
    images['I$i'] = image(32);
    content
        .write('q 16 0 0 16 ${(i % 32) * 18} ${(i ~/ 32) * 18} cm /I$i Do Q\n');
  }
  final bytes = Uint8List.fromList(content.toString().codeUnits);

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
