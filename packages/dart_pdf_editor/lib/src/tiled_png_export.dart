import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart' show getCrc32;
import 'package:pdf_document/pdf_document.dart';

import 'export_zlib.dart';
import 'renderer.dart';

/// Bound GPU surfaces and retain just one row band plus the compressed PNG.
/// The engine's full-page surface silently clamps at 16384 on either edge.
Future<Uint8List> exportTiledPng(
  PdfPage page,
  PdfPageRenderPlan plan,
  double ratio,
  int width,
  int height,
) async {
  final png = BytesBuilder(copy: false)
    ..add(const [137, 80, 78, 71, 13, 10, 26, 10]);
  final header = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, 8)
    ..setUint8(9, 6); // 8-bit straight RGBA.
  _chunk(png, 'IHDR', header.buffer.asUint8List());
  final ppm = (ratio * 72 / 0.0254).round();
  final density = ByteData(9)
    ..setUint32(0, ppm)
    ..setUint32(4, ppm)
    ..setUint8(8, 1);
  _chunk(png, 'pHYs', density.buffer.asUint8List());
  final picture = await PdfPageRenderer.renderPictureWithPlan(
    page,
    PdfPageRenderPlan(
      paper: false,
      annotations: plan.annotations,
      rotation: plan.rotation,
    ),
    maxImagePixelRatio: ratio,
    devicePixelRatio: ratio,
  );
  try {
    // IDAT chunks are consecutive pieces of a single zlib stream, not
    // individual zlib streams. Cap compressed output because the public API
    // returns all encoded bytes, even though raw pixels are never retained.
    await for (final block in deflateExportRows(
        _scanlines(picture, plan.pageColor, ratio, width, height))) {
      if (block.isEmpty) continue;
      if (png.length + block.length + 24 > 96 * 1024 * 1024) {
        throw StateError('PNG export exceeds 96 MiB; choose a lower DPI');
      }
      _chunk(png, 'IDAT', block);
    }
  } finally {
    picture.dispose();
  }
  _chunk(png, 'IEND', const []);
  return png.takeBytes();
}

void _chunk(BytesBuilder sink, String tag, List<int> bytes) {
  final name = tag.codeUnits;
  final length = ByteData(4)..setUint32(0, bytes.length);
  final crc = ByteData(4)..setUint32(0, getCrc32(bytes, getCrc32(name)));
  sink
    ..add(length.buffer.asUint8List())
    ..add(name)
    ..add(bytes)
    ..add(crc.buffer.asUint8List());
}

Stream<Uint8List> _scanlines(
  ui.Picture source,
  ui.Color paper,
  double ratio,
  int width,
  int height,
) async* {
  const tileWidth = 2048;
  const bleed = 3;
  final stride = width * 4 + 1; // filter byte 0 at the start of every row.
  // Every tile replays the whole page picture, so the tile count - not the
  // band size - is what an export costs. Bands are as tall as a tile (up to
  // 2048 rows) while one band stays under 64 MiB, so a 4961x7016 export is
  // 12 tiles rather than 84, and a 14142x14142 one 84 rather than about 900.
  final bandHeight =
      math.max(1, math.min(tileWidth, (64 * 1024 * 1024) ~/ stride));
  for (var y = 0; y < height; y += bandHeight) {
    final rows = math.min(bandHeight, height - y);
    final band = Uint8List(stride * rows);
    for (var x = 0; x < width; x += tileWidth) {
      final cols = math.min(tileWidth, width - x);
      final left = math.min(bleed, x);
      final top = math.min(bleed, y);
      final right = math.min(bleed, width - x - cols);
      final bottom = math.min(bleed, height - y - rows);
      final rasterWidth = left + cols + right;
      final rasterHeight = top + rows + bottom;
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder)
        // Paint paper on all output pixels, including at fractional edges.
        ..drawColor(paper, ui.BlendMode.src)
        // Integer translation in raster space, one global sample grid.
        ..translate((left - x).toDouble(), (top - y).toDouble())
        ..scale(ratio)
        ..drawPicture(source);
      final pic = recorder.endRecording();
      ui.Image? image;
      try {
        image = await pic.toImage(rasterWidth, rasterHeight);
        final data =
            await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
        if (data == null ||
            data.lengthInBytes != rasterWidth * rasterHeight * 4) {
          throw StateError('could not read PNG export tile');
        }
        final rgba =
            data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
        if (paper.a == 1 && !_hasVisiblePixel(rgba)) {
          throw StateError('PNG renderer returned a transparent tile');
        }
        for (var row = 0; row < rows; row++) {
          final start = row * stride + 1 + x * 4;
          final sourceStart = ((row + top) * rasterWidth + left) * 4;
          band.setRange(start, start + cols * 4, rgba, sourceStart);
        }
      } finally {
        image?.dispose();
        pic.dispose();
      }
    }
    yield band;
  }
}

bool _hasVisiblePixel(Uint8List rgba) {
  for (var i = 3; i < rgba.length; i += 4) {
    if (rgba[i] != 0) return true;
  }
  return false;
}
