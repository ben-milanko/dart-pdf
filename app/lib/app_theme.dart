// Adapted from DartCAD's app_theme.dart, Copyright 2026 Ben Milanko.
// Apache License, Version 2.0. Adjusted for DartPDF menus and controls.
import 'package:material_ui/material_ui.dart';

const _seed = Color(0xFF2F6FDE);

/// The app's look: neutral greys, so that the only colours are those of the
/// document and its tools, and an accent for what is chosen (blue by default).
///
/// From the back of the window to the front: `surface` is the title row and
/// the pages, `surfaceContainerLow` the panels, bars and dialogs,
/// `surfaceContainerHigh` a heading in them, `surfaceContainerLowest` a
/// field to type in. `outlineVariant` is every dividing line.
ThemeData appTheme(Brightness brightness,
    {Color? accent, ActionIconThemeData? actionIcons, Widget? selectedIcon}) {
  final dark = brightness == Brightness.dark;
  final scheme =
      ColorScheme.fromSeed(seedColor: accent ?? _seed, brightness: brightness)
          .copyWith(
    primary: accent == null
        ? (dark ? const Color(0xFF75AEFF) : const Color(0xFF1B62C9))
        : null,
    onPrimary:
        accent == null ? (dark ? const Color(0xFF08203F) : Colors.white) : null,
    primaryContainer: accent == null
        ? (dark ? const Color(0xFF29486F) : const Color(0xFFCFE2FC))
        : null,
    onPrimaryContainer: accent == null
        ? (dark ? const Color(0xFFDDEBFF) : const Color(0xFF0E3468))
        : null,
    secondaryContainer: accent == null
        ? (dark ? const Color(0xFF34475F) : const Color(0xFFD8E5F7))
        : null,
    onSecondaryContainer: accent == null
        ? (dark ? const Color(0xFFE2ECF9) : const Color(0xFF17365F))
        : null,
    surface: dark ? const Color(0xFF1D1F23) : const Color(0xFFE4E7EB),
    surfaceDim: dark ? const Color(0xFF17191C) : const Color(0xFFD5D9DE),
    surfaceBright: dark ? const Color(0xFF42464E) : Colors.white,
    surfaceContainerLowest: dark ? const Color(0xFF1F2226) : Colors.white,
    surfaceContainerLow:
        dark ? const Color(0xFF292C31) : const Color(0xFFF5F6F8),
    surfaceContainer: dark ? const Color(0xFF2E3137) : const Color(0xFFFBFCFD),
    surfaceContainerHigh:
        dark ? const Color(0xFF363A41) : const Color(0xFFE7EAEE),
    surfaceContainerHighest:
        dark ? const Color(0xFF41464E) : const Color(0xFFDADFE5),
    surfaceTint: Colors.transparent,
    onSurface: dark ? const Color(0xFFE3E5E9) : const Color(0xFF1E2126),
    onSurfaceVariant: dark ? const Color(0xFFADB3BC) : const Color(0xFF545B66),
    outline: dark ? const Color(0xFF6A717C) : const Color(0xFF8D949E),
    outlineVariant: dark ? const Color(0xFF44484F) : const Color(0xFFCCD1D8),
  );
  final line = BorderSide(color: scheme.outlineVariant);
  final base = ThemeData(
    colorScheme: scheme,
    actionIconTheme: actionIcons,
    visualDensity: VisualDensity.adaptivePlatformDensity,
    dividerColor: scheme.outlineVariant,
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 400),
      textStyle: TextStyle(color: scheme.onSurface, fontSize: 11),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        border: Border.fromBorderSide(line),
        borderRadius: BorderRadius.circular(3),
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      scrolledUnderElevation: 0,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        side: line,
        borderRadius: BorderRadius.circular(12),
      ),
    ),
  );

  const tile = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(5)));
  return base.copyWith(
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: const ButtonStyle(shape: WidgetStatePropertyAll(tile)),
      selectedIcon: selectedIcon,
    ),
    iconButtonTheme: const IconButtonThemeData(
      style: ButtonStyle(shape: WidgetStatePropertyAll(tile)),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: scheme.surfaceContainer,
      shape: tile.copyWith(side: line),
      elevation: 5,
    ),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant, thickness: 1),
    filledButtonTheme:
        FilledButtonThemeData(style: FilledButton.styleFrom(shape: tile)),
    outlinedButtonTheme:
        OutlinedButtonThemeData(style: OutlinedButton.styleFrom(shape: tile)),
  );
}
