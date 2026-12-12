import 'dart:typed_data';

import 'package:pdf_cos/pdf_cos.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:pdf_graphics/pdf_graphics.dart';

import 'image_decoder.dart';
import 'image_readback.dart';

/// Encodes [page] as a vector-print op stream (see [encodeVectorPrintPage])
/// using the app's full `dart:ui`-backed image decode, so baseline-JPEG
/// underlays - the one image class the pure-Dart path can't turn into pixels -
/// still reach the print stream.
///
/// This is the Windows/Linux vector-print entry point the print action calls:
/// the OS there has no native PDF-print API, so instead of rasterising every
/// page we hand the print system the page's own vector primitives (paths,
/// glyph outlines, selectable substituted text) plus decoded image rasters.
Future<Uint8List> encodePageForVectorPrinting(PdfPage page,
        {int? rotation, bool annotations = true}) =>
    encodeVectorPrintPage(
      page,
      rotation: rotation,
      annotations: annotations,
      decodeImages: _decodeVectorPrintImages,
    );

/// A print stream needs premultiplied RGBA, not textures. Keep portable
/// pixels on the CPU on GLES desktops (#1353). Decode each distinct image
/// once, including misses, and release any codec texture before starting the
/// next image instead of holding a page of textures alongside the RGBA.
Future<Map<PdfImageRequest, PdfDecodedPixels>> _decodeVectorPrintImages(
    CosDocument cos, List<PdfImageRequest> requests) async {
  final pixelsByKey = <Object, PdfDecodedPixels?>{};
  final out = <PdfImageRequest, PdfDecodedPixels>{};
  for (final request in requests) {
    final key = pdfImageKey(request);
    if (!pixelsByKey.containsKey(key)) {
      pixelsByKey[key] = await _printPixels(cos, request, key);
    }
    final pixels = pixelsByKey[key];
    if (pixels != null) out[request] = pixels;
  }
  return out;
}

Future<PdfDecodedPixels?> _printPixels(
    CosDocument cos, PdfImageRequest request, Object key) async {
  if (pdfReadbackThroughRasterCopy) {
    if (request.decoded != null) return request.decoded;
    try {
      // Keep DCT soft masks on the same codec path as the viewer, even
      // when the base image alone could be decoded portably.
      if (pdfImageDctSoftMaskBytes(cos, request.stream.dictionary) == null) {
        final pixels = decodePdfImagePixels(cos, request.stream,
            luminosityMask: request.isLuminosityMask);
        if (pixels != null) return pixels;
      }
    } on Exception {
      // Match decodeImages: a broken image does not abort the print job.
      return null;
    }
  }

  // In particular RGB JPEGs still need the platform codec. Bake in masks
  // before reading back, as no CanvasPdfDevice will composite them later.
  final images =
      await decodeImages(cos, [request], deferSimpleDctSoftMasks: false);
  final image = images[key];
  if (image == null) return null;
  try {
    final data = await readImagePixels(image);
    if (data == null) return null;
    return PdfDecodedPixels(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      image.width,
      image.height,
    );
  } finally {
    disposePdfDecodedImage(image);
  }
}
