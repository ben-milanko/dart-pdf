// The editor's design tokens: widgets-layer values only (colours, text
// styles, lengths), so they read the same under a Material, Cupertino or
// plain widgets host and survive the 7.0 switch to material_ui unchanged.

import 'dart:ui' show lerpDouble;

import 'package:flutter/widgets.dart';

import '../theme.dart';
import 'editor_presenter.dart' show PdfEditorScope;

/// Below this width the stock shells go compact: side panels become bottom
/// sheets, the header's trailing controls collapse into a Controls sheet,
/// and the editing toolbar docks below the viewer as a solid bar. Override
/// it per editor with [PdfEditorThemeData.compactWidth].
const double pdfShellCompactWidth = 700;

/// Design tokens for the editor's chrome (header, toolbar, panels, sheets
/// and notices) plus the viewer's canvas tokens ([viewer]). Every field is
/// optional; a null keeps the stock look.
///
/// Provide it through [PdfEditorView.theme] or a `PdfEditorScope(theme:)`
/// above the editor widgets:
///
/// ```dart
/// PdfEditorView(
///   controller: controller,
///   theme: const PdfEditorThemeData(
///     danger: Color(0xFFB00020),
///     compactWidth: 600,
///     viewer: PdfViewerThemeData(annotationChromeColor: Color(0xFF00897B)),
///   ),
/// )
/// ```
///
/// Read the effective tokens with `PdfEditorThemeData.of(context)`, which
/// fills every null with [fallback].
@immutable
class PdfEditorThemeData {
  /// Tokens; nulls keep the stock values.
  const PdfEditorThemeData({
    this.primary,
    this.iconSecondaryAccent,
    this.brightness,
    this.viewer,
    this.success,
    this.warning,
    this.danger,
    this.info,
    this.sectionLabel,
    this.compactWidth,
    this.toastLift,
  });

  /// The stock tokens: the values the editor used before tokens existed.
  /// [primary], [iconSecondaryAccent], [brightness], [sectionLabel] and
  /// [viewer] stay null - their
  /// stock looks derive from the host's theme, the ambient colour scheme and
  /// [PdfViewerThemeData]'s own fallbacks.
  static const PdfEditorThemeData fallback = PdfEditorThemeData(
    success: Color(0xFF4CAF50),
    warning: Color(0xFFFF9800),
    danger: Color(0xFFF44336),
    info: Color(0xFF2196F3),
    compactWidth: pdfShellCompactWidth,
    toastLift: 96,
  );

  /// The chrome's key colour. With it (or [brightness]) set, the stock
  /// chrome draws with a Material colour scheme seeded from it, whatever
  /// theme the host app has - the way to colour the editor from a host
  /// that has no material_ui `Theme` (a legacy `MaterialApp`'s component
  /// themes do not reach it). Null follows the host's theme.
  final Color? primary;

  /// The secondary accent on the editor's two-tone vector artwork (picked
  /// points and details), independent of [primary]. Null keeps the original
  /// gold, adapted to the effective light or dark theme. This is chrome only:
  /// it does not recolour document content, annotations, or explicit swatches.
  final Color? iconSecondaryAccent;

  /// Light or dark chrome, independent of the host's theme (see [primary]).
  /// Null follows the host's theme.
  final Brightness? brightness;

  /// Canvas tokens (selection, chrome, guides, rulers, ...). Installed as
  /// the editor's [PdfViewerTheme] beneath any ambient one; a widget's own
  /// `viewerTheme` argument still wins.
  final PdfViewerThemeData? viewer;

  /// A good outcome: a trusted signature, an accepted review state.
  final Color? success;

  /// A caution: an unverified or self-signed signature, a cancelled review.
  final Color? warning;

  /// A failure: an invalid or revoked signature, a rejected review.
  final Color? danger;

  /// Neutral information: a marked review state.
  final Color? info;

  /// The small upper-case section labels in sheets and toolbar strips,
  /// merged over each label's stock style (set only a colour to recolour
  /// them, say).
  final TextStyle? sectionLabel;

  /// The width below which the shells go compact ([pdfShellCompactWidth]).
  final double? compactWidth;

  /// How far floating notices are lifted above the bottom edge, clearing
  /// the editing toolbar's dock (the device's bottom inset is added).
  final double? toastLift;

  /// The tokens in effect at [context]: the nearest [PdfEditorScope]'s
  /// theme with every null filled from [fallback]. With [listen] false,
  /// [context] does not rebuild when the scope changes (for callbacks).
  static PdfEditorThemeData of(BuildContext context, {bool listen = true}) =>
      fallback.merge(PdfEditorScope.maybeOf(context, listen: listen)?.theme);

  /// This theme with [other]'s non-null fields taking precedence ([viewer]
  /// merges field by field).
  PdfEditorThemeData merge(PdfEditorThemeData? other) {
    if (other == null) return this;
    return PdfEditorThemeData(
      primary: other.primary ?? primary,
      iconSecondaryAccent: other.iconSecondaryAccent ?? iconSecondaryAccent,
      brightness: other.brightness ?? brightness,
      viewer: viewer == null ? other.viewer : viewer!.merge(other.viewer),
      success: other.success ?? success,
      warning: other.warning ?? warning,
      danger: other.danger ?? danger,
      info: other.info ?? info,
      sectionLabel: sectionLabel == null
          ? other.sectionLabel
          : sectionLabel!.merge(other.sectionLabel),
      compactWidth: other.compactWidth ?? compactWidth,
      toastLift: other.toastLift ?? toastLift,
    );
  }

  /// A copy with the given fields replaced.
  PdfEditorThemeData copyWith({
    Color? primary,
    Color? iconSecondaryAccent,
    Brightness? brightness,
    PdfViewerThemeData? viewer,
    Color? success,
    Color? warning,
    Color? danger,
    Color? info,
    TextStyle? sectionLabel,
    double? compactWidth,
    double? toastLift,
  }) =>
      PdfEditorThemeData(
        primary: primary ?? this.primary,
        iconSecondaryAccent: iconSecondaryAccent ?? this.iconSecondaryAccent,
        brightness: brightness ?? this.brightness,
        viewer: viewer ?? this.viewer,
        success: success ?? this.success,
        warning: warning ?? this.warning,
        danger: danger ?? this.danger,
        info: info ?? this.info,
        sectionLabel: sectionLabel ?? this.sectionLabel,
        compactWidth: compactWidth ?? this.compactWidth,
        toastLift: toastLift ?? this.toastLift,
      );

  /// Interpolates between [a] and [b] (for animated theme changes).
  static PdfEditorThemeData lerp(
      PdfEditorThemeData? a, PdfEditorThemeData? b, double t) {
    if (identical(a, b) && a != null) return a;
    return PdfEditorThemeData(
      primary: Color.lerp(a?.primary, b?.primary, t),
      iconSecondaryAccent:
          Color.lerp(a?.iconSecondaryAccent, b?.iconSecondaryAccent, t),
      brightness: t < 0.5 ? a?.brightness : b?.brightness,
      viewer: PdfViewerThemeData.lerp(a?.viewer, b?.viewer, t),
      success: Color.lerp(a?.success, b?.success, t),
      warning: Color.lerp(a?.warning, b?.warning, t),
      danger: Color.lerp(a?.danger, b?.danger, t),
      info: Color.lerp(a?.info, b?.info, t),
      sectionLabel: TextStyle.lerp(a?.sectionLabel, b?.sectionLabel, t),
      compactWidth: lerpDouble(a?.compactWidth, b?.compactWidth, t),
      toastLift: lerpDouble(a?.toastLift, b?.toastLift, t),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PdfEditorThemeData &&
      other.primary == primary &&
      other.iconSecondaryAccent == iconSecondaryAccent &&
      other.brightness == brightness &&
      other.viewer == viewer &&
      other.success == success &&
      other.warning == warning &&
      other.danger == danger &&
      other.info == info &&
      other.sectionLabel == sectionLabel &&
      other.compactWidth == compactWidth &&
      other.toastLift == toastLift;

  @override
  int get hashCode => Object.hash(
      primary,
      iconSecondaryAccent,
      brightness,
      viewer,
      success,
      warning,
      danger,
      info,
      sectionLabel,
      compactWidth,
      toastLift);
}

/// The compact-layout width in effect at [context]
/// ([PdfEditorThemeData.compactWidth], else [pdfShellCompactWidth]).
double pdfCompactWidthOf(BuildContext context) =>
    PdfEditorThemeData.of(context).compactWidth ?? pdfShellCompactWidth;
