// vello_hybrid-style sparse-strip generation: the CPU fine-rasterizes each
// fill into 4-px-tall strip rows (font-rs signed-area accumulation +
// prefix sum), then emits a compact SoA strip list where fully-covered
// runs carry no alpha bytes and mixed columns append 4 coverage bytes
// (one RGBA8888 texel) to a shared alpha atlas. A GPU consumer draws every
// strip as a quad and samples the atlas; a CPU consumer can composite the
// strips directly. Pure Dart - no dart:ui, no dart:io.
//
// Layout (all SoA, reused across pages):
//  - xy:          x | y<<16 (u16|u16), strip origin in device px, y = row top
//  - widthFlags:  width in columns (u16) | stripFlagSolid | stripFlagEvenOdd
//  - alphaOffset: column index into [StripBuffer.alphas] (4 bytes/column),
//                 or [stripSolidSentinel] for solid strips
//  - color:       premultiplied RGBA8 in memory byte order r,g,b,a
//                 (little-endian u32 r | g<<8 | b<<16 | a<<24)
//  - alphas:      column-major coverage, 4 bytes per column = one RGBA8888
//                 texel (byte k = scanline k of the strip row)
import 'dart:math' as math;
import 'dart:typed_data';

import '../color.dart';
import '../matrix.dart';
import '../path.dart';
import 'flatten.dart';
import 'stroke_contours.dart';

/// widthFlags bit: strip is fully covered - no alpha bytes, alphaOffset is
/// [stripSolidSentinel].
const int stripFlagSolid = 0x10000;

/// widthFlags bit: the fill that produced this strip used the even-odd rule
/// (informational - coverage is already resolved CPU-side).
const int stripFlagEvenOdd = 0x20000;

/// alphaOffset value for solid strips.
const int stripSolidSentinel = 0xFFFFFFFF;

/// Packs [color] at [alpha] into premultiplied RGBA8 (r | g<<8 | b<<16 |
/// a<<24 - RGBA8888 memory byte order on little-endian targets).
int premulRgba8(PdfColor color, double alpha) {
  final af = alpha < 0 ? 0.0 : (alpha > 1 ? 1.0 : alpha);
  final a = (af * 255 + 0.5).toInt();
  int chan(double c) {
    final v = c < 0 ? 0.0 : (c > 1 ? 1.0 : c);
    return ((v * 255 + 0.5).toInt() * a + 127) ~/ 255;
  }

  return chan(color.red) |
      (chan(color.green) << 8) |
      (chan(color.blue) << 16) |
      (a << 24);
}

/// The strip list under construction. Typed arrays grow geometrically and
/// are reused across pages ([reset] keeps capacity).
class StripBuffer {
  int length = 0;
  Uint32List xy = Uint32List(1024);
  Uint32List widthFlags = Uint32List(1024);
  Uint32List alphaOffset = Uint32List(1024);
  Uint32List color = Uint32List(1024);

  // Alpha atlas kept as u32 texels so solid/mixed columns append with one
  // 4-byte store; exposed as bytes for RGBA8888 upload.
  Uint32List _alphaTexels = Uint32List(4096);
  int alphaColumns = 0;

  /// Column-major coverage bytes (4 per column); length = 4 * alphaColumns.
  Uint8List get alphas => Uint8List.sublistView(_alphaTexels, 0, alphaColumns);

  /// The alpha atlas as whole texels (one u32 per column).
  Uint32List get alphaTexels =>
      Uint32List.sublistView(_alphaTexels, 0, alphaColumns);

  void reset() {
    length = 0;
    alphaColumns = 0;
  }

  void _ensureStrips(int extra) {
    if (length + extra <= xy.length) return;
    var cap = xy.length * 2;
    while (cap < length + extra) {
      cap *= 2;
    }
    xy = Uint32List(cap)..setRange(0, length, xy);
    widthFlags = Uint32List(cap)..setRange(0, length, widthFlags);
    alphaOffset = Uint32List(cap)..setRange(0, length, alphaOffset);
    color = Uint32List(cap)..setRange(0, length, color);
  }

  void _emit(int x, int y, int width, int flags, int alphaOff, int rgba) {
    _ensureStrips(1);
    final n = length;
    xy[n] = x | (y << 16);
    widthFlags[n] = width | flags;
    alphaOffset[n] = alphaOff;
    color[n] = rgba;
    length = n + 1;
  }

  void _appendTexel(int texel) {
    if (alphaColumns == _alphaTexels.length) {
      _alphaTexels = Uint32List(_alphaTexels.length * 2)
        ..setRange(0, alphaColumns, _alphaTexels);
    }
    _alphaTexels[alphaColumns++] = texel;
  }

  void _appendTexels(Uint32List texels) {
    final need = alphaColumns + texels.length;
    if (need > _alphaTexels.length) {
      var cap = _alphaTexels.length * 2;
      while (cap < need) {
        cap *= 2;
      }
      _alphaTexels = Uint32List(cap)..setRange(0, alphaColumns, _alphaTexels);
    }
    _alphaTexels.setRange(alphaColumns, need, texels);
    alphaColumns = need;
  }
}

/// Fine-rasterizes fills, strokes, and glyph outlines into a [StripBuffer].
///
/// Per fill: flatten to device-space edges (Wang's bound, same semantics as
/// [flattenPath]) -> clip to the viewport (x-clipping projects offscreen
/// portions onto the viewport edge so winding is preserved) -> y-slice
/// edges into 4-px strip rows via intrusive typed-array linked lists ->
/// font-rs signed-area accumulation into a reused Float32List (4 scanlines
/// x row width) -> per-column prefix sum -> fill rule (nonzero
/// `min(1,|w|)`, even-odd triangle wave `|w - 2 round(w/2)|`) -> strip
/// emission (zero runs skipped, all-255 runs of >= 2 columns become solid
/// strips, mixed columns append alpha texels). Only the touched accumulator
/// span is zeroed behind the scan.
class StripGenerator {
  final StripBuffer strips = StripBuffer();

  /// Replayable glyph strip cache consulted by [fillOutline]. Defaults to
  /// the process-wide [GlyphStripCache.shared]; set null to rasterize every
  /// glyph directly (unquantized - the pre-cache behavior).
  GlyphStripCache? glyphCache = GlyphStripCache.shared;

  /// Replayable stroke/fill strip cache consulted by [fillPath] and
  /// [strokePath] for small paths (repeated CAD symbols, hatch strokes,
  /// dimension arrows). Content-keyed - repeated geometry rarely shares
  /// object identity, so the key is the translation-invariant quantized
  /// outline (1/64 px deltas from the first point) plus stroke/fill
  /// parameters and a 1/8-px anchor subpixel phase (the glyph cache's
  /// scheme, finer grid; y phase stays within the 4-px strip row so
  /// replays are row-aligned). Set null to rasterize every path directly (unquantized).
  ShapeStripCache? shapeCache = ShapeStripCache.shared;

  int _width = 0;
  int _height = 0;
  int _rowCount = 0;
  int _stride = 0;

  Float32List _accum = Float32List(0);
  Int32List _rowHead = Int32List(0);
  Int32List _rowMinX = Int32List(0);
  Int32List _rowMaxX = Int32List(0);
  Int32List _dirtyRows = Int32List(256);
  int _dirtyCount = 0;

  // Edge nodes, y-sliced per row: x0, y0, x1, y1 (y row-local 0..4, in the
  // edge's own direction so the winding sign survives slicing).
  Float32List _nodes = Float32List(4096);
  Int32List _nodeNext = Int32List(1024);
  int _nodeCount = 0;

  // Pen state for the direct flatten-into-edges path.
  double _penX = 0, _penY = 0, _startX = 0, _startY = 0;
  bool _subpathOpen = false;

  final StrokeContours _contours = StrokeContours();

  int get width => _width;
  int get height => _height;

  /// Number of 4-px strip rows covering the viewport.
  int get rowCount => _rowCount;

  /// Starts a new page/batch: sets the device viewport (pixels) and clears
  /// the strip buffer. Scratch buffers are kept and only grow.
  void begin(int width, int height) {
    _width = width;
    _height = height;
    _rowCount = (height + 3) >> 2;
    _stride = width + 2;
    if (_accum.length < 4 * _stride) {
      _accum = Float32List(4 * _stride);
    } else {
      _accum.fillRange(0, 4 * _stride, 0); // defensive: restore invariant
    }
    if (_rowHead.length < _rowCount) {
      _rowHead = Int32List(_rowCount);
      _rowMinX = Int32List(_rowCount);
      _rowMaxX = Int32List(_rowCount);
    }
    _rowHead.fillRange(0, _rowCount, -1);
    _dirtyCount = 0;
    _nodeCount = 0;
    strips.reset();
  }

  /// Fills [path] (page space) mapped through [transform] into device
  /// space. [rgba] is a premultiplied color from [premulRgba8].
  ///
  /// With a [shapeCache] attached (the default), small paths are memoized
  /// by content (quantized outline + subpixel phase) and replayed with an
  /// integer translate + color override; see [ShapeStripCache].
  void fillPath(PdfPath path, PdfMatrix transform, PdfFillRule rule, int rgba,
      {double tolerance = 0.25}) {
    if (path.isEmpty || _rowCount == 0) return;
    final cache = shapeCache;
    if (cache != null &&
        path.segmentCount <= ShapeStripCache.maxSegments &&
        _shapeCached(cache, path, transform, rule, null, rgba, tolerance)) {
      return;
    }
    _fillPathDirect(path, transform, rule, rgba, tolerance);
  }

  void _fillPathDirect(PdfPath path, PdfMatrix transform, PdfFillRule rule,
      int rgba, double tolerance) {
    // The bbox pre-cull is a full extra pass over the path; for tiny paths
    // (the CAD common case: 4-segment quads by the tens of thousands)
    // flatten-and-bin is just as cheap and the binning clips anyway.
    if (path.segmentCount > 8 && _cullPath(path, transform)) return;
    _flattenEdges(path, transform, tolerance);
    _finishShape(rule, rgba);
  }

  /// Strokes [path] (page space, stroke parameters in page space like
  /// [PdfDevice.strokePath]) by expanding to closed contours and filling
  /// them nonzero.
  ///
  /// Cached like [fillPath] when a [shapeCache] is attached; stroke
  /// parameters (device width, caps, joins, dashes - quantized to 1/64 px)
  /// join the content key.
  void strokePath(PdfPath path, PdfMatrix transform, PdfStroke stroke, int rgba,
      {double tolerance = 0.25}) {
    if (path.isEmpty || _rowCount == 0) return;
    final cache = shapeCache;
    if (cache != null &&
        path.segmentCount <= ShapeStripCache.maxSegments &&
        _shapeCached(cache, path, transform, PdfFillRule.nonzero, stroke, rgba,
            tolerance)) {
      return;
    }
    _strokePathDirect(path, transform, stroke, rgba, tolerance);
  }

  void _strokePathDirect(PdfPath path, PdfMatrix transform, PdfStroke stroke,
      int rgba, double tolerance) {
    final sf = transform.scaleFactor;
    var subs = flattenPath(path, transform, tolerance: tolerance);
    if (subs.isEmpty) return;
    if (stroke.dashArray.isNotEmpty && stroke.dashArray.any((d) => d > 0)) {
      subs = dashSubpaths(subs, [for (final d in stroke.dashArray) d * sf],
          stroke.dashPhase * sf);
    }
    _contours.clear();
    strokeToContours(subs,
        width: stroke.width * sf,
        cap: stroke.cap,
        join: stroke.join,
        miterLimit: stroke.miterLimit,
        out: _contours);
    fillContours(_contours, rgba);
  }

  /// Fills already-flattened device-space subpaths (each implicitly
  /// closed - PDF fill semantics).
  void fillSubpaths(List<FlatSubpath> subpaths, PdfFillRule rule, int rgba) {
    if (subpaths.isEmpty || _rowCount == 0) return;
    for (final sub in subpaths) {
      _addRing(sub.points, 0, sub.points.length);
    }
    _finishShape(rule, rgba);
  }

  /// Fills stroke-expansion [contours] (device space) with the nonzero rule.
  void fillContours(StrokeContours contours, int rgba) {
    if (contours.isEmpty || _rowCount == 0) return;
    for (var i = 0; i < contours.ringCount; i++) {
      _addRingBuilder(
          contours.points, contours.ringStart(i), contours.ringEnd(i));
    }
    _finishShape(PdfFillRule.nonzero, rgba);
  }

  /// Fills a cached em-space glyph [outline] through [emToDevice]
  /// (em space -> device pixels): transform-and-bin, no re-flattening.
  /// Glyph outlines fill nonzero (§9.4).
  ///
  /// With a [glyphCache] attached (the default), the glyph's emitted strips
  /// are memoized per (outline identity, matrix quantized to 1/64,
  /// subpixel offset quantized to 1/4 px) and replayed with an integer
  /// translate + color override - repeat occurrences skip flattening,
  /// binning, and fine raster entirely. Quantization moves a glyph by at
  /// most 1/8 px; glyphs that leave the viewport (or exceed 512 px a side)
  /// bypass the cache and render directly, unquantized.
  void fillOutline(FlattenedOutline outline, PdfMatrix emToDevice, int rgba) {
    if (_rowCount == 0) return;
    final cache = glyphCache;
    if (cache == null) {
      _fillOutlineDirect(outline, emToDevice, rgba);
      return;
    }
    _fillOutlineCached(cache, outline, emToDevice, rgba);
  }

  void _fillOutlineDirect(
      FlattenedOutline outline, PdfMatrix emToDevice, int rgba) {
    final a = emToDevice.a, b = emToDevice.b, c = emToDevice.c;
    final d = emToDevice.d, e = emToDevice.e, f = emToDevice.f;
    var any = false;
    for (final sub in outline.subpaths) {
      final p = sub.points;
      final n = p.length;
      if (n < 4) continue;
      var firstX = 0.0, firstY = 0.0, prevX = 0.0, prevY = 0.0;
      for (var i = 0; i < n; i += 2) {
        final px = p[i], py = p[i + 1];
        final x = a * px + c * py + e;
        final y = b * px + d * py + f;
        if (i == 0) {
          firstX = prevX = x;
          firstY = prevY = y;
        } else {
          _edge(prevX, prevY, x, y);
          prevX = x;
          prevY = y;
        }
      }
      if (prevX != firstX || prevY != firstY) {
        _edge(prevX, prevY, firstX, firstY);
      }
      any = true;
    }
    if (any) _finishShape(PdfFillRule.nonzero, rgba);
  }

  /// Cache-or-build-and-replay path of [fillOutline].
  void _fillOutlineCached(GlyphStripCache cache, FlattenedOutline outline,
      PdfMatrix emToDevice, int rgba) {
    final bounds = outline.bounds;
    if (bounds == null) return;

    // Quantize: 2x2 in 1/64 steps, x offset in 1/4 px, y offset in 1/4 px
    // within its 4-px strip row (strip y stays row-aligned under the
    // integer part of the translate).
    final qa = (emToDevice.a * 64).round();
    final qb = (emToDevice.b * 64).round();
    final qc = (emToDevice.c * 64).round();
    final qd = (emToDevice.d * 64).round();
    var ix = emToDevice.e.floor();
    var qx = ((emToDevice.e - ix) * 4).round();
    if (qx == 4) {
      ix += 1;
      qx = 0;
    }
    var iy = 4 * (emToDevice.f / 4).floor();
    var qy = ((emToDevice.f - iy) * 4).round();
    if (qy == 16) {
      iy += 4;
      qy = 0;
    }

    // Quantized matrix in the glyph-local frame (origin before the shift).
    final la = qa / 64.0, lb = qb / 64.0, lc = qc / 64.0, ld = qd / 64.0;
    final lx = qx * 0.25, ly = qy * 0.25;
    // Device-space bbox of the em bounds through the local matrix.
    final x0 = la * bounds.left + lc * bounds.top + lx;
    final y0 = lb * bounds.left + ld * bounds.top + ly;
    final x1 = la * bounds.right + lc * bounds.top + lx;
    final y1 = lb * bounds.right + ld * bounds.top + ly;
    final x2 = la * bounds.left + lc * bounds.bottom + lx;
    final y2 = lb * bounds.left + ld * bounds.bottom + ly;
    final x3 = la * bounds.right + lc * bounds.bottom + lx;
    final y3 = lb * bounds.right + ld * bounds.bottom + ly;
    var minX = x0, maxX = x0, minY = y0, maxY = y0;
    if (x1 < minX) minX = x1;
    if (x1 > maxX) maxX = x1;
    if (y1 < minY) minY = y1;
    if (y1 > maxY) maxY = y1;
    if (x2 < minX) minX = x2;
    if (x2 > maxX) maxX = x2;
    if (y2 < minY) minY = y2;
    if (y2 > maxY) maxY = y2;
    if (x3 < minX) minX = x3;
    if (x3 > maxX) maxX = x3;
    if (y3 < minY) minY = y3;
    if (y3 > maxY) maxY = y3;
    if (!(minX.isFinite && minY.isFinite && maxX.isFinite && maxY.isFinite)) {
      return;
    }
    // Row-aligned local origin shift so the glyph rasters at non-negative
    // coordinates in a tight scratch viewport.
    final sx = minX.floor();
    final sy = 4 * (minY / 4).floor();
    final w = maxX.ceil() - sx + 1;
    final h = maxY.ceil() - sy + 1;
    final dx = ix + sx, dy = iy + sy; // replay translate (dy multiple of 4)
    if (w > GlyphStripCache.maxGlyphSide ||
        h > GlyphStripCache.maxGlyphSide ||
        dx < 0 ||
        dy < 0 ||
        dx + w > _width ||
        dy + h > _rowCount * 4) {
      cache.bypasses++;
      _fillOutlineDirect(outline, emToDevice, rgba);
      return;
    }

    final key = (outline, qa, qb, qc, qd, qx, qy);
    var entry = cache._lookup(key);
    if (entry == null) {
      // Cache on second sight: one-shot keys (CAD labels at continuous
      // positions blow the subpixel key space) would pay the build/store
      // cost for nothing - first occurrence rasters directly, using the
      // same quantized matrix so the glyph doesn't shift when its later
      // occurrences replay from the cache.
      if (!cache._secondSight(
          identityHashCode(outline), qa, qb, qc, qd, qx, qy)) {
        _fillOutlineDirect(
            outline, PdfMatrix(la, lb, lc, ld, ix + lx, iy + ly), rgba);
        return;
      }
      final local = PdfMatrix(la, lb, lc, ld, lx - sx, ly - sy);
      entry = cache._build(key, outline, local, w, h);
    }
    _replayGlyph(entry, dx, dy, rgba);
  }

  /// Copies a cached glyph's strips into the main buffer with an integer
  /// translate and the current color.
  void _replayGlyph(CachedGlyphStrips g, int dx, int dy, int rgba) =>
      _replayStrips(g.data, g.stripCount, g.alphaTexelCount, dx, dy, rgba);

  /// Copies a relocatable strip blob (`[xy | widthFlags | alphaOffset |
  /// alphaTexels]`, [n] strips) into the main buffer with an integer
  /// translate and a color override.
  void _replayStrips(
      Uint32List data, int n, int alphaTexelCount, int dx, int dy, int rgba) {
    if (n == 0) return;
    final buf = strips;
    final alphaBase = buf.alphaColumns;
    buf._appendTexels(
        Uint32List.sublistView(data, 3 * n, 3 * n + alphaTexelCount));
    buf._ensureStrips(n);
    var at = buf.length;
    final xy = buf.xy, wf = buf.widthFlags, ao = buf.alphaOffset;
    final col = buf.color;
    final dxy = dx | (dy << 16);
    for (var i = 0; i < n; i++) {
      xy[at] = data[i] + dxy;
      wf[at] = data[n + i];
      final a = data[2 * n + i];
      ao[at] = a == stripSolidSentinel ? a : a + alphaBase;
      col[at] = rgba;
      at++;
    }
    buf.length = at;
  }

  // ---- content-keyed stroke/fill strip cache -----------------------------

  /// Scratch content record for the shape under consideration; layout in
  /// [ShapeStripCache]'s doc comment. Reused across draws.
  Int32List _shapeBuf = Int32List(512);
  int _shapeLen = 0;

  void _shapePush(int v) {
    if (_shapeLen == _shapeBuf.length) {
      _shapeBuf = Int32List(_shapeBuf.length * 2)
        ..setRange(0, _shapeLen, _shapeBuf);
    }
    _shapeBuf[_shapeLen++] = v;
  }

  /// Tries the content-keyed cache path for a fill ([stroke] null) or
  /// stroke. Returns true when the draw was fully handled (replayed, or
  /// rasterized from the quantized content record); false sends the caller
  /// to the direct, unquantized path (offscreen/oversized/degenerate
  /// shapes - mirroring the glyph cache's bypass).
  bool _shapeCached(ShapeStripCache cache, PdfPath path, PdfMatrix m,
      PdfFillRule rule, PdfStroke? stroke, int rgba, double tolerance) {
    // ---- build the content record (one transform pass over the path) ----
    _shapeLen = 0;
    final isStroke = stroke != null;
    _shapePush((rule == PdfFillRule.evenOdd ? 1 : 0) | (isStroke ? 2 : 0));
    _shapePush((tolerance * 1024).round());
    final qxSlot = _shapeLen;
    _shapePush(0); // qx - patched below once the anchor is known
    final qySlot = _shapeLen;
    _shapePush(0); // qy
    var qWidth = 0, qCap = 0, qJoin = 0, qMiter = 0;
    if (isStroke) {
      final sf = m.scaleFactor;
      qWidth = (stroke.width * sf * 64).round();
      if (qWidth < 0 || qWidth > ShapeStripCache.maxShapeSide << 6) {
        cache.bypasses++;
        return false;
      }
      qCap = stroke.cap;
      qJoin = stroke.join;
      qMiter = (stroke.miterLimit * 64).round().clamp(0, 1 << 20);
      _shapePush(qWidth);
      _shapePush(qCap);
      _shapePush(qJoin);
      _shapePush(qMiter);
      _shapePush(
          (stroke.dashPhase * sf * 64).round().clamp(-(1 << 26), 1 << 26));
      _shapePush(stroke.dashArray.length);
      for (final d in stroke.dashArray) {
        _shapePush((d * sf * 64).round().clamp(-(1 << 26), 1 << 26));
      }
    }
    var hasAnchor = false;
    var ax = 0.0, ay = 0.0;
    var minDx = 0, maxDx = 0, minDy = 0, maxDy = 0;
    // Whether the stroke can produce joins (>= 2 drawing segments in one
    // subpath, a closing join, or a cubic - whose flattening joins at every
    // polyline vertex). Single straight hatch/dimension segments - the hot
    // CAD case - have none, so they skip the conservative miter pad.
    var hasJoins = false;
    var subpathDraws = 0;
    // Quantized deltas beyond ~262k px can't be a cacheable small shape
    // (and could stress 32-bit storage) - bail to the direct path.
    const limit = 1 << 24;
    var ok = true;
    void pt(double x, double y) {
      final dx = m.transformX(x, y), dy = m.transformY(x, y);
      if (!dx.isFinite || !dy.isFinite) {
        ok = false;
        return;
      }
      if (!hasAnchor) {
        ax = dx;
        ay = dy;
        hasAnchor = true;
      }
      final qdx = ((dx - ax) * 64).round();
      final qdy = ((dy - ay) * 64).round();
      if (qdx.abs() > limit || qdy.abs() > limit) {
        ok = false;
        return;
      }
      if (qdx < minDx) minDx = qdx;
      if (qdx > maxDx) maxDx = qdx;
      if (qdy < minDy) minDy = qdy;
      if (qdy > maxDy) maxDy = qdy;
      _shapePush(qdx);
      _shapePush(qdy);
    }

    final cursor = path.cursor();
    while (cursor.moveNext()) {
      switch (cursor.verb) {
        case PdfPathVerb.moveTo:
          _shapePush(_shapeOpMove);
          subpathDraws = 0;
          pt(cursor.x1, cursor.y1);
        case PdfPathVerb.lineTo:
          _shapePush(_shapeOpLine);
          if (++subpathDraws >= 2) hasJoins = true;
          pt(cursor.x1, cursor.y1);
        case PdfPathVerb.cubicTo:
          _shapePush(_shapeOpCubic);
          hasJoins = true;
          pt(cursor.x1, cursor.y1);
          pt(cursor.x2, cursor.y2);
          pt(cursor.x3, cursor.y3);
        case PdfPathVerb.close:
          _shapePush(_shapeOpClose);
          if (subpathDraws >= 1) hasJoins = true;
      }
      if (!ok) return false;
    }
    if (!hasAnchor) return false;

    // ---- anchor subpixel phase (the glyph cache's scheme, at 1/8 px:
    // fills/strokes shift whole long edges when snapped, and the coarser
    // 1/4-px grid measurably moved Ghent parity page means; 1/8 px halves
    // the error for a 4x key-space cost the hit rates absorb). The y phase
    // stays within the 4-px strip row so replays are row-aligned. ----
    var ix = ax.floor();
    var qx = ((ax - ix) * 8).round();
    if (qx == 8) {
      ix += 1;
      qx = 0;
    }
    var iy = 4 * (ay / 4).floor();
    var qy = ((ay - iy) * 8).round();
    if (qy == 32) {
      iy += 4;
      qy = 0;
    }
    _shapeBuf[qxSlot] = qx;
    _shapeBuf[qySlot] = qy;

    // ---- local-frame bounds (from quantized content only, so every
    // occurrence of a key derives the identical build frame) ----
    final lx = qx * 0.125, ly = qy * 0.125;
    var minX = lx + minDx / 64.0, maxX = lx + maxDx / 64.0;
    var minY = ly + minDy / 64.0, maxY = ly + maxDy / 64.0;
    if (isStroke) {
      final width = qWidth / 64.0;
      final hw = (width <= 0 ? 1.0 : width) / 2;
      final joinFactor =
          hasJoins && qJoin == 0 ? math.max(qMiter / 64.0, 1.0) : 1.0;
      final capFactor = qCap == 2 ? 1.4143 : 1.0;
      final pad = hw * math.max(joinFactor, capFactor) + 1.0;
      minX -= pad;
      minY -= pad;
      maxX += pad;
      maxY += pad;
    }
    final sx = minX.floor();
    final sy = 4 * (minY / 4).floor();
    final w = maxX.ceil() - sx + 1;
    final h = maxY.ceil() - sy + 1;
    final dx = ix + sx, dy = iy + sy; // replay translate (dy multiple of 4)
    final viewportHeight = _rowCount * 4;
    if (dx + w <= 0 || dy + h <= 0 || dx >= _width || dy >= viewportHeight) {
      // The cache probe already paid the transformed-bounds walk. Treat a
      // wholly offscreen shape as handled here instead of reporting a cache
      // bypass and walking/flattening it all over again in the direct path.
      // This is the dominant deep-zoom CAD shape: tens of thousands of tiny
      // strokes spread across a wide sheet, with only one viewport visible.
      cache.viewportCulls++;
      return true;
    }
    if (w > ShapeStripCache.maxShapeSide ||
        h > ShapeStripCache.maxShapeSide ||
        dx < 0 ||
        dy < 0 ||
        dx + w > _width ||
        dy + h > viewportHeight) {
      cache.bypasses++;
      return false;
    }

    final hash = _shapeHash(_shapeBuf, _shapeLen);
    final entry = cache._peek(hash);
    if (entry != null) {
      if (_shapeContentEquals(entry.content, _shapeBuf, _shapeLen)) {
        cache.hits++;
        cache._promote(hash, entry);
        _replayStrips(
            entry.data, entry.stripCount, entry.alphaTexelCount, dx, dy, rgba);
        return true;
      }
      // 32-bit hash collision between distinct shapes: never replay - render
      // this draw from its own quantized content. The stored entry stays.
      cache.collisions++;
      _rasterShapeContent(
          _shapeBuf, _shapeLen, ix.toDouble(), iy.toDouble(), rgba);
      return true;
    }
    if (!cache._secondSight(hash)) {
      // First sight renders directly - but from the same quantized content,
      // so this draw is byte-identical to the replays that follow once the
      // key recurs (cache state never shifts pixels between renders).
      _rasterShapeContent(
          _shapeBuf, _shapeLen, ix.toDouble(), iy.toDouble(), rgba);
      return true;
    }
    final built = cache._build(_shapeBuf, _shapeLen, hash, sx, sy, w, h);
    _replayStrips(
        built.data, built.stripCount, built.alphaTexelCount, dx, dy, rgba);
    return true;
  }

  static bool _shapeContentEquals(Int32List stored, Int32List buf, int len) {
    if (stored.length != len) return false;
    for (var i = 0; i < len; i++) {
      if (stored[i] != buf[i]) return false;
    }
    return true;
  }

  /// Jenkins one-at-a-time over the content ints; every step stays within
  /// 32 bits (web-safe - no products past 2^53).
  static int _shapeHash(Int32List c, int len) {
    var h = 0x811c9dc5;
    for (var i = 0; i < len; i++) {
      h = (h + (c[i] & 0xFFFFFFFF)) & 0xFFFFFFFF;
      h = (h + ((h << 10) & 0xFFFFFFFF)) & 0xFFFFFFFF;
      h ^= h >>> 6;
    }
    h = (h + ((h << 3) & 0xFFFFFFFF)) & 0xFFFFFFFF;
    h ^= h >>> 11;
    h = (h + ((h << 15) & 0xFFFFFFFF)) & 0xFFFFFFFF;
    return h;
  }

  static const int _shapeOpMove = 0;
  static const int _shapeOpLine = 1;
  static const int _shapeOpCubic = 2;
  static const int _shapeOpClose = 3;

  /// Rasterizes a shape content record with its anchor placed at
  /// `(ox + qx/4, oy + qy/4)`: the first-sight/collision path passes the
  /// anchor's integer device position, the cache build passes the local
  /// frame shift. Mirrors the direct paths' semantics exactly (fill: pen
  /// survives a close; stroke: flattenPath's close-is-final rule).
  void _rasterShapeContent(
      Int32List c, int len, double ox, double oy, int rgba) {
    final flags = c[0];
    final tolerance = c[1] / 1024.0;
    final bx = ox + c[2] * 0.125;
    final by = oy + c[3] * 0.125;
    var p = 4;
    if (flags & 2 != 0) {
      final width = c[p++] / 64.0;
      final cap = c[p++];
      final join = c[p++];
      final miterLimit = c[p++] / 64.0;
      final phase = c[p++] / 64.0;
      final nDash = c[p++];
      List<double>? dashes;
      var anyDash = false;
      if (nDash > 0) {
        dashes = List<double>.filled(nDash, 0);
        for (var i = 0; i < nDash; i++) {
          final d = c[p++] / 64.0;
          dashes[i] = d;
          if (d > 0) anyDash = true;
        }
      }
      var subs = _flattenShapeContent(c, p, len, bx, by, tolerance);
      if (subs.isEmpty) return;
      if (anyDash) subs = dashSubpaths(subs, dashes!, phase);
      _contours.clear();
      strokeToContours(subs,
          width: width,
          cap: cap,
          join: join,
          miterLimit: miterLimit,
          out: _contours);
      fillContours(_contours, rgba);
    } else {
      _edgesFromShapeContent(c, p, len, bx, by, tolerance);
      _finishShape(
          flags & 1 != 0 ? PdfFillRule.evenOdd : PdfFillRule.nonzero, rgba);
    }
  }

  /// [flattenPath] semantics over a content record (device-space quantized
  /// points, already transformed).
  List<FlatSubpath> _flattenShapeContent(
      Int32List c, int start, int len, double bx, double by, double tolerance) {
    final out = <FlatSubpath>[];
    final scratch = DoubleBuilder(64);
    var hasSubpath = false;
    var closed = false;
    var startX = 0.0, startY = 0.0, lastX = 0.0, lastY = 0.0;

    void finish() {
      if (hasSubpath && scratch.length >= 4) {
        out.add(
            FlatSubpath(Float64List.fromList(scratch.view), closed: closed));
      }
      scratch.clear();
      hasSubpath = false;
      closed = false;
    }

    var p = start;
    while (p < len) {
      final op = c[p++];
      if (op == _shapeOpMove) {
        finish();
        lastX = startX = bx + c[p++] / 64.0;
        lastY = startY = by + c[p++] / 64.0;
        hasSubpath = true;
        scratch.add2(startX, startY);
      } else if (op == _shapeOpLine) {
        final x = bx + c[p++] / 64.0, y = by + c[p++] / 64.0;
        if (!hasSubpath) continue;
        lastX = x;
        lastY = y;
        scratch.add2(x, y);
      } else if (op == _shapeOpCubic) {
        final x1 = bx + c[p++] / 64.0, y1 = by + c[p++] / 64.0;
        final x2 = bx + c[p++] / 64.0, y2 = by + c[p++] / 64.0;
        final x3 = bx + c[p++] / 64.0, y3 = by + c[p++] / 64.0;
        if (!hasSubpath) continue;
        final d1 =
            math.max((lastX - 2 * x1 + x2).abs(), (lastY - 2 * y1 + y2).abs());
        final d2 = math.max((x1 - 2 * x2 + x3).abs(), (y1 - 2 * y2 + y3).abs());
        final d = math.max(d1, d2);
        final n = d <= tolerance
            ? 1
            : math.sqrt(3 * d / (4 * tolerance)).ceil().clamp(1, 128);
        for (var i = 1; i <= n; i++) {
          final t = i / n;
          final mt = 1 - t;
          final a = mt * mt * mt, b = 3 * mt * mt * t, cc = 3 * mt * t * t;
          final e = t * t * t;
          scratch.add2(a * lastX + b * x1 + cc * x2 + e * x3,
              a * lastY + b * y1 + cc * y2 + e * y3);
        }
        lastX = x3;
        lastY = y3;
      } else {
        // close
        if (!hasSubpath) continue;
        if (lastX != startX || lastY != startY) {
          scratch.add2(startX, startY);
        }
        closed = true;
        lastX = startX;
        lastY = startY;
        finish();
      }
    }
    finish();
    return out;
  }

  /// [_flattenEdges] semantics over a content record.
  void _edgesFromShapeContent(
      Int32List c, int start, int len, double bx, double by, double tolerance) {
    _subpathOpen = false;
    var p = start;
    while (p < len) {
      final op = c[p++];
      if (op == _shapeOpMove) {
        _closeSubpath();
        _penX = _startX = bx + c[p++] / 64.0;
        _penY = _startY = by + c[p++] / 64.0;
        _subpathOpen = true;
      } else if (op == _shapeOpLine) {
        final x = bx + c[p++] / 64.0, y = by + c[p++] / 64.0;
        if (!_subpathOpen) continue;
        _edge(_penX, _penY, x, y);
        _penX = x;
        _penY = y;
      } else if (op == _shapeOpCubic) {
        final x1 = bx + c[p++] / 64.0, y1 = by + c[p++] / 64.0;
        final x2 = bx + c[p++] / 64.0, y2 = by + c[p++] / 64.0;
        final x3 = bx + c[p++] / 64.0, y3 = by + c[p++] / 64.0;
        if (!_subpathOpen) continue;
        final d1 =
            math.max((_penX - 2 * x1 + x2).abs(), (_penY - 2 * y1 + y2).abs());
        final d2 = math.max((x1 - 2 * x2 + x3).abs(), (y1 - 2 * y2 + y3).abs());
        final d = math.max(d1, d2);
        final n = d <= tolerance
            ? 1
            : math.sqrt(3 * d / (4 * tolerance)).ceil().clamp(1, 128);
        var px = _penX, py = _penY;
        for (var i = 1; i <= n; i++) {
          final t = i / n;
          final mt = 1 - t;
          final ba = mt * mt * mt, bb = 3 * mt * mt * t, bc = 3 * mt * t * t;
          final be = t * t * t;
          final qx = ba * _penX + bb * x1 + bc * x2 + be * x3;
          final qy = ba * _penY + bb * y1 + bc * y2 + be * y3;
          _edge(px, py, qx, qy);
          px = qx;
          py = qy;
        }
        _penX = x3;
        _penY = y3;
      } else {
        // close
        if (!_subpathOpen) continue;
        _closeSubpath();
        _penX = _startX;
        _penY = _startY;
        _subpathOpen = true; // pen stays; a following lineTo reopens
      }
    }
    _closeSubpath();
  }

  // ---- culling ---------------------------------------------------------

  /// True when the path's transformed control-point bbox (contains the
  /// curves) cannot affect any visible column: fully above/below the
  /// viewport, or fully to one side (a closed shape entirely off one side
  /// contributes zero winding to visible columns).
  bool _cullPath(PdfPath path, PdfMatrix m) {
    var minX = double.infinity, minY = double.infinity;
    var maxX = double.negativeInfinity, maxY = double.negativeInfinity;
    void pt(double x, double y) {
      final dx = m.transformX(x, y), dy = m.transformY(x, y);
      if (dx < minX) minX = dx;
      if (dx > maxX) maxX = dx;
      if (dy < minY) minY = dy;
      if (dy > maxY) maxY = dy;
    }

    final cursor = path.cursor();
    while (cursor.moveNext()) {
      switch (cursor.verb) {
        case PdfPathVerb.moveTo:
        case PdfPathVerb.lineTo:
          pt(cursor.x1, cursor.y1);
        case PdfPathVerb.cubicTo:
          pt(cursor.x1, cursor.y1);
          pt(cursor.x2, cursor.y2);
          pt(cursor.x3, cursor.y3);
        case PdfPathVerb.close:
          break;
      }
    }
    if (maxX < minX) return true; // no points
    return maxY <= 0 ||
        minY >= _rowCount * 4.0 ||
        maxX <= 0 ||
        minX >= _width.toDouble();
  }

  // ---- flattening straight into edges ----------------------------------

  void _flattenEdges(PdfPath path, PdfMatrix m, double tolerance) {
    _subpathOpen = false;
    final cursor = path.cursor();
    while (cursor.moveNext()) {
      switch (cursor.verb) {
        case PdfPathVerb.moveTo:
          _closeSubpath();
          _penX = _startX = m.transformX(cursor.x1, cursor.y1);
          _penY = _startY = m.transformY(cursor.x1, cursor.y1);
          _subpathOpen = true;
        case PdfPathVerb.lineTo:
          if (!_subpathOpen) continue;
          final dx = m.transformX(cursor.x1, cursor.y1);
          final dy = m.transformY(cursor.x1, cursor.y1);
          _edge(_penX, _penY, dx, dy);
          _penX = dx;
          _penY = dy;
        case PdfPathVerb.cubicTo:
          if (!_subpathOpen) continue;
          final x1 = m.transformX(cursor.x1, cursor.y1);
          final y1 = m.transformY(cursor.x1, cursor.y1);
          final x2 = m.transformX(cursor.x2, cursor.y2);
          final y2 = m.transformY(cursor.x2, cursor.y2);
          final x3 = m.transformX(cursor.x3, cursor.y3);
          final y3 = m.transformY(cursor.x3, cursor.y3);
          final d1 = math.max(
              (_penX - 2 * x1 + x2).abs(), (_penY - 2 * y1 + y2).abs());
          final d2 =
              math.max((x1 - 2 * x2 + x3).abs(), (y1 - 2 * y2 + y3).abs());
          final d = math.max(d1, d2);
          final n = d <= tolerance
              ? 1
              : math.sqrt(3 * d / (4 * tolerance)).ceil().clamp(1, 128);
          var px = _penX, py = _penY;
          for (var i = 1; i <= n; i++) {
            final t = i / n;
            final mt = 1 - t;
            final ba = mt * mt * mt, bb = 3 * mt * mt * t, bc = 3 * mt * t * t;
            final be = t * t * t;
            final qx = ba * _penX + bb * x1 + bc * x2 + be * x3;
            final qy = ba * _penY + bb * y1 + bc * y2 + be * y3;
            _edge(px, py, qx, qy);
            px = qx;
            py = qy;
          }
          _penX = x3;
          _penY = y3;
        case PdfPathVerb.close:
          if (!_subpathOpen) continue;
          _closeSubpath();
          _penX = _startX;
          _penY = _startY;
          _subpathOpen = true; // pen stays; a following lineTo reopens
      }
    }
    _closeSubpath();
  }

  void _closeSubpath() {
    if (!_subpathOpen) return;
    if (_penX != _startX || _penY != _startY) {
      _edge(_penX, _penY, _startX, _startY);
    }
    _subpathOpen = false;
  }

  void _addRing(Float64List pts, int start, int end) {
    final n = end - start;
    if (n < 6) return;
    final firstX = pts[start], firstY = pts[start + 1];
    var prevX = firstX, prevY = firstY;
    for (var i = start + 2; i < end; i += 2) {
      _edge(prevX, prevY, pts[i], pts[i + 1]);
      prevX = pts[i];
      prevY = pts[i + 1];
    }
    if (prevX != firstX || prevY != firstY) {
      _edge(prevX, prevY, firstX, firstY);
    }
  }

  void _addRingBuilder(DoubleBuilder pts, int start, int end) {
    final n = end - start;
    if (n < 6) return;
    final firstX = pts[start], firstY = pts[start + 1];
    var prevX = firstX, prevY = firstY;
    for (var i = start + 2; i < end; i += 2) {
      _edge(prevX, prevY, pts[i], pts[i + 1]);
      prevX = pts[i];
      prevY = pts[i + 1];
    }
    if (prevX != firstX || prevY != firstY) {
      _edge(prevX, prevY, firstX, firstY);
    }
  }

  // ---- clipping + binning ----------------------------------------------

  /// Adds one device-space edge: clips y to the strip range, projects
  /// out-of-viewport x onto the boundary (splitting at x = 0 / x = width so
  /// winding is preserved exactly), and y-slices the pieces into rows.
  void _edge(double x0, double y0, double x1, double y1) {
    if (y0 == y1) return; // horizontal: no winding
    if (!x0.isFinite || !y0.isFinite || !x1.isFinite || !y1.isFinite) {
      return; // broken transforms produce NaN/inf geometry - drop it
    }
    final yLimit = _rowCount * 4.0;
    final w = _width.toDouble();
    if (y0 >= 0 &&
        y0 <= yLimit &&
        y1 >= 0 &&
        y1 <= yLimit &&
        x0 >= 0 &&
        x0 <= w &&
        x1 >= 0 &&
        x1 <= w) {
      _binSegment(x0, y0, x1, y1);
      return;
    }

    // Parametric y-clip to [0, yLimit].
    var t0 = 0.0, t1 = 1.0;
    final dy = y1 - y0;
    final ta = (0 - y0) / dy, tb = (yLimit - y0) / dy;
    final tenter = ta < tb ? ta : tb, texit = ta < tb ? tb : ta;
    if (tenter > t0) t0 = tenter;
    if (texit < t1) t1 = texit;
    if (t0 >= t1) return;
    final dx = x1 - x0;
    var ax = x0 + dx * t0, ay = y0 + dy * t0;
    final bx = x0 + dx * t1, by = y0 + dy * t1;

    // Split at x = 0 and x = width crossings (at most two interior
    // breakpoints); out-of-range pieces become vertical edges on the
    // boundary, preserving their winding contribution.
    if (ax == bx) {
      var cx = ax;
      if (cx < 0) cx = 0;
      if (cx > w) cx = w;
      _binSegment(cx, ay, cx, by);
      return;
    }
    // Breakpoint parameters along (ax..bx).
    final inv = 1.0 / (bx - ax);
    var s0 = (0 - ax) * inv; // crossing of x=0
    var s1 = (w - ax) * inv; // crossing of x=width
    if (s0 > s1) {
      final tmp = s0;
      s0 = s1;
      s1 = tmp;
    }
    var prevS = 0.0;
    var px = ax, py = ay;
    void piece(double s) {
      if (s <= prevS) return;
      final cs = s < 1 ? s : 1.0;
      if (cs <= prevS) return;
      final qx = ax + (bx - ax) * cs, qy = ay + (by - ay) * cs;
      final midX = (px + qx) * 0.5;
      if (midX < 0) {
        _binSegment(0, py, 0, qy);
      } else if (midX > w) {
        _binSegment(w, py, w, qy);
      } else {
        _binSegment(px, py, qx, qy);
      }
      px = qx;
      py = qy;
      prevS = cs;
    }

    if (s0 > 0 && s0 < 1) piece(s0);
    if (s1 > 0 && s1 < 1) piece(s1);
    piece(1);
  }

  /// Y-slices an in-viewport edge into 4-px rows and links the nodes.
  void _binSegment(double x0, double y0, double x1, double y1) {
    if (y0 == y1) return;
    final down = y1 > y0;
    final ymin = down ? y0 : y1, ymax = down ? y1 : y0;
    final xAtMin = down ? x0 : x1, xAtMax = down ? x1 : x0;
    final slope = (xAtMax - xAtMin) / (ymax - ymin); // dx/dy
    final w = _width.toDouble();
    var r0 = (ymin * 0.25).floor();
    var r1 = (ymax * 0.25).ceil() - 1;
    if (r0 < 0) r0 = 0;
    if (r1 >= _rowCount) r1 = _rowCount - 1;
    for (var r = r0; r <= r1; r++) {
      final slabTop = r * 4.0;
      final ys = ymin > slabTop ? ymin : slabTop;
      final ye = ymax < slabTop + 4 ? ymax : slabTop + 4;
      if (ye <= ys) continue;
      // clamp against fp drift at the x-split breakpoints
      var xs = xAtMin + (ys - ymin) * slope;
      var xe = xAtMin + (ye - ymin) * slope;
      if (xs < 0) {
        xs = 0;
      } else if (xs > w) {
        xs = w;
      }
      if (xe < 0) {
        xe = 0;
      } else if (xe > w) {
        xe = w;
      }
      // node in original direction so dy keeps its sign
      if (down) {
        _pushNode(r, xs, ys - slabTop, xe, ye - slabTop);
      } else {
        _pushNode(r, xe, ye - slabTop, xs, ys - slabTop);
      }
    }
  }

  void _pushNode(int r, double x0, double y0, double x1, double y1) {
    var nc = _nodeCount;
    if (4 * nc + 4 > _nodes.length) {
      _nodes = Float32List(_nodes.length * 2)..setRange(0, 4 * nc, _nodes);
      _nodeNext = Int32List(_nodeNext.length * 2)..setRange(0, nc, _nodeNext);
    }
    final base = 4 * nc;
    _nodes[base] = x0;
    _nodes[base + 1] = y0;
    _nodes[base + 2] = x1;
    _nodes[base + 3] = y1;
    final head = _rowHead[r];
    _nodeNext[nc] = head;
    _rowHead[r] = nc;
    _nodeCount = nc + 1;

    final lo = x0 < x1 ? x0 : x1;
    final hi = x0 < x1 ? x1 : x0;
    final mn = lo.floor();
    final mx = hi.ceil();
    if (head == -1) {
      if (_dirtyCount == _dirtyRows.length) {
        _dirtyRows = Int32List(_dirtyRows.length * 2)
          ..setRange(0, _dirtyCount, _dirtyRows);
      }
      _dirtyRows[_dirtyCount++] = r;
      _rowMinX[r] = mn;
      _rowMaxX[r] = mx;
    } else {
      if (mn < _rowMinX[r]) _rowMinX[r] = mn;
      if (mx > _rowMaxX[r]) _rowMaxX[r] = mx;
    }
  }

  // ---- fine raster + emission ------------------------------------------

  void _finishShape(PdfFillRule rule, int rgba) {
    final evenOdd = rule == PdfFillRule.evenOdd;
    for (var d = 0; d < _dirtyCount; d++) {
      final r = _dirtyRows[d];
      _rasterizeRow(r, evenOdd, rgba);
      _rowHead[r] = -1;
    }
    _dirtyCount = 0;
    _nodeCount = 0;
  }

  void _rasterizeRow(int r, bool evenOdd, int rgba) {
    final a = _accum;
    final stride = _stride;
    final nodes = _nodes;
    final next = _nodeNext;

    // font-rs signed-area accumulation, one unit scanline at a time.
    var node = _rowHead[r];
    while (node != -1) {
      final base = 4 * node;
      var xA = nodes[base];
      final yA = nodes[base + 1];
      var xB = nodes[base + 2];
      final yB = nodes[base + 3];
      node = next[node];
      if (yA == yB) continue;
      double p0y, p1y, dir;
      if (yB > yA) {
        p0y = yA;
        p1y = yB;
        dir = 1.0;
      } else {
        p0y = yB;
        p1y = yA;
        dir = -1.0;
        final t = xA;
        xA = xB;
        xB = t;
      }
      final dxdy = (xB - xA) / (p1y - p0y);
      var x = xA;
      var yCur = p0y;
      var yi = p0y.floor();
      final yiLast = p1y.ceil() - 1;
      if (yi < 0) yi = 0;
      for (; yi <= yiLast && yi < 4; yi++) {
        final rowBase = yi * stride;
        final yNext = (yi + 1.0) < p1y ? (yi + 1.0) : p1y;
        final dy = yNext - yCur;
        // Stepwise x can drift one ulp past the (clamped) endpoints; a
        // negative x would index the accumulator at -1 (glyph-local frames
        // start exactly at 0, so this is not hypothetical).
        var xnext = x + dxdy * dy;
        if (xnext < 0) xnext = 0;
        final d = dy * dir;
        double xx0, xx1;
        if (x < xnext) {
          xx0 = x;
          xx1 = xnext;
        } else {
          xx0 = xnext;
          xx1 = x;
        }
        final x0floor = xx0.floorToDouble();
        final x0i = x0floor.toInt();
        final x1ceil = xx1.ceilToDouble();
        final x1i = x1ceil.toInt();
        if (x1i <= x0i + 1) {
          // the crossing stays within one column
          final xmf = 0.5 * (x + xnext) - x0floor;
          a[rowBase + x0i] += d * (1 - xmf);
          a[rowBase + x0i + 1] += d * xmf;
        } else {
          final s = 1 / (xx1 - xx0);
          final x0f = xx0 - x0floor;
          final a0 = 0.5 * s * (1 - x0f) * (1 - x0f);
          final x1f = xx1 - x1ceil + 1;
          final am = 0.5 * s * x1f * x1f;
          a[rowBase + x0i] += d * a0;
          if (x1i == x0i + 2) {
            a[rowBase + x0i + 1] += d * (1 - a0 - am);
          } else {
            final a1 = s * (1.5 - x0f);
            a[rowBase + x0i + 1] += d * (a1 - a0);
            for (var xi = x0i + 2; xi < x1i - 1; xi++) {
              a[rowBase + xi] += d * s;
            }
            final a2 = a1 + (x1i - x0i - 3) * s;
            a[rowBase + x1i - 1] += d * (1 - a2 - am);
          }
          a[rowBase + x1i] += d * am;
        }
        x = xnext;
        yCur = yNext;
      }
    }

    // Prefix-sum + fill rule + strip emission over the touched span. The
    // accumulator is zeroed behind the scan in the same pass (fused - no
    // second traversal), with fast paths for fully-transparent and
    // fully-covered columns (the two dominant cases: gaps between islands
    // and fill interiors).
    final x0 = _rowMinX[r];
    final xMax = _rowMaxX[r];
    var xEnd = xMax;
    if (xEnd >= _width) xEnd = _width - 1;
    final y = r << 2;
    final buf = strips;
    final baseFlags = evenOdd ? stripFlagEvenOdd : 0;
    final s1 = stride, s2 = 2 * stride, s3 = 3 * stride;

    var acc0 = 0.0, acc1 = 0.0, acc2 = 0.0, acc3 = 0.0;
    var mode = 0; // 0 none, 1 solid run, 2 mixed strip
    var runStart = 0;
    var alphaStart = 0;
    var pending = 0; // trailing all-255 columns inside a mixed strip

    for (var x = x0; x <= xEnd; x++) {
      final d0 = a[x];
      if (d0 != 0) {
        acc0 += d0;
        a[x] = 0;
      }
      final d1 = a[s1 + x];
      if (d1 != 0) {
        acc1 += d1;
        a[s1 + x] = 0;
      }
      final d2 = a[s2 + x];
      if (d2 != 0) {
        acc2 += d2;
        a[s2 + x] = 0;
      }
      final d3 = a[s3 + x];
      if (d3 != 0) {
        acc3 += d3;
        a[s3 + x] = 0;
      }
      // fill rule, manually inlined per scanline (hot loop)
      var v0 = acc0, v1 = acc1, v2 = acc2, v3 = acc3;
      if (evenOdd) {
        v0 -= 2 * (v0 * 0.5).roundToDouble();
        v1 -= 2 * (v1 * 0.5).roundToDouble();
        v2 -= 2 * (v2 * 0.5).roundToDouble();
        v3 -= 2 * (v3 * 0.5).roundToDouble();
      }
      if (v0 < 0) v0 = -v0;
      if (v1 < 0) v1 = -v1;
      if (v2 < 0) v2 = -v2;
      if (v3 < 0) v3 = -v3;
      int a32;
      if (v0 == 0 && v1 == 0 && v2 == 0 && v3 == 0) {
        a32 = 0;
      } else if (v0 >= 1 && v1 >= 1 && v2 >= 1 && v3 >= 1) {
        a32 = 0xFFFFFFFF;
      } else {
        if (v0 > 1) v0 = 1;
        if (v1 > 1) v1 = 1;
        if (v2 > 1) v2 = 1;
        if (v3 > 1) v3 = 1;
        a32 = (v0 * 255 + 0.5).toInt() |
            ((v1 * 255 + 0.5).toInt() << 8) |
            ((v2 * 255 + 0.5).toInt() << 16) |
            ((v3 * 255 + 0.5).toInt() << 24);
      }

      if (a32 == 0) {
        if (mode == 1) {
          buf._emit(runStart, y, x - runStart, baseFlags | stripFlagSolid,
              stripSolidSentinel, rgba);
        } else if (mode == 2) {
          if (pending >= 2) {
            buf._emit(runStart, y, x - pending - runStart, baseFlags,
                alphaStart, rgba);
            buf._emit(x - pending, y, pending, baseFlags | stripFlagSolid,
                stripSolidSentinel, rgba);
          } else {
            if (pending == 1) buf._appendTexel(0xFFFFFFFF);
            buf._emit(runStart, y, x - runStart, baseFlags, alphaStart, rgba);
          }
        }
        mode = 0;
        pending = 0;
      } else if (a32 == 0xFFFFFFFF) {
        if (mode == 0) {
          runStart = x;
          mode = 1;
        } else if (mode == 2) {
          pending++;
        }
      } else {
        if (mode == 0) {
          runStart = x;
          mode = 2;
          alphaStart = buf.alphaColumns;
          buf._appendTexel(a32);
        } else if (mode == 1) {
          final solidLen = x - runStart;
          if (solidLen >= 2) {
            buf._emit(runStart, y, solidLen, baseFlags | stripFlagSolid,
                stripSolidSentinel, rgba);
            runStart = x;
            alphaStart = buf.alphaColumns;
          } else {
            // a single solid column joins the mixed strip as a 255-texel
            alphaStart = buf.alphaColumns;
            buf._appendTexel(0xFFFFFFFF);
          }
          mode = 2;
          pending = 0;
          buf._appendTexel(a32);
        } else {
          if (pending > 0) {
            if (pending >= 2) {
              buf._emit(runStart, y, x - pending - runStart, baseFlags,
                  alphaStart, rgba);
              buf._emit(x - pending, y, pending, baseFlags | stripFlagSolid,
                  stripSolidSentinel, rgba);
              runStart = x;
              alphaStart = buf.alphaColumns;
            } else {
              buf._appendTexel(0xFFFFFFFF);
            }
            pending = 0;
          }
          buf._appendTexel(a32);
        }
      }
    }
    // end-of-row flush
    final xAfter = xEnd + 1;
    if (mode == 1) {
      buf._emit(runStart, y, xAfter - runStart, baseFlags | stripFlagSolid,
          stripSolidSentinel, rgba);
    } else if (mode == 2) {
      if (pending >= 2) {
        buf._emit(runStart, y, xAfter - pending - runStart, baseFlags,
            alphaStart, rgba);
        buf._emit(xAfter - pending, y, pending, baseFlags | stripFlagSolid,
            stripSolidSentinel, rgba);
      } else {
        if (pending == 1) buf._appendTexel(0xFFFFFFFF);
        buf._emit(runStart, y, xAfter - runStart, baseFlags, alphaStart, rgba);
      }
    }

    // The scan zeroed [x0, xEnd]; accumulation can also write up to
    // xMax + 1 (the spill cell past ceil(max x)) - zero the tail.
    var zEnd = xMax + 2;
    if (zEnd > stride) zEnd = stride;
    for (var x = xEnd + 1; x < zEnd; x++) {
      a[x] = 0;
      a[s1 + x] = 0;
      a[s2 + x] = 0;
      a[s3 + x] = 0;
    }
  }
}

/// Cache key: outline identity + quantized transform (2x2 in 1/64 steps,
/// x offset in 1/4 px, y offset in 1/4 px within the 4-px strip row).
typedef GlyphStripKey = (FlattenedOutline, int, int, int, int, int, int);

/// One glyph's emitted strips in relocatable form, packed into a single
/// allocation: `[xy... | widthFlags... | alphaOffset... | alphaTexels...]`
/// with [stripCount] entries per strip section. xy is glyph-local
/// (x | y<<16, y row-aligned), alphaOffset indexes the texel section,
/// color is omitted (the replay overrides it). Immutable once built.
class CachedGlyphStrips {
  CachedGlyphStrips(this.data, this.stripCount, this.alphaTexelCount);

  final Uint32List data;
  final int stripCount;
  final int alphaTexelCount;

  int get alphaBytes => alphaTexelCount * 4;
}

/// LRU cache of rasterized glyph strips, replayed by [StripGenerator.fillOutline].
///
/// Keys are (immutable outline identity, quantized matrix), so entries
/// never go stale - the caps just bound memory. One instance is safe to
/// share across generators on the same isolate ([shared] is the default);
/// entries retain their FlattenedOutline keys, so a hard [clear] releases
/// font memory if needed.
class GlyphStripCache {
  GlyphStripCache({this.maxEntries = 32768, this.maxAlphaBytes = 32 << 20});

  /// Process-wide default instance.
  static final GlyphStripCache shared = GlyphStripCache();

  /// Glyphs larger than this on either side (device px) bypass the cache.
  static const int maxGlyphSide = 512;

  final int maxEntries;
  final int maxAlphaBytes;

  final _entries = <GlyphStripKey, CachedGlyphStrips>{};
  int _alphaBytes = 0;

  int hits = 0;
  int misses = 0;
  int bypasses = 0;

  /// First-sight draws that rendered directly (cache-on-second-sight gate).
  int firstSights = 0;

  int get entryCount => _entries.length;
  int get alphaBytes => _alphaBytes;

  void resetStats() {
    hits = 0;
    misses = 0;
    bypasses = 0;
    firstSights = 0;
  }

  void clear() {
    _entries.clear();
    _seen.clear();
    _alphaBytes = 0;
  }

  /// Scratch generator for building entries (no cache of its own - the
  /// builder calls the direct raster path explicitly).
  StripGenerator? _scratch;

  /// Approximate seen-before filter for the cache-on-second-sight gate.
  /// Keyed by a HASH of the full key (collisions merely cache a one-shot
  /// glyph early or delay a repeat by one draw - the exact record key
  /// still guards entry correctness). Cleared wholesale when full.
  final _seen = <int>{};
  static const int _seenCap = 1 << 17;

  bool _secondSight(
      int outlineId, int qa, int qb, int qc, int qd, int qx, int qy) {
    final h = Object.hash(outlineId, qa, qb, qc, qd, qx, qy);
    if (_seen.contains(h)) return true;
    if (_seen.length >= _seenCap) _seen.clear();
    _seen.add(h);
    firstSights++;
    return false;
  }

  CachedGlyphStrips? _lookup(GlyphStripKey key) {
    // Insertion-order (FIFO) eviction, no reinsert on hit: hits are the
    // hot path and LinkedHashMap remove+insert per hit measurably churns;
    // with thousands of entries FIFO evicts nearly as well as LRU here.
    final entry = _entries[key];
    if (entry != null) hits++;
    return entry;
  }

  CachedGlyphStrips _build(GlyphStripKey key, FlattenedOutline outline,
      PdfMatrix local, int w, int h) {
    misses++;
    final scratch = _scratch ??= (StripGenerator()
      ..glyphCache = null
      ..shapeCache = null);
    scratch.begin(w, h);
    scratch._fillOutlineDirect(outline, local, 0);
    final s = scratch.strips;
    final n = s.length;
    final texels = s.alphaColumns;
    final data = Uint32List(3 * n + texels);
    data.setRange(0, n, s.xy);
    data.setRange(n, 2 * n, s.widthFlags);
    data.setRange(2 * n, 3 * n, s.alphaOffset);
    data.setRange(3 * n, 3 * n + texels, s._alphaTexels);
    final entry = CachedGlyphStrips(data, n, texels);
    if (maxEntries > 0) {
      _entries[key] = entry;
      _alphaBytes += entry.alphaBytes;
      while (_entries.length > maxEntries || _alphaBytes > maxAlphaBytes) {
        final eldest = _entries.keys.first;
        _alphaBytes -= _entries.remove(eldest)!.alphaBytes;
      }
    }
    return entry;
  }
}

/// One shape's emitted strips in relocatable form (same packed layout as
/// [CachedGlyphStrips]) plus the full content record the entry was keyed
/// on - the map key is a 32-bit content hash, so every hit re-verifies the
/// content before replaying (a collision falls back to direct raster, never
/// to the wrong pixels).
class CachedShapeStrips {
  CachedShapeStrips(
      this.data, this.stripCount, this.alphaTexelCount, this.content);

  final Uint32List data;
  final int stripCount;
  final int alphaTexelCount;

  /// The verified content record: `[flags, qTol, qx, qy,` stroke params +
  /// dashes when flags bit 1 is set, `]` then interleaved segment opcodes
  /// and 1/64-px quantized point deltas from the anchor.
  final Int32List content;

  /// Whole-entry footprint (strip blob + content record) - what the cache
  /// budget counts, since shape entries are tiny and numerous (the strip
  /// data, not the alpha texels, dominates).
  int get dataBytes => data.lengthInBytes + content.lengthInBytes;
}

/// Content-keyed cache of rasterized stroke/fill strips, replayed by
/// [StripGenerator.fillPath] and [StripGenerator.strokePath].
///
/// The glyph cache's design (relocatable strip blobs, subpixel-phase
/// quantization with the y phase kept inside the 4-px strip row,
/// cache-on-second-sight) applied to geometry without shared
/// object identity: dense CAD sheets redraw the same hatch strokes,
/// dimension arrows, and symbol fills thousands of times as distinct
/// [PdfPath] instances, so the key is the shape's *content* - segment
/// opcodes + point deltas from the first point quantized to 1/64 px,
/// stroke/fill parameters, flatten tolerance, and the anchor's subpixel
/// phase. Quantization moves geometry by at most 1/16 px (anchor snap) +
/// 1/128 px (deltas) - half the glyph cache's budget, because snapping a
/// fill shifts whole edges rather than one glyph.
///
/// Only paths with at most [maxSegments] segments attempt the cache (the
/// content walk costs one transform pass + hash, which huge one-off
/// clip/boundary paths must not pay), and - like glyphs - shapes larger
/// than [maxShapeSide] device px or not fully inside the viewport bypass
/// to the direct unquantized raster.
class ShapeStripCache {
  ShapeStripCache({this.maxEntries = 131072, this.maxBytes = 64 << 20});

  /// Process-wide default instance.
  static final ShapeStripCache shared = ShapeStripCache();

  /// Shapes larger than this on either side (device px, stroke pad
  /// included) bypass the cache.
  static const int maxShapeSide = 512;

  /// Paths with more segments than this never attempt the cache: the
  /// content walk + hash would tax every huge one-off boundary path, and
  /// plotted symbols/hatches stay far below it.
  static const int maxSegments = 64;

  /// Live-entry cap across both generations. Dense CAD documents carry
  /// ~25-40k distinct small-shape keys per 10-page render; each generation
  /// (half this cap) must hold a whole document's working set or its own
  /// render rotates its early keys out and every recurrence turns into a
  /// full rebuild (measured slower than no cache at all on ly9-far-cad at
  /// a 16k cap). Steady state on the heavy corpus is ~40k entries /
  /// ~20 MB; the cap is headroom, not expected occupancy.
  final int maxEntries;

  /// Byte budget over [CachedShapeStrips.dataBytes] (strip blob + content),
  /// across both generations.
  final int maxBytes;

  // Two-generation storage: inserts and promotions go to the current
  // generation; when it reaches half the budget the previous generation is
  // dropped wholesale and the maps rotate. Unlike per-entry FIFO eviction
  // (which at capacity churns one remove+alloc per insert forever and
  // rebuild-storms on cyclic access), rotation reclaims memory in O(1)
  // bulk drops and anything still hot survives via promotion on its next
  // verified hit.
  var _current = <int, CachedShapeStrips>{};
  var _previous = <int, CachedShapeStrips>{};
  int _currentBytes = 0;
  int _previousBytes = 0;

  int hits = 0;
  int misses = 0;
  int bypasses = 0;

  /// Small shapes rejected by the cache probe because their padded device
  /// bounds lie wholly outside the current viewport. These draws are complete
  /// no-ops and do not fall through to the direct flatten/raster path.
  int viewportCulls = 0;

  /// First-sight draws that rendered directly (cache-on-second-sight gate).
  int firstSights = 0;

  /// Draws whose 32-bit content hash matched a stored entry with different
  /// content; rendered directly (correctness never rides on the hash).
  int collisions = 0;

  int get entryCount => _current.length + _previous.length;
  int get dataBytes => _currentBytes + _previousBytes;

  void resetStats() {
    hits = 0;
    misses = 0;
    bypasses = 0;
    viewportCulls = 0;
    firstSights = 0;
    collisions = 0;
  }

  void clear() {
    _current = {};
    _previous = {};
    _currentBytes = 0;
    _previousBytes = 0;
    _seenA = {};
    _seenB = {};
  }

  /// Scratch generator for building entries (its own caches off).
  StripGenerator? _scratch;

  // Approximate seen-before filter for the cache-on-second-sight gate,
  // keyed by the content hash - also two rotating generations, so it
  // behaves as a sliding window instead of periodic total amnesia (a
  // wholesale clear used to land, deterministically, mid-way through the
  // corpus sweep and reset the gate exactly when WAT_L0001_S rendered -
  // its keys then never got past first sight).
  // Window sizing is a measured trade: these generations (window = 64-128k
  // sightings) comfortably span any single document's render, so zoom
  // re-bins and page revisits always cache. A 2x window was tried to also
  // catch repeats across a whole 49-file corpus sweep - it admitted so
  // many sweep-scale one-shots that entry generations thrashed (202k vs
  // 48k builds) and the corpus mean got worse, while WAT_L0001_S stayed
  // flat. Cross-document-sweep reuse is not a pattern worth buying.
  var _seenA = <int>{};
  var _seenB = <int>{};
  static const int _seenGenCap = 1 << 16;

  bool _secondSight(int hash) {
    if (_seenA.contains(hash) || _seenB.contains(hash)) return true;
    if (_seenA.length >= _seenGenCap) {
      _seenB = _seenA;
      _seenA = {};
    }
    _seenA.add(hash);
    firstSights++;
    return false;
  }

  CachedShapeStrips? _peek(int hash) => _current[hash] ?? _previous[hash];

  /// Moves a content-verified hit from the previous generation into the
  /// current one so it survives the next rotation.
  void _promote(int hash, CachedShapeStrips entry) {
    final moved = _previous.remove(hash);
    if (moved == null) return;
    _previousBytes -= moved.dataBytes;
    _insert(hash, moved);
  }

  void _insert(int hash, CachedShapeStrips entry) {
    if (maxEntries <= 0) return;
    if (_current.length >= (maxEntries >> 1).clamp(1, maxEntries) ||
        _currentBytes >= maxBytes >> 1) {
      _previous = _current;
      _previousBytes = _currentBytes;
      _current = {};
      _currentBytes = 0;
    }
    _current[hash] = entry;
    _currentBytes += entry.dataBytes;
  }

  CachedShapeStrips _build(
      Int32List buf, int len, int hash, int sx, int sy, int w, int h) {
    misses++;
    final scratch = _scratch ??= (StripGenerator()
      ..glyphCache = null
      ..shapeCache = null);
    scratch.begin(w, h);
    scratch._rasterShapeContent(buf, len, -sx.toDouble(), -sy.toDouble(), 0);
    final s = scratch.strips;
    final n = s.length;
    final texels = s.alphaColumns;
    final data = Uint32List(3 * n + texels);
    data.setRange(0, n, s.xy);
    data.setRange(n, 2 * n, s.widthFlags);
    data.setRange(2 * n, 3 * n, s.alphaOffset);
    data.setRange(3 * n, 3 * n + texels, s._alphaTexels);
    final content = Int32List(len)..setRange(0, len, buf);
    final entry = CachedShapeStrips(data, n, texels, content);
    _insert(hash, entry);
    return entry;
  }
}
