import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:pdf_graphics/pdf_graphics.dart';

/// One paint command of a tiling-pattern cell, reduced to geometry that can be
/// repeated across the whole pattern grid in a single engine draw.
///
/// Exactly one of [segments], [stroke] and neither is set:
///  * [segments]: hairlines, as `x0 y0 x1 y1` quads - draw with [strokeStyle];
///  * [strokeStyle] with [path]: a stroked path the cell clip never touches;
///  * neither: a filled path (an ordinary fill, or a wide straight stroke
///    already turned into its clipped outline).
class PdfMergedCellLayer {
  PdfMergedCellLayer.fill(ui.Path this.path, this.verbs, this.color, this.alpha)
      : segments = null,
        strokeStyle = null;

  PdfMergedCellLayer.stroke(
      ui.Path this.path, this.verbs, PdfStrokePathCommand command)
      : segments = null,
        strokeStyle = command.stroke,
        color = command.color,
        alpha = command.alpha;

  PdfMergedCellLayer.hairlines(
      Float64List this.segments, PdfStrokePathCommand command)
      : path = null,
        verbs = segments.length ~/ 2,
        strokeStyle = command.stroke,
        color = command.color,
        alpha = command.alpha;

  final ui.Path? path;
  final Float64List? segments;

  /// Path verbs one repeat contributes, for sizing the merged draws.
  final int verbs;
  final PdfStroke? strokeStyle;
  final PdfColor color;
  final double alpha;
}

/// A cell reduced by [mergeTiledCell].
class PdfMergedCell {
  const PdfMergedCell(this.columns, this.layers);

  /// Columns of the repeat grid; origins are row-major.
  final int columns;

  /// The cell's paint commands, in painting order.
  final List<PdfMergedCellLayer> layers;
}

/// The hairline [segments] of one cell repeated over the whole grid, as
/// `PointMode.lines` pairs.
///
/// A hatch line that leaves its cell where a neighbouring repeat picks it up -
/// corner to corner, or edge to edge - is one long line across the region, so
/// it is emitted as one: a run of N repeats costs one segment instead of N,
/// and the joints are not painted twice.
Float32List repeatHairlines(
    Float64List segments, PdfDrawTiledCellCommand command, int columns) {
  final ox = command.originsX, oy = command.originsY;
  final rows = ox.length ~/ columns;
  final ux = columns > 1 ? ox[1] - ox[0] : 0.0;
  final uy = columns > 1 ? oy[1] - oy[0] : 0.0;
  final vx = rows > 1 ? ox[columns] - ox[0] : 0.0;
  final vy = rows > 1 ? oy[columns] - oy[0] : 0.0;
  final out = Float32List(segments.length * ox.length);
  var n = 0;
  for (var i = 0; i < segments.length; i += 4) {
    final x0 = segments[i], y0 = segments[i + 1];
    final x1 = segments[i + 2], y1 = segments[i + 3];
    // The repeat this line carries on into, as a grid step.
    var stepC = 0, stepR = 0;
    for (var r = rows > 1 ? -1 : 0; r <= (rows > 1 ? 1 : 0); r++) {
      for (var c = columns > 1 ? -1 : 0; c <= (columns > 1 ? 1 : 0); c++) {
        if ((c != 0 || r != 0) &&
            (x0 + c * ux + r * vx - x1).abs() <= _CellBox._slack &&
            (y0 + c * uy + r * vy - y1).abs() <= _CellBox._slack) {
          stepC = c;
          stepR = r;
        }
      }
    }
    for (var t = 0; t < ox.length; t++) {
      var last = t;
      if (stepC != 0 || stepR != 0) {
        final c = t % columns, r = t ~/ columns;
        final fromC = c - stepC, fromR = r - stepR;
        if (fromC >= 0 && fromC < columns && fromR >= 0 && fromR < rows) {
          continue; // drawn by the run that reaches this repeat
        }
        final more = math.min(_room(c, stepC, columns), _room(r, stepR, rows));
        last = t + more * (stepR * columns + stepC);
      }
      out[n++] = x0 + ox[t];
      out[n++] = y0 + oy[t];
      out[n++] = x1 + ox[last];
      out[n++] = y1 + oy[last];
    }
  }
  return Float32List.sublistView(out, 0, n);
}

/// Steps of [step] that can be taken from [at] and stay in `0..<count`; an
/// axis the line does not move along never limits it.
int _room(int at, int step, int count) => switch (step) {
      0 => 1 << 30,
      > 0 => count - 1 - at,
      _ => at,
    };

/// Reduces a tiled cell to [PdfMergedCellLayer]s, or null when the cell has to
/// be stamped repeat by repeat.
///
/// Stamping costs a save, a translate, a clip, a picture draw and a restore
/// per repeat, and a hatched sheet has tens of thousands of repeats. Drawing
/// each paint command once for the *whole* grid instead is only the same
/// picture when
///
///  1. the repeats cannot overlap, so painting command by command rather than
///     repeat by repeat cannot change which paint ends up on top; and
///  2. the per-repeat clip to the pattern's /BBox (§8.7.3.1) is honoured
///     without a clip. Paint wholly inside the box needs none. Straight
///     strokes that cross it - every diagonal hatch, whose line runs corner to
///     corner - are clipped here, geometrically, once.
///
/// Both are proved from the command itself, and anything unproven returns
/// null: text, images, gradients, groups, nested clips, blend modes, curves
/// that cross the box.
///
/// [paintedWidth] is the device's stroke width floor
/// (`CanvasPdfDevice.strokeWidthFor`): 0 means a one-device-pixel hairline.
/// [needsFloor] tells whether the device paints more than the exact fill for a
/// path (thin rules), which a merged fill would lose.
PdfMergedCell? mergeTiledCell(
  PdfDrawTiledCellCommand command, {
  required double Function(double width) paintedWidth,
  required bool Function(PdfFillPathCommand fill) needsFloor,
}) {
  final cell = command.cellCommands;
  final clip = tiledCellClip(cell);
  if (clip == null) return null;
  final box = _CellBox.of(clip.path);
  if (box == null) return null;
  final columns = box.gridColumns(command);
  if (columns == null) return null;

  final layers = <PdfMergedCellLayer>[];
  for (var i = 2; i < cell.length - 1; i++) {
    final c = cell[i];
    switch (c) {
      // A nested q/Q brackets nothing here: any state it could scope (a clip,
      // a blend mode) ends the merge below.
      case PdfSaveCommand() || PdfRestoreCommand():
        continue;
      case PdfFillPathCommand():
        if (!box.contains(c.path, 0) || needsFloor(c)) return null;
        layers.add(PdfMergedCellLayer.fill(
            _uiPath(c.path)
              ..fillType = c.rule == PdfFillRule.evenOdd
                  ? ui.PathFillType.evenOdd
                  : ui.PathFillType.nonZero,
            c.path.segmentCount,
            c.color,
            c.alpha));
      case PdfStrokePathCommand():
        if (c.stroke.dashArray.isNotEmpty) return null;
        final width = paintedWidth(c.stroke.width);
        final lines = _lineSegments(c.path);
        if (lines != null && width == 0) {
          final clipped = box.clipSegments(lines);
          if (clipped.isNotEmpty) {
            layers.add(PdfMergedCellLayer.hairlines(clipped, c));
          }
          continue;
        }
        // The farthest a stroke reaches from its path: a mitre joint, or the
        // corner of a square cap.
        final reach = width /
            2 *
            math.max(
                math.sqrt2,
                lines == null && c.stroke.join == 0
                    ? math.max(1.0, c.stroke.miterLimit)
                    : 1.0);
        if (box.contains(c.path, reach)) {
          layers.add(PdfMergedCellLayer.stroke(
              _uiPath(c.path), c.path.segmentCount, c));
          continue;
        }
        if (lines == null) return null;
        final outline = box.strokeOutline(lines, width / 2, c.stroke.cap);
        if (outline == null) return null;
        if (outline.verbs > 0) {
          layers.add(PdfMergedCellLayer.fill(
              outline.path, outline.verbs, c.color, c.alpha));
        }
      default:
        return null;
    }
  }
  return PdfMergedCell(columns, layers);
}

/// The /BBox clip that bounds everything [cell] paints - `q`, the clip, the
/// content, and the `Q` that closes that same `q` - or null when the cell is
/// not bracketed that way.
PdfClipPathCommand? tiledCellClip(List<PdfRenderCommand> cell) {
  if (cell.length < 3 || cell.first is! PdfSaveCommand) return null;
  final clip = cell[1];
  if (clip is! PdfClipPathCommand) return null;
  var depth = 0;
  for (var i = 0; i < cell.length; i++) {
    final c = cell[i];
    if (c is PdfSaveCommand) {
      depth++;
    } else if (c is PdfRestoreCommand) {
      depth--;
      if (depth == 0) return i == cell.length - 1 ? clip : null;
    }
  }
  return null;
}

/// The parallelogram a cell is clipped to, with coordinates in which it is the
/// unit square: `p = corner + a * u + b * v`.
class _CellBox {
  _CellBox(this.x, this.y, this.ux, this.uy, this.vx, this.vy)
      : det = ux * vy - uy * vx;

  final double x, y, ux, uy, vx, vy, det;

  /// Slack in page units. Content drawn exactly to the box edge differs from
  /// it only by rounding, but a transcript that crossed the worker seam has
  /// float32 coordinates: up to ~5e-4 off on a 14400-unit sheet.
  static const _slack = 2e-3;

  /// [_slack] as a fraction of the box along each axis.
  late final double _epsA = _slack * math.sqrt(vx * vx + vy * vy) / det.abs();
  late final double _epsB = _slack * math.sqrt(ux * ux + uy * uy) / det.abs();

  static _CellBox? of(PdfPath path) {
    final xs = <double>[], ys = <double>[];
    final cursor = path.cursor();
    while (cursor.moveNext()) {
      switch (cursor.verb) {
        case PdfPathVerb.moveTo:
          if (xs.isNotEmpty) return null;
          xs.add(cursor.x1);
          ys.add(cursor.y1);
        case PdfPathVerb.lineTo:
          if (xs.isEmpty) return null;
          xs.add(cursor.x1);
          ys.add(cursor.y1);
        case PdfPathVerb.cubicTo:
          return null;
        case PdfPathVerb.close:
          break;
      }
    }
    if (xs.length == 5 &&
        (xs[4] - xs[0]).abs() <= _slack &&
        (ys[4] - ys[0]).abs() <= _slack) {
      xs.removeLast();
      ys.removeLast();
    }
    if (xs.length != 4) return null;
    final box = _CellBox(xs[0], ys[0], xs[1] - xs[0], ys[1] - ys[0],
        xs[3] - xs[0], ys[3] - ys[0]);
    final size = box.ux.abs() + box.uy.abs() + box.vx.abs() + box.vy.abs();
    if (!size.isFinite || box.det.abs() <= 1e-9 * size * size) return null;
    // The fourth corner has to complete a parallelogram.
    if ((xs[1] + xs[3] - xs[0] - xs[2]).abs() > _slack ||
        (ys[1] + ys[3] - ys[0] - ys[2]).abs() > _slack) {
      return null;
    }
    return box;
  }

  double a(double px, double py) => ((px - x) * vy - (py - y) * vx) / det;
  double b(double px, double py) => (ux * (py - y) - uy * (px - x)) / det;

  /// Columns of the row-major grid [command]'s origins form, as the interpreter
  /// emits them, or null when they form none or its repeats of this box overlap.
  int? gridColumns(PdfDrawTiledCellCommand command) {
    final ox = command.originsX, oy = command.originsY;
    final n = ox.length;
    if (n < 2) return 1;
    double da(int i) => ((ox[i] - ox[0]) * vy - (oy[i] - oy[0]) * vx) / det;
    double db(int i) => (ux * (oy[i] - oy[0]) - uy * (ox[i] - ox[0])) / det;
    var columns = 1;
    while (columns < n && db(columns).abs() < _epsB) {
      columns++;
    }
    final stepA = columns > 1 ? da(1) : 0.0;
    final stepB = columns < n ? db(columns) : 0.0;
    if (columns > 1 && stepA.abs() < 1 - _epsA) return null;
    if (columns < n && stepB.abs() < 1 - _epsB) return null;
    for (var i = 1; i < n; i++) {
      if ((da(i) - (i % columns) * stepA).abs() > _epsA ||
          (db(i) - (i ~/ columns) * stepB).abs() > _epsB) {
        return null;
      }
    }
    return columns;
  }

  /// Whether [path], grown by [reach] page units on every side, stays inside
  /// the box. Bézier control points stand in for the curve they enclose.
  bool contains(PdfPath path, double reach) {
    final slackA = reach * math.sqrt(vx * vx + vy * vy) / det.abs() - _epsA;
    final slackB = reach * math.sqrt(ux * ux + uy * uy) / det.abs() - _epsB;
    bool inside(double px, double py) {
      final pa = a(px, py), pb = b(px, py);
      return pa >= slackA &&
          pa <= 1 - slackA &&
          pb >= slackB &&
          pb <= 1 - slackB;
    }

    final cursor = path.cursor();
    while (cursor.moveNext()) {
      switch (cursor.verb) {
        case PdfPathVerb.moveTo || PdfPathVerb.lineTo:
          if (!inside(cursor.x1, cursor.y1)) return false;
        case PdfPathVerb.cubicTo:
          if (!inside(cursor.x1, cursor.y1) ||
              !inside(cursor.x2, cursor.y2) ||
              !inside(cursor.x3, cursor.y3)) {
            return false;
          }
        case PdfPathVerb.close:
          break;
      }
    }
    return true;
  }

  /// [lines] cut to the box (Liang-Barsky in box coordinates). A line that
  /// only touches the box disappears.
  Float64List clipSegments(Float64List lines) {
    final out = Float64List(lines.length);
    var n = 0;
    for (var i = 0; i < lines.length; i += 4) {
      final x0 = lines[i], y0 = lines[i + 1];
      final dx = lines[i + 2] - x0, dy = lines[i + 3] - y0;
      final a0 = a(x0, y0), b0 = b(x0, y0);
      final da = a(lines[i + 2], lines[i + 3]) - a0;
      final db = b(lines[i + 2], lines[i + 3]) - b0;
      var t0 = 0.0, t1 = 1.0;
      var visible = true;
      void cut(double start, double delta, double eps) {
        if (delta.abs() < 1e-12) {
          if (start < -eps || start > 1 + eps) visible = false;
          return;
        }
        var enter = -start / delta, leave = (1 - start) / delta;
        if (enter > leave) (enter, leave) = (leave, enter);
        t0 = math.max(t0, enter);
        t1 = math.min(t1, leave);
      }

      cut(a0, da, _epsA);
      cut(b0, db, _epsB);
      if (!visible || (t1 - t0) * (dx.abs() + dy.abs()) <= _slack) continue;
      out[n++] = x0 + dx * t0;
      out[n++] = y0 + dy * t0;
      out[n++] = x0 + dx * t1;
      out[n++] = y0 + dy * t1;
    }
    return Float64List.sublistView(out, 0, n);
  }

  /// The area straight strokes [lines] cover inside the box, as polygons for a
  /// nonzero fill; null when a cap would show inside the box in a way a
  /// polygon does not reproduce (a round cap).
  ({ui.Path path, int verbs})? strokeOutline(
      Float64List lines, double half, int cap) {
    final path = ui.Path();
    var verbs = 0;
    for (var i = 0; i < lines.length; i += 4) {
      var x0 = lines[i], y0 = lines[i + 1];
      var x1 = lines[i + 2], y1 = lines[i + 3];
      final length = math.sqrt((x1 - x0) * (x1 - x0) + (y1 - y0) * (y1 - y0));
      if (length <= 1e-9) return null;
      final tx = (x1 - x0) / length, ty = (y1 - y0) / length;
      if (cap != 0) {
        final startShows = _reachesPast(x0, y0, -tx, -ty);
        final endShows = _reachesPast(x1, y1, tx, ty);
        if (cap == 1 && (startShows || endShows)) return null;
        x0 -= tx * half;
        y0 -= ty * half;
        x1 += tx * half;
        y1 += ty * half;
      }
      final nx = -ty * half, ny = tx * half;
      // Box coordinates, one winding for every quad: overlapping strokes of
      // one path are painted once, so their outlines must not cancel.
      var poly = <double>[
        a(x0 + nx, y0 + ny), b(x0 + nx, y0 + ny), //
        a(x0 - nx, y0 - ny), b(x0 - nx, y0 - ny),
        a(x1 - nx, y1 - ny), b(x1 - nx, y1 - ny),
        a(x1 + nx, y1 + ny), b(x1 + nx, y1 + ny),
      ];
      poly = _clipHalfPlane(poly, 0, false);
      poly = _clipHalfPlane(poly, 0, true);
      poly = _clipHalfPlane(poly, 1, false);
      poly = _clipHalfPlane(poly, 1, true);
      if (poly.length < 6) continue;
      for (var p = 0; p < poly.length; p += 2) {
        final px = x + poly[p] * ux + poly[p + 1] * vx;
        final py = y + poly[p] * uy + poly[p + 1] * vy;
        p == 0 ? path.moveTo(px, py) : path.lineTo(px, py);
      }
      path.close();
      verbs += poly.length ~/ 2 + 1;
    }
    return (path: path, verbs: verbs);
  }

  /// Whether any of the box lies beyond the line through (px, py) that is
  /// perpendicular to the direction (dx, dy) - where a cap would be painted.
  bool _reachesPast(double px, double py, double dx, double dy) {
    for (var corner = 0; corner < 4; corner++) {
      final cx = x + (corner & 1) * ux + (corner >> 1) * vx;
      final cy = y + (corner & 1) * uy + (corner >> 1) * vy;
      if ((cx - px) * dx + (cy - py) * dy > _slack) return true;
    }
    return false;
  }

  /// Sutherland-Hodgman against one side of the unit square: coordinate [axis]
  /// kept `<= 1` when [upper], `>= 0` otherwise.
  static List<double> _clipHalfPlane(List<double> poly, int axis, bool upper) {
    double depth(int p) => upper ? 1 - poly[p + axis] : poly[p + axis];
    final out = <double>[];
    for (var p = 0; p < poly.length; p += 2) {
      final q = (p + 2) % poly.length;
      final dp = depth(p), dq = depth(q);
      if (dp >= 0) {
        out
          ..add(poly[p])
          ..add(poly[p + 1]);
      }
      if ((dp > 0 && dq < 0) || (dp < 0 && dq > 0)) {
        final t = dp / (dp - dq);
        out
          ..add(poly[p] + (poly[q] - poly[p]) * t)
          ..add(poly[p + 1] + (poly[q + 1] - poly[p + 1]) * t);
      }
    }
    return out;
  }
}

/// [path] as `x0 y0 x1 y1` quads when it is nothing but two-point subpaths.
Float64List? _lineSegments(PdfPath path) {
  final count = path.segmentCount;
  if (count == 0 || count.isOdd) return null;
  final out = Float64List(count * 2);
  final cursor = path.cursor();
  var i = 0;
  while (cursor.moveNext()) {
    final expected = (i >> 1).isEven ? PdfPathVerb.moveTo : PdfPathVerb.lineTo;
    if (cursor.verb != expected) return null;
    out[i++] = cursor.x1;
    out[i++] = cursor.y1;
  }
  return out;
}

ui.Path _uiPath(PdfPath path) {
  final out = ui.Path();
  final cursor = path.cursor();
  while (cursor.moveNext()) {
    switch (cursor.verb) {
      case PdfPathVerb.moveTo:
        out.moveTo(cursor.x1, cursor.y1);
      case PdfPathVerb.lineTo:
        out.lineTo(cursor.x1, cursor.y1);
      case PdfPathVerb.cubicTo:
        out.cubicTo(
            cursor.x1, cursor.y1, cursor.x2, cursor.y2, cursor.x3, cursor.y3);
      case PdfPathVerb.close:
        out.close();
    }
  }
  return out;
}
