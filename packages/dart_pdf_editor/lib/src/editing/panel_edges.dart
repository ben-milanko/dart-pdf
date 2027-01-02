import 'package:flutter/widgets.dart';

/// Whether a panel reaches the bottom of the screen. Keep the original
/// MediaQuery for viewer notices and host widgets.
class PdfPanelEdges extends InheritedWidget {
  const PdfPanelEdges._(this.bottom, {required super.child});

  final bool bottom;

  static bool atBottom(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PdfPanelEdges>()?.bottom ??
      true;

  static Widget exclude({
    Key? key,
    required bool bottom,
    required Widget child,
  }) =>
      Builder(
        key: key,
        builder: (context) =>
            PdfPanelEdges._(!bottom && atBottom(context), child: child),
      );

  @override
  bool updateShouldNotify(PdfPanelEdges oldWidget) =>
      bottom != oldWidget.bottom;
}
