import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import '../design/pdf_icon.dart';

/// A non-interactive, screen-space badge next to the mouse pointer. The
/// viewer supplies the icon for its current interaction mode and retains
/// its existing MouseRegion (including enter and exit).
///
/// Position updates rebuild only the badge, not the viewer or its pages.
class PdfToolCursorBadgeRegion extends StatelessWidget {
  const PdfToolCursorBadgeRegion({
    super.key,
    required this.icon,
    required this.active,
    required this.position,
    required this.backgroundColor,
    required this.borderColor,
    required this.child,
  });

  final IconData? icon;
  final bool active;
  final ValueNotifier<Offset?> position;
  final Color backgroundColor;
  final Color borderColor;
  final Widget child;

  static const _extent = 22.0;
  static const _gap = 12.0;

  void _track(BuildContext context, PointerEvent event) {
    if (!active || event.kind != PointerDeviceKind.mouse) {
      position.value = null;
      return;
    }
    final size = context.size;
    final at = event.localPosition;
    position.value =
        size != null && (Offset.zero & size).contains(at) ? at : null;
  }

  double _place(double point, double available) {
    final after = point + _gap;
    final preferred =
        after + _extent <= available ? after : point - _gap - _extent;
    return preferred.clamp(0.0, available - _extent);
  }

  @override
  Widget build(BuildContext context) {
    // This listener is outside the page scale and the temporary-pan gate.
    // It observes pointer locations only; it does not claim any gesture or
    // supply a cursor, so all established input/cursor behavior is preserved.
    return Listener(
      onPointerHover: (event) => _track(context, event),
      onPointerDown: (event) => _track(context, event),
      onPointerMove: (event) => _track(context, event),
      onPointerUp: (event) => _track(context, event),
      onPointerCancel: (_) => position.value = null,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          child,
          Positioned.fill(
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: ValueListenableBuilder<Offset?>(
                  valueListenable: position,
                  builder: (context, at, _) {
                    if (!active || at == null || icon == null) {
                      return const SizedBox.shrink();
                    }
                    return LayoutBuilder(builder: (context, constraints) {
                      final size = constraints.biggest;
                      if (size.width < _extent ||
                          size.height < _extent ||
                          !(Offset.zero & size).contains(at)) {
                        return const SizedBox.shrink();
                      }
                      return Stack(children: [
                        Positioned(
                          left: _place(at.dx, size.width),
                          top: _place(at.dy, size.height),
                          child: RepaintBoundary(
                            child: Container(
                              key: const ValueKey('pdf-tool-cursor-badge'),
                              width: _extent,
                              height: _extent,
                              decoration: BoxDecoration(
                                color: backgroundColor,
                                border: Border.all(color: borderColor),
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: PdfIcon(icon, size: 16),
                            ),
                          ),
                        ),
                      ]);
                    });
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
