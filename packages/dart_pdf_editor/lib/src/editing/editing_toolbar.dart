import 'dart:typed_data';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:material_ui/material_ui.dart';
import 'package:pdf_document/pdf_document.dart'
    show
        PdfAlignment,
        PdfEmbeddedFont,
        PdfFieldType,
        PdfFormField,
        PdfLineEnding,
        PdfSignature,
        PdfStandardFont,
        PdfTextAlign,
        PdfTextFont;

import '../design/editor_theme.dart';
import '../design/pdf_icon.dart';
import '../dialog.dart';
import '../l10n/pdf_l10n.dart';
import '../pdf_viewer.dart';
import 'annotation_presentation.dart';
import 'digital_signature_removal.dart';
import 'editing_annotation_library.dart';
import 'editing_color_pick.dart';
import 'editing_color_processing.dart';
import 'editing_controller.dart';
import 'editing_table.dart';
import 'text_edit_session.dart';
import 'editor_commands.dart';
import 'editing_tool_catalog.dart';
import 'editing_font_controls.dart';
import 'editing_fonts.dart';
import 'editing_form_options.dart';
import 'editing_form_style.dart';
import 'editing_panel.dart';
import 'editing_value_field.dart';
import 'first_fit_wrap.dart';
import 'editing_preferences.dart';
import 'editing_takeoff.dart';
import 'line_style.dart';
import 'editing_signature.dart';
import 'editing_stamps.dart';
import 'editing_tool_behavior.dart';
import 'text_prompt.dart';
import 'text_style_prompt.dart';
import 'tool_shortcuts.dart';
import '../keyboard_availability.dart';
import '../shell_chrome.dart' show PdfToolbarDragData, PdfToolbarMoveHandle;
import '../design/editor_presenter.dart';
import '../design/material_host.dart';

/// Builds a custom widget inside [PdfEditingToolbar].
typedef PdfEditingToolbarWidgetBuilder = Widget Function(
  BuildContext context,
  PdfEditingController controller,
  PdfViewerController viewerController,
);

/// Opens the stock guide, snapping, grid, and ruler settings.
///
/// The switches update [preferences] live and persist through
/// [PdfEditingPreferences]. They are display/interaction settings only; no
/// guide or grid is written into the PDF.
Future<void> showPdfEditingGuidesDialog(
  BuildContext context, {
  required PdfEditingPreferences preferences,
}) async {
  String spacingLabel(double value) => value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : value.toStringAsFixed(1);

  await pdfPresentDialog<void>(
    context,
    builder: (context) => AlertDialog(
      key: const ValueKey('pdf-guides-dialog'),
      title: Text(pdfL10n(context).guidesDialogTitle),
      contentPadding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      content: SizedBox(
        width: 360,
        child: ListenableBuilder(
          listenable: preferences,
          builder: (context, _) => SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SwitchListTile(
                  key: const ValueKey('pdf-smart-alignment-guides'),
                  secondary: const PdfIcon(Icons.align_horizontal_center),
                  title: Text(pdfL10n(context).guidesSmartAlignment),
                  subtitle: Text(pdfL10n(context).guidesSnapHint),
                  value: preferences.smartAlignmentGuides,
                  onChanged: (value) =>
                      preferences.smartAlignmentGuides = value,
                ),
                SwitchListTile(
                  key: const ValueKey('pdf-page-rulers'),
                  secondary: const PdfIcon(Icons.straighten),
                  title: Text(pdfL10n(context).guidesPageRulers),
                  subtitle: Text(pdfL10n(context).guidesPageRulersHint),
                  value: preferences.showPageRulers,
                  onChanged: (value) => preferences.showPageRulers = value,
                ),
                const Divider(height: 1),
                SwitchListTile(
                  key: const ValueKey('pdf-cursor-guide-vertical'),
                  secondary: const PdfIcon(Icons.vertical_align_center),
                  title: Text(pdfL10n(context).guidesVerticalCursorLine),
                  value: preferences.showVerticalCursorGuide,
                  onChanged: (value) =>
                      preferences.showVerticalCursorGuide = value,
                ),
                SwitchListTile(
                  key: const ValueKey('pdf-cursor-guide-horizontal'),
                  secondary: const PdfIcon(Icons.horizontal_rule),
                  title: Text(pdfL10n(context).guidesHorizontalCursorLine),
                  value: preferences.showHorizontalCursorGuide,
                  onChanged: (value) =>
                      preferences.showHorizontalCursorGuide = value,
                ),
                const Divider(height: 1),
                SwitchListTile(
                  key: const ValueKey('pdf-grid-snap'),
                  secondary: const PdfIcon(Icons.grid_4x4),
                  title: Text(pdfL10n(context).guidesSnapToGrid),
                  subtitle: PdfKeyboardAvailability.of(context)
                      ? Text(pdfL10n(context).guidesSnapToGridHint)
                      : null,
                  value: preferences.snapToGrid,
                  onChanged: (value) => preferences.snapToGrid = value,
                ),
                SwitchListTile(
                  key: const ValueKey('pdf-grid-visible'),
                  secondary: const PdfIcon(Icons.grid_on_outlined),
                  title: Text(pdfL10n(context).guidesShowGrid),
                  subtitle: Text(pdfL10n(context).guidesShowGridHint),
                  value: preferences.showSnapGrid,
                  onChanged: (value) => preferences.showSnapGrid = value,
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                  child: Row(children: [
                    Text(pdfL10n(context).guidesGridSpacing),
                    Expanded(
                      child: Slider(
                        key: const ValueKey('pdf-grid-spacing'),
                        value: preferences.gridSpacing.clamp(1, 144),
                        min: 1,
                        max: 144,
                        divisions: 143,
                        label: pdfL10n(context).guidesGridSpacingValue(
                            spacingLabel(preferences.gridSpacing)),
                        onChanged: (value) => preferences.gridSpacing = value,
                      ),
                    ),
                    SizedBox(
                      width: 48,
                      child: Text(
                        pdfL10n(context).guidesGridSpacingValue(
                            spacingLabel(preferences.gridSpacing)),
                        textAlign: TextAlign.end,
                      ),
                    ),
                  ]),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        PdfDialogSubmit.action(
            onSubmit: () => Navigator.of(context).pop(),
            child: TextButton(
              key: const ValueKey('pdf-guides-done'),
              onPressed: () => Navigator.of(context).pop(),
              child: Text(pdfL10n(context).done),
            )),
      ],
    ),
  );
}

/// The four edges as toolbar placement choices, labelled for menus.
List<(PdfPanelDock?, String)> pdfToolbarEdgeChoices(BuildContext context) {
  final l10n = pdfL10n(context);
  return [
    (PdfPanelDock.top, l10n.tbDockTop),
    (PdfPanelDock.bottom, l10n.tbDockBottom),
    (PdfPanelDock.left, l10n.tbDockLeft),
    (PdfPanelDock.right, l10n.tbDockRight),
  ];
}

/// Opens the stock toolbar layout settings: which edge the main toolbar
/// docks to, where the style controls live (inside the tool bars or in a
/// style bar on an edge), and where each tool group's bar lives (with the
/// main toolbar, or docked to an edge), plus a reset.
///
/// The same choices the bars' grips offer by drag and by their placement
/// menus, gathered in one place for keyboard and screen-reader users and for
/// anyone who would rather pick than drag. [groups] limits the tool bars
/// listed (null lists every stock group but Select); [toolGroups] supplies
/// their names and icons. Changes apply live and persist through
/// [preferences].
Future<void> showPdfToolbarLayoutDialog(
  BuildContext context, {
  required PdfEditingPreferences preferences,
  Set<PdfEditToolGroup>? groups,
  List<PdfToolGroup> toolGroups = pdfToolGroups,
}) async {
  await pdfPresentDialog<void>(
    context,
    builder: (context) {
      final l10n = pdfL10n(context);
      final theme = Theme.of(context);
      final edges = pdfToolbarEdgeChoices(context);
      final bars = [
        for (final group in toolGroups)
          if (group.kind case final kind?
              when kind != PdfEditToolGroup.select &&
                  (groups == null || groups.contains(kind)))
            (kind, group),
      ];
      Widget section(String title, {String? hint}) => Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleSmall),
                if (hint != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(hint,
                        style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant)),
                  ),
              ],
            ),
          );
      Widget picker({
        required Key key,
        required IconData icon,
        required String label,
        required List<(PdfPanelDock?, String)> choices,
        required PdfPanelDock? value,
        required ValueChanged<PdfPanelDock?> onChanged,
      }) {
        // a sentinel index keeps the null ("not on its own edge") choice
        // distinct from "no selection"
        final index = choices.indexWhere((c) => c.$1 == value);
        return ListTile(
          leading: PdfIcon(icon),
          title: Text(label),
          contentPadding: const EdgeInsets.symmetric(horizontal: 24),
          trailing: PdfDropdown<int>(
            key: key,
            value: index < 0 ? null : index,
            isDense: true,
            items: [
              for (final (i, (dock, text)) in choices.indexed)
                PdfDropdownItem<int>(
                  key: ValueKey('${(key as ValueKey<String>).value}-'
                      '${dock?.name ?? 'attached'}'),
                  value: i,
                  label: text,
                ),
            ],
            onChanged: (i) => onChanged(choices[i].$1),
          ),
        );
      }

      return AlertDialog(
        title: Text(l10n.tbToolbarLayout),
        contentPadding: const EdgeInsets.only(top: 8),
        content: SizedBox(
          width: 440,
          child: ListenableBuilder(
            listenable: preferences,
            builder: (context, _) => SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ListTile(
                    leading: const PdfIcon(Icons.view_quilt_outlined),
                    title: Text(l10n.tbToolbarMode),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                    trailing: PdfDropdown<bool>(
                      key: const ValueKey('pdf-layout-mode'),
                      value: preferences.toolbarFloating,
                      isDense: true,
                      items: [
                        PdfDropdownItem<bool>(
                          key: const ValueKey('pdf-layout-mode-docked'),
                          value: false,
                          label: l10n.tbToolbarDocked,
                        ),
                        PdfDropdownItem<bool>(
                          key: const ValueKey('pdf-layout-mode-floating'),
                          value: true,
                          label: l10n.tbToolbarFloating,
                        ),
                      ],
                      onChanged: (value) => preferences.toolbarFloating = value,
                    ),
                  ),
                  // the floating layout shows one group at a time, so only
                  // the docked toolbars have rows to pack
                  if (!preferences.toolbarFloating)
                    SwitchListTile(
                      key: const ValueKey('pdf-layout-pack'),
                      secondary: const PdfIcon(Icons.view_compact_outlined),
                      title: Text(l10n.tbPackToolbars),
                      subtitle: Text(l10n.tbPackToolbarsHint),
                      contentPadding:
                          const EdgeInsets.symmetric(horizontal: 24),
                      value: preferences.toolbarPackTightly,
                      onChanged: (value) =>
                          preferences.toolbarPackTightly = value,
                    ),
                  if (!preferences.toolbarFloating)
                    SwitchListTile(
                      key: const ValueKey('pdf-layout-main-in-header'),
                      secondary: const PdfIcon(Icons.vertical_align_top),
                      title: Text(l10n.tbMainInHeader),
                      subtitle: Text(l10n.tbMainInHeaderHint),
                      contentPadding:
                          const EdgeInsets.symmetric(horizontal: 24),
                      value: preferences.toolbarMainInHeader,
                      onChanged: (value) =>
                          preferences.toolbarMainInHeader = value,
                    ),
                  if (!preferences.toolbarFloating)
                    SwitchListTile(
                      key: const ValueKey('pdf-layout-show-names'),
                      secondary: const PdfIcon(Icons.label_outline),
                      title: Text(l10n.tbShowToolbarNames),
                      subtitle: Text(l10n.tbShowToolbarNamesHint),
                      contentPadding:
                          const EdgeInsets.symmetric(horizontal: 24),
                      value: preferences.toolbarShowNames,
                      onChanged: (value) =>
                          preferences.toolbarShowNames = value,
                    ),
                  ListTile(
                    key: const ValueKey('pdf-layout-customize'),
                    leading: const PdfIcon(Icons.drag_indicator),
                    title: Text(l10n.tbCustomizeToolbars),
                    subtitle: Text(l10n.tbCustomizeToolbarsHint),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                    onTap: () {
                      preferences.toolbarCustomizing = true;
                      Navigator.of(context).pop();
                    },
                  ),
                  picker(
                    key: const ValueKey('pdf-layout-main'),
                    icon: Icons.build_outlined,
                    label: l10n.tbToolbarLayoutMain,
                    choices: edges,
                    value: preferences.toolbarDock,
                    onChanged: (dock) {
                      if (dock != null) preferences.toolbarDock = dock;
                    },
                  ),
                  // docked, the style controls always have a bar of their
                  // own - the properties bar - and only its edge is a choice
                  if (preferences.toolbarFloating)
                    section(l10n.tbToolbarLayoutStyle,
                        hint: l10n.tbToolbarLayoutStyleHint)
                  else
                    section(l10n.propPropertiesTitle,
                        hint: l10n.tbToolbarLayoutPropertiesHint),
                  picker(
                    key: const ValueKey('pdf-layout-style'),
                    icon: Icons.palette_outlined,
                    label: preferences.toolbarFloating
                        ? l10n.tbStyle
                        : l10n.propPropertiesTitle,
                    choices: [
                      (
                        null,
                        preferences.toolbarFloating
                            ? l10n.tbStyleInToolBars
                            : l10n.tbDockWithMainToolbar,
                      ),
                      ...edges,
                    ],
                    value: preferences.styleBarDock,
                    onChanged: (dock) => preferences.styleBarDock = dock,
                  ),
                  if (bars.isNotEmpty) ...[
                    // the open-on-pick behaviour is the floating layout's;
                    // docked, every tool bar is always shown
                    section(l10n.tbToolbarLayoutToolBars,
                        hint: preferences.toolbarFloating
                            ? l10n.tbToolbarLayoutToolBarsHint
                            : null),
                    for (final (kind, group) in bars)
                      picker(
                        key: ValueKey('pdf-layout-bar-${kind.name}'),
                        icon: group.icon,
                        label: group.label(context),
                        choices: [
                          (null, l10n.tbDockWithMainToolbar),
                          ...edges,
                        ],
                        value: preferences.toolStripDock(kind),
                        onChanged: (dock) =>
                            preferences.setToolStripDock(kind, dock),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            key: const ValueKey('pdf-layout-reset'),
            onPressed: preferences.resetToolbarLayout,
            child: Text(l10n.tbToolbarLayoutReset),
          ),
          PdfDialogSubmit.action(
            onSubmit: () => Navigator.of(context).pop(),
            child: TextButton(
              key: const ValueKey('pdf-layout-done'),
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l10n.done),
            ),
          ),
        ],
      );
    },
  );
}

/// Lays the toolbar's per-edge bar groups out over the viewer
/// ([PdfEditingToolbar.overlay]): the top and bottom groups span the width
/// and claim their height first, then the side groups are centred in the band
/// between them - so a side rail can never run underneath a horizontal bar.
class _ToolbarEdgesLayout extends MultiChildLayoutDelegate {
  _ToolbarEdgesLayout();

  @override
  void performLayout(Size size) {
    var top = 0.0;
    var bottom = 0.0;
    if (hasChild(PdfPanelDock.top)) {
      top = layoutChild(
        PdfPanelDock.top,
        BoxConstraints.tightFor(width: size.width)
            .copyWith(maxHeight: size.height / 2),
      ).height;
      positionChild(PdfPanelDock.top, Offset.zero);
    }
    if (hasChild(PdfPanelDock.bottom)) {
      bottom = layoutChild(
        PdfPanelDock.bottom,
        BoxConstraints.tightFor(width: size.width)
            .copyWith(maxHeight: size.height - top),
      ).height;
      positionChild(PdfPanelDock.bottom, Offset(0, size.height - bottom));
    }
    final band = (size.height - top - bottom).clamp(0.0, size.height);
    final side = BoxConstraints(
      minHeight: band,
      maxHeight: band,
      maxWidth: size.width / 2,
    );
    if (hasChild(PdfPanelDock.left)) {
      layoutChild(PdfPanelDock.left, side);
      positionChild(PdfPanelDock.left, Offset(0, top));
    }
    if (hasChild(PdfPanelDock.right)) {
      final width = layoutChild(PdfPanelDock.right, side).width;
      positionChild(PdfPanelDock.right, Offset(size.width - width, top));
    }
  }

  @override
  bool shouldRelayout(_ToolbarEdgesLayout oldDelegate) => false;
}

/// A ready-made toolbar for [PdfEditingController].
///
/// The bar is organised as a **dock** with a compact Hand / Select navigation
/// cluster followed by the editing tool *groups* - Markup, Draw, Shapes,
/// Insert, Measure and Edit - and the global undo/redo, flatten and save
/// actions. Tapping an editing group raises a **contextual strip** above the
/// dock: the group's tools on the left and the active tool's live settings
/// (colour, stroke, opacity, font, scale…) on the right, so each tool shows
/// only the settings it supports. Selecting an annotation or a page element
/// raises its own strip with the actions and restyle controls that apply to
/// it.
///
/// Every bar can move. [dock] picks the main toolbar's edge; with [overlay]
/// each group's tool bar can be docked to an edge of its own
/// ([toolStripDocks]), where it stays as a persistent palette, and
/// [styleBarDock] moves the style controls into one style bar that serves the
/// selection and every tool from the same place. The `on…Dock` callbacks give
/// each bar a grip: drag it onto an edge, or click it for a placement menu.
/// [showPdfToolbarLayoutDialog] offers the same choices as settings.
///
/// On narrow (phone) widths the dock collapses to an active-tool switcher, a
/// quick-colour row and a *Tools* handle. The switcher recalls recently used
/// tools and clears back to Hand mode; the handle opens a bottom sheet with
/// group tabs, a tool grid and the active tool's settings.
///
/// Place it in a Scaffold's `bottomNavigationBar` or as the bottom child
/// of a Column - it sizes to its content. Apps wanting different chrome
/// can skip this widget entirely and drive the controller from their own
/// UI, or add focused host actions with [leading] and [trailing].
class PdfEditingToolbar extends StatefulWidget {
  const PdfEditingToolbar({
    super.key,
    required this.controller,
    required this.viewerController,
    this.onSave,
    this.textPrompt = pdfPresentTextPrompt,
    this.styledTextPrompt = pdfPresentStyledTextPrompt,
    this.imagePicker,
    this.formImagePicker,
    this.onExportSelectedContentImage,
    this.fontPicker,
    this.onExportCustomStamps,
    this.onImportCustomStamps,
    this.onAnnotationLibraryPressed,
    this.onFindToRedact,
    this.palette = defaultPalette,
    this.tools,
    this.groups,
    this.toolGroups = pdfToolGroups,
    this.toolShortcuts = pdfEditToolShortcuts,
    this.showMarkup = true,
    this.showUndoRedo = true,
    this.showColor = true,
    this.showStyle = true,
    this.showFlatten = true,
    this.showColorProcessing = true,
    this.showAnnotationLibrary = true,
    this.dock = PdfPanelDock.bottom,
    this.onDock,
    this.toolStripDocks = const {},
    this.onToolStripDock,
    this.styleBarDock,
    this.onStyleBarDock,
    this.overlay = false,
    this.packToolbars = false,
    this.mainInHeader = false,
    this.mainToolbarOnly = false,
    this.showNames = true,
    this.showGrips = true,
    this.onDoneCustomizing,
    this.layoutPreferences,
    this.toolStripOrder = const [],
    this.onToolStripOrder,
    this.body,
    this.onFloatingChanged,
    this.compact,
    this.cardAlignment = Alignment.center,
    this.leading = const [],
    this.trailing = const [],
  });

  final PdfEditingController controller;

  /// The viewer the markup buttons read the text selection from.
  final PdfViewerController viewerController;

  /// Receives the current revision's bytes when the save button is
  /// pressed; the button is hidden when null. Writing the bytes somewhere
  /// is the app's job.
  final void Function(Uint8List bytes)? onSave;

  /// How the edit-text button asks for replacement text. Defaults to
  /// [pdfPresentTextPrompt], which asks the nearest [PdfEditorPresenter].
  final PdfTextPrompt textPrompt;

  /// How the "Edit text & style" button asks for replacement text plus
  /// rich-text overrides (colour, size, bold, italic). Defaults to
  /// [pdfPresentStyledTextPrompt], which asks the nearest
  /// [PdfEditorPresenter].
  final PdfStyledTextPrompt styledTextPrompt;

  /// How the image tool ([PdfEditTool.image]) sources a picture to insert,
  /// and how selected page-content images are replaced from the element
  /// strip. Typically a file picker returning PNG or JPEG bytes.
  ///
  /// When null the image tool is dropped from the Insert group (rather than
  /// left as a button that no-ops) and the element strip's replace-image
  /// action is hidden. See [PdfViewer.imagePicker].
  final PdfImagePicker? imagePicker;

  /// How the selected push-button field's toolbar action obtains an image.
  /// PNG and JPEG bytes are accepted. When null, the action is disabled.
  final PdfFormImagePicker? formImagePicker;

  /// How selected page-content images are exported from the element strip.
  /// When null, the Save image button is hidden.
  final PdfSelectedContentImageHandler? onExportSelectedContentImage;

  /// How the font menu's "Load font…" entry obtains a custom `.ttf`/`.otf`
  /// file. When null, only the standard families and bundled fonts are
  /// offered (no custom loading).
  final PdfFontPicker? fontPicker;

  /// Host-provided export for the Manage Stamps dialog.
  final PdfStampExportCallback? onExportCustomStamps;

  /// Host-provided import for the Manage Stamps dialog.
  final PdfStampImportCallback? onImportCustomStamps;

  /// Opens or toggles the host's annotation-library panel. The stock
  /// [PdfEditorView] supplies this to toggle its dockable panel. When null,
  /// the toolbar falls back to the legacy modal library dialog so standalone
  /// toolbars keep a working entry point.
  final VoidCallback? onAnnotationLibraryPressed;

  /// Opens the host's search panel with its find-to-redact controls
  /// expanded (#1160). When non-null, the redact tool's strip shows a "Find
  /// text to redact" button beside "Apply redactions"; the stock
  /// [PdfEditorView] supplies it wherever its search results panel exists.
  final VoidCallback? onFindToRedact;

  /// The colors offered for new annotations.
  final List<Color> palette;

  /// Shortcut labels to show in tooltips. Keep this in sync with
  /// [PdfViewer.toolShortcuts] when rebinding keys in the stock editor UI.
  /// Tools omitted from the map show no shortcut label.
  final Map<PdfEditTool, PdfToolShortcut> toolShortcuts;

  /// The tools to expose, null meaning all of them. A group disappears
  /// from the dock when none of its tools are in the set. Sub-controls
  /// tied to an armed tool (the form field-type menu, signature redraw)
  /// follow their tool. Hiding a tool doesn't disable it - it can still
  /// be armed through the controller.
  final Set<PdfEditTool>? tools;

  /// The tool *types* (dock groups) to expose, null meaning all of them.
  /// A group not in the set vanishes from the dock entirely - this is the
  /// way to disable a whole tool type (Measure, Markup, Draw…) without
  /// enumerating each of its tools in [tools].
  ///
  /// Combines with [tools] and [showMarkup]: a group shows only when it
  /// is in this set (when given), is not emptied by [tools], and - for
  /// Markup - [showMarkup] is true. Hiding a group only hides its UI; its
  /// tools can still be armed through the controller.
  final Set<PdfEditToolGroup>? groups;

  /// The tool groups, in dock order. Defaults to the stock seven
  /// ([pdfToolGroups]); pass a reordered or trimmed copy, or add groups of
  /// your own whose entries can be stock tools, markup kinds or
  /// [PdfToolEntry.command]s. [groups], [tools] and [showMarkup] still
  /// filter it, by each group's [PdfToolGroup.kind].
  final List<PdfToolGroup> toolGroups;

  /// Whether text markup actions (highlight, underline, strike out,
  /// squiggly - they act on the viewer's text selection) are shown. A
  /// convenience for the common case; equivalent to dropping
  /// [PdfEditToolGroup.markup] from [groups]. The Draw group's freehand
  /// Highlight tool is controlled by [PdfEditTool.highlight].
  final bool showMarkup;

  /// Whether the undo/redo buttons are shown. The viewer's ⌘Z/⇧⌘Z
  /// shortcuts work either way.
  final bool showUndoRedo;

  /// Whether the colour controls - the palette swatches, the "More
  /// colours…" picker, the eyedropper, and the text-box fill/border colour
  /// rows in the style popup - are shown. Split from [showStyle] so a
  /// colour-locked session can hide the colour changer while leaving
  /// stroke/opacity/font editable.
  final bool showColor;

  /// Whether the style popup (the stroke/opacity/font controls) is
  /// shown. Independent of [showColor]: the popup can show its sliders
  /// and font controls with its colour rows hidden.
  final bool showStyle;

  /// Whether the document-wide annotation and form-field flatten button is
  /// shown.
  final bool showFlatten;

  /// Whether the Edit group includes the colour-processing action.
  final bool showColorProcessing;

  /// Whether the Insert strip includes the reusable annotation library.
  final bool showAnnotationLibrary;

  /// The edge this toolbar is docked to.
  ///
  /// Left and right docks render the primary controls as a vertical rail,
  /// with any contextual strip opening inward. Top and bottom docks retain
  /// the standard horizontal layout. Compact/mobile mode remains horizontal.
  final PdfPanelDock dock;

  /// Moves the main toolbar to another edge. When set, the dock leads with a
  /// grip: drag it onto an edge drop zone (inside a shell that shows them),
  /// or click it for a placement menu. Null shows no grip.
  final ValueChanged<PdfPanelDock>? onDock;

  /// Tool bars docked to an edge of their own, by group ([PdfToolGroup.kind]).
  ///
  /// A group absent here rides with the main toolbar: its bar opens beside
  /// the dock while the group is picked, as it always has. A docked group's
  /// bar instead stays on its edge whether or not the group is open - a
  /// persistent palette, as docked toolbars are in desktop PDF editors - and
  /// shows its tool's settings while one of its tools is armed.
  ///
  /// Placing bars on several edges needs the whole viewer area, so this only
  /// applies with [overlay]; a standalone toolbar keeps every bar beside its
  /// dock.
  final Map<PdfEditToolGroup, PdfPanelDock> toolStripDocks;

  /// Docks a group's tool bar to an edge, or (null) returns it to the main
  /// toolbar. When set, each tool bar leads with a grip and a placement
  /// menu. See [PdfEditingPreferences.setToolStripDock].
  final void Function(PdfEditToolGroup group, PdfPanelDock? dock)?
      onToolStripDock;

  /// Where the style controls live.
  ///
  /// Null (the default) keeps them inside each tool bar and the selection
  /// bar, after the tools and the tool's own options. An edge moves them into
  /// one **style bar** of their own: colour, stroke, opacity and the style
  /// popup for whatever is being worked on - the selected annotations first,
  /// otherwise the armed tool - always in the same place. The bar hides while
  /// nothing restyles. Without [overlay] the bar sits beside the dock
  /// whatever the edge. See [PdfEditingPreferences.styleBarDock].
  final PdfPanelDock? styleBarDock;

  /// Moves the style controls: an edge for the style bar, or null to put
  /// them back inside the tool bars. When set, the style bar leads with a
  /// grip and a placement menu, and each tool bar's menu offers the bar.
  final ValueChanged<PdfPanelDock?>? onStyleBarDock;

  /// Whether the toolbar fills the area it is given and lays its bars out on
  /// several of its edges ([dock], [toolStripDocks], [styleBarDock]). The gaps
  /// between bars let pointer events through, so a host stacks the toolbar
  /// over its viewer. False (the default) sizes the toolbar to its content
  /// with every bar beside the dock - the standalone layout.
  final bool overlay;

  /// Docked only: packs each edge's toolbars **first-fit** - a toolbar goes
  /// into the first row (or rail column) with room for it, so a shorter one
  /// back-fills the gap a longer one left when it wrapped (at 800px, Edit
  /// joins Shapes' row and the area is a row shorter). False (the default)
  /// keeps them strictly in order, wrapping to a new row like text. See
  /// [PdfEditingPreferences.toolbarPackTightly].
  final bool packToolbars;

  /// Docked only: leaves the main toolbar (undo/redo, Hand/Select) out of
  /// the toolbar area because the host shows it elsewhere - the editor's
  /// header, through a second toolbar built with [mainToolbarOnly]. The
  /// group toolbars and the properties bar stay where they are.
  final bool mainInHeader;

  /// Builds only the main toolbar - its grip, undo/redo and Hand/Select -
  /// as one compact row with no surface of its own, for a host to place in
  /// a header (see [mainInHeader]).
  final bool mainToolbarOnly;

  /// Docked only: whether each group's toolbar shows the group's name
  /// (MARKUP, DRAW…) after its grip. The name is always in the grip's tooltip
  /// and placement menu. See [PdfEditingPreferences.toolbarShowNames].
  final bool showNames;

  /// Whether the bars show their grips - drag one to another edge or onto
  /// another toolbar, click it for the placement menu. A host hides them
  /// outside a "customize toolbars" mode so the bars are just their tools
  /// (see [PdfEditingPreferences.toolbarCustomizing]). True (the default)
  /// always shows them.
  final bool showGrips;

  /// Ends the customize mode: when set and [showGrips] is on, the main
  /// toolbar ends with a Done button that calls it.
  final VoidCallback? onDoneCustomizing;

  /// When provided by the editor shell, secondary-clicking a desktop
  /// toolbar opens the same layout and customize options as View options.
  /// Changes use the shell's existing persisted preferences. A standalone
  /// host that manages its own layout can leave this null.
  final PdfEditingPreferences? layoutPreferences;

  /// The group toolbars' order, as arranged ([onToolStripOrder]); groups
  /// missing from it keep their stock place after the listed ones.
  final List<PdfEditToolGroup> toolStripOrder;

  /// Reorders the group toolbars: dropping a toolbar's grip on another
  /// toolbar puts it before or after that one (and on its edge), and each
  /// grip's menu moves its toolbar one place earlier or later. Called with
  /// the whole new order. Null leaves the order fixed.
  final ValueChanged<List<PdfEditToolGroup>>? onToolStripOrder;

  /// Docks the toolbar: when set, the toolbar lays [body] (the panels and
  /// the page viewer) out with its bars as solid bands along the edges around
  /// it, taking layout space the way docked toolbars do in desktop PDF
  /// editors, instead of floating over the page.
  ///
  /// Docked, the open group's tools join the main toolbar's own band (so it
  /// never changes size), a group in [toolStripDocks] gets a band or rail of
  /// its own, and one **properties bar** - always present, on [styleBarDock]
  /// or else beside the main toolbar - shows the selection's actions, the
  /// armed tool's options and its style. Null keeps the floating layout.
  final Widget? body;

  /// Switches between docked ([body]) and floating bars from the main
  /// toolbar's placement menu. Null leaves the choice out of the menu.
  final ValueChanged<bool>? onFloatingChanged;

  /// Overrides the width-based compact/mobile layout decision.
  ///
  /// Drop-in shells set this from the whole window width so docked panels
  /// cannot accidentally turn a desktop toolbar into the phone bar by
  /// narrowing only the viewer region. Null keeps the standalone toolbar's
  /// automatic behavior.
  final bool? compact;

  /// Alignment of the floating desktop cards within the width supplied by
  /// the host. The drop-in editor uses this when the toolbar is docked to the
  /// left or right edge. Compact/mobile mode ignores it.
  final AlignmentGeometry cardAlignment;

  /// Custom widgets shown before the stock dock controls. Builders run
  /// inside the toolbar's listenable rebuild, so they can reflect
  /// [controller] or [viewerController] state directly.
  final List<PdfEditingToolbarWidgetBuilder> leading;

  /// Custom widgets shown after the stock dock controls.
  ///
  /// Prefer compact controls such as [IconButton]s or popup buttons so
  /// they fit naturally in the dock's row.
  final List<PdfEditingToolbarWidgetBuilder> trailing;

  static const defaultPalette = [
    Color(0xFFE53935), // red
    Color(0xFFFFD100), // marker yellow
    Color(0xFF43A047), // green
    Color(0xFF1E88E5), // blue
    Color(0xFF000000), // black
  ];

  /// Below this width the dock collapses to a solid bar and tools move
  /// into a bottom sheet. Above it, the desktop dock + contextual strip
  /// show as floating cards. Hosts can read this to decide whether to
  /// dock the toolbar (below this width it's a solid bar, so floating it
  /// over the page would hide content) or let it float.
  ///
  /// The shells' one compact breakpoint, [pdfShellCompactWidth] (700 -
  /// it was 600 before 5.5, a separate value from the header's). A
  /// [PdfEditorThemeData.compactWidth] token moves it per editor.
  static const mobileBreakpoint = pdfShellCompactWidth;

  @override
  State<PdfEditingToolbar> createState() => _PdfEditingToolbarState();
}

/// One entry in a tool group - either an armable [PdfEditTool] or an armable
/// text-markup tool ([PdfMarkupKind]).
/// The dock's group/entry model and the group table itself live in
/// [editing_tool_catalog.dart] so a command palette (or any other host
/// surface) enumerates exactly the tools this dock shows.
typedef _GroupTool = PdfToolEntry;
typedef _ToolGroup = PdfToolGroup;

typedef _ToolChoice = ({PdfEditTool? tool, PdfMarkupKind? markup});

/// The page-content text actions behind the mobile dock's overflow menu.
enum _ElementTextAction { reflow, convertToFreeText }

enum _SelectedFormOverflowAction {
  edit,
  rename,
  style,
  typeText,
  typeCheckBox,
  typeButton,
  typeRadio,
  typeCombo,
  typeList,
  typeSignature,
  options,
  addRadio,
  delete,
  flatten,
}

class _PdfEditingToolbarState extends State<PdfEditingToolbar> {
  static const _mobileRecentToolLimit = 4;
  static const _mobileToolSwitcherMaxWidth = 180.0;
  static const Object _clearToolMenuChoice = Object();

  PdfEditingController get controller => widget.controller;
  PdfViewerController get viewerController => widget.viewerController;

  /// The intents behind every button here. Shared with the [PdfEditorView]
  /// (or host [PdfEditorCommandsScope]) above when it drives the same
  /// controller; otherwise this toolbar owns its own and provides it to its
  /// subtree.
  PdfEditorCommands get _commands => _sharedCommands ?? _ownCommands!;
  PdfEditorCommands? _sharedCommands;
  PdfEditorCommands? _ownCommands;

  /// In-flight opacity while dragging the strip's inline slider over a
  /// selected annotation - it only restyles on release (one revision per
  /// gesture), so the thumb needs its own state meanwhile.
  double? _dragOpacity;

  bool _replacingElementImage = false;
  bool _exportingElementImage = false;

  _ToolChoice get _activeToolChoice => _commands.activeTool;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bindCommands();
  }

  @override
  void didUpdateWidget(PdfEditingToolbar oldWidget) {
    super.didUpdateWidget(oldWidget);
    _bindCommands();
  }

  @override
  void dispose() {
    _sharedCommands?.removeListener(_onCommandsChanged);
    _ownCommands
      ?..removeListener(_onCommandsChanged)
      ..dispose();
    super.dispose();
  }

  void _bindCommands() {
    final scope = PdfEditorCommands.maybeOf(context);
    final shared =
        scope != null && identical(scope.controller, widget.controller)
            ? scope
            : null;
    if (!identical(shared, _sharedCommands)) {
      _sharedCommands?.removeListener(_onCommandsChanged);
      _sharedCommands = shared?..addListener(_onCommandsChanged);
    }
    if (shared != null) {
      _ownCommands
        ?..removeListener(_onCommandsChanged)
        ..dispose();
      _ownCommands = null;
      return;
    }
    final own = _ownCommands;
    if (own == null) {
      _ownCommands = PdfEditorCommands(
        controller: widget.controller,
        viewerController: widget.viewerController,
        toolGroups: widget.toolGroups,
        tools: widget.tools,
        toolShortcuts: widget.toolShortcuts,
      )..addListener(_onCommandsChanged);
      return;
    }
    // a new controller restarts the recent tools but keeps the open group
    own
      ..controller = widget.controller
      ..viewerController = widget.viewerController
      ..toolGroups = widget.toolGroups
      ..tools = widget.tools
      ..toolShortcuts = widget.toolShortcuts;
  }

  void _onCommandsChanged() {
    if (mounted) setState(() {});
  }

  bool get _showColorProcessingAction =>
      widget.showColorProcessing &&
      (widget.tools == null ||
          widget.tools!.any((tool) => switch (tool) {
                PdfEditTool.content ||
                PdfEditTool.form ||
                PdfEditTool.redact ||
                PdfEditTool.snapshot =>
                  true,
                _ => false,
              }));

  /// The dock groups, in order. Filtered by [PdfEditingToolbar.groups],
  /// [PdfEditingToolbar.tools] and [PdfEditingToolbar.showMarkup] before
  /// display.
  List<_ToolGroup> get _groups => widget.toolGroups;

  /// The bare, localized name of a tool - shown on labelled buttons, the
  /// mobile tool tiles, and the active-tool caption.
  String _toolName(BuildContext context, PdfEditTool tool) =>
      pdfEditToolLabel(context, tool);

  /// The bare, localized name of a text-markup tool (for mobile tiles).
  String _markupName(BuildContext context, PdfMarkupKind markup) =>
      pdfMarkupLabel(context, markup);

  /// The full tooltip for a text-markup tool.
  String _markupTip(BuildContext context, PdfMarkupKind markup) =>
      pdfMarkupTooltip(context, markup);

  bool _shows(PdfEditTool tool) => widget.tools?.contains(tool) ?? true;

  bool _entryVisible(_GroupTool entry) {
    final tool = entry.tool;
    if (tool != null) {
      // The image tool can't insert anything without an [imagePicker] to
      // source the picture, so drop it from the Insert group rather than
      // show a button that silently no-ops. Wire [imagePicker] to offer it.
      if (tool == PdfEditTool.image && widget.imagePicker == null) return false;
      return _shows(tool);
    }
    if (entry.markup != null) return widget.showMarkup;
    return true;
  }

  bool _toolIsVisible(PdfEditTool tool) {
    for (final group in _visibleGroups) {
      for (final entry in group.tools) {
        if (entry.tool == tool && _entryVisible(entry)) return true;
      }
    }
    return false;
  }

  bool _toolChoiceIsVisible(_ToolChoice choice) {
    final markup = choice.markup;
    if (markup != null) {
      final group = _groupForMarkup(markup);
      return widget.showMarkup && group != null && _groupVisible(group);
    }
    final tool = choice.tool;
    return tool != null && _toolIsVisible(tool);
  }

  List<_ToolChoice> get _previousVisibleTools {
    final current = _activeToolChoice;
    return _commands.recentTools.value
        .where((choice) => choice != current && _toolChoiceIsVisible(choice))
        .take(_mobileRecentToolLimit)
        .toList(growable: false);
  }

  /// Whether [group] has any visible entry (the whole group gated by
  /// [PdfEditingToolbar.groups], markup also gated by showMarkup, tools
  /// gated by [PdfEditingToolbar.tools]).
  bool _groupVisible(_ToolGroup group) {
    final kind = group.kind;
    if (kind != null &&
        widget.groups != null &&
        !widget.groups!.contains(kind)) {
      return false;
    }
    if (kind == PdfEditToolGroup.markup) return widget.showMarkup;
    if (kind == PdfEditToolGroup.edit && _showColorProcessingAction) {
      return true;
    }
    return group.tools.any(_entryVisible);
  }

  List<_ToolGroup> get _visibleGroups {
    final visible = _groups.where(_groupVisible).toList();
    final order = widget.toolStripOrder;
    if (order.isEmpty) return visible;
    int rank(_ToolGroup group) {
      final at = group.kind == null ? -1 : order.indexOf(group.kind!);
      // listed groups first, in their order; the rest keep stock order after
      return at < 0 ? order.length + _groups.indexOf(group) : at;
    }

    // a stable sort: List.sort isn't, so sort indices by (rank, index)
    final indexed = [for (final (i, g) in visible.indexed) (rank(g), i, g)];
    indexed.sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : a.$2 - b.$2);
    return [for (final (_, _, g) in indexed) g];
  }

  /// The visible group kinds in their current order - the list a reorder
  /// rewrites.
  List<PdfEditToolGroup> get _orderedKinds => [
        for (final group in _visibleGroups)
          // Select lives in the main toolbar, not a toolbar of its own
          if (group.kind case final kind? when kind != PdfEditToolGroup.select)
            kind,
      ];

  /// Moves [group] next to [target] - before it, or after with [after] - in
  /// the toolbar order.
  void _reorderToolStrip(PdfEditToolGroup group, PdfEditToolGroup target,
      {required bool after}) {
    final onOrder = widget.onToolStripOrder;
    if (onOrder == null || group == target) return;
    final order = _orderedKinds..remove(group);
    final at = order.indexOf(target);
    if (at < 0) return;
    order.insert(after ? at + 1 : at, group);
    onOrder(order);
  }

  /// Moves [group] one place earlier ([by] -1) or later (+1) in the order.
  void _shiftToolStrip(PdfEditToolGroup group, int by) {
    final onOrder = widget.onToolStripOrder;
    if (onOrder == null) return;
    final order = _orderedKinds;
    final from = order.indexOf(group);
    final to = from + by;
    if (from < 0 || to < 0 || to >= order.length) return;
    order
      ..removeAt(from)
      ..insert(to, group);
    onOrder(order);
  }

  _ToolGroup? _groupForTool(PdfEditTool? tool) {
    if (tool == null) return null;
    for (final group in _groups) {
      for (final entry in group.tools) {
        if (entry.tool == tool) return group;
      }
    }
    return null;
  }

  _ToolGroup? _groupForMarkup(PdfMarkupKind markup) {
    for (final group in _groups) {
      for (final entry in group.tools) {
        if (entry.markup == markup) return group;
      }
    }
    return null;
  }

  /// The group of the armed tool or markup kind.
  _ToolGroup? get _armedGroup {
    final markup = controller.markupTool;
    return markup != null
        ? _groupForMarkup(markup)
        : _groupForTool(controller.tool);
  }

  /// The group whose strip is currently shown: an armed tool's group
  /// always wins, otherwise the explicitly opened group.
  _ToolGroup? get _openGroup {
    final id = _armedGroup?.id ?? _commands.openGroupId;
    for (final group in _visibleGroups) {
      if (group.id == id) return group;
    }
    return null;
  }

  // ---- actions: the shared commands -----------------------------------------

  void _chooseMarkup(PdfMarkupKind kind) => _commands.applyMarkup(kind);

  /// Sets the creation colour - and recolours the selected annotations in
  /// place when the whole selection restyles.
  void _applyColor(Color color) => _commands.applyColor(color);

  void _toggleTool(PdfEditTool value) => _commands.toggleToolNow(value);

  void _activateHandMode() => _commands.activateHandMode();

  void _activateSelectMode() => _commands.activateSelectMode();

  /// Opens [group]'s strip and, when arming is side-effect-free, arms the
  /// tool last used in it (else its default tool) - so its settings are
  /// live immediately. Re-tapping the
  /// open group collapses back to the resting Select dock.
  void _openGroupTap(_ToolGroup group) => _commands.openGroup(group);

  /// Arms a tool from a group's strip / grid, routing measure and
  /// signature tools through their prerequisite flows.
  Future<void> _armGroupTool(BuildContext context, PdfEditTool tool) =>
      _commands.toggleTool(context, tool);

  Future<void> _setScale(BuildContext context) =>
      _commands.setMeasurementScale(context);

  Future<bool> _drawSignature(BuildContext context) =>
      _commands.drawSignature(context);

  Future<void> _manageSignatures(BuildContext context) =>
      showPdfSignatureLibrary(
        context,
        signatures: controller.savedSignatures,
        activeId: controller.activeSavedSignature?.id,
        onAdd: (context) async {
          final drawing = await _captureSignature(context);
          return drawing == null ? null : controller.addSavedSignature(drawing);
        },
        onRename: (context, signature) async {
          final name = await widget.textPrompt(
            context,
            title: pdfL10n(context).signatureLibraryRenameTitle,
            initial: signature.name,
            multiline: false,
          );
          if (name == null ||
              !controller.renameSavedSignature(signature, name)) {
            return null;
          }
          return controller.savedSignatures
              .firstWhere((entry) => entry.id == signature.id);
        },
        onRedraw: (context, signature) async {
          final drawing = await _captureSignature(
            context,
            initial: signature.signature,
          );
          if (drawing == null ||
              !controller.redrawSavedSignature(signature, drawing)) {
            return null;
          }
          return controller.savedSignatures
              .firstWhere((entry) => entry.id == signature.id);
        },
        onSelect: controller.selectSavedSignature,
        onDelete: controller.removeSavedSignature,
      );

  Future<PdfInkSignature?> _captureSignature(
    BuildContext context, {
    PdfInkSignature? initial,
  }) =>
      PdfEditorPresenter.of(context).signature(
        context,
        PdfSignatureRequest(
          initialColor: initial == null
              ? controller.color
              : Color(0xFF000000 | initial.color),
          initialStrokeWidth:
              initial?.strokeWidth ?? controller.preferences.strokeWidth,
          pickColor: (context, color) => pickEditingColor(
            context,
            controller,
            initial: color,
            fromPage: false,
          ),
        ),
      );

  Future<void> _manageAnnotationLibrary(BuildContext context) async {
    final toggle = widget.onAnnotationLibraryPressed;
    if (toggle != null) {
      toggle();
      return;
    }
    await showPdfAnnotationLibrary(
      context,
      controller: controller,
      pageIndex: viewerController.currentPage,
      imagePicker: widget.imagePicker,
      onExportStamps: widget.onExportCustomStamps,
      onImportStamps: widget.onImportCustomStamps,
    );
  }

  void _armStampToolForMenu() => _commands.armStampTool();

  Future<void> _manageStamps(BuildContext context) => showPdfStampPicker(
        context,
        controller: controller,
        imagePicker: widget.imagePicker,
        onExportStamps: widget.onExportCustomStamps,
        onImportStamps: widget.onImportCustomStamps,
      );

  Future<void> _editElementText(BuildContext context) async {
    final initial = controller.selectedElementEditText;
    if (initial == null) return;
    final text = await widget.textPrompt(
      context,
      title: pdfL10n(context).tbReplaceText,
      initial: initial,
      multiline: false,
    );
    if (text == null || text.isEmpty || text == initial) return;
    // bundled fallbacks let composite (/Type0) edits draw characters the
    // document's own (possibly subsetted) font lacks
    final fallbacks = await loadFallbackFonts();
    controller.replaceSelectedElementText(text, fallbackFonts: fallbacks);
  }

  Future<void> _editElementTextStyle(BuildContext context) async {
    final initial = controller.selectedElementEditText;
    if (initial == null) return;
    final result = await widget.styledTextPrompt(
      context,
      initial: initial,
      palette: widget.palette,
      pickFont: _pickStyledFont,
    );
    if (result == null) return;
    if (result.text.isEmpty ||
        (result.text == initial && result.style.isEmpty)) {
      return;
    }
    // bundled fallbacks let composite (/Type0) edits draw characters the
    // document's own (possibly subsetted) font lacks
    final fallbacks = await loadFallbackFonts();
    controller.replaceStyledSelectedElementText(result.text, result.style,
        fallbackFonts: fallbacks);
  }

  /// Opens the editor's normal font menu (the same one the tune popup and
  /// properties panel use) for the styled-text dialog, returning the chosen
  /// font without touching the controller's own default.
  Future<PdfTextFont?> _pickStyledFont(BuildContext context) async {
    PdfTextFont? chosen;
    await showPdfFontMenu(
      context: context,
      controller: controller,
      fontPicker: widget.fontPicker,
      onSelected: (font) => chosen = font,
    );
    return chosen;
  }

  Future<void> _reflowElementText(BuildContext context) async {
    final element = controller.selectedElement;
    if (element == null) return;
    final text = await widget.textPrompt(
      context,
      title: pdfL10n(context).tbReflowParagraph,
      initial: element.text ?? '',
      multiline: true,
    );
    if (text == null || text == element.text) return;
    final reflowed = controller.reflowSelectedElementText(text);
    if (!reflowed && context.mounted) {
      PdfEditorPresenter.of(context).notice(
          context,
          PdfEditorNotice(pdfL10n(context).tbReflowFailed,
              kind: PdfNoticeKind.error));
    }
  }

  Future<void> _replaceElementImage(BuildContext context) async {
    final picker = widget.imagePicker;
    if (picker == null || _replacingElementImage) return;
    setState(() => _replacingElementImage = true);
    try {
      final bytes = await picker(context);
      if (bytes == null) return;
      final replaced = await controller.replaceSelectedElementImageAsync(bytes);
      if (!replaced && context.mounted) {
        PdfEditorPresenter.of(context).notice(
            context,
            PdfEditorNotice(pdfL10n(context).tbReplaceImageFailed,
                kind: PdfNoticeKind.error));
      }
    } finally {
      if (mounted) setState(() => _replacingElementImage = false);
    }
  }

  Future<void> _exportElementImage(BuildContext context) async {
    final handler = widget.onExportSelectedContentImage;
    if (handler == null || _exportingElementImage) return;
    setState(() => _exportingElementImage = true);
    try {
      final image = await controller.exportSelectedElementImage();
      if (!context.mounted || image == null) return;
      await handler(context, image);
    } finally {
      if (mounted) setState(() => _exportingElementImage = false);
    }
  }

  void _flatten(BuildContext context) => _commands.flatten(context);

  void _flattenForm(BuildContext context) =>
      _commands.flattenFormFields(context);

  /// The selected radio widget's on-state. A field can have several widget
  /// dictionaries, so the field name alone is not enough to identify which
  /// option the toolbar should choose.
  String? _selectedRadioState(PdfFormField field) {
    final selected = controller.selectedAnnotation;
    if (selected == null) return null;
    for (var i = 0; i < field.widgets.length; i++) {
      if (identical(field.widgets[i], selected.dict)) {
        return field.widgetOnState(i);
      }
    }
    return null;
  }

  /// Runs the selected field's value action from the contextual toolbar.
  /// Selection is deliberately separate from activation: a right-click only
  /// selects, then this explicit control edits/toggles/chooses the value.
  Future<void> _editSelectedFormField(BuildContext context) async {
    final name = controller.selectedWidgetFieldName;
    if (name == null) return;
    final field = controller.acroForm?.fieldNamed(name);
    if (field == null || field.isReadOnly) return;
    switch (field.type) {
      case PdfFieldType.text:
        final value = await widget.textPrompt(
          context,
          title: pdfL10n(context).tbFieldValue,
          initial: field.isPassword ? '' : field.value ?? '',
          multiline: field.isMultiline,
        );
        if (value != null) controller.setFormFieldText(name, value);
      case PdfFieldType.checkBox:
        controller.toggleFormCheckBox(name);
      case PdfFieldType.radioGroup:
        final state = _selectedRadioState(field);
        if (state != null) controller.setFormRadioValue(name, state);
      case PdfFieldType.comboBox || PdfFieldType.listBox:
        if (field.options.isEmpty) return;
        final overlay =
            Overlay.of(context).context.findRenderObject()! as RenderBox;
        final toolbar = context.findRenderObject();
        final anchor = toolbar is RenderBox && toolbar.attached
            ? toolbar.localToGlobal(Offset(toolbar.size.width / 2, 0))
            : overlay.localToGlobal(overlay.size.center(Offset.zero));
        final values = await PdfEditorPresenter.of(context).formChoice(
          context,
          PdfFormChoiceRequest(
            fieldName: name,
            options: field.options,
            anchor: anchor & Size.zero,
            multiSelect: field.isMultiSelect,
            selected: field.values.toSet(),
            compact: false,
            optionKeyPrefix: 'pdf-selected-form-option-',
          ),
        );
        if (values != null) pdfApplyFormChoice(controller, name, values);
      case PdfFieldType.pushButton:
        final picker = widget.formImagePicker;
        if (picker == null) return;
        final bytes = await picker(context, field);
        if (bytes != null) {
          await controller.setFormButtonImageAsync(name, bytes);
        }
      case PdfFieldType.signature || PdfFieldType.unknown:
        return;
    }
  }

  Future<void> _renameSelectedFormField(BuildContext context) async {
    final name = controller.selectedWidgetFieldName;
    if (name == null) return;
    final renamed = await widget.textPrompt(
      context,
      title: pdfL10n(context).tbFieldName,
      initial: name,
    );
    if (renamed == null || renamed.isEmpty || renamed == name) return;
    controller.renameFormField(name, renamed);
  }

  ({IconData icon, String tooltip, bool enabled}) _selectedFormEditAction(
      PdfFormField field) {
    final enabled = !field.isReadOnly;
    return switch (field.type) {
      PdfFieldType.text => (
          icon: Icons.edit_outlined,
          tooltip: 'Edit field value',
          enabled: enabled
        ),
      PdfFieldType.checkBox => (
          icon: field.isChecked
              ? Icons.check_box_outline_blank
              : Icons.check_box_outlined,
          tooltip: field.isChecked ? 'Clear check' : 'Check field',
          enabled: enabled,
        ),
      PdfFieldType.radioGroup => (
          icon: Icons.radio_button_checked,
          tooltip: 'Select this option',
          enabled: enabled && _selectedRadioState(field) != null,
        ),
      PdfFieldType.comboBox || PdfFieldType.listBox => (
          icon: Icons.list_alt_outlined,
          tooltip: 'Choose field value',
          enabled: enabled && field.options.isNotEmpty,
        ),
      PdfFieldType.pushButton => (
          icon: Icons.image_outlined,
          tooltip: 'Set field image',
          enabled: enabled && widget.formImagePicker != null,
        ),
      PdfFieldType.signature || PdfFieldType.unknown => (
          icon: Icons.edit_off_outlined,
          tooltip: 'This field has no editable value action',
          enabled: false,
        ),
    };
  }

  /// Direct controls for a selected field. These replace the old field
  /// context menu so right-click can remain a predictable selection gesture.
  List<Widget> _selectedFormFieldActions(BuildContext context) {
    final name = controller.selectedWidgetFieldName;
    final field = name == null ? null : controller.acroForm?.fieldNamed(name);
    if (field == null) return const [];
    final signature = controller.signatureByFieldName[name];
    if (signature != null) {
      return [_digitalSignatureDeleteButton(context, signature)];
    }
    final edit = _selectedFormEditAction(field);
    return [
      IconButton(
        key: const ValueKey('pdf-selected-form-edit'),
        icon: PdfIcon(edit.icon),
        tooltip: edit.tooltip,
        onPressed: edit.enabled ? () => _editSelectedFormField(context) : null,
      ),
      IconButton(
        key: const ValueKey('pdf-selected-form-rename'),
        icon: const PdfIcon(Icons.drive_file_rename_outline),
        tooltip: pdfL10n(context).tbRenameField,
        onPressed: () => _renameSelectedFormField(context),
      ),
      if (field.type == PdfFieldType.comboBox ||
          field.type == PdfFieldType.listBox)
        IconButton(
          key: const ValueKey('pdf-selected-form-options'),
          icon: const PdfIcon(Icons.format_list_bulleted),
          tooltip: pdfL10n(context).menuEditOptions,
          onPressed: () => showPdfFormOptionsDialog(
            context: context,
            controller: controller,
            fieldName: field.name,
          ),
        ),
      if (field.type == PdfFieldType.radioGroup)
        IconButton(
          key: const ValueKey('pdf-selected-form-add-radio'),
          icon: const PdfIcon(Icons.add_circle_outline),
          tooltip: pdfL10n(context).menuAddRadioButton,
          onPressed: () => controller.addFormRadioButton(field.name),
        ),
      PdfSelectedFormFieldTypeMenu(
        controller: controller,
        buttonKey: const ValueKey('pdf-selected-form-field-type'),
        itemKeyPrefix: 'pdf-selected-form-type',
      ),
      IconButton(
        key: const ValueKey('pdf-selected-form-delete'),
        icon: const PdfIcon(Icons.delete_outline),
        tooltip: pdfL10n(context).tbDeleteField,
        onPressed: controller.deleteSelected,
      ),
      if (widget.showFlatten)
        IconButton(
          key: const ValueKey('pdf-selected-form-flatten'),
          icon: const PdfIcon(Icons.layers_clear_outlined),
          tooltip: pdfL10n(context).tbFlattenFormBakeValues,
          onPressed: () => _flattenForm(context),
        ),
    ];
  }

  /// Compact counterpart to [_selectedFormFieldActions]. The selected field's
  /// controls live behind one toolbar button so they fit beside the fixed
  /// undo/redo and tools controls even on a 320pt-wide phone.
  List<Widget> _selectedFormFieldMobileActions(BuildContext context) {
    final name = controller.selectedWidgetFieldName;
    final field = name == null ? null : controller.acroForm?.fieldNamed(name);
    if (field == null) return const [];
    final signature = controller.signatureByFieldName[name];
    if (signature != null) {
      return [_digitalSignatureDeleteButton(context, signature)];
    }
    final edit = _selectedFormEditAction(field);
    return [
      PopupMenuButton<_SelectedFormOverflowAction>(
        key: const ValueKey('pdf-selected-form-more'),
        tooltip: pdfL10n(context).tbFieldActions,
        icon: const PdfIcon(Icons.dynamic_form_outlined),
        onSelected: (action) async {
          switch (action) {
            case _SelectedFormOverflowAction.edit:
              await _editSelectedFormField(context);
            case _SelectedFormOverflowAction.rename:
              await _renameSelectedFormField(context);
            case _SelectedFormOverflowAction.style:
              final overlay =
                  Overlay.of(context).context.findRenderObject()! as RenderBox;
              final toolbar = context.findRenderObject();
              final anchor = toolbar is RenderBox && toolbar.attached
                  ? toolbar.localToGlobal(Offset(toolbar.size.width / 2, 0))
                  : overlay.size.center(Offset.zero);
              await showPdfFormTextStylePopup(
                context: context,
                position: anchor,
                controller: controller,
                fontPicker: widget.fontPicker,
              );
            case _SelectedFormOverflowAction.typeText:
              controller.changeSelectedFormFieldKind(PdfFormFieldKind.text);
            case _SelectedFormOverflowAction.typeCheckBox:
              controller.changeSelectedFormFieldKind(PdfFormFieldKind.checkBox);
            case _SelectedFormOverflowAction.typeButton:
              controller
                  .changeSelectedFormFieldKind(PdfFormFieldKind.pushButton);
            case _SelectedFormOverflowAction.typeRadio:
              controller
                  .changeSelectedFormFieldKind(PdfFormFieldKind.radioGroup);
            case _SelectedFormOverflowAction.typeCombo:
              controller.changeSelectedFormFieldKind(PdfFormFieldKind.comboBox);
            case _SelectedFormOverflowAction.typeList:
              controller.changeSelectedFormFieldKind(PdfFormFieldKind.listBox);
            case _SelectedFormOverflowAction.typeSignature:
              controller
                  .changeSelectedFormFieldKind(PdfFormFieldKind.signature);
            case _SelectedFormOverflowAction.options:
              await showPdfFormOptionsDialog(
                context: context,
                controller: controller,
                fieldName: field.name,
              );
            case _SelectedFormOverflowAction.addRadio:
              controller.addFormRadioButton(field.name);
            case _SelectedFormOverflowAction.delete:
              controller.deleteSelected();
            case _SelectedFormOverflowAction.flatten:
              _flattenForm(context);
          }
        },
        itemBuilder: (context) => [
          PopupMenuItem(
            key: const ValueKey('pdf-selected-form-edit'),
            value: _SelectedFormOverflowAction.edit,
            enabled: edit.enabled,
            child: ListTile(
              dense: true,
              leading: PdfIcon(edit.icon),
              title: Text(edit.tooltip),
            ),
          ),
          PopupMenuItem(
            key: const ValueKey('pdf-selected-form-rename'),
            value: _SelectedFormOverflowAction.rename,
            child: ListTile(
              dense: true,
              leading: const PdfIcon(Icons.drive_file_rename_outline),
              title: Text(pdfL10n(context).tbRenameFieldEllipsis),
            ),
          ),
          if (controller.canStyleSelectedFormField)
            PopupMenuItem(
              key: const ValueKey('pdf-selected-form-style'),
              value: _SelectedFormOverflowAction.style,
              child: ListTile(
                dense: true,
                leading: const PdfIcon(Icons.text_format),
                title: Text(pdfL10n(context).tbTextStyleEllipsis),
              ),
            ),
          if (field.type == PdfFieldType.comboBox ||
              field.type == PdfFieldType.listBox)
            PopupMenuItem(
              key: const ValueKey('pdf-selected-form-options'),
              value: _SelectedFormOverflowAction.options,
              child: ListTile(
                dense: true,
                leading: const PdfIcon(Icons.format_list_bulleted),
                title: Text(pdfL10n(context).menuEditOptions),
              ),
            ),
          if (field.type == PdfFieldType.radioGroup)
            PopupMenuItem(
              key: const ValueKey('pdf-selected-form-add-radio'),
              value: _SelectedFormOverflowAction.addRadio,
              child: ListTile(
                dense: true,
                leading: const PdfIcon(Icons.add_circle_outline),
                title: Text(pdfL10n(context).menuAddRadioButton),
              ),
            ),
          PopupMenuItem(
            key: const ValueKey('pdf-selected-form-type-text'),
            value: _SelectedFormOverflowAction.typeText,
            enabled: field.type != PdfFieldType.text,
            child: ListTile(
              dense: true,
              leading: const PdfIcon(Icons.text_fields),
              title: Text(pdfL10n(context).tbConvertToTextField),
            ),
          ),
          PopupMenuItem(
            key: const ValueKey('pdf-selected-form-type-checkbox'),
            value: _SelectedFormOverflowAction.typeCheckBox,
            enabled: field.type != PdfFieldType.checkBox,
            child: ListTile(
              dense: true,
              leading: const PdfIcon(Icons.check_box_outlined),
              title: Text(pdfL10n(context).tbConvertToCheckBox),
            ),
          ),
          PopupMenuItem(
            key: const ValueKey('pdf-selected-form-type-button'),
            value: _SelectedFormOverflowAction.typeButton,
            enabled: field.type != PdfFieldType.pushButton,
            child: ListTile(
              dense: true,
              leading: const PdfIcon(Icons.smart_button),
              title: Text(pdfL10n(context).tbConvertToImageButton),
            ),
          ),
          for (final (action, kind, key, icon, label) in [
            (
              _SelectedFormOverflowAction.typeRadio,
              PdfFieldType.radioGroup,
              'radio',
              Icons.radio_button_checked,
              pdfL10n(context).menuConvertToRadioGroup,
            ),
            (
              _SelectedFormOverflowAction.typeCombo,
              PdfFieldType.comboBox,
              'combo',
              Icons.arrow_drop_down_circle_outlined,
              pdfL10n(context).menuConvertToComboBox,
            ),
            (
              _SelectedFormOverflowAction.typeList,
              PdfFieldType.listBox,
              'list',
              Icons.list_alt,
              pdfL10n(context).menuConvertToListBox,
            ),
            (
              _SelectedFormOverflowAction.typeSignature,
              PdfFieldType.signature,
              'signature',
              Icons.draw_outlined,
              pdfL10n(context).menuConvertToSignatureField,
            ),
          ])
            PopupMenuItem(
              key: ValueKey('pdf-selected-form-type-$key'),
              value: action,
              enabled: field.type != kind,
              child: ListTile(
                dense: true,
                leading: PdfIcon(icon),
                title: Text(label),
              ),
            ),
          PopupMenuItem(
            key: const ValueKey('pdf-selected-form-delete'),
            value: _SelectedFormOverflowAction.delete,
            child: ListTile(
              dense: true,
              leading: const PdfIcon(Icons.delete_outline),
              title: Text(pdfL10n(context).tbDeleteField),
            ),
          ),
          if (widget.showFlatten)
            PopupMenuItem(
              key: const ValueKey('pdf-selected-form-flatten'),
              value: _SelectedFormOverflowAction.flatten,
              child: ListTile(
                dense: true,
                leading: const PdfIcon(Icons.layers_clear_outlined),
                title: Text(pdfL10n(context).tbFlattenForm),
              ),
            ),
        ],
      ),
    ];
  }

  Widget _digitalSignatureDeleteButton(
    BuildContext context,
    PdfSignature signature,
  ) =>
      IconButton(
        key: const ValueKey('pdf-selected-signature-delete'),
        icon: const PdfIcon(Icons.delete_outline),
        tooltip: pdfL10n(context).sidebarDeleteSignature,
        onPressed: () async {
          if (!await pdfConfirmRemoveSignature(context, signature) ||
              !context.mounted) {
            return;
          }
          controller.removeSignature(signature);
        },
      );

  void _flattenToast(BuildContext context, String message,
          {required bool undoable}) =>
      _commands.showUndoNotice(context, message, undoable: undoable);

  Future<void> _showColorProcessing(BuildContext context) async {
    final count = await showPdfColorProcessingDialog(
      context,
      controller: controller,
      preferences: controller.preferences,
    );
    if (count == null || !context.mounted) return;
    PdfEditorPresenter.of(context).notice(
        context,
        PdfEditorNotice(pdfL10n(context).tbColorsReplaced(count),
            kind: PdfNoticeKind.success));
  }

  Future<void> _applyRedactions(BuildContext context) async {
    final asImages = ValueNotifier(false);
    final confirmed = await PdfEditorPresenter.of(context).confirm(
      context,
      PdfConfirmRequest(
        key: const ValueKey('pdf-redaction-confirm'),
        confirmKey: const ValueKey('pdf-redaction-confirm-apply'),
        title: pdfL10n(context).tbApplyRedactionsTitle,
        message: pdfL10n(context).tbApplyRedactionsMessage,
        confirmLabel: pdfL10n(context).apply,
        destructive: true,
        option: PdfConfirmOption(
          key: const ValueKey('pdf-redaction-as-images'),
          label: pdfL10n(context).tbRedactAsImages,
          detail: pdfL10n(context).tbRedactAsImagesDetail,
          value: asImages,
        ),
      ),
    );
    final images = asImages.value;
    asImages.dispose();
    if (!confirmed || !context.mounted) return;
    final burned = images
        ? await controller.applyRedactionsAsImages()
        : controller.applyRedactions();
    if (!context.mounted) return;
    _flattenToast(
      context,
      burned
          ? pdfL10n(context).tbRedactionsApplied
          : pdfL10n(context).tbNoRedactionsToApply,
      undoable: false,
    );
  }

  Future<void> _editSelectedText(BuildContext context) async {
    final annotation = controller.selectedAnnotation;
    if (annotation == null) return;
    if (annotation.subtype == 'FreeText' &&
        controller.requestEditSelectedTextInline()) {
      return;
    }
    final text = await widget.textPrompt(
      context,
      title: switch (annotation.subtype) {
        'FreeText' => pdfL10n(context).tbTextTitle,
        'Stamp' => pdfL10n(context).tbStampText,
        _ => pdfL10n(context).tbNoteTitle,
      },
      initial: controller.selectedText ?? '',
      multiline: annotation.subtype != 'Stamp',
    );
    if (text == null || text.isEmpty) return;
    controller.setSelectedText(text);
  }

  // ---- build --------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    if (widget.mainToolbarOnly) {
      final main = Material(
        key: const ValueKey('pdf-header-main-toolbar'),
        type: MaterialType.transparency,
        child: Theme(
          data: _denseTheme(Theme.of(context)),
          child: ListenableBuilder(
            listenable: Listenable.merge([controller, viewerController]),
            builder: (context, _) =>
                _onEdge(PdfPanelDock.top, () => _bare(() => _dock(context))),
          ),
        ),
      );
      final toolbar = _withLayoutMenu(context, main);
      final own = _ownCommands;
      return own == null
          ? toolbar
          : PdfEditorCommandsScope(commands: own, child: toolbar);
    }
    if (_docked) {
      final docked = Material(
        type: MaterialType.transparency,
        child: ListenableBuilder(
          listenable: Listenable.merge([controller, viewerController]),
          builder: (context, _) => _buildDocked(context),
        ),
      );
      final own = _ownCommands;
      return own == null
          ? docked
          : PdfEditorCommandsScope(commands: own, child: docked);
    }
    final toolbar = Listener(
      // a touch here (arming a tool is usually the first touch) reveals
      // the touch-only controls before the page is ever touched
      onPointerDown: (event) {
        if (event.kind == PointerDeviceKind.touch) {
          controller.noteTouchInput();
        }
      },
      // transparent so the dock + contextual strip read as floating cards
      // over the page, not a solid edge-to-edge bar; the Material is only
      // here to host ink for the swatches and chips
      child: Material(
        type: MaterialType.transparency,
        child: ListenableBuilder(
          listenable: Listenable.merge([controller, viewerController]),
          builder: (context, _) => LayoutBuilder(
            builder: (context, constraints) {
              final compact = widget.compact ??
                  (!widget.dock.isHorizontal &&
                      constraints.maxWidth < pdfCompactWidthOf(context));
              return compact
                  ? _buildMobile(context, width: constraints.maxWidth)
                  : _buildDesktop(context);
            },
          ),
        ),
      ),
    );
    // a toolbar that owns its commands offers them to its own subtree
    // (leading/trailing builders, host controls placed beside the tools)
    final own = _ownCommands;
    return own == null
        ? toolbar
        : PdfEditorCommandsScope(commands: own, child: toolbar);
  }

  /// A host [PdfCommand] placed in a group: a button that follows the
  /// command's enabled and selected state.
  Widget _commandButton(
    BuildContext context,
    PdfCommand command, {
    required bool labelled,
  }) =>
      ListenableBuilder(
        listenable: Listenable.merge([command.enabled, command.selected]),
        builder: (context, _) {
          final enabled = command.enabled.value;
          final key = ValueKey('pdf-command-${command.id}');
          if (labelled) {
            return _LabeledToolButton(
              key: key,
              iconOnly: _iconOnlyLabels,
              icon: command.icon,
              label: command.label(context),
              tooltip: command.tooltipOf(context),
              active: command.selected.value,
              onTap: enabled ? () => command.invoke(context) : null,
            );
          }
          return IconButton(
            key: key,
            icon: PdfIcon(command.icon),
            tooltip: command.tooltipOf(context),
            isSelected: command.selected.value,
            onPressed: enabled ? () => command.invoke(context) : null,
          );
        },
      );

  // ---- desktop: dock, context strip, docked tool bars, style bar ---------

  /// The edge of the bar being built. Every desktop bar is built inside
  /// [_onEdge], so the shared strip helpers lay out along the edge that bar
  /// is docked to - a tool bar on the right is a vertical rail even while the
  /// main toolbar runs along the bottom.
  PdfPanelDock _buildEdge = PdfPanelDock.bottom;

  T _onEdge<T>(PdfPanelDock edge, T Function() build) {
    final saved = _buildEdge;
    _buildEdge = edge;
    try {
      return build();
    } finally {
      _buildEdge = saved;
    }
  }

  /// A side edge stacks a bar's controls vertically; a top/bottom edge keeps
  /// the familiar row.
  Axis get _stripAxis =>
      _buildEdge.isHorizontal ? Axis.vertical : Axis.horizontal;

  /// Where a card sits across its edge: centred along the edge in overlay
  /// mode, the host's [PdfEditingToolbar.cardAlignment] otherwise.
  AlignmentGeometry get _cardAlignment => !widget.overlay
      ? widget.cardAlignment
      : switch (_buildEdge) {
          PdfPanelDock.left => Alignment.centerLeft,
          PdfPanelDock.right => Alignment.centerRight,
          PdfPanelDock.top || PdfPanelDock.bottom => Alignment.center,
        };

  /// Whether the contextual strip is a column beside a side-docked rail.
  /// Its width then comes straight off the page, so it drops its text:
  /// labelled buttons go icon-only (the tooltip keeps the name) and the
  /// wide inline controls stack.
  bool get _sideStrip => _stripAxis == Axis.vertical;

  /// Whether the labelled tool buttons (Edit's tools, Color, Flatten,
  /// Totals) drop their text for a bare icon, leaving the name to the
  /// tooltip: on a side strip, which has no width for it, and in every
  /// docked bar - there every group's toolbar is out at once, and the
  /// outlined labels alone took Edit to ~800px, a toolbar row of its own
  /// (three rows at 1280px, five at 800px with Flatten clipped off the
  /// edge). Icon-only, the docked area fits two rows from 1280px, like the
  /// icon toolbars of other desktop editors. Floating strips show one group
  /// at a time and keep the labels.
  bool get _iconOnlyLabels => _sideStrip || _docked;

  Widget _stripFlex(List<Widget> children) => Flex(
        direction: _stripAxis,
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: children,
      );

  Widget _intrinsicStrip(Widget child) => _stripAxis == Axis.horizontal
      ? IntrinsicHeight(child: child)
      : IntrinsicWidth(child: child);

  /// The floating cards' icon buttons: desktop density (40px targets,
  /// 20px glyphs) so the cards cover less of the page than Material's 48px
  /// touch default. A host [IconButtonTheme] still wins where it says
  /// otherwise.
  static final _desktopIconStyle = IconButton.styleFrom(
    visualDensity: VisualDensity.compact,
    iconSize: 20,
  );

  Widget _buildDesktop(BuildContext context) {
    final hostStyle = IconButtonTheme.of(context).style;
    return IconButtonTheme(
      data: IconButtonThemeData(
        style: hostStyle?.merge(_desktopIconStyle) ?? _desktopIconStyle,
      ),
      child: Builder(builder: _buildDesktopCards),
    );
  }

  /// The edge [group]'s tool bar is docked to, or null when it rides with the
  /// main toolbar (always null outside [PdfEditingToolbar.overlay]).
  PdfPanelDock? _toolStripDockOf(_ToolGroup group) {
    final kind = group.kind;
    if (!(widget.overlay || _docked) ||
        kind == null ||
        kind == PdfEditToolGroup.select) {
      return null;
    }
    return widget.toolStripDocks[kind];
  }

  bool get _separateStyleBar => widget.styleBarDock != null;

  /// Whether the bars dock as solid bands around [PdfEditingToolbar.body].
  bool get _docked => widget.body != null || widget.mainToolbarOnly;

  /// Set while a strip is built as the properties bar's content, so it draws
  /// no surface of its own.
  bool _bareCards = false;

  T _bare<T>(T Function() build) {
    final saved = _bareCards;
    _bareCards = true;
    try {
      return build();
    } finally {
      _bareCards = saved;
    }
  }

  /// The cross-axis extent of a docked band: the fixed height of a
  /// top/bottom bar - whatever it holds, so the page below never shifts as
  /// tools and selections change - and the minimum width of a side rail.
  static const _bandExtent = 48.0;

  /// The fixed width of a side-docked properties bar, so its rail does not
  /// change width as the selection or tool changes.
  static const _propertiesRailWidth = 228.0;

  ThemeData? _denseSource;
  ThemeData? _dense;

  /// The ambient theme at compact density, made once per ambient theme: a
  /// fresh `copyWith` on every rebuild would read as a new theme and rebuild
  /// every themed control in the bars each time a tool is armed. Keyed on
  /// equality, not identity: a host can hand down an equal but new theme on
  /// every tick (the app does, per style-slider frame), and the selected-tile
  /// style below is a closure, so a remade dense theme never compares equal
  /// to the last one (app_prefs_rebuild_test went 1,008 -> 2,423 per tick).
  ThemeData _denseTheme(ThemeData source) {
    if (!identical(source, _denseSource) && source != _denseSource) {
      _denseSource = source;
      // Tint the active tile so it stands out among the other tools.
      // A host's own selected background (its icon button theme) still wins.
      final primary = source.colorScheme.primary;
      final selected = ButtonStyle(
        shape: const WidgetStatePropertyAll(RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(5)))),
        // a 38px tile rather than 40 (the glyph keeps its 24px): two pixels
        // a button is what lets the docked toolbars fit two rows at 1280px
        // instead of three. An M3 icon button ignores the theme's density
        // and holds a 40px minimum of its own, so the minimum goes too.
        padding: const WidgetStatePropertyAll(EdgeInsets.all(7)),
        minimumSize: const WidgetStatePropertyAll(Size.square(38)),
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) &&
                  !states.contains(WidgetState.disabled)
              ? primary.withValues(alpha: 0.15)
              : null,
        ),
      );
      final hostStyle = source.iconButtonTheme.style;
      // the densest standard setting: 32px buttons, as desktop editors'
      // docked toolbars have
      _dense = source.copyWith(
        visualDensity: const VisualDensity(
          horizontal: VisualDensity.minimumDensity,
          vertical: VisualDensity.minimumDensity,
        ),
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        iconButtonTheme: IconButtonThemeData(
          style: hostStyle == null ? selected : hostStyle.merge(selected),
        ),
      );
    }
    return _dense!;
  }

  /// A docked bar: a solid surface along [_buildEdge] with a hairline on its
  /// inner side, its controls starting at the leading end and scrolling along
  /// the edge when they overflow.
  Widget _band(
    BuildContext context, {
    required Widget child,
    double? fixedWidth,
  }) {
    final edge = _buildEdge;
    final axis = _stripAxis;
    final scheme = Theme.of(context).colorScheme;
    final side = BorderSide(color: scheme.outlineVariant);
    final shape = switch (edge) {
      PdfPanelDock.top => Border(bottom: side),
      PdfPanelDock.bottom => Border(top: side),
      PdfPanelDock.left => Border(right: side),
      PdfPanelDock.right => Border(left: side),
    };
    final horizontal = axis == Axis.horizontal;
    final dense = _denseTheme(Theme.of(context));
    final band = Listener(
      // a touch here (arming a tool is usually the first touch) reveals
      // the touch-only controls before the page is ever touched
      onPointerDown: (event) {
        if (event.kind == PointerDeviceKind.touch) {
          controller.noteTouchInput();
        }
      },
      child: Material(
        key: const ValueKey('pdf-editing-toolbar-band'),
        color: scheme.surfaceContainerLow,
        shape: shape,
        child: ConstrainedBox(
          constraints: horizontal
              ? const BoxConstraints.tightFor(height: _bandExtent)
              : fixedWidth != null
                  ? BoxConstraints.tightFor(width: fixedWidth)
                  : const BoxConstraints(minWidth: _bandExtent),
          child: Align(
            alignment: horizontal
                ? AlignmentDirectional.centerStart
                : Alignment.topCenter,
            child: SingleChildScrollView(
              scrollDirection: axis,
              padding: horizontal
                  ? const EdgeInsets.symmetric(horizontal: 6)
                  : const EdgeInsets.symmetric(vertical: 6),
              // docked toolbars are dense, and compact controls keep every
              // bar's content inside the fixed band height
              child: Theme(data: dense, child: child),
            ),
          ),
        ),
      ),
    );
    return _withLayoutMenu(context, band);
  }

  /// Docked: the bars as bands around [PdfEditingToolbar.body]. The top and
  /// bottom bands span the full width; the side rails run between them.
  Widget _buildDocked(BuildContext context) {
    // each edge's bands, outermost (hugging the edge) first
    final bands = {for (final edge in PdfPanelDock.values) edge: <Widget>[]};
    _addDockedBands(context, bands);
    return _dockedFrame(bands);
  }

  /// The edge [group]'s docked toolbar sits on: its own dock, else the main
  /// toolbar's. Null for the Select group, which lives in the main toolbar.
  PdfPanelDock? _dockedGroupEdge(_ToolGroup group) {
    final kind = group.kind;
    if (kind == PdfEditToolGroup.select) return null;
    return (kind == null ? null : widget.toolStripDocks[kind]) ?? widget.dock;
  }

  /// Docked, Bluebeam-style: no group switcher. The main toolbar (undo/redo,
  /// Hand/Select) and every group's toolbar sit side by side in a toolbar
  /// area on their edge, wrapping into further rows (or rail columns) as
  /// space runs out; each one drags to another edge on its own. The
  /// properties bar follows, on its own edge or beside the main toolbar.
  void _addDockedBands(
      BuildContext context, Map<PdfPanelDock, List<Widget>> bands) {
    final main = widget.dock;
    final segments = {
      for (final edge in PdfPanelDock.values) edge: <KeyedSubtree>[]
    };
    if (!widget.mainInHeader) {
      segments[main]!.add(KeyedSubtree(
        key: const ValueKey('pdf-docked-main'),
        child: _onEdge(main, () => _bare(() => _dock(context))),
      ));
    }
    for (final group in _visibleGroups) {
      final edge = _dockedGroupEdge(group);
      if (edge == null) continue;
      final segment = _onEdge(edge, () => _cachedGroupSegment(context, group));
      final kind = group.kind;
      final onToolStripDock = widget.onToolStripDock;
      segments[edge]!.add(KeyedSubtree(
        key: ValueKey('pdf-tool-bar-${group.id}'),
        child: widget.showGrips &&
                kind != null &&
                widget.onToolStripOrder != null &&
                onToolStripDock != null
            ? _ToolStripReorderTarget(
                kind: kind,
                // a side edge (left/right) stacks its bars: a vertical axis
                axis: edge.isHorizontal ? Axis.vertical : Axis.horizontal,
                onDrop: (dragged, {required after}) {
                  // landing on a toolbar elsewhere moves it there too: it
                  // takes the target's placement (an edge, or with the main
                  // toolbar)
                  final placement = widget.toolStripDocks[kind];
                  if (widget.toolStripDocks[dragged] != placement) {
                    onToolStripDock(dragged, placement);
                  }
                  _reorderToolStrip(dragged, kind, after: after);
                },
                child: segment,
              )
            : segment,
      ));
    }
    for (final MapEntry(key: edge, value: list) in segments.entries) {
      if (list.isEmpty) continue;
      bands[edge]!.add(_onEdge(edge, () => _toolbarArea(context, list)));
    }
    // beside the main toolbar by default - but a row of sliders and swatches
    // reads as a bar, not a rail, so a side-docked main toolbar puts it on top
    final propertiesEdge =
        widget.styleBarDock ?? (main.isHorizontal ? PdfPanelDock.top : main);
    bands[propertiesEdge]!.add(KeyedSubtree(
      key: const ValueKey('pdf-style-bar'),
      child: _onEdge(propertiesEdge, () => _propertiesBar(context)),
    ));
  }

  /// The height of one docked toolbar row on a top/bottom edge.
  static const _toolbarRowExtent = 40.0;

  /// The docked toolbars sharing an edge: one solid surface whose toolbars
  /// flow into rows (top/bottom) or rail columns (left/right), each set off
  /// by a hairline.
  Widget _toolbarArea(BuildContext context, List<KeyedSubtree> segments) {
    final edge = _buildEdge;
    final axis = _stripAxis;
    final horizontal = axis == Axis.horizontal;
    final scheme = Theme.of(context).colorScheme;
    final side = BorderSide(color: scheme.outlineVariant);
    final shape = switch (edge) {
      PdfPanelDock.top => Border(bottom: side),
      PdfPanelDock.bottom => Border(top: side),
      PdfPanelDock.left => Border(right: side),
      PdfPanelDock.right => Border(left: side),
    };
    final dense = _denseTheme(Theme.of(context));
    final band = Listener(
      onPointerDown: (event) {
        if (event.kind == PointerDeviceKind.touch) {
          controller.noteTouchInput();
        }
      },
      child: Material(
        key: const ValueKey('pdf-editing-toolbar-band'),
        color: scheme.surfaceContainerLow,
        shape: shape,
        child: Theme(
          data: dense,
          child: LayoutBuilder(
            builder: (context, constraints) {
              // Pair tools within their groups when that keeps a whole edge
              // together. A single flat row still wins on very wide screens.
              // Customizing, first-fit and side rails use the linear strips.
              final groups =
                  segments.map((s) => s.child).whereType<_RibbonGroup>();
              // Per segment: 4 px padding on each side, plus the divider.
              const inset = 9.0;
              const tile = _RibbonGroup._tile;
              final mainWidth = segments.length == groups.length
                  ? 0.0
                  : inset +
                      (widget.showUndoRedo ? 2 * tile + 9 : 0) +
                      (_visibleGroups
                              .any((g) => g.kind == PdfEditToolGroup.select)
                          ? 2 * tile + 1
                          : 0) +
                      (widget.onSave == null ? 0 : tile + 9);
              final width = constraints.maxWidth;
              final ribbon = groups.isNotEmpty &&
                  !widget.packToolbars &&
                  horizontal &&
                  widget.leading.isEmpty &&
                  widget.trailing.isEmpty &&
                  groups.fold(mainWidth, (w, g) => w + g.width + inset) <=
                      width &&
                  groups.fold(mainWidth, (w, g) => w + g.flatWidth + inset) >
                      width;
              final height =
                  ribbon ? (widget.showNames ? 96.0 : 80.0) : _toolbarRowExtent;
              final children = [
                for (final segment in segments)
                  Container(
                    // the key names the visible toolbar, not its scrolled
                    // contents
                    key: segment.key,
                    height: horizontal ? height : null,
                    // a toolbar longer than the whole edge scrolls along it
                    // rather than overflowing - a wrap cannot split one
                    constraints: horizontal
                        ? BoxConstraints(maxWidth: constraints.maxWidth)
                        : BoxConstraints(maxHeight: constraints.maxHeight),
                    padding: horizontal
                        ? const EdgeInsets.symmetric(horizontal: 4)
                        : const EdgeInsets.symmetric(vertical: 4),
                    decoration: BoxDecoration(
                      border: horizontal
                          ? Border(right: side)
                          : Border(bottom: side),
                    ),
                    child: SingleChildScrollView(
                      scrollDirection: axis,
                      child: ribbon && segment.child is _RibbonGroup
                          ? (segment.child as _RibbonGroup).paired
                          : segment.child,
                    ),
                  ),
              ];
              return widget.packToolbars
                  ? FirstFitWrap(direction: axis, children: children)
                  : Wrap(
                      direction: axis,
                      // physical edges, not reading order
                      textDirection: TextDirection.ltr,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: children,
                    );
            },
          ),
        ),
      ),
    );
    return _withLayoutMenu(context, band);
  }

  /// The docked group toolbars as last built, with what each was built
  /// from - see [_cachedGroupSegment].
  final _groupSegments = <String, (Object, Widget)>{};

  /// [_dockedGroupSegment], reused while nothing it reads has changed. Every
  /// group's toolbar is always out when docked, and the toolbar rebuilds on
  /// every controller tick - a style slider drag writes one per frame - so
  /// handing back the same widget lets Flutter skip the toolbars the tick
  /// cannot touch (app_prefs_rebuild_test pins the count). The signature is
  /// everything the segment reads: the armed tool, the bar's edge and grip,
  /// the theme and locale, and the toolbar's tool-visibility settings.
  Widget _cachedGroupSegment(BuildContext context, _ToolGroup group) {
    final kind = group.kind;
    final signature = (
      group,
      _buildEdge,
      _toolStripDockOf(group),
      controller.tool,
      controller.markupTool,
      Theme.of(context),
      Localizations.localeOf(context),
      widget.onToolStripDock != null,
      widget.showNames ? _StripLabel.metrics(context) : null,
      widget.showGrips,
      widget.onToolStripOrder != null,
      Object.hashAll(_orderedKinds),
      widget.imagePicker != null,
      widget.showMarkup,
      widget.showFlatten,
      widget.showAnnotationLibrary,
      _showColorProcessingAction,
      Object.hashAll(group.tools.where(_entryVisible)),
      kind,
    );
    final cached = _groupSegments[group.id];
    if (cached != null && cached.$1 == signature) return cached.$2;
    final segment = _dockedGroupSegment(context, group);
    _groupSegments[group.id] = (signature, segment);
    return segment;
  }

  /// One group's docked toolbar: its grip, its name, its tools and its
  /// group-wide actions. The armed tool's options and style show in the
  /// properties bar.
  Widget _dockedGroupSegment(BuildContext context, _ToolGroup group) {
    final axis = _stripAxis;
    final actions = group.kind == null
        ? const <Widget>[]
        : _groupActions(context, group.kind!);
    final tools = _groupToolButtons(context, group);
    if (axis == Axis.horizontal && !widget.showGrips) {
      final label = widget.showNames ? group.label(context) : null;
      return _RibbonGroup(
        label: label,
        labelWidth: label == null ? 0 : _StripLabel.widthOf(context, label),
        tools: tools,
        actions: actions,
      );
    }
    return Flex(
      direction: axis,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_toolBarGrip(context, group) case final grip?) grip,
        if (widget.showNames) _StripLabel(group.label(context), axis: axis),
        ...tools,
        if (actions.isNotEmpty) ...[_MiniDivider(axis: axis), ...actions],
      ],
    );
  }

  /// [kind]'s actions that act on the whole document rather than configure
  /// a tool, so they need no tool armed: Edit's Flatten, Insert's
  /// annotation library. Floating, they show in the open group's strip;
  /// docked, in the group's own toolbar.
  List<Widget> _groupActions(BuildContext context, PdfEditToolGroup kind) {
    final l10n = pdfL10n(context);
    return switch (kind) {
      PdfEditToolGroup.edit when widget.showFlatten => [
          _LabeledToolButton(
            key: const ValueKey('pdf-flatten-all'),
            iconOnly: _iconOnlyLabels,
            icon: Icons.layers_outlined,
            label: l10n.tbFlattenLabel,
            tooltip: l10n.tbFlattenAnnotationsTooltip,
            active: false,
            onTap: () => _flatten(context),
          ),
        ],
      PdfEditToolGroup.insert when widget.showAnnotationLibrary => [
          IconButton(
            key: const ValueKey('pdf-annotation-library'),
            icon: const PdfIcon(Icons.collections_bookmark_outlined),
            tooltip: l10n.annotationLibraryTitle,
            onPressed: () => _manageAnnotationLibrary(context),
          ),
        ],
      _ => const [],
    };
  }

  /// The docked frame: [bands] around [PdfEditingToolbar.body]. The body's
  /// keyed slots keep its element as bands come and go on an edge.
  Widget _dockedFrame(Map<PdfPanelDock, List<Widget>> bands) {
    final body = KeyedSubtree(
      key: const ValueKey('pdf-toolbar-frame-body'),
      child: widget.body!,
    );
    final row = Row(
      // physical edges, not reading order
      textDirection: TextDirection.ltr,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...bands[PdfPanelDock.left]!,
        Expanded(key: const ValueKey('pdf-toolbar-frame-row'), child: body),
        ...bands[PdfPanelDock.right]!.reversed,
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...bands[PdfPanelDock.top]!,
        Expanded(key: const ValueKey('pdf-toolbar-frame-column'), child: row),
        ...bands[PdfPanelDock.bottom]!.reversed,
      ],
    );
  }

  /// The docked properties bar: always present, so the layout never shifts.
  /// It leads with the open group's tools, then shows the selection's strip
  /// (actions, alignment, style), a selected element's actions, the
  /// image-crop controls, or the armed tool's options and style - and a hint
  /// while none of those applies.
  Widget _propertiesBar(BuildContext context) {
    final l10n = pdfL10n(context);
    final content = _bare(() {
      if (controller.selectedAnnotation != null) {
        return _selectionStrip(context);
      }
      if (controller.selectedElement != null) return _elementStrip(context);
      final group = _openGroup;
      if (group == null || group.kind == PdfEditToolGroup.select) return null;
      return _groupProperties(context, group);
    });
    final onStyleBarDock = widget.onStyleBarDock;
    return _band(
      context,
      fixedWidth: _stripAxis == Axis.vertical ? _propertiesRailWidth : null,
      child: _stripFlex([
        if (onStyleBarDock != null)
          _barGrip(
            key: const ValueKey('pdf-style-bar-move'),
            icon: Icons.tune,
            onDock: onStyleBarDock,
            choices: [
              (null, l10n.tbDockWithMainToolbar),
              ..._edgeChoices(context),
            ],
            current: widget.styleBarDock,
          ),
        content ??
            (_stripAxis == Axis.horizontal
                ? _PropertiesEmptyLabel(
                    title: l10n.propPropertiesTitle,
                    hint: l10n.tbPropertiesHint,
                  )
                : Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
                    child: _StripLabel(
                      l10n.propPropertiesTitle,
                      hint: l10n.tbPropertiesHint,
                      axis: _stripAxis,
                    ),
                  )),
      ]),
    );
  }

  /// The armed tool's options and style, under its name, for the properties
  /// bar. Null when the tool has neither.
  Widget? _groupProperties(BuildContext context, _ToolGroup group) {
    final settings = _groupSettings(context, group, axis: _stripAxis);
    if (settings.isEmpty) return null;
    final tool = controller.tool;
    final markup = controller.markupTool;
    final label = markup != null
        ? _markupName(context, markup)
        : tool != null && _groupForTool(tool)?.id == group.id
            ? _toolName(context, tool)
            : group.label(context);
    return _centeredCard(
      context,
      padding: EdgeInsets.zero,
      scrollDirection: _stripAxis,
      child: _intrinsicStrip(
        _stripFlex([
          Padding(
            padding: _stripAxis == Axis.horizontal
                ? const EdgeInsets.fromLTRB(6, 7, 6, 7)
                : const EdgeInsets.fromLTRB(7, 6, 7, 6),
            child: _StripLabel(label, axis: _stripAxis),
          ),
          _StripDivider(axis: _stripAxis),
          Padding(
            padding: _stripAxis == Axis.horizontal
                ? const EdgeInsets.fromLTRB(10, 7, 12, 7)
                : const EdgeInsets.fromLTRB(7, 10, 7, 12),
            child: _stripFlex(settings),
          ),
        ]),
      ),
    );
  }

  Widget _buildDesktopCards(BuildContext context) {
    final main = widget.dock;
    // each edge's bars, outermost (hugging the edge) first
    final bars = {for (final edge in PdfPanelDock.values) edge: <Widget>[]};
    bars[main]!.add(_onEdge(main, () => _dock(context)));
    final context_ = _onEdge(main, () => _contextStrip(context));
    if (context_ != null) bars[main]!.add(context_);
    final open = _openGroup;
    for (final group in _visibleGroups) {
      final edge = _toolStripDockOf(group);
      if (edge == null) continue;
      bars[edge]!.add(KeyedSubtree(
        key: ValueKey('pdf-tool-bar-${group.id}'),
        child: _onEdge(edge,
            () => _groupStrip(context, group, open: open?.id == group.id)),
      ));
    }
    final styleDock = widget.styleBarDock;
    if (styleDock != null) {
      final edge = widget.overlay ? styleDock : main;
      final bar = _onEdge(edge, () => _styleBar(context));
      if (bar != null) {
        bars[edge]!.add(KeyedSubtree(
          key: const ValueKey('pdf-style-bar'),
          child: bar,
        ));
      }
    }
    if (!widget.overlay) return _edgeGroup(main, bars[main]!);
    return CustomMultiChildLayout(
      delegate: _ToolbarEdgesLayout(),
      children: [
        for (final MapEntry(key: edge, value: list) in bars.entries)
          if (list.isNotEmpty)
            LayoutId(id: edge, child: _edgeGroup(edge, list)),
      ],
    );
  }

  /// The bars sharing one [edge], the first hugging it and the rest opening
  /// inward - so the main toolbar never moves when a strip opens beside it.
  Widget _edgeGroup(PdfPanelDock edge, List<Widget> bars) {
    if (edge.isHorizontal) {
      final children = <Widget>[
        for (var i = 0; i < bars.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          // the outermost bar keeps its size; the inner ones give way
          if (i == 0) bars[i] else Flexible(child: bars[i]),
        ],
      ];
      return Padding(
        padding: const EdgeInsets.fromLTRB(8, 14, 8, 14),
        child: Row(
          // physical edges, not reading order
          textDirection: TextDirection.ltr,
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: edge == PdfPanelDock.right
              ? children.reversed.toList()
              : children,
        ),
      );
    }
    final children = <Widget>[
      for (var i = 0; i < bars.length; i++) ...[
        if (i > 0) const SizedBox(height: 8),
        bars[i],
      ],
    ];
    return Padding(
      padding: edge == PdfPanelDock.top
          ? const EdgeInsets.fromLTRB(14, 10, 14, 8)
          : const EdgeInsets.fromLTRB(14, 8, 14, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children:
            edge == PdfPanelDock.bottom ? children.reversed.toList() : children,
      ),
    );
  }

  /// The strip beside the dock: a selected annotation's actions, a selected
  /// element's actions, or the open group's tools + settings when that
  /// group's bar rides with the main toolbar. Null when resting (Select
  /// active, nothing selected) or when the open group's bar is docked
  /// elsewhere.
  Widget? _contextStrip(BuildContext context) {
    final selectedAnnot = controller.selectedAnnotation;
    if (selectedAnnot != null) return _selectionStrip(context);
    if (controller.selectedElement != null) return _elementStrip(context);
    final group = _openGroup;
    if (group == null || group.kind == PdfEditToolGroup.select) return null;
    if (_toolStripDockOf(group) != null) return null;
    return _groupStrip(context, group);
  }

  /// The style bar: one place for the colour, stroke, opacity and style-popup
  /// controls of whatever is being worked on. Null while nothing restyles.
  Widget? _styleBar(BuildContext context) {
    final l10n = pdfL10n(context);
    final List<Widget> controls;
    final String? target;
    final annotation = controller.selectedAnnotation;
    if (annotation != null) {
      controls = controller.isCroppingImage
          ? const []
          : _selectionStyle(context, axis: _stripAxis);
      target = l10n.tbSelectionCount(controller.selectedAnnotationSlots.length);
    } else if (controller.selectedElement != null) {
      controls = const [];
      target = null;
    } else {
      final group = _openGroup;
      final tool = controller.tool;
      final markup = controller.markupTool;
      controls = group == null || group.kind == PdfEditToolGroup.select
          ? const []
          : _groupStyle(context, group, axis: _stripAxis);
      target = markup != null
          ? _markupName(context, markup)
          : tool != null && _groupForTool(tool)?.id == group?.id
              ? _toolName(context, tool)
              : group?.label(context);
    }
    if (controls.isEmpty) return null;
    final onStyleBarDock = widget.onStyleBarDock;
    final strip = _intrinsicStrip(
      _stripFlex([
        Padding(
          padding: _stripAxis == Axis.horizontal
              ? const EdgeInsets.fromLTRB(6, 7, 6, 7)
              : const EdgeInsets.fromLTRB(7, 6, 7, 6),
          child: _stripFlex([
            if (onStyleBarDock != null)
              _barGrip(
                key: const ValueKey('pdf-style-bar-move'),
                icon: Icons.palette_outlined,
                onDock: onStyleBarDock,
                choices: [
                  (null, l10n.tbStyleInToolBars),
                  ..._edgeChoices(context),
                ],
                current: widget.styleBarDock,
              ),
            _StripLabel(l10n.tbStyle, hint: target, axis: _stripAxis),
          ]),
        ),
        _StripDivider(axis: _stripAxis),
        Padding(
          padding: _stripAxis == Axis.horizontal
              ? const EdgeInsets.fromLTRB(10, 7, 12, 7)
              : const EdgeInsets.fromLTRB(7, 10, 7, 12),
          child: _stripFlex(controls),
        ),
      ]),
    );
    return _centeredCard(
      context,
      padding: EdgeInsets.zero,
      scrollDirection: _stripAxis,
      child: strip,
    );
  }

  /// The four edges as placement choices, in reading order of the dialog.
  List<(PdfPanelDock?, String)> _edgeChoices(BuildContext context) =>
      pdfToolbarEdgeChoices(context);

  /// A bar's grip: drag it onto an edge drop zone, or click it for a menu of
  /// [choices] (a null value is the bar's "not docked on its own" choice).
  /// [extra] rows follow a divider.
  Widget _barGrip({
    required Key key,
    required IconData icon,
    required ValueChanged<PdfPanelDock?> onDock,
    required List<(PdfPanelDock?, String)> choices,
    required PdfPanelDock? current,
    List<(String label, bool checked, VoidCallback onSelected)> extra =
        const [],
    double dimension = 32,
    Object? id,
    String? name,
  }) {
    // outside the customize mode the bars are just their tools
    if (!widget.showGrips) return const SizedBox.shrink();
    // read now: the builder runs after [_onEdge] has moved on
    final axis = _stripAxis;
    return Builder(
      builder: (gripContext) => PdfToolbarMoveHandle(
        handleKey: key,
        data: PdfToolbarDragData(onDock: onDock, id: id),
        tooltip: name == null
            ? pdfL10n(gripContext).tbBarGrip
            : '$name - ${pdfL10n(gripContext).tbBarGrip}',
        feedbackIcon: icon,
        axis: axis,
        dimension: dimension,
        onTap: () => _showPlacementMenu(
          gripContext,
          onDock: onDock,
          choices: choices,
          current: current,
          extra: extra,
        ),
      ),
    );
  }

  Future<void> _showPlacementMenu(
    BuildContext gripContext, {
    required ValueChanged<PdfPanelDock?> onDock,
    required List<(PdfPanelDock?, String)> choices,
    required PdfPanelDock? current,
    required List<(String label, bool checked, VoidCallback onSelected)> extra,
  }) async {
    final box = gripContext.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final anchor = box.localToGlobal(Offset.zero) & box.size;
    final picked = await PdfEditorPresenter.of(gripContext).menu<int>(
      gripContext,
      PdfMenuRequest<int>(anchor: anchor, entries: [
        for (final (i, (dock, label)) in choices.indexed)
          PdfMenuItem<int>(
            key: ValueKey('pdf-bar-place-${dock?.name ?? 'attached'}'),
            value: i,
            label: label,
            checked: dock == current,
          ),
        if (extra.isNotEmpty) const PdfMenuDivider<int>(),
        for (final (i, (label, checked, _)) in extra.indexed)
          PdfMenuItem<int>(
            key: ValueKey('pdf-bar-extra-$i'),
            value: choices.length + i,
            label: label,
            checked: checked,
          ),
      ]),
    );
    if (picked == null) return;
    if (picked < choices.length) {
      onDock(choices[picked].$1);
    } else {
      extra[picked - choices.length].$3();
    }
  }

  /// The edge a separate style bar opens on when switched on from a tool
  /// bar's menu: across the viewer from a top/bottom main toolbar, otherwise
  /// the top, where its row of sliders reads best.
  PdfPanelDock get _defaultStyleBarDock =>
      widget.dock == PdfPanelDock.top ? PdfPanelDock.bottom : PdfPanelDock.top;

  Widget _withLayoutMenu(BuildContext context, Widget child) {
    if (widget.layoutPreferences == null || widget.compact == true) {
      return child;
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onSecondaryTapUp: (details) =>
          _showLayoutMenu(context, details.globalPosition),
      child: child,
    );
  }

  Future<void> _showLayoutMenu(BuildContext context, Offset position) async {
    final preferences = widget.layoutPreferences;
    if (preferences == null) return;
    final l10n = pdfL10n(context);
    final picked = await PdfEditorPresenter.of(context).menu<String>(
      context,
      PdfMenuRequest.at(position, entries: [
        PdfMenuItem(
          key: const ValueKey('pdf-toolbar-menu-floating'),
          value: 'floating',
          label: l10n.tbFloatingToolbars,
          checked: preferences.toolbarFloating,
        ),
        PdfMenuItem(
          key: const ValueKey('pdf-toolbar-menu-customize'),
          value: 'customize',
          label: l10n.tbCustomizeToolbars,
          checked: preferences.toolbarCustomizing,
        ),
        PdfMenuItem(
          key: const ValueKey('pdf-toolbar-menu-layout'),
          value: 'layout',
          label: l10n.tbToolbarLayout,
          icon: Icons.view_quilt_outlined,
        ),
      ]),
    );
    if (!mounted ||
        !context.mounted ||
        !identical(preferences, widget.layoutPreferences)) {
      return;
    }
    switch (picked) {
      case 'floating':
        preferences.toolbarFloating = !preferences.toolbarFloating;
      case 'customize':
        preferences.toolbarCustomizing = !preferences.toolbarCustomizing;
      case 'layout':
        await showPdfToolbarLayoutDialog(
          context,
          preferences: preferences,
          groups: widget.groups,
          toolGroups: widget.toolGroups,
        );
    }
  }

  /// A dock-aligned floating card. When the controls overflow, they scroll
  /// along the toolbar's axis so the rounded card edge never gets clipped by
  /// the viewer or scrollbar gutter.
  Widget _centeredCard(
    BuildContext context, {
    required Widget child,
    EdgeInsetsGeometry padding = const EdgeInsets.all(6),
    Axis scrollDirection = Axis.horizontal,
  }) {
    // docked, a strip inside the properties bar draws no surface of its own
    if (_bareCards) {
      return Padding(padding: padding, child: child);
    }
    if (_docked) {
      return _band(context, child: Padding(padding: padding, child: child));
    }
    // read now: the layout callback runs after [_onEdge] has moved on
    final alignment = _cardAlignment;
    return LayoutBuilder(
      builder: (context, constraints) => Align(
        alignment: alignment,
        child: _withLayoutMenu(
            context,
            Container(
              key: const ValueKey('pdf-editing-toolbar-card'),
              constraints: scrollDirection == Axis.horizontal
                  ? BoxConstraints(maxWidth: constraints.maxWidth)
                  : BoxConstraints(maxHeight: constraints.maxHeight),
              decoration: _cardDecoration(context),
              clipBehavior: Clip.antiAlias,
              // the card's own ink surface: an ancestor Material's splashes
              // would paint beneath the card's fill
              child: Material(
                type: MaterialType.transparency,
                child: SingleChildScrollView(
                  scrollDirection: scrollDirection,
                  child: Padding(
                    padding: padding,
                    child: child,
                  ),
                ),
              ),
            )),
      ),
    );
  }

  BoxDecoration _cardDecoration(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return BoxDecoration(
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: scheme.outlineVariant),
      // border-first depth: a soft lift in light themes, flat in dark
      boxShadow: dark
          ? null
          : const [
              BoxShadow(
                  color: Color(0x2E000000),
                  blurRadius: 8,
                  offset: Offset(0, 3)),
              BoxShadow(
                  color: Color(0x1F000000),
                  blurRadius: 3,
                  offset: Offset(0, 1)),
            ],
    );
  }

  String _historyTooltip(BuildContext context, {required bool redo}) {
    final l = pdfL10n(context);
    final label = redo ? l.redo : l.undo;
    if (!PdfKeyboardAvailability.of(context)) return label;
    final apple = switch (Theme.of(context).platform) {
      TargetPlatform.macOS || TargetPlatform.iOS => true,
      _ => false,
    };
    if (apple) return redo ? l.tbRedoShortcut : l.tbUndoShortcut;
    return '$label (${redo ? 'Ctrl+Shift+Z' : 'Ctrl+Z'})';
  }

  Widget _dock(BuildContext context) {
    final axis = _stripAxis;
    final onDock = widget.onDock;
    final groups = _visibleGroups;
    final navigation =
        groups.where((group) => group.kind == PdfEditToolGroup.select);
    final showNavigationModes = navigation.isNotEmpty;
    final editingGroups = groups
        .where((group) => group.kind != PdfEditToolGroup.select)
        .toList(growable: false);
    final children = <Widget>[
      if (onDock != null)
        _barGrip(
          key: const ValueKey('pdf-toolbar-move'),
          icon: Icons.build_outlined,
          // the main toolbar always has an edge; there is no null choice
          onDock: (dock) {
            if (dock != null) onDock(dock);
          },
          choices: _edgeChoices(context),
          current: widget.dock,
          extra: [
            if (widget.onFloatingChanged case final onFloating?)
              (
                pdfL10n(context).tbFloatingToolbar,
                !_docked,
                () => onFloating(_docked),
              ),
          ],
          dimension: 40,
        ),
      for (final builder in widget.leading)
        builder(context, controller, viewerController),
      if (widget.leading.isNotEmpty) _DockDivider(axis: axis),
      if (widget.showUndoRedo) ...[
        IconButton(
          key: const ValueKey('pdf-undo'),
          icon: const PdfIcon(Icons.undo),
          tooltip: _historyTooltip(context, redo: false),
          onPressed: controller.canUndo ? controller.undo : null,
        ),
        IconButton(
          key: const ValueKey('pdf-redo'),
          icon: const PdfIcon(Icons.redo),
          tooltip: _historyTooltip(context, redo: true),
          onPressed: controller.canRedo ? controller.redo : null,
        ),
        _DockDivider(axis: axis),
      ],
      if (showNavigationModes) ...[
        _NavigationModeGroup(
          axis: axis,
          handLabel: pdfL10n(context).tbNameHand,
          selectLabel: _entryTip(context, navigation.first.tools.first),
          handActive: controller.isHandMode,
          selectActive: controller.tool == PdfEditTool.select,
          onHand: _activateHandMode,
          onSelect: _activateSelectMode,
        ),
      ],
      // docked, every group is a toolbar of its own - there is no switcher
      if (showNavigationModes && editingGroups.isNotEmpty && !_docked)
        _DockDivider(axis: axis),
      for (final group in _docked ? const <_ToolGroup>[] : editingGroups)
        _GroupChip(
          key: ValueKey('pdf-group-${group.id}'),
          group: group,
          active: _openGroup?.id == group.id,
          vertical: axis == Axis.vertical,
          onTap: () => _openGroupTap(group),
        ),
      // Flatten now lives in the Edit group's strip, not the dock.
      // Save stays available for standalone hosts, but the drop-in
      // shells hide it here and surface it in their header (near Open).
      if (widget.onSave != null) ...[
        _DockDivider(axis: axis),
        IconButton(
          key: const ValueKey('pdf-toolbar-save'),
          icon: const PdfIcon(Icons.save_alt),
          tooltip: PdfKeyboardAvailability.of(context)
              ? pdfL10n(context).tbSaveShortcut
              : pdfL10n(context).save,
          // disabled while the document matches what was opened - there's
          // nothing to write until an edit bumps the revision cursor
          onPressed: controller.isModified
              ? () => widget.onSave!(controller.bytes)
              : null,
        ),
      ],
      if (widget.trailing.isNotEmpty) ...[
        _DockDivider(axis: axis),
        for (final builder in widget.trailing)
          builder(context, controller, viewerController),
      ],
      if (widget.showGrips && widget.onDoneCustomizing != null) ...[
        _DockDivider(axis: axis),
        Padding(
          padding: const EdgeInsets.all(2),
          child: Tooltip(
            message: pdfL10n(context).tbCustomizeToolbarsHint,
            child: FilledButton(
              key: const ValueKey('pdf-toolbar-customize-done'),
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
              onPressed: widget.onDoneCustomizing,
              child: Text(pdfL10n(context).done),
            ),
          ),
        ),
      ],
    ];
    final dock = Flex(
      direction: axis,
      mainAxisSize: MainAxisSize.min,
      children: children,
    );
    return _centeredCard(
      context,
      child: dock,
      padding: _docked
          ? (axis == Axis.horizontal
              ? const EdgeInsets.symmetric(horizontal: 2)
              : const EdgeInsets.symmetric(vertical: 2))
          : const EdgeInsets.all(6),
      scrollDirection: axis,
    );
  }

  /// The grip that docks [group]'s tool bar to an edge (or back with the
  /// main toolbar), with the style bar toggle in its menu. Null when the
  /// host wires no [PdfEditingToolbar.onToolStripDock].
  Widget? _toolBarGrip(BuildContext context, _ToolGroup group) {
    final kind = group.kind;
    final onToolStripDock = widget.onToolStripDock;
    final onStyleBarDock = widget.onStyleBarDock;
    if (onToolStripDock == null ||
        kind == null ||
        kind == PdfEditToolGroup.select ||
        !widget.showGrips) {
      return null;
    }
    final order = _orderedKinds;
    final at = order.indexOf(kind);
    final reorder = widget.onToolStripOrder != null && at >= 0;
    return _barGrip(
      key: ValueKey('pdf-tool-bar-move-${group.id}'),
      icon: group.icon,
      id: kind,
      name: group.label(context),
      onDock: (dock) => onToolStripDock(kind, dock),
      choices: [
        (null, pdfL10n(context).tbDockWithMainToolbar),
        ..._edgeChoices(context),
      ],
      current: _toolStripDockOf(group),
      extra: [
        // docked, the properties bar always holds the style controls
        if (onStyleBarDock != null && !_docked)
          (
            pdfL10n(context).tbSeparateStyleBar,
            _separateStyleBar,
            () =>
                onStyleBarDock(_separateStyleBar ? null : _defaultStyleBarDock),
          ),
        if (reorder && at > 0)
          (
            pdfL10n(context).tbMoveEarlier,
            false,
            () => _shiftToolStrip(kind, -1),
          ),
        if (reorder && at < order.length - 1)
          (
            pdfL10n(context).tbMoveLater,
            false,
            () => _shiftToolStrip(kind, 1),
          ),
      ],
    );
  }

  /// The tools-first / settings-last card for [group]. A docked tool bar
  /// shows while its group is closed too ([open] false): tools only, since
  /// the settings belong to an armed tool.
  /// [group]'s tool buttons, in order, as its strip, a docked tool bar and
  /// the docked main toolbar all show them.
  List<Widget> _groupToolButtons(BuildContext context, _ToolGroup group) {
    // the Edit group's tools (content/form/redact) read as bare icons -
    // too cryptic for destructive document edits - so they get text labels
    final labelled = group.labelledTools;
    final toolButtons = <Widget>[];
    for (final entry in group.tools) {
      if (!_entryVisible(entry)) continue;
      final command = entry.command;
      if (command != null) {
        toolButtons.add(_commandButton(context, command, labelled: labelled));
      } else if (entry.markup != null) {
        toolButtons.add(IconButton(
          key: ValueKey('pdf-markup-${entry.markup!.name}'),
          icon: PdfIcon(entry.icon),
          tooltip: _markupTip(context, entry.markup!),
          isSelected: controller.markupTool == entry.markup,
          onPressed: () => _chooseMarkup(entry.markup!),
        ));
      } else if (labelled) {
        final tool = entry.tool!;
        toolButtons.add(_LabeledToolButton(
          key: ValueKey('pdf-tool-${tool.name}'),
          iconOnly: _iconOnlyLabels,
          icon: entry.icon,
          label: _toolName(context, tool),
          tooltip: _entryTip(context, entry),
          active: controller.tool == tool,
          onTap: () => _armGroupTool(context, tool),
        ));
      } else {
        final tool = entry.tool!;
        if (tool == PdfEditTool.stamp) {
          toolButtons.add(_StampToolPopupButton(
            controller: controller,
            tooltip: _entryTip(context, entry),
            active: controller.tool == tool,
            onArm: _armStampToolForMenu,
            onManage: _manageStamps,
          ));
        } else {
          toolButtons.add(IconButton(
            key: ValueKey('pdf-tool-${tool.name}'),
            icon: PdfIcon(entry.icon),
            tooltip: _entryTip(context, entry),
            isSelected: controller.tool == tool,
            onPressed: () => _armGroupTool(context, tool),
          ));
        }
      }
    }
    if (group.kind == PdfEditToolGroup.insert) {
      toolButtons.add(IconButton(
          key: const ValueKey('pdf-insert-table'),
          icon: const PdfIcon(Icons.table_chart_outlined),
          tooltip: pdfL10n(context).table,
          onPressed: () => showPdfTableEditor(context,
              controller: controller,
              pageIndex: viewerController.currentPage)));
    }
    if (group.kind == PdfEditToolGroup.edit && _showColorProcessingAction) {
      toolButtons.add(_LabeledToolButton(
        key: const ValueKey('pdf-toolbar-color-processing'),
        iconOnly: _iconOnlyLabels,
        icon: Icons.palette_outlined,
        label: pdfL10n(context).tbColorLabel,
        tooltip: pdfL10n(context).tbColorProcessingTooltip,
        active: false,
        onTap: () => _showColorProcessing(context),
      ));
    }
    if (group.kind == PdfEditToolGroup.measure) {
      toolButtons.add(_takeoffButton(context));
    }

    return toolButtons;
  }

  Widget _groupStrip(BuildContext context, _ToolGroup group,
      {bool open = true}) {
    final hasTextSelection = viewerController.hasSelection;
    final toolButtons = _groupToolButtons(context, group);
    // docked, a tool bar holds tools only: the armed tool's options and
    // style live in the properties bar
    final settings = open && !_docked
        ? _groupSettings(context, group,
            axis: _stripAxis, inlineStyle: !_separateStyleBar)
        : const <Widget>[];
    final grip = _toolBarGrip(context, group);
    final strip = _intrinsicStrip(
      _stripFlex([
        Padding(
          padding: _stripAxis == Axis.horizontal
              ? EdgeInsets.fromLTRB(grip == null ? 12 : 4, 7, 10, 7)
              : EdgeInsets.fromLTRB(7, grip == null ? 12 : 4, 7, 10),
          child: _stripFlex([
            if (grip != null) grip,
            _StripLabel(
              group.label(context),
              axis: _stripAxis,
              hint: open &&
                      group.kind == PdfEditToolGroup.markup &&
                      !hasTextSelection &&
                      controller.markupTool == null
                  ? pdfL10n(context).tbSelectTextForMarkup
                  : null,
            ),
            ...toolButtons,
          ]),
        ),
        if (settings.isNotEmpty) ...[
          _StripDivider(axis: _stripAxis),
          Padding(
            padding: _stripAxis == Axis.horizontal
                ? const EdgeInsets.fromLTRB(10, 7, 12, 7)
                : const EdgeInsets.fromLTRB(7, 10, 7, 12),
            child: _stripFlex(settings),
          ),
        ],
      ]),
    );
    return _centeredCard(
      context,
      padding: EdgeInsets.zero,
      scrollDirection: _stripAxis,
      child: strip,
    );
  }

  /// The settings cluster for the active tool of [group]: the tool's own
  /// options (ink commit, signature library, measure scale, form field
  /// type…) and then - unless a style bar has them ([inlineStyle] false) -
  /// its style controls. Style always comes last, so the colour swatches sit
  /// at the trailing end of every strip, the selection strip's included.
  List<Widget> _groupSettings(
    BuildContext context,
    _ToolGroup group, {
    Axis axis = Axis.horizontal,
    bool inlineStyle = true,
  }) {
    final options = _groupOptions(context, group, axis: axis);
    if (!inlineStyle) return options;
    final style = _groupStyle(context, group, axis: axis);
    return [
      ...options,
      if (options.isNotEmpty && style.isNotEmpty) _MiniDivider(axis: axis),
      ...style,
    ];
  }

  /// The armed tool's own, non-style options in [group].
  List<Widget> _groupOptions(
    BuildContext context,
    _ToolGroup group, {
    Axis axis = Axis.horizontal,
  }) {
    switch (group.kind) {
      case PdfEditToolGroup.draw:
        if (controller.tool == null && viewerController.hasSelection) {
          return const [];
        }
        return _drawToolExtras(context);
      case PdfEditToolGroup.insert:
        return _insertToolExtras(context);
      case PdfEditToolGroup.measure:
        return [_scaleChip(context)];
      case PdfEditToolGroup.edit:
        return _editToolExtras(context, axis: axis);
      default:
        return const [];
    }
  }

  /// The style controls for the active tool of [group]: colour, stroke,
  /// opacity and the style popup, as that tool supports them.
  List<Widget> _groupStyle(
    BuildContext context,
    _ToolGroup group, {
    Axis axis = Axis.horizontal,
  }) {
    final tool = controller.tool;
    final fields = _groupStyleFields(group);
    switch (group.kind) {
      case PdfEditToolGroup.markup:
        return [
          ..._colorCluster(context),
          if (widget.showColor && widget.showStyle) _MiniDivider(axis: axis),
          _opacitySlider(context),
          ..._tuneTrailing(context, fields, axis: axis),
        ];
      case PdfEditToolGroup.draw:
        if (tool == null && viewerController.hasSelection) {
          return [
            ..._colorCluster(context),
            if (widget.showColor && widget.showStyle) _MiniDivider(axis: axis),
            _opacitySlider(context),
            ..._tuneTrailing(context, fields, axis: axis),
          ];
        }
        if (tool == PdfEditTool.eraser) {
          return _tuneTrailing(context, fields, axis: axis);
        }
        return [
          ..._colorCluster(context),
          if (widget.showColor) _MiniDivider(axis: axis),
          _strokePresets(context),
          _MiniDivider(axis: axis),
          _opacitySlider(context),
          ..._tuneTrailing(context, fields, axis: axis),
        ];
      case PdfEditToolGroup.shapes:
        return [
          ..._colorCluster(context),
          if (widget.showColor) _MiniDivider(axis: axis),
          _strokePresets(context),
          _MiniDivider(axis: axis),
          _opacitySlider(context),
          ..._tuneTrailing(context, fields, axis: axis),
        ];
      case PdfEditToolGroup.insert:
        return [
          ..._colorCluster(context),
          if (widget.showColor) _MiniDivider(axis: axis),
          _opacitySlider(context),
          ..._tuneTrailing(context, fields, axis: axis),
        ];
      case PdfEditToolGroup.measure:
        return [
          ..._colorCluster(context),
          if (widget.showColor) _MiniDivider(axis: axis),
          _strokePresets(context),
          ..._tuneTrailing(context, fields, axis: axis),
        ];
      default:
        return const [];
    }
  }

  /// Draw-tool sub-controls: the finger/pen toggle and the manual ink
  /// commit/discard buttons.
  List<Widget> _drawToolExtras(BuildContext context) {
    final tool = controller.tool;
    return [
      if ((tool == PdfEditTool.ink ||
              tool == PdfEditTool.highlight ||
              tool == PdfEditTool.eraser) &&
          controller.hasTouchInput)
        IconButton(
          icon: const PdfIcon(Icons.touch_app),
          tooltip: controller.preferences.fingerDrawsInk
              ? pdfL10n(context).tbFingerDraws
              : pdfL10n(context).tbFingerScrolls,
          isSelected: controller.preferences.fingerDrawsInk,
          onPressed: () => controller.preferences.fingerDrawsInk =
              !controller.preferences.fingerDrawsInk,
        ),
      if (controller.hasPendingInk && !controller.inkAutoCommits) ...[
        IconButton(
          key: const ValueKey('pdf-ink-confirm'),
          icon: const PdfIcon(Icons.check),
          tooltip: pdfL10n(context).tbAddInkAnnotation,
          onPressed: controller.finishInk,
        ),
        IconButton(
          key: const ValueKey('pdf-ink-discard'),
          icon: const PdfIcon(Icons.close),
          tooltip: pdfL10n(context).tbDiscardDrawing,
          onPressed: controller.discardInk,
        ),
      ],
    ];
  }

  /// Insert-tool sub-controls: the redraw button for the signature tool.
  List<Widget> _insertToolExtras(BuildContext context) {
    return [
      if (controller.tool == PdfEditTool.signature)
        IconButton(
          key: const ValueKey('pdf-signature-library'),
          icon: const PdfIcon(Icons.library_books_outlined),
          tooltip: pdfL10n(context).signatureLibraryManage,
          onPressed: () => _manageSignatures(context),
        ),
      if (controller.tool == PdfEditTool.signature)
        IconButton(
          icon: const PdfIcon(Icons.restart_alt),
          tooltip: pdfL10n(context).tbDrawNewSignature,
          onPressed: () => _drawSignature(context),
        ),
      // docked, the library sits in the Insert toolbar itself
      if (!_docked) ..._groupActions(context, PdfEditToolGroup.insert),
      if (controller.tool == PdfEditTool.count)
        Tooltip(
          message: pdfL10n(context).tbCheckMarksOnDocument,
          child: Chip(
            key: const ValueKey('pdf-count-tally'),
            avatar: const PdfIcon(Icons.task_alt, size: 18),
            label: Text('${controller.checkMarkCount}'),
            visualDensity: VisualDensity.compact,
          ),
        ),
    ];
  }

  /// Edit-group sub-controls: the form field-type menu + form flatten,
  /// and the redaction apply button (each shows only with its tool armed),
  /// plus the document-wide Flatten action (which moved here from the
  /// dock, gated by [PdfEditingToolbar.showFlatten]).
  List<Widget> _editToolExtras(
    BuildContext context, {
    Axis axis = Axis.horizontal,
  }) {
    final tool = controller.tool;
    // docked, Flatten sits in the Edit toolbar itself
    final flatten = _docked
        ? null
        : _groupActions(context, PdfEditToolGroup.edit).firstOrNull;
    if (tool == PdfEditTool.form) {
      return [
        if (flatten != null) ...[flatten, _MiniDivider(axis: axis)],
        PopupMenuButton<PdfFormFieldKind>(
          key: const ValueKey('pdf-form-field-type'),
          tooltip: pdfL10n(context).tbNewFieldType,
          icon: PdfIcon(switch (controller.newFormFieldKind) {
            PdfFormFieldKind.text => Icons.text_fields,
            PdfFormFieldKind.checkBox => Icons.check_box_outlined,
            PdfFormFieldKind.pushButton => Icons.smart_button,
            PdfFormFieldKind.radioGroup => Icons.radio_button_checked,
            PdfFormFieldKind.comboBox => Icons.arrow_drop_down_circle_outlined,
            PdfFormFieldKind.listBox => Icons.list_alt,
            PdfFormFieldKind.signature => Icons.draw_outlined,
          }),
          initialValue: controller.newFormFieldKind,
          onSelected: (kind) => controller.newFormFieldKind = kind,
          itemBuilder: (context) => [
            PopupMenuItem(
              key: const ValueKey('pdf-form-type-text'),
              value: PdfFormFieldKind.text,
              height: 34,
              child: Text(pdfL10n(context).tbTextFieldOption),
            ),
            PopupMenuItem(
              key: const ValueKey('pdf-form-type-checkbox'),
              value: PdfFormFieldKind.checkBox,
              height: 34,
              child: Text(pdfL10n(context).tbCheckBoxOption),
            ),
            PopupMenuItem(
              key: const ValueKey('pdf-form-type-button'),
              value: PdfFormFieldKind.pushButton,
              height: 34,
              child: Text(pdfL10n(context).tbImageButtonOption),
            ),
            for (final (kind, key, label) in [
              (
                PdfFormFieldKind.radioGroup,
                'radio',
                pdfL10n(context).propFieldTypeRadioGroup,
              ),
              (
                PdfFormFieldKind.comboBox,
                'combo',
                pdfL10n(context).propFieldTypeComboBox,
              ),
              (
                PdfFormFieldKind.listBox,
                'list',
                pdfL10n(context).propFieldTypeListBox,
              ),
              (
                PdfFormFieldKind.signature,
                'signature',
                pdfL10n(context).propFieldTypeSignature,
              ),
            ])
              PopupMenuItem(
                key: ValueKey('pdf-form-type-$key'),
                value: kind,
                height: 34,
                child: Text(label),
              ),
          ],
        ),
        IconButton(
          icon: const PdfIcon(Icons.layers_clear_outlined),
          tooltip: pdfL10n(context).tbFlattenFormBakeValues,
          onPressed:
              controller.acroForm == null ? null : () => _flattenForm(context),
        ),
      ];
    }
    if (tool == PdfEditTool.redact) {
      final findToRedact = widget.onFindToRedact;
      return [
        if (flatten != null) ...[flatten, _MiniDivider(axis: axis)],
        if (findToRedact != null)
          IconButton(
            key: const ValueKey('pdf-find-to-redact'),
            icon: const PdfIcon(Icons.manage_search),
            tooltip: pdfL10n(context).tbFindToRedact,
            onPressed: findToRedact,
          ),
        IconButton(
          key: const ValueKey('pdf-apply-redactions'),
          icon: const PdfIcon(Icons.check),
          tooltip: pdfL10n(context).tbApplyRedactionsTooltip,
          onPressed: controller.hasRedactionMarks
              ? () => _applyRedactions(context)
              : null,
        ),
      ];
    }
    return [if (flatten != null) flatten];
  }

  /// The strip shown while an annotation is selected: delete + edit-text,
  /// then the restyle settings that apply (colour, opacity, the tune
  /// popup carries stroke/font/etc).
  Widget _selectionStrip(BuildContext context) {
    if (controller.isCroppingImage) return _cropStrip(context);
    final selectedFieldName = controller.selectedWidgetFieldName;
    // with a floating style bar, the selection's styling lives there
    // instead; docked, this strip *is* the properties bar's content
    final settings = _separateStyleBar && !_docked
        ? const <Widget>[]
        : _selectionStyle(context, axis: _stripAxis);
    final strip = _intrinsicStrip(
      _stripFlex([
        Padding(
          padding: _stripAxis == Axis.horizontal
              ? const EdgeInsets.fromLTRB(12, 7, 10, 7)
              : const EdgeInsets.fromLTRB(7, 12, 7, 10),
          child: _stripFlex([
            _StripLabel(
              selectedFieldName == null
                  ? pdfL10n(context).tbSelectionCount(
                      controller.selectedAnnotationSlots.length)
                  : pdfL10n(context).tbFieldNamed(selectedFieldName),
              axis: _stripAxis,
            ),
            if (selectedFieldName != null)
              ..._selectedFormFieldActions(context)
            else
              IconButton(
                key: const ValueKey('pdf-delete-selected'),
                icon: const PdfIcon(Icons.delete_outline),
                tooltip: pdfL10n(context).tbDeleteAnnotations(
                    controller.selectedAnnotationSlots.length),
                onPressed: controller.deleteSelected,
              ),
            if (controller.canCropSelected)
              IconButton(
                key: const ValueKey('pdf-crop-image'),
                icon: const PdfIcon(Icons.crop),
                tooltip: pdfL10n(context).tbCropImage,
                onPressed: controller.beginImageCrop,
              ),
            if (controller.canEditSelectedText)
              IconButton(
                key: const ValueKey('pdf-edit-selected-text'),
                icon: const PdfIcon(Icons.edit),
                tooltip: pdfL10n(context).tbEditAnnotationText,
                onPressed: () => _editSelectedText(context),
              ),
            if (controller.canRestyleSelectedText)
              IconButton(
                key: const ValueKey('pdf-autosize-text-box'),
                icon: const PdfIcon(Icons.fit_screen),
                tooltip: pdfL10n(context).tbAutosizeTextBox,
                onPressed: controller.autosizeSelectedTextBox,
              ),
            if (controller.canAutosizeSelectedTextFont)
              IconButton(
                key: const ValueKey('pdf-autosize-text-font'),
                icon: const PdfIcon(Icons.format_size),
                tooltip: pdfL10n(context).tbAutosizeTextFont,
                onPressed: controller.autosizeSelectedTextFont,
              ),
          ]),
        ),
        if (controller.canAlignSelected) ...[
          _StripDivider(axis: _stripAxis),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
            child: _alignmentCluster(context, axis: _stripAxis),
          ),
        ],
        if (settings.isNotEmpty) ...[
          _StripDivider(axis: _stripAxis),
          Padding(
            padding: _stripAxis == Axis.horizontal
                ? const EdgeInsets.fromLTRB(10, 7, 12, 7)
                : const EdgeInsets.fromLTRB(7, 10, 7, 12),
            child: _stripFlex(settings),
          ),
        ],
      ]),
    );
    return _centeredCard(
      context,
      padding: EdgeInsets.zero,
      scrollDirection: _stripAxis,
      child: strip,
    );
  }

  /// The restyle controls for the current annotation selection.
  List<Widget> _selectionStyle(
    BuildContext context, {
    Axis axis = Axis.horizontal,
  }) {
    final canRestyle = controller.canRestyleSelected;
    return [
      if (widget.showColor && canRestyle) ..._colorCluster(context),
      if (widget.showColor && canRestyle && widget.showStyle)
        _MiniDivider(axis: axis),
      if (canRestyle) _opacitySlider(context),
      ..._tuneTrailing(
        context,
        _selectionStyleFields(),
        axis: axis,
      ),
    ];
  }

  /// The toolbar shown while the interactive image-crop tool is armed: a
  /// label, a reset-crop action, then cancel/apply. The on-page crop overlay
  /// carries its own confirm/cancel chips; these mirror them for keyboard and
  /// pointer users who reach for the toolbar.
  Widget _cropStrip(BuildContext context) {
    final l10n = pdfL10n(context);
    final hasCrop = controller.selectedHasCrop;
    final strip = _intrinsicStrip(
      _stripFlex([
        Padding(
          padding: _stripAxis == Axis.horizontal
              ? const EdgeInsets.fromLTRB(12, 7, 4, 7)
              : const EdgeInsets.fromLTRB(7, 12, 7, 4),
          child: _stripFlex([
            _StripLabel(l10n.tbCroppingImage, axis: _stripAxis),
            if (hasCrop)
              IconButton(
                key: const ValueKey('pdf-crop-reset'),
                icon: const PdfIcon(Icons.restart_alt),
                tooltip: l10n.tbCropReset,
                onPressed: () {
                  controller.cancelImageCrop();
                  controller.resetSelectedImageCrop();
                },
              ),
          ]),
        ),
        _StripDivider(axis: _stripAxis),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
          child: _stripFlex([
            IconButton(
              key: const ValueKey('pdf-crop-cancel-toolbar'),
              icon: const PdfIcon(Icons.close),
              tooltip: l10n.tbCropCancel,
              onPressed: controller.cancelImageCrop,
            ),
            IconButton(
              key: const ValueKey('pdf-crop-apply-toolbar'),
              icon: const PdfIcon(Icons.check),
              tooltip: l10n.tbCropApply,
              onPressed: controller.commitImageCrop,
            ),
          ]),
        ),
      ]),
    );
    return _centeredCard(
      context,
      padding: EdgeInsets.zero,
      scrollDirection: _stripAxis,
      child: strip,
    );
  }

  /// The align/distribute buttons shown while two or more annotations are
  /// selected: edge + centre alignment, then even-spacing distribution
  /// (which needs three, so those disable below that). Each button defers
  /// to [PdfEditingController.alignSelected].
  Widget _alignmentCluster(
    BuildContext context, {
    Axis axis = Axis.horizontal,
  }) {
    final canDistribute = controller.canDistributeSelected;
    return Flex(direction: axis, mainAxisSize: MainAxisSize.min, children: [
      _alignButton(PdfAlignment.left, Icons.align_horizontal_left,
          pdfL10n(context).tbAlignLeft),
      _alignButton(PdfAlignment.horizontalCenter, Icons.align_horizontal_center,
          pdfL10n(context).tbAlignHorizontalCenters),
      _alignButton(PdfAlignment.right, Icons.align_horizontal_right,
          pdfL10n(context).tbAlignRight),
      _MiniDivider(axis: axis),
      _alignButton(PdfAlignment.top, Icons.align_vertical_top,
          pdfL10n(context).tbAlignTop),
      _alignButton(PdfAlignment.verticalCenter, Icons.align_vertical_center,
          pdfL10n(context).tbAlignVerticalCenters),
      _alignButton(PdfAlignment.bottom, Icons.align_vertical_bottom,
          pdfL10n(context).tbAlignBottom),
      _MiniDivider(axis: axis),
      _alignButton(
          PdfAlignment.distributeHorizontal,
          Icons.horizontal_distribute,
          pdfL10n(context).tbDistributeHorizontally,
          enabled: canDistribute),
      _alignButton(PdfAlignment.distributeVertical, Icons.vertical_distribute,
          pdfL10n(context).tbDistributeVertically,
          enabled: canDistribute),
    ]);
  }

  /// One alignment button. Disabled buttons (distribution with too few
  /// annotations) still render so the cluster's layout stays stable.
  Widget _alignButton(PdfAlignment alignment, IconData icon, String tooltip,
      {bool enabled = true}) {
    return IconButton(
      key: ValueKey('pdf-align-${alignment.name}'),
      icon: PdfIcon(icon),
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      onPressed: enabled ? () => controller.alignSelected(alignment) : null,
    );
  }

  /// The strip shown while a page-content element is selected.
  Widget _elementStrip(BuildContext context) {
    final strip = _stripFlex([
      _StripLabel(pdfL10n(context).tbElement, axis: _stripAxis),
      IconButton(
        icon: const PdfIcon(Icons.delete_outline),
        tooltip: pdfL10n(context).tbDeleteElement,
        onPressed: controller.deleteSelectedElement,
      ),
      if (controller.canEditSelectedElementText) ...[
        IconButton(
          key: const ValueKey('pdf-replace-element-text'),
          icon: const PdfIcon(Icons.edit),
          tooltip: pdfL10n(context).tbReplaceText,
          onPressed: () => _editElementText(context),
        ),
        IconButton(
          key: const ValueKey('pdf-style-element-text'),
          icon: const PdfIcon(Icons.format_color_text),
          tooltip: pdfL10n(context).tbEditTextStyle,
          onPressed: () => _editElementTextStyle(context),
        ),
        IconButton(
          key: const ValueKey('pdf-reflow-element-text'),
          icon: const PdfIcon(Icons.wrap_text),
          tooltip: pdfL10n(context).tbReflowParagraph,
          onPressed: () => _reflowElementText(context),
        ),
        IconButton(
          key: const ValueKey('pdf-convert-element-text-to-free-text'),
          icon: const PdfIcon(Icons.text_fields),
          tooltip: pdfL10n(context).tbConvertToFreeText,
          onPressed: controller.convertSelectedElementTextToFreeText,
        ),
      ],
      if (controller.canReplaceSelectedElementImage &&
          widget.onExportSelectedContentImage != null)
        IconButton(
          key: const ValueKey('pdf-save-element-image'),
          icon: _exportingElementImage
              ? const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const PdfIcon(Icons.download_outlined),
          tooltip: pdfL10n(context).tbSaveImage,
          onPressed: _exportingElementImage
              ? null
              : () => _exportElementImage(context),
        ),
      if (controller.canReplaceSelectedElementImage &&
          widget.imagePicker != null)
        IconButton(
          key: const ValueKey('pdf-replace-element-image'),
          icon: _replacingElementImage
              ? const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const PdfIcon(Icons.image_outlined),
          tooltip: pdfL10n(context).tbReplaceImage,
          onPressed: _replacingElementImage
              ? null
              : () => _replaceElementImage(context),
        ),
    ]);
    return _centeredCard(
      context,
      padding: const EdgeInsets.fromLTRB(12, 7, 12, 7),
      scrollDirection: _stripAxis,
      child: strip,
    );
  }

  // ---- inline settings clusters -------------------------------------------

  /// The palette swatches + custom-colour picker + eyedropper. Empty when
  /// [PdfEditingToolbar.showColor] is off.
  List<Widget> _colorCluster(BuildContext context) {
    if (!widget.showColor) return const [];
    final scheme = Theme.of(context).colorScheme;
    // with a restylable selection the swatches show - and change - its
    // colour; otherwise the creation default
    final current = controller.displayColor;
    return [
      for (final color in widget.palette)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          // a swatch tapped while a text box is being typed into recolours
          // that box: count the tap as inside the field, so it doesn't blur
          // (and commit) the editor before the colour lands
          child: TextFieldTapRegion(
              child: InkWell(
            onTap: () => _applyColor(color),
            customBorder: const CircleBorder(),
            child: Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(
                  color: current == color ? scheme.primary : scheme.outline,
                  width: current == color ? 3 : 1,
                ),
              ),
            ),
          )),
        ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Tooltip(
          message: pdfL10n(context).tbMoreColors,
          // like the swatches: the press must not blur an open text box
          child: TextFieldTapRegion(
              child: Material(
            key: const ValueKey('pdf-more-colors'),
            color: Colors.transparent,
            shape: CircleBorder(side: BorderSide(color: scheme.outline)),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () async {
                // the picker takes focus: hold the open text box's commit so
                // the picked colour restyles it instead of landing after it
                // closed
                final hold = controller.textEditSession?.holdCommit();
                try {
                  final picked = await pickEditingColor(context, controller,
                      initial: current);
                  if (picked != null) _applyColor(picked);
                } finally {
                  hold?.release();
                }
              },
              child: SizedBox(
                width: 36,
                height: 36,
                child: Center(
                  child:
                      PdfIcon(Icons.palette_outlined, color: current, size: 20),
                ),
              ),
            ),
          )),
        ),
      ),
      IconButton(
        icon: const PdfIcon(Icons.colorize),
        tooltip: pdfL10n(context).tbPickColorFromPage,
        isSelected: controller.isPickingColor,
        onPressed: () => controller.isPickingColor
            ? controller.cancelColorPick()
            : controller.startColorPick(),
      ),
    ];
  }

  /// Four quick stroke-width presets. The precise slider stays in the
  /// tune popup; these set the common weights in one tap. The freehand
  /// highlighter offers its own broader weights - see [_StrokeScale].
  Widget _strokePresets(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final restyling = controller.canRestyleSelected;
    final current = restyling
        ? (controller.selectedAnnotationStyle?.strokeWidth ??
            controller.preferences.strokeWidth)
        : controller.preferences.strokeWidth;
    final scale = _StrokeScale.of(controller, current);
    void set(double w) {
      controller.preferences.strokeWidth = w;
      if (restyling) controller.restyleSelected(strokeWidth: w);
    }

    return Flex(
        direction: _stripAxis,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final w in scale.presets)
            Tooltip(
              message: pdfL10n(context).tbStrokeWidthPreset(
                  w.toStringAsFixed(w == w.roundToDouble() ? 0 : 1)),
              child: InkWell(
                onTap: () => set(w),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  width: 36,
                  height: _sideStrip ? 26 : 32,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: (current - w).abs() < 0.4
                        ? scheme.primary.withValues(alpha: 0.16)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Container(
                    width: 20,
                    height: scale.barHeight(w),
                    decoration: BoxDecoration(
                      color: (current - w).abs() < 0.4
                          ? scheme.primary
                          : scheme.onSurfaceVariant,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ),
            ),
        ]);
  }

  /// A compact inline opacity slider with a percentage readout. While an
  /// annotation is selected it restyles it on release (one revision per
  /// gesture); otherwise it sets the creation default live.
  Widget _opacitySlider(BuildContext context) {
    final restyling = controller.canRestyleSelected;
    final value = _dragOpacity ??
        (restyling ? controller.selectedAnnotationStyle?.opacity : null) ??
        controller.preferences.opacity;
    // a side strip stands the slider up (opaque at the top) rather than
    // widening the whole column to fit it
    final side = _sideStrip;
    final slider = SizedBox(
      width: side ? 72 : 96,
      child: SliderTheme(
        data: SliderTheme.of(context).copyWith(
          trackHeight: 4,
          overlayShape: SliderComponentShape.noOverlay,
        ),
        child: Slider(
          key: const ValueKey('pdf-strip-opacity-slider'),
          value: value.clamp(0.1, 1),
          min: 0.1,
          max: 1,
          onChanged: (v) {
            setState(() => _dragOpacity = v);
            if (!restyling) controller.preferences.opacity = v;
          },
          onChangeEnd: (v) {
            controller.preferences.opacity = v;
            if (restyling) controller.restyleSelected(opacity: v);
            setState(() => _dragOpacity = null);
          },
        ),
      ),
    );
    return Flex(
        direction: _stripAxis,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: side
                ? const EdgeInsets.only(bottom: 6)
                : const EdgeInsetsDirectional.only(end: 2),
            child: const PdfIcon(Icons.opacity, size: 18),
          ),
          if (side) RotatedBox(quarterTurns: 3, child: slider) else slider,
          PdfSliderValueField(
            value: value,
            min: 0.1,
            max: 1,
            // a true ratio: typeable down to 0%, never past 100%
            fieldMin: 0,
            fieldMax: 1,
            width: 40,
            display: (v) => '${(v * 100).round()}%',
            parse: _parsePercent,
            onSubmit: (v) {
              controller.preferences.opacity = v;
              if (restyling) controller.restyleSelected(opacity: v);
              setState(() => _dragOpacity = null);
            },
          ),
        ]);
  }

  /// The measure scale chip - its ratio label, opening the calibration
  /// dialog on tap.
  Widget _scaleChip(BuildContext context) {
    final l10n = pdfL10n(context);
    if (_sideStrip) {
      return IconButton(
        key: const ValueKey('pdf-measure-scale'),
        icon: const PdfIcon(Icons.square_foot),
        tooltip: '${l10n.tbScale} '
            '${controller.preferences.measurementScale?.ratioLabel ?? l10n.tbSetEllipsis}',
        onPressed: () => _setScale(context),
      );
    }
    return _SettingChip(
      key: const ValueKey('pdf-measure-scale'),
      leading: pdfL10n(context).tbScale,
      value: controller.preferences.measurementScale?.ratioLabel ??
          pdfL10n(context).tbSetEllipsis,
      onTap: () => _setScale(context),
    );
  }

  Widget _takeoffButton(BuildContext context) {
    return _LabeledToolButton(
      key: const ValueKey('pdf-takeoff-totals'),
      iconOnly: _iconOnlyLabels,
      icon: Icons.functions,
      label: pdfL10n(context).tbTotals,
      tooltip: pdfL10n(context).tbTakeoffTotals,
      active: false,
      onTap: () => _showTakeoffPanel(context),
    );
  }

  void _showTakeoffPanel(BuildContext context) {
    PdfEditorPresenter.of(context).sheet<void>(
      context,
      PdfSheetRequest<void>(
        builder: (context) => SafeArea(
          child: SingleChildScrollView(
            child: PdfTakeoffPanel(controller: controller),
          ),
        ),
      ),
    );
  }

  /// The tune popup trigger (and nothing else), or empty when
  /// [PdfEditingToolbar.showStyle] is off or [fields] carries nothing
  /// relevant. A font context renders the trigger as the design's font chip
  /// rather than the gear icon, unless [compactTrigger] requests the mobile
  /// icon-only treatment.
  List<Widget> _tuneTrailing(
    BuildContext context,
    _StyleFields fields, {
    bool compactTrigger = false,
    bool toolColor = false,
    Axis axis = Axis.horizontal,
  }) {
    if (!widget.showStyle || (fields.isEmpty && !toolColor)) return const [];
    return [
      ..._inlineStyleControls(context, fields, axis: axis),
      if (fields.font) _MiniDivider(axis: axis),
      _StyleMenu(
        controller: controller,
        palette: widget.palette,
        showColor: widget.showColor,
        fields: fields,
        toolColor: toolColor,
        fontChipTrigger:
            fields.font && !compactTrigger && axis == Axis.horizontal,
        fontPicker: widget.fontPicker,
      ),
      ..._inlineTextControls(context, fields, axis: axis),
    ];
  }

  /// The tune popup's most-used rows, out on the docked properties bar
  /// itself: shape fill, line type and the line endings. The bar is a full
  /// window width and fixed height, so there is room to show them rather
  /// than make every arrowhead or fill change a trip into the popup (which
  /// still holds them, with the rest). Floating strips and side rails are
  /// short of room and keep them in the popup.
  List<Widget> _inlineStyleControls(
    BuildContext context,
    _StyleFields fields, {
    Axis axis = Axis.horizontal,
  }) {
    if (!_docked || !_bareCards || axis != Axis.horizontal) return const [];
    final l10n = pdfL10n(context);
    final controls = <Widget>[
      if (fields.shapeFill && widget.showColor)
        _InlineFillButton(
          key: const ValueKey('pdf-inline-fill'),
          label: l10n.tbFill,
          value: controller.canFillSelected
              ? controller.selectedShapeFill
              : controller.preferences.shapeFillColor,
          palette: widget.palette,
          onChanged: (color) {
            controller.preferences.shapeFillColor = color;
            if (controller.canFillSelected) {
              controller.restyleSelected(fill: (color,));
            }
          },
          pickColor: (context, initial) =>
              pickEditingColor(context, controller, initial: initial),
        ),
      if (fields.lineType)
        Tooltip(
          message: l10n.tbLineType,
          child: PdfDropdown<PdfLineStyle>(
            key: const ValueKey('pdf-inline-line-type'),
            isDense: true,
            underline: const SizedBox.shrink(),
            value: controller.canRestyleSelected
                ? (controller.selectedLineStyle ??
                    controller.preferences.lineStyle)
                : controller.preferences.lineStyle,
            // the bar's own type size, not a form field's
            selectedItemBuilder: (context) => [
              for (final style in PdfLineStyle.values)
                Text(pdfLineStyleLabel(context, style),
                    style: Theme.of(context).textTheme.bodyMedium),
            ],
            items: [
              for (final style in PdfLineStyle.values)
                PdfDropdownItem(
                  value: style,
                  key: ValueKey('pdf-inline-line-type-${style.name}'),
                  label: pdfLineStyleLabel(context, style),
                ),
            ],
            onChanged: (value) {
              controller.preferences.lineStyle = value;
              if (controller.canRestyleSelected &&
                  controller.canSetLineStyleSelected) {
                controller.restyleSelected(lineStyle: value);
              }
            },
          ),
        ),
      if (fields.lineEndings)
        ...() {
          final selected = controller.canSetLineEndings;
          final (start, end) = selected
              ? controller.selectedLineEndings!
              : (
                  controller.preferences.lineStartEnding,
                  controller.preferences.lineEndEnding,
                );
          return [
            _inlineLineEnding(
              context,
              key: 'pdf-inline-line-start',
              tooltip: l10n.tbLineStart,
              atEnd: false,
              value: start,
              onChanged: (ending) {
                controller.preferences.lineStartEnding = ending;
                if (controller.canSetLineEndings) {
                  controller.setSelectedLineEndings(start: ending);
                }
              },
            ),
            _inlineLineEnding(
              context,
              key: 'pdf-inline-line-end',
              tooltip: l10n.tbLineEnd,
              atEnd: true,
              value: end,
              onChanged: (ending) {
                controller.preferences.lineEndEnding = ending;
                if (controller.canSetLineEndings) {
                  controller.setSelectedLineEndings(end: ending);
                }
              },
            ),
          ];
        }(),
    ];
    if (controls.isEmpty) return const [];
    return [
      _MiniDivider(axis: axis),
      for (final control in controls)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: control,
        ),
    ];
  }

  /// The tune popup's text style rows that change most often - bold /
  /// italic and alignment - after the font chip on the docked properties
  /// bar, for a text tool, a selected text box or a measurement caption.
  List<Widget> _inlineTextControls(
    BuildContext context,
    _StyleFields fields, {
    Axis axis = Axis.horizontal,
  }) {
    if (!_docked || !_bareCards || axis != Axis.horizontal || !fields.font) {
      return const [];
    }
    final caption = controller.selectedMeasurementCaptionStyle;
    return [
      FontStyleToggles(
        key: const ValueKey('pdf-inline-font-style'),
        font: controller.selectedTextStyle?.font ??
            caption?.font ??
            controller.fontFamily,
        onChanged: (font) {
          controller.fontFamily = font; // the new default either way
          if (controller.restyleEditingTextSelection(font: font)) return;
          if (controller.canRestyleSelectedText) {
            controller.restyleSelectedText(font: font);
          } else if (controller.canRestyleMeasurementCaption) {
            controller.setSelectedMeasurementCaption(font: font);
          }
        },
      ),
      // a caption follows its measurement line, so it has no alignment
      if (caption == null) ...[
        _MiniDivider(axis: axis),
        TextAlignToggles(
          key: const ValueKey('pdf-inline-text-align'),
          align: controller.selectedTextAlign ??
              controller.preferences.textAlign ??
              PdfTextAlign.left,
          onChanged: controller.setSelectedTextAlign,
        ),
      ],
    ];
  }

  /// One line-ending picker for the properties bar: each choice drawn as the
  /// ending on a short segment (named in the menu), [atEnd] orienting it.
  Widget _inlineLineEnding(
    BuildContext context, {
    required String key,
    required String tooltip,
    required bool atEnd,
    required PdfLineEnding value,
    required ValueChanged<PdfLineEnding> onChanged,
  }) {
    final color = Theme.of(context).colorScheme.onSurface;
    Widget preview(PdfLineEnding ending) => SizedBox(
          width: 36,
          height: 14,
          child: CustomPaint(
            painter: _LineEndingPainter(ending, atEnd: atEnd, color: color),
          ),
        );
    return Tooltip(
      message: tooltip,
      child: PdfDropdown<PdfLineEnding>(
        key: ValueKey(key),
        isDense: true,
        underline: const SizedBox.shrink(),
        value: value,
        selectedItemBuilder: (context) => [
          for (final ending in PdfLineEnding.values) preview(ending),
        ],
        items: [
          for (final ending in PdfLineEnding.values)
            PdfDropdownItem(
              value: ending,
              key: ValueKey('$key-${ending.name}'),
              label: pdfLineEndingLabel(context, ending),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                preview(ending),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(pdfLineEndingLabel(context, ending),
                      overflow: TextOverflow.ellipsis),
                ),
              ]),
            ),
        ],
        onChanged: onChanged,
      ),
    );
  }

  /// The style controls relevant to [group]'s active tool - see
  /// [_StyleFields]. Drives the tune popup so a rectangle never offers a
  /// font picker, ink never offers line endings, and so on.
  _StyleFields _groupStyleFields(_ToolGroup group) {
    final tool = controller.tool;
    // An armed tool owns exactly which controls it exposes - the per-tool
    // capability booleans that used to live here now live in the tool's
    // [PdfEditToolBehavior].
    if (tool != null && _groupForTool(tool)?.id == group.id) {
      return PdfEditToolBehavior.of(tool).styleFields;
    }
    // No in-group armed tool: the strip is open on its own (Select or Markup,
    // a Draw strip over a selection, or a group opened before its default
    // tool armed). Fall back to the group's resting controls.
    switch (group.kind) {
      case PdfEditToolGroup.draw:
        return viewerController.hasSelection
            ? const _StyleFields(opacity: true)
            : const _StyleFields(stroke: true, opacity: true);
      case PdfEditToolGroup.shapes:
        return const _StyleFields(
          stroke: true,
          strokeColor: true,
          opacity: true,
          lineType: true,
          lineScale: true,
        );
      case PdfEditToolGroup.insert:
        return const _StyleFields(opacity: true, font: true, boxColors: true);
      case PdfEditToolGroup.measure:
        return const _StyleFields(stroke: true, opacity: true, font: true);
      case PdfEditToolGroup.markup:
        return const _StyleFields(opacity: true);
      default:
        return const _StyleFields();
    }
  }

  /// The style controls relevant to the current annotation selection - by
  /// the primary selection's subtype, gated by what can actually restyle.
  _StyleFields _selectionStyleFields() {
    final annotation = controller.selectedAnnotation;
    if (annotation == null) return const _StyleFields();
    final behavior = annotation.behavior;
    final canStroke = controller.canRestyleSelected;
    switch (annotation.subtype) {
      case 'Widget':
        // a form text field: its own style block, nothing else
        return _StyleFields(formField: controller.canStyleSelectedFormField);
      case 'FreeText':
        final text = controller.canRestyleSelectedText;
        return _StyleFields(
            opacity: behavior.supportsOpacity, font: text, boxColors: text);
      case 'Square':
      case 'Circle':
      case 'Polygon':
        return _StyleFields(
            stroke: canStroke && behavior.supportsStrokeWidth,
            // the outline colour of shapes and revision clouds
            strokeColor: canStroke && behavior.supportsStrokeWidth,
            opacity: behavior.supportsOpacity,
            // only a rectangle rounds its corners
            cornerRadius: controller.canRoundSelectedCorners,
            // a /Polygon area measurement carries a caption font
            font: controller.canRestyleMeasurementCaption,
            lineType: controller.canSetLineStyleSelected,
            lineScale: controller.canSetLineStyleSelected,
            shapeFill: controller.canFillSelected);
      case 'Line':
      case 'PolyLine':
        return _StyleFields(
            stroke: canStroke && behavior.supportsStrokeWidth,
            strokeColor: canStroke && behavior.supportsStrokeWidth,
            opacity: behavior.supportsOpacity,
            // a measurement (/Line distance, /PolyLine perimeter) carries one
            font: controller.canRestyleMeasurementCaption,
            lineType: controller.canSetLineStyleSelected,
            lineScale: controller.canSetLineStyleSelected,
            lineEndings: controller.canSetLineEndings);
      case 'Ink':
        return _StyleFields(
            stroke: canStroke && behavior.supportsStrokeWidth,
            strokeColor: canStroke && behavior.supportsStrokeWidth,
            opacity: behavior.supportsOpacity);
      default:
        // Markup and stamps expose opacity; notes and foreign subtypes do not.
        return _StyleFields(opacity: behavior.supportsOpacity);
    }
  }

  // ---- mobile: collapsed dock + bottom sheet ------------------------------

  Widget _buildMobile(BuildContext context, {required double width}) {
    final scheme = Theme.of(context).colorScheme;
    final activeChoice = _activeToolChoice;
    final compactToolLabel = controller.selectedElement != null;
    return Container(
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 6) +
          EdgeInsets.only(bottom: MediaQuery.of(context).padding.bottom),
      child: SafeArea(
        top: false,
        child: Row(children: [
          if (widget.showUndoRedo) ...[
            IconButton(
              key: const ValueKey('pdf-undo'),
              icon: const PdfIcon(Icons.undo),
              tooltip: _historyTooltip(context, redo: false),
              visualDensity: VisualDensity.compact,
              onPressed: controller.canUndo ? controller.undo : null,
            ),
            IconButton(
              key: const ValueKey('pdf-redo'),
              icon: const PdfIcon(Icons.redo),
              tooltip: _historyTooltip(context, redo: true),
              visualDensity: VisualDensity.compact,
              onPressed: controller.canRedo ? controller.redo : null,
            ),
          ],
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
                constraints:
                    const BoxConstraints(maxWidth: _mobileToolSwitcherMaxWidth),
                child: LayoutBuilder(builder: (context, constraints) {
                  // On narrow phones the undo/redo buttons, tool actions, and
                  // Tools handle can leave less than one icon's width here.
                  // Keep the switcher usable by progressively dropping its
                  // label and chevron instead of overflowing.
                  if (constraints.maxWidth < 22) {
                    return const SizedBox.shrink();
                  }
                  final mainWidth = constraints.maxWidth;
                  final horizontalPadding = mainWidth >= 36
                      ? 7.0
                      : ((mainWidth - 22) / 2).clamp(0.0, 7.0).toDouble();
                  final showLabel = !compactToolLabel && mainWidth >= 100;
                  final showChevron = mainWidth >= 54;
                  final recent = _previousVisibleTools;
                  final activeLabel = _activeToolLabel(context, activeChoice);
                  final switchLabel = recent.isEmpty
                      ? '$activeLabel, ${pdfL10n(context).tbTools}'
                      : '$activeLabel, ${pdfL10n(context).propRecentlyUsed}';
                  return Material(
                    key: const ValueKey('pdf-mobile-current-tool-surface'),
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(5),
                    clipBehavior: Clip.antiAlias,
                    child: Semantics(
                      button: true,
                      label: switchLabel,
                      child: InkWell(
                        key: const ValueKey('pdf-mobile-current-tool'),
                        onTap: () => _openRecentTools(context),
                        child: SizedBox(
                          width: double.infinity,
                          height: 40,
                          child: ExcludeSemantics(
                            child: Padding(
                              padding: EdgeInsets.symmetric(
                                  horizontal: horizontalPadding),
                              child: Row(children: [
                                PdfIcon(_activeToolIcon(activeChoice),
                                    size: 22, color: scheme.primary),
                                if (showLabel) ...[
                                  const SizedBox(width: 7),
                                  Expanded(
                                    child: Text(
                                      activeLabel,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      softWrap: false,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 14,
                                      ),
                                    ),
                                  ),
                                ] else
                                  const Spacer(),
                                if (showChevron)
                                  PdfIcon(Icons.expand_less,
                                      size: 17, color: scheme.primary),
                              ]),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ),
          ),
          ..._mobileTrailing(context),
          const SizedBox(width: 6),
          _GroupChip.toolsHandle(
            key: const ValueKey('pdf-tools-handle'),
            compact: width < 360,
            onTap: () => _openToolSheet(context),
          ),
        ]),
      ),
    );
  }

  /// The mobile dock's trailing cluster, between the active-tool label and
  /// the Tools handle. It shows only what's relevant to the moment so the
  /// colour swatches never sit dead next to a tool that ignores them.
  /// A selected annotation gets its own quick actions (delete, edit text) -
  /// the better use of the space the request asks for, since those were
  /// otherwise unreachable from the dock; an armed colour-using tool gets
  /// the swatches; anything else leaves the space to the tool label.
  List<Widget> _mobileTrailing(BuildContext context) {
    if (controller.hasAnnotationSelection) {
      if (controller.selectedWidgetFieldName != null) {
        return _selectedFormFieldMobileActions(context);
      }
      return [
        IconButton(
          key: const ValueKey('pdf-delete-selected'),
          icon: const PdfIcon(Icons.delete_outline),
          tooltip: pdfL10n(context)
              .tbDeleteAnnotations(controller.selectedAnnotationSlots.length),
          visualDensity: VisualDensity.compact,
          onPressed: controller.deleteSelected,
        ),
        if (controller.canEditSelectedText)
          IconButton(
            key: const ValueKey('pdf-edit-selected-text'),
            icon: const PdfIcon(Icons.edit),
            tooltip: pdfL10n(context).tbEditAnnotationText,
            visualDensity: VisualDensity.compact,
            onPressed: () => _editSelectedText(context),
          ),
        // the tune popup restyles the selection (stroke/opacity/font/colour) -
        // reachable from the dock, mirroring the desktop selection strip
        ..._tuneTrailing(
          context,
          _selectionStyleFields(),
          compactTrigger: true,
        ),
      ];
    }
    if (controller.selectedElement != null) {
      return [
        IconButton(
          key: const ValueKey('pdf-mobile-delete-element'),
          icon: const PdfIcon(Icons.delete_outline),
          tooltip: pdfL10n(context).tbDeleteElement,
          visualDensity: VisualDensity.compact,
          onPressed: controller.deleteSelectedElement,
        ),
        if (controller.canEditSelectedElementText) ...[
          // the mobile dock is width-constrained, so its single edit button
          // opens the styled editor (a superset of plain replace - it edits
          // the text and, optionally, its colour/size/weight).
          IconButton(
            key: const ValueKey('pdf-replace-element-text'),
            icon: const PdfIcon(Icons.format_color_text),
            tooltip: pdfL10n(context).tbEditTextStyle,
            visualDensity: VisualDensity.compact,
            onPressed: () => _editElementTextStyle(context),
          ),
          // the less frequent text actions share one menu so the dock keeps
          // its width on a narrow phone
          PopupMenuButton<_ElementTextAction>(
            key: const ValueKey('pdf-mobile-element-text-more'),
            tooltip: pdfL10n(context).overlayMore,
            icon: const PdfIcon(Icons.more_vert),
            onSelected: (action) {
              switch (action) {
                case _ElementTextAction.reflow:
                  _reflowElementText(context);
                case _ElementTextAction.convertToFreeText:
                  controller.convertSelectedElementTextToFreeText();
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem(
                key: const ValueKey('pdf-reflow-element-text'),
                value: _ElementTextAction.reflow,
                child: ListTile(
                  leading: const PdfIcon(Icons.wrap_text),
                  title: Text(pdfL10n(context).tbReflowParagraph),
                ),
              ),
              PopupMenuItem(
                key: const ValueKey('pdf-convert-element-text-to-free-text'),
                value: _ElementTextAction.convertToFreeText,
                child: ListTile(
                  leading: const PdfIcon(Icons.text_fields),
                  title: Text(pdfL10n(context).tbConvertToFreeText),
                ),
              ),
            ],
          ),
        ],
        if (controller.canReplaceSelectedElementImage &&
            widget.onExportSelectedContentImage != null)
          IconButton(
            key: const ValueKey('pdf-save-element-image'),
            icon: _exportingElementImage
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const PdfIcon(Icons.download_outlined),
            tooltip: pdfL10n(context).tbSaveImage,
            visualDensity: VisualDensity.compact,
            onPressed: _exportingElementImage
                ? null
                : () => _exportElementImage(context),
          ),
        if (controller.canReplaceSelectedElementImage &&
            widget.imagePicker != null)
          IconButton(
            key: const ValueKey('pdf-replace-element-image'),
            icon: _replacingElementImage
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const PdfIcon(Icons.image_outlined),
            tooltip: pdfL10n(context).tbReplaceImage,
            visualDensity: VisualDensity.compact,
            onPressed: _replacingElementImage
                ? null
                : () => _replaceElementImage(context),
          ),
      ];
    }
    final tune = _mobileTuneTrailing(context);
    if (widget.showColor && controller.toolUsesColor) {
      // The tune popup carries the full palette (see [_mobileTuneTrailing]),
      // so a couple of quick swatches beside it are enough - and dropping the
      // third keeps the whole cluster (swatches + tune) inside the narrow dock
      // without overflowing.
      return [
        ..._mobileSwatches(context, count: tune.isEmpty ? 3 : 2),
        ...tune
      ];
    }
    return tune;
  }

  /// The tune popup trigger for the mobile dock's armed tool, or empty when
  /// no tool is armed or its controls carry nothing to tune. Mirrors the
  /// desktop strip's [_tuneTrailing] so the same stroke/opacity/font sliders
  /// are one tap away on a phone. Unlike the desktop strip, the dock has room
  /// for only a couple of swatches, so the popup also carries the tool's full
  /// colour row (palette + custom picker) - otherwise a pen or highlighter
  /// could only reach the rest of the palette from the tool sheet.
  List<Widget> _mobileTuneTrailing(BuildContext context) {
    final group = controller.markupTool != null
        ? _groupForMarkup(controller.markupTool!)
        : _groupForTool(controller.tool);
    if (group == null) return const [];
    return _tuneTrailing(
      context,
      _groupStyleFields(group),
      compactTrigger: true,
      toolColor: controller.toolUsesColor,
    );
  }

  /// The first [count] palette swatches, sized for the mobile dock.
  List<Widget> _mobileSwatches(BuildContext context, {int count = 3}) {
    final scheme = Theme.of(context).colorScheme;
    final current = controller.displayColor;
    var i = 0;
    return [
      for (final color in widget.palette.take(count))
        Padding(
          key: ValueKey('pdf-mobile-swatch-${i++}'),
          padding: const EdgeInsets.symmetric(horizontal: 3),
          // inside the text field's tap group: see _colorCluster
          child: TextFieldTapRegion(
              child: InkWell(
            onTap: () => _applyColor(color),
            customBorder: const CircleBorder(),
            child: Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(
                  color: current == color ? scheme.primary : scheme.outline,
                  width: current == color ? 3 : 1,
                ),
              ),
            ),
          )),
        ),
    ];
  }

  IconData _activeToolIcon(_ToolChoice choice) {
    if (choice.tool == null && choice.markup == null) {
      return Icons.pan_tool_alt;
    }
    for (final group in _groups) {
      for (final entry in group.tools) {
        if (entry.tool == choice.tool && entry.markup == choice.markup) {
          return entry.icon;
        }
      }
    }
    return Icons.near_me;
  }

  String _activeToolLabel(BuildContext context, _ToolChoice choice) {
    final markup = choice.markup;
    if (markup != null) return _markupName(context, markup);
    final tool = choice.tool;
    return tool == null
        ? pdfL10n(context).tbNameHand
        : _toolName(context, tool);
  }

  void _clearMobileTool() => _commands.clearTool();

  /// Opens the compact MRU menu anchored above the active-tool control. With
  /// no history in Hand mode, the same tap opens the full tool sheet so the
  /// control never leads to an empty menu.
  Future<void> _openRecentTools(BuildContext targetContext) async {
    final recent = _previousVisibleTools;
    if (recent.isEmpty &&
        controller.tool == null &&
        controller.markupTool == null) {
      await _openToolSheet(context);
      return;
    }

    final overlay = Overlay.of(targetContext).context.findRenderObject();
    final target = targetContext.findRenderObject();
    if (overlay is! RenderBox || target is! RenderBox || !target.attached) {
      await _openToolSheet(context);
      return;
    }
    final targetRect = Rect.fromPoints(
      target.localToGlobal(Offset.zero),
      target.localToGlobal(target.size.bottomRight(Offset.zero)),
    );
    final items = <PdfMenuEntry<Object>>[
      if (controller.tool != null || controller.markupTool != null)
        PdfMenuItem<Object>(
          key: const ValueKey('pdf-recent-tool-clear'),
          value: _clearToolMenuChoice,
          label: pdfL10n(targetContext).clear,
          icon: Icons.close,
          child: Row(children: [
            const PdfIcon(Icons.close, size: 20),
            const SizedBox(width: 12),
            Text(pdfL10n(targetContext).clear),
          ]),
        ),
      if ((controller.tool != null || controller.markupTool != null) &&
          recent.isNotEmpty)
        const PdfMenuDivider(),
      if (recent.isNotEmpty)
        PdfMenuItem<Object>(
          value: null,
          label: pdfL10n(targetContext).propRecentlyUsed,
          enabled: false,
          height: 32,
          child: Text(
            pdfL10n(targetContext).propRecentlyUsed,
            style: const TextStyle(fontSize: 12),
          ),
        ),
      for (final choice in recent)
        PdfMenuItem<Object>(
          key: ValueKey(choice.markup != null
              ? 'pdf-recent-markup-${choice.markup!.name}'
              : 'pdf-recent-tool-${choice.tool!.name}'),
          value: choice,
          label: _activeToolLabel(targetContext, choice),
          icon: _activeToolIcon(choice),
          child: Row(children: [
            PdfIcon(_activeToolIcon(choice), size: 20),
            const SizedBox(width: 12),
            Text(_activeToolLabel(targetContext, choice)),
          ]),
        ),
    ];
    final picked = await PdfEditorPresenter.of(targetContext).menu<Object>(
      targetContext,
      PdfMenuRequest<Object>(anchor: targetRect, entries: items),
    );
    if (!mounted || picked == null) return;
    if (identical(picked, _clearToolMenuChoice)) {
      _clearMobileTool();
      return;
    }
    final choice = picked as _ToolChoice;
    if (choice.markup != null) {
      _chooseMarkup(choice.markup!);
    } else {
      await _armGroupTool(context, choice.tool!);
    }
  }

  /// Opens the mobile tools sheet: group tabs, a tool grid, and the active
  /// tool's settings. Multi-tool tabs only navigate; Select's one-option tab
  /// arms it directly and closes the sheet.
  Future<void> _openToolSheet(BuildContext context) async {
    final groups = _visibleGroups;
    if (groups.isEmpty) return;
    var tabId = _openGroup?.id ?? groups.first.id;
    await PdfEditorPresenter.of(context).sheet<void>(
      context,
      PdfSheetRequest<void>(
        scrollControlled: true,
        builder: (sheetContext) => StatefulBuilder(
          builder: (sheetContext, setSheetState) => ListenableBuilder(
            listenable: Listenable.merge([controller, viewerController]),
            builder: (context, _) {
              final group = groups.firstWhere((g) => g.id == tabId,
                  orElse: () => groups.first);
              // Keep the sheet's top edge (and thus the category targets)
              // stationary when a different group has more tools/settings.
              // The route still constrains this height to the available area;
              // short viewports and large text can scroll inside it.
              return SizedBox(
                key: const ValueKey('pdf-tools-sheet'),
                height: MediaQuery.sizeOf(context).height * 0.68,
                child: SafeArea(
                  top: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.max,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Keep the exit in the sheet's header, even if a tall
                      // group or accessibility text size needs vertical scroll.
                      Padding(
                        padding:
                            const EdgeInsetsDirectional.only(start: 14, end: 8),
                        child: Row(children: [
                          Expanded(
                            child: Text(
                              pdfL10n(context).tbTools,
                              style: Theme.of(context).textTheme.titleMedium,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          IconButton(
                            key: const ValueKey('pdf-tools-close'),
                            tooltip: MaterialLocalizations.of(context)
                                .closeButtonTooltip,
                            icon: const PdfIcon(Icons.close),
                            constraints: const BoxConstraints.tightFor(
                                width: 48, height: 48),
                            visualDensity: VisualDensity.standard,
                            onPressed: () => Navigator.of(sheetContext).pop(),
                          ),
                        ]),
                      ),
                      Expanded(
                        child: SingleChildScrollView(
                          key: const ValueKey('pdf-tools-sheet-scroll'),
                          padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _SheetGroupGrid(
                                groups: groups,
                                activeId: tabId,
                                onSelect: (g) {
                                  if (g.kind == PdfEditToolGroup.select) {
                                    Navigator.of(sheetContext).pop();
                                    _toggleTool(PdfEditTool.select);
                                    return;
                                  }
                                  if (g.id == tabId) return;
                                  setSheetState(() => tabId = g.id);
                                  _armSheetGroupDefault(g);
                                },
                              ),
                              const SizedBox(height: 14),
                              _SheetSectionLabel(
                                group.label(context),
                                hint: group.kind == PdfEditToolGroup.markup &&
                                        !viewerController.hasSelection &&
                                        controller.markupTool == null
                                    ? pdfL10n(context).tbSelectTextForMarkup
                                    : null,
                              ),
                              const SizedBox(height: 10),
                              LayoutBuilder(
                                builder: (context, constraints) =>
                                    _sheetToolGrid(sheetContext, group,
                                        width: constraints.maxWidth),
                              ),
                              ..._sheetSettings(sheetContext, group),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  /// Switching the mobile sheet to [group] arms its first tool, so the
  /// tab's settings row and the page are live without a second tap. A tool
  /// already armed in [group] is kept, and a first tool that needs a prompt
  /// first (a measuring scale, a drawn signature) or is a command is left
  /// for an explicit tap - a tab switch never opens a dialog or edits.
  void _armSheetGroupDefault(_ToolGroup group) {
    final entries = group.tools.where(_entryVisible);
    if (entries.isEmpty) return;
    final first = entries.first;
    if (first.markup case final markup?) {
      if (entries.any((e) => e.markup == controller.markupTool)) return;
      // set (not applyMarkup): a live text selection is not marked up just
      // by switching tabs
      controller.markupTool = markup;
      controller.useMarkupStyleScope();
      return;
    }
    final tool = first.tool;
    if (tool == null) return;
    if (controller.markupTool == null &&
        entries.any((e) => e.tool != null && e.tool == controller.tool)) {
      return;
    }
    if (_isMeasureTool(tool) && !controller.hasMeasurementScale) return;
    if (tool == PdfEditTool.signature &&
        controller.activeSavedSignature == null) {
      return;
    }
    controller.tool = tool;
    viewerController.clearSelection();
  }

  static bool _isMeasureTool(PdfEditTool tool) => switch (tool) {
        PdfEditTool.measureDistance ||
        PdfEditTool.measurePerimeter ||
        PdfEditTool.measureArea ||
        PdfEditTool.measureVolume ||
        PdfEditTool.measureSlope ||
        PdfEditTool.measureAngle ||
        PdfEditTool.measureArc =>
          true,
        _ => false,
      };

  Widget _sheetToolGrid(BuildContext context, _ToolGroup group,
      {required double width}) {
    // Preserve the four-column tool layout, but don't squeeze the icon and
    // scaled label on a narrow phone or let cells grow excessively tall when
    // a compact toolbar is hosted in a wide window. The surrounding sheet
    // scrolls vertically when the content is tall.
    final naturalHeight = (width - 18) / 4 / 1.15;
    final minHeight = 48 + MediaQuery.textScalerOf(context).scale(11) * 1.5;
    final entries = group.tools.where(_entryVisible).toList();
    return GridView.count(
      crossAxisCount: 4,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisExtent: naturalHeight.clamp(minHeight, minHeight + 32),
      mainAxisSpacing: 6,
      crossAxisSpacing: 6,
      children: [
        for (final entry in entries)
          if (entry.command case final command?)
            ListenableBuilder(
              listenable: Listenable.merge([command.enabled, command.selected]),
              builder: (context, _) => _SheetToolTile(
                key: ValueKey('pdf-command-${command.id}'),
                icon: command.icon,
                label: command.label(context),
                active: command.selected.value,
                enabled: command.enabled.value,
                onTap: () {
                  Navigator.of(context).pop();
                  if (mounted) command.invoke(this.context);
                },
              ),
            )
          else if (entry.tool == PdfEditTool.stamp)
            _StampSheetToolTile(
              controller: controller,
              active: controller.tool == PdfEditTool.stamp,
              onArm: _armStampToolForMenu,
              onManage: _manageStamps,
            )
          else
            _SheetToolTile(
              key: entry.tool == null
                  ? ValueKey('pdf-markup-${entry.markup!.name}')
                  : ValueKey('pdf-tool-${entry.tool!.name}'),
              icon: entry.icon,
              label: entry.markup != null
                  ? _markupName(context, entry.markup!)
                  : _entryLabel(context, entry),
              active: entry.markup != null
                  ? controller.markupTool == entry.markup
                  : controller.tool == entry.tool,
              enabled: true,
              onTap: () async {
                if (entry.markup != null) {
                  _chooseMarkup(entry.markup!);
                  if (context.mounted) Navigator.of(context).pop();
                } else {
                  // arm, not toggle: switching tabs may already have armed
                  // this tile, and tapping it must not drop it again
                  await _commands.armTool(context, entry.tool!);
                }
              },
            ),
        if (group.kind == PdfEditToolGroup.insert)
          _SheetToolTile(
              key: const ValueKey('pdf-insert-table'),
              icon: Icons.table_chart_outlined,
              label: pdfL10n(context).table,
              active: false,
              enabled: true,
              onTap: () {
                Navigator.of(context).pop();
                if (mounted) {
                  showPdfTableEditor(this.context,
                      controller: controller,
                      pageIndex: viewerController.currentPage);
                }
              }),
        if (group.kind == PdfEditToolGroup.measure)
          _SheetToolTile(
            key: const ValueKey('pdf-takeoff-totals'),
            icon: Icons.functions,
            label: pdfL10n(context).tbTotals,
            active: false,
            enabled: true,
            onTap: () {
              Navigator.of(context).pop();
              if (mounted) _showTakeoffPanel(this.context);
            },
          ),
        if (group.kind == PdfEditToolGroup.edit && _showColorProcessingAction)
          _SheetToolTile(
            key: const ValueKey('pdf-toolbar-color-processing'),
            icon: Icons.palette_outlined,
            label: pdfL10n(context).tbColorLabel,
            active: false,
            enabled: true,
            onTap: () {
              Navigator.of(context).pop();
              _showColorProcessing(this.context);
            },
          ),
      ],
    );
  }

  String _entryLabel(BuildContext context, _GroupTool entry) =>
      _toolName(context, entry.tool!);

  /// A tool's tooltip with its keyboard shortcut appended (e.g.
  /// "Rectangle (R)"), so the bindings in [pdfEditToolShortcuts] are
  /// discoverable on hover. Markups and unbound tools keep the plain tip.
  String _entryTip(BuildContext context, _GroupTool entry) {
    final markup = entry.markup;
    if (markup != null) return _markupTip(context, markup);
    final tool = entry.tool!;
    return pdfEditToolTooltipWithShortcut(context, tool,
        shortcuts: widget.toolShortcuts);
  }

  /// The settings block under the sheet's tool grid - reuses the same
  /// inline clusters as the desktop strip, laid out in rows.
  List<Widget> _sheetSettings(BuildContext context, _ToolGroup group) {
    final settings = _groupSettings(context, group)
        .where((w) => w is! _MiniDivider)
        .toList();
    if (settings.isEmpty) return const [];
    return [
      const SizedBox(height: 14),
      const Divider(height: 1),
      const SizedBox(height: 14),
      Wrap(
        spacing: 10,
        runSpacing: 12,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: settings,
      ),
    ];
  }
}

/// A thin divider between dock clusters, perpendicular to the dock [axis].
class _DockDivider extends StatelessWidget {
  const _DockDivider({this.axis = Axis.horizontal});

  final Axis axis;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.outlineVariant;
    return axis == Axis.horizontal
        ? Container(
            width: 1,
            height: 26,
            margin: const EdgeInsets.symmetric(horizontal: 4),
            color: color,
          )
        : Container(
            width: 26,
            height: 1,
            margin: const EdgeInsets.symmetric(vertical: 4),
            color: color,
          );
  }
}

/// The two mutually exclusive navigation modes, kept in one compact control
/// so they read differently from the editing-tool group chips beside them.
class _NavigationModeGroup extends StatelessWidget {
  const _NavigationModeGroup({
    this.axis = Axis.horizontal,
    required this.handLabel,
    required this.selectLabel,
    required this.handActive,
    required this.selectActive,
    required this.onHand,
    required this.onSelect,
  });

  final Axis axis;
  final String handLabel;
  final String selectLabel;
  final bool handActive;
  final bool selectActive;
  final VoidCallback onHand;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      key: const ValueKey('pdf-navigation-modes'),
      color: Colors.transparent,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(5),
          side: BorderSide(color: scheme.outlineVariant)),
      clipBehavior: Clip.antiAlias,
      child: Flex(direction: axis, mainAxisSize: MainAxisSize.min, children: [
        _button(
          key: const ValueKey('pdf-mode-hand'),
          icon: Icons.pan_tool_alt,
          label: handLabel,
          active: handActive,
          onPressed: onHand,
          scheme: scheme,
        ),
        axis == Axis.horizontal
            ? Container(width: 1, height: 24, color: scheme.outlineVariant)
            : Container(width: 24, height: 1, color: scheme.outlineVariant),
        _button(
          // Preserve the established key for host and package widget tests.
          key: const ValueKey('pdf-group-select'),
          icon: Icons.near_me,
          label: selectLabel,
          active: selectActive,
          onPressed: onSelect,
          scheme: scheme,
        ),
      ]),
    );
  }

  Widget _button({
    required Key key,
    required IconData icon,
    required String label,
    required bool active,
    required VoidCallback onPressed,
    required ColorScheme scheme,
  }) {
    return IconButton(
      key: key,
      icon: PdfIcon(icon, size: 19),
      tooltip: label,
      isSelected: active,
      style: IconButton.styleFrom(
        foregroundColor: active ? scheme.primary : scheme.onSurfaceVariant,
        backgroundColor: active
            ? scheme.primary.withValues(alpha: 0.15)
            : Colors.transparent,
        fixedSize: const Size.square(36),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: const RoundedRectangleBorder(),
      ),
      onPressed: onPressed,
    );
  }
}

/// The full-height divider between a strip's tools and settings segments.
class _StripDivider extends StatelessWidget {
  const _StripDivider({this.axis = Axis.horizontal});

  final Axis axis;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.outlineVariant;
    return axis == Axis.horizontal
        ? Container(
            width: 1,
            margin: const EdgeInsets.symmetric(vertical: 8),
            color: color,
          )
        : Container(
            height: 1,
            margin: const EdgeInsets.symmetric(horizontal: 8),
            color: color,
          );
  }
}

/// One set of buttons for both the linear strip and the two-row ribbon.
/// Build both arrangements from the same cached segment so resizing does
/// not change tool identity, activation logic, or keyboard shortcuts.
class _RibbonGroup extends StatelessWidget {
  _RibbonGroup(
      {required this.label,
      required this.labelWidth,
      required this.tools,
      required this.actions})
      : buttons = [...tools, ...actions];

  final String? label;
  final double labelWidth;
  final List<Widget> tools;
  final List<Widget> actions;
  final List<Widget> buttons;

  static const _tile = 38.0;
  static const _lead = 48.0;

  // Flat groups show the label inline and divide tools from actions.
  double get flatWidth =>
      labelWidth + buttons.length * _tile + (actions.isEmpty ? 0 : 13);

  // An odd group gives its first tool a larger target instead of leaving a
  // hole in the second row. The remaining pairs read top to bottom.
  double get width =>
      (buttons.length ~/ 2) * _tile + (buttons.length.isOdd ? _lead : 0);

  late final Widget paired = _PairedTools(group: this);

  @override
  Widget build(BuildContext context) =>
      Row(mainAxisSize: MainAxisSize.min, children: [
        if (label != null) _StripLabel(label!),
        ...tools,
        if (actions.isNotEmpty) ...[const _MiniDivider(), ...actions],
      ]);
}

class _PairedTools extends StatelessWidget {
  const _PairedTools({required this.group});

  final _RibbonGroup group;

  @override
  Widget build(BuildContext context) {
    final buttons = group.buttons;
    final first = buttons.length.isOdd ? 1 : 0;
    final style = IconButtonTheme.of(context).style ?? const ButtonStyle();
    return SizedBox(
      width: group.width,
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Row(children: [
          if (first == 1)
            SizedBox.square(
              dimension: _RibbonGroup._lead,
              child: IconButtonTheme(
                data: IconButtonThemeData(
                    style: style.copyWith(
                        iconSize: const WidgetStatePropertyAll(32))),
                child: buttons.first,
              ),
            ),
          for (var i = first; i < buttons.length; i += 2)
            Column(mainAxisSize: MainAxisSize.min, children: [
              SizedBox.square(dimension: _RibbonGroup._tile, child: buttons[i]),
              SizedBox.square(
                  dimension: _RibbonGroup._tile, child: buttons[i + 1]),
            ]),
        ]),
        if (group.label case final text?)
          SizedBox(
              height: 16,
              child: Center(
                  child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(text.toUpperCase(),
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      letterSpacing: .4,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    )),
              ))),
      ]),
    );
  }
}

/// A short divider between setting clusters within a strip.
class _MiniDivider extends StatelessWidget {
  const _MiniDivider({this.axis = Axis.horizontal});

  final Axis axis;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.outlineVariant;
    return axis == Axis.horizontal
        ? Container(
            width: 1,
            height: 24,
            margin: const EdgeInsets.symmetric(horizontal: 6),
            color: color,
          )
        : Container(
            width: 24,
            height: 1,
            margin: const EdgeInsets.symmetric(vertical: 6),
            color: color,
          );
  }
}

/// The uppercase group/context label at the left of a contextual strip.
class _StripLabel extends StatelessWidget {
  const _StripLabel(
    this.text, {
    this.hint,
    this.axis = Axis.horizontal,
  });

  final String text;
  final String? hint;
  final Axis axis;

  static const _padding = EdgeInsetsDirectional.only(end: 8, start: 2);

  static TextStyle _style(BuildContext context) => TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.4,
        color: Theme.of(context).colorScheme.onSurfaceFaintOr,
      ).merge(PdfEditorThemeData.of(context).sectionLabel);

  // Include the text metrics in the segment cache so the width is measured
  // only when a named group changes, never on each frame of a slider drag.
  static (TextStyle, TextScaler, TextDirection) metrics(BuildContext context) =>
      (
        DefaultTextStyle.of(context).style.merge(_style(context)),
        MediaQuery.textScalerOf(context),
        Directionality.of(context),
      );

  static double widthOf(BuildContext context, String text) {
    final (style, scaler, direction) = metrics(context);
    return _padding.horizontal +
        TextPainter.computeWidth(
          text: TextSpan(text: text.toUpperCase(), style: style),
          textScaler: scaler,
          textDirection: direction,
          locale: Localizations.localeOf(context),
        );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (axis == Axis.vertical) {
      // a side strip has no width to spare for text: the active rail chip
      // already names the group, and a hint keeps its tooltip
      if (hint == null) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Tooltip(
          message: '$text\n$hint',
          child: PdfIcon(Icons.info_outline,
              size: 18, color: scheme.onSurfaceVariant),
        ),
      );
    }
    return Padding(
      padding: _padding,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            text.toUpperCase(),
            style: _style(context),
          ),
          if (hint != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                hint!,
                style: TextStyle(
                  fontSize: 9,
                  letterSpacing: 0,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The docked properties bar's resting state: its name and a hint on one
/// line, the hint at a readable size - the bar is a fixed 48px whatever it
/// holds, so there is room for body text rather than the 9px caption a
/// strip label stacks under its name.
class _PropertiesEmptyLabel extends StatelessWidget {
  const _PropertiesEmptyLabel({required this.title, required this.hint});

  final String title;
  final String hint;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      key: const ValueKey('pdf-properties-empty'),
      padding: const EdgeInsetsDirectional.only(start: 2, end: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title.toUpperCase(),
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.4,
              color: scheme.onSurfaceFaintOr,
            ).merge(PdfEditorThemeData.of(context).sectionLabel),
          ),
          const SizedBox(width: 12),
          Text(
            hint,
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// All the available sheet groups, without a horizontal scroll. Reserve
/// enough width for readable labels as the user increases text size, and let
/// exceptionally long names wrap within a tile rather than widening the row.
class _SheetGroupGrid extends StatelessWidget {
  const _SheetGroupGrid({
    required this.groups,
    required this.activeId,
    required this.onSelect,
  });

  final List<_ToolGroup> groups;
  final String activeId;
  final ValueChanged<_ToolGroup> onSelect;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      const spacing = 6.0;
      final minWidth =
          (MediaQuery.textScalerOf(context).scale(12) * 7).clamp(84.0, 240.0);
      final columns = ((constraints.maxWidth + spacing) / (minWidth + spacing))
          .floor()
          .clamp(1, groups.length.clamp(1, 4));
      final width = (constraints.maxWidth - spacing * (columns - 1)) / columns;
      return Wrap(
        key: const ValueKey('pdf-tools-group-grid'),
        spacing: spacing,
        runSpacing: spacing,
        children: [
          for (final group in groups)
            SizedBox(
              width: width,
              child: _SheetGroupTile(
                key: ValueKey('pdf-group-tab-${group.id}'),
                icon: group.icon,
                label: group.label(context),
                active: group.id == activeId,
                onTap: () => onSelect(group),
              ),
            ),
        ],
      );
    });
  }
}

class _SheetGroupTile extends StatelessWidget {
  const _SheetGroupTile({
    super.key,
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = active ? scheme.primary : scheme.onSurfaceVariant;
    final radius = BorderRadius.circular(6);
    return Semantics(
      button: true,
      selected: active,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: Material(
          color: active
              ? scheme.primary.withValues(alpha: 0.15)
              : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: BorderSide(
              color: active
                  ? scheme.primary.withValues(alpha: 0.55)
                  : scheme.outlineVariant,
            ),
          ),
          child: InkWell(
            borderRadius: radius,
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    PdfIcon(icon, size: 20, color: fg),
                    const SizedBox(height: 4),
                    Text(
                      label,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: fg,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The section label above the mobile sheet's tool grid.
class _SheetSectionLabel extends StatelessWidget {
  const _SheetSectionLabel(this.text, {this.hint});

  final String text;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          text.toUpperCase(),
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.5,
            color: scheme.onSurfaceFaintOr,
          ).merge(PdfEditorThemeData.of(context).sectionLabel),
        ),
        if (hint != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              hint!,
              style: TextStyle(
                fontSize: 10,
                letterSpacing: 0,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }
}

/// A dock group chip (icon + label), or the mobile "Tools"
/// handle.
class _GroupChip extends StatelessWidget {
  const _GroupChip({
    super.key,
    required this.group,
    required this.active,
    required this.onTap,
    this.vertical = false,
  })  : _toolsHandle = false,
        _compact = false;

  const _GroupChip.toolsHandle({
    super.key,
    required this.onTap,
    bool compact = false,
  })  : group = null,
        active = true,
        _toolsHandle = true,
        _compact = compact,
        vertical = false;

  final _ToolGroup? group;
  final bool active;
  final VoidCallback onTap;
  final bool _toolsHandle;
  final bool _compact;
  final bool vertical;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final on = active;
    final fg = on ? scheme.primary : scheme.onSurfaceVariant;
    final label =
        _toolsHandle ? pdfL10n(context).tbTools : group!.label(context);
    final icon = _toolsHandle ? Icons.keyboard_arrow_up : group!.icon;
    final chip = Material(
      color: on ? scheme.primary.withValues(alpha: 0.15) : Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(5),
        side: BorderSide(
          color: on
              ? scheme.primary.withValues(alpha: 0.55)
              : scheme.outlineVariant,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(5),
        onTap: onTap,
        child: SizedBox(
          width: vertical ? 36 : null,
          height: 36,
          child: Padding(
            padding: vertical
                ? EdgeInsets.zero
                : _compact
                    ? const EdgeInsets.symmetric(horizontal: 10)
                    : const EdgeInsets.fromLTRB(12, 0, 14, 0),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment:
                  vertical ? MainAxisAlignment.center : MainAxisAlignment.start,
              children: [
                if (vertical)
                  PdfIcon(icon, size: 19, color: fg, semanticLabel: label)
                else if (_toolsHandle && !_compact) ...[
                  Text(label,
                      style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                          color: fg)),
                  const SizedBox(width: 6),
                  PdfIcon(icon, size: 18, color: fg),
                ] else if (!_toolsHandle) ...[
                  PdfIcon(icon, size: 19, color: fg),
                  const SizedBox(width: 8),
                  Text(label,
                      style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                          color: fg)),
                ] else
                  PdfIcon(icon, size: 18, color: fg, semanticLabel: label),
              ],
            ),
          ),
        ),
      ),
    );
    return Padding(
      padding: vertical
          ? const EdgeInsets.symmetric(vertical: 3)
          : const EdgeInsets.symmetric(horizontal: 3),
      child: vertical ? Tooltip(message: label, child: chip) : chip,
    );
  }
}

/// An icon + text button used for the Edit group's tools (and its
/// Flatten action), where a bare icon would be too cryptic for the
/// document-altering operations they trigger.
class _LabeledToolButton extends StatelessWidget {
  const _LabeledToolButton({
    super.key,
    this.iconOnly = false,
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String tooltip;
  final bool active;
  final VoidCallback? onTap;

  /// Drops the text (a side-docked strip), leaving the label to the
  /// tooltip.
  final bool iconOnly;

  @override
  Widget build(BuildContext context) {
    if (iconOnly) {
      return IconButton(
        icon: PdfIcon(icon),
        tooltip: tooltip,
        isSelected: active,
        onPressed: onTap,
      );
    }
    final scheme = Theme.of(context).colorScheme;
    final fg = onTap == null
        ? scheme.onSurfaceFaintOr
        : active
            ? scheme.primary
            : scheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Tooltip(
        message: tooltip,
        child: Material(
          color: active
              ? scheme.primary.withValues(alpha: 0.12)
              : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: BorderSide(
              color: active
                  ? scheme.primary.withValues(alpha: 0.55)
                  : scheme.outline,
            ),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                PdfIcon(icon, size: 18, color: fg),
                const SizedBox(width: 6),
                Text(label,
                    style: TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w600, color: fg)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _StampToolPopupButton extends StatelessWidget {
  const _StampToolPopupButton({
    required this.controller,
    required this.tooltip,
    required this.active,
    required this.onArm,
    required this.onManage,
  });

  final PdfEditingController controller;
  final String tooltip;
  final bool active;
  final VoidCallback onArm;
  final Future<void> Function(BuildContext context) onManage;

  @override
  Widget build(BuildContext context) {
    return MenuAnchor(
      menuChildren: [
        _StampMenuPanel(
          controller: controller,
          dialogContext: context,
          onArm: onArm,
          onManage: onManage,
        ),
      ],
      builder: (context, menuController, child) => IconButton(
        key: const ValueKey('pdf-stamp-tool-popup'),
        icon: const PdfIcon(Icons.approval),
        tooltip: tooltip,
        isSelected: active,
        onPressed: () {
          onArm();
          menuController.isOpen
              ? menuController.close()
              : menuController.open();
        },
      ),
    );
  }
}

class _StampSheetToolTile extends StatelessWidget {
  const _StampSheetToolTile({
    required this.controller,
    required this.active,
    required this.onArm,
    required this.onManage,
  });

  final PdfEditingController controller;
  final bool active;
  final VoidCallback onArm;
  final Future<void> Function(BuildContext context) onManage;

  @override
  Widget build(BuildContext context) {
    return MenuAnchor(
      menuChildren: [
        _StampMenuPanel(
          controller: controller,
          dialogContext: context,
          onArm: onArm,
          onManage: onManage,
        ),
      ],
      builder: (context, menuController, child) => _SheetToolTile(
        key: const ValueKey('pdf-stamp-sheet-tool-popup'),
        icon: Icons.approval,
        label: pdfL10n(context).tbStamp,
        active: active,
        enabled: true,
        onTap: () {
          onArm();
          menuController.isOpen
              ? menuController.close()
              : menuController.open();
        },
      ),
    );
  }
}

class _StampMenuPanel extends StatelessWidget {
  const _StampMenuPanel({
    required this.controller,
    required this.dialogContext,
    required this.onArm,
    required this.onManage,
  });

  final PdfEditingController controller;
  final BuildContext dialogContext;
  final VoidCallback onArm;
  final Future<void> Function(BuildContext context) onManage;

  int get _currentColor => controller.color.toARGB32() & 0xFFFFFF;

  void _select(MenuController menuController, PdfCustomStamp? stamp) {
    onArm();
    controller.activeStamp = stamp;
    menuController.close();
  }

  String? _detail(PdfCustomStamp stamp) {
    final parts = [
      if (stamp.type != null && stamp.type!.trim().isNotEmpty)
        stamp.type!.trim(),
      if (stamp.tags.isNotEmpty) stamp.tags.join(', '),
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final menuController = MenuController.maybeOf(context)!;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final active = controller.activeStamp;
        final preview =
            active ?? PdfCustomStamp(text: 'TEXT', color: _currentColor);
        final stamps = controller.customStamps;
        return ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320, maxHeight: 440),
          child: SizedBox(
            width: 300,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        pdfL10n(context).tbStamp,
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                      const SizedBox(height: 8),
                      Container(
                        key: const ValueKey('pdf-stamp-menu-preview'),
                        height: 58,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: Theme.of(context).colorScheme.outline,
                          ),
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: PdfStampPreview(
                            stamp: preview,
                            templateValues:
                                controller.resolvedStampTemplateValues,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    primary: false,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        MenuItemButton(
                          key: const ValueKey('pdf-stamp-menu-classic'),
                          leadingIcon: active == null
                              ? const PdfIcon(Icons.check)
                              : const SizedBox(width: 24),
                          onPressed: () => _select(menuController, null),
                          child: Text(pdfL10n(context).tbTypeTextEachTime),
                        ),
                        for (var i = 0; i < stamps.length; i++)
                          _StampMenuItem(
                            key: ValueKey('pdf-stamp-menu-custom-$i'),
                            stamp: stamps[i],
                            detail: _detail(stamps[i]),
                            selected: stamps[i] == active,
                            templateValues:
                                controller.resolvedStampTemplateValues,
                            onPressed: () => _select(menuController, stamps[i]),
                          ),
                        if (stamps.isEmpty)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: Text(
                                pdfL10n(context).tbNoCustomStamps,
                                style: TextStyle(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const Divider(height: 1),
                MenuItemButton(
                  key: const ValueKey('pdf-stamp-menu-manage'),
                  leadingIcon: const PdfIcon(Icons.tune),
                  onPressed: () {
                    onArm();
                    menuController.close();
                    if (dialogContext.mounted) onManage(dialogContext);
                  },
                  child: Text(pdfL10n(context).tbManageStamps),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _StampMenuItem extends StatelessWidget {
  const _StampMenuItem({
    super.key,
    required this.stamp,
    required this.detail,
    required this.selected,
    required this.templateValues,
    required this.onPressed,
  });

  final PdfCustomStamp stamp;
  final String? detail;
  final bool selected;
  final Map<String, String> templateValues;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return MenuItemButton(
      onPressed: onPressed,
      leadingIcon:
          selected ? const PdfIcon(Icons.check) : const SizedBox(width: 24),
      child: SizedBox(
        width: 230,
        child: Row(children: [
          SizedBox(
            width: 112,
            height: 38,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: PdfStampPreview(
                stamp: stamp,
                templateValues: templateValues,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  stamp.text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (detail != null)
                  Text(
                    detail!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

/// A tile in the mobile sheet's tool grid: icon above a label.
class _SheetToolTile extends StatelessWidget {
  const _SheetToolTile({
    super.key,
    required this.icon,
    required this.label,
    required this.active,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = !enabled
        ? scheme.onSurfaceFaintOr
        : active
            ? scheme.primary
            : scheme.onSurfaceVariant;
    return Material(
      color:
          active ? scheme.primary.withValues(alpha: 0.14) : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: enabled ? onTap : null,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: active
                  ? scheme.primary.withValues(alpha: 0.4)
                  : Colors.transparent,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                PdfIcon(icon, size: 22, color: fg),
                const SizedBox(height: 6),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11, color: fg),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A compact labelled chip for a setting that opens a dialog (the measure
/// scale). Shows a leading label and the current value.
class _SettingChip extends StatelessWidget {
  const _SettingChip({
    super.key,
    required this.leading,
    required this.value,
    required this.onTap,
  });

  final String leading;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: scheme.outline),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(leading,
                style:
                    const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
            const SizedBox(width: 6),
            Text(value,
                style: TextStyle(
                  fontFeatures: const [FontFeature.tabularFigures()],
                  fontSize: 12,
                  color: scheme.onSurfaceVariant,
                )),
            const SizedBox(width: 2),
            PdfIcon(Icons.expand_more,
                size: 16, color: scheme.onSurfaceVariant),
          ]),
        ),
      ),
    );
  }
}

/// A small fallback for `colorScheme.onSurfaceFaint` (not a Material role)
/// - the faint hint colour used for strip labels and disabled tiles.
extension _FaintColor on ColorScheme {
  Color get onSurfaceFaintOr => onSurfaceVariant.withValues(alpha: 0.75);
}

/// Which controls the style popup should show for the active context -
/// each tool/selection only carries the settings it can actually use, so
/// the popup never shows (say) a font picker while a rectangle is armed.
/// Parses a points readout ("12.0 pt") back to its number.
double? _parsePoints(String s) =>
    double.tryParse(s.replaceAll(RegExp('[^0-9.]'), ''));

/// Parses a percent readout ("40%") back to the 0..1 underlying value.
double? _parsePercent(String s) {
  final n = double.tryParse(s.replaceAll(RegExp('[^0-9.]'), ''));
  return n == null ? null : n / 100;
}

/// The stroke-width scale the strip presets and the tune popup's slider
/// offer. The freehand highlighter draws a broad marker - its default
/// (12 pt) is the pen slider's ceiling - so it gets its own, larger scale.
class _StrokeScale {
  const _StrokeScale({
    required this.presets,
    required this.min,
    required this.max,
    required this.barHeight,
  });

  /// The one-tap weights on the strip, thinnest first.
  final List<double> presets;

  /// The tune slider's range (a typed value may still run past it).
  final double min;
  final double max;

  /// The preview bar's height for a preset weight, within the strip's cell.
  final double Function(double width) barHeight;

  static const pen = _StrokeScale(
    presets: [1.5, 3.0, 5.0, 8.0],
    min: 0.5,
    max: 12,
    barHeight: _penBar,
  );

  static const highlighter = _StrokeScale(
    presets: [8.0, 12.0, 20.0, 30.0],
    min: 2,
    max: 48,
    barHeight: _highlighterBar,
  );

  static double _penBar(double w) => (w + 1).clamp(2, 10).toDouble();
  static double _highlighterBar(double w) => (w / 2.5).clamp(3, 13).toDouble();

  /// The highlighter scale while the highlighter is armed, or for a stroke
  /// [current]ly wider than the pen's range (a selected highlighter stroke -
  /// it would otherwise pin the pen slider at its end); else the pen's.
  static _StrokeScale of(PdfEditingController controller, double current) =>
      controller.tool == PdfEditTool.highlight || current > pen.max
          ? highlighter
          : pen;
}

/// The tune popup's control set. The tool-armed case is owned by
/// [PdfEditToolBehavior.styleFields]; the toolbar still builds one directly
/// from a selected annotation's subtype (see [_selectionStyleFields]).
typedef _StyleFields = PdfToolStyleFields;

/// The style popup: sliders for stroke width, opacity, and font size,
/// the font family for free text, and the text box's fill and border
/// colors. With a free-text annotation selected, the text controls show
/// - and change - that annotation's style; otherwise they set the style
/// new text is created with. Only the [fields] relevant to the active
/// tool or selection are rendered.
class _StyleMenu extends StatefulWidget {
  const _StyleMenu({
    required this.controller,
    required this.palette,
    required this.fields,
    this.showColor = true,
    this.toolColor = false,
    this.fontChipTrigger = false,
    this.fontPicker,
  });

  /// Which controls to show - see [_StyleFields].
  final _StyleFields fields;

  /// Show a colour row for the armed tool's creation colour when [fields]
  /// doesn't already carry one (an outline or text-colour row). The mobile
  /// dock sets it, having room for only a couple of inline swatches.
  final bool toolColor;

  /// How the font menu's "Load font…" entry loads a custom font.
  final PdfFontPicker? fontPicker;

  final PdfEditingController controller;

  /// The colors offered as text/fill/border swatches (the toolbar's palette).
  final List<Color> palette;

  /// Whether the text, text-box fill, and border color rows are shown. The
  /// stroke/opacity/font controls show regardless - this only hides the
  /// color rows so a color-locked session keeps the sliders.
  final bool showColor;

  /// Render the trigger as the design's font chip (Insert / a free-text
  /// selection) rather than the gear icon.
  final bool fontChipTrigger;

  @override
  State<_StyleMenu> createState() => _StyleMenuState();
}

class _StyleMenuState extends State<_StyleMenu> {
  PdfEditingController get controller => widget.controller;

  /// The font-size slider's in-flight value while dragging over a
  /// selected annotation - the annotation only restyles on release (one
  /// revision per gesture), so the thumb needs its own state meanwhile.
  double? _draggingFontSize;

  /// Same, for the stroke-width and opacity sliders restyling a
  /// selected annotation.
  double? _draggingStroke;
  double? _draggingCornerRadius;
  double? _draggingScale;
  double? _draggingOpacity;
  double? _draggingLineSpacing;
  double? _draggingCharSpacing;
  double? _draggingFontWidth;
  List<PdfTextEditFocusHold>? _textEditFocusHolds;

  @override
  void dispose() {
    _endTextEditFocusHold();
    super.dispose();
  }

  void _beginTextEditFocusHold() {
    final session = controller.textEditSession;
    if (_textEditFocusHolds != null || session == null) return;
    _textEditFocusHolds = [
      session.holdCommit(),
      // keep the in-place editor focused for the whole popup session so its
      // selection highlight stays on - both when the popup opens and after
      // each control tap, so the user can see (and keep restyling) the run
      session.keepFocused(),
    ];
  }

  void _endTextEditFocusHold() {
    final holds = _textEditFocusHolds;
    if (holds == null) return;
    _textEditFocusHolds = null;
    for (final hold in holds) {
      hold.release();
    }
  }

  void _setFont(PdfStandardFont font) {
    controller.fontFamily = font; // the new default either way
    if (controller.restyleEditingTextSelection(font: font)) return;
    if (controller.canRestyleSelectedText) {
      controller.restyleSelectedText(font: font);
    } else if (controller.canRestyleMeasurementCaption) {
      controller.setSelectedMeasurementCaption(font: font);
    }
  }

  void _setTextAlign(PdfTextAlign align) =>
      controller.setSelectedTextAlign(align);

  static int? _rgb(Color? color) =>
      color == null ? null : color.toARGB32() & 0xFFFFFF;

  void _setTextFill(Color? color) {
    controller.preferences.textFillColor = color; // the new default either way
    if (controller.canRestyleSelectedText) {
      controller.restyleSelectedText(fill: (_rgb(color),));
    }
  }

  void _setTextColor(Color? color) {
    if (color == null) return;
    controller.color = color; // the new default either way
    if (controller.restyleEditingTextSelection(color: _rgb(color))) return;
    if (controller.canRestyleSelected) {
      controller.restyleSelected(color: color);
    }
  }

  void _setShapeFill(Color? color) {
    controller.preferences.shapeFillColor = color; // the new default either way
    if (controller.canFillSelected) {
      controller.restyleSelected(fill: (color,));
    }
  }

  /// The shape/cloud/line outline colour. Sets the creation default and
  /// restyles the selected shapes in place, mirroring the toolbar swatches.
  void _setStrokeColor(Color? color) {
    if (color == null) return;
    controller.color = color; // the new default either way
    if (controller.canRestyleSelected) {
      controller.restyleSelected(color: color);
    }
  }

  void _setTextBorder(Color? color) {
    controller.preferences.textBorderColor = color;
    if (controller.canRestyleSelectedText) {
      controller.restyleSelectedText(
          border: (_rgb(color),),
          // setting a border gives it the current stroke width; clearing
          // one leaves the width field alone
          borderWidth:
              color == null ? null : controller.preferences.strokeWidth);
    }
  }

  /// One text-box color row: a "none" swatch, the palette, and a custom
  /// picker. [onChanged] receives the chosen color, or null for none.
  /// Shares [PdfColorSwatchRow] with the content text-style dialog.
  Widget _boxColorRow({
    required BuildContext context,
    required String label,
    required String keyPrefix,
    required Color? value,
    required ValueChanged<Color?> onChanged,
    bool allowNone = true,
  }) =>
      PdfColorSwatchRow(
        label: label,
        keyPrefix: keyPrefix,
        value: value,
        palette: widget.palette,
        onChanged: onChanged,
        allowNone: allowNone,
        pickColor: (context, initial) =>
            pickEditingColor(context, controller, initial: initial),
      );

  /// One line-ending dropdown (start or end), each item previewed with a
  /// tiny icon of the shape on a short segment. [atEnd] orients the
  /// preview so the start picker draws its ending on the left.
  Widget _lineEndingRow({
    required BuildContext context,
    required String label,
    required String keyValue,
    required bool atEnd,
    required PdfLineEnding value,
    required ValueChanged<PdfLineEnding> onChanged,
  }) {
    final color = Theme.of(context).colorScheme.onSurface;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(children: [
        SizedBox(width: 86, child: Text(label)),
        Expanded(
          child: PdfDropdown<PdfLineEnding>(
            key: ValueKey(keyValue),
            isExpanded: true,
            isDense: true,
            value: value,
            items: [
              for (final ending in PdfLineEnding.values)
                PdfDropdownItem(
                  value: ending,
                  label: pdfLineEndingLabel(context, ending),
                  child: Row(children: [
                    SizedBox(
                      width: 36,
                      height: 14,
                      child: CustomPaint(
                        painter: _LineEndingPainter(ending,
                            atEnd: atEnd, color: color),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(pdfLineEndingLabel(context, ending),
                          overflow: TextOverflow.ellipsis),
                    ),
                  ]),
                ),
            ],
            onChanged: onChanged,
          ),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MenuAnchor(
      onClose: _endTextEditFocusHold,
      menuChildren: [
        // the menu lives in its own overlay, outside the toolbar's
        // ListenableBuilder - it needs its own listener to track sliders
        ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            final fields = widget.fields;
            final selectedStyle = controller.selectedTextStyle;
            // a selected measurement exposes its caption font/size the same
            // way a free text exposes its own; the font rows drive whichever
            // is non-null
            final captionStyle = controller.selectedMeasurementCaptionStyle;
            // with a restylable selection the stroke/opacity sliders
            // show - and change - its style; otherwise the defaults
            final restylingAnnotation = controller.canRestyleSelected;
            // the eraser doesn't paint, so none of the stroke/opacity/
            // font/line controls apply to it - while it's armed the menu
            // collapses to just the eraser-size slider
            final isEraser = fields.eraser;
            final annotationStyle =
                restylingAnnotation ? controller.selectedAnnotationStyle : null;
            final committedStroke = annotationStyle?.strokeWidth ??
                controller.preferences.strokeWidth;
            final strokeValue = _draggingStroke ?? committedStroke;
            // judged on the committed width, not the dragged one, so the
            // range can't change under the thumb mid-drag
            final strokeScale = _StrokeScale.of(controller, committedStroke);
            final opacityValue = _draggingOpacity ??
                annotationStyle?.opacity ??
                controller.preferences.opacity;
            // with a free text selected the rows show its own box style;
            // otherwise the creation defaults
            // line endings: edit a selected /Line or /PolyLine in place,
            // else set the creation defaults while a line tool is armed
            final lineEndingTarget = controller.canSetLineEndings;
            final lineEndings = lineEndingTarget
                ? controller.selectedLineEndings!
                : (
                    controller.preferences.lineStartEnding,
                    controller.preferences.lineEndEnding
                  );
            final restyling = controller.canRestyleSelectedText;
            final boxStyle =
                restyling ? controller.selectedAnnotation?.freeTextStyle : null;
            final textValue = restyling
                ? Color(0xFF000000 |
                    (boxStyle?.color ??
                        controller.selectedAnnotation?.color ??
                        (controller.color.toARGB32() & 0xFFFFFF)))
                : controller.color;
            final fillValue = restyling
                ? (boxStyle?.fillColor != null
                    ? Color(0xFF000000 | boxStyle!.fillColor!)
                    : null)
                : controller.preferences.textFillColor;
            final borderValue = restyling
                ? (boxStyle?.borderColor != null &&
                        (boxStyle?.borderWidth ?? 0) > 0
                    ? Color(0xFF000000 | boxStyle!.borderColor!)
                    : null)
                : controller.preferences.textBorderColor;
            // shape interior fill: a selected shape shows its own /IC,
            // else the creation default
            final shapeFillValue = controller.canFillSelected
                ? controller.selectedShapeFill
                : controller.preferences.shapeFillColor;
            // shape/cloud/line outline: a selected shape shows its own /C,
            // else the creation default
            final strokeColorValue = controller.displayColor;
            return Container(
              width: 300,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (fields.formField)
                    PdfFormFieldStyleControls(
                      controller: controller,
                      fontPicker: widget.fontPicker,
                    ),
                  if (isEraser)
                    _slider(
                      key: const ValueKey('pdf-eraser-size'),
                      label: pdfL10n(context).tbEraserSize,
                      value: controller.preferences.eraserRadius,
                      min: 2,
                      max: 40,
                      fieldMin: 1,
                      fieldMax: kPdfTypedSizeMax,
                      display: (v) => '${v.round()} pt',
                      parse: _parsePoints,
                      onChanged: (v) => controller.preferences.eraserRadius =
                          v.roundToDouble(),
                    ),
                  if (fields.stroke)
                    _slider(
                      key: const ValueKey('pdf-tune-stroke-width'),
                      label: pdfL10n(context).tbStrokeWidthLabel,
                      value: strokeValue,
                      min: strokeScale.min,
                      max: strokeScale.max,
                      fieldMin: 0,
                      fieldMax: kPdfTypedSizeMax,
                      display: (v) => '${v.toStringAsFixed(1)} pt',
                      parse: _parsePoints,
                      onChanged: (v) {
                        setState(() => _draggingStroke = v);
                        if (!restylingAnnotation) {
                          controller.preferences.strokeWidth = v;
                        }
                      },
                      onChangeEnd: (v) {
                        controller.preferences.strokeWidth = v;
                        if (restylingAnnotation) {
                          controller.restyleSelected(strokeWidth: v);
                        }
                        setState(() => _draggingStroke = null);
                      },
                    ),
                  if (fields.cornerRadius)
                    _slider(
                      key: const ValueKey('pdf-corner-radius'),
                      label: pdfL10n(context).tbCornerRadius,
                      // a selected rectangle shows its own radius; otherwise
                      // the creation default while the rectangle tool is armed
                      value: _draggingCornerRadius ??
                          (restylingAnnotation
                              ? controller.selectedCornerRadius
                              : null) ??
                          controller.preferences.cornerRadius,
                      min: 0,
                      max: 40,
                      display: (v) => '${v.round()} pt',
                      parse: _parsePoints,
                      onChanged: (v) {
                        setState(() => _draggingCornerRadius = v);
                        if (!restylingAnnotation) {
                          controller.preferences.cornerRadius =
                              v.roundToDouble();
                        }
                      },
                      onChangeEnd: (v) {
                        controller.preferences.cornerRadius = v.roundToDouble();
                        if (restylingAnnotation) {
                          controller.restyleSelected(
                              cornerRadius: v.roundToDouble());
                        }
                        setState(() => _draggingCornerRadius = null);
                      },
                    ),
                  if (fields.opacity)
                    _slider(
                      key: const ValueKey('pdf-tune-opacity'),
                      label: pdfL10n(context).tbOpacity,
                      value: opacityValue,
                      min: 0.1,
                      max: 1,
                      // opacity is a true ratio: let the field reach 0% but
                      // never past 100%
                      fieldMin: 0,
                      fieldMax: 1,
                      display: (v) => '${(v * 100).round()}%',
                      parse: _parsePercent,
                      onChanged: (v) {
                        setState(() => _draggingOpacity = v);
                        if (!restylingAnnotation) {
                          controller.preferences.opacity = v;
                        }
                      },
                      onChangeEnd: (v) {
                        controller.preferences.opacity = v;
                        if (restylingAnnotation) {
                          controller.restyleSelected(opacity: v);
                        }
                        setState(() => _draggingOpacity = null);
                      },
                    ),
                  if (fields.lineType)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Expanded(child: Text(pdfL10n(context).tbLineType)),
                          PdfDropdown<PdfLineStyle>(
                            key: const ValueKey('pdf-line-type'),
                            isDense: true,
                            value: restylingAnnotation
                                ? (controller.selectedLineStyle ??
                                    controller.preferences.lineStyle)
                                : controller.preferences.lineStyle,
                            underline: const SizedBox.shrink(),
                            items: [
                              for (final style in PdfLineStyle.values)
                                PdfDropdownItem(
                                  value: style,
                                  key: ValueKey('pdf-line-type-${style.name}'),
                                  label: pdfLineStyleLabel(context, style),
                                ),
                            ],
                            onChanged: (value) {
                              controller.preferences.lineStyle = value;
                              if (restylingAnnotation &&
                                  controller.canSetLineStyleSelected) {
                                controller.restyleSelected(lineStyle: value);
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                  if (fields.lineScale)
                    _slider(
                      key: const ValueKey('pdf-line-scale'),
                      label: pdfL10n(context).tbPatternScale,
                      value: _draggingScale ??
                          (restylingAnnotation
                              ? (controller.selectedLineScale ??
                                  controller.preferences.lineScale)
                              : controller.preferences.lineScale),
                      min: 0.5,
                      max: 4,
                      display: (v) => '${v.toStringAsFixed(1)}×',
                      onChanged: (v) {
                        setState(() => _draggingScale = v);
                        if (!restylingAnnotation) {
                          controller.preferences.lineScale = v;
                        }
                      },
                      onChangeEnd: (v) {
                        controller.preferences.lineScale = v;
                        if (restylingAnnotation &&
                            controller.canSetLineStyleSelected) {
                          controller.restyleSelected(scale: v);
                        }
                        setState(() => _draggingScale = null);
                      },
                    ),
                  if (fields.lineEndings) ...[
                    _lineEndingRow(
                      context: context,
                      label: pdfL10n(context).tbLineStart,
                      keyValue: 'pdf-line-start-ending',
                      atEnd: false,
                      value: lineEndings.$1,
                      onChanged: (ending) {
                        controller.preferences.lineStartEnding = ending;
                        if (controller.canSetLineEndings) {
                          controller.setSelectedLineEndings(start: ending);
                        }
                      },
                    ),
                    _lineEndingRow(
                      context: context,
                      label: pdfL10n(context).tbLineEnd,
                      keyValue: 'pdf-line-end-ending',
                      atEnd: true,
                      value: lineEndings.$2,
                      onChanged: (ending) {
                        controller.preferences.lineEndEnding = ending;
                        if (controller.canSetLineEndings) {
                          controller.setSelectedLineEndings(end: ending);
                        }
                      },
                    ),
                  ],
                  if (widget.toolColor &&
                      widget.showColor &&
                      !fields.strokeColor &&
                      !fields.boxColors)
                    _boxColorRow(
                      context: context,
                      label: pdfL10n(context).tbColorLabel,
                      keyPrefix: 'pdf-tool-color',
                      value: controller.displayColor,
                      // the same path as the dock swatches
                      onChanged: _setTextColor,
                      allowNone: false,
                    ),
                  if (fields.strokeColor && widget.showColor)
                    _boxColorRow(
                      context: context,
                      label: pdfL10n(context).tbOutline,
                      keyPrefix: 'pdf-shape-outline',
                      value: strokeColorValue,
                      onChanged: _setStrokeColor,
                      allowNone: false,
                    ),
                  if (fields.shapeFill && widget.showColor)
                    _boxColorRow(
                      context: context,
                      label: pdfL10n(context).tbFill,
                      keyPrefix: 'pdf-shape-fill',
                      value: shapeFillValue,
                      onChanged: _setShapeFill,
                    ),
                  if (fields.font)
                    _slider(
                      key: const ValueKey('pdf-tune-font-size'),
                      label: pdfL10n(context).tbFontSize,
                      value: _draggingFontSize ??
                          selectedStyle?.size ??
                          captionStyle?.size ??
                          controller.preferences.fontSize,
                      min: 8,
                      max: 48,
                      fieldMin: 1,
                      fieldMax: kPdfTypedSizeMax,
                      display: (v) => '${v.round()} pt',
                      parse: _parsePoints,
                      onChanged: (v) {
                        setState(() => _draggingFontSize = v.roundToDouble());
                        if (selectedStyle == null && captionStyle == null) {
                          controller.preferences.fontSize = v.roundToDouble();
                        }
                      },
                      onChangeEnd: (v) {
                        final size = v.roundToDouble();
                        if (controller.restyleEditingTextSelection(
                            size: size)) {
                          controller.preferences.fontSize = size;
                          setState(() => _draggingFontSize = null);
                          return;
                        }
                        if (controller.canRestyleSelectedText) {
                          controller.preferences.fontSize = size;
                          controller.restyleSelectedText(size: size);
                        } else if (controller.canRestyleMeasurementCaption) {
                          // a selected measurement keeps its own caption size;
                          // don't disturb the creation default
                          controller.setSelectedMeasurementCaption(size: size);
                        } else {
                          controller.preferences.fontSize = size;
                        }
                        setState(() => _draggingFontSize = null);
                      },
                    ),
                  if (fields.font) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Row(children: [
                        SizedBox(
                            width: 86, child: Text(pdfL10n(context).tbFont)),
                        Expanded(
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: PdfFontMenuButton(
                              controller: controller,
                              fontPicker: widget.fontPicker,
                              // the box's real face (embedded/bundled shows its
                              // own name, not "Sans")
                              currentFont: controller.selectedTextFont ??
                                  captionStyle?.font ??
                                  controller.activeFont ??
                                  controller.fontFamily,
                            ),
                          ),
                        ),
                      ]),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Row(children: [
                        SizedBox(
                            width: 86, child: Text(pdfL10n(context).tbStyle)),
                        FontStyleToggles(
                          font: selectedStyle?.font ??
                              captionStyle?.font ??
                              controller.fontFamily,
                          onChanged: _setFont,
                        ),
                      ]),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Row(children: [
                        SizedBox(
                            width: 86, child: Text(pdfL10n(context).tbAlign)),
                        TextAlignToggles(
                          align: controller.selectedTextAlign ??
                              controller.preferences.textAlign ??
                              PdfTextAlign.left,
                          onChanged: _setTextAlign,
                        ),
                        const Spacer(),
                        // whole-box underline (a per-run underline is set from
                        // the inline editor's style chip)
                        IconButton(
                          key: const ValueKey('pdf-text-underline'),
                          icon:
                              const PdfIcon(Icons.format_underlined, size: 18),
                          tooltip: pdfL10n(context).tbUnderline,
                          isSelected:
                              controller.selectedFreeTextStyle?.underline ??
                                  controller.textUnderline,
                          onPressed: () => controller.setSelectedTextBoxStyle(
                              underline: !(controller
                                      .selectedFreeTextStyle?.underline ??
                                  controller.textUnderline)),
                        ),
                      ]),
                    ),
                    if (captionStyle == null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Row(children: [
                          Expanded(
                              child: Text(pdfL10n(context).textVerticalAlign)),
                          TextVerticalAlignToggles(
                            align: controller.selectedTextVerticalAlign ??
                                controller.preferences.textVerticalAlign,
                            onChanged: controller.setSelectedTextVerticalAlign,
                          ),
                        ]),
                      ),
                    if (captionStyle == null) ...[
                      _slider(
                        key: const ValueKey('pdf-text-line-spacing'),
                        label: pdfL10n(context).tbLineSpacing,
                        value: _draggingLineSpacing ??
                            controller.selectedFreeTextStyle?.lineSpacing ??
                            controller.lineSpacing,
                        min: 0.8,
                        max: 3,
                        fieldMin: 0.1,
                        fieldMax: 100,
                        display: (v) => '${v.toStringAsFixed(1)}×',
                        onChanged: (v) =>
                            setState(() => _draggingLineSpacing = v),
                        onChangeEnd: (v) {
                          controller.setSelectedTextBoxStyle(lineSpacing: v);
                          setState(() => _draggingLineSpacing = null);
                        },
                      ),
                      _slider(
                        key: const ValueKey('pdf-text-char-spacing'),
                        label: pdfL10n(context).tbCharSpacing,
                        value: _draggingCharSpacing ??
                            controller.selectedFreeTextStyle?.charSpacing ??
                            controller.charSpacing,
                        min: -2,
                        max: 10,
                        fieldMin: -kPdfTypedSizeMax,
                        fieldMax: kPdfTypedSizeMax,
                        display: (v) => '${v.toStringAsFixed(1)} pt',
                        parse: _parsePoints,
                        onChanged: (v) =>
                            setState(() => _draggingCharSpacing = v),
                        onChangeEnd: (v) {
                          controller.setSelectedTextBoxStyle(charSpacing: v);
                          setState(() => _draggingCharSpacing = null);
                        },
                      ),
                      _slider(
                        key: const ValueKey('pdf-text-font-width'),
                        label: pdfL10n(context).tbFontWidth,
                        value: _draggingFontWidth ??
                            controller.selectedFreeTextStyle?.horizontalScale ??
                            controller.fontWidth,
                        min: 50,
                        max: 200,
                        fieldMin: 1,
                        fieldMax: kPdfTypedSizeMax,
                        display: (v) => '${v.round()}%',
                        parse: _parsePoints,
                        onChanged: (v) =>
                            setState(() => _draggingFontWidth = v),
                        onChangeEnd: (v) {
                          controller.setSelectedTextBoxStyle(fontWidth: v);
                          setState(() => _draggingFontWidth = null);
                        },
                      ),
                    ],
                  ],
                  if (fields.boxColors && widget.showColor) ...[
                    _boxColorRow(
                      context: context,
                      label: pdfL10n(context).tbTextColour,
                      keyPrefix: 'pdf-text-color',
                      value: textValue,
                      onChanged: _setTextColor,
                      allowNone: false,
                    ),
                    _boxColorRow(
                      context: context,
                      label: pdfL10n(context).tbTextFill,
                      keyPrefix: 'pdf-text-fill',
                      value: fillValue,
                      onChanged: _setTextFill,
                    ),
                    _boxColorRow(
                      context: context,
                      label: pdfL10n(context).tbTextBorder,
                      keyPrefix: 'pdf-text-border',
                      value: borderValue,
                      onChanged: _setTextBorder,
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      ],
      builder: (context, menu, _) => ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          void toggle() {
            if (menu.isOpen) {
              menu.close();
              return;
            }
            _beginTextEditFocusHold();
            menu.open();
          }

          final tip = widget.fields.eraser
              ? pdfL10n(context).tbEraserSize
              : pdfL10n(context).tbStrokeOpacityFont;
          Widget holdOnPointerDown(Widget child) => Listener(
                onPointerDown: (_) => _beginTextEditFocusHold(),
                child: Focus(
                  canRequestFocus: false,
                  descendantsAreFocusable: false,
                  child: child,
                ),
              );
          if (widget.fontChipTrigger) {
            return holdOnPointerDown(
              _FontChip(
                controller: controller,
                tooltip: tip,
                onTap: toggle,
              ),
            );
          }
          return holdOnPointerDown(
            IconButton(
              icon: const PdfIcon(Icons.tune),
              tooltip: tip,
              onPressed: toggle,
            ),
          );
        },
      ),
    );
  }

  Widget _slider({
    Key? key,
    required String label,
    required double value,
    required double min,
    required double max,
    required String Function(double) display,
    double? Function(String)? parse,
    required ValueChanged<double> onChanged,
    ValueChanged<double>? onChangeEnd,
    double? fieldMin,
    double? fieldMax,
  }) {
    return Row(key: key, children: [
      SizedBox(width: 86, child: Text(label)),
      Expanded(
        child: Slider(
          key: key is ValueKey ? ValueKey('${key.value}-slider') : null,
          value: value.clamp(min, max),
          min: min,
          max: max,
          onChanged: onChanged,
          onChangeEnd: onChangeEnd,
        ),
      ),
      // the readout is editable: type an exact value (general rule across
      // the editing UI) - committing routes through the change-end callback,
      // or onChanged for sliders that have none (live-only). The typed value
      // may run past the slider's scale (fieldMin/fieldMax) within reason.
      PdfSliderValueField(
        key: key is ValueKey ? ValueKey('${key.value}-input') : null,
        value: value,
        min: min,
        max: max,
        fieldMin: fieldMin,
        fieldMax: fieldMax,
        width: 56,
        display: display,
        parse: parse,
        onSubmit: onChangeEnd ?? onChanged,
      ),
    ]);
  }
}

/// The Insert / free-text font chip - "Aa  Sans  14" - that opens the
/// style popup. Reflects the selected free text's style, else the
/// creation defaults.
class _FontChip extends StatelessWidget {
  const _FontChip({
    required this.controller,
    required this.tooltip,
    required this.onTap,
  });

  final PdfEditingController controller;
  final String tooltip;
  final VoidCallback onTap;

  static String _familyLabel(PdfTextFont font) {
    // an embedded/bundled/custom face shows its own name, not the base-14
    // family "Sans" - matching the style popup's font button
    if (font is! PdfStandardFont) {
      return font is PdfEmbeddedFont ? font.displayName : font.resourceName;
    }
    final base = font.family.label;
    final suffix = switch ((font.isBold, font.isItalic)) {
      (true, true) => ' BI',
      (true, false) => ' B',
      (false, true) => ' I',
      (false, false) => '',
    };
    return '$base$suffix';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = controller.selectedTextStyle;
    // reflect the box's real face (an embedded/bundled font shows its own
    // name) the same way the style popup's font button does, so the chip
    // and popup never disagree
    final font = controller.selectedTextFont ??
        controller.activeFont ??
        style?.font ??
        controller.fontFamily;
    final size = (style?.size ?? controller.preferences.fontSize).round();
    return Tooltip(
      message: tooltip,
      child: Material(
        color: scheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(color: scheme.outline),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Text('Aa',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
              const SizedBox(width: 8),
              Text(_familyLabel(font), style: const TextStyle(fontSize: 13)),
              const SizedBox(width: 6),
              Text('$size',
                  style: TextStyle(
                    fontFeatures: const [FontFeature.tabularFigures()],
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  )),
              const SizedBox(width: 2),
              PdfIcon(Icons.expand_more,
                  size: 16, color: scheme.onSurfaceVariant),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Draws a short segment with [ending] rendered at one end - the preview
/// icon for the line-ending dropdown. Purely indicative geometry (not the
/// exact appearance the editor generates), oriented so [atEnd] puts the
/// ending on the right.
class _LineEndingPainter extends CustomPainter {
  const _LineEndingPainter(this.ending,
      {required this.atEnd, required this.color});

  final PdfLineEnding ending;
  final bool atEnd;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final cy = size.height / 2;
    // the tip is the end the shape decorates; the line runs to the far side
    final tipX = atEnd ? size.width - 2.0 : 2.0;
    final farX = atEnd ? 2.0 : size.width - 2.0;
    // unit vector from tip back along the line, and the perpendicular
    final ux = farX > tipX ? 1.0 : -1.0;
    final tip = Offset(tipX, cy);
    canvas.drawLine(Offset(farX, cy), tip, stroke);
    const s = 6.0; // characteristic size in preview px
    Offset at(double along, double across) =>
        Offset(tip.dx + ux * along, cy + across);
    switch (ending) {
      case PdfLineEnding.none:
        break;
      case PdfLineEnding.closedArrow:
      case PdfLineEnding.openArrow:
        final path = Path()
          ..moveTo(at(s, -s * 0.4).dx, at(s, -s * 0.4).dy)
          ..lineTo(tip.dx, tip.dy)
          ..lineTo(at(s, s * 0.4).dx, at(s, s * 0.4).dy);
        if (ending == PdfLineEnding.closedArrow) {
          path.close();
          canvas.drawPath(path, fill);
        } else {
          canvas.drawPath(path, stroke);
        }
      case PdfLineEnding.rClosedArrow:
      case PdfLineEnding.rOpenArrow:
        final path = Path()
          ..moveTo(at(0, -s * 0.4).dx, at(0, -s * 0.4).dy)
          ..lineTo(at(s, 0).dx, at(s, 0).dy)
          ..lineTo(at(0, s * 0.4).dx, at(0, s * 0.4).dy);
        if (ending == PdfLineEnding.rClosedArrow) {
          path.close();
          canvas.drawPath(path, fill);
        } else {
          canvas.drawPath(path, stroke);
        }
      case PdfLineEnding.diamond:
        final path = Path()
          ..moveTo(at(s * 0.5, 0).dx, at(s * 0.5, 0).dy)
          ..lineTo(at(0, -s * 0.5).dx, at(0, -s * 0.5).dy)
          ..lineTo(at(-s * 0.5, 0).dx, at(-s * 0.5, 0).dy)
          ..lineTo(at(0, s * 0.5).dx, at(0, s * 0.5).dy)
          ..close();
        canvas.drawPath(path, fill);
      case PdfLineEnding.square:
        canvas.drawRect(
            Rect.fromCenter(center: tip, width: s, height: s), fill);
      case PdfLineEnding.circle:
        canvas.drawCircle(tip, s * 0.5, fill);
      case PdfLineEnding.butt:
        canvas.drawLine(at(0, -s * 0.5), at(0, s * 0.5), stroke);
      case PdfLineEnding.slash:
        canvas.drawLine(Offset(tip.dx - s * 0.3, cy + s * 0.5),
            Offset(tip.dx + s * 0.3, cy - s * 0.5), stroke);
    }
  }

  @override
  bool shouldRepaint(_LineEndingPainter old) =>
      old.ending != ending || old.atEnd != atEnd || old.color != color;
}

/// The properties bar's shape-fill control: a fill-bucket button underlined
/// with the current fill (struck through for none) that opens the fill
/// swatch row - the tune popup's Fill row, one click away.
class _InlineFillButton extends StatelessWidget {
  const _InlineFillButton({
    super.key,
    required this.label,
    required this.value,
    required this.palette,
    required this.onChanged,
    required this.pickColor,
  });

  final String label;
  final Color? value;
  final List<Color> palette;
  final ValueChanged<Color?> onChanged;
  final Future<Color?> Function(BuildContext context, Color initial) pickColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fill = value;
    return MenuAnchor(
      menuChildren: [
        Builder(
          builder: (context) => Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: SizedBox(
              width: 300,
              child: PdfColorSwatchRow(
                label: label,
                keyPrefix: 'pdf-inline-fill',
                value: fill,
                palette: palette,
                onChanged: (color) {
                  onChanged(color);
                  MenuController.maybeOf(context)?.close();
                },
                pickColor: pickColor,
              ),
            ),
          ),
        ),
      ],
      builder: (context, menu, _) => IconButton(
        tooltip: label,
        onPressed: () => menu.isOpen ? menu.close() : menu.open(),
        icon: SizedBox(
          width: 24,
          height: 24,
          child: Stack(children: [
            const Positioned(
              left: 2,
              top: 0,
              child: PdfIcon(Icons.format_color_fill, size: 20),
            ),
            Positioned(
              left: 2,
              right: 2,
              bottom: 0,
              height: 5,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: fill ?? Colors.transparent,
                  border: Border.all(color: scheme.outline, width: 1),
                  borderRadius: BorderRadius.circular(1),
                ),
                child: fill == null
                    ? CustomPaint(painter: _NoFillStrike(scheme.error))
                    : null,
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// The diagonal "none" stroke across an empty fill bar.
class _NoFillStrike extends CustomPainter {
  const _NoFillStrike(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawLine(
      Offset(0, size.height),
      Offset(size.width, 0),
      Paint()
        ..color = color
        ..strokeWidth = 1.2,
    );
  }

  @override
  bool shouldRepaint(_NoFillStrike old) => old.color != color;
}

/// A docked group toolbar as a drop target for another toolbar's grip while
/// the user customizes: the drop lands before or after it, by which half of
/// it the pointer is over, and a bar on that side shows where.
class _ToolStripReorderTarget extends StatefulWidget {
  const _ToolStripReorderTarget({
    required this.kind,
    required this.axis,
    required this.onDrop,
    required this.child,
  });

  final PdfEditToolGroup kind;
  final Axis axis;
  final void Function(PdfEditToolGroup dragged, {required bool after}) onDrop;
  final Widget child;

  @override
  State<_ToolStripReorderTarget> createState() =>
      _ToolStripReorderTargetState();
}

class _ToolStripReorderTargetState extends State<_ToolStripReorderTarget> {
  /// While a toolbar hovers: whether it would land after this one.
  bool? _after;

  bool _afterAt(Offset global) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return true;
    final local = box.globalToLocal(global);
    return widget.axis == Axis.horizontal
        ? local.dx > box.size.width / 2
        : local.dy > box.size.height / 2;
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return DragTarget<PdfToolbarDragData>(
      onWillAcceptWithDetails: (details) {
        final id = details.data.id;
        return id is PdfEditToolGroup && id != widget.kind;
      },
      onMove: (details) {
        final after = _afterAt(details.offset);
        if (after != _after) setState(() => _after = after);
      },
      onLeave: (_) => setState(() => _after = null),
      onAcceptWithDetails: (details) {
        final after = _afterAt(details.offset);
        setState(() => _after = null);
        widget.onDrop(details.data.id! as PdfEditToolGroup, after: after);
      },
      builder: (context, candidates, rejected) {
        final after = _after;
        if (candidates.isEmpty || after == null) return widget.child;
        final marker = BorderSide(color: color, width: 3);
        return DecoratedBox(
          key: const ValueKey('pdf-tool-bar-drop-marker'),
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            border: widget.axis == Axis.horizontal
                ? Border(
                    left: after ? BorderSide.none : marker,
                    right: after ? marker : BorderSide.none)
                : Border(
                    top: after ? BorderSide.none : marker,
                    bottom: after ? marker : BorderSide.none),
          ),
          child: widget.child,
        );
      },
    );
  }
}
