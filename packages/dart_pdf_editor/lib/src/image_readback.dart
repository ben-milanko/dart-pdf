import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb, visibleForTesting;

/// Whether [readImagePixels] copies an image onto the raster thread before
/// reading it back. Null follows the platform; tests force either path.
@visibleForTesting
bool? debugReadbackThroughRasterCopy;

/// True where an engine-decoded image's `toByteData` would otherwise read the
/// texture back on Flutter's IO thread.
///
/// Impeller's OpenGLES backend (the Windows default since Flutter 3.50, via
/// ANGLE on Direct3D 11, and Linux when Impeller is on) reads an IO-owned
/// image back on the IO thread's resource context while the raster thread
/// keeps presenting frames. On Windows that puts both threads on ANGLE's D3D11
/// immediate context at once (flutter/flutter#196618: driver-state corruption
/// and crashes inside the GPU driver, the signature of #1353 and #1368); on
/// other GLES drivers it deadlocks (flutter/flutter#193428). Upstream moved
/// every GLES readback to the raster thread (flutter/flutter#195927), but that
/// is not in a 3.50 stable release.
bool get pdfReadbackThroughRasterCopy =>
    debugReadbackThroughRasterCopy ??
    (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.linux));

/// Reads [image] back as [format] bytes without touching the GPU from Flutter's
/// IO thread.
///
/// Use this instead of `image.toByteData` for an image that came out of an
/// engine decoder (`instantiateImageCodec`, `decodeImageFromPixels`,
/// `ImageDescriptor`): those are owned by the IO thread's context, so the
/// engine reads them back there. Where [pdfReadbackThroughRasterCopy] holds,
/// the image is first drawn 1:1 into a picture and rasterized
/// (`Picture.toImage` is raster-owned), so the readback runs on the raster
/// thread - the same thread that presents frames, which is what upstream's
/// fix does. The copy is exact: an unscaled `BlendMode.src` draw at integer
/// offsets with no filtering reproduces every premultiplied texel.
///
/// Images that are already raster-owned (anything from `Picture.toImage`, such
/// as page rasters) do not need this.
Future<ByteData?> readImagePixels(
  ui.Image image, {
  ui.ImageByteFormat format = ui.ImageByteFormat.rawRgba,
}) async {
  if (!pdfReadbackThroughRasterCopy) return image.toByteData(format: format);
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawImage(
    image,
    ui.Offset.zero,
    ui.Paint()
      ..blendMode = ui.BlendMode.src
      ..filterQuality = ui.FilterQuality.none,
  );
  final picture = recorder.endRecording();
  ui.Image? copy;
  try {
    copy = await picture.toImage(image.width, image.height);
    return await copy.toByteData(format: format);
  } finally {
    picture.dispose();
    copy?.dispose();
  }
}
