import 'package:flutter/widgets.dart';

/// Screen edges still exposed after laying out the toolbar and sibling
/// panels. Only panels opting into safe areas read this. In particular,
/// viewer notices and host widgets keep the original MediaQuery.
class PdfPanelEdges extends InheritedWidget {
  const PdfPanelEdges._(this.edges, {required super.child});

  final ({bool left, bool right, bool bottom}) edges;

  static ({bool left, bool right, bool bottom}) of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PdfPanelEdges>()?.edges ??
      (left: true, right: true, bottom: true);

  static Widget exclude({
    Key? key,
    bool left = false,
    bool right = false,
    bool bottom = false,
    required Widget child,
  }) =>
      Builder(
        key: key,
        builder: (context) {
          final outer = of(context);
          return PdfPanelEdges._((
            left: outer.left && !left,
            right: outer.right && !right,
            bottom: outer.bottom && !bottom,
          ), child: child);
        },
      );

  @override
  bool updateShouldNotify(PdfPanelEdges oldWidget) => edges != oldWidget.edges;
}
