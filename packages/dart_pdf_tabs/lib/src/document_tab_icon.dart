import 'package:material_ui/material_ui.dart';

/// Overrides the icons across the strip, compact button and overview without
/// making the tabs package depend on the host's icon library.
class DocumentTabIconTheme extends InheritedWidget {
  const DocumentTabIconTheme(
      {super.key, required this.builder, required super.child});

  final Widget Function(IconData, {double? size, Color? color}) builder;

  @override
  bool updateShouldNotify(DocumentTabIconTheme oldWidget) =>
      oldWidget.builder != builder;
}

class DocumentTabIcon extends StatelessWidget {
  const DocumentTabIcon(this.icon, {super.key, this.size, this.color});

  final IconData icon;
  final double? size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme =
        context.dependOnInheritedWidgetOfExactType<DocumentTabIconTheme>();
    return theme?.builder(icon, size: size, color: color) ??
        Icon(icon, size: size, color: color);
  }
}
