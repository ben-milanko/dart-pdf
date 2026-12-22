import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:ui_web' as ui_web;

import 'package:web/web.dart' as web;

@JS('Uint8ClampedArray')
extension type _Uint8ClampedArrayView._(JSUint8ClampedArray _)
    implements JSUint8ClampedArray {
  external factory _Uint8ClampedArrayView(
    JSArrayBuffer buffer,
    int byteOffset,
    int length,
  );
}

/// Whether the browser's native image codec is reachable from this scope.
///
/// The main-thread path needs only `createImageBitmap` + `Blob` - unlike the
/// worker's decode it does NOT need `OffscreenCanvas`, because
/// [ui_web.createImageFromImageBitmap] consumes the bitmap straight into a GPU
/// image with no canvas readback. That is exactly why this recovers the win on
/// browsers whose worker scope lacks `OffscreenCanvas` (#458): the main thread
/// still has the codec.
bool get browserJpegDecodeAvailable =>
    globalContext.has('createImageBitmap') && globalContext.has('Blob');

/// Decodes [jpeg] with the browser's native codec into a GPU-resident
/// [ui.Image], far faster than the engine's WASM codec under CanvasKit.
///
/// When [targetWidth]/[targetHeight] are both given the codec downscales during
/// decode (the display-resolution cap), matching what
/// `ui.instantiateImageCodec(targetWidth:, targetHeight:)` does. Returns null if
/// the codec is unavailable, the decode throws, or the bitmap comes back empty -
/// the caller then falls back to the engine codec.
Future<ui.Image?> decodeJpegWithBrowser(
  Uint8List jpeg, {
  int? targetWidth,
  int? targetHeight,
}) async {
  if (!browserJpegDecodeAvailable) return null;
  web.ImageBitmap? bitmap;
  try {
    final blob = web.Blob(
      <JSAny>[jpeg.toJS].toJS,
      web.BlobPropertyBag(type: 'image/jpeg'),
    );
    // createImageBitmap premultiplies alpha by default, which is the format
    // createImageFromImageBitmap requires. JPEG is opaque regardless.
    final promise = targetWidth != null && targetHeight != null
        ? web.window.createImageBitmap(
            blob,
            web.ImageBitmapOptions(
              resizeWidth: targetWidth,
              resizeHeight: targetHeight,
              resizeQuality: 'high',
            ),
          )
        : web.window.createImageBitmap(blob);
    bitmap = await promise.toDart;
    if (bitmap.width <= 0 || bitmap.height <= 0) return null;
    // Hands the bitmap to the engine, which takes ownership and consumes it -
    // do NOT close() it afterwards.
    final image = await ui_web.createImageFromImageBitmap(bitmap as JSAny);
    bitmap = null;
    return image;
  } catch (_) {
    bitmap?.close();
    return null;
  }
}

/// Hands an `ImageBitmap` a render worker painted to the engine, which takes
/// ownership of it.
Future<ui.Image> imageFromWorkerBitmap(Object bitmap) async =>
    ui_web.createImageFromImageBitmap(bitmap as JSAny);

/// Decodes a grayscale JPEG directly into a one-byte plane through the
/// browser's 2D canvas.
///
/// A soft mask ultimately needs CPU alpha bytes. Routing it through
/// [decodeJpegWithBrowser] first creates a CanvasKit texture and then calls
/// `ui.Image.toByteData`, forcing a GPU readback. Drawing the browser-owned
/// ImageBitmap into an OffscreenCanvas keeps decode, resize, and readback in
/// the browser pipeline and returns only the channel the PDF compositor uses.
Future<({Uint8List alpha, int width, int height, int sampleStride})?>
    decodeJpegGrayWithBrowser(
  Uint8List jpeg, {
  int? targetWidth,
  int? targetHeight,
}) async {
  if (!browserJpegDecodeAvailable || !globalContext.has('OffscreenCanvas')) {
    return null;
  }
  web.ImageBitmap? bitmap;
  try {
    final blob = web.Blob(
      <JSAny>[jpeg.toJS].toJS,
      web.BlobPropertyBag(type: 'image/jpeg'),
    );
    final promise = targetWidth != null && targetHeight != null
        ? web.window.createImageBitmap(
            blob,
            web.ImageBitmapOptions(
              resizeWidth: targetWidth,
              resizeHeight: targetHeight,
              resizeQuality: 'high',
            ),
          )
        : web.window.createImageBitmap(blob);
    bitmap = await promise.toDart;
    final width = bitmap.width;
    final height = bitmap.height;
    if (width <= 0 || height <= 0) return null;
    final canvas = web.OffscreenCanvas(width, height);
    final context =
        canvas.getContext('2d') as web.OffscreenCanvasRenderingContext2D?;
    if (context == null) return null;
    context.drawImage(bitmap, 0, 0);
    final clamped = context.getImageData(0, 0, width, height).data.toDart;
    // Uint8List.view is zero-copy even though getImageData exposes a clamped
    // view. PdfImageSoftMask can consume the red channel in place, avoiding a
    // width*height Dart loop that dominates this path after dart2js.
    final rgba = Uint8List.view(
      clamped.buffer,
      clamped.offsetInBytes,
      clamped.lengthInBytes,
    );
    return (
      alpha: rgba,
      width: width,
      height: height,
      sampleStride: 4,
    );
  } catch (_) {
    return null;
  } finally {
    bitmap?.close();
  }
}

/// Uploads already-premultiplied RGBA pixels through ImageData/ImageBitmap.
///
/// CanvasKit's raw image descriptor can spend hundreds of milliseconds
/// ingesting a large soft-mask surface. The browser bitmap pipeline consumes a
/// zero-copy clamped view of the same Dart buffer and hands the resulting
/// bitmap straight to Flutter's GPU image bridge.
Future<ui.Image?> uploadRgbaWithBrowser(
  Uint8List rgba,
  int width,
  int height,
) async {
  if (!browserJpegDecodeAvailable ||
      width <= 0 ||
      height <= 0 ||
      rgba.length < width * height * 4) {
    return null;
  }
  web.ImageBitmap? bitmap;
  try {
    final bytes = rgba.toJS;
    final buffer = bytes.getProperty('buffer'.toJS) as JSArrayBuffer;
    final byteOffset =
        (bytes.getProperty('byteOffset'.toJS) as JSNumber).toDartInt;
    final clamped = _Uint8ClampedArrayView(
      buffer,
      byteOffset,
      width * height * 4,
    );
    final imageData = web.ImageData(clamped, width, height.toJS);
    bitmap = await web.window.createImageBitmap(imageData).toDart;
    if (bitmap.width <= 0 || bitmap.height <= 0) return null;
    final image = await ui_web.createImageFromImageBitmap(bitmap as JSAny);
    bitmap = null;
    return image;
  } catch (_) {
    bitmap?.close();
    return null;
  }
}

/// Inflates a zlib payload through the browser's native Compression Streams
/// implementation. PDF predictor reversal remains in the shared Dart layer.
Future<Uint8List?> inflateZlibWithBrowser(Uint8List encoded) async {
  if (!globalContext.has('DecompressionStream')) return null;
  try {
    final decompressor = web.DecompressionStream('deflate');
    final writer = decompressor.writable.getWriter();
    final output = web.Response(decompressor.readable).arrayBuffer().toDart;
    // A rejected write skips `await output`; keep its rejection from being
    // reported as an uncaught error on top of the null returned below.
    output.ignore();
    await writer.write(encoded.toJS).toDart;
    await writer.close().toDart;
    return (await output).toDart.asUint8List();
  } catch (_) {
    return null;
  }
}
