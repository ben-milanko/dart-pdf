import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:material_ui/material_ui.dart';

/// A small window in the same physical dock coordinates as the editor.
class LayoutDrawing extends StatelessWidget {
  const LayoutDrawing({super.key, required this.floating, required this.dock});
  final bool floating;
  final PdfPanelDock dock;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: AspectRatio(
            aspectRatio: 300 / 190,
            child: CustomPaint(
              painter: _Window(Theme.of(context).colorScheme, floating, dock,
                  Directionality.of(context) == TextDirection.rtl),
            )),
      );
}

enum _Tool {
  pointer,
  hand,
  highlight,
  underline,
  strike,
  pen,
  marker,
  eraser,
  rectangle,
  circle,
  arrow,
  polyline,
  polygon,
  cloud,
  text,
  note,
  stamp,
  image,
  signature,
  ruler,
  angle,
  area,
  crop,
  link,
  layers,
}

class _Window extends CustomPainter {
  const _Window(this.colors, this.floating, this.dock, this.rtl);
  final ColorScheme colors;
  final bool floating;
  final PdfPanelDock dock;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 300, size.height / 190);
    final ink = colors.onSurface;
    final accent = colors.primary;
    final paper = colors.surfaceContainerLowest;
    final bar = colors.surfaceContainerHigh;
    final outline = colors.outline;
    void box(Rect rect, Color color, [double radius = 0]) => canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(radius)),
        Paint()..color = color);
    void line(double x, double y, double w, double h, Color color) =>
        box(Rect.fromLTWH(x, y, w, h), color, h / 2);
    final frame = RRect.fromLTRBR(1, 1, 299, 189, const Radius.circular(10));
    canvas.save();
    canvas.clipRRect(frame);
    box(frame.outerRect, Color.lerp(colors.surface, ink, .20)!);
    box(const Rect.fromLTWH(0, 0, 300, 19), colors.surface);
    line(rtl ? 233 : 10, 7, 57, 5, outline);
    line(rtl ? 10 : 263, 7, 27, 5, outline);
    final side = dock.isHorizontal;
    final fixed = floating ? 0.0 : 46.0;
    final top = 19 + (dock == PdfPanelDock.top ? fixed : 0);
    final center = 150.0 +
        (dock == PdfPanelDock.left
            ? fixed / 2
            : dock == PdfPanelDock.right
                ? -fixed / 2
                : 0);
    const width = 234.0;
    final page = Rect.fromLTWH(center - width / 2, top + 9, width, 198);
    box(page.shift(const Offset(0, 1)).inflate(1),
        outline.withValues(alpha: .45), 3);
    box(page, paper, 3);
    canvas.save();
    // A PDF's contents keep their orientation even when the UI is RTL.
    canvas.translate(page.left, page.top);
    line(15, 14, 96, 7, ink);
    for (var i = 0; i < 13; i++) {
      final w = i < 4 ? width - 102 : width - 30;
      line(15, 31 + i * 11, i % 4 == 3 ? w * .74 : w, 3.5,
          Color.lerp(paper, ink, .48)!);
    }
    canvas.translate(width - 77, 26);
    box(const Rect.fromLTWH(0, 0, 62, 45), colors.primaryContainer, 4);
    canvas.drawPath(
        Path()
          ..moveTo(5, 39)
          ..lineTo(21, 20)
          ..lineTo(31, 30)
          ..lineTo(44, 12)
          ..lineTo(57, 39)
          ..close(),
        Paint()..color = colors.onPrimaryContainer);
    canvas.drawCircle(const Offset(13, 11), 5, Paint()..color = accent);
    canvas.restore();

    // Lay out a rail in its own axes so glyphs stay upright. Only horizontal
    // rows change reading order. Left and right are physical docks.
    final length = side ? 171.0 : 300.0;
    Offset point(double along, double depth) {
      final x = rtl ? length - along : along;
      return switch (dock) {
        PdfPanelDock.top => Offset(x, 19 + depth),
        PdfPanelDock.bottom => Offset(x, 190 - depth),
        PdfPanelDock.left => Offset(depth, 19 + along),
        PdfPanelDock.right => Offset(300 - depth, 19 + along),
      };
    }

    void row(double depth, double height, List<List<_Tool>> groups,
        {double? pitch, bool armRectangle = false}) {
      final count = groups.fold<int>(0, (n, group) => n + group.length);
      const separator = 8.0;
      final gap =
          pitch ?? (length - 8 - separator * (groups.length - 1)) / count;
      final extent = floating ? count * gap + 12 : length;
      final mid = point(length / 2, depth);
      final rect = Rect.fromCenter(
          center: mid,
          width: side ? height : extent,
          height: side ? extent : height);
      final shape =
          RRect.fromRectAndRadius(rect, Radius.circular(floating ? 12 : 0));
      if (floating) {
        canvas.drawRRect(
            shape.shift(const Offset(0, 3)),
            Paint()
              ..color = colors.shadow.withValues(alpha: .52)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3));
      }
      canvas.drawRRect(shape, Paint()..color = bar);
      canvas.drawRRect(
          shape,
          Paint()
            ..color = outline
            ..style = PaintingStyle.stroke
            ..strokeWidth = .9);
      var along =
          (length - count * gap - separator * (groups.length - 1) + gap) / 2;
      for (final group in groups) {
        if (group != groups.first) {
          final divider = along + (separator - gap) / 2;
          canvas.drawLine(
              point(divider, depth - 7),
              point(divider, depth + 7),
              Paint()
                ..color = outline
                ..strokeWidth = 1);
          along += separator;
        }
        for (final tool in group) {
          final pos = point(along, depth);
          final active = armRectangle && tool == _Tool.rectangle;
          if (active) {
            final size = (height - 5).clamp(0.0, gap - 1);
            box(Rect.fromCenter(center: pos, width: size, height: size), accent,
                4);
          }
          canvas.save();
          canvas.translate(pos.dx, pos.dy);
          canvas.scale((height - 9).clamp(0.0, gap - 4) / 16);
          _tool(canvas, tool, active ? colors.onPrimary : ink);
          canvas.restore();
          along += gap;
        }
      }
    }

    const shapes = [
      _Tool.rectangle,
      _Tool.circle,
      _Tool.arrow,
      _Tool.polyline,
      _Tool.polygon
    ];
    if (floating) {
      row(
          26,
          34,
          const [
            [
              _Tool.pointer,
              _Tool.highlight,
              _Tool.pen,
              _Tool.rectangle,
              _Tool.text,
              _Tool.ruler
            ]
          ],
          pitch: side ? 25 : 31,
          armRectangle: true);
      row(64, 29, const [shapes], pitch: side ? 22 : 27);
    } else {
      // On a side rail show a smaller sample from each group at the same scale.
      row(
          11.5,
          23,
          [
            const [_Tool.pointer, _Tool.hand],
            [
              _Tool.highlight,
              if (!side) ...[_Tool.underline, _Tool.strike]
            ],
            [_Tool.pen, _Tool.marker, if (!side) _Tool.eraser],
            if (side)
              const [_Tool.rectangle, _Tool.circle, _Tool.arrow]
            else
              const [...shapes, _Tool.cloud],
          ],
          armRectangle: true);
      row(34.5, 23, [
        [
          _Tool.text,
          _Tool.note,
          if (!side) _Tool.stamp,
          _Tool.image,
          if (!side) _Tool.signature
        ],
        [_Tool.ruler, _Tool.angle, if (!side) _Tool.area],
        const [_Tool.crop, _Tool.link, _Tool.layers],
      ]);
    }
    canvas.restore();
    canvas.drawRRect(
        frame,
        Paint()
          ..color = outline
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5);
    canvas.restore();
  }

  void _tool(Canvas canvas, _Tool kind, Color color) {
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 1.8;
    final path = Path();
    switch (kind) {
      case _Tool.hand:
        path
          ..moveTo(-4, 2)
          ..lineTo(-4, -4)
          ..quadraticBezierTo(-3, -7, -1, -4)
          ..lineTo(-1, -6)
          ..quadraticBezierTo(1, -8, 2, -5)
          ..lineTo(2, -1)
          ..moveTo(-1, -4)
          ..lineTo(-1, -1)
          ..moveTo(2, -4)
          ..quadraticBezierTo(5, -6, 5, -2)
          ..lineTo(5, 0)
          ..quadraticBezierTo(8, -2, 6, 4)
          ..lineTo(4, 7)
          ..lineTo(-2, 7)
          ..lineTo(-7, 1)
          ..quadraticBezierTo(-7, -2, -4, 2);
      case _Tool.highlight:
        path
          ..moveTo(-5, 3)
          ..lineTo(0, -7)
          ..lineTo(5, 3)
          ..moveTo(-3, 0)
          ..lineTo(3, 0);
        canvas.drawRect(
            const Rect.fromLTWH(-7, 5, 14, 3), Paint()..color = colors.primary);
      case _Tool.underline:
        path
          ..moveTo(-5, -6)
          ..lineTo(-5, -1)
          ..cubicTo(-5, 6, 5, 6, 5, -1)
          ..lineTo(5, -6)
          ..moveTo(-6, 7)
          ..lineTo(6, 7);
      case _Tool.strike:
        path
          ..moveTo(4, -5)
          ..cubicTo(0, -9, -8, -5, -3, -1)
          ..lineTo(3, 1)
          ..cubicTo(8, 5, 0, 9, -4, 5)
          ..moveTo(-7, 0)
          ..lineTo(7, 0);
      case _Tool.eraser:
        path
          ..moveTo(-7, 2)
          ..lineTo(2, -7)
          ..lineTo(7, -2)
          ..lineTo(-1, 6)
          ..lineTo(-3, 6)
          ..close()
          ..moveTo(-4, -1)
          ..lineTo(1, 4)
          ..moveTo(-2, 6)
          ..lineTo(7, 6);
      case _Tool.polygon:
        path
          ..moveTo(-7, -2)
          ..lineTo(0, -7)
          ..lineTo(7, -2)
          ..lineTo(4, 6)
          ..lineTo(-4, 6)
          ..close();
      case _Tool.cloud:
        path
          ..moveTo(-4, 5)
          ..cubicTo(-9, 5, -9, -2, -5, -2)
          ..cubicTo(-5, -8, 4, -8, 4, -2)
          ..cubicTo(9, -2, 9, 5, 4, 5)
          ..close();
      case _Tool.note:
        path
          ..moveTo(-7, -6)
          ..lineTo(7, -6)
          ..lineTo(7, 3)
          ..lineTo(-1, 3)
          ..lineTo(-5, 7)
          ..lineTo(-5, 3)
          ..lineTo(-7, 3)
          ..close()
          ..moveTo(-3, -2)
          ..lineTo(3, -2);
      case _Tool.stamp:
        path
          ..moveTo(-6, 3)
          ..lineTo(-6, 0)
          ..lineTo(-2, 0)
          ..cubicTo(-2, -2, -6, -7, 0, -7)
          ..cubicTo(6, -7, 2, -2, 2, 0)
          ..lineTo(6, 0)
          ..lineTo(6, 3)
          ..close()
          ..moveTo(-7, 6)
          ..lineTo(7, 6);
      case _Tool.image:
        path
          ..addRect(const Rect.fromLTWH(-7, -6, 14, 12))
          ..moveTo(-7, 5)
          ..lineTo(-3, 1)
          ..lineTo(0, 4)
          ..lineTo(4, -1)
          ..lineTo(7, 2);
        canvas.drawCircle(const Offset(-3, -2), 1.4, Paint()..color = color);
      case _Tool.signature:
        path
          ..moveTo(-7, 5)
          ..cubicTo(3, -1, 2, -11, -2, -5)
          ..cubicTo(-5, 1, -5, 10, 1, 2)
          ..quadraticBezierTo(4, -2, 4, 3)
          ..lineTo(7, 2);
      case _Tool.ruler:
        path.addRect(const Rect.fromLTWH(-7, -4, 14, 8));
        for (final x in [-4.0, 0.0, 4.0]) {
          path
            ..moveTo(x, -4)
            ..lineTo(x, x == 0 ? 0 : -2);
        }
      case _Tool.angle:
        path
          ..moveTo(5, -6)
          ..lineTo(-7, 5)
          ..lineTo(7, 5)
          ..moveTo(-1, 0)
          ..quadraticBezierTo(2, 1, 2, 5);
      case _Tool.area:
        path
          ..moveTo(-7, 6)
          ..lineTo(-4, -5)
          ..lineTo(6, -7)
          ..lineTo(7, 6)
          ..close()
          ..moveTo(-5, 3)
          ..lineTo(4, -6)
          ..moveTo(-2, 6)
          ..lineTo(6, -2)
          ..moveTo(4, 6)
          ..lineTo(7, 3);
      case _Tool.crop:
        path
          ..moveTo(-4, -7)
          ..lineTo(-4, 4)
          ..lineTo(7, 4)
          ..moveTo(-7, -4)
          ..lineTo(4, -4)
          ..lineTo(4, 7);
      case _Tool.link:
        path
          ..moveTo(-3, -1)
          ..lineTo(-6, 2)
          ..cubicTo(-10, 6, -5, 10, -1, 6)
          ..lineTo(2, 3)
          ..moveTo(3, 1)
          ..lineTo(6, -2)
          ..cubicTo(10, -6, 5, -10, 1, -6)
          ..lineTo(-2, -3)
          ..moveTo(-2, 2)
          ..lineTo(2, -2);
      case _Tool.layers:
        path
          ..moveTo(-7, -2)
          ..lineTo(0, -6)
          ..lineTo(7, -2)
          ..lineTo(0, 2)
          ..close()
          ..moveTo(-7, 2)
          ..lineTo(0, 6)
          ..lineTo(7, 2);
      case _Tool.pointer:
        path
          ..moveTo(-5, -7)
          ..lineTo(6, 1)
          ..lineTo(1, 2)
          ..lineTo(-2, 7)
          ..close();
      case _Tool.pen:
        path
          ..moveTo(-6, 6)
          ..lineTo(-5, 2)
          ..lineTo(4, -7)
          ..lineTo(7, -4)
          ..lineTo(-2, 5)
          ..close()
          ..moveTo(1, -4)
          ..lineTo(4, -1);
      case _Tool.rectangle:
        path.addRect(const Rect.fromLTWH(-7, -5, 14, 10));
      case _Tool.text:
        path
          ..moveTo(-6, -6)
          ..lineTo(6, -6)
          ..moveTo(0, -6)
          ..lineTo(0, 6)
          ..moveTo(-3, 6)
          ..lineTo(3, 6);
      case _Tool.circle:
        path.addOval(const Rect.fromLTWH(-6, -6, 12, 12));
      case _Tool.arrow:
        path
          ..moveTo(-6, 6)
          ..lineTo(6, -6)
          ..lineTo(0, -6)
          ..moveTo(6, -6)
          ..lineTo(6, 0);
      case _Tool.marker:
        path
          ..moveTo(-5, 0)
          ..lineTo(2, -7)
          ..lineTo(7, -2)
          ..lineTo(0, 5)
          ..close()
          ..moveTo(-3, 2)
          ..lineTo(-6, 5)
          ..moveTo(-7, 7)
          ..lineTo(5, 7);
      case _Tool.polyline:
        path
          ..moveTo(-7, 5)
          ..lineTo(-3, -4)
          ..lineTo(2, 1)
          ..lineTo(7, -6);
    }
    canvas.drawPath(path, pen);
  }

  @override
  bool shouldRepaint(_Window old) =>
      colors != old.colors ||
      floating != old.floating ||
      dock != old.dock ||
      rtl != old.rtl;
}
