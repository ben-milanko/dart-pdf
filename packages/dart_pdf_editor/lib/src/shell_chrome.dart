import 'dart:math' as math;

import 'dart:async';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'design/editor_theme.dart';
import 'design/fold.dart';
import 'design/material_host.dart';
import 'design/material_presenter.dart' show PdfCheckedPopupMenuItem;
import 'design/pdf_icon.dart';
import 'editing/editing_controller.dart';
import 'editing/editing_panel.dart';
import 'editing/panel_edges.dart';
import 'editing/editor_panel.dart';
import 'editing/editing_preferences.dart';
import 'editing/editing_tool_catalog.dart' show PdfToolGroup, pdfToolGroups;
import 'editing/editing_toolbar.dart'
    show showPdfEditingGuidesDialog, showPdfToolbarLayoutDialog;
import 'editing/tool_shortcuts.dart';
import 'l10n/pdf_l10n.dart';
import 'keyboard_availability.dart';
import 'pdf_viewer.dart';
import 'scrollbar.dart';
import 'search_field_style.dart';
import 'design/editor_presenter.dart';

/// Shared header chrome for the drop-in shells (PdfReader and
/// PdfEditorView). Package-private: not exported from the library (the
/// compact width, [pdfShellCompactWidth], is - from design/editor_theme.dart).

/// Whether the shell is narrow enough that side panels should give way to
/// bottom sheets - a phone, or a small window. Below [compactWidth]
/// (the theme's [PdfEditorThemeData.compactWidth]) a docked 280px panel would
/// crowd the page out, so the shells float the panels (and the thumbnail
/// strip) up from the bottom instead.
bool pdfShellUseBottomSheets(BoxConstraints constraints,
        {double compactWidth = pdfShellCompactWidth}) =>
    constraints.maxWidth.isFinite && constraints.maxWidth < compactWidth;

/// Height of the bottom-sheet area, as a fraction of the content area, the
/// first time a sheet opens. The user drags a sheet's handle to resize it
/// between [_pdfShellSheetMinFactor] and [_pdfShellSheetMaxFactor].
const double _pdfShellSheetHeightFactor = 0.5;
const double _pdfShellSheetMinFactor = 0.25;
const double _pdfShellSheetMaxFactor = 0.9;

/// Lays the active panel [sheets] out as bottom sheets, stacked above one
/// another and anchored to the bottom of the content area. The space above
/// the topmost sheet stays clear, so the page underneath keeps scrolling
/// and taking taps. The whole stack is resizable by dragging a sheet's
/// handle (up to 90% of the area), which reports through [onFraction].
/// Returns a [Positioned] - drop it straight into the content [Stack] (only
/// when [sheets] is non-empty).
Widget pdfShellBottomSheets(
  List<Widget> sheets, {
  required double fraction,
  required ValueChanged<double> onFraction,
}) =>
    _PdfShellBottomSheetArea(
        sheets: sheets, fraction: fraction, onFraction: onFraction);

/// Lays the viewer out in the space the bottom sheets leave clear, tucked
/// just under their rounded corners. A [covered] of zero is the whole area.
class _AboveSheets extends SingleChildLayoutDelegate {
  const _AboveSheets(this.covered);

  final double covered;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      covered == 0
          ? BoxConstraints.tight(constraints.biggest)
          : BoxConstraints.tightFor(
              width: constraints.maxWidth,
              height: math.min(constraints.maxHeight,
                  constraints.maxHeight * (1 - covered) + 16));

  @override
  bool shouldRelayout(_AboveSheets old) => old.covered != covered;
}

/// Shared shell topology: panels dock around a stable viewer element on wide
/// layouts - a column of [topPanels], a row of [leadingPanels] · viewer ·
/// [trailingPanels], then a column of [bottomPanels] - while compact layouts
/// pass panel widgets as [bottomSheets].
///
/// When [onPanelDock] is wired, a panel's move handle can be dragged onto one
/// of four edge drop zones to redock it; the shell reports the new dock
/// through the callback and reveals the zones only while a drag is underway.
class PdfShellPanelLayout extends StatefulWidget {
  const PdfShellPanelLayout({
    super.key,
    required this.viewer,
    this.leadingPanels = const [],
    this.trailingPanels = const [],
    this.topPanels = const [],
    this.bottomPanels = const [],
    this.bottomSheets = const [],
    this.bottomSheetsInsetViewer = false,
    this.overlays = const [],
    this.floatingToolbar,
    this.floatingToolbarDock = PdfPanelDock.bottom,
    this.floatingToolbarFillsViewer = false,
    this.dockedToolbar,
    this.toolbarFrame,
    this.onPanelDock,
    this.onToolbarDock,
    this.onHostPanelDock,
  });

  /// The page viewer, reflow view, or other primary document surface.
  final Widget viewer;

  /// Docked panels before the viewer in the horizontal row (left edge).
  final List<Widget> leadingPanels;

  /// Docked panels after the viewer in the horizontal row (right edge).
  final List<Widget> trailingPanels;

  /// Docked panels stacked above the viewer row, spanning the width (top edge).
  final List<Widget> topPanels;

  /// Docked panels stacked below the viewer row, spanning the width
  /// (bottom edge).
  final List<Widget> bottomPanels;

  /// Compact panels presented through [pdfShellBottomSheets].
  final List<Widget> bottomSheets;

  /// Whether the viewer gives up the space the [bottomSheets] cover, so that
  /// what a sheet jumps to is framed in the part still on show rather than
  /// half behind it.
  final bool bottomSheetsInsetViewer;

  /// Full-area overlays above the viewer row, such as the page grid.
  final List<Widget> overlays;

  /// A toolbar that floats over the content area.
  final Widget? floatingToolbar;

  /// The edge the floating toolbar is attached to, within the viewer region.
  /// The toolbar therefore stays inward of any docked panels.
  final PdfPanelDock floatingToolbarDock;

  /// Whether [floatingToolbar] is given the whole viewer rectangle (less the
  /// vertical scrollbar's gutter) instead of a strip along
  /// [floatingToolbarDock]. The stock toolbar uses this to lay its bars out
  /// on several edges at once ([PdfEditingToolbar.overlay]); the gaps between
  /// its bars pass pointer events through to the page.
  final bool floatingToolbarFillsViewer;

  /// A toolbar that consumes layout space below the content area.
  final Widget? dockedToolbar;

  /// Wraps the content area (the docked panels and the viewer) in a toolbar
  /// that docks its bars as solid bands around it - the stock toolbar's
  /// docked layout ([PdfEditingToolbar.body]). The content keeps its state
  /// (the viewer its scroll position) as the frame comes and goes.
  final Widget Function(Widget content)? toolbarFrame;

  /// Redocks the given panel to the dropped-on edge. Null disables the
  /// drag-to-redock affordance (panels then show no move handle).
  final void Function(PdfDockablePanel panel, PdfPanelDock dock)? onPanelDock;

  /// Redocks the floating editing toolbar to the dropped-on edge. Null keeps
  /// the toolbar fixed and hides its edge drop zones.
  final ValueChanged<PdfPanelDock>? onToolbarDock;

  /// Redocks a host panel (`PdfEditorView.extraPanels`) to the dropped-on
  /// edge. Null leaves host panels without a move handle.
  final void Function(PdfEditorPanel panel, PdfPanelDock dock)? onHostPanelDock;

  bool get _panelsRedock => onPanelDock != null || onHostPanelDock != null;

  @override
  State<PdfShellPanelLayout> createState() => _PdfShellPanelLayoutState();
}

class _PdfShellPanelLayoutState extends State<PdfShellPanelLayout> {
  // The content moves in and out of the toolbar frame (docked bars come and
  // go with the page grid, the bottom sheets, a compact width, the floating
  // mode); the key carries the viewer's state - its scroll position above
  // all - across the move.
  final _contentKey = GlobalKey(debugLabel: 'pdf-shell-content');
  bool _draggingPanel = false;
  bool _draggingToolbar = false;
  double _sheetFraction = _pdfShellSheetHeightFactor;

  @override
  void didUpdateWidget(PdfShellPanelLayout oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.bottomSheets.isEmpty) {
      _sheetFraction = _pdfShellSheetHeightFactor;
    }
  }

  void _setPanelDragging(bool value) {
    if (_draggingPanel == value) return;
    setState(() => _draggingPanel = value);
  }

  void _setToolbarDragging(bool value) {
    if (_draggingToolbar == value) return;
    setState(() => _draggingToolbar = value);
  }

  Widget _floatingToolbarOverlay() {
    final toolbar = widget.floatingToolbar!;
    if (widget.floatingToolbarFillsViewer) {
      return Positioned(
        left: 0,
        right: PdfScrollbar.hitExtent,
        top: 0,
        bottom: 0,
        child: toolbar,
      );
    }
    return switch (widget.floatingToolbarDock) {
      PdfPanelDock.top => Positioned(left: 0, right: 0, top: 0, child: toolbar),
      PdfPanelDock.bottom =>
        Positioned(left: 0, right: 0, bottom: 0, child: toolbar),
      PdfPanelDock.left => Positioned.fill(
          child: Align(
            alignment: Alignment.centerLeft,
            child: toolbar,
          ),
        ),
      // The viewer's vertical scrollbar owns this right-edge hit gutter.
      // Keep the toolbar visually docked beside it without intercepting
      // scrollbar hover, taps, or drags.
      PdfPanelDock.right => Positioned(
          left: 0,
          right: PdfScrollbar.hitExtent,
          top: 0,
          bottom: 0,
          child: Align(alignment: Alignment.centerRight, child: toolbar),
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final viewer = Stack(
      fit: StackFit.expand,
      children: [
        widget.viewer,
        if (widget.floatingToolbar != null) _floatingToolbarOverlay(),
        // The toolbar itself docks to the viewer, inward of any panels. Its
        // drag targets use that exact same rectangle so the preview and the
        // eventual dock location cannot disagree.
        if (widget.onToolbarDock != null && _draggingToolbar)
          Positioned.fill(
            child: _PanelDropZones(onToolbarDock: widget.onToolbarDock),
          ),
      ],
    );
    // A sibling below a panel does not consume its MediaQuery padding.
    // Resolve this inside the toolbar frame, which may itself own an edge.
    final rtl = Directionality.of(context) == TextDirection.rtl;
    Iterable<Widget> panels(List<Widget> children, PdfPanelDock edge) sync* {
      for (final (index, panel) in children.indexed) {
        final first = index == 0;
        final last = index == children.length - 1;
        final leading = edge == PdfPanelDock.left && first;
        final trailing = edge == PdfPanelDock.right && last;
        yield PdfPanelEdges.exclude(
          // Keep the panel's identity in the row when a sibling closes.
          // A GlobalKey must stay on the panel itself.
          key: panel.key == null ? null : ValueKey(panel.key),
          bottom: widget.dockedToolbar != null ||
              switch (edge) {
                PdfPanelDock.top => true,
                PdfPanelDock.bottom => !last,
                _ => widget.bottomPanels.isNotEmpty,
              },
          left: edge.isHorizontal && !(rtl ? trailing : leading),
          right: edge.isHorizontal && !(rtl ? leading : trailing),
          child: panel,
        );
      }
    }

    final row = Row(children: [
      ...panels(widget.leadingPanels, PdfPanelDock.left),
      Expanded(
        key: const ValueKey('pdf-shell-viewer'),
        // On a foldable held half open the page sits in one pane rather
        // than bending over the crease; the floating toolbar goes with it.
        child: PdfFoldAvoid(child: viewer),
      ),
      ...panels(widget.trailingPanels, PdfPanelDock.right),
    ]);
    final Widget docked = KeyedSubtree(
      key: _contentKey,
      child: Column(children: [
        ...panels(widget.topPanels, PdfPanelDock.top),
        Expanded(child: row),
        ...panels(widget.bottomPanels, PdfPanelDock.bottom),
      ]),
    );
    final stacked = widget.toolbarFrame?.call(docked) ?? docked;
    final content = Stack(children: [
      Positioned.fill(
        child: CustomSingleChildLayout(
          delegate: _AboveSheets(
              widget.bottomSheets.isNotEmpty && widget.bottomSheetsInsetViewer
                  ? _sheetFraction
                  : 0),
          child: stacked,
        ),
      ),
      ...widget.overlays,
      if (widget.bottomSheets.isNotEmpty)
        pdfShellBottomSheets(
          widget.bottomSheets,
          fraction: _sheetFraction,
          onFraction: (value) => setState(() => _sheetFraction = value),
        ),
      // Panel targets stay shell-relative: panels really do dock outside the
      // viewer and may be dropped over another panel. Toolbar targets are
      // instead mounted in the viewer Stack above.
      if (widget._panelsRedock && _draggingPanel)
        Positioned.fill(
          child: _PanelDropZones(
            onPanelDock: widget.onPanelDock,
            onHostPanelDock: widget.onHostPanelDock,
          ),
        ),
    ]);

    Widget result = Column(children: [
      Expanded(child: content),
      if (widget.dockedToolbar != null) widget.dockedToolbar!,
    ]);
    // Both scopes are always in the tree, switched on and off through
    // [enabled] rather than by being wrapped conditionally. A wrapper that
    // comes and goes changes the depth of everything below it, so Flutter
    // cannot match the old elements to the new ones: the viewer's State is
    // rebuilt from scratch and its ScrollController re-attaches at offset 0.
    // Hiding the toolbar (opening the full-area page grid does exactly that,
    // which drops `onToolbarDock`) would then rewind the reader to page 1 the
    // moment the grid closed - the double-clicked page included.
    //
    // the panels below read this to drive the drag: their move handles
    // toggle the drop zones on and off.
    result = PdfPanelDragScope(
      enabled: widget._panelsRedock,
      onDragStarted: () => _setPanelDragging(true),
      onDragEnded: () => _setPanelDragging(false),
      child: result,
    );
    return PdfToolbarDragScope(
      enabled: widget.onToolbarDock != null,
      onDragStarted: () => _setToolbarDragging(true),
      onDragEnded: () => _setToolbarDragging(false),
      child: result,
    );
  }
}

/// The four edge drop targets shown while a panel is being dragged. Dropping
/// the panel onto one redocks it to that edge.
class _PanelDropZones extends StatelessWidget {
  const _PanelDropZones(
      {this.onPanelDock, this.onToolbarDock, this.onHostPanelDock});

  final void Function(PdfDockablePanel panel, PdfPanelDock dock)? onPanelDock;
  final ValueChanged<PdfPanelDock>? onToolbarDock;
  final void Function(PdfEditorPanel panel, PdfPanelDock dock)? onHostPanelDock;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      // Thin edge bands hug the very edge: docking a panel to an edge is
      // dropping in its band, while dropping on a panel's body (inward of
      // the band) tabs the two together. Kept narrow so an already-docked
      // panel stays a reachable tab target.
      final bandW = (constraints.maxWidth * 0.1).clamp(56.0, 96.0).toDouble();
      final bandH = (constraints.maxHeight * 0.1).clamp(48.0, 84.0).toDouble();
      return Stack(children: [
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: bandW,
          child: _DropTarget(
            dock: PdfPanelDock.left,
            onPanelDock: onPanelDock,
            onToolbarDock: onToolbarDock,
            onHostPanelDock: onHostPanelDock,
          ),
        ),
        Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          width: bandW,
          child: _DropTarget(
            dock: PdfPanelDock.right,
            onPanelDock: onPanelDock,
            onToolbarDock: onToolbarDock,
            onHostPanelDock: onHostPanelDock,
          ),
        ),
        // top/bottom bands inset horizontally so they never overlap the
        // left/right bands at the corners
        Positioned(
          left: bandW,
          right: bandW,
          top: 0,
          height: bandH,
          child: _DropTarget(
            dock: PdfPanelDock.top,
            onPanelDock: onPanelDock,
            onToolbarDock: onToolbarDock,
            onHostPanelDock: onHostPanelDock,
          ),
        ),
        Positioned(
          left: bandW,
          right: bandW,
          bottom: 0,
          height: bandH,
          child: _DropTarget(
            dock: PdfPanelDock.bottom,
            onPanelDock: onPanelDock,
            onToolbarDock: onToolbarDock,
            onHostPanelDock: onHostPanelDock,
          ),
        ),
      ]);
    });
  }
}

class _DropTarget extends StatelessWidget {
  const _DropTarget({
    required this.dock,
    this.onPanelDock,
    this.onToolbarDock,
    this.onHostPanelDock,
  });

  final PdfPanelDock dock;
  final void Function(PdfDockablePanel panel, PdfPanelDock dock)? onPanelDock;
  final ValueChanged<PdfPanelDock>? onToolbarDock;
  final void Function(PdfEditorPanel panel, PdfPanelDock dock)? onHostPanelDock;

  IconData get _icon => switch (dock) {
        PdfPanelDock.left => Icons.west,
        PdfPanelDock.right => Icons.east,
        PdfPanelDock.top => Icons.north,
        PdfPanelDock.bottom => Icons.south,
      };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DragTarget<Object>(
      onWillAcceptWithDetails: (details) => switch (details.data) {
        PdfDockablePanel() => onPanelDock != null,
        PdfEditorPanel() => onHostPanelDock != null,
        final PdfToolbarDragData bar =>
          bar.onDock != null || onToolbarDock != null,
        _ => false,
      },
      onAcceptWithDetails: (details) {
        switch (details.data) {
          case final PdfDockablePanel panel:
            onPanelDock?.call(panel, dock);
          case final PdfEditorPanel panel:
            onHostPanelDock?.call(panel, dock);
          case final PdfToolbarDragData bar:
            (bar.onDock ?? onToolbarDock)?.call(dock);
        }
      },
      builder: (context, candidate, rejected) {
        final active = candidate.isNotEmpty;
        return AnimatedContainer(
          key: ValueKey('pdf-shell-dropzone-${dock.name}'),
          duration: const Duration(milliseconds: 120),
          margin: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: (active ? scheme.primary : scheme.primaryContainer)
                .withValues(alpha: active ? 0.35 : 0.18),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: active
                  ? scheme.primary
                  : scheme.primary.withValues(
                      alpha: 0.4,
                    ),
              width: active ? 2 : 1,
            ),
          ),
          child: Center(
            child: PdfIcon(_icon,
                color: active ? scheme.primary : scheme.onPrimaryContainer,
                size: active ? 32 : 26),
          ),
        );
      },
    );
  }
}

/// Drag payload for a floating editing toolbar bar's move handle.
///
/// The main toolbar's payload carries no [onDock]: the shell's
/// `onToolbarDock` redocks it. A tool bar or the style bar carries its own
/// [onDock], so the same edge drop zones place it without the shell knowing
/// which bar it is.
class PdfToolbarDragData {
  const PdfToolbarDragData({this.onDock, this.id});

  /// Docks the dragged bar to the dropped-on edge. Null defers to the shell.
  final ValueChanged<PdfPanelDock>? onDock;

  /// Which bar is being dragged - a group toolbar's `PdfEditToolGroup` - so a
  /// drop on another toolbar can reorder it. Null for bars that don't
  /// reorder (the main toolbar, the style bar).
  final Object? id;
}

/// Ambient wiring used by [PdfToolbarMoveHandle] to reveal the shell's edge
/// drop zones while the floating toolbar is being moved.
class PdfToolbarDragScope extends InheritedWidget {
  const PdfToolbarDragScope({
    super.key,
    required this.onDragStarted,
    required this.onDragEnded,
    this.enabled = true,
    required super.child,
  });

  final VoidCallback onDragStarted;
  final VoidCallback onDragEnded;

  /// Whether the shell accepts a toolbar redock right now. A disabled scope
  /// reads as absent ([maybeOf] returns null, so no move handle is drawn) yet
  /// still sits in the tree - see [PdfShellPanelLayout.build] for why it may
  /// not come and go.
  final bool enabled;

  static PdfToolbarDragScope? maybeOf(BuildContext context) {
    final scope =
        context.dependOnInheritedWidgetOfExactType<PdfToolbarDragScope>();
    return scope != null && scope.enabled ? scope : null;
  }

  @override
  bool updateShouldNotify(PdfToolbarDragScope oldWidget) =>
      oldWidget.enabled != enabled;
}

/// Compact grab handle on a bar of the stock floating editing toolbar.
///
/// Dragging it onto one of the shell's edge drop zones docks the bar there
/// (see [PdfToolbarDragData]); tapping it runs [onTap] - the toolbar opens a
/// placement menu, the keyboard- and touch-friendly way to the same choice.
/// Without a [PdfToolbarDragScope] in scope the handle cannot be dragged, so
/// it renders only when [onTap] gives it something to do.
class PdfToolbarMoveHandle extends StatelessWidget {
  const PdfToolbarMoveHandle({
    super.key,
    this.handleKey = const ValueKey('pdf-toolbar-move'),
    this.data = const PdfToolbarDragData(),
    this.onTap,
    this.tooltip,
    this.feedbackIcon = Icons.build_outlined,
    this.axis = Axis.horizontal,
    this.dimension = 40,
  });

  /// Key on the draggable grip (tests and drivers find the handle by it).
  final Key handleKey;

  /// The payload the shell's drop zones receive.
  final PdfToolbarDragData data;

  /// Runs on a tap - typically opens the bar's placement menu.
  final VoidCallback? onTap;

  /// Hover text. Defaults to the generic "drag to move" hint.
  final String? tooltip;

  /// The glyph on the floating chip while dragging.
  final IconData feedbackIcon;

  /// The axis of the bar the handle sits on. A vertical rail gets a
  /// horizontal grip glyph so the dots run across the rail.
  final Axis axis;

  /// The grip's extent along the bar's cross axis.
  final double dimension;

  @override
  Widget build(BuildContext context) {
    final scope = PdfToolbarDragScope.maybeOf(context);
    if (scope == null && onTap == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    // a bar's grip is slimmer along the bar than across it
    final along = dimension == 40 ? 40.0 : 24.0;
    Widget handle = MouseRegion(
      cursor:
          scope == null ? SystemMouseCursors.click : SystemMouseCursors.move,
      child: Tooltip(
        message: tooltip ?? pdfL10n(context).panelDragToMovePanel,
        child: SizedBox(
          width: axis == Axis.horizontal ? along : dimension,
          height: axis == Axis.horizontal ? dimension : along,
          child: PdfIcon(
            axis == Axis.horizontal ? Icons.drag_indicator : Icons.drag_handle,
            size: 18,
            color: scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
    if (onTap != null) {
      // a tap that never moves loses nothing to the drag recogniser, which
      // only accepts once the pointer travels past the slop
      handle = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: handle,
      );
    }
    if (scope == null) {
      return KeyedSubtree(key: handleKey, child: handle);
    }
    return Draggable<Object>(
      key: handleKey,
      data: data,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      onDragStarted: scope.onDragStarted,
      onDragEnd: (_) => scope.onDragEnded(),
      onDraggableCanceled: (_, __) => scope.onDragEnded(),
      feedback: Material(
        color: Colors.transparent,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: scheme.primaryContainer,
            borderRadius: BorderRadius.circular(8),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.2),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child:
              PdfIcon(feedbackIcon, size: 18, color: scheme.onPrimaryContainer),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.3, child: handle),
      child: handle,
    );
  }
}

/// One panel in a [PdfPanelTabGroup].
class PdfPanelTabEntry {
  const PdfPanelTabEntry({
    required this.panel,
    required this.body,
    this.onClose,
  });

  /// The panel's identity (its label + icon name the tab).
  final PdfDockablePanel panel;

  /// The panel's content, built chromeless (it fills the tab body).
  final Widget body;

  /// Hides this panel - the shell turns its visibility preference off.
  final VoidCallback? onClose;
}

/// Several panels docked on the same edge and grouped into one tabbed panel:
/// a tab strip selects which body shows, and the rest stay mounted (their
/// state survives tab switches). Each tab is draggable - onto an edge zone to
/// split it back out, or onto another panel to move it - and closable. Shares
/// the docked-panel frame (fixed extent + resize grip) with standalone panels.
class PdfPanelTabGroup extends StatefulWidget {
  const PdfPanelTabGroup({
    super.key,
    required this.dock,
    required this.entries,
    required this.width,
    required this.minWidth,
    required this.maxWidth,
    required this.gripKey,
    this.persistedWidth,
    this.onPersistWidth,
  });

  final PdfPanelDock dock;
  final List<PdfPanelTabEntry> entries;
  final double width;
  final double minWidth;
  final double maxWidth;
  final double? persistedWidth;
  final ValueChanged<double>? onPersistWidth;
  final Key gripKey;

  @override
  State<PdfPanelTabGroup> createState() => _PdfPanelTabGroupState();
}

class _PdfPanelTabGroupState extends State<PdfPanelTabGroup> {
  int _selected = 0;

  @override
  Widget build(BuildContext context) {
    final entries = widget.entries;
    final selected = _selected.clamp(0, entries.length - 1);
    return PdfSidebarPanelFrame(
      width: widget.width,
      minWidth: widget.minWidth,
      maxWidth: widget.maxWidth,
      persistedWidth: widget.persistedWidth,
      onPersistWidth: widget.onPersistWidth,
      dock: widget.dock,
      // no single move handle: each tab is dragged individually
      resizable: true,
      bottomSheet: false,
      gripKey: widget.gripKey,
      builder: (context, geometry) => Material(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        child: Column(children: [
          _tabStrip(context, geometry, entries, selected),
          const Divider(height: 1),
          Expanded(
            // The tab body is built in chromeless/bottom-sheet mode, so it
            // does not know about this outer frame's resize grip. Keep the
            // whole body (especially its edge-mounted scrollbar) out of the
            // grip's hit strip; otherwise the divider paints through the
            // scrollbar thumb in a left-docked tab group.
            child: Padding(
              padding: EdgeInsets.only(
                left: geometry.contentStartInset,
                right: geometry.contentEndInset,
              ),
              child: IndexedStack(
                index: selected,
                sizing: StackFit.expand,
                children: [for (final e in entries) e.body],
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _tabStrip(
    BuildContext context,
    PdfSidebarPanelGeometry geometry,
    List<PdfPanelTabEntry> entries,
    int selected,
  ) {
    return Padding(
      // keep the strip clear of the inner resize grip
      padding: EdgeInsets.only(
        left: geometry.contentStartInset,
        right: geometry.contentEndInset,
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (var i = 0; i < entries.length; i++)
              _PanelTab(
                entry: entries[i],
                selected: i == selected,
                onSelect: () => setState(() => _selected = i),
              ),
          ],
        ),
      ),
    );
  }
}

/// A single tab chip: selects its panel on tap, drags to redock/split, and
/// carries a close button.
class _PanelTab extends StatelessWidget {
  const _PanelTab({
    required this.entry,
    required this.selected,
    required this.onSelect,
  });

  final PdfPanelTabEntry entry;
  final bool selected;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final panel = entry.panel;
    final chip = InkWell(
      key: ValueKey('pdf-panel-tab-${panel.name}'),
      onTap: onSelect,
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
        decoration: BoxDecoration(
          color: selected ? scheme.surfaceContainerHighest : null,
          border: Border(
            bottom: BorderSide(
              color: selected ? scheme.primary : Colors.transparent,
              width: 2,
            ),
          ),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          PdfIcon(panel.icon,
              size: 16,
              color: selected ? scheme.primary : scheme.onSurfaceVariant),
          const SizedBox(width: 6),
          Text(panel.label(context),
              style: TextStyle(
                color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                fontSize: 13,
              )),
          if (entry.onClose != null) ...[
            const SizedBox(width: 4),
            InkWell(
              key: ValueKey('pdf-panel-tab-close-${panel.name}'),
              onTap: entry.onClose,
              customBorder: const CircleBorder(),
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: PdfIcon(Icons.close,
                    size: 14, color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        ]),
      ),
    );
    final scope = PdfPanelDragScope.maybeOf(context);
    if (scope == null) return chip;
    return Draggable<PdfDockablePanel>(
      data: panel,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      onDragStarted: scope.onDragStarted,
      onDragEnd: (_) => scope.onDragEnded(),
      onDraggableCanceled: (_, __) => scope.onDragEnded(),
      feedback: PdfPanelDragFeedback(panel: panel),
      child: MouseRegion(cursor: SystemMouseCursors.move, child: chip),
    );
  }
}

/// Wraps a docked panel (standalone or a tab group) so that dragging another
/// panel onto it joins that panel into this one's tab group. Passive - and
/// pointer-transparent - until a droppable panel that is not already a
/// [members] of this group hovers it.
class PdfPanelTabDropRegion extends StatelessWidget {
  const PdfPanelTabDropRegion({
    super.key,
    required this.members,
    required this.onJoin,
    required this.child,
  });

  /// The panels already in this target group - a drag of one of them is
  /// rejected (dropping onto its own group is a no-op).
  final Set<PdfDockablePanel> members;

  /// Joins the dragged panel into this group.
  final ValueChanged<PdfDockablePanel> onJoin;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DragTarget<PdfDockablePanel>(
      onWillAcceptWithDetails: (details) => !members.contains(details.data),
      onAcceptWithDetails: (details) => onJoin(details.data),
      builder: (context, candidate, rejected) {
        final active = candidate.isNotEmpty;
        return Stack(children: [
          child,
          if (active)
            Positioned.fill(
              child: IgnorePointer(
                child: Container(
                  margin: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: scheme.primary, width: 2),
                  ),
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: scheme.primaryContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        PdfIcon(Icons.tab,
                            size: 18, color: scheme.onPrimaryContainer),
                        const SizedBox(width: 6),
                        Text(pdfL10n(context).shellTabHere,
                            style: TextStyle(color: scheme.onPrimaryContainer)),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
        ]);
      },
    );
  }
}

/// Owns the resizable height of the bottom-sheet stack and exposes the
/// resize callback to the sheets' drag handles via [_BottomSheetResizeScope].
class _PdfShellBottomSheetArea extends StatefulWidget {
  const _PdfShellBottomSheetArea({
    required this.sheets,
    required this.fraction,
    required this.onFraction,
  });

  final List<Widget> sheets;
  final double fraction;
  final ValueChanged<double> onFraction;

  @override
  State<_PdfShellBottomSheetArea> createState() =>
      _PdfShellBottomSheetAreaState();
}

class _PdfShellBottomSheetAreaState extends State<_PdfShellBottomSheetArea> {
  double _maxHeight = 0;

  void _resizeBy(double dy) {
    if (_maxHeight <= 0) return;
    // dragging the handle up (negative dy) grows the sheet
    final next = (widget.fraction - dy / _maxHeight)
        .clamp(_pdfShellSheetMinFactor, _pdfShellSheetMaxFactor);
    if (next != widget.fraction) widget.onFraction(next);
  }

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: LayoutBuilder(
        builder: (context, constraints) {
          _maxHeight = constraints.maxHeight;
          return Align(
            alignment: Alignment.bottomCenter,
            child: _BottomSheetResizeScope(
              resizeBy: _resizeBy,
              child: SizedBox(
                height: constraints.maxHeight * widget.fraction,
                // a bounded height, so Flexible can share it: one sheet
                // fills it, several split it evenly
                child: Column(
                  mainAxisSize: MainAxisSize.max,
                  children: [
                    for (final (index, sheet) in widget.sheets.indexed)
                      Flexible(
                          child: PdfPanelEdges.exclude(
                        bottom: index < widget.sheets.length - 1,
                        child: sheet,
                      )),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Hands a bottom sheet's drag handle the area's resize callback. Absent
/// when [PdfPanelBottomSheet] is used outside [pdfShellBottomSheets], in
/// which case the handle only dismisses.
class _BottomSheetResizeScope extends InheritedWidget {
  const _BottomSheetResizeScope({
    required this.resizeBy,
    required super.child,
  });

  /// Grows (negative dy) or shrinks (positive dy) the sheet stack.
  final void Function(double dy) resizeBy;

  static _BottomSheetResizeScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_BottomSheetResizeScope>();

  @override
  bool updateShouldNotify(_BottomSheetResizeScope oldWidget) => false;
}

/// The chrome around a side panel presented as a bottom sheet on a small
/// screen: rounded top, a drag handle that resizes the sheet (and flicks
/// down to dismiss), and a titled header with a close button. The panel
/// [child] fills the rest.
class PdfPanelBottomSheet extends StatelessWidget {
  const PdfPanelBottomSheet({
    super.key,
    required this.title,
    required this.onClose,
    required this.child,
    this.closeKey,
  });

  /// The panel's name, shown in the header.
  final String title;

  /// Dismisses the sheet - the shells turn the panel's visibility
  /// preference off.
  final VoidCallback onClose;

  /// The panel itself, built in its bottom-sheet layout (full width, no
  /// side resize grip).
  final Widget child;

  /// A key for the close button, for tests.
  final Key? closeKey;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final resize = _BottomSheetResizeScope.maybeOf(context);
    return Material(
      color: scheme.surfaceContainerLow,
      elevation: 8,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // the handle resizes the sheet (drag up to grow, down to shrink)
          // and dismisses on a fast downward flick - the Material
          // bottom-sheet idiom. With no resize scope (standalone use) it
          // only dismisses, on a gentler flick.
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onVerticalDragUpdate: resize == null
                ? null
                : (details) => resize.resizeBy(details.delta.dy),
            onVerticalDragEnd: (details) {
              final velocity = details.primaryVelocity ?? 0;
              if (velocity > (resize == null ? 200 : 700)) onClose();
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 10, bottom: 2),
                  child: Container(
                    width: 32,
                    height: 4,
                    decoration: BoxDecoration(
                      color: scheme.onSurfaceVariant.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 4, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(title,
                            style: Theme.of(context).textTheme.titleSmall),
                      ),
                      IconButton(
                        key: closeKey,
                        icon: const PdfIcon(Icons.close),
                        tooltip: pdfL10n(context).close,
                        visualDensity: VisualDensity.compact,
                        onPressed: onClose,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(child: child),
        ],
      ),
    );
  }
}

/// Persists a viewer's scroll position and zoom per document, so the
/// shells reopen a document where the user left it.
///
/// It tracks the latest viewport as the user scrolls/zooms (cheaply, in
/// memory) and writes it to [PdfEditingPreferences] on a debounce; [flush]
/// forces a write (on dispose), and [rekey] switches documents - saving
/// the outgoing one and restoring the incoming one. Used package-private
/// by both shells.
class PdfViewportMemory {
  PdfViewportMemory({
    required this.viewer,
    required this.preferences,
    required String documentKey,
  }) : _documentKey = documentKey {
    viewer.viewportChanges.addListener(_onViewportChanged);
    // the debounced write can lose the last position when the app goes
    // away before it fires - on the web a closed/hidden tab never disposes
    // this - so flush on every "going away" lifecycle transition too
    _lifecycle = AppLifecycleListener(
      onHide: flush,
      onPause: flush,
      onDetach: flush,
    );
    _restore(documentKey);
  }

  final PdfViewerController viewer;
  final PdfEditingPreferences preferences;
  String _documentKey;

  PdfViewport? _last;
  Timer? _saveTimer;
  late final AppLifecycleListener _lifecycle;

  /// Time to wait after the last scroll/zoom before writing to disk.
  static const _debounce = Duration(milliseconds: 400);

  void _onViewportChanged() {
    // capture now (the viewer is live), debounce only the disk write - so
    // [flush] has a fresh position even after the viewer detaches
    final viewport = viewer.captureViewport();
    if (viewport != null) _last = viewport;
    _saveTimer ??= Timer(_debounce, _writePending);
  }

  void _writePending() {
    _saveTimer = null;
    if (_last != null) preferences.setViewport(_documentKey, _last);
  }

  Future<void> _restore(String key) async {
    await preferences.ready;
    if (key != _documentKey) return; // document swapped while loading
    final viewport = preferences.viewportFor(key);
    if (viewport != null) viewer.restoreViewport(viewport);
  }

  /// Switches to a different document: writes the outgoing one's position,
  /// then restores the incoming one's.
  void rekey(String documentKey) {
    if (documentKey == _documentKey) return;
    flush();
    _documentKey = documentKey;
    _last = null;
    _restore(documentKey);
  }

  /// Writes the latest known position immediately - call before disposing.
  void flush() {
    _saveTimer?.cancel();
    _saveTimer = null;
    if (_last != null) preferences.setViewport(_documentKey, _last);
  }

  void dispose() {
    flush();
    _lifecycle.dispose();
    viewer.viewportChanges.removeListener(_onViewportChanged);
  }
}

bool pdfShellShowThumbnailSidebar(
  PdfEditingPreferences preferences,
  BoxConstraints constraints, {
  double compactWidth = pdfShellCompactWidth,
}) {
  final compact =
      pdfShellUseBottomSheets(constraints, compactWidth: compactWidth);
  return preferences.showThumbnailSidebar &&
      (!compact || preferences.hasShowThumbnailSidebarPreference);
}

enum PdfShellControlGroup { view, panels, actions }

/// A right-side shell control that collapses into the mobile Controls sheet.
class PdfShellControlItem {
  const PdfShellControlItem({
    required this.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.group = PdfShellControlGroup.view,
    this.selected = false,
    this.enabled = true,
  });

  final Key key;
  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final PdfShellControlGroup group;
  final bool selected;
  final bool enabled;
}

/// The shells' slim header bar: a leading group (search, page number)
/// and a trailing group (panel toggles), pushed apart when there is room.
/// On compact screens the trailing group becomes a single Controls button
/// that opens a large-button bottom sheet.
/// Scroll behavior for the shell header's horizontal overflow scroller.
///
/// The header only needs to scroll (via the wheel or a trackpad scroll
/// gesture - both pointer *signals*) when its controls overflow a narrow
/// window. It must never scroll on a pointer *drag*: Flutter's default
/// [dragDevices] include the trackpad, and on macOS a trackpad click carries
/// enough motion that the drag-to-scroll recognizer claims the gesture and
/// swallows the tap on the button underneath - leaving the whole bar
/// hover-only (search, save, panel toggles all dead) while every other bar
/// works. Dropping every drag device keeps the controls tappable; wheel and
/// trackpad *scrolling* are unaffected.
class _HeaderScrollBehavior extends MaterialScrollBehavior {
  const _HeaderScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const <PointerDeviceKind>{};
}

/// Opens the compact header's Controls sheet: [sheetChildren] (the zoom
/// control) and the view [controls], then the panels, then the actions.
Future<void> pdfShowShellControls(
  BuildContext context, {
  required List<PdfShellControlItem> controls,
  List<Widget> sheetChildren = const [],
}) {
  final compactControls = controls;
  final viewControls = compactControls
      .where((control) => control.group == PdfShellControlGroup.view)
      .toList();
  final panels = compactControls
      .where((control) => control.group == PdfShellControlGroup.panels)
      .toList();
  final actions = compactControls
      .where((control) => control.group == PdfShellControlGroup.actions)
      .toList();
  final children = sheetChildren;
  return PdfEditorPresenter.of(context).sheet<void>(
    context,
    PdfSheetRequest<void>(
      scrollControlled: true,
      maxHeightFactor: 0.9,
      builder: (context) => _ShellControlsSheetScope(
        close: () => Navigator.of(context).maybePop(),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(pdfL10n(context).shellControls,
                          style: Theme.of(context).textTheme.titleMedium),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (children.isNotEmpty || viewControls.isNotEmpty) ...[
                  _ShellSheetSectionLabel(pdfL10n(context).shellSectionView),
                  const SizedBox(height: 10),
                  for (final child in children) child,
                  if (viewControls.isNotEmpty)
                    _ShellControlGrid(controls: viewControls),
                  const SizedBox(height: 14),
                ],
                if (panels.isNotEmpty) ...[
                  _ShellSheetSectionLabel(pdfL10n(context).shellPanels),
                  const SizedBox(height: 10),
                  _ShellControlGrid(controls: panels),
                ],
                if (actions.isNotEmpty) ...[
                  if (children.isNotEmpty ||
                      viewControls.isNotEmpty ||
                      panels.isNotEmpty)
                    const Divider(height: 28),
                  _ShellControlGrid(controls: actions),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// The compact header's "more" button, opening [pdfShowShellControls].
class PdfShellControlsButton extends StatelessWidget {
  const PdfShellControlsButton({
    super.key,
    required this.controls,
    this.sheetChildren = const [],
  });

  final List<PdfShellControlItem> controls;
  final List<Widget> sheetChildren;

  @override
  Widget build(BuildContext context) => IconButton(
        key: const ValueKey('pdf-shell-controls'),
        visualDensity: VisualDensity.compact,
        icon: const PdfIcon(Icons.more_horiz),
        tooltip: pdfL10n(context).shellControls,
        onPressed: () => unawaited(pdfShowShellControls(context,
            controls: controls, sheetChildren: sheetChildren)),
      );
}

class PdfShellBar extends StatelessWidget {
  const PdfShellBar({
    super.key,
    required this.leading,
    required this.trailing,
    this.compactLeading,
    this.compactControls = const [],
    this.compactSheetChildren = const [],
    this.adaptive = true,
    this.color,
  });

  /// The bar's fill; null for the stock `surfaceContainerLow`.
  final Color? color;

  /// Whether the bar collapses below the compact width (to
  /// [compactLeading] plus the Controls button). A host-composed bar
  /// ([PdfHeaderParts.bar]) is not adaptive: it shows what it was given.
  final bool adaptive;

  final List<Widget> leading;
  final List<Widget> trailing;

  /// Leading controls to keep directly in the header on compact layouts.
  ///
  /// When omitted, [leading] is reused. Pass a smaller set and move bulky
  /// controls to [compactSheetChildren] to keep phone headers usable.
  final List<Widget>? compactLeading;

  final List<PdfShellControlItem> compactControls;
  final List<Widget> compactSheetChildren;

  Future<void> _showControls(BuildContext context) =>
      pdfShowShellControls(context,
          controls: compactControls, sheetChildren: compactSheetChildren);

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color ?? Theme.of(context).colorScheme.surfaceContainerLow,
      shape: Border(
          bottom:
              BorderSide(color: Theme.of(context).colorScheme.outlineVariant)),
      // Keep the icon buttons a single, consistent colour: an IconButton
      // resolves its own foreground, but a PopupMenuButton's icon (the
      // view-options button) falls back to the ambient IconTheme, which
      // otherwise reads black87 rather than onSurfaceVariant.
      child: IconTheme.merge(
        data: IconThemeData(
            color: Theme.of(context).colorScheme.onSurfaceVariant),
        child: SizedBox(
          height: 48,
          // a Spacer can't live in an unbounded-width Row, so the gap
          // comes from spaceBetween over a min-width-constrained Row
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (adaptive &&
                  pdfShellUseBottomSheets(constraints,
                      compactWidth: pdfCompactWidthOf(context))) {
                final compactHeader = compactLeading ?? leading;
                return Row(
                  children: [
                    Expanded(
                      child: ScrollConfiguration(
                        behavior: const _HeaderScrollBehavior(),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(children: [
                            const SizedBox(width: 8),
                            ...compactHeader,
                            const SizedBox(width: 4),
                          ]),
                        ),
                      ),
                    ),
                    if (compactControls.isNotEmpty ||
                        compactSheetChildren.isNotEmpty)
                      IconButton(
                        key: const ValueKey('pdf-shell-controls'),
                        visualDensity: VisualDensity.compact,
                        icon: const PdfIcon(Icons.more_horiz),
                        tooltip: pdfL10n(context).shellControls,
                        onPressed: () => unawaited(_showControls(context)),
                      ),
                    const SizedBox(width: 8),
                  ],
                );
              }
              return ScrollConfiguration(
                behavior: const _HeaderScrollBehavior(),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minWidth: constraints.maxWidth),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [const SizedBox(width: 8), ...leading],
                        ),
                        Row(
                          children: [...trailing, const SizedBox(width: 8)],
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class PdfShellZoomControl extends StatefulWidget {
  const PdfShellZoomControl({super.key, required this.controller});

  final PdfViewerController controller;

  @override
  State<PdfShellZoomControl> createState() => _PdfShellZoomControlState();
}

class _PdfShellZoomControlState extends State<PdfShellZoomControl> {
  static const List<double> _presets = [
    0.5,
    0.75,
    1,
    1.25,
    1.5,
    2,
    3,
    4,
    30,
    50,
    100,
  ];

  @override
  void initState() {
    super.initState();
    widget.controller.viewportChanges.addListener(_changed);
  }

  @override
  void didUpdateWidget(PdfShellZoomControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller == widget.controller) return;
    oldWidget.controller.viewportChanges.removeListener(_changed);
    widget.controller.viewportChanges.addListener(_changed);
  }

  @override
  void dispose() {
    widget.controller.viewportChanges.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final zoom = widget.controller.zoom;
    final percent = (zoom * 100).round();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        PopupMenuButton<double>(
          key: const ValueKey('pdf-shell-zoom-menu'),
          tooltip: pdfL10n(context).shellZoom,
          initialValue: _nearestPreset(zoom),
          onSelected: widget.controller.setZoom,
          itemBuilder: (context) => [
            for (final value in _presets)
              PopupMenuItem<double>(
                key: ValueKey('pdf-shell-zoom-${(value * 100).round()}'),
                value: value,
                child: Text('${(value * 100).round()}%'),
              ),
          ],
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '$percent%',
                  key: const ValueKey('pdf-shell-zoom-label'),
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const PdfIcon(Icons.arrow_drop_down),
              ],
            ),
          ),
        ),
        IconButton(
          key: const ValueKey('pdf-shell-zoom-reset'),
          visualDensity: VisualDensity.compact,
          icon: const PdfIcon(Icons.fit_screen),
          tooltip: pdfL10n(context).shellResetZoom,
          onPressed:
              (zoom - 1).abs() < 0.005 ? null : widget.controller.resetZoom,
        ),
      ],
    );
  }

  double? _nearestPreset(double zoom) {
    for (final value in _presets) {
      if ((value - zoom).abs() < 0.005) return value;
    }
    return null;
  }
}

class _ShellSheetSectionLabel extends StatelessWidget {
  const _ShellSheetSectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
        text.toUpperCase(),
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.5,
          color: Theme.of(context)
              .colorScheme
              .onSurfaceVariant
              .withValues(alpha: 0.72),
        ).merge(PdfEditorThemeData.of(context).sectionLabel),
      );
}

class _ShellControlGrid extends StatelessWidget {
  const _ShellControlGrid({required this.controls});

  final List<PdfShellControlItem> controls;

  @override
  Widget build(BuildContext context) {
    // Fixed-aspect grid tiles cannot grow with accessibility text. List rows
    // let labels wrap and grow naturally inside the sheet's existing scroll.
    final useList = MediaQuery.textScalerOf(context).scale(11) > 11 * 1.3;
    final tiles = [
      for (final control in controls)
        _ShellControlTile(
          key: control.key,
          icon: control.icon,
          label: control.label,
          active: control.selected,
          enabled: control.enabled,
          useList: useList,
          onTap: () {
            Navigator.of(context).pop();
            control.onPressed();
          },
        ),
    ];
    if (useList) return Column(children: tiles);
    return GridView.count(
      crossAxisCount: 4,
      shrinkWrap: true,
      padding: EdgeInsets.zero,
      physics: const NeverScrollableScrollPhysics(),
      childAspectRatio: 1.15,
      mainAxisSpacing: 6,
      crossAxisSpacing: 6,
      children: tiles,
    );
  }
}

class _ShellControlTile extends StatelessWidget {
  const _ShellControlTile({
    super.key,
    required this.icon,
    required this.label,
    required this.active,
    required this.enabled,
    required this.useList,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final bool enabled;
  final bool useList;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = !enabled
        ? scheme.onSurfaceVariant.withValues(alpha: 0.55)
        : active
            ? scheme.primary
            : scheme.onSurfaceVariant;
    return Semantics(
      button: true,
      selected: active,
      enabled: enabled,
      label: label,
      child: Material(
        color: active
            ? scheme.primary.withValues(alpha: 0.14)
            : Colors.transparent,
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
            child: useList
                ? ListTile(
                    enabled: enabled,
                    selected: active,
                    leading: PdfIcon(icon, size: 22, color: fg),
                    title:
                        Text(label, style: TextStyle(fontSize: 11, color: fg)),
                  )
                : Padding(
                    padding:
                        const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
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
      ),
    );
  }
}

class _ShellControlsSheetScope extends InheritedWidget {
  const _ShellControlsSheetScope({required this.close, required super.child});

  final VoidCallback close;

  static _ShellControlsSheetScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ShellControlsSheetScope>();

  @override
  bool updateShouldNotify(_ShellControlsSheetScope oldWidget) => false;
}

void _maybeCloseShellControls(BuildContext context) {
  final scope = _ShellControlsSheetScope.maybeOf(context);
  if (scope == null) return;
  WidgetsBinding.instance.addPostFrameCallback((_) => scope.close());
}

enum _ViewOption {
  annotations,
  scrollbarChapters,
  twoPageView,
  twoPageCover,
  formHighlight,
  pageColor,
  bakePageColor,
  editingGuides,
  floatingToolbars,
  customizeToolbars,
  toolbarLayout,
  author,
  shortcuts
}

Future<void> _selectViewOption(
  BuildContext context,
  _ViewOption option, {
  required PdfEditingPreferences preferences,
  required bool pageColor,
  required VoidCallback? onAuthorPressed,
  Map<PdfEditTool, PdfToolShortcut>? toolShortcuts,
  ValueChanged<Map<PdfEditTool, PdfToolShortcut>>? onToolShortcutsChanged,
  Set<PdfEditTool>? tools,
  Set<PdfEditToolGroup>? toolbarGroups,
  List<PdfToolGroup> toolGroups = pdfToolGroups,
}) async {
  switch (option) {
    case _ViewOption.annotations:
      preferences.showAnnotations = !preferences.showAnnotations;
    case _ViewOption.scrollbarChapters:
      preferences.showScrollbarChapters = !preferences.showScrollbarChapters;
    case _ViewOption.twoPageView:
      preferences.twoPageView = !preferences.twoPageView;
    case _ViewOption.twoPageCover:
      preferences.twoPageCoverPage = !preferences.twoPageCoverPage;
    case _ViewOption.formHighlight:
      preferences.highlightFormFields = !preferences.highlightFormFields;
    case _ViewOption.pageColor:
      if (!pageColor) return;
      final color = await pdfPresentColor(
        context,
        PdfColorRequest(
          initial: preferences.pageColor,
          format: preferences.colorPickerFormat,
          onFormatChanged: (format) => preferences.colorPickerFormat = format,
          recentColors: preferences.recentColors,
        ),
      );
      if (color != null) {
        preferences.noteRecentColor(color);
        preferences.pageColor = color;
      }
    case _ViewOption.bakePageColor:
      if (!pageColor) return;
      preferences.bakePageColor = !preferences.bakePageColor;
    case _ViewOption.editingGuides:
      await showPdfEditingGuidesDialog(
        context,
        preferences: preferences,
      );
    case _ViewOption.floatingToolbars:
      preferences.toolbarFloating = !preferences.toolbarFloating;
    case _ViewOption.customizeToolbars:
      preferences.toolbarCustomizing = !preferences.toolbarCustomizing;
    case _ViewOption.toolbarLayout:
      await showPdfToolbarLayoutDialog(
        context,
        preferences: preferences,
        groups: toolbarGroups,
        toolGroups: toolGroups,
      );
    case _ViewOption.author:
      onAuthorPressed?.call();
    case _ViewOption.shortcuts:
      final changed = onToolShortcutsChanged;
      if (toolShortcuts == null || changed == null) return;
      final next = await showPdfShellShortcutsSheet(
        context,
        shortcuts: toolShortcuts,
        tools: tools,
      );
      if (next != null) changed(next);
  }
}

Future<Map<PdfEditTool, PdfToolShortcut>?> showPdfShellShortcutsSheet(
  BuildContext context, {
  required Map<PdfEditTool, PdfToolShortcut> shortcuts,
  Set<PdfEditTool>? tools,
}) {
  final visibleTools = [
    for (final entry in pdfEditToolShortcuts.entries)
      if (tools == null || tools.contains(entry.key)) entry.key,
  ];
  var draft = Map<PdfEditTool, PdfToolShortcut>.of(shortcuts);
  var searchQuery = '';

  Future<PdfToolShortcut?> captureKey(BuildContext context) {
    return pdfPresentDialog<PdfToolShortcut>(
      context,
      builder: (context) {
        return AlertDialog(
          title: Text(pdfL10n(context).shellPressAKey),
          content: Focus(
            autofocus: true,
            onKeyEvent: (_, event) {
              if (event is! KeyDownEvent) return KeyEventResult.handled;
              final key = event.logicalKey;
              if (key == LogicalKeyboardKey.escape) {
                Navigator.of(context).pop();
                return KeyEventResult.handled;
              }
              if (key == LogicalKeyboardKey.delete ||
                  key == LogicalKeyboardKey.backspace) {
                Navigator.of(context)
                    .pop(const PdfToolShortcut(LogicalKeyboardKey(0)));
                return KeyEventResult.handled;
              }
              // Hold Shift to record a Shift-extended shortcut; bare Shift
              // (and other modifier keys) carry a multi-character keyLabel,
              // so the letter/digit filter below skips them.
              if (key.keyLabel.isNotEmpty && key.keyLabel.length == 1) {
                Navigator.of(context).pop(PdfToolShortcut(key,
                    shift: HardwareKeyboard.instance.isShiftPressed));
              }
              return KeyEventResult.handled;
            },
            child: Text(pdfL10n(context).shellPressLetterKeyHint),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(pdfL10n(context).cancel),
            ),
          ],
        );
      },
    );
  }

  return PdfEditorPresenter.of(context)
      .sheet<Map<PdfEditTool, PdfToolShortcut>>(
    context,
    PdfSheetRequest<Map<PdfEditTool, PdfToolShortcut>>(
      scrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.85,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 4, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                            pdfL10n(context).shellKeyboardShortcutsTitle,
                            style: Theme.of(context).textTheme.titleMedium),
                      ),
                      TextButton(
                        key: const ValueKey('pdf-shell-shortcuts-reset'),
                        onPressed: () => setSheetState(() => draft =
                            Map<PdfEditTool, PdfToolShortcut>.of(
                                pdfEditToolShortcuts)),
                        child: Text(pdfL10n(context).reset),
                      ),
                      IconButton(
                        icon: const PdfIcon(Icons.close),
                        tooltip: pdfL10n(context).close,
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: TextField(
                    key: const ValueKey('pdf-shell-shortcuts-search'),
                    decoration: InputDecoration(
                      isDense: true,
                      prefixIcon: const PdfIcon(Icons.search),
                      hintText: pdfL10n(context).shellShortcutsSearchHint,
                      border: const OutlineInputBorder(
                          borderRadius: pdfSearchFieldBorderRadius),
                    ),
                    onChanged: (value) =>
                        setSheetState(() => searchQuery = value),
                    contextMenuBuilder: pdfTextContextMenu,
                  ),
                ),
                Flexible(
                  child: Builder(builder: (context) {
                    final l10n = pdfL10n(context);
                    final query = searchQuery.trim().toLowerCase();
                    bool matches(PdfEditTool tool) {
                      if (query.isEmpty) return true;
                      final label =
                          pdfEditToolShortcutLabel(tool, shortcuts: draft) ??
                              '';
                      return _toolName(tool).toLowerCase().contains(query) ||
                          label.toLowerCase().contains(query);
                    }

                    final byGroup = <PdfEditToolGroup, List<PdfEditTool>>{};
                    for (final tool in visibleTools.where(matches)) {
                      byGroup
                          .putIfAbsent(pdfEditToolGroupOf(tool), () => [])
                          .add(tool);
                    }

                    if (byGroup.isEmpty) {
                      return Padding(
                        padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
                        child: Text(
                          l10n.shellShortcutsNoMatches(searchQuery.trim()),
                          key: const ValueKey('pdf-shell-shortcuts-no-matches'),
                          textAlign: TextAlign.center,
                          style: Theme.of(context)
                              .textTheme
                              .bodyMedium
                              ?.copyWith(color: Theme.of(context).hintColor),
                        ),
                      );
                    }

                    Widget tile(PdfEditTool tool) => ListTile(
                          key: ValueKey('pdf-shell-shortcut-${tool.name}'),
                          leading: const PdfIcon(Icons.keyboard_outlined),
                          title: Text(_toolName(tool)),
                          trailing: Text(pdfEditToolShortcutLabel(tool,
                                  shortcuts: draft) ??
                              l10n.shellUnbound),
                          onTap: () async {
                            final shortcut = await captureKey(context);
                            if (shortcut == null) return;
                            setSheetState(() {
                              // steal the combo from whatever tool held it
                              draft
                                  .removeWhere((_, value) => value == shortcut);
                              if (shortcut.trigger.keyId == 0) {
                                draft.remove(tool);
                              } else {
                                draft[tool] = shortcut;
                              }
                            });
                          },
                        );

                    return ListView(
                      shrinkWrap: true,
                      children: [
                        for (final group in PdfEditToolGroup.values)
                          if (byGroup[group] case final groupTools?) ...[
                            Padding(
                              key: ValueKey(
                                  'pdf-shell-shortcut-group-${group.name}'),
                              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                              child: Text(
                                _shortcutGroupLabel(context, group),
                                style: Theme.of(context)
                                    .textTheme
                                    .labelMedium
                                    ?.copyWith(
                                      color:
                                          Theme.of(context).colorScheme.primary,
                                      fontWeight: FontWeight.w600,
                                    ),
                              ),
                            ),
                            for (final tool in groupTools) tile(tool),
                          ],
                      ],
                    );
                  }),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.of(context).maybePop(),
                        child: Text(pdfL10n(context).cancel),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        key: const ValueKey('pdf-shell-shortcuts-done'),
                        onPressed: () => Navigator.of(context).pop(draft),
                        child: Text(pdfL10n(context).done),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

String _toolName(PdfEditTool tool) {
  final words = tool.name.replaceAllMapped(
      RegExp(r'([A-Z])'), (match) => ' ${match.group(1)!.toLowerCase()}');
  return words[0].toUpperCase() + words.substring(1);
}

/// The localized section header for [group] in the keyboard-shortcuts editor.
String _shortcutGroupLabel(BuildContext context, PdfEditToolGroup group) {
  final l10n = pdfL10n(context);
  switch (group) {
    case PdfEditToolGroup.select:
      return l10n.shellShortcutGroupSelect;
    case PdfEditToolGroup.markup:
      return l10n.shellShortcutGroupMarkup;
    case PdfEditToolGroup.draw:
      return l10n.shellShortcutGroupDraw;
    case PdfEditToolGroup.shapes:
      return l10n.shellShortcutGroupShapes;
    case PdfEditToolGroup.insert:
      return l10n.shellShortcutGroupInsert;
    case PdfEditToolGroup.measure:
      return l10n.shellShortcutGroupMeasure;
    case PdfEditToolGroup.edit:
      return l10n.shellShortcutGroupEdit;
  }
}

/// The compact twin of [PdfShellViewOptionsButton]'s popup.
///
/// It deliberately holds LESS than the popup does: the view modes live in the
/// Controls sheet one level up (see [pdfShellViewModeControls]), because on a
/// compact layout Controls is the parent surface and this sheet is a child of
/// it - putting a mode here would bury it two taps deep.
Future<void> showPdfShellViewOptionsSheet(
  BuildContext context, {
  required PdfEditingPreferences preferences,
  bool pageColor = true,
  bool editingGuides = false,
  bool author = false,
  String? authorName,
  VoidCallback? onAuthorPressed,
  Map<PdfEditTool, PdfToolShortcut>? toolShortcuts,
  ValueChanged<Map<PdfEditTool, PdfToolShortcut>>? onToolShortcutsChanged,
  Set<PdfEditTool>? tools,
}) {
  String hex(Color color) {
    final value = color.toARGB32() & 0x00ffffff;
    return '#${value.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  return PdfEditorPresenter.of(context).sheet<void>(
    context,
    PdfSheetRequest<void>(
      scrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(pdfL10n(context).shellSettings,
                          style: Theme.of(context).textTheme.titleMedium),
                    ),
                    IconButton(
                      icon: const PdfIcon(Icons.close),
                      tooltip: pdfL10n(context).close,
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                  ],
                ),
                SwitchListTile(
                  key: const ValueKey('pdf-shell-show-annotations'),
                  secondary: const PdfIcon(Icons.comment_outlined),
                  title: Text(pdfL10n(context).shellShowAnnotations),
                  value: preferences.showAnnotations,
                  onChanged: (_) async {
                    await _selectViewOption(
                      context,
                      _ViewOption.annotations,
                      preferences: preferences,
                      pageColor: pageColor,
                      onAuthorPressed: onAuthorPressed,
                      toolShortcuts: toolShortcuts,
                      onToolShortcutsChanged: onToolShortcutsChanged,
                      tools: tools,
                    );
                    setSheetState(() {});
                  },
                ),
                SwitchListTile(
                  key: const ValueKey('pdf-shell-show-scrollbar-chapters'),
                  secondary: const PdfIcon(Icons.bookmarks_outlined),
                  title: Text(pdfL10n(context).shellShowScrollbarChapters),
                  value: preferences.showScrollbarChapters,
                  onChanged: (_) async {
                    await _selectViewOption(
                      context,
                      _ViewOption.scrollbarChapters,
                      preferences: preferences,
                      pageColor: pageColor,
                      onAuthorPressed: onAuthorPressed,
                    );
                    setSheetState(() {});
                  },
                ),
                SwitchListTile(
                  key: const ValueKey('pdf-shell-two-page-view'),
                  secondary: const PdfIcon(Icons.menu_book_outlined),
                  title: Text(pdfL10n(context).shellTwoPageView),
                  value: preferences.twoPageView,
                  onChanged: (_) async {
                    await _selectViewOption(
                      context,
                      _ViewOption.twoPageView,
                      preferences: preferences,
                      pageColor: pageColor,
                      onAuthorPressed: onAuthorPressed,
                    );
                    setSheetState(() {});
                  },
                ),
                if (preferences.twoPageView)
                  SwitchListTile(
                    key: const ValueKey('pdf-shell-two-page-cover'),
                    secondary: const PdfIcon(Icons.book_outlined),
                    title: Text(pdfL10n(context).shellTwoPageCover),
                    value: preferences.twoPageCoverPage,
                    onChanged: (_) async {
                      await _selectViewOption(
                        context,
                        _ViewOption.twoPageCover,
                        preferences: preferences,
                        pageColor: pageColor,
                        onAuthorPressed: onAuthorPressed,
                      );
                      setSheetState(() {});
                    },
                  ),
                SwitchListTile(
                  key: const ValueKey('pdf-shell-highlight-forms'),
                  secondary: const PdfIcon(Icons.dynamic_form_outlined),
                  title: Text(pdfL10n(context).shellHighlightFormFields),
                  value: preferences.highlightFormFields,
                  onChanged: (_) async {
                    await _selectViewOption(
                      context,
                      _ViewOption.formHighlight,
                      preferences: preferences,
                      pageColor: pageColor,
                      onAuthorPressed: onAuthorPressed,
                      toolShortcuts: toolShortcuts,
                      onToolShortcutsChanged: onToolShortcutsChanged,
                      tools: tools,
                    );
                    setSheetState(() {});
                  },
                ),
                if (pageColor)
                  ListTile(
                    key: const ValueKey('pdf-shell-page-color'),
                    leading: Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        color: preferences.pageColor,
                        border: Border.all(
                            color: Theme.of(context).colorScheme.outline),
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                    title: Text(pdfL10n(context).shellPageColor),
                    trailing: Text(hex(preferences.pageColor)),
                    onTap: () async {
                      await _selectViewOption(
                        context,
                        _ViewOption.pageColor,
                        preferences: preferences,
                        pageColor: pageColor,
                        onAuthorPressed: onAuthorPressed,
                      );
                      setSheetState(() {});
                    },
                  ),
                if (pageColor)
                  SwitchListTile(
                    key: const ValueKey('pdf-shell-bake-page-color'),
                    secondary: const PdfIcon(Icons.format_color_fill),
                    title: Text(pdfL10n(context).shellBakePageColor),
                    value: preferences.bakePageColor,
                    onChanged: (_) async {
                      await _selectViewOption(
                        context,
                        _ViewOption.bakePageColor,
                        preferences: preferences,
                        pageColor: pageColor,
                        onAuthorPressed: onAuthorPressed,
                      );
                      setSheetState(() {});
                    },
                  ),
                if (editingGuides)
                  ListTile(
                    key: const ValueKey('pdf-shell-editing-guides'),
                    leading: const PdfIcon(Icons.grid_4x4),
                    title: Text(pdfL10n(context).shellCursorGuidesAndGrid),
                    trailing: const PdfIcon(Icons.chevron_right),
                    onTap: () async {
                      await _selectViewOption(
                        context,
                        _ViewOption.editingGuides,
                        preferences: preferences,
                        pageColor: pageColor,
                        onAuthorPressed: onAuthorPressed,
                      );
                      setSheetState(() {});
                    },
                  ),
                if (author)
                  ListTile(
                    key: const ValueKey('pdf-shell-author'),
                    leading: const PdfIcon(Icons.person_outline),
                    title: Text(pdfL10n(context).shellDefaultAuthor),
                    subtitle: Text(
                      authorName == null || authorName.trim().isEmpty
                          ? pdfL10n(context).shellNotSet
                          : authorName,
                    ),
                    onTap: onAuthorPressed,
                  ),
                if (PdfKeyboardAvailability.of(context) &&
                    toolShortcuts != null &&
                    onToolShortcutsChanged != null)
                  ListTile(
                    key: const ValueKey('pdf-shell-shortcuts'),
                    leading: const PdfIcon(Icons.keyboard_outlined),
                    title: Text(pdfL10n(context).shellKeyboardShortcutsMenu),
                    onTap: () => _selectViewOption(
                      context,
                      _ViewOption.shortcuts,
                      preferences: preferences,
                      pageColor: pageColor,
                      onAuthorPressed: onAuthorPressed,
                      toolShortcuts: toolShortcuts,
                      onToolShortcutsChanged: onToolShortcutsChanged,
                      tools: tools,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// How wide the view-options popup grows when it carries the view-mode
/// segmented control: 6 of Flutter's 56pt menu steps.
///
/// Not a ceiling the content stops short of - a [SegmentedButton] fills the
/// width it is offered, so this IS the menu's width whenever the modes are
/// shown. 336 fits the English labels ("Reflow text" is the widest at ~79pt
/// of 14pt Roboto, plus segment padding, times three); a verbose locale
/// ellipsizes into the same frame rather than pushing the menu wider than a
/// menu should be.
const double _viewModeMenuMaxWidth = 6 * 56;

/// The [PdfViewMode] to show as selected when the host does not offer every
/// mode. A shell can turn reflow or the page grid off ([PdfEditorFeatures]),
/// and a segmented control asserts if its selected value has no segment.
PdfViewMode _effectiveViewMode(PdfViewMode mode,
    {required bool reflow, required bool pageGrid}) {
  if (mode == PdfViewMode.reflow && !reflow) return PdfViewMode.pages;
  if (mode == PdfViewMode.pageGrid && !pageGrid) return PdfViewMode.pages;
  return mode;
}

/// The view-mode tiles for the compact Controls sheet's "View" section.
///
/// Compact keeps the modes here rather than in the Settings sheet: Controls is
/// the parent surface on a phone, so a mode reached through Settings would sit
/// two taps deep. Reflow already had a tile of its own on that reasoning; this
/// puts all three on the same footing, as one exclusive choice.
///
/// Returns nothing when the host offers no mode but plain pages - a one-member
/// radio set is just chrome.
List<PdfShellControlItem> pdfShellViewModeControls(
  BuildContext context, {
  required PdfViewModeHolder viewMode,
  bool reflow = false,
  bool pageGrid = false,
}) {
  if (!reflow && !pageGrid) return const [];
  final l10n = pdfL10n(context);
  final mode =
      _effectiveViewMode(viewMode.viewMode, reflow: reflow, pageGrid: pageGrid);
  return [
    PdfShellControlItem(
      key: const ValueKey('pdf-shell-view-mode-pages'),
      icon: Icons.description_outlined,
      label: l10n.shellViewPages,
      selected: mode == PdfViewMode.pages,
      onPressed: () => viewMode.viewMode = PdfViewMode.pages,
    ),
    if (reflow)
      PdfShellControlItem(
        key: const ValueKey('pdf-shell-reflow-toggle'),
        icon: Icons.article_outlined,
        label: l10n.shellReflow,
        selected: mode == PdfViewMode.reflow,
        onPressed: () => viewMode.viewMode = PdfViewMode.reflow,
      ),
    if (pageGrid)
      PdfShellControlItem(
        key: const ValueKey('pdf-shell-page-grid-toggle'),
        icon: Icons.grid_view_outlined,
        label: l10n.shellPageGrid,
        selected: mode == PdfViewMode.pageGrid,
        onPressed: () => viewMode.viewMode = PdfViewMode.pageGrid,
      ),
  ];
}

/// The view-mode segmented control that opens the view-options popup.
///
/// A [PopupMenuEntry] rather than a [PopupMenuItem] because the modes are one
/// exclusive choice, not independent commands - the same reason
/// [_KeyboardShortcutMenuItem] is one. Drawn as checkmarks in a run of display
/// toggles they read as three unrelated switches, and clearing one meant
/// unticking it, since "pages" was only ever the absence of the other two.
///
/// Picking a mode closes the menu, matching the checked items it replaces (and
/// there is nothing to see behind an open menu that covers the view anyway).
class _ViewModeMenuItem extends PopupMenuEntry<_ViewOption> {
  const _ViewModeMenuItem({
    required this.viewMode,
    required this.reflow,
    required this.pageGrid,
  });

  final PdfViewModeHolder viewMode;
  final bool reflow;
  final bool pageGrid;

  @override
  double get height => kMinInteractiveDimension;

  // it stands for no single _ViewOption - it handles its own taps and never
  // travels through the menu's onSelected
  @override
  bool represents(_ViewOption? value) => false;

  @override
  State<_ViewModeMenuItem> createState() => _ViewModeMenuItemState();
}

class _ViewModeMenuItemState extends State<_ViewModeMenuItem> {
  // Every segment is as wide as the widest one, so a verbose locale can ask
  // for more than any menu should be - Ukrainian's "Переформатувати текст"
  // alone runs to 21 characters. The label ellipsizes and keeps its full text
  // in a tooltip rather than overflowing or forcing a menu wider than
  // [_viewModeMenuMaxWidth].
  ButtonSegment<PdfViewMode> _segment(PdfViewMode value, String label) =>
      ButtonSegment(
        value: value,
        tooltip: label,
        label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      );

  @override
  Widget build(BuildContext context) {
    final l10n = pdfL10n(context);
    final mode = _effectiveViewMode(widget.viewMode.viewMode,
        reflow: widget.reflow, pageGrid: widget.pageGrid);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: SegmentedButton<PdfViewMode>(
        key: const ValueKey('pdf-shell-view-mode'),
        // The filled segment already says which mode is on, and a checkmark
        // here would be the same glyph the display toggles below use for a
        // different question - plus it costs a whole 56pt menu step.
        showSelectedIcon: false,
        style: const ButtonStyle(visualDensity: VisualDensity.compact),
        segments: [
          _segment(PdfViewMode.pages, l10n.shellViewPages),
          if (widget.reflow) _segment(PdfViewMode.reflow, l10n.shellReflowText),
          if (widget.pageGrid)
            _segment(PdfViewMode.pageGrid, l10n.shellPageGrid),
        ],
        selected: {mode},
        onSelectionChanged: (selection) {
          widget.viewMode.viewMode = selection.first;
          Navigator.of(context).maybePop();
        },
      ),
    );
  }
}

/// The "view options" popup both shells offer: the view mode, then
/// display-only settings (annotation visibility, form-field highlight, paper
/// color, and optional editing guides) that live in [PdfEditingPreferences]
/// and never touch the document.
class PdfShellViewOptionsButton extends StatelessWidget {
  const PdfShellViewOptionsButton({
    super.key,
    required this.preferences,
    this.viewMode,
    this.reflow = false,
    this.pageGrid = false,
    this.pageColor = true,
    this.editingGuides = false,
    this.toolbarLayout = false,
    this.toolbarGroups,
    this.toolGroups = pdfToolGroups,
    this.author = false,
    this.authorName,
    this.onAuthorPressed,
    this.toolShortcuts,
    this.onToolShortcutsChanged,
    this.tools,
  });

  final PdfEditingPreferences preferences;

  /// Where the view mode is read and written. Null falls back to
  /// [preferences] - the process-wide value, which is right for a host with
  /// one window and wrong for one with several (see [PdfViewModeController]).
  final PdfViewModeHolder? viewMode;

  final bool reflow;

  /// Whether the menu offers "Page grid" - the full-area page thumbnail
  /// view (`PdfThumbnailView`) that replaces the page viewer.
  final bool pageGrid;

  /// Whether the "Page color…" item is offered. With it false the paper
  /// color can't be changed here - for hosts that set [pageColor] from
  /// the document programmatically and lock it.
  final bool pageColor;

  /// Whether the menu offers the cursor-guide and snap-grid settings.
  final bool editingGuides;

  /// Whether the menu offers the toolbar layout settings
  /// ([showPdfToolbarLayoutDialog]) - where the main toolbar, each tool bar
  /// and the style controls dock.
  final bool toolbarLayout;

  /// The tool groups the toolbar layout settings list, null meaning all.
  final Set<PdfEditToolGroup>? toolbarGroups;

  /// The tool group table, for the toolbar layout settings' names and icons.
  final List<PdfToolGroup> toolGroups;

  /// Whether the display menu includes the default annotation author.
  /// The shell owns the prompt because the author affects new annotations,
  /// not the rendered PDF page itself.
  final bool author;

  /// The current default annotation author, shown in the display menu.
  final String? authorName;

  /// Opens the host prompt for editing the default annotation author.
  final VoidCallback? onAuthorPressed;

  final Map<PdfEditTool, PdfToolShortcut>? toolShortcuts;
  final ValueChanged<Map<PdfEditTool, PdfToolShortcut>>? onToolShortcutsChanged;
  final Set<PdfEditTool>? tools;

  String _hex(Color color) {
    final value = color.toARGB32() & 0x00ffffff;
    return '#${value.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<_ViewOption>(
      key: const ValueKey('pdf-shell-view-options'),
      tooltip: pdfL10n(context).shellSettings,
      // A popup stops at 5 menu steps (280pt) by default, which is fine for a
      // column of rows but squeezes three labelled segments. Raise the cap
      // only when the modes are actually offered - IntrinsicWidth still sizes
      // the menu to its content, in 56pt steps.
      constraints: reflow || pageGrid
          ? const BoxConstraints(minWidth: 112, maxWidth: _viewModeMenuMaxWidth)
          : null,
      icon: const PdfIcon(Icons.display_settings_outlined),
      // match the bar's IconButtons; a PopupMenuButton icon otherwise
      // defaults to black87 instead of onSurfaceVariant
      iconColor: Theme.of(context).colorScheme.onSurfaceVariant,
      style: const ButtonStyle(visualDensity: VisualDensity.compact),
      onSelected: (option) async {
        await _selectViewOption(
          context,
          option,
          preferences: preferences,
          pageColor: pageColor,
          onAuthorPressed: onAuthorPressed,
          toolShortcuts: toolShortcuts,
          onToolShortcutsChanged: onToolShortcutsChanged,
          tools: tools,
          toolbarGroups: toolbarGroups,
          toolGroups: toolGroups,
        );
      },
      itemBuilder: (context) => [
        if (reflow || pageGrid) ...[
          _ViewModeMenuItem(
            viewMode: viewMode ?? preferences,
            reflow: reflow,
            pageGrid: pageGrid,
          ),
          const PopupMenuDivider(),
        ],
        PdfCheckedPopupMenuItem(
          key: const ValueKey('pdf-shell-show-annotations'),
          value: _ViewOption.annotations,
          checked: preferences.showAnnotations,
          child: Text(pdfL10n(context).shellShowAnnotations),
        ),
        PdfCheckedPopupMenuItem(
          key: const ValueKey('pdf-shell-show-scrollbar-chapters'),
          value: _ViewOption.scrollbarChapters,
          checked: preferences.showScrollbarChapters,
          child: Text(pdfL10n(context).shellShowScrollbarChapters),
        ),
        PdfCheckedPopupMenuItem(
          key: const ValueKey('pdf-shell-two-page-view'),
          value: _ViewOption.twoPageView,
          checked: preferences.twoPageView,
          child: Text(pdfL10n(context).shellTwoPageView),
        ),
        // only meaningful while the spreads are on
        if (preferences.twoPageView)
          PdfCheckedPopupMenuItem(
            key: const ValueKey('pdf-shell-two-page-cover'),
            value: _ViewOption.twoPageCover,
            checked: preferences.twoPageCoverPage,
            child: Text(pdfL10n(context).shellTwoPageCover),
          ),
        PdfCheckedPopupMenuItem(
          key: const ValueKey('pdf-shell-highlight-forms'),
          value: _ViewOption.formHighlight,
          checked: preferences.highlightFormFields,
          child: Text(pdfL10n(context).shellHighlightFormFields),
        ),
        if (pageColor)
          PopupMenuItem(
            key: const ValueKey('pdf-shell-page-color'),
            value: _ViewOption.pageColor,
            child: ListTile(
              leading: Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: preferences.pageColor,
                  border:
                      Border.all(color: Theme.of(context).colorScheme.outline),
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              title: Text(pdfL10n(context).shellPageColor),
              trailing: Text(_hex(preferences.pageColor)),
              contentPadding: EdgeInsets.zero,
            ),
          ),
        if (pageColor)
          PdfCheckedPopupMenuItem(
            key: const ValueKey('pdf-shell-bake-page-color'),
            value: _ViewOption.bakePageColor,
            checked: preferences.bakePageColor,
            child: Text(pdfL10n(context).shellBakePageColor),
          ),
        if (editingGuides)
          PopupMenuItem(
            key: const ValueKey('pdf-shell-editing-guides'),
            value: _ViewOption.editingGuides,
            child: ListTile(
              leading: const PdfIcon(Icons.grid_4x4),
              title: Text(pdfL10n(context).guidesDialogTitle),
              trailing: const PdfIcon(Icons.chevron_right),
              contentPadding: EdgeInsets.zero,
            ),
          ),
        if (toolbarLayout)
          PdfCheckedPopupMenuItem(
            key: const ValueKey('pdf-shell-floating-toolbars'),
            value: _ViewOption.floatingToolbars,
            checked: preferences.toolbarFloating,
            child: Text(pdfL10n(context).tbFloatingToolbars),
          ),
        if (toolbarLayout)
          PdfCheckedPopupMenuItem(
            key: const ValueKey('pdf-shell-customize-toolbars'),
            value: _ViewOption.customizeToolbars,
            checked: preferences.toolbarCustomizing,
            child: Text(pdfL10n(context).tbCustomizeToolbars),
          ),
        if (toolbarLayout)
          PopupMenuItem(
            key: const ValueKey('pdf-shell-toolbar-layout'),
            value: _ViewOption.toolbarLayout,
            child: ListTile(
              leading: const PdfIcon(Icons.view_quilt_outlined),
              title: Text(pdfL10n(context).tbToolbarLayout),
              trailing: const PdfIcon(Icons.chevron_right),
              contentPadding: EdgeInsets.zero,
            ),
          ),
        if (author)
          PopupMenuItem(
            key: const ValueKey('pdf-shell-author'),
            value: _ViewOption.author,
            child: ListTile(
              leading: const PdfIcon(Icons.person_outline),
              title: Text(pdfL10n(context).shellDefaultAuthor),
              subtitle: Text(
                authorName == null || authorName!.trim().isEmpty
                    ? pdfL10n(context).shellNotSet
                    : authorName!,
              ),
              contentPadding: EdgeInsets.zero,
            ),
          ),
        if (toolShortcuts != null && onToolShortcutsChanged != null)
          const _KeyboardShortcutMenuItem(),
      ],
    );
  }
}

// PopupMenuButton builds its entries only when opening. Read availability
// inside the mounted entry so an open tablet menu also tracks keyboard changes.
class _KeyboardShortcutMenuItem extends PopupMenuEntry<_ViewOption> {
  const _KeyboardShortcutMenuItem();

  @override
  double get height => kMinInteractiveDimension;

  @override
  bool represents(_ViewOption? value) => value == _ViewOption.shortcuts;

  @override
  State<_KeyboardShortcutMenuItem> createState() =>
      _KeyboardShortcutMenuItemState();
}

class _KeyboardShortcutMenuItemState extends State<_KeyboardShortcutMenuItem> {
  @override
  Widget build(BuildContext context) => PdfKeyboardAvailability.of(context)
      ? PopupMenuItem<_ViewOption>(
          key: const ValueKey('pdf-shell-shortcuts'),
          value: _ViewOption.shortcuts,
          child: ListTile(
            leading: const PdfIcon(Icons.keyboard_outlined),
            title: Text(pdfL10n(context).shellKeyboardShortcutsMenu),
            contentPadding: EdgeInsets.zero,
          ),
        )
      : const SizedBox.shrink();
}

/// One item in the shell's grouped panel switch.
class PdfShellPanelItem {
  const PdfShellPanelItem({
    required this.key,
    required this.icon,
    required this.tooltip,
    required this.selected,
    required this.onPressed,
  });

  final Key key;
  final IconData icon;
  final String tooltip;
  final bool selected;
  final VoidCallback onPressed;
}

/// The Pages / Annotations / Properties switch from the shell header.
///
/// It is still built from [IconButton]s so callers and tests can keep
/// addressing each button by key, but the border makes the three loose
/// toggles read as one "Panels" control.
class PdfShellPanelSwitch extends StatelessWidget {
  const PdfShellPanelSwitch({
    super.key,
    required this.items,
    this.showLabel = true,
  });

  final List<PdfShellPanelItem> items;

  /// Whether the word "Panels" goes in front. A tight header drops it to
  /// keep every button on screen; their tooltips still name them.
  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (showLabel && items.length > 1)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 4, end: 6),
            child: Text(
              pdfL10n(context).shellPanels,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    letterSpacing: 0.5,
                  ),
            ),
          ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.surfaceContainer,
            border: Border.all(color: scheme.outlineVariant),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final item in items) _PanelButton(item: item),
              ],
            ),
          ),
        ),
      ]),
    );
  }
}

/// One panel's button. The header rebuilds on every preference tick (a
/// stroke-width drag, say) and there is a button per panel, so this hands back
/// the button it already built until something it shows changes.
class _PanelButton extends StatefulWidget {
  const _PanelButton({required this.item});

  final PdfShellPanelItem item;

  @override
  State<_PanelButton> createState() => _PanelButtonState();
}

class _PanelButtonState extends State<_PanelButton> {
  Widget? _button;
  Object? _shows;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final scheme = Theme.of(context).colorScheme;
    final shows = (item.key, item.icon, item.tooltip, item.selected, scheme);
    if (_button case final button? when _shows == shows) return button;
    _shows = shows;
    return _button = IconButton(
      key: item.key,
      visualDensity: VisualDensity.compact,
      style: IconButton.styleFrom(
        backgroundColor: item.selected ? scheme.surface : Colors.transparent,
        foregroundColor:
            item.selected ? scheme.primary : scheme.onSurfaceVariant,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
      ),
      icon: PdfIcon(item.icon),
      tooltip: item.tooltip,
      isSelected: item.selected,
      onPressed: () {
        widget.item.onPressed();
        _maybeCloseShellControls(context);
      },
    );
  }
}
