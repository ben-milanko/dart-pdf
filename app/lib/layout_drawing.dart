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

    void row(double depth, double height, int count, double gap, int start,
        {int? armed}) {
      final extent = floating ? count * gap + 14 : length;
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
      for (var i = 0; i < count; i++) {
        final groupSpace = floating ? 0.0 : 9.0;
        final along = length / 2 +
            (i - (count - 1) / 2) * gap +
            (i ~/ 3 - ((count - 1) ~/ 3) / 2) * groupSpace;
        if (!floating && i > 0 && i % 3 == 0) {
          canvas.drawLine(
              point(along - (gap + groupSpace) / 2, depth - 7),
              point(along - (gap + groupSpace) / 2, depth + 7),
              Paint()
                ..color = outline
                ..strokeWidth = 1);
        }
        final pos = point(along, depth);
        final active = armed == i;
        if (active) {
          box(
              Rect.fromCenter(
                  center: pos, width: height - 5, height: height - 5),
              accent,
              5);
        }
        canvas.save();
        canvas.translate(pos.dx, pos.dy);
        canvas.scale((height - 9) / 16);
        _tool(canvas, (i + start) % 8, active ? colors.onPrimary : ink);
        canvas.restore();
      }
    }

    if (floating) {
      row(26, 34, 5, side ? 29 : 33, 0, armed: 1);
      row(64, 29, 4, side ? 25 : 29, 4);
    } else {
      row(11.5, 23, side ? 8 : 12, side ? 18 : 22, 0, armed: 1);
      row(34.5, 23, side ? 8 : 12, side ? 18 : 22, 4);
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

  void _tool(Canvas canvas, int kind, Color color) {
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 1.8;
    final path = Path();
    switch (kind) {
      case 0:
        path
          ..moveTo(-5, -7)
          ..lineTo(6, 1)
          ..lineTo(1, 2)
          ..lineTo(-2, 7)
          ..close();
      case 1:
        path
          ..moveTo(-6, 6)
          ..lineTo(-5, 2)
          ..lineTo(4, -7)
          ..lineTo(7, -4)
          ..lineTo(-2, 5)
          ..close()
          ..moveTo(1, -4)
          ..lineTo(4, -1);
      case 2:
        path.addRect(const Rect.fromLTWH(-7, -5, 14, 10));
      case 3:
        path
          ..moveTo(-6, -6)
          ..lineTo(6, -6)
          ..moveTo(0, -6)
          ..lineTo(0, 6)
          ..moveTo(-3, 6)
          ..lineTo(3, 6);
      case 4:
        path.addOval(const Rect.fromLTWH(-6, -6, 12, 12));
      case 5:
        path
          ..moveTo(-6, 6)
          ..lineTo(6, -6)
          ..lineTo(0, -6)
          ..moveTo(6, -6)
          ..lineTo(6, 0);
      case 6:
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
      case 7:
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
