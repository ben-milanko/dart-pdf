part of 'comparison_view.dart';

/// One page's difference picture in overlay mode; nothing until it is ready.
class _PdfDiffOverlay extends StatefulWidget {
  const _PdfDiffOverlay({
    super.key,
    required this.view,
    required this.page,
    required this.pair,
    required this.revision,
    required this.layers,
  });

  final _PdfComparisonViewState view;
  final int page;
  final int pair;

  /// Changes when the page is lined up differently, and asks for a new
  /// picture.
  final int revision;
  final PdfDiffLayers layers;

  @override
  State<_PdfDiffOverlay> createState() => _PdfDiffOverlayState();
}

class _PdfDiffOverlayState extends State<_PdfDiffOverlay> {
  _OverlayImage? _shown;

  @override
  void initState() {
    super.initState();
    _shown = widget.view._requestOverlay(this);
  }

  @override
  void didUpdateWidget(_PdfDiffOverlay old) {
    super.didUpdateWidget(old);
    if (old.revision != widget.revision) {
      _shown?.image.dispose();
      _shown = widget.view._requestOverlay(this);
    }
  }

  void show(_OverlayImage picture) {
    if (!mounted) {
      picture.image.dispose();
      return;
    }
    setState(() {
      _shown?.image.dispose();
      _shown = picture;
    });
  }

  @override
  void dispose() {
    widget.view._overlaysWaiting.remove(this);
    _shown?.image.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    if (shown == null) return const SizedBox.expand();
    // The picture can reach past this page, where the other sheet was larger.
    return ClipRect(
      child: LayoutBuilder(builder: (context, constraints) {
        final scale = constraints.maxWidth / shown.paper.width;
        return OverflowBox(
          alignment: Alignment.topLeft,
          minWidth: 0,
          minHeight: 0,
          maxWidth: double.infinity,
          maxHeight: double.infinity,
          child: SizedBox(
            width: shown.image.width / shown.ratio * scale,
            height: shown.image.height / shown.ratio * scale,
            child: ColorFiltered(
              colorFilter: widget.layers.colorFilter,
              child: RawImage(
                image: shown.image,
                fit: BoxFit.fill,
                filterQuality: FilterQuality.low,
              ),
            ),
          ),
        );
      }),
    );
  }
}

/// A finished difference picture: [ratio] pixels per point, for a page of
/// [paper] points.
class _OverlayImage {
  const _OverlayImage(this.image, this.ratio, this.paper);

  final ui.Image image;
  final double ratio;
  final Size paper;

  _OverlayImage clone() => _OverlayImage(image.clone(), ratio, paper);
}

/// Frames the changes of one page, the current one boldly.
class _ChangeOutlines extends StatelessWidget {
  const _ChangeOutlines({
    required this.comparison,
    required this.viewer,
    required this.page,
    required this.onAfter,
    required this.geometry,
    required this.quiet,
  });

  final PdfComparisonController comparison;
  final PdfViewerController viewer;
  final int page;

  /// Whether [page] is a page of the after document.
  final bool onAfter;
  final PdfPageGeometry geometry;

  /// Leaves the frames of other changes faint, where the changes themselves
  /// are coloured.
  final bool quiet;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: comparison,
        builder: (context, _) {
          final frames = <_ChangeFrame>[];
          final changes = comparison.changes;
          for (final i in comparison.shownChanges) {
            final c = changes[i];
            if ((onAfter ? c.afterPage : c.beforePage) != page) continue;
            final bounds = onAfter ? c.afterBounds : c.beforeBounds;
            if (bounds == null) continue;
            final current = i == comparison.currentChange;
            // the empty spot on the other sheet is worth pointing at only
            // for the change being looked at
            final missing = c.kind ==
                (onAfter
                    ? PdfDiffChangeKind.deleted
                    : PdfDiffChangeKind.inserted);
            if (missing && !current && !quiet) continue;
            frames.add(_ChangeFrame(
              geometry.toViewRect(bounds),
              _changeStyle(context, c.kind).color,
              c.kind,
              current,
            ));
          }
          if (frames.isEmpty) return const SizedBox.shrink();
          return CustomPaint(
            key: ValueKey('pdf-compare-outlines-$page'),
            painter: _ChangeFramePainter(frames, viewer, geometry, quiet),
          );
        },
      );
}

/// The size of one screen pixel on an overlay of [viewer], so that what is
/// drawn there keeps its weight however far the page is magnified.
double _screenPixel(PdfViewerController viewer, PdfPageGeometry geometry) {
  final crop = geometry.cropBox;
  const span = 100.0;
  final laidOut = geometry
      .toViewRect(
          PdfRect(crop.left, crop.bottom, crop.left + span, crop.bottom + span))
      .width;
  final shown = span * viewer.zoom;
  return shown > 0 && laidOut > 0 ? laidOut / shown : 1;
}

class _ChangeFrame {
  const _ChangeFrame(this.rect, this.color, this.kind, this.current);

  final Rect rect;
  final Color color;
  final PdfDiffChangeKind kind;
  final bool current;

  @override
  bool operator ==(Object other) =>
      other is _ChangeFrame &&
      other.rect == rect &&
      other.color == color &&
      other.kind == kind &&
      other.current == current;

  @override
  int get hashCode => Object.hash(rect, color, kind, current);
}

class _ChangeFramePainter extends CustomPainter {
  _ChangeFramePainter(this.frames, this.viewer, this.geometry, this.quiet)
      : super(repaint: viewer.viewportChanges);

  final List<_ChangeFrame> frames;
  final PdfViewerController viewer;
  final PdfPageGeometry geometry;
  final bool quiet;

  @override
  void paint(Canvas canvas, Size size) {
    final px = _screenPixel(viewer, geometry);
    for (final current in const [false, true]) {
      for (final f in frames) {
        if (f.current != current) continue;
        final box = RRect.fromRectAndRadius(
            f.rect.inflate((current ? 7 : 4) * px), Radius.circular(4 * px));
        if (current) {
          canvas.drawRRect(
              box,
              Paint()
                ..color = const Color(0xE6FFFFFF)
                ..style = PaintingStyle.stroke
                ..strokeWidth = 6 * px);
        } else if (!quiet) {
          canvas.drawRRect(
              box, Paint()..color = f.color.withValues(alpha: 0.1));
        }
        final paint = Paint()
          ..color =
              current || !quiet ? f.color : f.color.withValues(alpha: 0.45)
          ..style = PaintingStyle.stroke
          ..strokeWidth = (current ? 3 : 1.5) * px;
        if (f.kind == PdfDiffChangeKind.deleted) {
          _dashed(canvas, box, paint, px);
        } else {
          canvas.drawRRect(box, paint);
        }
      }
    }
  }

  /// Removed work has a dashed frame, so the frames differ without colour.
  void _dashed(Canvas canvas, RRect box, Paint paint, double px) {
    for (final metric in (Path()..addRRect(box)).computeMetrics()) {
      final on = math.max(8 * px, metric.length / 400);
      for (var at = 0.0; at < metric.length; at += on * 1.7) {
        canvas.drawPath(metric.extractPath(at, at + on), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_ChangeFramePainter old) =>
      old.quiet != quiet ||
      old.viewer != viewer ||
      !listEquals(old.frames, frames);
}

/// The before sheet drawn in the removed colour over the after page, moving
/// at once with the alignment being set.
class _AlignPreviewPainter extends CustomPainter {
  _AlignPreviewPainter(
      this.image, this.ratio, this.paper, this.alignment, this.color);

  final ui.Image image;
  final double ratio;

  /// The after page, in points.
  final Size paper;
  final PdfPageAlignment alignment;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / paper.width;
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..scale(scale)
      ..transform(alignment.toMatrix())
      ..scale(1 / ratio);
    canvas.drawImage(
        image,
        Offset.zero,
        Paint()
          ..filterQuality = FilterQuality.medium
          // ink becomes colour, paper becomes nothing
          ..colorFilter = ColorFilter.matrix([
            0, 0, 0, 0, color.r * 255, //
            0, 0, 0, 0, color.g * 255, //
            0, 0, 0, 0, color.b * 255, //
            -0.27, -0.45, -0.13, 0, 255 * 0.85, //
          ]));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_AlignPreviewPainter old) =>
      old.image != image ||
      old.alignment != alignment ||
      old.color != color ||
      old.paper != paper;
}

/// Takes the points a reader picks to line two sheets up, and marks them.
class _PickLayer extends StatelessWidget {
  const _PickLayer({
    super.key,
    required this.viewer,
    required this.geometry,
    required this.points,
    required this.color,
    required this.onPick,
  });

  final PdfViewerController viewer;
  final PdfPageGeometry geometry;

  /// The points picked on this page so far, page space.
  final List<(double, double)> points;
  final Color color;

  /// Null while it is the other sheet's turn.
  final ValueChanged<(double, double)>? onPick;

  @override
  Widget build(BuildContext context) {
    final onPick = this.onPick;
    final marks = CustomPaint(
      painter: _PickPainter(
          [for (final p in points) geometry.toViewOffset(p.$1, p.$2)],
          viewer,
          geometry,
          color),
      child: const SizedBox.expand(),
    );
    if (onPick == null) return IgnorePointer(child: marks);
    return MouseRegion(
      cursor: SystemMouseCursors.precise,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // a tap made by an assistive tool carries no position to pick
        excludeFromSemantics: true,
        onTapUp: (d) => onPick(geometry.toPagePoint(d.localPosition)),
        child: marks,
      ),
    );
  }
}

class _PickPainter extends CustomPainter {
  _PickPainter(this.points, this.viewer, this.geometry, this.color)
      : super(repaint: viewer.viewportChanges);

  final List<Offset> points;
  final PdfViewerController viewer;
  final PdfPageGeometry geometry;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final px = _screenPixel(viewer, geometry);
    for (final p in points) {
      for (final (c, w) in [(const Color(0xFFFFFFFF), 5.0), (color, 2.0)]) {
        final paint = Paint()
          ..color = c
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * px;
        canvas
          ..drawCircle(p, 9 * px, paint)
          ..drawLine(p - Offset(16 * px, 0), p + Offset(16 * px, 0), paint)
          ..drawLine(p - Offset(0, 16 * px), p + Offset(0, 16 * px), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_PickPainter old) =>
      !listEquals(old.points, points) || old.color != color;
}
