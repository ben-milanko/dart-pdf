import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:pdf_document/pdf_document.dart';

import 'image_readback.dart';
import 'page_geometry.dart';
import 'renderer.dart';

/// Suggests a smaller CropBox enclosing visible artwork and markups.
///
/// The raster is only used to locate content, including marks in scans and
/// PDF annotation appearances. The resulting bounds are in original PDF
/// points: an actual crop can keep all vector content and editable markups.
/// Near-white pixels and annotation rectangles are included conservatively.
/// Large pages are sampled below one pixel per point, down to a quarter: a
/// sub-pixel mark still leaves partial coverage there, and the padding grows
/// with the sample size. Blank pages, failed readbacks, partial files and
/// pages too large even for that yield null. This is a best-effort preview,
/// not redaction.
Future<PdfRect?> detectPdfPageContentBounds(
  PdfPage page, {
  double paddingPoints = 6,
}) async {
  if (!paddingPoints.isFinite || paddingPoints < 0) {
    throw ArgumentError.value(paddingPoints, 'paddingPoints');
  }
  if (page.document.cos.populatedRanges != null) return null;
  final size = PdfPageRenderer.pageSize(page);
  if (!size.width.isFinite ||
      !size.height.isFinite ||
      size.width <= 0 ||
      size.height <= 0) {
    return null;
  }

  // Keep one bounded RGBA render at a time, and do not downsample pages
  // enough to risk silently dropping small marks on very large plots: at a
  // quarter pixel per point a 0.1pt line still darkens its pixels by ~6
  // levels, above the 2-level threshold below. That covers sheets up to
  // about 11 m on an edge, so long plots (the reason to crop) are in range.
  const maxPixels = 8 * 1024 * 1024;
  const maxEdge = 8192;
  const minScale = 0.25;
  final scale = math.min(
    2.0,
    math.min(
      math.sqrt(maxPixels / (size.width * size.height)),
      maxEdge / math.max(size.width, size.height),
    ),
  );
  if (scale < minScale) return null;

  ui.Image? image;
  try {
    image = await PdfPageRenderer.renderImageWithPlan(
      page,
      plan: const PdfPageRenderPlan(),
      pixelRatio: scale,
      cacheImages: false,
    );
    final width = image.width;
    final height = image.height;
    final data = await readImagePixels(image);
    if (data == null || data.lengthInBytes != width * height * 4) return null;
    final rgba =
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    var left = width;
    var top = height;
    var right = -1;
    var bottom = -1;
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final offset = (y * width + x) * 4;
        final alpha = rgba[offset + 3];
        // Premultiplied RGBA: alpha - channel is the deficit over white.
        // This excludes transparent/white fractional pixels at sheet edges.
        if (alpha - rgba[offset] < 2 &&
            alpha - rgba[offset + 1] < 2 &&
            alpha - rgba[offset + 2] < 2) {
          continue;
        }
        left = math.min(left, x);
        right = math.max(right, x);
        top = math.min(top, y);
        bottom = math.max(bottom, y);
      }
    }
    if (right < left || bottom < top) return null;

    final geometry = PdfPageGeometry(
      cropBox: page.cropBox,
      rotation: page.rotation,
      viewSize: size,
    );
    final crop = page.cropBox;
    final artwork = geometry.toPageRect(ui.Rect.fromLTRB(
      left / scale,
      top / scale,
      (right + 1) / scale,
      (bottom + 1) / scale,
    ));
    var content = artwork.intersect(crop);
    // Keep editable annotation geometry too, especially faint or print-only
    // marks that contribute too few visible pixels to the scan above.
    for (final mark in page.annotations) {
      // Only marks that can draw: a closed Popup's rect (Acrobat parks it in
      // the margin), a Link's hot area and NoView annotations paint nothing,
      // and anything visible of them is already in the raster scan above.
      if (mark.isHidden ||
          mark.isNoView ||
          mark.subtype == 'Popup' ||
          mark.subtype == 'Link') {
        continue;
      }
      final visible = mark.rect.intersect(crop);
      if (visible.width <= 0 || visible.height <= 0) continue;
      content = PdfRect(
        math.min(content.left, visible.left),
        math.min(content.bottom, visible.bottom),
        math.max(content.right, visible.right),
        math.max(content.top, visible.top),
      );
    }
    // Include one pixel of sampling uncertainty as well as user padding.
    final pad = paddingPoints + 1 / scale;
    final result = PdfRect(
      content.left - pad,
      content.bottom - pad,
      content.right + pad,
      content.top + pad,
    ).intersect(crop);
    if (result.width <= 0 ||
        result.height <= 0 ||
        crop.width - result.width < 1 && crop.height - result.height < 1) {
      return null;
    }
    return result;
  } on Exception {
    // Invalid image/render data is not evidence that a page has no marks.
    return null;
  } finally {
    image?.dispose();
  }
}
