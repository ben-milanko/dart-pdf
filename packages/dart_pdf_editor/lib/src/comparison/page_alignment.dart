import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect, Size;

import 'package:flutter/foundation.dart' show immutable;
import 'package:pdf_graphics/pdf_graphics.dart'
    show PdfCancellationToken, PdfCancelledException;

import '../ui_pause.dart';

/// Where one revision of a sheet sits on the other: a move, a uniform scale
/// and a turn that carry a point of the before page onto the after page.
///
/// Both sides are the page as displayed: points, y down from the top-left
/// corner, /Rotate already applied. Two revisions plotted the same way are
/// [identity].
@immutable
class PdfPageAlignment {
  /// The transform `x' = a·x - b·y + dx`, `y' = b·x + a·y + dy`.
  const PdfPageAlignment.raw(this.a, this.b, this.dx, this.dy);

  /// Scales by [scale], turns by [rotation] radians (clockwise as displayed),
  /// then moves by ([dx], [dy]).
  factory PdfPageAlignment({
    double scale = 1,
    double rotation = 0,
    double dx = 0,
    double dy = 0,
  }) =>
      PdfPageAlignment.raw(
          scale * math.cos(rotation), scale * math.sin(rotation), dx, dy);

  /// The alignment that carries [before1] onto [after1] and [before2] onto
  /// [after2], or null when either pair of points is too close together to
  /// say anything about scale.
  static PdfPageAlignment? fromPoints({
    required Offset before1,
    required Offset after1,
    required Offset before2,
    required Offset after2,
  }) {
    final p = before2 - before1, q = after2 - after1;
    if (p.distance < minPointDistance || q.distance < minPointDistance) {
      return null;
    }
    final d = p.distanceSquared;
    final a = (p.dx * q.dx + p.dy * q.dy) / d;
    final b = (p.dx * q.dy - p.dy * q.dx) / d;
    return PdfPageAlignment.raw(
        a,
        b,
        after1.dx - (a * before1.dx - b * before1.dy),
        after1.dy - (b * before1.dx + a * before1.dy));
  }

  /// Whether a [before] sheet laid on an [after] sheet this way could be meant:
  /// some of it lands there, at no more than five times the size the two
  /// sheets themselves suggest.
  bool isPlausible(Size before, Size after) {
    if (before.isEmpty || after.isEmpty) return false;
    final sheets = after.longestSide / before.longestSide;
    if (scale > 5 * math.max(1, sheets) || scale * 5 < math.min(1, sheets)) {
      return false;
    }
    final placed = applyRect(Offset.zero & before);
    final shared = placed.intersect(Offset.zero & after);
    return shared.width > 0 &&
        shared.height > 0 &&
        shared.width * shared.height >
            0.05 *
                math.min(
                    placed.width * placed.height, after.width * after.height);
  }

  static const PdfPageAlignment identity = PdfPageAlignment.raw(1, 0, 0, 0);

  /// Closest two picked points may be, in points, for [fromPoints].
  static const double minPointDistance = 4;

  final double a;
  final double b;
  final double dx;
  final double dy;

  double get scale => math.sqrt(a * a + b * b);

  /// Radians, clockwise as displayed.
  double get rotation => math.atan2(b, a);

  bool get isIdentity => a == 1 && b == 0 && dx == 0 && dy == 0;

  Offset apply(Offset p) =>
      Offset(a * p.dx - b * p.dy + dx, b * p.dx + a * p.dy + dy);

  /// The box around [rect] once moved.
  Rect applyRect(Rect rect) {
    final corners = [
      apply(rect.topLeft),
      apply(rect.topRight),
      apply(rect.bottomLeft),
      apply(rect.bottomRight),
    ];
    var box = Rect.fromPoints(corners[0], corners[1]);
    for (final c in corners.skip(2)) {
      box = box.expandToInclude(Rect.fromPoints(c, c));
    }
    return box;
  }

  /// Carries the after page back onto the before page.
  PdfPageAlignment get inverse {
    final d = a * a + b * b;
    final ia = a / d, ib = -b / d;
    return PdfPageAlignment.raw(
        ia, ib, -(ia * dx - ib * dy), -(ib * dx + ia * dy));
  }

  /// This alignment moved by ([x], [y]) points on the after page.
  PdfPageAlignment nudged(double x, double y) =>
      PdfPageAlignment.raw(a, b, dx + x, dy + y);

  /// The transform as a column-major 4×4 matrix, for `Canvas.transform`.
  Float64List toMatrix() => Float64List.fromList([
        a, b, 0, 0, //
        -b, a, 0, 0, //
        0, 0, 1, 0, //
        dx, dy, 0, 1,
      ]);

  @override
  bool operator ==(Object other) =>
      other is PdfPageAlignment &&
      other.a == a &&
      other.b == b &&
      other.dx == dx &&
      other.dy == dy;

  @override
  int get hashCode => Object.hash(a, b, dx, dy);

  @override
  String toString() => 'PdfPageAlignment(scale: ${scale.toStringAsFixed(5)}, '
      'rotation: ${(rotation * 180 / math.pi).toStringAsFixed(3)}°, '
      'dx: ${dx.toStringAsFixed(2)}, dy: ${dy.toStringAsFixed(2)})';
}

/// How dark each pixel of a page is, at low resolution: what
/// [PdfAlignmentEstimator] matches.
class PdfInkMap {
  PdfInkMap(this.width, this.height, this.ratio, this.ink)
      : assert(ink.length == width * height);

  /// Reads darkness from RGBA pixels.
  factory PdfInkMap.fromRgba(
      Uint8List rgba, int width, int height, double ratio) {
    final ink = Uint8List(width * height);
    for (var i = 0, p = 0; p < ink.length; i += 4, p++) {
      var low = rgba[i];
      if (rgba[i + 1] < low) low = rgba[i + 1];
      if (rgba[i + 2] < low) low = rgba[i + 2];
      ink[p] = 255 - low;
    }
    return PdfInkMap(width, height, ratio, ink);
  }

  final int width;
  final int height;

  /// Pixels per point. Both maps of an estimate share it.
  final double ratio;

  /// 0 for paper to 255 for black, row by row.
  final Uint8List ink;
}

/// What [PdfAlignmentEstimator.estimate] found.
class PdfAlignmentEstimate {
  const PdfAlignmentEstimate(this.alignment, this.match, this.unalignedMatch);

  /// The alignment to use: [PdfPageAlignment.identity] unless moving the
  /// before page measurably improves the match.
  final PdfPageAlignment alignment;

  /// The share of both sheets' ink that coincides under [alignment], 0 to 1.
  final double match;

  /// The same measure with the pages left where they are.
  final double unalignedMatch;
}

/// Finds how one revision of a sheet sits on the other from the drawings
/// themselves.
///
/// Plotted sheets are full of long horizontal and vertical lines, so the ink
/// summed along the rows and along the columns finds the scale and the move
/// cheaply. Small tiles matched across the sheet then correct the rest,
/// including a slight turn, to a fraction of a pixel. The result is used only
/// when it beats leaving the sheets alone.
class PdfAlignmentEstimator {
  PdfAlignmentEstimator(PdfInkMap before, PdfInkMap after,
      {PdfCancellationToken? cancellation})
      : assert((before.ratio - after.ratio).abs() < 1e-9),
        _token = cancellation ?? PdfCancellationToken(),
        _ratio = after.ratio,
        _before = _Field.blurred(before),
        _after = _Field.blurred(after);

  /// Pixels along the longer side that an ink map is worth making.
  static const int mapSide = 1400;

  /// An untouched match this good is left alone.
  static const double goodMatch = 0.97;

  /// How much better a match has to be before the sheet is moved.
  static const double _gain = 0.03;

  /// The least two sheets have to have in common for a move to be believed.
  static const double _leastMatch = 0.3;

  final PdfCancellationToken _token;
  final double _ratio;
  final _Field _before;
  final _Field _after;
  final PdfUiPause _pause = PdfUiPause();

  Future<void> _breathe() async {
    await _pause();
    if (_token.cancelled) throw const PdfCancelledException();
  }

  /// [from] starts the search at a hand-made alignment and only fine-tunes
  /// it: the sheets are not moved more than a few points from there.
  Future<PdfAlignmentEstimate> estimate({PdfPageAlignment? from}) async {
    if (from != null) return _tidy(from);
    const still = PdfPageAlignment.identity;
    final unaligned = _match(still);
    if (unaligned >= goodMatch || _before.isBlank || _after.isBlank) {
      return PdfAlignmentEstimate(still, unaligned, unaligned);
    }
    await _breathe();
    var best = still;
    var bestMatch = unaligned;
    Future<void> consider(PdfPageAlignment start) async {
      final refined = await _refine(start);
      final match = _match(refined);
      if (match > bestMatch) {
        best = refined;
        bestMatch = match;
      }
      await _breathe();
    }

    await consider(still);
    if (bestMatch < 0.8) {
      for (final start in await _fromProfiles(wide: false)) {
        await consider(start);
        if (bestMatch >= 0.8) break;
      }
    }
    if (bestMatch < 0.5) {
      for (final start in await _fromProfiles(wide: true)) {
        await consider(start);
        if (bestMatch >= 0.5) break;
      }
    }
    if (bestMatch < _leastMatch || bestMatch < unaligned + _gain) {
      return PdfAlignmentEstimate(still, unaligned, unaligned);
    }
    (best, bestMatch) = _simplest(best, bestMatch);
    if (best.isIdentity || bestMatch < unaligned + _gain) {
      return PdfAlignmentEstimate(still, unaligned, unaligned);
    }
    return PdfAlignmentEstimate(best, bestMatch, unaligned);
  }

  Future<PdfAlignmentEstimate> _tidy(PdfPageAlignment from) async {
    final given = _match(from);
    await _breathe();
    final refined = await _refine(from);
    final match = _match(refined);
    // the reader's own points win unless the drawing clearly agrees better
    final centre = Offset(_before.width / 2, _before.height / 2) / _ratio;
    final moved = (refined.apply(centre) - from.apply(centre)).distance;
    return match > given + 0.01 && moved < 12
        ? PdfAlignmentEstimate(refined, match, given)
        : PdfAlignmentEstimate(from, given, given);
  }

  /// Prefers no turn, no scale and no move over tiny ones that fit no better.
  (PdfPageAlignment, double) _simplest(PdfPageAlignment t, double match) {
    final centre = Offset(_before.width / 2, _before.height / 2) / _ratio;
    final to = t.apply(centre);
    PdfPageAlignment about(double scale, double rotation) {
      final still = PdfPageAlignment(scale: scale, rotation: rotation);
      final d = to - still.apply(centre);
      return still.nudged(d.dx, d.dy);
    }

    for (final simpler in [
      if ((to - centre).distance < 0.5) PdfPageAlignment.identity,
      about(1, 0),
      about(t.scale, 0),
      about(1, t.rotation),
    ]) {
      final m = _match(simpler);
      if (m >= match - 0.004) return (simpler, m);
    }
    return (t, match);
  }

  // ----- measuring -----

  /// The share of ink that coincides under [t]: overlap over union.
  double _match(PdfPageAlignment t) {
    final back = t.inverse;
    final w = _after.width, h = _after.height;
    final after = _after.values;
    var both = 0.0, either = 0.0;
    var reached = 0.0;
    for (var y = 0; y < h; y++) {
      final row = y * w;
      // steps in before pixels per after pixel
      var bx = back.a * 0.5 - back.b * (y + 0.5) + back.dx * _ratio;
      var by = back.b * 0.5 + back.a * (y + 0.5) + back.dy * _ratio;
      for (var x = 0; x < w; x++, bx += back.a, by += back.b) {
        final v = after[row + x];
        final u = _before.at(bx, by);
        if (u == 0 && v == 0) continue;
        reached += u;
        if (u < v) {
          both += u;
          either += v;
        } else {
          both += v;
          either += u;
        }
      }
    }
    // before ink that lands off the after sheet matches nothing
    final all = _before.total * t.scale * t.scale;
    if (all > reached) either += all - reached;
    return either <= 0 ? 1 : both / either;
  }

  // ----- the first guess -----

  /// Likely alignments, best first, from the ink summed along the rows and
  /// the columns. [wide] also tries half to double size and turned sheets.
  Future<List<PdfPageAlignment>> _fromProfiles({required bool wide}) async {
    final w = _before.width.toDouble(), h = _before.height.toDouble();
    final turns = <double>[
      if (!wide)
        0
      else ...[
        0,
        for (var i = 1; i <= 8; i++) ...[
          i * math.pi / 720,
          -i * math.pi / 720,
        ],
        math.pi / 2,
        -math.pi / 2,
        math.pi,
      ],
    ];
    final targetX = _Profile.columns(_after), targetY = _Profile.rows(_after);
    final coarseX = targetX.coarse(), coarseY = targetY.coarse();
    final found = <({PdfPageAlignment t, double score})>[];
    for (final turn in turns) {
      final turned = _TurnedInk(_before, turn);
      await _breathe();
      final x = turned.x.coarse(), y = turned.y.coarse();
      final quarter = turn.abs() > 1;
      // the same drawing plotted to fill the other sheet
      final fit = math.min(_after.width / (quarter && turn.abs() < 3 ? h : w),
          _after.height / (quarter && turn.abs() < 3 ? w : h));
      final scales = <double>{
        for (final base in {1.0, if ((fit - 1).abs() > 0.005) fit})
          for (var i = -20; i <= 20; i++) base * (1 + i * 0.004),
        if (wide && turn == 0)
          for (var i = -170; i <= 170; i++) math.pow(2, i / 170).toDouble(),
      };
      for (final s in scales) {
        final sx = x.best(coarseX, s, reach: 0.4);
        final sy = y.best(coarseY, s, reach: 0.4);
        found.add((
          t: turned.alignment(
              s, sx.shift * _Profile.bin, sy.shift * _Profile.bin, _ratio),
          score: sx.score + sy.score,
        ));
        await _breathe();
      }
    }
    found.sort((p, q) => q.score.compareTo(p.score));
    // the best few that are not the same guess again
    final out = <PdfPageAlignment>[];
    final corner = Offset(w, h) / _ratio;
    for (final f in found) {
      if (out.length == 4) break;
      if (out.any((t) =>
          (t.apply(Offset.zero) - f.t.apply(Offset.zero)).distance < 6 &&
          (t.apply(corner) - f.t.apply(corner)).distance < 12)) {
        continue;
      }
      out.add(await _sharpen(f.t, targetX, targetY));
    }
    return out;
  }

  /// [t] with its scale and move settled to a pixel, on full-size profiles.
  Future<PdfPageAlignment> _sharpen(
      PdfPageAlignment t, _Profile targetX, _Profile targetY) async {
    final turned = _TurnedInk(_before, t.rotation);
    var best = t;
    var bestScore = -1.0;
    final shift = turned.shiftOf(t, _ratio);
    for (var i = -8; i <= 8; i++) {
      final s = t.scale * (1 + i * 0.0006);
      // scaling happens about the corner; keep the middle where it was
      final keepX = turned.x.values.length / 2 * (t.scale - s);
      final keepY = turned.y.values.length / 2 * (t.scale - s);
      final sx = turned.x.near(targetX, s, shift.dx + keepX, 6);
      final sy = turned.y.near(targetY, s, shift.dy + keepY, 6);
      if (sx.score + sy.score > bestScore) {
        bestScore = sx.score + sy.score;
        best = turned.alignment(s, sx.shift, sy.shift, _ratio);
      }
      await _breathe();
    }
    return best;
  }

  // ----- the fine correction -----

  static const int _tile = 48;

  /// Moves [start] so that small tiles of the two sheets agree.
  Future<PdfPageAlignment> _refine(PdfPageAlignment start) async {
    var t = start;
    for (final reach in const [7, 3, 2]) {
      final next = _fit(t, await _tileMoves(t, reach));
      if (next == null) return t;
      t = next;
    }
    return t;
  }

  /// How far tiles of the after sheet are from where [t] puts the before
  /// sheet: after-pixel positions of the before ink, and where it belongs.
  Future<List<({Offset from, Offset to})>> _tileMoves(
      PdfPageAlignment t, int reach) async {
    final back = t.inverse;
    final moves = <({Offset from, Offset to})>[];
    const across = 9, down = 7;
    const span = _tile;
    final patch = Float64List(span * span);
    final costs = Float64List((2 * reach + 1) * (2 * reach + 1));
    for (var row = 0; row < down; row++) {
      for (var column = 0; column < across; column++) {
        final spot = _after.busiest(
            Rect.fromLTRB(
                _after.width * column / across,
                _after.height * row / down,
                _after.width * (column + 1) / across,
                _after.height * (row + 1) / down),
            span,
            reach);
        if (spot == null) continue;
        final (left, top) = spot;
        // the before sheet as it would show here
        var ink = 0.0;
        for (var y = 0; y < span; y++) {
          final py = top + y + 0.5;
          var bx = back.a * (left + 0.5) - back.b * py + back.dx * _ratio;
          var by = back.b * (left + 0.5) + back.a * py + back.dy * _ratio;
          for (var x = 0; x < span; x++, bx += back.a, by += back.b) {
            final v = _before.at(bx, by);
            patch[y * span + x] = v;
            ink += v * v;
          }
        }
        if (ink < 4000) continue;
        var k = 0, bestAt = -1;
        var best = double.infinity;
        for (var oy = -reach; oy <= reach; oy++) {
          for (var ox = -reach; ox <= reach; ox++, k++) {
            var cost = 0.0;
            for (var y = 0; y < span && cost < best * 4; y++) {
              var p = (top + oy + y) * _after.width + left + ox;
              final q = y * span;
              for (var x = 0; x < span; x++, p++) {
                final d = _after.values[p] - patch[q + x];
                cost += d * d;
              }
            }
            costs[k] = cost;
            if (cost < best) {
              best = cost;
              bestAt = k;
            }
          }
        }
        await _breathe();
        final size = 2 * reach + 1;
        final ix = bestAt % size, iy = bestAt ~/ size;
        // work that was redrawn, or a tile that wants to go further, is no
        // guide to where the sheet sits
        if (best > ink * 0.6 ||
            ix == 0 ||
            iy == 0 ||
            ix == size - 1 ||
            iy == size - 1) {
          continue;
        }
        double vertex(double lo, double mid, double hi) {
          final bend = lo - 2 * mid + hi;
          return bend <= 0 ? 0 : ((lo - hi) / (2 * bend)).clamp(-0.5, 0.5);
        }

        final mx =
            ix - reach + vertex(costs[bestAt - 1], best, costs[bestAt + 1]);
        final my = iy -
            reach +
            vertex(costs[bestAt - size], best, costs[bestAt + size]);
        final at = Offset(left + span / 2, top + span / 2) / _ratio;
        moves.add((from: back.apply(at), to: at + Offset(mx, my) / _ratio));
      }
    }
    return moves;
  }

  /// The least-squares alignment through [moves], leaving out the tiles that
  /// disagree with the rest.
  PdfPageAlignment? _fit(
      PdfPageAlignment current, List<({Offset from, Offset to})> moves) {
    if (moves.isEmpty) return null;
    var kept = moves;
    // start from the median move, so a redrawn corner cannot tilt the sheet
    double median(Iterable<double> v) {
      final s = v.toList()..sort();
      return s[s.length ~/ 2];
    }

    var fit = current.nudged(
        median([for (final m in moves) m.to.dx - current.apply(m.from).dx]),
        median([for (final m in moves) m.to.dy - current.apply(m.from).dy]));
    for (var round = 0; round < 4; round++) {
      final off = [for (final m in moves) (fit.apply(m.from) - m.to).distance];
      final limit =
          math.max((round == 0 ? 3 : 0.6) / _ratio, 2.5 * median(off));
      kept = [
        for (var i = 0; i < moves.length; i++)
          if (off[i] <= limit) moves[i]
      ];
      final next = _leastSquares(kept);
      if (next == null) break;
      fit = next;
    }
    return fit;
  }

  PdfPageAlignment? _leastSquares(List<({Offset from, Offset to})> moves) {
    if (moves.length < 3) return null;
    var from = Offset.zero, to = Offset.zero;
    for (final m in moves) {
      from += m.from;
      to += m.to;
    }
    from = from / moves.length.toDouble();
    to = to / moves.length.toDouble();
    var spread = 0.0, a = 0.0, b = 0.0;
    for (final m in moves) {
      final p = m.from - from, q = m.to - to;
      spread += p.distanceSquared;
      a += p.dx * q.dx + p.dy * q.dy;
      b += p.dx * q.dy - p.dy * q.dx;
    }
    // tiles in one spot say nothing about scale
    if (spread < 2500.0 * moves.length) return null;
    a /= spread;
    b /= spread;
    return PdfPageAlignment.raw(a, b, to.dx - (a * from.dx - b * from.dy),
        to.dy - (b * from.dx + a * from.dy));
  }
}

/// An ink map, blurred a little so that a line a fraction of a pixel away
/// still half matches and the search has a slope to follow.
class _Field {
  _Field(this.width, this.height, this.values, this.total);

  factory _Field.blurred(PdfInkMap map) {
    final w = map.width, h = map.height;
    final out = Uint8List(w * h);
    final rows = Uint16List(w * h);
    for (var y = 0; y < h; y++) {
      final r = y * w;
      for (var x = 0; x < w; x++) {
        final v = map.ink[r + x];
        rows[r + x] = 2 * v +
            (x > 0 ? map.ink[r + x - 1] : v) +
            (x + 1 < w ? map.ink[r + x + 1] : v);
      }
    }
    var total = 0.0;
    for (var y = 0; y < h; y++) {
      final r = y * w;
      final up = y > 0 ? r - w : r, down = y + 1 < h ? r + w : r;
      for (var x = 0; x < w; x++) {
        final v = (2 * rows[r + x] + rows[up + x] + rows[down + x]) >> 4;
        out[r + x] = v;
        total += v;
      }
    }
    return _Field(w, h, out, total);
  }

  final int width;
  final int height;
  final Uint8List values;
  final double total;

  bool get isBlank => total == 0;

  /// The ink at a continuous pixel position (centres at .5); 0 off the sheet.
  double at(double x, double y) {
    x -= 0.5;
    y -= 0.5;
    final ix = x.floor(), iy = y.floor();
    if (ix < 0 || iy < 0 || ix + 1 >= width || iy + 1 >= height) return 0;
    final p = iy * width + ix;
    final a = values[p], b = values[p + 1];
    final c = values[p + width], d = values[p + width + 1];
    if (a | b | c | d == 0) return 0;
    final fx = x - ix, fy = y - iy;
    return (a + (b - a) * fx) * (1 - fy) + (c + (d - c) * fx) * fy;
  }

  /// The tile inside [cell] with the most detail in both directions, or null
  /// when the cell has none to go by.
  (int, int)? busiest(Rect cell, int span, int reach) {
    (int, int)? best;
    var most = 900.0;
    final step = span ~/ 2;
    for (var y = math.max(reach, cell.top.ceil());
        y + span + reach < height && y < cell.bottom;
        y += step) {
      for (var x = math.max(reach, cell.left.ceil());
          x + span + reach < width && x < cell.right;
          x += step) {
        var gx = 0.0, gy = 0.0;
        for (var j = 0; j < span; j += 2) {
          final p = (y + j) * width + x;
          for (var i = 0; i < span; i += 2) {
            final v = values[p + i];
            gx += (values[p + i + 1] - v).abs();
            gy += (values[p + i + width] - v).abs();
          }
        }
        final detail = math.min(gx, gy);
        if (detail > most) {
          most = detail;
          best = (x, y);
        }
      }
    }
    return best;
  }
}

/// Ink summed along one direction of a sheet, with the slow changes taken out
/// so that lines count and shading does not.
class _Profile {
  _Profile(this.values);

  factory _Profile.columns(_Field f) => _Profile(_columnSums(f)).._sharpen();
  factory _Profile.rows(_Field f) => _Profile(_rowSums(f)).._sharpen();

  static Float64List _columnSums(_Field f) {
    final sums = Float64List(f.width);
    for (var y = 0, p = 0; y < f.height; y++) {
      for (var x = 0; x < f.width; x++, p++) {
        sums[x] += f.values[p];
      }
    }
    return sums;
  }

  static Float64List _rowSums(_Field f) {
    final sums = Float64List(f.height);
    for (var y = 0, p = 0; y < f.height; y++) {
      for (var x = 0; x < f.width; x++, p++) {
        sums[y] += f.values[p];
      }
    }
    return sums;
  }

  /// Pixels per value of a [coarse] profile.
  static const int bin = 4;

  Float64List values;

  void _sharpen() {
    const reach = 12;
    final n = values.length;
    final running = Float64List(n + 1);
    for (var i = 0; i < n; i++) {
      running[i + 1] = running[i] + values[i];
    }
    final out = Float64List(n);
    for (var i = 0; i < n; i++) {
      final lo = math.max(0, i - reach), hi = math.min(n, i + reach + 1);
      final mean = (running[hi] - running[lo]) / (hi - lo);
      // the root keeps one long border line from outvoting everything else
      out[i] = math.sqrt(math.max(0, values[i] - mean));
    }
    values = out;
  }

  _Profile coarse() {
    final out = Float64List((values.length + bin - 1) ~/ bin);
    for (var i = 0; i < values.length; i++) {
      out[i ~/ bin] += values[i];
    }
    return _Profile(out);
  }

  Float64List _scaled(double s) {
    final out = Float64List((values.length * s).ceil() + 2);
    for (var i = 0; i < values.length; i++) {
      final v = values[i];
      if (v == 0) continue;
      final at = (i + 0.5) * s;
      final k = (at - 0.5).floor();
      final f = at - 0.5 - k;
      if (k >= 0) out[k] += v * (1 - f);
      out[k + 1] += v * f;
    }
    return out;
  }

  /// The move, in bins, that best lays this profile scaled by [s] on [target].
  /// It goes at most [reach] of the target's length either way.
  ({double shift, double score}) best(_Profile target, double s,
      {required double reach}) {
    final most = (target.values.length * reach).round();
    // a smaller plot can sit anywhere on the sheet
    final slack = target.values.length - values.length * s;
    return _search(
        target, s, (slack / 2 - most).round(), (slack / 2 + most).round());
  }

  /// [best], within [reach] bins of [about].
  ({double shift, double score}) near(
          _Profile target, double s, double about, int reach) =>
      _search(target, s, about.round() - reach, about.round() + reach);

  ({double shift, double score}) _search(
      _Profile target, double s, int from, int to) {
    final mine = _scaled(s), other = target.values;
    var a = 0.0, b = 0.0;
    for (final v in mine) {
      a += v * v;
    }
    for (final v in other) {
      b += v * v;
    }
    if (a == 0 || b == 0) return (shift: 0, score: 0);
    final norm = 1 / math.sqrt(a * b);
    var best = 0.0, at = 0;
    for (var t = from; t <= to; t++) {
      var sum = 0.0;
      final lo = math.max(0, -t), hi = math.min(mine.length, other.length - t);
      for (var i = lo; i < hi; i++) {
        sum += mine[i] * other[i + t];
      }
      if (sum > best) {
        best = sum;
        at = t;
      }
    }
    return (shift: at.toDouble(), score: best * norm);
  }
}

/// The profiles of a sheet turned about its corner.
class _TurnedInk {
  _TurnedInk._(this.rotation, this.originX, this.originY, this.x, this.y);

  factory _TurnedInk(_Field f, double rotation) {
    if (rotation == 0) {
      return _TurnedInk._(0, 0, 0, _Profile.columns(f), _Profile.rows(f));
    }
    final c = math.cos(rotation), s = math.sin(rotation);
    final w = f.width.toDouble(), h = f.height.toDouble();
    final xs = [0.0, c * w, -s * h, c * w - s * h];
    final ys = [0.0, s * w, c * h, s * w + c * h];
    final left = xs.reduce(math.min), right = xs.reduce(math.max);
    final top = ys.reduce(math.min), bottom = ys.reduce(math.max);
    final columns = Float64List((right - left).ceil() + 2);
    final rows = Float64List((bottom - top).ceil() + 2);
    for (var y = 0, p = 0; y < f.height; y++) {
      for (var x = 0; x < f.width; x++, p++) {
        final v = f.values[p];
        if (v == 0) continue;
        columns[(c * (x + 0.5) - s * (y + 0.5) - left).floor()] += v;
        rows[(s * (x + 0.5) + c * (y + 0.5) - top).floor()] += v;
      }
    }
    return _TurnedInk._(rotation, left, top, _Profile(columns).._sharpen(),
        _Profile(rows).._sharpen());
  }

  final double rotation;

  /// Where the turned sheet's profiles start, in pixels.
  final double originX;
  final double originY;
  final _Profile x;
  final _Profile y;

  /// The alignment that scales the turned profiles by [s] and moves them by
  /// ([mx], [my]) pixels.
  PdfPageAlignment alignment(double s, double mx, double my, double ratio) =>
      PdfPageAlignment(
          scale: s,
          rotation: rotation,
          dx: (mx - originX * s) / ratio,
          dy: (my - originY * s) / ratio);

  /// The profile move that [t] amounts to, in pixels.
  Offset shiftOf(PdfPageAlignment t, double ratio) => Offset(
      t.dx * ratio + originX * t.scale, t.dy * ratio + originY * t.scale);
}
