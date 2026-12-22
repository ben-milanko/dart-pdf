import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:pdf_document/pdf_document.dart' show PdfRect;
import 'package:pdf_graphics/pdf_graphics.dart';

/// The painted dashes of a stroke made of straight lines (§8.4.3.6).
class PdfDashedLines {
  PdfDashedLines._(this.pairs, this.joined);

  /// Dashes that are a single straight piece, as `x0 y0 x1 y1` quads.
  final Float32List pairs;

  /// Dashes that bend round a corner, or null when there are none.
  final ui.Path? joined;

  /// Every dash as one path.
  ui.Path toPath() {
    final path = ui.Path();
    for (var i = 0; i < pairs.length; i += 4) {
      path
        ..moveTo(pairs[i], pairs[i + 1])
        ..lineTo(pairs[i + 2], pairs[i + 3]);
    }
    if (joined != null) path.addPath(joined!, ui.Offset.zero);
    return path;
  }
}

/// Shortest dash painted, in page units: a zero-length "on" dash still has to
/// leave a sliver for its caps to show a dot.
const _sliver = 1e-3;

/// Past this many visible dashes the stroke is left to the caller.
const _maxDashes = 1 << 20;

/// Cuts [path] into dashes arithmetically, or returns null when it has curves
/// (which need the engine's path metrics) or no usable pattern.
///
/// CAD sheets rule thousands of centre lines, hidden lines and boundaries
/// with a dash pattern. The engine offers path metrics to cut them, but that
/// is several native calls and a native path *per dash*, on every replay; a
/// straight line needs only addition.
///
/// [visible] skips dashes that lie wholly outside it. Callers must already
/// have grown it by how far the stroke reaches from its path.
PdfDashedLines? dashStraightLines(
    PdfPath path, List<double> pattern, double phase,
    {PdfRect? visible}) {
  var dashes = [
    for (final d in pattern)
      if (d >= 0) d,
  ];
  // Odd-length patterns repeat doubled, per spec.
  if (dashes.length.isOdd) dashes = [...dashes, ...dashes];
  var cycle = 0.0;
  for (final d in dashes) {
    cycle += d;
  }
  if (dashes.isEmpty || cycle <= 1e-9 || !cycle.isFinite) return null;
  return _Dasher(dashes, cycle, phase.abs() % cycle, visible).run(path);
}

class _Dasher {
  _Dasher(this.dashes, this.cycle, double phase, this.visible)
      : _startIndex = _indexAt(dashes, phase),
        _startRemaining = 0 {
    var before = 0.0;
    for (var i = 0; i < _startIndex; i++) {
      before += dashes[i];
    }
    _startRemaining = dashes[_startIndex] - (phase - before);
  }

  final List<double> dashes;
  final double cycle;
  final PdfRect? visible;
  final int _startIndex;
  double _startRemaining;

  Float32List _pairs = Float32List(256);
  int _length = 0;
  ui.Path? _joined;
  double _budget = _maxDashes.toDouble();

  // The dash being cut.
  int _index = 0;
  double _remaining = 0;

  // The open "on" dash: where it began, and whether a corner has already put
  // it into [_joined].
  double _fromX = 0, _fromY = 0;
  bool _bent = false;

  static int _indexAt(List<double> dashes, double at) {
    for (var i = 0; i < dashes.length; i++) {
      // `at <= 0` stops on a zero-length dash too: it is a dot to paint.
      if (at <= 0 || at < dashes[i]) return i;
      at -= dashes[i];
    }
    return 0;
  }

  PdfDashedLines? run(PdfPath path) {
    var startX = 0.0, startY = 0.0, x = 0.0, y = 0.0;
    var open = false;
    final cursor = path.cursor();
    while (cursor.moveNext()) {
      final double nextX, nextY;
      switch (cursor.verb) {
        case PdfPathVerb.moveTo:
          if (open) _finish(x, y);
          open = false;
          startX = x = cursor.x1;
          startY = y = cursor.y1;
          continue;
        case PdfPathVerb.cubicTo:
          return null;
        case PdfPathVerb.lineTo:
          nextX = cursor.x1;
          nextY = cursor.y1;
        case PdfPathVerb.close:
          nextX = startX;
          nextY = startY;
      }
      final dx = nextX - x, dy = nextY - y;
      final length = math.sqrt(dx * dx + dy * dy);
      if (!length.isFinite) return null;
      if (length > 0) {
        if (!open) {
          open = true;
          _index = _startIndex;
          _remaining = _startRemaining;
          _begin(x, y);
        } else if (_index.isEven) {
          _bend(x, y);
        }
        _line(x, y, dx / length, dy / length, length);
        if (_budget < 0) return null;
      }
      x = nextX;
      y = nextY;
      if (cursor.verb == PdfPathVerb.close) {
        if (open) _finish(x, y);
        open = false;
      }
    }
    if (open) _finish(x, y);
    return PdfDashedLines._(
        Float32List.sublistView(_pairs, 0, _length), _joined);
  }

  /// Cuts one straight piece starting at (x, y) along the unit vector (ux, uy).
  void _line(double x, double y, double ux, double uy, double length) {
    // The stretch of the line worth cutting; dashes that end before it or
    // begin after it are only counted.
    var near = 0.0, far = length;
    final box = visible;
    if (box != null) {
      (near, far) = _overlap(x, ux, box.left, box.right, near, far);
      (near, far) = _overlap(y, uy, box.bottom, box.top, near, far);
    }
    if (far > near) _budget -= (far - near) / cycle * dashes.length;
    if (_budget < 0) return;
    var at = 0.0;
    // Whole pattern cycles in front of the visible stretch.
    final hidden = (near > far ? length : near) - cycle;
    if (hidden > cycle) {
      final skip = (hidden / cycle).floorToDouble() * cycle;
      if (_index.isEven) _end(x, y, ux, uy, 0, math.min(_remaining, length));
      at = skip;
      if (_index.isEven) _begin(x + ux * at, y + uy * at);
    }
    while (at + _remaining <= length) {
      final to = at + _remaining;
      if (_index.isEven && (_bent || (to >= near && at <= far))) {
        _end(x, y, ux, uy, at, to);
      }
      at = to;
      _index = _index + 1 == dashes.length ? 0 : _index + 1;
      _remaining = dashes[_index];
      if (_index.isEven) _begin(x + ux * at, y + uy * at);
      if (at > far) {
        // Nothing beyond is seen until the next corner.
        final rest = (length - at) / cycle;
        if (rest > 1) {
          at += rest.floorToDouble() * cycle;
          if (_index.isEven) _begin(x + ux * at, y + uy * at);
        }
      }
    }
    _remaining -= length - at;
  }

  void _begin(double x, double y) {
    _fromX = x;
    _fromY = y;
    _bent = false;
  }

  /// The open dash turns a corner at (x, y).
  void _bend(double x, double y) {
    final joined = _joined ??= ui.Path();
    if (!_bent) joined.moveTo(_fromX, _fromY);
    joined.lineTo(x, y);
    _bent = true;
  }

  void _end(double x, double y, double ux, double uy, double at, double to) {
    if (_bent) {
      _joined!.lineTo(x + ux * to, y + uy * to);
      _bent = false;
      return;
    }
    if (to - at < _sliver) to = at + _sliver;
    _add(_fromX, _fromY, x + ux * to, y + uy * to);
  }

  /// The subpath ends at (x, y), wherever the pattern has got to.
  void _finish(double x, double y) {
    if (_index.isOdd) return;
    if (_bent) {
      _joined!.lineTo(x, y);
      _bent = false;
    } else if (x != _fromX || y != _fromY) {
      _add(_fromX, _fromY, x, y);
    }
  }

  void _add(double x0, double y0, double x1, double y1) {
    final box = visible;
    if (box != null &&
        (math.max(x0, x1) < box.left ||
            math.min(x0, x1) > box.right ||
            math.max(y0, y1) < box.bottom ||
            math.min(y0, y1) > box.top)) {
      return;
    }
    if (_length == _pairs.length) {
      _pairs = Float32List(_length * 2)..setAll(0, _pairs);
    }
    _pairs[_length++] = x0;
    _pairs[_length++] = y0;
    _pairs[_length++] = x1;
    _pairs[_length++] = y1;
  }

  /// Narrows [near]..[far] to where `from + t * step` is within `lo..hi`.
  static (double, double) _overlap(
      double from, double step, double lo, double hi, double near, double far) {
    if (step.abs() < 1e-12) {
      return from < lo || from > hi ? (1, 0) : (near, far);
    }
    final a = (lo - from) / step, b = (hi - from) / step;
    return (math.max(near, math.min(a, b)), math.min(far, math.max(a, b)));
  }
}
