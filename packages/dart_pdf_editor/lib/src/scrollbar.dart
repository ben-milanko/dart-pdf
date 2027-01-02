import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import 'design/viewer_tokens.dart';
import 'theme.dart';

/// The viewer-style scrollbar: a light thumb with a dark outline over a
/// faint track scrim - always visible while the content overflows,
/// widening on hover, draggable from the first pixel, and jumping (then
/// dragging) on a track grab. [PdfViewer] paints it outside the zoom
/// transform so it keeps its place and size at any zoom, and the
/// sidebars mount the same bar over their lists so every scrollbar in
/// the chrome looks and behaves alike. Colors follow
/// [PdfViewerThemeData.scrollbar].
///
/// Two modes:
///
/// - Plain (the sidebars): pass [scroll] alone - the bar mirrors and
///   drives the controller directly.
/// - Transformed (the viewer): pass [transform] and [onScrollBy]; the
///   thumb tracks the combined scroll-plus-pan position and motion is
///   delegated so the host can spill it into the zoom window at the
///   scroll extents.
class PdfScrollbar extends StatefulWidget {
  const PdfScrollbar({
    super.key,
    this.axis = Axis.vertical,
    this.scroll,
    this.transform,
    this.minOverflow = 0,
    this.measure,
    this.geometryChanges,
    this.viewExtent,
    this.onScrollBy,
    this.thumbKey,
    this.markers = const [],
  })  : assert(
            scroll != null || viewExtent != null,
            'a scroll-driven bar needs a controller; a transform-only bar '
            'needs the cross-axis view extent'),
        assert(scroll != null || transform != null,
            'a transform-only bar measures overflow from the transform'),
        assert(onScrollBy != null || scroll != null);

  /// How much room bars reserve: the viewer's horizontal bar is inset
  /// by this on the right so the two never overlap in the corner.
  static const hitExtent = 14.0;

  final Axis axis;

  /// Vertical only: the list's controller (vertical position is scroll
  /// plus zoom-window pan).
  final ScrollController? scroll;

  /// The viewer's zoom transform, or null for a plain scrollable.
  final TransformationController? transform;

  /// Hide while the scrollable range is at most this (the viewer's list
  /// pads its bottom by the page spacing, so a fully visible document
  /// still has that much nominal slack - no bar for just a margin).
  final double minOverflow;

  /// Exact list-space (offset, content length, visible length) when the
  /// transformed child occupies only part of the scrollable's viewport.
  final (double, double, double)? Function()? measure;

  /// Additional notifications when the measured content changes.
  final Listenable? geometryChanges;

  /// Horizontal only: the viewer's full width - the laid-out content
  /// width in list space (the bar's own track is inset for the corner,
  /// so it can't measure this itself).
  final double? viewExtent;

  /// Moves the view by a delta in list-space pixels; null drives
  /// [scroll] directly, clamped to its extents.
  final void Function(double delta)? onScrollBy;

  /// A key for the thumb itself, for tests.
  final Key? thumbKey;

  /// Named locations painted as ticks on the track. The stock viewer uses
  /// these for PDF outline entries (bookmarks/chapters). Hovering a tick
  /// reveals its title and activating it follows the outline destination.
  final List<PdfScrollbarMarker> markers;

  @override
  State<PdfScrollbar> createState() => _PdfScrollbarState();
}

class _PdfScrollbarState extends State<PdfScrollbar> {
  static const _minThumb = 36.0;

  static const _defaultThumb = Color(0xD9E8EAED);
  static const _defaultThumbActive = Color(0xFFF5F6F8);
  static const _defaultOutline = Color(0x59000000);
  static const _defaultTrack = Color(0x14000000);
  static const _defaultTrackActive = Color(0x2E000000);

  bool _hovered = false;
  bool _dragging = false;
  late Listenable _mergedAnimation;

  @override
  void initState() {
    super.initState();
    _mergedAnimation = _buildMergedAnimation();
  }

  @override
  void didUpdateWidget(covariant PdfScrollbar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.geometryChanges, widget.geometryChanges) ||
        !identical(oldWidget.scroll, widget.scroll) ||
        !identical(oldWidget.transform, widget.transform)) {
      _mergedAnimation = _buildMergedAnimation();
    }
  }

  Listenable _buildMergedAnimation() => Listenable.merge([
        if (widget.geometryChanges != null) widget.geometryChanges!,
        if (widget.scroll != null) widget.scroll!,
        if (widget.transform != null) widget.transform!,
      ]);

  bool get _vertical => widget.axis == Axis.vertical;

  /// Whether this bar tracks a real [ScrollController] (the layout's main
  /// axis) rather than measuring overflow purely from the zoom transform
  /// (the cross axis, which overflows only while zoomed in). Independent of
  /// orientation: a horizontal continuous layout has a scroll-driven
  /// *horizontal* main bar and a transform-only *vertical* cross bar.
  bool get _scrollDriven => widget.scroll != null;

  /// This bar's translation index into the zoom transform, by orientation.
  int get _translateIndex => _vertical ? 13 : 12;

  double get _scale => widget.transform?.value.getMaxScaleOnAxis() ?? 1;

  /// (laid-out extent, visible extent) along the axis, in list-space
  /// pixels, or null while there are no metrics yet.
  (double, double, double)? _extents() {
    if (widget.measure case final measure?) return measure();
    if (_scrollDriven) {
      final scroll = widget.scroll!;
      // exactly one: a host swapping its list's slot in the tree leaves
      // both the old and new positions attached for one frame
      if (scroll.positions.length != 1) return null;
      final position = scroll.position;
      if (!position.hasContentDimensions) return null;
      final total = position.maxScrollExtent + position.viewportDimension;
      return (_offset(), total, position.viewportDimension / _scale);
    }
    // the cross axis always lays out at the viewer's cross extent;
    // overflow exists only inside the zoom window
    final total = widget.viewExtent!;
    return (_offset(), total, total / _scale);
  }

  /// The visible window's leading edge in list space: the viewport
  /// unprojects through the transform as (p - t) / s, riding on the scroll
  /// offset along the scroll-driven (main) axis (see _visibleFractionOf).
  double _offset() {
    final m = widget.transform?.value;
    if (!_scrollDriven) {
      return m == null ? 0 : -m.storage[_translateIndex] / _scale;
    }
    final base = widget.scroll!.position.pixels;
    return m == null ? base : -m.storage[_translateIndex] / _scale + base;
  }

  void _scrollBy(double delta) {
    final onScrollBy = widget.onScrollBy;
    if (onScrollBy != null) return onScrollBy(delta);
    final position = widget.scroll!.position;
    position.jumpTo((position.pixels + delta)
        .clamp(position.minScrollExtent, position.maxScrollExtent));
  }

  /// (thumb position, thumb extent) in track pixels, or null when the
  /// whole document is visible along this axis and the bar should hide.
  (double, double)? _thumb(double trackExtent) {
    if (trackExtent <= 0) return null;
    final extents = _extents();
    if (extents == null) return null;
    final (offset, total, visible) = extents;
    if (total <= visible + widget.minOverflow + 0.5) return null;
    final thumbExtent = (trackExtent * visible / total)
        .clamp(math.min(_minThumb, trackExtent), trackExtent)
        .toDouble();
    final fraction = (offset / (total - visible)).clamp(0.0, 1.0);
    return (fraction * (trackExtent - thumbExtent), thumbExtent);
  }

  /// One thumb-track pixel in list-space pixels.
  double _listPixelsPerTrackPixel(double trackExtent, double thumbExtent) {
    final extents = _extents();
    if (extents == null) return 0;
    final (_, total, visible) = extents;
    final track = trackExtent - thumbExtent;
    return track <= 0 ? 0 : (total - visible) / track;
  }

  /// Centers the visible window on track position [tapAt].
  void _jumpTo(double tapAt, double trackExtent) {
    final thumb = _thumb(trackExtent);
    if (thumb == null) return;
    final (thumbPos, thumbExtent) = thumb;
    final perPixel = _listPixelsPerTrackPixel(trackExtent, thumbExtent);
    _scrollBy((tapAt - thumbExtent / 2 - thumbPos) * perPixel);
  }

  @override
  Widget build(BuildContext context) {
    final theme = PdfViewerTheme.of(context).scrollbar;
    return LayoutBuilder(
      builder: (context, constraints) => AnimatedBuilder(
        animation: _mergedAnimation,
        builder: (context, _) {
          final trackExtent =
              _vertical ? constraints.maxHeight : constraints.maxWidth;
          final thumb = _thumb(trackExtent);
          if (thumb == null) return const SizedBox.shrink();
          final (thumbPos, thumbExtent) = thumb;
          final active = _hovered || _dragging;
          PdfScrollbarMarker? markerAt(double at) {
            for (final marker in widget.markers.reversed) {
              final center = marker.position.clamp(0.0, 1.0) * trackExtent;
              if ((at - center).abs() <= 5) return marker;
            }
            return null;
          }

          void dragStart(DragStartDetails details) {
            final at =
                _vertical ? details.localPosition.dy : details.localPosition.dx;
            // grabbing the track brings the thumb under the pointer first;
            // then the drag is relative, like grabbing the thumb
            if (at < thumbPos || at > thumbPos + thumbExtent) {
              _jumpTo(at, trackExtent);
            }
            setState(() => _dragging = true);
          }

          void dragUpdate(DragUpdateDetails details) {
            final thumb = _thumb(trackExtent);
            if (thumb == null) return;
            final perPixel = _listPixelsPerTrackPixel(trackExtent, thumb.$2);
            _scrollBy(
                (_vertical ? details.delta.dy : details.delta.dx) * perPixel);
          }

          void dragStop() => setState(() => _dragging = false);

          return MouseRegion(
            onEnter: (_) => setState(() => _hovered = true),
            onExit: (_) => setState(() => _hovered = false),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              // deltas from the press point: the thumb tracks the pointer
              // from the very first pixel
              dragStartBehavior: DragStartBehavior.down,
              onTapUp: (details) {
                final at = _vertical
                    ? details.localPosition.dy
                    : details.localPosition.dx;
                final marker = markerAt(at);
                if (marker != null) {
                  marker.onTap?.call();
                  return;
                }
                // a tap on the thumb itself is not a jump
                if (at < thumbPos || at > thumbPos + thumbExtent) {
                  _jumpTo(at, trackExtent);
                }
              },
              onVerticalDragStart: _vertical ? dragStart : null,
              onVerticalDragUpdate: _vertical ? dragUpdate : null,
              onVerticalDragEnd: _vertical ? (_) => dragStop() : null,
              onVerticalDragCancel: _vertical ? dragStop : null,
              onHorizontalDragStart: _vertical ? null : dragStart,
              onHorizontalDragUpdate: _vertical ? null : dragUpdate,
              onHorizontalDragEnd: _vertical ? null : (_) => dragStop(),
              onHorizontalDragCancel: _vertical ? null : dragStop,
              child: SizedBox(
                width: _vertical ? PdfScrollbar.hitExtent : trackExtent,
                height: _vertical ? trackExtent : PdfScrollbar.hitExtent,
                child: Stack(children: [
                  // a faint track scrim so the bar reads as a control over
                  // white pages too
                  Positioned.fill(
                    child: ColoredBox(
                        color: active
                            ? theme?.trackActiveColor ?? _defaultTrackActive
                            : theme?.trackColor ?? _defaultTrack),
                  ),
                  for (var i = 0; i < widget.markers.length; i++)
                    Positioned(
                      top: _vertical
                          ? (trackExtent - 10) *
                              widget.markers[i].position.clamp(0.0, 1.0)
                          : null,
                      left: _vertical
                          ? 1
                          : (trackExtent - 10) *
                              widget.markers[i].position.clamp(0.0, 1.0),
                      right: _vertical ? 1 : null,
                      bottom: _vertical ? null : 1,
                      width: _vertical ? null : 10,
                      height: _vertical ? 10 : null,
                      child: Tooltip(
                        message: widget.markers[i].label,
                        preferBelow: false,
                        child: Semantics(
                          button: widget.markers[i].onTap != null,
                          label: widget.markers[i].label,
                          onTap: widget.markers[i].onTap,
                          child: SizedBox(
                            key: ValueKey('pdf-scrollbar-marker-$i'),
                            child: Center(
                              child: SizedBox(
                                width: _vertical ? double.infinity : 3,
                                height: _vertical ? 3 : double.infinity,
                                child: ColoredBox(
                                  color: PdfViewerTheme.of(context)
                                      .scrollbarMarker(Theme.of(context)
                                          .colorScheme
                                          .primary),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    top: _vertical ? thumbPos : null,
                    left: _vertical ? null : thumbPos,
                    right: _vertical ? 2 : null,
                    bottom: _vertical ? null : 2,
                    width: _vertical ? (active ? 10 : 8) : thumbExtent,
                    height: _vertical ? thumbExtent : (active ? 10 : 8),
                    child: Container(
                      key: widget.thumbKey,
                      decoration: BoxDecoration(
                        // light fill + dark outline: visible on the dark
                        // canvas and on white pages alike
                        color: active
                            ? theme?.thumbActiveColor ?? _defaultThumbActive
                            : theme?.thumbColor ?? _defaultThumb,
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(
                            color: theme?.outlineColor ?? _defaultOutline),
                      ),
                    ),
                  ),
                ]),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// A labelled location on a [PdfScrollbar] track.
class PdfScrollbarMarker {
  const PdfScrollbarMarker({
    required this.position,
    required this.label,
    this.onTap,
  });

  /// Location along the document, normalized from 0 to 1.
  final double position;

  /// Tooltip and accessibility label (normally an outline title).
  final String label;

  /// Invoked when the tick is activated.
  final VoidCallback? onTap;
}
