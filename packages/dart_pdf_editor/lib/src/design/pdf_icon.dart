// Adapted for DartPDF from DartCAD (cad_icons.dart and cad_icon_art.dart).
// Copyright 2026 Ben Milanko. Licensed under the Apache License, Version 2.0.
// Modified to render the PDF editor's own vocabulary, themes and states.

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'editor_theme.dart';

part 'pdf_icon_art.dart';

/// Hand-drawn editor icon. Accepts the same identifiers as the command and
/// toolbar APIs. Host-supplied icons outside this set keep their own font.
class PdfIcon extends Icon {
  const PdfIcon(super.icon,
      {super.key,
      super.size,
      super.color,
      super.semanticLabel,
      super.textDirection,
      super.applyTextScaling});

  /// The editor's icon inventory, for checking both sizes and palettes.
  @visibleForTesting
  static Iterable<IconData> get artwork => _art.keys;

  /// Whether this identifier has bespoke vector artwork.
  static bool hasArtwork(IconData icon) => _art.containsKey(icon);

  @override
  Widget build(BuildContext context) {
    final draw = _art[icon];
    if (draw == null) return super.build(context);
    final theme = IconTheme.of(context);
    final scheme = Theme.of(context).colorScheme;
    final secondaryAccent = PdfEditorThemeData.of(context)
            .iconSecondaryAccent ??
        Color(scheme.brightness == Brightness.dark ? 0xFFFFB454 : 0xFFE07A00);
    final extent = size ?? theme.size ?? 24;
    final scaled = (applyTextScaling ?? theme.applyTextScaling ?? false)
        ? MediaQuery.textScalerOf(context).scale(extent)
        : extent;
    final foreground = color ?? theme.color ?? scheme.onSurface;
    final flip = icon!.matchTextDirection &&
        (textDirection ?? Directionality.of(context)) == TextDirection.rtl;
    // On a solid primary button all strokes need the contrasting foreground.
    // Likewise for a swatch, which displays the exact selected colour.
    final mono = foreground == scheme.onPrimary ||
        foreground == scheme.onError ||
        foreground == scheme.error ||
        (color != null &&
            (icon == Icons.palette_outlined ||
                icon == Icons.format_color_text));
    return Semantics(
      label: semanticLabel,
      child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: CustomPaint(
            size: Size.square(scaled),
            painter: _IconPainter(draw, scheme, secondaryAccent, foreground,
                foreground.a * (theme.opacity ?? 1), mono, flip),
          )),
    );
  }
}

typedef _Drawing = void Function(_Pen);

class _IconPainter extends CustomPainter {
  const _IconPainter(this.draw, this.scheme, this.secondaryAccent,
      this.foreground, this.opacity, this.monochrome, this.flip);
  final _Drawing draw;
  final ColorScheme scheme;
  final Color secondaryAccent;
  final Color foreground;
  final double opacity;
  final bool monochrome;
  final bool flip;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    canvas.save();
    canvas.translate(
        (size.width + (flip ? side : -side)) / 2, (size.height - side) / 2);
    canvas.scale((flip ? -side : side) / 32, side / 32);
    draw(_Pen(canvas, scheme, secondaryAccent, foreground, opacity, monochrome,
        small: side < 22));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_IconPainter old) =>
      old.draw != draw ||
      old.scheme != scheme ||
      old.secondaryAccent != secondaryAccent ||
      old.foreground != foreground ||
      old.opacity != opacity ||
      old.monochrome != monochrome ||
      old.flip != flip;
}

/// What an icon's colours stand for.
enum _Ink {
  /// What is there already.
  ink,

  /// The same, further back.
  soft,

  /// What the tool makes.
  blue,

  /// Points picked.
  orange,

  /// What the tool takes away.
  red,

  /// The faces of a solid: its top, left and right.
  top,
  left,
  right,
}

/// Draws icons on a grid of 32 by 32, with y down.
class _Pen {
  _Pen(this.canvas, this.scheme, this.secondaryAccent, this.foreground,
      this.opacity, this.monochrome,
      {required this.small});

  final Canvas canvas;
  final Color foreground;
  final double opacity;
  final bool monochrome;
  final ColorScheme scheme;
  final Color secondaryAccent;

  /// For the design with less in it.
  final bool small;
  bool get big => !small;

  double get _width => small ? 2.5 : 2;

  Color color(_Ink ink) {
    if (monochrome) return foreground.withValues(alpha: opacity);
    // Follow the host's live primary and destructive colours. Picked points
    // use the independent SDK secondary accent (gold by default);
    // faces use three shades of the primary colour for depth.
    final dark = scheme.brightness == Brightness.dark;
    final paintColor = switch (ink) {
      _Ink.ink => foreground,
      _Ink.soft => scheme.outline,
      _Ink.blue => scheme.primary,
      _Ink.orange => secondaryAccent,
      _Ink.red => scheme.error,
      _Ink.top => Color.lerp(scheme.primary, Colors.white, dark ? 0.36 : 0.68)!,
      _Ink.left => Color.lerp(scheme.primary, Colors.white, dark ? 0.08 : 0.4)!,
      _Ink.right =>
        Color.lerp(scheme.primary, Colors.black, dark ? 0.36 : 0.1)!,
    };
    return paintColor.withValues(alpha: opacity);
  }

  Paint _stroke(_Ink ink, double? width) => Paint()
    ..color = color(ink)
    ..style = PaintingStyle.stroke
    ..strokeWidth = width ?? _width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  Paint _fill(_Ink ink, double alpha) =>
      Paint()..color = color(ink).withValues(alpha: alpha * opacity);

  static Path _polygon(List<double> xy, bool close) => Path()
    ..addPolygon([
      for (var i = 0; i < xy.length; i += 2) Offset(xy[i], xy[i + 1]),
    ], close);

  /// A line through [xy], as x and y in turn.
  void line(
    List<double> xy, [
    _Ink ink = _Ink.ink,
    double? width,
    bool close = false,
  ]) =>
      canvas.drawPath(_polygon(xy, close), _stroke(ink, width));

  void shape(List<double> xy, [_Ink ink = _Ink.ink, double? width]) =>
      line(xy, ink, width, true);

  void fill(List<double> xy, [_Ink ink = _Ink.blue, double alpha = 1]) =>
      canvas.drawPath(_polygon(xy, true), _fill(ink, alpha));

  /// Short strokes from one point to another.
  void dashes(
    double x0,
    double y0,
    double x1,
    double y1, [
    _Ink ink = _Ink.soft,
  ]) {
    final a = Offset(x0, y0), d = Offset(x1, y1) - a;
    final n = math.max(1, (d.distance / (small ? 10 : 6)).round());
    for (var i = 0; i < n; i++) {
      final p = a + d * (i / (n - 0.4)), q = a + d * ((i + 0.6) / (n - 0.4));
      line([p.dx, p.dy, q.dx, q.dy], ink);
    }
  }

  void circle(double x, double y, double r, [_Ink ink = _Ink.ink]) =>
      canvas.drawCircle(Offset(x, y), r, _stroke(ink, null));

  void disc(
    double x,
    double y,
    double r, [
    _Ink ink = _Ink.blue,
    double alpha = 1,
  ]) =>
      canvas.drawCircle(Offset(x, y), r, _fill(ink, alpha));

  void oval(
    double x,
    double y,
    double rx,
    double ry, [
    _Ink ink = _Ink.ink,
    _Ink? fill,
  ]) {
    final r = Rect.fromCenter(
      center: Offset(x, y),
      width: 2 * rx,
      height: 2 * ry,
    );
    if (fill != null) canvas.drawOval(r, _fill(fill, 1));
    canvas.drawOval(r, _stroke(ink, null));
  }

  /// Part of a circle or ellipse, in degrees clockwise from three o'clock.
  void arc(
    double x,
    double y,
    double r,
    double from,
    double sweep, [
    _Ink ink = _Ink.ink,
    double? ry,
  ]) =>
      canvas.drawArc(
        Rect.fromCenter(
            center: Offset(x, y), width: 2 * r, height: 2 * (ry ?? r)),
        from * math.pi / 180,
        sweep * math.pi / 180,
        false,
        _stroke(ink, null),
      );

  /// A path in the drawing's own words.
  void path(
    void Function(Path p) build, [
    _Ink ink = _Ink.ink,
    _Ink? fill,
    double alpha = 1,
  ]) {
    final p = Path();
    build(p);
    if (fill != null) canvas.drawPath(p, _fill(fill, alpha));
    canvas.drawPath(p, _stroke(ink, null));
  }

  /// A picked point.
  void node(double x, double y, [_Ink ink = _Ink.orange]) {
    final s = small ? 6.0 : 5.0;
    canvas.drawRect(
      Rect.fromCenter(center: Offset(x, y), width: s, height: s),
      _fill(ink, 1),
    );
  }

  /// An arrowhead at a point, looking in a direction in degrees, clockwise
  /// from the right.
  void head(double x, double y, double degrees, [_Ink ink = _Ink.blue]) {
    final a = degrees * math.pi / 180, l = small ? 9.0 : 7.0;
    final u = Offset(math.cos(a), math.sin(a)), v = Offset(-u.dy, u.dx);
    final b = Offset(x, y) - u * l;
    final p = b + v * (l * 0.55), q = b - v * (l * 0.55);
    fill([x, y, p.dx, p.dy, q.dx, q.dy], ink);
  }

  void arrow(
    double x0,
    double y0,
    double x1,
    double y1, [
    _Ink ink = _Ink.blue,
  ]) {
    final a = math.atan2(y1 - y0, x1 - x0);
    line([x0, y0, x1 - 4 * math.cos(a), y1 - 4 * math.sin(a)], ink);
    head(x1, y1, a * 180 / math.pi, ink);
  }

  /// A box seen from a corner: the middle of its near top corner, how far it
  /// reaches sideways and how tall it is.
  void cube(
    double x,
    double y,
    double w,
    double h, {
    _Ink? top = _Ink.top,
    _Ink? left = _Ink.left,
    _Ink? right = _Ink.right,
    _Ink? edges = _Ink.ink,
  }) {
    final d = w / 2;
    final faces = [
      ([x, y, x - w, y - d, x, y - 2 * d, x + w, y - d], top),
      ([x, y, x - w, y - d, x - w, y - d + h, x, y + h], left),
      ([x, y, x + w, y - d, x + w, y - d + h, x, y + h], right),
    ];
    for (final (f, ink) in faces) {
      if (ink != null) fill(f, ink);
    }
    if (edges == null) return;
    for (final (f, _) in faces) {
      shape(f, edges, small ? 2 : 1.5);
    }
  }

  /// A sheet of paper with a folded corner.
  void page([double x = 6, double y = 3, double w = 20, double h = 26]) {
    final r = x + w, b = y + h;
    path(
      (p) => p
        ..moveTo(x, y)
        ..lineTo(r - 7, y)
        ..lineTo(r, y + 7)
        ..lineTo(r, b)
        ..lineTo(x, b)
        ..close(),
    );
    if (big) line([r - 7, y, r - 7, y + 7, r, y + 7]);
  }

  /// The letter A, from [x] with its foot at [y].
  void letterA(double x, double y, double size, [_Ink ink = _Ink.ink]) {
    final w = size * 0.8;
    line([x, y, x + w / 2, y - size, x + w, y], ink, small ? 3 : 2.5);
    line(
      [x + w * 0.2, y - size * 0.34, x + w * 0.8, y - size * 0.34],
      ink,
      small ? 2.5 : 2,
    );
  }
}
