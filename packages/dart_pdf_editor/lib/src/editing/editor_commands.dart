import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../design/editor_presenter.dart';
import '../l10n/pdf_l10n.dart';
import '../pdf_editor_view.dart' show PdfEditorFeatures;
import '../pdf_viewer.dart';
import 'editing_color_pick.dart';
import 'editing_color_processing.dart';
import 'editing_controller.dart';
import 'editing_measure.dart';
import 'editing_preferences.dart';
import 'editing_signature.dart';
import 'editing_stamps.dart';
import 'editing_table.dart';
import 'editing_takeoff.dart';
import 'editing_tool_catalog.dart';
import 'models/panel_dock.dart';
import 'models/prompts.dart';
import 'tool_shortcuts.dart';

/// An armable tool choice: an editing [tool], or a text-[markup] kind. Both
/// null is Hand (plain reader) mode.
typedef PdfToolChoice = ({PdfEditTool? tool, PdfMarkupKind? markup});

/// Which part of the editor a [PdfCommand] belongs to - what a command
/// palette shows as its source and what a host filters on.
enum PdfCommandCategory {
  /// Arms an editing tool or text markup, or invokes a stock dock action.
  tool,

  /// Shows or hides a dockable panel.
  panel,

  /// A view option or view mode.
  view,

  /// A document action - save, save as.
  document,

  /// Anything a host adds.
  custom,
}

/// One thing the editor can do, described as data: what to call it, how to
/// draw it, whether it applies right now and how to run it.
///
/// [PdfEditorCommands.catalog] lists the editor's own; a host builds its own
/// to put in a tool group ([PdfToolEntry.command]) or next to the stock ones
/// in a command palette or menu. [label], [icon] and [invoke] are the only
/// required parts.
@immutable
class PdfCommand {
  const PdfCommand({
    required this.id,
    required this.icon,
    required this.label,
    required this.invoke,
    this.tooltip,
    this.shortcut,
    this.shortcutLabel,
    this.enabled = PdfCommand.alwaysEnabled,
    this.selected = PdfCommand.neverSelected,
    this.category = PdfCommandCategory.custom,
    this.toolGroup,
  });

  /// A stable identity, e.g. `tool-rectangle`, `panel-search` or `save`.
  final String id;

  final IconData icon;

  /// The localized name.
  final String Function(BuildContext context) label;

  /// A fuller hover hint; null falls back to [label].
  final String Function(BuildContext context)? tooltip;

  /// The key that runs this command where the editor binds it, if any.
  final ShortcutActivator? shortcut;

  /// A display form of [shortcut] (`R`, `⇧L`), when there is one.
  final String? shortcutLabel;

  /// Whether the command can run now.
  final ValueListenable<bool> enabled;

  /// Whether the command's state is on: an armed tool, a visible panel, the
  /// current view mode.
  final ValueListenable<bool> selected;

  final PdfCommandCategory category;

  /// The dock group a [PdfCommandCategory.tool] command comes from.
  final PdfToolGroup? toolGroup;

  /// Runs the command. [context] is where any prompt it needs opens (the
  /// measuring scale, a signature) - any context under the app's
  /// [Navigator] and localizations.
  final Future<void> Function(BuildContext context) invoke;

  /// [tooltip], or [label] when there is none.
  String tooltipOf(BuildContext context) => (tooltip ?? label).call(context);

  /// A listenable that is always true - the default [enabled].
  static const ValueListenable<bool> alwaysEnabled = _ConstantFlag(true);

  /// A listenable that is always false - the default [selected].
  static const ValueListenable<bool> neverSelected = _ConstantFlag(false);

  @override
  String toString() => 'PdfCommand($id)';
}

class _ConstantFlag implements ValueListenable<bool> {
  const _ConstantFlag(this.value);

  @override
  final bool value;

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}

/// A [ValueListenable] read off another [Listenable]: [value] is recomputed
/// on every read and listeners ride on [source].
class _DerivedFlag implements ValueListenable<bool> {
  _DerivedFlag(this.source, this.read);

  final Listenable source;
  final bool Function() read;

  @override
  bool get value => read();

  @override
  void addListener(VoidCallback listener) => source.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => source.removeListener(listener);
}

class _RecentTools extends ChangeNotifier
    implements ValueListenable<List<PdfToolChoice>> {
  List<PdfToolChoice> _value = const [];

  @override
  List<PdfToolChoice> get value => _value;

  void set(List<PdfToolChoice> next, {bool notify = true}) {
    _value = List.unmodifiable(next);
    if (notify) notifyListeners();
  }

  void announce() => notifyListeners();
}

/// The editor's intents as one object: arm a tool (asking for whatever it
/// needs first), open a tool group, apply text markup or a colour, flatten,
/// and the recently used tools - what the stock [PdfEditingToolbar] runs and
/// what a host's own toolbar, menu, command palette or keyboard handler can
/// run too, with the same results.
///
/// [PdfEditorView] owns one and provides it to everything beneath it (pass
/// [PdfEditorView.commands] to own it yourself, e.g. to reach it from a
/// command palette above the editor). A standalone [PdfEditingToolbar]
/// shares the commands above it when they drive the same controller, and
/// otherwise owns its own. Find them with [PdfEditorCommands.of].
///
/// The prompts some commands need first - the measuring scale for a measure
/// tool, a drawn signature for the signature tool - open as the stock
/// Material dialogs for now, so they need a Material host.
class PdfEditorCommands extends ChangeNotifier {
  PdfEditorCommands({
    required PdfEditingController controller,
    required this.viewerController,
    List<PdfToolGroup> toolGroups = pdfToolGroups,
    this.preferences,
    this.viewMode,
    this.features,
    this.tools,
    this.toolShortcuts = pdfEditToolShortcuts,
    this.onSave,
    this.onSaveAs,
    this.saveEnabled,
  })  : _controller = controller,
        _toolGroups = toolGroups,
        _openGroupId = _restingGroupIdIn(toolGroups) {
    _resetRecentTools();
    controller.addListener(_trackRecentTool);
  }

  /// The commands provided above [context], or null.
  static PdfEditorCommands? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<PdfEditorCommandsScope>()
      ?.commands;

  /// The commands provided above [context]: by [PdfEditorView], by a
  /// [PdfEditingToolbar] for its own subtree, or by a
  /// [PdfEditorCommandsScope] a host places itself.
  static PdfEditorCommands of(BuildContext context) {
    final commands = maybeOf(context);
    assert(
        commands != null,
        'No PdfEditorCommands above this context. They are provided by '
        'PdfEditorView, by PdfEditingToolbar for its subtree, or by a '
        'PdfEditorCommandsScope.');
    return commands!;
  }

  // ---- what the commands drive ------------------------------------------

  PdfEditingController _controller;
  List<PdfToolGroup> _toolGroups;
  bool _disposed = false;

  /// The edit session the commands drive.
  ///
  /// Swapping it (a new document) starts the recently used tools afresh but
  /// keeps the open tool group, as the stock toolbar always has.
  PdfEditingController get controller => _controller;
  set controller(PdfEditingController value) {
    if (identical(value, _controller)) return;
    _controller.removeListener(_trackRecentTool);
    _controller = value;
    _resetRecentTools(notify: false);
    value.addListener(_trackRecentTool);
    // A swap usually lands while a parent is building; tell listeners once
    // that build is over rather than from inside it.
    scheduleMicrotask(() {
      if (!_disposed) _recent.announce();
    });
  }

  /// The viewer whose text selection markup reads and whose selection tool
  /// changes clear.
  PdfViewerController viewerController;

  /// The tool groups, in dock order - the same list the toolbar shows.
  List<PdfToolGroup> get toolGroups => _toolGroups;
  set toolGroups(List<PdfToolGroup> value) {
    if (identical(value, _toolGroups)) return;
    final wasResting = _openGroupId == _restingGroupIdIn(_toolGroups);
    _toolGroups = value;
    if (wasResting) _openGroupId = _restingGroupIdIn(value);
  }

  /// The preferences the panel and view commands toggle. Null uses the
  /// session's own [PdfEditingController.preferences].
  PdfEditingPreferences? preferences;

  /// The live view mode the reflow and page-grid commands switch. Null
  /// leaves them out of [catalog].
  PdfViewModeHolder? viewMode;

  /// The editor surfaces that exist, which decides which panel and view
  /// commands [catalog] lists. Null - a toolbar without the stock shell -
  /// lists the tools only.
  PdfEditorFeatures? features;

  /// The editing tools [catalog] offers, null meaning all of them.
  Set<PdfEditTool>? tools;

  /// The tool key bindings [catalog] reports as each tool's shortcut.
  Map<PdfEditTool, PdfToolShortcut> toolShortcuts;

  /// Saves the document; [catalog] lists a Save command when set.
  VoidCallback? onSave;

  /// Saves the document elsewhere; [catalog] lists Save as when set.
  VoidCallback? onSaveAs;

  /// Whether Save can run now. Null means whenever the document has
  /// unsaved edits.
  bool Function()? saveEnabled;

  /// Host callbacks passed to the library's stock management dialogs.
  PdfTextPrompt? textPrompt;
  PdfImagePicker? imagePicker;
  PdfStampExportCallback? onExportStamps;
  PdfStampImportCallback? onImportStamps;

  PdfEditingPreferences get _prefs => preferences ?? _controller.preferences;

  // ---- tool groups ------------------------------------------------------

  static String? _restingGroupIdIn(List<PdfToolGroup> groups) {
    for (final group in groups) {
      if (group.kind == PdfEditToolGroup.select) return group.id;
    }
    return 'select';
  }

  String? _openGroupId;

  /// Which group's strip is open when no group tool is armed (Select,
  /// Markup, Measure and Edit can be open with nothing armed). When a tool
  /// *is* armed, its group wins - see [currentGroupId].
  String? get openGroupId => _openGroupId;
  set openGroupId(String? value) {
    if (value == _openGroupId) return;
    _openGroupId = value;
    notifyListeners();
  }

  /// The group of the armed tool or markup kind, else the explicitly opened
  /// group.
  String? get currentGroupId => armedGroup?.id ?? _openGroupId;

  /// The group the armed tool or markup kind belongs to.
  PdfToolGroup? get armedGroup {
    final markup = _controller.markupTool;
    if (markup != null) return groupForMarkup(markup);
    return groupForTool(_controller.tool);
  }

  /// The group [tool] sits in, or null.
  PdfToolGroup? groupForTool(PdfEditTool? tool) {
    if (tool == null) return null;
    for (final group in _toolGroups) {
      for (final entry in group.tools) {
        if (entry.tool == tool) return group;
      }
    }
    return null;
  }

  /// The group [markup] sits in, or null.
  PdfToolGroup? groupForMarkup(PdfMarkupKind markup) {
    for (final group in _toolGroups) {
      for (final entry in group.tools) {
        if (entry.markup == markup) return group;
      }
    }
    return null;
  }

  /// Opens [group] and, when arming is side-effect-free, arms [toolOnOpen] -
  /// the tool last used in it, else its [PdfToolGroup.defaultTool] - so its
  /// settings are live immediately. Opening the open group again collapses
  /// back to Select; opening Select while Select is armed drops to
  /// plain-reader mode.
  void openGroup(PdfToolGroup group) {
    _returnKeyboard();
    final navigation = group.kind == PdfEditToolGroup.select;
    if (currentGroupId == group.id && !navigation) {
      openGroupId = _restingGroupIdIn(_toolGroups);
      _controller.tool = PdfEditTool.select;
      return;
    }
    if (navigation && _controller.tool == PdfEditTool.select) {
      openGroupId = null;
      _controller.tool = null;
      return;
    }
    openGroupId = group.id;
    if (groupForTool(_controller.tool)?.id == group.id) return;
    _controller.tool = toolOnOpen(group);
    if (_controller.tool != null) viewerController.clearSelection();
    // markup arms no tool, so its style scope is set explicitly (after the
    // tool reset above, which would otherwise clear it) - this is what lets
    // the highlighter keep its own colour from the other tools'
    if (group.kind == PdfEditToolGroup.markup) {
      _controller.useMarkupStyleScope();
    }
  }

  /// The tool opening [group] arms: the one last used in it
  /// ([PdfEditingPreferences.lastToolInGroup] - remembered across sessions),
  /// so switching from Shapes to Insert and back returns to the line tool
  /// rather than the rectangle; else [PdfToolGroup.defaultTool].
  ///
  /// The remembered tool is only re-armed when that needs no prompt and
  /// changes nothing: a measure tool once a scale is set, the signature tool
  /// once a signature is drawn, and never a tool the group no longer lists
  /// or [tools] leaves out. Groups that wait for an explicit tap (Edit,
  /// whose tools change the document) still arm nothing; Measure does
  /// re-arm, since its only reason to wait is the scale prompt.
  PdfEditTool? toolOnOpen(PdfToolGroup group) {
    final fallback = group.defaultTool;
    final remembers =
        fallback != null || group.kind == PdfEditToolGroup.measure;
    if (!remembers) return fallback;
    final last = _prefs.lastToolInGroup(group.id);
    if (last == null ||
        !(tools?.contains(last) ?? true) ||
        !group.tools.any((entry) => entry.tool == last) ||
        !_armsWithoutPrompt(last)) {
      return fallback;
    }
    return last;
  }

  /// Whether arming [tool] directly skips nothing [toggleTool] would ask
  /// for first.
  bool _armsWithoutPrompt(PdfEditTool tool) => switch (tool) {
        PdfEditTool.measureDistance ||
        PdfEditTool.measurePerimeter ||
        PdfEditTool.measureArea ||
        PdfEditTool.measureVolume ||
        PdfEditTool.measureSlope ||
        PdfEditTool.measureAngle ||
        PdfEditTool.measureArc =>
          _controller.measurementScaleFor(viewerController.currentPage) != null,
        PdfEditTool.signature => _controller.activeSavedSignature != null,
        PdfEditTool.calibrate => false,
        _ => true,
      };

  /// Hand mode: no tool, pages pan.
  void activateHandMode() {
    _returnKeyboard();
    if (_controller.isHandMode) return;
    openGroupId = null;
    _controller.activateHandMode();
    viewerController.clearSelection();
  }

  /// Select mode: pick, move and resize what is on the page.
  void activateSelectMode() {
    _returnKeyboard();
    if (_controller.tool == PdfEditTool.select) return;
    openGroupId = _restingGroupIdIn(_toolGroups);
    _controller.tool = PdfEditTool.select;
    viewerController.clearSelection();
  }

  /// Backs out of the armed tool, markup kind or saved-annotation placement
  /// to whichever of Hand or Select was used last
  /// ([PdfEditingController.navigationMode]) - what Escape does. The open
  /// strip follows: Select's resting dock, or none for Hand.
  void returnToNavigationMode() {
    final next = _controller.navigationMode;
    openGroupId = next.armsSelect ? _restingGroupIdIn(_toolGroups) : null;
    _controller.returnToNavigationMode();
    _returnKeyboard();
  }

  /// Disarms whatever tool or markup kind is armed, to plain-reader mode.
  void clearTool() {
    _returnKeyboard();
    if (_controller.tool == null && _controller.markupTool == null) return;
    openGroupId = null;
    _controller.tool = null;
    viewerController.clearSelection();
  }

  // ---- tools ------------------------------------------------------------

  /// Arms [tool], first running what it needs: a measuring scale for the
  /// measure tools, a drawn signature for the signature tool. Already armed
  /// is a no-op. Returns whether [tool] is armed afterwards - false when a
  /// prompt was dismissed.
  Future<bool> armTool(BuildContext context, PdfEditTool tool) async {
    if (_controller.tool == tool) return true;
    await toggleTool(context, tool);
    return _controller.tool == tool;
  }

  /// The toolbar's tap: arms [tool] (with [armTool]'s prerequisites), or,
  /// when it is already armed, drops back to Select. Returns whether [tool]
  /// is armed afterwards.
  Future<bool> toggleTool(BuildContext context, PdfEditTool tool) async {
    switch (tool) {
      case PdfEditTool.measureDistance:
      case PdfEditTool.measurePerimeter:
      case PdfEditTool.measureArea:
      case PdfEditTool.measureVolume:
      case PdfEditTool.measureSlope:
      case PdfEditTool.measureAngle:
      case PdfEditTool.measureArc:
        await _toggleMeasureTool(context, tool);
      case PdfEditTool.signature:
        await _toggleSignatureTool(context);
      default:
        toggleToolNow(tool);
    }
    return _controller.tool == tool;
  }

  /// Toggles [tool] with no prerequisites: arms it, or drops back to Select
  /// when it is already armed - never to no tool at all, so tapping the
  /// active tool off leaves things selectable. Clears the text selection.
  void toggleToolNow(PdfEditTool tool) {
    // arming Redact over a text selection marks it, as a markup tool does
    if (tool == PdfEditTool.redact &&
        _controller.tool != tool &&
        viewerController.hasSelection) {
      redactSelection();
    }
    _controller.tool = _controller.tool == tool ? PdfEditTool.select : tool;
    viewerController.clearSelection();
    _returnKeyboard();
  }

  /// Hands the keyboard back to the viewer after a toolbar or menu control
  /// changed the mode. The control may own focus, and the viewer's Escape
  /// and tool keys only fire while the viewer has it - so without this,
  /// Escape after opening a group (which arms its last tool), choosing
  /// Hand/Select or a markup kind reached nothing until a click on the
  /// page, which with a tool armed would also have placed something.
  void _returnKeyboard() => viewerController.requestKeyboardFocus();

  /// Arms the stamp tool for its picker menu (no toggle). Focus goes to the
  /// viewer before the menu opens, so it is where focus returns when the
  /// menu closes and Escape then disarms the stamp.
  void armStampTool() {
    _returnKeyboard();
    if (_controller.tool == PdfEditTool.stamp) return;
    _controller.tool = PdfEditTool.stamp;
    viewerController.clearSelection();
  }

  Future<void> _toggleMeasureTool(
      BuildContext context, PdfEditTool tool) async {
    if (_controller.tool == tool) {
      _controller.tool = PdfEditTool.select;
      _returnKeyboard();
      return;
    }
    final editing = _controller;
    final page = viewerController.currentPage;
    if (editing.measurementScaleFor(page) == null) {
      await setMeasurementScale(context);
      if (!identical(editing, _controller) ||
          page != viewerController.currentPage ||
          editing.measurementScaleFor(page) == null) {
        return;
      }
    }
    toggleToolNow(tool);
  }

  Future<void> _toggleSignatureTool(BuildContext context) async {
    if (_controller.tool == PdfEditTool.signature) {
      _controller.tool = PdfEditTool.select;
      _returnKeyboard();
      return;
    }
    final drawn = _controller.activeSavedSignature == null;
    if (drawn && !await drawSignature(context)) return;
    toggleToolNow(PdfEditTool.signature);
    // Arming the tool restores the signature style scope over whatever
    // drawSignature just seeded, so seed it again now the scope is live.
    if (drawn) {
      _seedSignatureStyle(_controller.activeSavedSignature!.signature);
    }
  }

  /// Asks for the measuring scale on the current drawing.
  Future<void> setMeasurementScale(BuildContext context) async {
    final editing = _controller;
    final page = viewerController.currentPage;
    final scale = await _promptMeasurementScale(context);
    if (scale != null && identical(editing, _controller)) {
      editing.setMeasurementScale(page, scale);
    }
  }

  /// Asks for a drawn signature and saves it as the active one, styling the
  /// signature tool after it. Returns false when the pad was dismissed.
  Future<bool> drawSignature(BuildContext context) async {
    final signature = await _promptSignature(context);
    if (signature == null) return false;
    _controller.addSavedSignature(signature);
    _seedSignatureStyle(signature);
    return true;
  }

  /// Points the tool's colour and pen width at what [signature] was drawn
  /// with - the placed ink follows the toolbar, not the record, so this is
  /// what makes the stamp match the pad. Both stay editable afterwards.
  void _seedSignatureStyle(PdfInkSignature signature) {
    _controller.color = Color(0xFF000000 | signature.color);
    _controller.preferences.strokeWidth = signature.strokeWidth;
  }

  // ---- markup, colour, flatten -------------------------------------------

  /// Arms [kind] and, when text is selected in the viewer, marks it up
  /// straight away and clears the selection.
  void applyMarkup(PdfMarkupKind kind) {
    _controller.markupTool = kind;
    _returnKeyboard();
    if (!viewerController.hasSelection) return;
    markupSelection(kind);
    viewerController.clearSelection();
  }

  /// Marks the viewer's current text selection up as [kind], without arming
  /// anything.
  void markupSelection(PdfMarkupKind kind) {
    // capture before the edit: the document swap clears the selection
    final quadsByPage = {
      for (final page in viewerController.selectionPages)
        page: viewerController.selectionRectsOn(page),
    };
    _controller.addMarkup(kind, quadsByPage);
  }

  /// Marks the viewer's current text selection for redaction (one /Redact
  /// mark per page over the selected glyphs). Nothing is removed until the
  /// marks are applied.
  void redactSelection() {
    // capture before the edit: the document swap clears the selection
    final quadsByPage = {
      for (final page in viewerController.selectionPages)
        page: viewerController.selectionRectsOn(page),
    };
    _controller.addRedactionQuads(quadsByPage);
  }

  /// Sets the creation colour - and recolours the selection in place when
  /// the whole selection restyles (selected text in an open text box, or the
  /// selected annotations).
  void applyColor(Color color) {
    _controller.color = color;
    if (_controller.restyleEditingTextSelection(
        color: color.toARGB32() & 0xFFFFFF)) {
      return;
    }
    if (_controller.canRestyleSelected) {
      _controller.restyleSelected(color: color);
    }
  }

  /// Flattens every annotation into page content, with a notice that offers
  /// Undo.
  void flatten(BuildContext context) {
    final flattened = _controller.flattenDocument();
    showUndoNotice(
      context,
      flattened
          ? pdfL10n(context).tbAnnotationsFlattened
          : pdfL10n(context).tbNoAnnotationsToFlatten,
      undoable: flattened,
    );
  }

  /// Flattens every form field into page content, with a notice that offers
  /// Undo.
  void flattenFormFields(BuildContext context) {
    final flattened = _controller.flattenFormFields();
    showUndoNotice(
      context,
      flattened
          ? pdfL10n(context).tbFormFieldsFlattened
          : pdfL10n(context).tbNoFormFieldsToFlatten,
      undoable: flattened,
    );
  }

  /// Shows [message] as a transient notice, with Undo when [undoable] and
  /// there is something to undo.
  void showUndoNotice(BuildContext context, String message,
      {required bool undoable}) {
    _showNotice(context, message,
        onUndo: undoable && _controller.canUndo ? _controller.undo : null);
  }

  /// Opens the handwritten signature library, preserving the host's rename
  /// prompt and the controller's add/redraw/select/delete behavior.
  Future<void> manageSignatures(BuildContext context,
      {PdfTextPrompt? renamePrompt}) {
    final controller = _controller;
    final prompt = renamePrompt ?? textPrompt ?? pdfPresentTextPrompt;
    Future<PdfInkSignature?> capture(BuildContext context,
            {PdfInkSignature? initial}) =>
        PdfEditorPresenter.of(context).signature(
          context,
          PdfSignatureRequest(
            initialColor: initial == null
                ? controller.color
                : Color(0xFF000000 | initial.color),
            initialStrokeWidth:
                initial?.strokeWidth ?? controller.preferences.strokeWidth,
            pickColor: (context, color) => pickEditingColor(context, controller,
                initial: color, fromPage: false),
          ),
        );
    return showPdfSignatureLibrary(
      context,
      signatures: controller.savedSignatures,
      activeId: controller.activeSavedSignature?.id,
      onAdd: (context) async {
        final drawing = await capture(context);
        return drawing == null ? null : controller.addSavedSignature(drawing);
      },
      onRename: (context, signature) async {
        final name = await prompt(context,
            title: pdfL10n(context).signatureLibraryRenameTitle,
            initial: signature.name,
            multiline: false);
        if (name == null || !controller.renameSavedSignature(signature, name)) {
          return null;
        }
        return controller.savedSignatures
            .firstWhere((entry) => entry.id == signature.id);
      },
      onRedraw: (context, signature) async {
        final drawing = await capture(context, initial: signature.signature);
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
  }

  /// Opens the stamp library with the same optional host image/file callbacks
  /// as the toolbar.
  Future<void> manageStamps(
    BuildContext context, {
    required PdfImagePicker? pickImage,
    required PdfStampExportCallback? exportStamps,
    required PdfStampImportCallback? importStamps,
  }) =>
      showPdfStampPicker(context,
          controller: _controller,
          imagePicker: pickImage,
          onExportStamps: exportStamps,
          onImportStamps: importStamps);

  /// Opens the document-wide colour processing tool, using the same dialog
  /// and success notice as either toolbar presentation.
  Future<void> showColorProcessing(BuildContext context) async {
    final controller = _controller;
    final count = await showPdfColorProcessingDialog(
      context,
      controller: controller,
      preferences: controller.preferences,
    );
    if (count == null || _disposed || !context.mounted) return;
    PdfEditorPresenter.of(context).notice(
      context,
      PdfEditorNotice(pdfL10n(context).tbColorsReplaced(count),
          kind: PdfNoticeKind.success),
    );
  }

  /// Opens the table editor on the page currently visible in the viewer.
  Future<void> insertTable(BuildContext context) => showPdfTableEditor(
        context,
        controller: _controller,
        pageIndex: viewerController.currentPage,
      );

  /// Opens the stock takeoff totals sheet.
  Future<void> showTakeoffTotals(BuildContext context) =>
      PdfEditorPresenter.of(context).sheet<void>(
        context,
        PdfSheetRequest<void>(
          builder: (context) => SafeArea(
            child: SingleChildScrollView(
              child: PdfTakeoffPanel(controller: _controller),
            ),
          ),
        ),
      );

  /// Applies redactions only after the existing irreversible-operation
  /// confirmation (and optional flatten-to-images mode).
  Future<void> applyRedactions(BuildContext context) async {
    final controller = _controller;
    if (!controller.hasRedactionMarks) return;
    final revision = controller.revisionId;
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
    if (!confirmed ||
        _disposed ||
        !context.mounted ||
        !identical(controller, _controller) ||
        controller.revisionId != revision) {
      return;
    }
    final burned = images
        ? await controller.applyRedactionsAsImages()
        : controller.applyRedactions();
    if (_disposed || !context.mounted) return;
    showUndoNotice(
      context,
      burned
          ? pdfL10n(context).tbRedactionsApplied
          : pdfL10n(context).tbNoRedactionsToApply,
      undoable: false,
    );
  }

  /// Whether the toolbar's colour-processing action is part of an exposed
  /// editing surface. A restricted tool set must not unlock this operation.
  static bool allowsColorProcessing(Set<PdfEditTool>? tools,
          {required bool showColorProcessing}) =>
      showColorProcessing &&
      (tools == null ||
          tools.any((tool) => switch (tool) {
                PdfEditTool.content ||
                PdfEditTool.form ||
                PdfEditTool.redact ||
                PdfEditTool.snapshot =>
                  true,
                _ => false,
              }));

  /// Opens the search panel in its find-to-redact mode.
  void findToRedact() => _prefs
    ..searchRedactExpanded = true
    ..showSearchResultsPanel = true;

  PdfCommand _stockAction(PdfStockToolAction action, PdfToolGroup? group) {
    final controller = _controller;
    bool enabled() =>
        !_disposed &&
        identical(controller, _controller) &&
        switch (action) {
          PdfStockToolAction.undo => controller.canUndo,
          PdfStockToolAction.redo => controller.canRedo,
          PdfStockToolAction.flattenForm => controller.acroForm != null,
          PdfStockToolAction.applyRedactions => controller.hasRedactionMarks,
          _ => true,
        };
    return PdfCommand(
      id: action.id,
      icon: action.icon,
      label: action.label,
      tooltip: action.tooltip,
      category: PdfCommandCategory.tool,
      toolGroup: group,
      enabled: _DerivedFlag(controller, enabled),
      selected: action == PdfStockToolAction.hand
          ? _DerivedFlag(controller, () => controller.isHandMode)
          : PdfCommand.neverSelected,
      invoke: (context) async {
        if (!enabled()) return;
        switch (action) {
          case PdfStockToolAction.hand:
            activateHandMode();
          case PdfStockToolAction.undo:
            controller.undo();
          case PdfStockToolAction.redo:
            controller.redo();
          case PdfStockToolAction.insertTable:
            await insertTable(context);
          case PdfStockToolAction.drawSignature:
            await drawSignature(context);
          case PdfStockToolAction.manageSignatures:
            await manageSignatures(context);
          case PdfStockToolAction.manageStamps:
            await manageStamps(context,
                pickImage: imagePicker,
                exportStamps: onExportStamps,
                importStamps: onImportStamps);
          case PdfStockToolAction.measurementScale:
            await setMeasurementScale(context);
          case PdfStockToolAction.takeoffTotals:
            await showTakeoffTotals(context);
          case PdfStockToolAction.colorProcessing:
            await showColorProcessing(context);
          case PdfStockToolAction.flatten:
            flatten(context);
          case PdfStockToolAction.flattenForm:
            flattenFormFields(context);
          case PdfStockToolAction.findToRedact:
            findToRedact();
          case PdfStockToolAction.applyRedactions:
            await applyRedactions(context);
        }
      },
    );
  }

  // ---- prompts ----------------------------------------------------------
  //
  // Every prompt and notice the commands raise goes through the nearest
  // [PdfEditorPresenter] (see [PdfEditorScope]).

  Future<PdfMeasurementScale?> _promptMeasurementScale(BuildContext context) {
    final editing = _controller;
    final presenter = PdfEditorPresenter.of(context);
    return presenter.measurementScale(
      context,
      PdfMeasurementScaleRequest(
        initial:
            _controller.measurementScaleFor(viewerController.currentPage) ??
                _controller.preferences.measurementScale,
        onCalibrate: () {
          if (!identical(editing, _controller)) return;
          editing.tool = PdfEditTool.calibrate;
          if (!context.mounted) return;
          presenter.notice(
            context,
            PdfEditorNotice(
              pdfL10n(context).tbCalibrateScaleHint,
              replaceCurrent: false,
              placement: PdfNoticePlacement.attached,
            ),
          );
        },
      ),
    );
  }

  Future<PdfInkSignature?> _promptSignature(BuildContext context) =>
      PdfEditorPresenter.of(context).signature(
        context,
        PdfSignatureRequest(
          initialColor: _controller.color,
          initialStrokeWidth: _controller.preferences.strokeWidth,
          // the signature dialog is modal over the page, so the picker it
          // opens has no page to sample: no eyedropper there
          pickColor: (context, initial) => pickEditingColor(
              context, _controller,
              initial: initial, fromPage: false),
        ),
      );

  void _showNotice(BuildContext context, String message,
      {VoidCallback? onUndo}) {
    PdfEditorPresenter.of(context).notice(
      context,
      PdfEditorNotice(message, onUndo: onUndo),
    );
  }

  // ---- recently used tools ------------------------------------------------

  final _recent = _RecentTools();
  PdfToolChoice? _lastObservedTool;

  /// The armed tool or markup kind.
  PdfToolChoice get activeTool => _controller.markupTool != null
      ? (tool: null, markup: _controller.markupTool)
      : (tool: _controller.tool, markup: null);

  /// Every tool and markup kind armed this session, most recent first, the
  /// armed one included. Hand mode is never recorded. Swapping [controller]
  /// starts it afresh.
  ValueListenable<List<PdfToolChoice>> get recentTools => _recent;

  /// Records [tool] as its group's last-used tool, however it was armed
  /// (strip, shortcut, palette, recent-tools chip), for [toolOnOpen].
  void _rememberGroupTool(PdfEditTool? tool) {
    if (tool == null || tool == PdfEditTool.select) return;
    final group = groupForTool(tool);
    if (group == null || group.kind == PdfEditToolGroup.select) return;
    _prefs.setLastToolInGroup(group.id, tool);
  }

  void _resetRecentTools({bool notify = true}) {
    final choice = activeTool;
    _lastObservedTool = choice;
    _recent.set([
      if (choice.tool != null || choice.markup != null) choice,
    ], notify: notify);
  }

  void _trackRecentTool() {
    final choice = activeTool;
    if (choice == _lastObservedTool) return;
    _lastObservedTool = choice;
    _rememberGroupTool(choice.tool);
    // Hand opens no strip. Entering it behind these commands' back - the
    // viewer's Escape backing a tool out to it, when the commands scope
    // covers only the toolbar - closes the strip the tool left open.
    if (_controller.isHandMode) openGroupId = null;
    // Null is Hand/reader mode rather than Select. Temporary null transitions
    // while changing tools must not displace genuine history.
    if (choice.tool == null && choice.markup == null) return;
    _recent.set([
      choice,
      for (final previous in _recent.value)
        if (previous != choice) previous,
    ]);
  }

  // ---- catalog ----------------------------------------------------------

  /// Everything this editor can do, as [PdfCommand]s: its tools and markup
  /// kinds (in [toolGroups] order, filtered by [tools] and [features]), then
  /// stock toolbar actions when the toolbar is offered, and - when [features]
  /// says the stock shell is around - its panels and view
  /// options, the view modes when [viewMode] is set, and Save / Save as when
  /// [onSave] / [onSaveAs] are.
  ///
  /// Tool commands arm through [armTool], so a measure tool asks for its
  /// scale and the signature tool for a signature exactly as the toolbar
  /// does. Every entry reads live state: build the list when it is needed,
  /// not once.
  List<PdfCommand> catalog(BuildContext context) {
    final features = this.features;
    final controller = _controller;
    final prefs = _prefs;
    final markupOn = features == null ||
        (features.markup &&
            (features.toolGroups?.contains(PdfEditToolGroup.markup) ?? true));
    bool groupOn(PdfToolGroup group) {
      final kind = group.kind;
      return features?.toolGroups == null ||
          kind == null ||
          features!.toolGroups!.contains(kind);
    }

    final commands = <PdfCommand>[];
    for (final group in _toolGroups) {
      if (!groupOn(group)) continue;
      for (final entry in group.tools) {
        final tool = entry.tool;
        final markup = entry.markup;
        final command = entry.command;
        if (command != null) {
          commands.add(command);
        } else if (tool != null) {
          if (!(tools?.contains(tool) ?? true)) continue;
          if (!(features?.tools?.contains(tool) ?? true)) continue;
          final key = toolShortcuts[tool];
          commands.add(PdfCommand(
            id: 'tool-${tool.name}',
            icon: entry.icon,
            label: entry.label,
            tooltip: entry.tooltip,
            shortcut: key?.activator,
            shortcutLabel: key?.label,
            category: PdfCommandCategory.tool,
            toolGroup: group,
            selected: _DerivedFlag(controller, () => controller.tool == tool),
            invoke: (context) => armTool(context, tool),
          ));
        } else if (markup != null && markupOn) {
          commands.add(PdfCommand(
            id: 'markup-${markup.name}',
            icon: entry.icon,
            label: entry.label,
            tooltip: entry.tooltip,
            category: PdfCommandCategory.tool,
            toolGroup: group,
            selected:
                _DerivedFlag(controller, () => controller.markupTool == markup),
            invoke: (context) async => applyMarkup(markup),
          ));
        }
      }
    }
    if (features == null) return commands;

    // The dock has discrete action buttons as well as armable tools. Keep
    // those discoverable through the same catalogue, observing both the
    // host's group filter and its allowed tool/feature policy.
    bool toolOn(PdfEditTool tool) =>
        (tools?.contains(tool) ?? true) &&
        (features.tools?.contains(tool) ?? true);
    final editColor = allowsColorProcessing({
      for (final tool in PdfEditTool.values)
        if (toolOn(tool)) tool
    }, showColorProcessing: features.colorProcessing);
    for (final action in features.toolbar
        ? PdfStockToolAction.values
        : const <PdfStockToolAction>[]) {
      final kind = action.group;
      final group = kind == null
          ? null
          : _toolGroups
              .where((g) =>
                  g.kind == kind &&
                  groupOn(g) &&
                  (g.tools.any((entry) =>
                          entry.command != null ||
                          (entry.tool != null && toolOn(entry.tool!)) ||
                          (entry.markup != null && markupOn)) ||
                      (kind == PdfEditToolGroup.edit && editColor)))
              .firstOrNull;
      if (kind != null && group == null) continue;
      final included = switch (action) {
        PdfStockToolAction.undo || PdfStockToolAction.redo => features.undoRedo,
        PdfStockToolAction.drawSignature ||
        PdfStockToolAction.manageSignatures =>
          toolOn(PdfEditTool.signature),
        PdfStockToolAction.manageStamps => toolOn(PdfEditTool.stamp),
        PdfStockToolAction.colorProcessing => editColor,
        PdfStockToolAction.flatten => features.flatten,
        PdfStockToolAction.flattenForm =>
          features.flatten && toolOn(PdfEditTool.form),
        PdfStockToolAction.findToRedact => features.search &&
            features.searchResultsPanel &&
            toolOn(PdfEditTool.redact),
        PdfStockToolAction.applyRedactions => toolOn(PdfEditTool.redact),
        _ => true,
      };
      if (included) commands.add(_stockAction(action, group));
    }

    PdfCommand toggle(
      String id,
      IconData icon,
      String Function(BuildContext) label,
      PdfCommandCategory category,
      bool Function() read,
      void Function(bool) write,
    ) =>
        PdfCommand(
          id: id,
          icon: icon,
          label: label,
          category: category,
          selected: _DerivedFlag(prefs, read),
          invoke: (context) async => write(!read()),
        );

    String panelLabel(BuildContext context, PdfDockablePanel panel) =>
        panel.label(context);
    const panel = PdfCommandCategory.panel;
    if (features.searchResultsPanel) {
      commands.add(toggle(
          'panel-search',
          PdfDockablePanel.search.icon,
          (c) => panelLabel(c, PdfDockablePanel.search),
          panel,
          () => prefs.showSearchResultsPanel,
          (v) => prefs.showSearchResultsPanel = v));
    }
    if (features.thumbnails) {
      commands.add(toggle(
          'panel-pages',
          PdfDockablePanel.thumbnails.icon,
          (c) => panelLabel(c, PdfDockablePanel.thumbnails),
          panel,
          () => prefs.showThumbnailSidebar,
          (v) => prefs.showThumbnailSidebar = v));
    }
    if (features.bookmarks) {
      commands.add(toggle(
          'panel-bookmarks',
          PdfDockablePanel.bookmarks.icon,
          (c) => panelLabel(c, PdfDockablePanel.bookmarks),
          panel,
          () => prefs.showBookmarkSidebar,
          (v) => prefs.showBookmarkSidebar = v));
    }
    if (features.annotationSidebar) {
      commands.add(toggle(
          'panel-annotations',
          PdfDockablePanel.annotations.icon,
          (c) => panelLabel(c, PdfDockablePanel.annotations),
          panel,
          () => prefs.showAnnotationSidebar,
          (v) => prefs.showAnnotationSidebar = v));
    }
    if (features.markupsList) {
      commands.add(toggle(
          'panel-markups',
          PdfDockablePanel.markups.icon,
          (c) => panelLabel(c, PdfDockablePanel.markups),
          panel,
          () => prefs.showMarkupsPanel,
          (v) => prefs.showMarkupsPanel = v));
    }
    if (features.annotationLibrary) {
      commands.add(toggle(
          'panel-annotation-library',
          PdfDockablePanel.annotationLibrary.icon,
          (c) => panelLabel(c, PdfDockablePanel.annotationLibrary),
          panel,
          () => prefs.showAnnotationLibraryPanel,
          (v) => prefs.showAnnotationLibraryPanel = v));
    }
    if (features.propertiesPanel) {
      commands.add(toggle(
          'panel-properties',
          PdfDockablePanel.properties.icon,
          (c) => panelLabel(c, PdfDockablePanel.properties),
          panel,
          () => prefs.showPropertiesPanel,
          (v) => prefs.showPropertiesPanel = v));
    }

    const view = PdfCommandCategory.view;
    if (features.viewOptions) {
      commands.add(toggle(
          'view-annotations',
          _visibilityOutlined,
          (c) => pdfL10n(c).shellShowAnnotations,
          view,
          () => prefs.showAnnotations,
          (v) => prefs.showAnnotations = v));
    }
    final mode = viewMode;
    if (mode != null) {
      // Reflow and the page grid each replace the page viewer, so they go
      // through the view mode rather than their own flags: turning one on
      // clears the other, and turning one off lands on plain pages.
      PdfCommand modeToggle(String id, IconData icon,
              String Function(BuildContext) label, PdfViewMode target) =>
          PdfCommand(
            id: id,
            icon: icon,
            label: label,
            category: view,
            selected: _DerivedFlag(mode, () => mode.viewMode == target),
            invoke: (context) async => mode.viewMode =
                mode.viewMode == target ? PdfViewMode.pages : target,
          );
      if (features.reflowView) {
        commands.add(modeToggle('view-reflow', _articleOutlined,
            (c) => pdfL10n(c).shellReflowText, PdfViewMode.reflow));
      }
      if (features.thumbnails) {
        commands.add(modeToggle('view-page-grid', _gridViewOutlined,
            (c) => pdfL10n(c).shellPageGrid, PdfViewMode.pageGrid));
      }
    }
    if (features.viewOptions) {
      commands.add(toggle(
          'view-form-fields',
          _ballotOutlined,
          (c) => pdfL10n(c).shellHighlightFormFields,
          view,
          () => prefs.highlightFormFields,
          (v) => prefs.highlightFormFields = v));
      commands.add(toggle(
          'view-scrollbar-chapters',
          _toc,
          (c) => pdfL10n(c).shellShowScrollbarChapters,
          view,
          () => prefs.showScrollbarChapters,
          (v) => prefs.showScrollbarChapters = v));
      commands.add(toggle(
          'view-two-page',
          _menuBookOutlined,
          (c) => pdfL10n(c).shellTwoPageView,
          view,
          () => prefs.twoPageView,
          (v) => prefs.twoPageView = v));
      commands.add(toggle(
          'view-two-page-cover',
          _bookOutlined,
          (c) => pdfL10n(c).shellTwoPageCover,
          view,
          () => prefs.twoPageCoverPage,
          (v) => prefs.twoPageCoverPage = v));
    }

    final save = onSave;
    if (save != null) {
      final canSave = saveEnabled;
      commands.add(PdfCommand(
        id: 'save',
        icon: _saveAlt,
        label: (c) => pdfL10n(c).save,
        category: PdfCommandCategory.document,
        enabled: _DerivedFlag(
            controller, () => canSave?.call() ?? controller.isModified),
        invoke: (context) async => save(),
      ));
    }
    final saveAs = onSaveAs;
    if (saveAs != null) {
      commands.add(PdfCommand(
        id: 'save-as',
        icon: _saveAsOutlined,
        label: (c) => pdfL10n(c).commandSaveAs,
        category: PdfCommandCategory.document,
        invoke: (context) async => saveAs(),
      ));
    }
    return commands;
  }

  // Material Icons glyphs as plain const IconData (the same values as
  // Icons.visibility_outlined, Icons.article_outlined, Icons.grid_view_outlined,
  // Icons.ballot_outlined, Icons.toc, Icons.menu_book_outlined,
  // Icons.book_outlined, Icons.save_alt and Icons.save_as_outlined), so this
  // file stays on the widgets layer.
  static const _visibilityOutlined =
      IconData(0xf4a1, fontFamily: 'MaterialIcons');
  static const _articleOutlined = IconData(0xee93, fontFamily: 'MaterialIcons');
  static const _gridViewOutlined =
      IconData(0xf0d7, fontFamily: 'MaterialIcons');
  static const _ballotOutlined = IconData(0xeebb, fontFamily: 'MaterialIcons');
  static const _toc =
      IconData(0xe669, fontFamily: 'MaterialIcons', matchTextDirection: true);
  static const _menuBookOutlined =
      IconData(0xf1c2, fontFamily: 'MaterialIcons');
  static const _bookOutlined = IconData(0xeedf, fontFamily: 'MaterialIcons');
  static const _saveAlt = IconData(0xe551, fontFamily: 'MaterialIcons');
  static const _saveAsOutlined = IconData(0xf065a, fontFamily: 'MaterialIcons');

  @override
  void dispose() {
    _disposed = true;
    _controller.removeListener(_trackRecentTool);
    _recent.dispose();
    super.dispose();
  }
}

/// Provides [commands] to the subtree, for [PdfEditorCommands.of].
///
/// [PdfEditorView] and a standalone [PdfEditingToolbar] place one
/// themselves; a host that builds its own editor layout around a
/// [PdfViewer] can place one above both so the viewer's tool shortcuts and
/// the host's controls share the same commands.
class PdfEditorCommandsScope extends InheritedWidget {
  const PdfEditorCommandsScope({
    super.key,
    required this.commands,
    required super.child,
  });

  final PdfEditorCommands commands;

  @override
  bool updateShouldNotify(PdfEditorCommandsScope oldWidget) =>
      !identical(commands, oldWidget.commands);
}
