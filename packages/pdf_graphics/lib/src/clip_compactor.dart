import 'dart:math' as math;

import 'package:pdf_document/pdf_document.dart';

import 'color.dart';
import 'device.dart';
import 'mesh.dart';
import 'path.dart';
import 'render_command.dart';
import 'shading.dart';

/// Conservative fringe (in page points) added around painted geometry before
/// proving that an enclosing clip cannot touch any painted pixel.
///
/// Covers antialiasing coverage fringes, subpixel hairline floors, MSAA
/// sample offsets, and bilinear image filtering at ordinary and zoomed-out
/// render ratios.
const double _clipContainmentPad = 2.0;

final Expando<PdfRect> _outlineBoundsCache =
    Expando<PdfRect>('ClipCompactor.outlineBounds');
const PdfRect _emptyPathSentinel =
    PdfRect(double.nan, double.nan, double.nan, double.nan);

/// Returns the exact axis-aligned rectangle if [path] is a single 4-corner
/// axis-aligned rectangle subpath, or null otherwise.
///
/// Accepts both closed (`m l l l h` / `m l l l l h`) and unclosed (`m l l l`)
/// four-corner rectangles without allocating or flattening.
PdfRect? pdfPathAxisAlignedRect(PdfPath path) {
  final count = path.segmentCount;
  if (count < 4 || count > 6) return null;
  var x0 = 0.0, y0 = 0.0;
  var x1 = 0.0, y1 = 0.0;
  var x2 = 0.0, y2 = 0.0;
  var x3 = 0.0, y3 = 0.0;
  var x4 = 0.0, y4 = 0.0;
  var n = 0;
  var closed = false;
  final cursor = path.cursor();
  while (cursor.moveNext()) {
    switch (cursor.verb) {
      case PdfPathVerb.moveTo:
        if (n != 0 || closed) return null;
        x0 = cursor.x1;
        y0 = cursor.y1;
        n = 1;
      case PdfPathVerb.lineTo:
        if (n == 0 || n == 5 || closed) return null;
        switch (n) {
          case 1:
            x1 = cursor.x1;
            y1 = cursor.y1;
          case 2:
            x2 = cursor.x1;
            y2 = cursor.y1;
          case 3:
            x3 = cursor.x1;
            y3 = cursor.y1;
          default:
            x4 = cursor.x1;
            y4 = cursor.y1;
        }
        n++;
      case PdfPathVerb.close:
        closed = true;
      case PdfPathVerb.cubicTo:
        return null;
    }
  }
  if (n == 5) {
    if (x4 != x0 || y4 != y0) return null;
    n = 4;
  }
  if (n != 4) return null;
  if (!x0.isFinite ||
      !y0.isFinite ||
      !x1.isFinite ||
      !y1.isFinite ||
      !x2.isFinite ||
      !y2.isFinite ||
      !x3.isFinite ||
      !y3.isFinite) {
    return null;
  }
  var minX = x0, maxX = x0;
  if (x1 < minX) minX = x1;
  if (x1 > maxX) maxX = x1;
  if (x2 < minX) minX = x2;
  if (x2 > maxX) maxX = x2;
  if (x3 < minX) minX = x3;
  if (x3 > maxX) maxX = x3;
  if (minX == maxX) return null;

  var minY = y0, maxY = y0;
  if (y1 < minY) minY = y1;
  if (y1 > maxY) maxY = y1;
  if (y2 < minY) minY = y2;
  if (y2 > maxY) maxY = y2;
  if (y3 < minY) minY = y3;
  if (y3 > maxY) maxY = y3;
  if (minY == maxY) return null;

  // Every vertex must sit on a distinct corner of (minX..maxX) x (minY..maxY),
  // and consecutive vertices must share an edge (not cross diagonally).
  var mask = 0;
  if ((x0 != minX && x0 != maxX) || (y0 != minY && y0 != maxY)) return null;
  mask |= 1 << ((x0 == maxX ? 1 : 0) | (y0 == maxY ? 2 : 0));
  if ((x1 != minX && x1 != maxX) || (y1 != minY && y1 != maxY)) return null;
  mask |= 1 << ((x1 == maxX ? 1 : 0) | (y1 == maxY ? 2 : 0));
  if ((x2 != minX && x2 != maxX) || (y2 != minY && y2 != maxY)) return null;
  mask |= 1 << ((x2 == maxX ? 1 : 0) | (y2 == maxY ? 2 : 0));
  if ((x3 != minX && x3 != maxX) || (y3 != minY && y3 != maxY)) return null;
  mask |= 1 << ((x3 == maxX ? 1 : 0) | (y3 == maxY ? 2 : 0));
  if (mask != 0xF) return null;

  if ((x0 != x1 && y0 != y1) ||
      (x1 != x2 && y1 != y2) ||
      (x2 != x3 && y2 != y3) ||
      (x3 != x0 && y3 != y0)) {
    return null;
  }
  return PdfRect(minX, minY, maxX, maxY);
}

/// Returns an axis-aligned rectangle guaranteed to lie strictly inside [path]
/// when [path] is a single strictly convex 4-vertex quadrilateral (including
/// exact rectangles and near-rectangular quads whose corners carry sub-point
/// coordinate jitter), or null otherwise.
///
/// Every point `(x, y)` inside the returned rectangle is mathematically
/// guaranteed to lie inside [path] under both nonzero and even-odd fill rules:
/// when the four vertices lie one per quadrant around their centroid in
/// strictly convex cyclic order, each edge bounds one side of the box and
/// lies wholly outside `[innerL, innerR] x [innerB, innerT]`.
PdfRect? pdfPathInscribedQuad(PdfPath path) {
  final count = path.segmentCount;
  if (count < 4 || count > 6) return null;
  var x0 = 0.0, y0 = 0.0;
  var x1 = 0.0, y1 = 0.0;
  var x2 = 0.0, y2 = 0.0;
  var x3 = 0.0, y3 = 0.0;
  var x4 = 0.0, y4 = 0.0;
  var n = 0;
  var closed = false;
  final cursor = path.cursor();
  while (cursor.moveNext()) {
    switch (cursor.verb) {
      case PdfPathVerb.moveTo:
        if (n != 0 || closed) return null;
        x0 = cursor.x1;
        y0 = cursor.y1;
        n = 1;
      case PdfPathVerb.lineTo:
        if (n == 0 || n == 5 || closed) return null;
        switch (n) {
          case 1:
            x1 = cursor.x1;
            y1 = cursor.y1;
          case 2:
            x2 = cursor.x1;
            y2 = cursor.y1;
          case 3:
            x3 = cursor.x1;
            y3 = cursor.y1;
          default:
            x4 = cursor.x1;
            y4 = cursor.y1;
        }
        n++;
      case PdfPathVerb.close:
        closed = true;
      case PdfPathVerb.cubicTo:
        return null;
    }
  }
  if (n == 5) {
    if (x4 != x0 || y4 != y0) return null;
    n = 4;
  }
  if (n != 4) return null;
  if (!x0.isFinite ||
      !y0.isFinite ||
      !x1.isFinite ||
      !y1.isFinite ||
      !x2.isFinite ||
      !y2.isFinite ||
      !x3.isFinite ||
      !y3.isFinite) {
    return null;
  }

  // Strictly convex cyclic order (all four corner turns share a nonzero sign).
  final c0 = (x1 - x0) * (y2 - y1) - (y1 - y0) * (x2 - x1);
  final c1 = (x2 - x1) * (y3 - y2) - (y2 - y1) * (x3 - x2);
  final c2 = (x3 - x2) * (y0 - y3) - (y3 - y2) * (x0 - x3);
  final c3 = (x0 - x3) * (y1 - y0) - (y0 - y3) * (x1 - x0);
  final allPos = c0 > 0 && c1 > 0 && c2 > 0 && c3 > 0;
  final allNeg = c0 < 0 && c1 < 0 && c2 < 0 && c3 < 0;
  if (!allPos && !allNeg) return null;

  // One vertex in each quadrant of the centroid guarantees BL-BR-TR-TL cyclic
  // adjacency and exact half-plane containment of the inscribed box.
  final cx = (x0 + x1 + x2 + x3) * 0.25;
  final cy = (y0 + y1 + y2 + y3) * 0.25;
  var innerL = double.negativeInfinity;
  var innerR = double.infinity;
  var innerB = double.negativeInfinity;
  var innerT = double.infinity;
  var mask = 0;

  bool classify(double x, double y) {
    if (x == cx || y == cy) return false;
    final right = x > cx;
    final top = y > cy;
    final bit = (right ? 1 : 0) | (top ? 2 : 0);
    if ((mask & (1 << bit)) != 0) return false;
    mask |= 1 << bit;
    if (right) {
      if (x < innerR) innerR = x;
    } else {
      if (x > innerL) innerL = x;
    }
    if (top) {
      if (y < innerT) innerT = y;
    } else {
      if (y > innerB) innerB = y;
    }
    return true;
  }

  if (!classify(x0, y0) ||
      !classify(x1, y1) ||
      !classify(x2, y2) ||
      !classify(x3, y3)) {
    return null;
  }
  if (mask != 0xF || !(innerL < innerR && innerB < innerT)) return null;
  return PdfRect(innerL, innerB, innerR, innerT);
}

final class _PendingClip {
  const _PendingClip(
    this.scopeDepth,
    this.path,
    this.rule,
    this.effLeft,
    this.effBottom,
    this.effRight,
    this.effTop,
    this.coversAll,
  );
  final int scopeDepth;
  final PdfPath path;
  final PdfFillRule rule;

  /// Cumulative effective intersection of all pending clips up to and
  /// including this one, with edges at or beyond `cropBox` clamped to
  /// ±infinity.
  final double effLeft;
  final double effBottom;
  final double effRight;
  final double effTop;
  final bool coversAll;
}

/// Streaming [PdfDevice] wrapper that elides provably redundant quadrilateral
/// clips and the empty `save`/`restore` scopes that only existed to hold them.
///
/// Some PDF generators (notably Visio/Office diagram exports and optimizers)
/// wrap thousands of individual shapes and text runs in `q <page-box> W* n ... Q`
/// scopes, often with sub-millipoint quantization jitter on the four corners
/// that defeats exact axis-aligned rectangle detection. Emitting thousands of
/// no-op stencil clips cripples GPU and Impeller rasterization and breaks
/// batching.
///
/// This wrapper defers emitting `save()` and convex-quad `clipPath()` calls
/// until a subsequent paint operation's conservative page-space bounds extend
/// outside (or within [_clipContainmentPad] of) any pending clip's exact
/// inscribed rectangle, or until a non-quad clip / compositing group / soft
/// mask / tiled cell / state change forces flushing. When the enclosing
/// `restore()` arrives without any draw needing the clip, the clip and its
/// `save`/`restore` pair are dropped with zero visual approximation.
class ClipCompactingPdfDevice implements PdfDevice {
  ClipCompactingPdfDevice._(this.target, {this.cropBox});

  /// Wraps [target] while preserving whether the returned device implements
  /// [PdfTiledCellSink] and/or [PdfTransparencyGroupDevice].
  ///
  /// When [cropBox] is provided, clip edges that lie on or outside the
  /// corresponding side of [cropBox] cannot clip any pixel inside the page
  /// crop box and do not force flushing.
  static PdfDevice wrap(PdfDevice target, {PdfRect? cropBox}) {
    if (target is ClipCompactingPdfDevice) return target;
    final tiled = target is PdfTiledCellSink;
    final group = target is PdfTransparencyGroupDevice;
    if (tiled && group) {
      return _ClipCompactingTiledGroupDevice(target, cropBox: cropBox);
    }
    if (tiled) return _ClipCompactingTiledDevice(target, cropBox: cropBox);
    if (group) return _ClipCompactingGroupDevice(target, cropBox: cropBox);
    return ClipCompactingPdfDevice._(target, cropBox: cropBox);
  }

  final PdfDevice target;

  /// Optional page crop box; clip edges at or beyond the crop box boundary
  /// are redundant for pixels inside the page.
  final PdfRect? cropBox;

  /// Total open `save()` scopes, and how many bottom-most scopes have already
  /// been emitted to [target]. Because saves always flush outermost-first,
  /// scopes `[0, _firstUnemittedSave)` are emitted and
  /// `[_firstUnemittedSave, _depth)` are pending.
  int _depth = 0;
  int _firstUnemittedSave = 0;

  /// Deferred convex-quad clips in encounter order, each tagged with the
  /// scope depth (`_depth`) at which it was pushed and the cumulative
  /// effective intersection box at that point.
  List<_PendingClip> _pendingClips = [];
  double _effLeft = double.negativeInfinity;
  double _effBottom = double.negativeInfinity;
  double _effRight = double.infinity;
  double _effTop = double.infinity;
  bool _effCoversAll = true;

  /// Stack of enclosing scope depths for active `beginGroup` layers, so
  /// `endGroup` drops only clips pushed inside that group.
  List<int> _groupEntryDepths = [];

  void _syncEffectiveClip() {
    if (_pendingClips.isEmpty) {
      _effLeft = double.negativeInfinity;
      _effBottom = double.negativeInfinity;
      _effRight = double.infinity;
      _effTop = double.infinity;
      _effCoversAll = true;
    } else {
      final last = _pendingClips.last;
      _effLeft = last.effLeft;
      _effBottom = last.effBottom;
      _effRight = last.effRight;
      _effTop = last.effTop;
      _effCoversAll = last.coversAll;
    }
  }

  void _flushSavesOnly() {
    while (_firstUnemittedSave < _depth) {
      _firstUnemittedSave++;
      target.save();
    }
  }

  /// Flushes all pending `save()` and `clipPath()` calls in their exact
  /// original interleaved order.
  void _flushAll() {
    if (_pendingClips.isEmpty) {
      _flushSavesOnly();
      return;
    }
    var clipIndex = 0;
    final clipCount = _pendingClips.length;
    // Clips pushed at depth 0 (outside any open save) go first.
    while (clipIndex < clipCount && _pendingClips[clipIndex].scopeDepth == 0) {
      final clip = _pendingClips[clipIndex++];
      target.clipPath(clip.path, clip.rule);
    }
    for (var d = 1; d <= _depth; d++) {
      if (d - 1 >= _firstUnemittedSave) {
        _firstUnemittedSave = d;
        target.save();
      }
      while (
          clipIndex < clipCount && _pendingClips[clipIndex].scopeDepth == d) {
        final clip = _pendingClips[clipIndex++];
        target.clipPath(clip.path, clip.rule);
      }
    }
    _pendingClips.clear();
    _effLeft = double.negativeInfinity;
    _effBottom = double.negativeInfinity;
    _effRight = double.infinity;
    _effTop = double.infinity;
    _effCoversAll = true;
  }

  void _ensureClipsForBounds(
      double minX, double minY, double maxX, double maxY) {
    if (_pendingClips.isEmpty) return;
    if (!minX.isFinite || !minY.isFinite || !maxX.isFinite || !maxY.isFinite) {
      _flushAll();
      return;
    }
    if (_effCoversAll) return;
    if (!(minX > _effLeft &&
        minY > _effBottom &&
        maxX < _effRight &&
        maxY < _effTop)) {
      _flushAll();
    }
  }

  void _ensureClipsForPath(PdfPath path, double pad) {
    if (_pendingClips.isEmpty || _effCoversAll) return;
    final effL = _effLeft;
    final effB = _effBottom;
    final effR = _effRight;
    final effT = _effTop;
    final cursor = path.cursor();
    while (cursor.moveNext()) {
      switch (cursor.verb) {
        case PdfPathVerb.moveTo || PdfPathVerb.lineTo:
          final x = cursor.x1;
          final y = cursor.y1;
          if (!(x - pad > effL &&
              x + pad < effR &&
              y - pad > effB &&
              y + pad < effT)) {
            _flushAll();
            return;
          }
        case PdfPathVerb.cubicTo:
          final x1 = cursor.x1, y1 = cursor.y1;
          if (!(x1 - pad > effL &&
              x1 + pad < effR &&
              y1 - pad > effB &&
              y1 + pad < effT)) {
            _flushAll();
            return;
          }
          final x2 = cursor.x2, y2 = cursor.y2;
          if (!(x2 - pad > effL &&
              x2 + pad < effR &&
              y2 - pad > effB &&
              y2 + pad < effT)) {
            _flushAll();
            return;
          }
          final x3 = cursor.x3, y3 = cursor.y3;
          if (!(x3 - pad > effL &&
              x3 + pad < effR &&
              y3 - pad > effB &&
              y3 + pad < effT)) {
            _flushAll();
            return;
          }
        case PdfPathVerb.close:
          break;
      }
    }
  }

  static PdfRect? _cachedPathBounds(PdfPath path) {
    final cached = _outlineBoundsCache[path];
    if (cached != null) return cached.left.isNaN ? null : cached;
    var minX = double.infinity;
    var minY = double.infinity;
    var maxX = double.negativeInfinity;
    var maxY = double.negativeInfinity;
    final cursor = path.cursor();
    while (cursor.moveNext()) {
      switch (cursor.verb) {
        case PdfPathVerb.moveTo || PdfPathVerb.lineTo:
          final x = cursor.x1, y = cursor.y1;
          if (x < minX) minX = x;
          if (x > maxX) maxX = x;
          if (y < minY) minY = y;
          if (y > maxY) maxY = y;
        case PdfPathVerb.cubicTo:
          final x1 = cursor.x1, y1 = cursor.y1;
          final x2 = cursor.x2, y2 = cursor.y2;
          final x3 = cursor.x3, y3 = cursor.y3;
          if (x1 < minX) minX = x1;
          if (x1 > maxX) maxX = x1;
          if (x2 < minX) minX = x2;
          if (x2 > maxX) maxX = x2;
          if (x3 < minX) minX = x3;
          if (x3 > maxX) maxX = x3;
          if (y1 < minY) minY = y1;
          if (y1 > maxY) maxY = y1;
          if (y2 < minY) minY = y2;
          if (y2 > maxY) maxY = y2;
          if (y3 < minY) minY = y3;
          if (y3 > maxY) maxY = y3;
        case PdfPathVerb.close:
          break;
      }
    }
    if (maxX < minX) {
      _outlineBoundsCache[path] = _emptyPathSentinel;
      return null;
    }
    final rect = PdfRect(minX, minY, maxX, maxY);
    _outlineBoundsCache[path] = rect;
    return rect;
  }

  void _ensureClipsForText(PdfTextRun run) {
    if (_pendingClips.isEmpty || _effCoversAll || run.invisible) return;
    final t = run.transform;
    var minX = double.infinity;
    var minY = double.infinity;
    var maxX = double.negativeInfinity;
    var maxY = double.negativeInfinity;

    void includeBox(double l, double b, double r, double top) {
      final x0 = t.transformX(l, b), y0 = t.transformY(l, b);
      final x1 = t.transformX(r, b), y1 = t.transformY(r, b);
      final x2 = t.transformX(r, top), y2 = t.transformY(r, top);
      final x3 = t.transformX(l, top), y3 = t.transformY(l, top);
      if (x0 < minX) minX = x0;
      if (x0 > maxX) maxX = x0;
      if (x1 < minX) minX = x1;
      if (x1 > maxX) maxX = x1;
      if (x2 < minX) minX = x2;
      if (x2 > maxX) maxX = x2;
      if (x3 < minX) minX = x3;
      if (x3 > maxX) maxX = x3;
      if (y0 < minY) minY = y0;
      if (y0 > maxY) maxY = y0;
      if (y1 < minY) minY = y1;
      if (y1 > maxY) maxY = y1;
      if (y2 < minY) minY = y2;
      if (y2 > maxY) maxY = y2;
      if (y3 < minY) minY = y3;
      if (y3 > maxY) maxY = y3;
    }

    final glyphs = run.glyphs;
    if (glyphs != null) {
      for (var i = 0; i < glyphs.length; i++) {
        final g = glyphs[i];
        final outline = g.outline;
        if (outline == null) continue;
        final b = _cachedPathBounds(outline);
        if (b == null) continue;
        includeBox(
          b.left + g.offset,
          b.bottom + g.offsetY,
          b.right + g.offset,
          b.top + g.offsetY,
        );
      }
      if (maxX < minX) return; // blank glyph run paints nothing
    } else {
      if (run.text.isEmpty) return;
      includeBox(
        math.min(-1.0, run.width - 1.0),
        -2.0,
        math.max(1.0, run.width + 1.0),
        2.0,
      );
    }

    var pad = _clipContainmentPad;
    if (run.strokeColor != null) {
      pad += math.max(0.5, run.strokeWidth.abs() * 0.5) * 4.0;
    }
    _ensureClipsForBounds(minX - pad, minY - pad, maxX + pad, maxY + pad);
  }

  void _ensureClipsForImage(PdfImageRequest request) {
    if (_pendingClips.isEmpty || _effCoversAll) return;
    final t = request.transform;
    final x0 = t.transformX(0, 0), y0 = t.transformY(0, 0);
    final x1 = t.transformX(1, 0), y1 = t.transformY(1, 0);
    final x2 = t.transformX(1, 1), y2 = t.transformY(1, 1);
    final x3 = t.transformX(0, 1), y3 = t.transformY(0, 1);
    final minX = math.min(math.min(x0, x1), math.min(x2, x3));
    final maxX = math.max(math.max(x0, x1), math.max(x2, x3));
    final minY = math.min(math.min(y0, y1), math.min(y2, y3));
    final maxY = math.max(math.max(y0, y1), math.max(y2, y3));
    _ensureClipsForBounds(
      minX - _clipContainmentPad,
      minY - _clipContainmentPad,
      maxX + _clipContainmentPad,
      maxY + _clipContainmentPad,
    );
  }

  @override
  void save() {
    _depth++;
  }

  @override
  void restore() {
    if (_depth == 0) {
      _flushAll();
      target.restore();
      return;
    }
    final poppingDepth = _depth;
    var popped = false;
    while (_pendingClips.isNotEmpty &&
        _pendingClips.last.scopeDepth >= poppingDepth) {
      _pendingClips.removeLast();
      popped = true;
    }
    if (popped) _syncEffectiveClip();
    _depth--;
    if (_depth < _firstUnemittedSave) {
      _firstUnemittedSave = _depth;
      target.restore();
    }
  }

  @override
  void clipPath(PdfPath path, PdfFillRule rule) {
    final inscribed = pdfPathInscribedQuad(path);
    if (inscribed == null) {
      _flushAll();
      target.clipPath(path, rule);
      return;
    }
    final crop = cropBox;
    final cL = (crop != null && inscribed.left <= crop.left)
        ? double.negativeInfinity
        : inscribed.left;
    final cB = (crop != null && inscribed.bottom <= crop.bottom)
        ? double.negativeInfinity
        : inscribed.bottom;
    final cR = (crop != null && inscribed.right >= crop.right)
        ? double.infinity
        : inscribed.right;
    final cT = (crop != null && inscribed.top >= crop.top)
        ? double.infinity
        : inscribed.top;
    if (cL > _effLeft) _effLeft = cL;
    if (cB > _effBottom) _effBottom = cB;
    if (cR < _effRight) _effRight = cR;
    if (cT < _effTop) _effTop = cT;
    _effCoversAll = _effLeft == double.negativeInfinity &&
        _effBottom == double.negativeInfinity &&
        _effRight == double.infinity &&
        _effTop == double.infinity;
    _pendingClips.add(_PendingClip(
      _depth,
      path,
      rule,
      _effLeft,
      _effBottom,
      _effRight,
      _effTop,
      _effCoversAll,
    ));
  }

  @override
  void fillPath(PdfPath path, PdfColor color, PdfFillRule rule, double alpha) {
    _ensureClipsForPath(path, _clipContainmentPad);
    target.fillPath(path, color, rule, alpha);
  }

  @override
  void fillPathGradient(
      PdfPath path, PdfFillRule rule, PdfGradient gradient, double alpha) {
    _ensureClipsForPath(path, _clipContainmentPad);
    target.fillPathGradient(path, rule, gradient, alpha);
  }

  @override
  void fillMesh(PdfMesh mesh, double alpha) {
    _flushAll();
    target.fillMesh(mesh, alpha);
  }

  @override
  void strokePath(
      PdfPath path, PdfColor color, PdfStroke stroke, double alpha) {
    final hw = (stroke.width <= 0 ? 1.0 : stroke.width) * 0.5;
    final expand = stroke.join == 0
        ? hw * math.max(math.sqrt2, stroke.miterLimit)
        : hw * math.sqrt2;
    _ensureClipsForPath(path, expand + _clipContainmentPad);
    target.strokePath(path, color, stroke, alpha);
  }

  @override
  void drawText(PdfTextRun run) {
    _ensureClipsForText(run);
    target.drawText(run);
  }

  @override
  void drawImage(PdfImageRequest request) {
    _ensureClipsForImage(request);
    target.drawImage(request);
  }

  @override
  void setBlendMode(PdfBlendMode mode) {
    _flushSavesOnly();
    target.setBlendMode(mode);
  }

  @override
  void setOverprint(
      {required bool fill, required bool stroke, required int mode}) {
    _flushSavesOnly();
    target.setOverprint(fill: fill, stroke: stroke, mode: mode);
  }

  @override
  void beginGroup(double alpha, {bool knockout = false}) {
    _flushAll();
    _groupEntryDepths.add(_depth);
    target.beginGroup(alpha, knockout: knockout);
  }

  @override
  void endGroup() {
    final entryDepth =
        _groupEntryDepths.isEmpty ? 0 : _groupEntryDepths.removeLast();
    var popped = false;
    while (_pendingClips.isNotEmpty &&
        _pendingClips.last.scopeDepth >= entryDepth) {
      _pendingClips.removeLast();
      popped = true;
    }
    if (popped) _syncEffectiveClip();
    target.endGroup();
  }

  @override
  void beginSoftMasked() {
    _flushAll();
    target.beginSoftMasked();
  }

  @override
  void endSoftMasked({
    required bool luminosity,
    required PdfRect backdrop,
    required void Function() drawMask,
    double backdropLuminance = 0,
    double transferScale = 1,
    double transferOffset = 0,
  }) {
    _flushAll();
    target.endSoftMasked(
      luminosity: luminosity,
      backdrop: backdrop,
      backdropLuminance: backdropLuminance,
      transferScale: transferScale,
      transferOffset: transferOffset,
      drawMask: () {
        // Mask painting runs in its own isolated scope stack on this device.
        final savedDepth = _depth;
        final savedFirstUnemitted = _firstUnemittedSave;
        final savedPending = _pendingClips;
        final savedEffL = _effLeft;
        final savedEffB = _effBottom;
        final savedEffR = _effRight;
        final savedEffT = _effTop;
        final savedEffCoversAll = _effCoversAll;
        final savedGroups = _groupEntryDepths;
        _depth = 0;
        _firstUnemittedSave = 0;
        _pendingClips = [];
        _effLeft = double.negativeInfinity;
        _effBottom = double.negativeInfinity;
        _effRight = double.infinity;
        _effTop = double.infinity;
        _effCoversAll = true;
        _groupEntryDepths = [];
        try {
          drawMask();
        } finally {
          _depth = savedDepth;
          _firstUnemittedSave = savedFirstUnemitted;
          _pendingClips = savedPending;
          _effLeft = savedEffL;
          _effBottom = savedEffB;
          _effRight = savedEffR;
          _effTop = savedEffT;
          _effCoversAll = savedEffCoversAll;
          _groupEntryDepths = savedGroups;
        }
      },
    );
  }
}

final class _ClipCompactingGroupDevice extends ClipCompactingPdfDevice
    implements PdfTransparencyGroupDevice {
  _ClipCompactingGroupDevice(super.target, {super.cropBox}) : super._();

  @override
  void beginTransparencyGroup(
    double alpha, {
    required bool knockout,
    required bool isolated,
    PdfRect? bounds,
    PdfColor? backdropColor,
  }) {
    _flushAll();
    _groupEntryDepths.add(_depth);
    (target as PdfTransparencyGroupDevice).beginTransparencyGroup(
      alpha,
      knockout: knockout,
      isolated: isolated,
      bounds: bounds,
      backdropColor: backdropColor,
    );
  }
}

final class _ClipCompactingTiledDevice extends ClipCompactingPdfDevice
    implements PdfTiledCellSink {
  _ClipCompactingTiledDevice(super.target, {super.cropBox}) : super._();

  @override
  void drawTiledCell(PdfDrawTiledCellCommand command) {
    _flushAll();
    (target as PdfTiledCellSink).drawTiledCell(command);
  }
}

final class _ClipCompactingTiledGroupDevice extends ClipCompactingPdfDevice
    implements PdfTiledCellSink, PdfTransparencyGroupDevice {
  _ClipCompactingTiledGroupDevice(super.target, {super.cropBox}) : super._();

  @override
  void drawTiledCell(PdfDrawTiledCellCommand command) {
    _flushAll();
    (target as PdfTiledCellSink).drawTiledCell(command);
  }

  @override
  void beginTransparencyGroup(
    double alpha, {
    required bool knockout,
    required bool isolated,
    PdfRect? bounds,
    PdfColor? backdropColor,
  }) {
    _flushAll();
    _groupEntryDepths.add(_depth);
    (target as PdfTransparencyGroupDevice).beginTransparencyGroup(
      alpha,
      knockout: knockout,
      isolated: isolated,
      bounds: bounds,
      backdropColor: backdropColor,
    );
  }
}

/// Compacts a recorded command list by replaying it through
/// [ClipCompactingPdfDevice].
List<PdfRenderCommand> compactRedundantClips(
  List<PdfRenderCommand> commands, {
  PdfRect? cropBox,
}) {
  var hasClipOrSave = false;
  for (var i = 0; i < commands.length; i++) {
    final c = commands[i];
    if (c is PdfClipPathCommand || c is PdfSaveCommand) {
      hasClipOrSave = true;
      break;
    }
  }
  if (!hasClipOrSave) return commands;
  final out = _ListCollector();
  replayCommands(commands, ClipCompactingPdfDevice.wrap(out, cropBox: cropBox));
  return out.commands;
}

final class _ListCollector
    implements PdfDevice, PdfTiledCellSink, PdfTransparencyGroupDevice {
  final List<PdfRenderCommand> commands = [];
  late List<PdfRenderCommand> _target = commands;

  @override
  void save() => _target.add(const PdfSaveCommand());
  @override
  void restore() => _target.add(const PdfRestoreCommand());
  @override
  void fillPath(PdfPath path, PdfColor color, PdfFillRule rule, double alpha) =>
      _target.add(PdfFillPathCommand(path, color, rule, alpha));
  @override
  void fillPathGradient(
          PdfPath path, PdfFillRule rule, PdfGradient gradient, double alpha) =>
      _target.add(PdfFillPathGradientCommand(path, rule, gradient, alpha));
  @override
  void fillMesh(PdfMesh mesh, double alpha) =>
      _target.add(PdfFillMeshCommand(mesh, alpha));
  @override
  void strokePath(
          PdfPath path, PdfColor color, PdfStroke stroke, double alpha) =>
      _target.add(PdfStrokePathCommand(path, color, stroke, alpha));
  @override
  void clipPath(PdfPath path, PdfFillRule rule) =>
      _target.add(PdfClipPathCommand(path, rule));
  @override
  void drawText(PdfTextRun run) => _target.add(PdfDrawTextCommand(run));
  @override
  void drawImage(PdfImageRequest request) =>
      _target.add(PdfDrawImageCommand(request));
  @override
  void setBlendMode(PdfBlendMode mode) =>
      _target.add(PdfSetBlendModeCommand(mode));
  @override
  void setOverprint(
          {required bool fill, required bool stroke, required int mode}) =>
      _target
          .add(PdfSetOverprintCommand(fill: fill, stroke: stroke, mode: mode));
  @override
  void beginGroup(double alpha, {bool knockout = false}) =>
      _target.add(PdfBeginGroupCommand(alpha, knockout: knockout));
  @override
  void beginTransparencyGroup(
    double alpha, {
    required bool knockout,
    required bool isolated,
    PdfRect? bounds,
    PdfColor? backdropColor,
  }) =>
      _target.add(PdfBeginGroupCommand(
        alpha,
        knockout: knockout,
        isolated: isolated,
        bounds: bounds,
        backdropColor: backdropColor,
      ));
  @override
  void endGroup() => _target.add(const PdfEndGroupCommand());
  @override
  void beginSoftMasked() => _target.add(const PdfBeginSoftMaskedCommand());
  @override
  void endSoftMasked({
    required bool luminosity,
    required PdfRect backdrop,
    required void Function() drawMask,
    double backdropLuminance = 0,
    double transferScale = 1,
    double transferOffset = 0,
  }) {
    final maskCommands = <PdfRenderCommand>[];
    final saved = _target;
    _target = maskCommands;
    drawMask();
    _target = saved;
    _target.add(PdfEndSoftMaskedCommand(
      luminosity: luminosity,
      backdrop: backdrop,
      maskCommands: maskCommands,
      backdropLuminance: backdropLuminance,
      transferScale: transferScale,
      transferOffset: transferOffset,
    ));
  }

  @override
  void drawTiledCell(PdfDrawTiledCellCommand command) => _target.add(command);
}
