// readImagePixels moves an engine-decoded image's readback onto the raster
// thread on Impeller-GLES desktops (#1353, #1368, #1369). The copy must be
// invisible: same bytes as a direct readback, for every format we read.
import 'dart:async';
import 'dart:ui' as ui;

import 'package:dart_pdf_editor/src/image_readback.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

Future<ui.Image> _decode(Uint8List rgba, int width, int height) {
  final done = Completer<ui.Image>();
  ui.decodeImageFromPixels(
      rgba, width, height, ui.PixelFormat.rgba8888, done.complete);
  return done.future;
}

/// 7x5 straight-alpha pixels covering opaque, translucent and clear texels.
Uint8List _pixels() {
  const width = 7, height = 5;
  final out = Uint8List(width * height * 4);
  for (var i = 0; i < width * height; i++) {
    out[i * 4] = (i * 53) & 0xFF;
    out[i * 4 + 1] = (i * 97 + 11) & 0xFF;
    out[i * 4 + 2] = (255 - i * 29) & 0xFF;
    out[i * 4 + 3] = const [255, 128, 0, 64, 255, 1][i % 6];
  }
  return out;
}

void main() {
  tearDown(() => debugReadbackThroughRasterCopy = null);

  testWidgets('the raster copy reads back the same bytes as the image',
      (tester) async {
    await tester.runAsync(() async {
      final image = await _decode(_pixels(), 7, 5);
      try {
        for (final format in [
          ui.ImageByteFormat.rawRgba,
          ui.ImageByteFormat.rawStraightRgba,
        ]) {
          final direct = await image.toByteData(format: format);
          debugReadbackThroughRasterCopy = true;
          final copied = await readImagePixels(image, format: format);
          debugReadbackThroughRasterCopy = false;
          final passthrough = await readImagePixels(image, format: format);
          expect(copied!.buffer.asUint8List(),
              equals(direct!.buffer.asUint8List()),
              reason: '$format');
          expect(passthrough!.buffer.asUint8List(),
              equals(direct.buffer.asUint8List()));
        }
        debugReadbackThroughRasterCopy = true;
        final png =
            await readImagePixels(image, format: ui.ImageByteFormat.png);
        expect(png!.buffer.asUint8List().sublist(1, 4), 'PNG'.codeUnits);
      } finally {
        image.dispose();
      }
    });
  });

  test('copies on the Impeller-GLES desktops only', () {
    try {
      for (final (platform, copies) in [
        (TargetPlatform.windows, true),
        (TargetPlatform.linux, true),
        (TargetPlatform.macOS, false),
        (TargetPlatform.iOS, false),
        (TargetPlatform.android, false),
      ]) {
        debugDefaultTargetPlatformOverride = platform;
        expect(pdfReadbackThroughRasterCopy, copies, reason: '$platform');
      }
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
