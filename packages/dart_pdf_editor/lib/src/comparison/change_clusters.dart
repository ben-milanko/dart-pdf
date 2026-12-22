import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'page_comparison.dart';

/// One place on a page where the drawing changed.
class PdfChangeCluster {
  PdfChangeCluster._(this.id);

  final int id;

  /// Pixels of each kind.
  int inserted = 0;
  int deleted = 0;
  int replaced = 0;

  int _left = 1 << 30, _top = 1 << 30, _right = -1, _bottom = -1;

  /// The box around the changed pixels, in pixels of the shared canvas.
  Rect get bounds => Rect.fromLTRB(
      _left.toDouble(), _top.toDouble(), _right + 1.0, _bottom + 1.0);

  int get total => inserted + deleted + replaced;
}

/// Groups the changed pixels of a comparison into the places a reader would
/// point at: work close together is one change, however many lines it has.
class PdfChangeClusters {
  PdfChangeClusters._(
      this._cell, this._across, this._down, this._owner, this.clusters);

  /// [cell] is how close two changes have to be, roughly, to be one, in
  /// pixels. When that leaves more than [most] places - a sheet redrawn
  /// throughout - changes further apart are joined until it does not.
  factory PdfChangeClusters.of(PdfPixelDiff diff,
      {required int cell, int most = 60}) {
    final width = diff.width, height = diff.height;
    final mask = diff.changes;
    var across = (width + cell - 1) ~/ cell, down = (height + cell - 1) ~/ cell;
    // per cell: pixels of each kind, then the box around them
    var cells = List<_Cell?>.filled(across * down, null);
    for (var y = 0, p = 0; y < height; y++) {
      final row = (y ~/ cell) * across;
      for (var x = 0; x < width; x++, p++) {
        final kind = mask[p];
        if (kind == 0) continue;
        (cells[row + x ~/ cell] ??= _Cell()).add(x, y, kind);
      }
    }
    while (true) {
      final result = _join(cells, across, down, cell);
      if (result.clusters.length <= most || across * down <= 16) return result;
      // twice the reach, from the same counts
      final w = (across + 1) ~/ 2, h = (down + 1) ~/ 2;
      final merged = List<_Cell?>.filled(w * h, null);
      for (var y = 0; y < down; y++) {
        for (var x = 0; x < across; x++) {
          final from = cells[y * across + x];
          if (from == null) continue;
          (merged[(y ~/ 2) * w + x ~/ 2] ??= _Cell()).merge(from);
        }
      }
      cells = merged;
      across = w;
      down = h;
      cell *= 2;
    }
  }

  /// Fewer changed pixels than this in one place are specks, not work.
  static const int _speck = 6;

  static PdfChangeClusters _join(
      List<_Cell?> cells, int across, int down, int cell) {
    final owner = Int32List(cells.length)..fillRange(0, cells.length, -1);
    final clusters = <PdfChangeCluster>[];
    final queue = <int>[];
    for (var start = 0; start < cells.length; start++) {
      if (cells[start] == null || owner[start] >= 0) continue;
      final cluster = PdfChangeCluster._(clusters.length);
      queue.add(start);
      owner[start] = cluster.id;
      final members = <int>[];
      while (queue.isNotEmpty) {
        final at = queue.removeLast();
        members.add(at);
        final c = cells[at]!;
        cluster
          ..inserted += c.inserted
          ..deleted += c.deleted
          ..replaced += c.replaced
          .._left = math.min(cluster._left, c.left)
          .._top = math.min(cluster._top, c.top)
          .._right = math.max(cluster._right, c.right)
          .._bottom = math.max(cluster._bottom, c.bottom);
        final x = at % across, y = at ~/ across;
        // reaches over one empty cell, so a dashed line is one change
        for (var j = math.max(0, y - 2); j <= math.min(down - 1, y + 2); j++) {
          for (var i = math.max(0, x - 2);
              i <= math.min(across - 1, x + 2);
              i++) {
            final next = j * across + i;
            if (cells[next] == null || owner[next] >= 0) continue;
            owner[next] = cluster.id;
            queue.add(next);
          }
        }
      }
      if (cluster.total < _speck) {
        for (final m in members) {
          owner[m] = -1;
          cells[m] = null;
        }
      } else {
        clusters.add(cluster);
      }
    }
    return PdfChangeClusters._(cell, across, down, owner, clusters);
  }

  final int _cell;
  final int _across;
  final int _down;
  final Int32List _owner;
  final List<PdfChangeCluster> clusters;

  /// The changes with any work inside [rect] (canvas pixels). Goes by the
  /// work itself, not its bounding box: a moved corridor wall does not claim
  /// every label it passes.
  Set<int> touching(Rect rect) {
    final found = <int>{};
    final left = math.max(0, rect.left ~/ _cell);
    final right = math.min(_across - 1, rect.right ~/ _cell);
    final top = math.max(0, rect.top ~/ _cell);
    final bottom = math.min(_down - 1, rect.bottom ~/ _cell);
    for (var y = top; y <= bottom; y++) {
      for (var x = left; x <= right; x++) {
        final id = _owner[y * _across + x];
        if (id >= 0) found.add(id);
      }
    }
    return found;
  }
}

class _Cell {
  int inserted = 0, deleted = 0, replaced = 0;
  int left = 1 << 30, top = 1 << 30, right = -1, bottom = -1;

  void add(int x, int y, int kind) {
    if (kind == 1) {
      inserted++;
    } else if (kind == 2) {
      deleted++;
    } else {
      replaced++;
    }
    if (x < left) left = x;
    if (y < top) top = y;
    if (x > right) right = x;
    if (y > bottom) bottom = y;
  }

  void merge(_Cell other) {
    inserted += other.inserted;
    deleted += other.deleted;
    replaced += other.replaced;
    left = math.min(left, other.left);
    top = math.min(top, other.top);
    right = math.max(right, other.right);
    bottom = math.max(bottom, other.bottom);
  }
}
