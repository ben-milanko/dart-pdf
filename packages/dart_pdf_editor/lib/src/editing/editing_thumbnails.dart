import 'dart:async';
import 'dart:developer' show TimelineTask;
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:pdf_document/pdf_document.dart';

import '../annotation_display_filter.dart';
import '../debug_overlays.dart';
import '../l10n/pdf_l10n.dart';
import '../pdf_page_view.dart';
import '../pdf_viewer.dart';
import '../preview_cache.dart';
import '../tile_store.dart';
import '../perf_log.dart';
import '../raster_cache.dart';
import '../render_worker.dart';
import '../renderer.dart';
import '../scrollbar.dart';
import 'editing_controller.dart';
import 'editing_panel.dart';
import 'editing_preferences.dart';
import 'editing_thumbnail_drop.dart';
import 'page_menu_action.dart';
import 'thumbnail_cache.dart';
import '../design/editor_presenter.dart';
import '../insert_pages_dialog.dart';
import '../page_resize_dialog.dart';

/// A panel of page thumbnails: tap one to jump there, drag a tile up or
/// down to reorder pages (with a mouse just drag; on touch, long-press
/// first so the list still scrolls), the per-tile button deletes a page
/// (the last remaining page cannot be deleted), and the strip's footer
/// appends a blank page. Right-clicking a tile (secondary tap) opens a
/// page context menu - rotate, duplicate, copy/cut/paste (a shared page
/// clipboard, so pages copied here paste into a different document tab),
/// insert a blank page before or after, export (when [onExportPages] is
/// given), delete - that acts on the strip's selection when the tile
/// belongs to it. Copy/cut/paste are also bound to ⌘/Ctrl+C/X/V, and
/// Delete/Backspace removes the strip's selection (or the keyboard/current
/// page when nothing is selected). All of this (export aside) needs
/// [allowPageEditing].
///
/// Built to stay light on large documents: thumbnails are rasterized at
/// tile resolution and cached, keyed by
/// [PdfEditingController.pageRenderStamp] - so an edit re-renders only
/// the pages it touched, renders are serialized (one page at a time)
/// instead of bursting on first layout, and scrolling the viewer
/// repaints only each tile's viewport indicator, never the page images.
///
/// The strip follows the viewer ([followsViewer]): when the current page
/// changes - scrolling, search, a link jump - the strip scrolls its tile
/// into view. The inner edge is draggable ([resizable]); the chosen
/// width persists via [PdfEditingPreferences.thumbnailSidebarWidth].
///
/// Place it beside the viewer, typically in a [Row]:
///
/// ```dart
/// Row(children: [
///   PdfThumbnailSidebar(
///     controller: editing,
///     viewerController: viewerController,
///   ),
///   Expanded(child: PdfViewer(...)),
/// ])
/// ```
class PdfThumbnailSidebar extends StatefulWidget {
  const PdfThumbnailSidebar({
    super.key,
    required this.controller,
    required this.viewerController,
    this.width = 160,
    this.pageColor = const Color(0xFFFFFFFF),
    this.showAnnotations = true,
    this.hiddenAnnotationSubtypes = const {},
    this.dock = PdfPanelDock.left,
    this.scrollDirection,
    this.resizable = true,
    this.minWidth = 100,
    this.maxWidth = 400,
    this.followsViewer = true,
    this.allowPageEditing = true,
    this.bottomSheet = false,
    this.onClose,
    this.onPickPdfToInsert,
    this.onPickPdfFilesToInsert,
    this.onExportPages,
    this.pageMenuActionsBuilder,
    this.pageThumbnailOverlayBuilder,
    this.onSplitPages,
    this.fileDropController,
    this.renderWorker,
    this.rasterCache,
    this.pageLayout = const PdfPageLayout.verticalContinuous(),
  });

  final PdfEditingController controller;

  /// The viewer's page layout - pass [PdfViewer.pageLayout] so the strip
  /// mirrors it. A [PdfPageLayout.facing] layout groups the tiles into the
  /// same two-page spreads the viewer shows: side by side, rows of spreads,
  /// in a side-docked strip (pages still drag one at a time - a drop on a
  /// tile's left or right half lands before or after it), and spread groups
  /// separated by a wider gap in a top/bottom one. Only [PdfPageLayout.facing]
  /// and [PdfPageLayout.coverPage] are read; the strip's own axis follows
  /// [dock].
  final PdfPageLayout pageLayout;

  /// Offloads tile interpretation to a background isolate (see
  /// [PdfViewer.renderWorker]) so rasterizing thumbnails of heavy pages
  /// doesn't block the UI thread. Pass the same worker the viewer uses.
  final PdfRenderWorker? renderWorker;

  /// Optional persistent on-disk thumbnail cache, bound to the open document
  /// (see [PdfRasterCache]). When given, unedited pages open straight from
  /// disk in a later session and freshly-rendered ones write through, so a
  /// re-opened page grid doesn't re-interpret every page.
  final PdfRasterCache? rasterCache;

  /// The viewer to navigate when a thumbnail is tapped.
  final PdfViewerController viewerController;

  /// The default dock extent: width at the left/right edges, height at the
  /// top/bottom edges. A user-dragged persisted extent wins over it.
  final double width;

  /// The paper color thumbnails render on - pass the viewer's
  /// [PdfViewer.pageColor] so they match the pages.
  final Color pageColor;

  /// Whether thumbnails render their annotations - pass the viewer's
  /// [PdfViewer.showAnnotations] so they match the pages.
  final bool showAnnotations;

  /// Annotation subtypes thumbnails leave out - pass the viewer's
  /// [PdfViewer.hiddenAnnotationSubtypes] so they match the pages.
  final Set<String> hiddenAnnotationSubtypes;

  /// Which edge of the viewer the panel docks on; the resize grip rides
  /// the opposite (inner) edge. A docked strip scrolls vertically at the
  /// left/right edges and horizontally at the top/bottom edges.
  final PdfPanelDock dock;

  /// Overrides the page-strip axis. Null follows [dock] for a docked panel
  /// and stays vertical in bottom-sheet mode. Tabbed top/bottom panels use
  /// this to retain their dock's horizontal layout inside the shared frame.
  final Axis? scrollDirection;

  /// Whether the inner edge can be dragged to resize the panel.
  final bool resizable;

  /// Clamps for the dragged dock extent.
  final double minWidth;
  final double maxWidth;

  /// Whether the strip scrolls the current page's tile into view when it
  /// opens, following is enabled, or the viewer's page changes.
  final bool followsViewer;

  /// Whether pages can be reordered (drag) and deleted (footer button)
  /// from the strip. False makes it purely navigational - the mode a
  /// read-only viewer wants.
  final bool allowPageEditing;

  /// Lays the strip out to fill its parent (full width, no side resize
  /// grip) for hosting inside a bottom sheet on a small screen, rather
  /// than as a fixed-width docked column.
  final bool bottomSheet;

  /// Closes the docked panel - the host turns its visibility preference
  /// off. When given (and not a [bottomSheet]) a close (×) button appears
  /// in the strip's header. Null leaves the strip with no close button (a
  /// bottom sheet supplies its own).
  final VoidCallback? onClose;

  /// Picks a PDF to insert and returns its bytes (null = cancelled). When
  /// given, a "Insert PDF…" entry appears in the strip's page-actions
  /// footer menu and merges all of the picked file's pages in after the
  /// current page. Needs the host for file I/O.
  final Future<Uint8List?> Function()? onPickPdfToInsert;

  /// Picks one or more PDFs to insert (empty = cancelled). When given,
  /// "Insert PDF…" opens the multi-document [showPdfInsertPagesDialog]
  /// (page ranges, placement, interleave, bookmarks) instead of merging a
  /// single file straight in; it takes precedence over [onPickPdfToInsert].
  final PdfPickInsertFiles? onPickPdfFilesToInsert;

  /// Receives the bytes of an exported page range, for the host to save.
  /// When given, an "Export pages…" entry appears in the page-actions
  /// footer menu.
  final void Function(Uint8List bytes)? onExportPages;

  /// Adds host entries to each page tile's right-click menu; see
  /// [PdfPageMenuActionsBuilder]. Null adds none.
  final PdfPageMenuActionsBuilder? pageMenuActionsBuilder;

  /// Adds host widgets over each page thumbnail, in both the sidebar strip
  /// and the grid view - status badges, counts, review marks. Called per
  /// tile with its page; see [PdfPageThumbnailOverlayBuilder]. Null adds none.
  final PdfPageThumbnailOverlayBuilder? pageThumbnailOverlayBuilder;

  /// Receives one standalone PDF per range from "Split PDF…". When null,
  /// that action is hidden. Outputs follow the user's range order.
  final void Function(List<Uint8List> documents)? onSplitPages;

  /// Lets a PDF dragged in from outside the app (the desktop, a browser
  /// download) be dropped *between two tiles* - the strip paints an
  /// insertion marker where the pages would land while the drag hovers,
  /// and the host reads the index back to insert there. The platform's
  /// drag stream lives with the host, so it drives the controller; the
  /// strip only supplies the geometry. Null (the default) leaves the
  /// strip inert to external drags. See [PdfThumbnailDropController].
  final PdfThumbnailDropController? fileDropController;

  /// How many thumbnails have actually been rasterized - cache misses
  /// only, across all sidebars. Tests assert on the deltas.
  @visibleForTesting
  static int debugRasterizations = 0;

  @override
  State<PdfThumbnailSidebar> createState() => _PdfThumbnailSidebarState();
}

class _PdfThumbnailSidebarState extends State<PdfThumbnailSidebar> {
  final ScrollController _scroll = ScrollController();
  final FocusNode _focusNode = FocusNode(debugLabel: 'PdfThumbnailSidebar');

  /// The session's shared thumbnail cache (and viewport-ordered render
  /// queue) - the same instance the page grid uses, so a page rendered in
  /// one is reused by the other.
  PdfThumbnailCache get _cache => widget.controller.thumbnailCache;

  /// Per-slot keys so [_revealPage] can [Scrollable.ensureVisible] a
  /// built tile.
  final Map<int, GlobalKey> _tileKeys = {};

  PdfSidebarPanelGeometry? _frameGeometry;

  /// The list's current axis and raster width, captured during layout so
  /// reveal estimates and external-drop hit testing match what is painted.
  Axis _layoutAxis = Axis.vertical;
  double? _layoutTileWidth;

  int _lastCurrent = 0;

  /// The tile the mouse is over, tracked even while Shift is up so the
  /// range preview can appear the instant Shift goes down.
  int? _hoverPage;

  /// Whether Shift is held - while it is (and a tile is hovered) the strip
  /// previews the range a shift-click would select.
  bool _shiftHeld = HardwareKeyboard.instance.isShiftPressed;

  /// The page keyboard navigation last landed on. When null, the current
  /// page selection or viewer page supplies the starting point.
  int? _keyboardPage;

  /// The selected tile currently driving a reorder. Other pages in the same
  /// selection stay in place as dimmed placeholders while the proxy carries
  /// the whole selection's page count.
  int? _reorderPage;

  // Page indices belong to the revision where the drag began. Undo/redo or
  // a host edit can replace it while the pointer is still held.
  PdfDocument? _reorderDocument;

  /// The pages the live reorder drag carries while its pointer is outside
  /// this window, or null when it's inside (or no drag is live). A release
  /// out there is a drop into another window, handed to the host through
  /// [PdfThumbnailDropController.onPageDropOutside].
  PdfPageDragOut? _dragOut;

  /// Set when a reorder drag ended outside the window: the list still
  /// completes its drop animation and reports an in-strip reorder, which
  /// must not happen - the pages went somewhere else.
  bool _suppressReorder = false;

  /// A side-docked strip in spread mode (see [PdfThumbnailSidebar.pageLayout])
  /// reorders through its own drag target rather than the list's: the page
  /// being dragged, the insertion bar under the pointer, and the scroller
  /// that follows a drag to the strip's ends.
  int? _spreadDragPage;
  ({int page, PdfThumbnailDropEdge edge, int slot})? _spreadMark;
  EdgeDraggingAutoScroller? _spreadAutoScroller;
  Offset? _spreadDragPointer;
  final GlobalKey _spreadAreaKey = GlobalKey();

  /// Whether the strip is laid out as rows of spreads (a facing layout in a
  /// vertical strip) - captured during layout like [_layoutAxis].
  bool _layoutSpreads = false;

  /// This strip's hit-test, registered with
  /// [PdfThumbnailSidebar.fileDropController]. Held in a field so attach
  /// and detach pass the *same* closure (a method tear-off is a fresh
  /// object each time it's read).
  late final PdfThumbnailDropResolver _dropResolver = _dropIndexAt;

  PdfEditingPreferences get _preferences => widget.controller.preferences;

  /// Follows a live reorder drag's pointer past this window's edge. The
  /// list's own drag keeps the pointer captured, so moves keep arriving
  /// (in this view's coordinates) after it has left the window; outside
  /// the view's bounds the drag is reported to the host as a drag out.
  void _trackDragOut(PointerMoveEvent event) {
    final grabbed = _reorderPage;
    if (grabbed == null ||
        widget.fileDropController?.onPageDropOutside == null) {
      return;
    }
    if (!identical(_reorderDocument, widget.controller.document)) {
      _setDragOut(null);
      return;
    }
    final view = View.maybeOf(context);
    if (view == null) return;
    final bounds = Offset.zero & (view.physicalSize / view.devicePixelRatio);
    final position = event.position;
    if (bounds.contains(position)) {
      _setDragOut(null);
      return;
    }
    final controller = widget.controller;
    final pages = controller.isPageSelected(grabbed)
        ? controller.selectedPages
        : [grabbed];
    _setDragOut(PdfPageDragOut(
      controller: controller,
      pages: pages,
      globalPosition: position,
    ));
  }

  void _setDragOut(PdfPageDragOut? drag) {
    if (drag == null && _dragOut == null) return;
    _dragOut = drag;
    widget.fileDropController?.onPageDragOutside?.call(drag);
  }

  /// The pages the strip is previewing as a shift-click range: empty
  /// unless Shift is held over a hovered tile.
  Set<int> get _rangePreview => _shiftHeld && _hoverPage != null
      ? widget.controller.pageRangePreviewTo(_hoverPage!).toSet()
      : const {};

  /// Tracks Shift's up/down so the preview can show and clear live. The
  /// handler never consumes the event.
  bool _onKeyEvent(KeyEvent event) {
    final shift = HardwareKeyboard.instance.isShiftPressed;
    if (shift != _shiftHeld && mounted) setState(() => _shiftHeld = shift);
    return false;
  }

  /// A tile's mouse enter/exit. The field always updates; a rebuild only
  /// happens while Shift is held or desktop hover-revealed controls are
  /// enabled.
  void _setHover(int index, bool hovering) {
    final next = hovering ? index : (_hoverPage == index ? null : _hoverPage);
    if (next == _hoverPage) return;
    _hoverPage = next;
    if ((_shiftHeld || pdfPanelControlsRevealOnHover()) && mounted) {
      setState(() {});
    }
  }

  void _focusPage(int index) {
    _keyboardPage = index;
    _focusNode.requestFocus();
  }

  int _keyboardBase() {
    final selected = widget.controller.selectedPages;
    final count = widget.controller.document.pageCount;
    final base = _keyboardPage ??
        (selected.isNotEmpty
            ? selected.last
            : widget.viewerController.currentPage);
    return base.clamp(0, math.max(0, count - 1)).toInt();
  }

  void _moveKeyboardSelection(int delta) {
    final count = widget.controller.document.pageCount;
    if (count == 0) return;
    final target = _steppedShownPage(
        widget.viewerController, _keyboardBase(), delta, count);
    _focusPage(target);
    if (HardwareKeyboard.instance.isShiftPressed) {
      widget.controller.selectPageRange(target);
    } else {
      widget.controller.selectPage(target);
    }
    _cache.focus = target;
    if (widget.followsViewer) _revealPage(target);
    unawaited(widget.viewerController.jumpToPage(target));
  }

  /// The pages a copy/cut shortcut acts on: the strip's selection, or the
  /// keyboard/current page when nothing is selected.
  List<int> _clipboardTargets() {
    final selected = widget.controller.selectedPages;
    if (selected.isNotEmpty) return selected;
    if (widget.controller.document.pageCount == 0) return const [];
    return [_keyboardBase()];
  }

  void _copyPages() => widget.controller.copyPages(_clipboardTargets());

  void _cutPages() => widget.controller.cutPages(_clipboardTargets());

  /// The page a paste would drop the clipboard's pages after while the mouse
  /// hovers the strip: the tile under the cursor, once the shared page
  /// clipboard holds something. Null when nothing is copied, no tile is
  /// hovered, or the platform has no reliable hover (touch). Drives both the
  /// on-tile insertion indicator and where [_pastePages] lands, so the mark
  /// always tells the truth about the next paste.
  int? get _pasteInsertionPage => widget.allowPageEditing &&
          widget.controller.hasPageClipboard &&
          _hoverPage != null &&
          pdfPanelControlsRevealOnHover()
      ? _hoverPage
      : null;

  /// Pastes the shared clipboard's pages after the selection (or the
  /// keyboard/current page) and reveals where they landed. A live hover over
  /// the strip - the case the insertion indicator marks - aims the paste at
  /// the hovered tile instead, so ⌘/Ctrl+V drops the pages exactly where the
  /// mark shows.
  void _pastePages() {
    final selected = widget.controller.selectedPages;
    final base = _pasteInsertionPage ??
        (selected.isNotEmpty ? selected.last : _keyboardBase());
    final at = base + 1;
    if (!widget.controller.pastePages(at: at)) return;
    _focusPage(at);
    if (widget.followsViewer) {
      // Structural revisions preserve the existing reading position. This
      // action deliberately reveals the newly pasted page instead, once the
      // new list metrics exist - the same route the menu/header paste paths
      // take.
      unawaited(_jumpToInsertedPage(widget.viewerController, at));
    } else {
      _revealPage(at);
    }
  }

  /// Deletes the strip's selection, or the keyboard/current page when
  /// nothing is selected - the last remaining page is kept either way.
  void _deletePages() {
    if (widget.controller.hasPageSelection) {
      widget.controller.removeSelectedPages();
    } else if (widget.controller.document.pageCount > 0) {
      widget.controller.removePage(_keyboardBase());
    }
  }

  Map<ShortcutActivator, VoidCallback> get _keyboardShortcuts => {
        const SingleActivator(LogicalKeyboardKey.keyA, meta: true):
            widget.controller.selectAllPages,
        const SingleActivator(LogicalKeyboardKey.keyA, control: true):
            widget.controller.selectAllPages,
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            _moveKeyboardSelection(-1),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            _moveKeyboardSelection(1),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _moveKeyboardSelection(-1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _moveKeyboardSelection(1),
        const SingleActivator(LogicalKeyboardKey.arrowUp, shift: true): () =>
            _moveKeyboardSelection(-1),
        const SingleActivator(LogicalKeyboardKey.arrowDown, shift: true): () =>
            _moveKeyboardSelection(1),
        const SingleActivator(LogicalKeyboardKey.arrowLeft, shift: true): () =>
            _moveKeyboardSelection(-1),
        const SingleActivator(LogicalKeyboardKey.arrowRight, shift: true): () =>
            _moveKeyboardSelection(1),
        if (widget.allowPageEditing) ...{
          const SingleActivator(LogicalKeyboardKey.keyC, meta: true):
              _copyPages,
          const SingleActivator(LogicalKeyboardKey.keyC, control: true):
              _copyPages,
          const SingleActivator(LogicalKeyboardKey.keyX, meta: true): _cutPages,
          const SingleActivator(LogicalKeyboardKey.keyX, control: true):
              _cutPages,
          const SingleActivator(LogicalKeyboardKey.keyV, meta: true):
              _pastePages,
          const SingleActivator(LogicalKeyboardKey.keyV, control: true):
              _pastePages,
          const SingleActivator(LogicalKeyboardKey.delete): _deletePages,
          const SingleActivator(LogicalKeyboardKey.backspace): _deletePages,
          ..._undoShortcuts(widget.controller),
        },
      };

  double get _frameWidth =>
      _frameGeometry?.width ??
      (_preferences.thumbnailSidebarWidth ?? widget.width)
          .clamp(widget.minWidth, widget.maxWidth)
          .toDouble();

  /// The scrollbar (and, when it rides the same right edge, the resize
  /// grip) overlay the list - the list keeps clear of that zone so the
  /// bar never covers a tile. Tiles already pad 12px on their own.
  double get _barClearance =>
      _frameGeometry?.scrollbarClearance ??
      PdfScrollbar.hitExtent +
          (widget.resizable &&
                  !widget.bottomSheet &&
                  widget.dock == PdfPanelDock.left
              ? PdfSidebarResizeGrip.width
              : 0);

  double get _extraRightPadding => math.max(0, _barClearance - 12);

  /// The width a tile's thumbnail actually lays out at: panel width less
  /// the tile's 12px side paddings, the 1px borders, and the scrollbar
  /// clearance.
  double get _tileWidth => _frameWidth - 26 - _extraRightPadding;

  Axis get _requestedScrollAxis =>
      widget.scrollDirection ??
      (widget.bottomSheet || widget.dock.isHorizontal
          ? Axis.vertical
          : Axis.horizontal);

  @override
  void initState() {
    super.initState();
    _lastCurrent = widget.viewerController.currentPage;
    widget.viewerController.addListener(_onViewerChanged);
    _preferences.addListener(_onPreferences);
    HardwareKeyboard.instance.addHandler(_onKeyEvent);
    // scrolling the strip re-prioritizes the shared render queue toward the
    // tiles that just came into view
    _scroll.addListener(_onScroll);
    _attachDrop(widget.fileDropController);
    _revealCurrentAfterLayout();
  }

  @override
  void didUpdateWidget(PdfThumbnailSidebar old) {
    super.didUpdateWidget(old);
    if (!identical(old.fileDropController, widget.fileDropController)) {
      _detachDrop(old.fileDropController);
      _attachDrop(widget.fileDropController);
    }
    if (!identical(old.viewerController, widget.viewerController)) {
      old.viewerController.removeListener(_onViewerChanged);
      widget.viewerController.addListener(_onViewerChanged);
      _lastCurrent = widget.viewerController.currentPage;
    }
    if (!identical(old.viewerController, widget.viewerController) ||
        !identical(old.controller, widget.controller) ||
        (!old.followsViewer && widget.followsViewer)) {
      _revealCurrentAfterLayout();
    }
    if (!identical(old.controller.preferences, _preferences)) {
      old.controller.preferences.removeListener(_onPreferences);
      _preferences.addListener(_onPreferences);
    }
    // a different edit session brings its own (empty) shared cache, so the
    // old session's warm prerender must be withdrawn from the old cache -
    // [build] re-arms it against the new one
    if (!identical(old.controller, widget.controller)) {
      old.controller.thumbnailCache.clearWarm(this);
    }
  }

  @override
  void dispose() {
    _spreadAutoScroller?.stopAutoScroll();
    _setDragOut(null);
    _detachDrop(widget.fileDropController);
    widget.viewerController.removeListener(_onViewerChanged);
    _preferences.removeListener(_onPreferences);
    HardwareKeyboard.instance.removeHandler(_onKeyEvent);
    // the cache outlives the panel (it belongs to the session), so only
    // withdraw this strip's background warm - don't dispose it
    _cache.clearWarm(this);
    _scroll.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _attachDrop(PdfThumbnailDropController? drop) {
    drop
      ?..attachPanel(_dropResolver)
      ..addListener(_onDropChanged);
  }

  void _detachDrop(PdfThumbnailDropController? drop) {
    drop
      ?..removeListener(_onDropChanged)
      ..detachPanel(_dropResolver);
  }

  /// The drag moved (or ended): repaint so the insertion marker follows it.
  void _onDropChanged() {
    if (mounted) setState(() {});
  }

  /// Where a PDF dropped at [globalPosition] would be inserted - the slot
  /// between the tiles nearest the pointer. Null when the point misses the
  /// strip, or when the strip can't take structural page edits at all.
  int? _dropIndexAt(Offset globalPosition) {
    if (!mounted || !widget.allowPageEditing) return null;
    return pdfThumbnailDropIndexAt(
      panelContext: context,
      tileKeys: _tileKeys,
      pageCount: widget.controller.document.pageCount,
      // a row of spreads reads left to right, like the grid's rows
      axis: _layoutSpreads ? Axis.horizontal : _layoutAxis,
      globalPosition: globalPosition,
      reversed: !_layoutSpreads &&
          _layoutAxis == Axis.horizontal &&
          Directionality.of(context) == TextDirection.rtl,
    );
  }

  /// The insertion bar for a spread-mode reorder drag of page [from] with the
  /// pointer at [globalPosition] - the grid's rule ([_PdfThumbnailViewState.
  /// _reorderMarkAt]) over rows of spreads, which always read left to right.
  ({int page, PdfThumbnailDropEdge edge, int slot})? _spreadMarkAt(
      int from, Offset globalPosition) {
    final controller = widget.controller;
    final pageCount = controller.document.pageCount;
    final slot = pdfThumbnailDropIndexAt(
      panelContext: _spreadAreaKey.currentContext,
      tileKeys: _tileKeys,
      pageCount: pageCount,
      axis: Axis.horizontal,
      globalPosition: globalPosition,
    );
    if (slot == null || !controller.pageSlotMoves(from, slot)) return null;
    if (slot >= pageCount) {
      return (
        page: pageCount - 1,
        edge: PdfThumbnailDropEdge.right,
        slot: slot
      );
    }
    if (slot == 0) return (page: 0, edge: PdfThumbnailDropEdge.left, slot: 0);
    final before = _tileRectOf(slot - 1);
    final after = _tileRectOf(slot);
    // within a spread the bar rides the right page's leading edge (the
    // spine); across two rows it goes on whichever end the pointer is nearer
    if (before == null ||
        after == null ||
        (before.top - after.top).abs() < 1 ||
        _PdfThumbnailViewState._distance(after, globalPosition) <=
            _PdfThumbnailViewState._distance(before, globalPosition)) {
      return (page: slot, edge: PdfThumbnailDropEdge.left, slot: slot);
    }
    return (page: slot - 1, edge: PdfThumbnailDropEdge.right, slot: slot);
  }

  Rect? _tileRectOf(int page) {
    final box = _tileKeys[page]?.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  void _spreadDragAt(int from, Offset globalPosition) {
    _spreadDragPointer = globalPosition;
    final mark = _spreadMarkAt(from, globalPosition);
    if (mark != _spreadMark) setState(() => _spreadMark = mark);
    // follow the drag past the strip's top or bottom edge
    // the drag target wraps the list from outside, so take the list's own
    // Scrollable from its position rather than looking up from the target
    final context = _scroll.hasClients ? _scroll.position.context : null;
    final scrollable = context is ScrollableState ? context : null;
    final viewport = scrollable?.context.findRenderObject();
    if (scrollable == null || viewport is! RenderBox || !viewport.hasSize) {
      return;
    }
    var scroller = _spreadAutoScroller;
    if (scroller == null || scroller.scrollable != scrollable) {
      scroller?.stopAutoScroll();
      scroller = _spreadAutoScroller = EdgeDraggingAutoScroller(
        scrollable,
        // a step moved the tiles under a still pointer: re-aim the bar and
        // keep scrolling while the pointer stays at the edge
        onScrollViewScrolled: () {
          final page = _spreadDragPage;
          final pointer = _spreadDragPointer;
          if (mounted && page != null && pointer != null) {
            _spreadDragAt(page, pointer);
          }
        },
        velocityScalar: 50,
      );
    }
    final reach = math.min(
        _PdfThumbnailViewState._autoScrollEdge, viewport.size.height / 2 - 1);
    if (reach <= 0) return;
    scroller.startAutoScrollIfNecessary(
        Rect.fromCenter(center: globalPosition, width: 1, height: reach * 2));
  }

  void _endSpreadDrag() {
    _spreadAutoScroller?.stopAutoScroll();
    _spreadDragPointer = null;
    if (_spreadMark != null && mounted) setState(() => _spreadMark = null);
  }

  /// The whole spread list accepts a dragged page - the gaps between tiles
  /// included - and drops it into the slot the insertion bar marks.
  Widget _spreadReorderTarget(Widget child) {
    if (!widget.allowPageEditing) {
      return KeyedSubtree(key: _spreadAreaKey, child: child);
    }
    return DragTarget<int>(
      key: _spreadAreaKey,
      onWillAcceptWithDetails: (details) {
        _spreadDragAt(details.data, details.offset);
        return true;
      },
      // the feedback is anchored on the pointer, so its offset is the
      // pointer's position
      onMove: (details) => _spreadDragAt(details.data, details.offset),
      onLeave: (_) => _endSpreadDrag(),
      onAcceptWithDetails: (details) {
        final mark = _spreadMarkAt(details.data, details.offset);
        _endSpreadDrag();
        if (mark != null) {
          widget.controller.movePageToSlot(details.data, mark.slot);
        }
      },
      builder: (context, candidate, rejected) => child,
    );
  }

  void _onPreferences() {
    if (mounted) setState(() {});
  }

  /// The gate the shared cache's background warm consults: true while the
  /// viewer still has foreground page work in flight. See
  /// [PdfThumbnailCache.bindForegroundGate].
  bool _viewerRenderBusy() => widget.viewerController.isPageRenderBusy;

  /// Pushes the strip's scroll position into the shared cache as the render
  /// focus, so the tiles nearest the visible band render before the rest.
  void _onScroll() {
    if (!_scroll.hasClients) return;
    _cache.focus = _thumbnailFocusFromScroll(
        _scroll, widget.controller.document.pageCount);
  }

  /// The viewer's page filter as of the last build - see
  /// [PdfViewerController.visiblePages].
  Set<int>? _lastVisiblePages;

  /// Whether page [index] has a tile under the viewer's page filter.
  bool _pageShown(int index) => widget.viewerController.isPageVisible(index);

  /// Whether the viewer's page filter is hiding any page of this document.
  bool get _filtered => widget.viewerController.hasPageFilter;

  void _onViewerChanged() {
    // the strip shows the pages the viewer lays out
    if (!identical(widget.viewerController.visiblePages, _lastVisiblePages)) {
      _lastVisiblePages = widget.viewerController.visiblePages;
      if (mounted) setState(() {});
    }
    final current = widget.viewerController.currentPage;
    if (current == _lastCurrent) return;
    _lastCurrent = current;
    // the strip follows the viewer; bias the render queue to the page the
    // viewer just moved to even before the reveal scroll settles
    _cache.focus = current;
    if (widget.followsViewer) _revealPage(current);
  }

  /// A newly mounted strip may restore an old scroll offset from PageStorage,
  /// while the viewer is already on another page. No current-page change will
  /// arrive to reveal it, so synchronize once the strip has laid out. Read the
  /// current controller in the callback in case navigation happened meanwhile.
  void _revealCurrentAfterLayout() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.followsViewer) {
        _revealPage(widget.viewerController.currentPage);
      }
    });
  }

  /// Renders one page's thumbnail straight into the shared cache - the idle
  /// background fill of every page (see [PdfThumbnailCache.setWarm]). Renders
  /// at the lower warm worker priority and declines the UI-thread fallback,
  /// so a tile the user is looking at always preempts it; a page another
  /// surface (a tile, the grid) already rendered is skipped.
  Future<void> _warmRender(int index, int pixelWidth) async {
    final controller = widget.controller;
    if (index >= controller.document.pageCount) return;
    final cache = _cache;
    final key = thumbnailKey(
        controller, index, widget.pageColor, widget.showAnnotations, pixelWidth,
        hiddenAnnotationSubtypes: widget.hiddenAnnotationSubtypes);
    if (cache.contains(key)) return;
    final image = await rasterizeThumbnail(
      controller: controller,
      pageIndex: index,
      pageColor: widget.pageColor,
      annotations: widget.showAnnotations,
      hiddenAnnotationSubtypes: widget.hiddenAnnotationSubtypes,
      pixelWidth: pixelWidth,
      worker: widget.renderWorker,
      priority: 3,
      skipIfWorkerDeclines: true,
      deferUiWork: _viewerRenderBusy,
      reason: 'warm',
      disk: controller.pageMatchesOpenedFile(index) ? cache.disk : null,
      previews: widget.viewerController.pagePreviewCache,
    );
    if (image == null) return;
    PdfThumbnailSidebar.debugRasterizations++;
    cache.put(key, image);
  }

  /// Scrolls the strip the minimal distance along its current axis that makes
  /// [index]'s tile fully visible. Unbuilt tiles get a jump to an estimated
  /// offset first; the post-frame pass fine-tunes against the real layout.
  void _revealPage(int index) {
    if (_ensureTileVisible(index)) return;
    if (!_scroll.hasClients) return;
    _scroll.jumpTo(
        _estimateOffset(index).clamp(0.0, _scroll.position.maxScrollExtent));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _ensureTileVisible(index);
    });
  }

  bool _ensureTileVisible(int index) {
    final context = _tileKeys[index]?.currentContext;
    if (context == null) return false;
    // the two policies each no-op unless the tile is hidden past their
    // edge - together they scroll the minimal distance
    for (final policy in const [
      ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      ScrollPositionAlignmentPolicy.keepVisibleAtStart,
    ]) {
      unawaited(Scrollable.ensureVisible(context,
          alignmentPolicy: policy,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic));
    }
    return true;
  }

  /// The list offset where [index]'s tile roughly starts, using the active
  /// vertical-column or horizontal-strip tile geometry.
  double _estimateOffset(int index) {
    final thumbWidth = _layoutTileWidth ?? _tileWidth;
    final layout = widget.pageLayout;
    if (_layoutAxis == Axis.horizontal) {
      // Every horizontal strip tile has the same outer width: thumbnail
      // raster width plus the tile chip's 21px horizontal inset - plus, in
      // spread mode, the gap in front of every spread but the first.
      if (_filtered) {
        var before = 0;
        for (var i = 0; i < index; i++) {
          if (_pageShown(i)) before++;
        }
        return 8 + before * (thumbWidth + 21);
      }
      final spreadGaps = layout.facing ? _spreadOf(index, layout.coverPage) : 0;
      return 8 + index * (thumbWidth + 21) + spreadGaps * _spreadGap;
    }
    if (_layoutSpreads) {
      var offset = 8.0;
      final spreads = _spreadsOf(widget.controller.document.pageCount,
          coverPage: layout.coverPage);
      final target = _spreadOf(index, layout.coverPage);
      for (var slot = 0; slot < target && slot < spreads.length; slot++) {
        var tallest = 0.0;
        for (var i = spreads[slot].$1; i <= spreads[slot].$2; i++) {
          final size = PdfPageRenderer.pageSize(widget.controller.pageAt(i));
          tallest = math.max(tallest, thumbWidth * size.height / size.width);
        }
        offset += 8 + 28 + 2 + tallest;
      }
      return offset;
    }
    var offset = 8.0; // the list's top padding
    for (var i = 0; i < index; i++) {
      if (!_pageShown(i)) continue; // a filtered-out page has no tile
      final size = PdfPageRenderer.pageSize(widget.controller.pageAt(i));
      offset += 8 + 28 + 2 + thumbWidth * size.height / size.width;
    }
    return offset;
  }

  @override
  Widget build(BuildContext context) {
    return PdfSidebarPanelFrame(
      width: widget.width,
      minWidth: widget.minWidth,
      maxWidth: widget.maxWidth,
      persistedWidth: _preferences.thumbnailSidebarWidth,
      onPersistWidth: (width) => _preferences.thumbnailSidebarWidth = width,
      dock: widget.dock,
      panel: PdfDockablePanel.thumbnails,
      resizable: widget.resizable,
      bottomSheet: widget.bottomSheet,
      gripKey: const ValueKey('pdf-thumbnail-resize-grip'),
      onClose: widget.onClose,
      builder: _buildFrame,
    );
  }

  Widget _buildFrame(
    BuildContext context,
    PdfSidebarPanelGeometry geometry,
  ) {
    _frameGeometry = geometry;
    final width = geometry.width;
    final controller = widget.controller;
    // persist thumbnails to disk (bound to this document) so a later session
    // opens onto already-rendered pages instead of re-interpreting them
    _cache.disk = widget.rasterCache;
    void configureWarm(double tileWidth) {
      // (re)arm the idle background prerender at the resolution this layout
      // uses. Top/bottom docks size tiles from the strip height, so this must
      // run after that cross-axis extent is known.
      final pixelWidth =
          _thumbnailBucket(tileWidth * MediaQuery.devicePixelRatioOf(context));
      // Hold it off entirely while the viewer is rendering: the warm's
      // replay/rasterize run on the platform thread, so a lower worker
      // priority alone still lets it land on the frame the visible page
      // needs (#603).
      _cache.bindForegroundGate(
          widget.viewerController.pageRenderActivity, _viewerRenderBusy);
      if (pdfShouldWarmThumbnails(controller.document.pageCount)) {
        _cache.setWarm(
          this,
          controller.document.pageCount,
          '$pixelWidth|${widget.pageColor.toARGB32()}|${widget.showAnnotations}'
          '|${hiddenAnnotationSubtypesKey(widget.hiddenAnnotationSubtypes)}',
          (index) => _warmRender(index, pixelWidth),
        );
      } else {
        // Long web documents render visible tiles on demand and reuse the
        // viewer's soft previews instead of warming every off-screen page.
        _cache.clearWarm(this);
        _cache.bindForegroundGate(
            widget.viewerController.pageRenderActivity, _viewerRenderBusy);
      }
    }

    // pages a shift-click would select from the current hover - painted as
    // a ghost of the selection chip while Shift is held
    final rangePreview = _rangePreview;
    final scrollAxis = _requestedScrollAxis;
    final horizontal = scrollAxis == Axis.horizontal;
    _layoutAxis = scrollAxis;
    final layout = widget.pageLayout;
    _lastVisiblePages = widget.viewerController.visiblePages;
    // Under the viewer's page filter the strip lists the shown pages in one
    // run: pairing them into the document's spreads would leave holes, and a
    // drag reorder would have to guess where among the hidden pages a page
    // belongs, so reordering waits until the filter is cleared.
    final filtered = _filtered;
    final spreadRows = layout.facing && !horizontal && !filtered;
    _layoutSpreads = spreadRows;
    // a bottom sheet supplies its own width and resize affordance, so the
    // strip drops the side resize grip; the tile column keeps its preferred
    // width, centered in the wider sheet rather than stretched
    // [inset] centers the tile column inside a full-width parent: in a
    // bottom sheet the list fills the whole sheet (so a drag anywhere in
    // it scrolls - not just over the narrow tile column) and the inset is
    // baked into the list's own horizontal padding, which keeps the
    // scroll viewport full-width while the tiles stay centered.
    Widget buildList(double inset) => CallbackShortcuts(
          bindings: _keyboardShortcuts,
          child: Focus(
            focusNode: _focusNode,
            autofocus: true,
            child: Material(
              color: Theme.of(context).colorScheme.surfaceContainerLow,
              // only document changes rebuild the list - viewer scrolling
              // repaints the per-tile indicators alone
              child: ListenableBuilder(
                listenable: controller,
                // the implicit desktop scrollbar is replaced by the
                // viewer-style bar below
                builder: (context, _) => LayoutBuilder(
                  builder: (context, constraints) {
                    final horizontalGripTop = horizontal &&
                            !geometry.bottomSheet &&
                            geometry.showGrip &&
                            geometry.dock == PdfPanelDock.bottom
                        ? PdfSidebarResizeGrip.width
                        : 0.0;
                    final horizontalGripBottom = horizontal &&
                            !geometry.bottomSheet &&
                            geometry.showGrip &&
                            geometry.dock == PdfPanelDock.top
                        ? PdfSidebarResizeGrip.width
                        : 0.0;
                    final horizontalTopPadding = 8 + horizontalGripTop;
                    final horizontalBottomPadding =
                        PdfScrollbar.hitExtent + horizontalGripBottom;
                    // Side docks size the thumbnail from panel width. A
                    // top/bottom strip instead uses its available height and
                    // a portrait-page ratio; landscape pages keep the same
                    // item width and simply leave more air above/below.
                    final tileWidth = horizontal
                        ? math.max(
                            32.0,
                            (constraints.maxHeight -
                                    horizontalTopPadding -
                                    horizontalBottomPadding -
                                    33) *
                                0.75,
                          )
                        : _tileWidth;
                    // a row of spreads splits the column between two tiles,
                    // each giving up its own 21px chip inset
                    final spreadTileWidth =
                        math.max(32.0, (tileWidth + 21) / 2 - 21);
                    _layoutTileWidth = spreadRows ? spreadTileWidth : tileWidth;
                    configureWarm(spreadRows ? spreadTileWidth : tileWidth);
                    // the tile a paste would land after while the mouse hovers -
                    // marked with an insertion bar. Computed here, inside the
                    // controller's builder, so filling/clearing the clipboard
                    // (a controller notification) re-evaluates it.
                    final pasteInsertionPage = _pasteInsertionPage;
                    // ...and the slot an external PDF being dragged over the
                    // strip would drop into. The marker rides the top edge of
                    // the tile the pages would land before - or the bottom
                    // edge of the last tile for a drop past the end.
                    final dropIndex = widget.fileDropController
                        ?.indicatorIndexFor(_dropResolver);
                    final pageCount = controller.document.pageCount;
                    final rtl = Directionality.of(context) == TextDirection.rtl;
                    final showPageActions = widget.onPickPdfToInsert != null ||
                        widget.onPickPdfFilesToInsert != null ||
                        widget.onExportPages != null ||
                        widget.onSplitPages != null ||
                        (widget.allowPageEditing &&
                            controller.hasPageClipboard);
                    final moveHandle = geometry.moveHandle(
                      key: const ValueKey('pdf-thumbnail-panel-move'),
                    );
                    final closeButton = geometry.closeButton(
                      key: const ValueKey('pdf-thumbnail-panel-close'),
                    );

                    final verticalHeader = Padding(
                      padding: EdgeInsets.fromLTRB(
                          8 + inset, 2, _extraRightPadding + inset, 2),
                      child: SizedBox(
                        height: 36,
                        child: Row(
                          children: [
                            Expanded(
                              child: controller.selectedPageCount > 1
                                  ? _PageSelectionBar(
                                      controller: controller,
                                      allowPageEditing: widget.allowPageEditing,
                                      onExportPages: widget.onExportPages,
                                      compact: true,
                                    )
                                  : Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            pdfL10n(context).thumbPages,
                                            style: Theme.of(context)
                                                .textTheme
                                                .labelMedium,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        if (showPageActions)
                                          _PageActionsButton(
                                            controller: controller,
                                            viewerController:
                                                widget.viewerController,
                                            allowPageEditing:
                                                widget.allowPageEditing,
                                            onPickPdfToInsert:
                                                widget.onPickPdfToInsert,
                                            onPickPdfFilesToInsert:
                                                widget.onPickPdfFilesToInsert,
                                            onExportPages: widget.onExportPages,
                                            onSplitPages: widget.onSplitPages,
                                          ),
                                      ],
                                    ),
                            ),
                            if (moveHandle != null) moveHandle,
                            if (closeButton != null) closeButton,
                          ],
                        ),
                      ),
                    );

                    // A top/bottom panel is a true strip: its header occupies
                    // a compact leading cell instead of consuming a row above
                    // the thumbnails, leaving the full panel height available
                    // to the horizontal page sequence.
                    final horizontalHeader = SizedBox(
                      width: 140,
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                            rtl ? 4 : 8, 8 + horizontalGripTop, rtl ? 8 : 4, 8),
                        child: Column(
                          children: [
                            Row(children: [
                              Expanded(
                                child: Text(
                                  pdfL10n(context).thumbPages,
                                  style:
                                      Theme.of(context).textTheme.labelMedium,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (moveHandle != null) moveHandle,
                              if (closeButton != null) closeButton,
                            ]),
                            Expanded(
                              child: controller.selectedPageCount > 1
                                  ? SingleChildScrollView(
                                      child: _PageSelectionBar(
                                        controller: controller,
                                        allowPageEditing:
                                            widget.allowPageEditing,
                                        onExportPages: widget.onExportPages,
                                      ),
                                    )
                                  : Center(
                                      child: showPageActions
                                          ? _PageActionsButton(
                                              controller: controller,
                                              viewerController:
                                                  widget.viewerController,
                                              allowPageEditing:
                                                  widget.allowPageEditing,
                                              onPickPdfToInsert:
                                                  widget.onPickPdfToInsert,
                                              onPickPdfFilesToInsert:
                                                  widget.onPickPdfFilesToInsert,
                                              onExportPages:
                                                  widget.onExportPages,
                                              onSplitPages: widget.onSplitPages,
                                            )
                                          : const SizedBox.shrink(),
                                    ),
                            ),
                          ],
                        ),
                      ),
                    );

                    Widget tiles = ScrollConfiguration(
                      behavior: ScrollConfiguration.of(context)
                          .copyWith(scrollbars: false),
                      child: ReorderableListView.builder(
                        key: const ValueKey('pdf-thumbnail-list'),
                        scrollDirection: scrollAxis,
                        scrollController: _scroll,
                        buildDefaultDragHandles: false,
                        padding: horizontal
                            ? EdgeInsets.fromLTRB(
                                8,
                                horizontalTopPadding,
                                8,
                                horizontalBottomPadding,
                              )
                            : EdgeInsets.fromLTRB(
                                inset, 8, _extraRightPadding + inset, 8),
                        itemCount: controller.document.pageCount,
                        onReorderStart: (index) {
                          _suppressReorder = false;
                          _setDragOut(null);
                          _reorderDocument = controller.document;
                          setState(() => _reorderPage = index);
                        },
                        onReorderEnd: (_) {
                          final out = _dragOut;
                          if (!identical(
                              _reorderDocument, controller.document)) {
                            _suppressReorder = true;
                            _setDragOut(null);
                          } else if (out != null) {
                            _suppressReorder = true;
                            _setDragOut(null);
                            widget.fileDropController?.onPageDropOutside
                                ?.call(out);
                          }
                          _reorderDocument = null;
                          if (mounted) setState(() => _reorderPage = null);
                        },
                        proxyDecorator: (child, index, animation) {
                          final count = controller.isPageSelected(index)
                              ? controller.selectedPageCount
                              : 1;
                          return count > 1
                              ? _MultiPageDragProxy(count: count, child: child)
                              : child;
                        },
                        onReorderItem: (from, to) {
                          if (_suppressReorder) {
                            _suppressReorder = false;
                            return;
                          }
                          controller.movePage(from, to);
                        },
                        itemBuilder: (context, index) {
                          // a page the viewer's filter hides keeps its item
                          // - indices stay the document's - at no size
                          if (filtered && !_pageShown(index)) {
                            return SizedBox.shrink(
                                key: ValueKey('pdf-thumbnail-hidden-$index'));
                          }
                          Widget tile = _PageTile(
                            key: _tileKeys[index] ??= GlobalKey(),
                            controller: controller,
                            viewerController: widget.viewerController,
                            pageIndex: index,
                            pageColor: widget.pageColor,
                            showAnnotations: widget.showAnnotations,
                            hiddenAnnotationSubtypes:
                                widget.hiddenAnnotationSubtypes,
                            allowPageEditing: widget.allowPageEditing,
                            onExportPages: widget.onExportPages,
                            pageMenuActionsBuilder:
                                widget.pageMenuActionsBuilder,
                            pageThumbnailOverlayBuilder:
                                widget.pageThumbnailOverlayBuilder,
                            cache: _cache,
                            tileWidth: tileWidth,
                            renderWorker: widget.renderWorker,
                            scrollAxis: scrollAxis,
                            reversed: horizontal && rtl,
                            inRangePreview: rangePreview.contains(index),
                            showPasteIndicator: pasteInsertionPage == index,
                            dropEdge: _tileDropEdge(
                              dropIndex,
                              index,
                              pageCount,
                              scrollAxis,
                              reversed: horizontal && rtl,
                            ),
                            showPageActions: !pdfPanelControlsRevealOnHover() ||
                                _hoverPage == index,
                            onHover: (hovering) => _setHover(index, hovering),
                            onFocusPage: _focusPage,
                          );
                          if (horizontal) {
                            tile = SizedBox(width: tileWidth + 21, child: tile);
                            // spread groups: a gap in front of every spread
                            // but the first, so the pairs read as openings
                            if (layout.facing &&
                                !filtered &&
                                index > 0 &&
                                _spreadFirstPage(
                                        _spreadOf(index, layout.coverPage),
                                        layout.coverPage) ==
                                    index) {
                              tile = Padding(
                                padding: EdgeInsetsDirectional.only(
                                    start: _spreadGap),
                                child: tile,
                              );
                            }
                          }
                          if (_reorderPage != null &&
                              index != _reorderPage &&
                              controller.isPageSelected(_reorderPage!) &&
                              controller.isPageSelected(index)) {
                            tile = Opacity(
                              key: ValueKey(
                                  'pdf-thumbnail-reorder-companion-$index'),
                              opacity: 0.35,
                              child: tile,
                            );
                          }
                          // Without the drag listener no reorder can start.
                          return widget.allowPageEditing && !filtered
                              ? _ReorderDragStartListener(
                                  key: ValueKey(index),
                                  index: index,
                                  child: tile,
                                )
                              : KeyedSubtree(key: ValueKey(index), child: tile);
                        },
                      ),
                    );
                    if (spreadRows) {
                      tiles = _buildSpreadRows(
                        controller: controller,
                        inset: inset,
                        tileWidth: spreadTileWidth,
                        rangePreview: rangePreview,
                        pasteInsertionPage: pasteInsertionPage,
                        dropIndex: dropIndex,
                      );
                    }
                    // a reorder drag carried out of the window becomes a
                    // page drop into another one (see _trackDragOut). Always
                    // in the tree: the host may wire its callbacks after the
                    // strip mounts, and inserting a wrapper then would
                    // remount the list mid-drag.
                    tiles = Listener(
                      onPointerMove: _trackDragOut,
                      onPointerCancel: (_) {
                        _setDragOut(null);
                        _reorderDocument = null;
                        if (_reorderPage != null) {
                          setState(() => _reorderPage = null);
                        }
                      },
                      child: tiles,
                    );
                    if (horizontal) {
                      tiles = Stack(children: [
                        Positioned.fill(child: tiles),
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: horizontalGripBottom,
                          child: PdfScrollbar(
                            scroll: _scroll,
                            axis: Axis.horizontal,
                            thumbKey:
                                const ValueKey('pdf-thumbnail-scrollbar-thumb'),
                          ),
                        ),
                      ]);
                    }

                    final addPage = TextButton.icon(
                      key: const ValueKey('pdf-thumbnail-add-page'),
                      icon: const Icon(Icons.add, size: 16),
                      label: Text(pdfL10n(context).thumbAddPage),
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        textStyle: Theme.of(context).textTheme.labelMedium,
                      ),
                      onPressed: () => controller.addBlankPage(),
                    );

                    return Flex(
                      direction: scrollAxis,
                      children: [
                        if (horizontal) horizontalHeader else verticalHeader,
                        Expanded(child: tiles),
                        // a footer to append a blank page; only when the strip
                        // is editable (a read-only strip is purely navigational)
                        if (widget.allowPageEditing)
                          horizontal
                              ? SizedBox(
                                  width: 110,
                                  child: Padding(
                                    padding: EdgeInsets.only(
                                      top: horizontalGripTop,
                                      bottom: 8,
                                    ),
                                    child: Center(child: addPage),
                                  ),
                                )
                              : Padding(
                                  padding: EdgeInsets.fromLTRB(4 + inset, 2,
                                      _extraRightPadding + inset, 4),
                                  child: addPage,
                                ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        );
    // the same scrollbar the viewer paints, so every bar in the chrome
    // looks and behaves alike
    final scrollbar = PdfScrollbar(
      scroll: _scroll,
      axis: scrollAxis,
      thumbKey: const ValueKey('pdf-thumbnail-scrollbar-thumb'),
    );
    // an outline around the whole strip while a file drag hovers it, so the
    // panel reads as the drop target the per-tile marker is aiming into
    final dropOutline =
        widget.fileDropController?.indicatorIndexFor(_dropResolver) == null
            ? null
            : Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    key: const ValueKey('pdf-thumbnail-drop-outline'),
                    decoration: BoxDecoration(
                      border: Border.all(
                          color: Theme.of(context).colorScheme.primary,
                          width: 2),
                    ),
                  ),
                ),
              );

    // a bottom sheet spans the full width: the list fills it so a drag
    // anywhere in the sheet scrolls (not just over the narrow tile
    // column), the column stays centered via the list's own inset, and
    // the scrollbar pins to the sheet's right edge over the margin
    if (widget.bottomSheet) {
      return LayoutBuilder(builder: (context, constraints) {
        final inset = horizontal
            ? 0.0
            : math.max(0.0, (constraints.maxWidth - width) / 2);
        return Stack(children: [
          Positioned.fill(child: buildList(inset)),
          if (!horizontal)
            Positioned(top: 0, bottom: 0, right: 0, child: scrollbar),
          if (dropOutline != null) dropOutline,
        ]);
      });
    }

    return Stack(children: [
      Positioned.fill(child: buildList(0)),
      // stepped off the resize grip when the grip rides the same
      // (right) edge
      if (!horizontal)
        Positioned(
          top: 0,
          bottom: 0,
          right: geometry.scrollbarInset,
          child: scrollbar,
        ),
      if (dropOutline != null) dropOutline,
    ]);
  }

  /// A side-docked strip's spread mode: one row per spread of the facing
  /// layout, the left page left of the spine and the right page right of it
  /// (a lone cover on the right, an unpaired last page on the left), whatever
  /// the text direction - the same openings the viewer shows. Pages reorder
  /// one at a time through [_spreadReorderTarget].
  Widget _buildSpreadRows({
    required PdfEditingController controller,
    required double inset,
    required double tileWidth,
    required Set<int> rangePreview,
    required int? pasteInsertionPage,
    required int? dropIndex,
  }) {
    final layout = widget.pageLayout;
    final pageCount = controller.document.pageCount;
    final spreads = _spreadsOf(pageCount, coverPage: layout.coverPage);
    final cellWidth = tileWidth + 21;
    Widget cell(int index) {
      final mark = _spreadMark;
      return SizedBox(
        key: ValueKey('pdf-thumbnail-spread-cell-$index'),
        width: cellWidth,
        child: KeyedSubtree(
          key: _tileKeys[index] ??= GlobalKey(),
          child: _GridPageCell(
            controller: controller,
            viewerController: widget.viewerController,
            pageIndex: index,
            pageColor: widget.pageColor,
            showAnnotations: widget.showAnnotations,
            hiddenAnnotationSubtypes: widget.hiddenAnnotationSubtypes,
            allowPageEditing: widget.allowPageEditing,
            onExportPages: widget.onExportPages,
            pageMenuActionsBuilder: widget.pageMenuActionsBuilder,
            pageThumbnailOverlayBuilder: widget.pageThumbnailOverlayBuilder,
            cache: _cache,
            tileWidth: tileWidth,
            renderWorker: widget.renderWorker,
            // the strip's tap-to-jump, not the grid's double-click open
            activateOnTap: true,
            inRangePreview: rangePreview.contains(index),
            showPasteIndicator: pasteInsertionPage == index,
            dropEdge: mark != null
                ? (mark.page == index ? mark.edge : null)
                : _tileDropEdge(dropIndex, index, pageCount, Axis.horizontal),
            showPageActions:
                !pdfPanelControlsRevealOnHover() || _hoverPage == index,
            onHover: (hovering) => _setHover(index, hovering),
            onFocusPage: _focusPage,
            dimmed: _spreadDragPage != null &&
                index != _spreadDragPage &&
                controller.isPageSelected(_spreadDragPage!) &&
                controller.isPageSelected(index),
            onDragStarted: () => setState(() => _spreadDragPage = index),
            onDragEnded: () {
              if (!mounted) return;
              setState(() => _spreadDragPage = null);
              _endSpreadDrag();
            },
          ),
        ),
      );
    }

    return _spreadReorderTarget(ListView.builder(
      key: const ValueKey('pdf-thumbnail-spread-list'),
      controller: _scroll,
      padding: EdgeInsets.fromLTRB(inset, 8, _extraRightPadding + inset, 8),
      itemCount: spreads.length,
      itemBuilder: (context, slot) {
        final (first, last) = spreads[slot];
        final left = _isLeftSpreadPage(first, layout.coverPage) ? first : null;
        final right = last != first ? last : (left == null ? first : null);
        return Row(
          key: ValueKey('pdf-thumbnail-spread-$slot'),
          // a spread reads left to right, as on paper
          textDirection: TextDirection.ltr,
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            left == null ? SizedBox(width: cellWidth) : cell(left),
            right == null ? SizedBox(width: cellWidth) : cell(right),
          ],
        );
      },
    ));
  }
}

/// The bulk-action bar shown above the tiles when more than one page is
/// selected: rotate / export / delete the selection, and clear it. Shared
/// by the docked strip ([PdfThumbnailSidebar]) and the full-area grid
/// ([PdfThumbnailView]) so both expose the same controls and test keys.
class _PageSelectionBar extends StatelessWidget {
  const _PageSelectionBar({
    required this.controller,
    required this.allowPageEditing,
    required this.onExportPages,
    this.compact = false,
  });

  final PdfEditingController controller;
  final bool allowPageEditing;
  final void Function(Uint8List bytes)? onExportPages;

  /// A single-row layout (count + a horizontally-scrollable action group)
  /// that fits a fixed-height header slot - the docked strip swaps it in
  /// for the "Pages" header so a selection never reflows the tiles. The
  /// full-area grid leaves it false for the roomier two-row layout.
  final bool compact;

  /// A compact icon button - tight enough that several fit (and wrap)
  /// within the narrow strip.
  Widget _action({
    required String key,
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
  }) =>
      IconButton(
        key: ValueKey(key),
        icon: Icon(icon, size: 18),
        tooltip: tooltip,
        style: IconButton.styleFrom(
          padding: EdgeInsets.zero,
          minimumSize: const Size(32, 32),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.compact,
        ),
        onPressed: onPressed,
      );

  void _exportSelected() {
    final onExport = onExportPages;
    if (onExport == null) return;
    final bytes = controller.exportSelectedPages();
    if (bytes != null) onExport(bytes);
  }

  @override
  Widget build(BuildContext context) {
    final actions = <Widget>[
      if (allowPageEditing) ...[
        _action(
          key: 'pdf-thumbnail-rotate-selected-ccw',
          icon: Icons.rotate_left,
          tooltip: pdfL10n(context).thumbRotateSelectedLeft,
          onPressed: () => controller.rotateSelectedPages(-90),
        ),
        _action(
          key: 'pdf-thumbnail-rotate-selected-cw',
          icon: Icons.rotate_right,
          tooltip: pdfL10n(context).thumbRotateSelectedRight,
          onPressed: () => controller.rotateSelectedPages(90),
        ),
      ],
      if (allowPageEditing) ...[
        _action(
          key: 'pdf-thumbnail-copy-selected',
          icon: Icons.copy_outlined,
          tooltip: pdfL10n(context).thumbCopySelectedPages,
          onPressed: () => controller.copySelectedPages(),
        ),
        _action(
          key: 'pdf-thumbnail-cut-selected',
          icon: Icons.content_cut,
          tooltip: pdfL10n(context).thumbCutSelectedPages,
          onPressed: () => controller.cutSelectedPages(),
        ),
      ],
      if (onExportPages != null)
        _action(
          key: 'pdf-thumbnail-export-selected',
          icon: Icons.file_download_outlined,
          tooltip: pdfL10n(context).thumbExportSelectedPages,
          onPressed: _exportSelected,
        ),
      if (allowPageEditing)
        _action(
          key: 'pdf-thumbnail-delete-selected',
          icon: Icons.delete_outline,
          tooltip: pdfL10n(context).thumbDeleteSelectedPages,
          onPressed: () => controller.removeSelectedPages(),
        ),
      _action(
        key: 'pdf-thumbnail-clear-selection',
        icon: Icons.close,
        tooltip: pdfL10n(context).thumbClearSelection,
        onPressed: controller.clearPageSelection,
      ),
    ];
    final count = Text(
      pdfL10n(context).thumbSelectedCount(controller.selectedPageCount),
      style: Theme.of(context).textTheme.labelMedium,
      overflow: TextOverflow.ellipsis,
    );
    // the strip's fixed-height header slot: one row, the actions scrolling
    // horizontally so a narrow strip never overflows (and never reflows
    // the tiles when the bar swaps in for the "Pages" header)
    if (compact) {
      return Row(
        children: [
          Flexible(child: count),
          const SizedBox(width: 4),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(mainAxisSize: MainAxisSize.min, children: actions),
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        count,
        // a Wrap (not a Row) so the action buttons flow onto a second
        // line on the narrow strip instead of overflowing
        Wrap(children: actions),
      ],
    );
  }
}

/// Which edge of tile [index] carries the file-drop insertion marker for a
/// drag currently aimed at slot [dropIndex] (null: no drag over this
/// panel). The marker leads the tile the dropped pages would land before -
/// or trails the last tile when they'd go past the end - so it always
/// paints in the gap the pages will fill. [reversed] flips the horizontal
/// edges for a right-to-left grid.
PdfThumbnailDropEdge? _tileDropEdge(
  int? dropIndex,
  int index,
  int pageCount,
  Axis axis, {
  bool reversed = false,
}) {
  if (dropIndex == null) return null;
  final leading = axis == Axis.vertical
      ? PdfThumbnailDropEdge.top
      : (reversed ? PdfThumbnailDropEdge.right : PdfThumbnailDropEdge.left);
  final trailing = axis == Axis.vertical
      ? PdfThumbnailDropEdge.bottom
      : (reversed ? PdfThumbnailDropEdge.left : PdfThumbnailDropEdge.right);
  if (dropIndex == index) return leading;
  if (dropIndex >= pageCount && index == pageCount - 1) return trailing;
  return null;
}

/// The extra gap a horizontal strip leaves in front of each two-page spread
/// (see [PdfThumbnailSidebar.pageLayout]).
const double _spreadGap = 12;

/// The spread page [index] sits in under a facing layout: pages 1-2, 3-4, ...
/// pair up, or with [coverPage] page 1 stands alone and 2-3, 4-5, ... do.
/// Mirrors [PdfViewer]'s slots for [PdfPageLayout.facing].
int _spreadOf(int index, bool coverPage) =>
    coverPage ? (index + 1) ~/ 2 : index ~/ 2;

int _spreadFirstPage(int spread, bool coverPage) =>
    coverPage ? (spread == 0 ? 0 : 2 * spread - 1) : 2 * spread;

/// Whether page [index] sits left of the spine (a lone page keeps its side).
bool _isLeftSpreadPage(int index, bool coverPage) =>
    coverPage ? index.isOdd : index.isEven;

/// The page [delta] tiles on from [base] in a panel of [count] pages - over
/// the pages [viewer]'s page filter shows, so arrow keys never land on a page
/// the panel has no tile for. Stops at the last shown page in that direction.
int _steppedShownPage(
    PdfViewerController viewer, int base, int delta, int count) {
  if (!viewer.hasPageFilter || delta == 0) {
    return (base + delta).clamp(0, count - 1).toInt();
  }
  final step = delta.sign;
  var remaining = delta.abs();
  var target = base;
  for (var i = base + step; i >= 0 && i < count; i += step) {
    if (!viewer.isPageVisible(i)) continue;
    target = i;
    if (--remaining == 0) break;
  }
  return target;
}

/// Every spread of a [pageCount]-page facing layout, as (first, last) page
/// indices - equal for a page standing alone.
List<(int, int)> _spreadsOf(int pageCount, {required bool coverPage}) {
  if (pageCount <= 0) return const [];
  final count = coverPage ? 1 + pageCount ~/ 2 : (pageCount + 1) ~/ 2;
  return [
    for (var spread = 0; spread < count; spread++)
      (
        _spreadFirstPage(spread, coverPage),
        (coverPage && spread == 0)
            ? 0
            : math.min(_spreadFirstPage(spread, coverPage) + 1, pageCount - 1),
      ),
  ];
}

enum _PageAction { paste, insert, export, split }

const _densePopupMenuHeight = 34.0;

TextStyle? _densePopupTextStyle(BuildContext context, {Color? color}) =>
    Theme.of(context).textTheme.labelMedium?.copyWith(
          color: color,
          height: 1.1,
        );

/// The thumbnail strip's page-document actions: insert the pages of
/// another PDF (after the current page) and export a page range to a
/// standalone PDF. Both need the host for file I/O - [onPickPdfToInsert]
/// supplies the bytes to merge in, [onExportPages] receives the exported
/// bytes - so a menu item only appears when its callback is given.
class _PageActionsButton extends StatelessWidget {
  const _PageActionsButton({
    required this.controller,
    required this.viewerController,
    required this.allowPageEditing,
    this.onPickPdfToInsert,
    this.onPickPdfFilesToInsert,
    this.onExportPages,
    this.onSplitPages,
  });

  final PdfEditingController controller;
  final PdfViewerController viewerController;

  /// Whether structural page edits (paste, insert) are offered - a
  /// read-only strip drops them and keeps only Export.
  final bool allowPageEditing;
  final Future<Uint8List?> Function()? onPickPdfToInsert;
  final PdfPickInsertFiles? onPickPdfFilesToInsert;
  final void Function(Uint8List bytes)? onExportPages;

  /// Receives one standalone PDF per range from "Split PDF…". When null,
  /// that action is hidden. Outputs follow the user's range order.
  final void Function(List<Uint8List> documents)? onSplitPages;

  void _paste() {
    // paste the shared clipboard's pages after the current page, then
    // scroll there so the reader sees what landed
    final pastedAt = viewerController.currentPage + 1;
    if (controller.pastePages(at: pastedAt)) {
      unawaited(_jumpToInsertedPage(viewerController, pastedAt));
    }
  }

  Future<void> _insert(BuildContext context) async {
    final pickFiles = onPickPdfFilesToInsert;
    if (pickFiles != null) {
      final inserted = await pdfInsertPagesInteractively(
        context,
        controller: controller,
        pickFiles: pickFiles,
        currentPage: viewerController.currentPage,
      );
      if (inserted != null) {
        unawaited(_jumpToInsertedPage(viewerController, inserted.pages.first));
      }
      return;
    }
    final pick = onPickPdfToInsert;
    if (pick == null) return;
    // read everything off the context BEFORE the async gap
    final presenter = PdfEditorPresenter.of(context);
    final failedMessage = pdfL10n(context).thumbInsertFileFailed;
    final bytes = await pick();
    if (bytes == null) return;
    try {
      final insertedAt = viewerController.currentPage + 1;
      controller.insertPagesFromBytes(bytes, at: insertedAt);
      // The structural revision keeps the old reading position by default;
      // this explicit Insert action reveals the newly imported pages once the
      // rebuilt list has its new metrics.
      unawaited(_jumpToInsertedPage(viewerController, insertedAt));
    } catch (_) {
      // a non-PDF, corrupt, or password-protected file can't be opened -
      // tell the user rather than failing silently
      if (context.mounted) {
        presenter.notice(
            context,
            PdfEditorNotice(failedMessage,
                kind: PdfNoticeKind.error, replaceCurrent: false));
      }
    }
  }

  Future<void> _export(BuildContext context) async {
    final onExport = onExportPages;
    if (onExport == null) return;
    final range = await PdfEditorPresenter.of(context).pageRange(
      context,
      PdfPageRangeRequest(pageCount: controller.document.pageCount),
    );
    if (range == null) return;
    onExport(controller.exportPageRange(range.start, range.end));
  }

  Future<void> _split(BuildContext context) async {
    final onSplit = onSplitPages;
    if (onSplit == null) return;
    final document = controller.document;
    final ranges = await PdfEditorPresenter.of(context).splitRanges(
      context,
      PdfSplitRangesRequest(pageCount: document.pageCount),
    );
    if (ranges == null ||
        !context.mounted ||
        !identical(controller.document, document)) {
      return;
    }
    late final List<Uint8List> outputs;
    try {
      outputs = controller.exportPageRanges(ranges);
    } catch (_) {
      PdfEditorPresenter.of(context).notice(
          context,
          PdfEditorNotice(pdfL10n(context).splitFailed,
              kind: PdfNoticeKind.error,
              replaceCurrent: false,
              placement: PdfNoticePlacement.attached));
      return;
    }
    onSplit(outputs);
  }

  @override
  Widget build(BuildContext context) {
    final canPaste = allowPageEditing && controller.hasPageClipboard;
    final canInsert =
        onPickPdfToInsert != null || onPickPdfFilesToInsert != null;
    final canExport = onExportPages != null;
    return PopupMenuButton<_PageAction>(
      key: const ValueKey('pdf-thumbnail-page-actions'),
      tooltip: pdfL10n(context).thumbPageActions,
      icon: const Icon(Icons.file_copy_outlined, size: 18),
      style: const ButtonStyle(visualDensity: VisualDensity.compact),
      onSelected: (action) {
        switch (action) {
          case _PageAction.paste:
            _paste();
          case _PageAction.insert:
            _insert(context);
          case _PageAction.export:
            _export(context);
          case _PageAction.split:
            _split(context);
        }
      },
      itemBuilder: (context) => [
        if (canPaste)
          PopupMenuItem(
            key: const ValueKey('pdf-thumbnail-paste-pages'),
            value: _PageAction.paste,
            height: _densePopupMenuHeight,
            child: Text(
              pdfL10n(context)
                  .thumbPastePages(controller.pageClipboard.pageCount),
              style: _densePopupTextStyle(context),
            ),
          ),
        if (canInsert)
          PopupMenuItem(
            key: const ValueKey('pdf-thumbnail-insert-pdf'),
            value: _PageAction.insert,
            height: _densePopupMenuHeight,
            child: Text(pdfL10n(context).thumbInsertPdf,
                style: _densePopupTextStyle(context)),
          ),
        if (onSplitPages != null)
          PopupMenuItem(
            key: const ValueKey('pdf-thumbnail-split-pages'),
            value: _PageAction.split,
            height: _densePopupMenuHeight,
            child: Text(pdfL10n(context).splitTitle,
                style: _densePopupTextStyle(context)),
          ),
        if (canExport)
          PopupMenuItem(
            key: const ValueKey('pdf-thumbnail-export-pages'),
            value: _PageAction.export,
            height: _densePopupMenuHeight,
            child: Text(pdfL10n(context).thumbExportPagesEllipsis,
                style: _densePopupTextStyle(context)),
          ),
      ],
    );
  }
}

/// A dedicated, full-area page thumbnail grid - the same page controls
/// as [PdfThumbnailSidebar] (click to select a page, double-click to open it,
/// shift/⌘-click
/// multi-select with a bulk-action bar, per-tile rotate/delete, drag to
/// reorder, the page-actions menu, and the Add-page footer), laid out as
/// a reflowing grid whose tile size the header's size control changes.
/// Use it as a page-organizer view in place of the page viewer.
///
/// Unlike the strip, a plain click only selects the page. A double-click
/// scrolls the viewer to that page and fires [onOpenPage] (the host turns
/// the grid off to reveal the page). Shift/⌘ clicks only extend the
/// multi-selection, so a selection can be built without the view jumping.
///
/// The tiles reuse the strip's serialized, render-stamp-keyed thumbnail
/// cache, so an edit re-rasterizes only the pages it touched. The chosen
/// tile width persists via [PdfEditingPreferences.thumbnailViewTileWidth].
///
/// ```dart
/// PdfThumbnailView(
///   controller: editing,
///   viewerController: viewerController,
///   onOpenPage: (_) => setState(() => showGrid = false),
/// )
/// ```
class PdfThumbnailView extends StatefulWidget {
  const PdfThumbnailView({
    super.key,
    required this.controller,
    required this.viewerController,
    this.pageColor = const Color(0xFFFFFFFF),
    this.showAnnotations = true,
    this.hiddenAnnotationSubtypes = const {},
    this.allowPageEditing = true,
    this.onPickPdfToInsert,
    this.onPickPdfFilesToInsert,
    this.onExportPages,
    this.pageMenuActionsBuilder,
    this.pageThumbnailOverlayBuilder,
    this.onSplitPages,
    this.fileDropController,
    this.onOpenPage,
    this.renderWorker,
    this.rasterCache,
    this.minTileWidth = 96,
    this.maxTileWidth = 360,
    this.defaultTileWidth = 168,
  });

  final PdfEditingController controller;

  /// The viewer a tapped tile scrolls to (see [onOpenPage]).
  final PdfViewerController viewerController;

  /// Offloads tile interpretation to a background isolate - pass the same
  /// worker the viewer uses. See [PdfThumbnailSidebar.renderWorker].
  final PdfRenderWorker? renderWorker;

  /// Optional persistent on-disk thumbnail cache, bound to the open document.
  /// See [PdfThumbnailSidebar.rasterCache].
  final PdfRasterCache? rasterCache;

  /// The paper color thumbnails render on (match the viewer's).
  final Color pageColor;

  /// Whether thumbnails render their annotations (match the viewer's).
  final bool showAnnotations;

  /// Annotation subtypes thumbnails leave out - pass the viewer's
  /// [PdfViewer.hiddenAnnotationSubtypes] so they match the pages.
  final Set<String> hiddenAnnotationSubtypes;

  /// Whether pages can be reordered (drag), rotated, deleted, and added.
  /// False makes the grid a read-only page picker.
  final bool allowPageEditing;

  /// Picks a PDF to insert after the current page; null hides the
  /// "Insert PDF…" page-action. See [PdfThumbnailSidebar.onPickPdfToInsert].
  final Future<Uint8List?> Function()? onPickPdfToInsert;

  /// Picks PDFs for the multi-document insert dialog. See
  /// [PdfThumbnailSidebar.onPickPdfFilesToInsert].
  final PdfPickInsertFiles? onPickPdfFilesToInsert;

  /// Receives the bytes of an exported page range; null hides the
  /// "Export pages…" page-action and the selection bar's export.
  final void Function(Uint8List bytes)? onExportPages;

  /// Adds host entries to each page tile's right-click menu; see
  /// [PdfPageMenuActionsBuilder]. Null adds none.
  final PdfPageMenuActionsBuilder? pageMenuActionsBuilder;

  /// Adds host widgets over each page thumbnail, in both the sidebar strip
  /// and the grid view - status badges, counts, review marks. Called per
  /// tile with its page; see [PdfPageThumbnailOverlayBuilder]. Null adds none.
  final PdfPageThumbnailOverlayBuilder? pageThumbnailOverlayBuilder;

  /// Receives one standalone PDF per range from "Split PDF…". When null,
  /// that action is hidden. Outputs follow the user's range order.
  final void Function(List<Uint8List> documents)? onSplitPages;

  /// Lets a PDF dragged in from outside the app be dropped between two
  /// tiles, at the marked position in the page order. The host drives the
  /// controller from the platform's drag stream; the grid supplies the
  /// geometry. See [PdfThumbnailDropController].
  final PdfThumbnailDropController? fileDropController;

  /// Called after a double-click scrolls the viewer to [pageIndex]. Hosts
  /// that show the grid in place of the viewer turn it off here so the
  /// chosen page shows.
  final void Function(int pageIndex)? onOpenPage;

  /// Clamps for the tile-size control.
  final double minTileWidth;
  final double maxTileWidth;

  /// The tile width used until the size control (or a stored preference)
  /// sets one.
  final double defaultTileWidth;

  @override
  State<PdfThumbnailView> createState() => _PdfThumbnailViewState();
}

class _PdfThumbnailViewState extends State<PdfThumbnailView>
    with SingleTickerProviderStateMixin {
  final ScrollController _scroll = ScrollController();
  final FocusNode _focusNode = FocusNode(debugLabel: 'PdfThumbnailView');
  final Map<int, GlobalKey> _tileKeys = {};

  /// The session's shared thumbnail cache (and viewport-ordered render
  /// queue) - the same instance the docked strip uses.
  PdfThumbnailCache get _cache => widget.controller.thumbnailCache;

  PdfEditingPreferences get _preferences => widget.controller.preferences;

  /// The tile the mouse is over, tracked while Shift is held so the grid
  /// paints the same range preview as the thumbnail strip.
  int? _hoverPage;

  bool _shiftHeld = HardwareKeyboard.instance.isShiftPressed;
  int? _keyboardPage;
  int? _dragPage;

  /// Where the page being dragged inside the grid would land: the cell and
  /// edge carrying the insertion bar, plus the slot the drop moves it into.
  /// Null while no reorder drag hovers a gap that would change the order.
  ({int page, PdfThumbnailDropEdge edge, int slot})? _reorderMark;

  /// The scrolling area the reorder drag target covers - bounds the slot
  /// hit-test so a drag over the header or footer marks nothing.
  final GlobalKey _gridAreaKey = GlobalKey();

  /// The cells' [Wrap] - the frame the reorder animation measures in, and a
  /// context under the grid's [Scrollable] for the edge auto-scroller.
  final GlobalKey _wrapKey = GlobalKey();

  /// Scrolls the grid while a reorder drag hovers near its top or bottom
  /// edge, so a page can be carried past what fits on screen.
  EdgeDraggingAutoScroller? _autoScroller;

  /// The pointer of the reorder drag in flight (global), and the page it
  /// carries - kept so an auto-scroll step can re-aim the insertion bar
  /// while the pointer itself holds still.
  Offset? _dragPointer;
  int? _dragFrom;

  /// Slides every cell from where it was to where a reorder drop put it.
  late final AnimationController _reorderSlide = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  )..addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() => _reorderSlideFrom = const {});
      }
    });

  /// Each cell's starting offset (by its new index) for [_reorderSlide],
  /// relative to where it is laid out now. Empty when nothing is sliding.
  Map<int, Offset> _reorderSlideFrom = const {};

  /// This grid's hit-test, registered with
  /// [PdfThumbnailView.fileDropController] - a stable closure so attach and
  /// detach agree on identity (see the strip's copy).
  late final PdfThumbnailDropResolver _dropResolver = _dropIndexAt;

  Set<int> get _rangePreview => _shiftHeld && _hoverPage != null
      ? widget.controller.pageRangePreviewTo(_hoverPage!).toSet()
      : const {};

  double get _tileWidth =>
      (_preferences.thumbnailViewTileWidth ?? widget.defaultTileWidth)
          .clamp(widget.minTileWidth, widget.maxTileWidth);

  @override
  void initState() {
    super.initState();
    _preferences.addListener(_onPreferences);
    HardwareKeyboard.instance.addHandler(_onKeyEvent);
    // the grid builds every cell eagerly, so without a viewport focus every
    // page would compete equally; scroll position drives which render first
    _scroll.addListener(_onScroll);
    _attachDrop(widget.fileDropController);
    _visiblePages = widget.viewerController.visiblePages;
    widget.viewerController.addListener(_onViewerFilter);
  }

  /// The viewer's page filter the grid last built with - see
  /// [PdfViewerController.visiblePages].
  Set<int>? _visiblePages;

  /// Rebuilds when the viewer's page filter changes, and only then: viewer
  /// scrolling repaints the per-tile viewport indicators alone.
  void _onViewerFilter() {
    final pages = widget.viewerController.visiblePages;
    if (identical(pages, _visiblePages)) return;
    _visiblePages = pages;
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(PdfThumbnailView old) {
    super.didUpdateWidget(old);
    if (!identical(old.fileDropController, widget.fileDropController)) {
      _detachDrop(old.fileDropController);
      _attachDrop(widget.fileDropController);
    }
    if (!identical(old.viewerController, widget.viewerController)) {
      old.viewerController.removeListener(_onViewerFilter);
      widget.viewerController.addListener(_onViewerFilter);
      _visiblePages = widget.viewerController.visiblePages;
    }
    if (!identical(old.controller.preferences, _preferences)) {
      old.controller.preferences.removeListener(_onPreferences);
      _preferences.addListener(_onPreferences);
    }
    // a different edit session brings its own (empty) shared cache; withdraw
    // the warm prerender from the old one ([build] re-arms the new)
    if (!identical(old.controller, widget.controller)) {
      old.controller.thumbnailCache.clearWarm(this);
    }
  }

  @override
  void dispose() {
    _detachDrop(widget.fileDropController);
    widget.viewerController.removeListener(_onViewerFilter);
    _preferences.removeListener(_onPreferences);
    HardwareKeyboard.instance.removeHandler(_onKeyEvent);
    // the cache belongs to the session, not this grid - only withdraw its
    // background warm
    _cache.clearWarm(this);
    _autoScroller?.stopAutoScroll();
    _reorderSlide.dispose();
    _scroll.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _attachDrop(PdfThumbnailDropController? drop) {
    drop
      ?..attachPanel(_dropResolver)
      ..addListener(_onDropChanged);
  }

  void _detachDrop(PdfThumbnailDropController? drop) {
    drop
      ?..removeListener(_onDropChanged)
      ..detachPanel(_dropResolver);
  }

  void _onDropChanged() {
    if (mounted) setState(() {});
  }

  /// Where a PDF dropped at [globalPosition] would be inserted: the gap
  /// between the grid cells nearest the pointer, along the reading
  /// direction. Null when the point misses the grid or it is read-only.
  int? _dropIndexAt(Offset globalPosition) {
    if (!mounted || !widget.allowPageEditing) return null;
    return pdfThumbnailDropIndexAt(
      panelContext: context,
      tileKeys: _tileKeys,
      pageCount: widget.controller.document.pageCount,
      axis: Axis.horizontal,
      globalPosition: globalPosition,
      reversed: Directionality.of(context) == TextDirection.rtl,
    );
  }

  /// The insertion bar for a reorder drag of page [from] with the pointer at
  /// [globalPosition], or null when it misses the grid or the gap under it
  /// would leave the order unchanged (next to the dragged pages).
  ///
  /// Each gap is one drop point. Within a row the bar always goes on the
  /// leading edge of the page after the gap, which [_PageTile] paints
  /// centred in the gap, so it holds still while the pointer crosses from one
  /// page's half to the other's. Only where a row wraps does a gap have two
  /// ends on screen (the end of one row, the start of the next); there the
  /// bar goes on whichever end the pointer is nearer.
  ({int page, PdfThumbnailDropEdge edge, int slot})? _reorderMarkAt(
      int from, Offset globalPosition) {
    final controller = widget.controller;
    final pageCount = controller.document.pageCount;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final slot = pdfThumbnailDropIndexAt(
      panelContext: _gridAreaKey.currentContext,
      tileKeys: _tileKeys,
      pageCount: pageCount,
      axis: Axis.horizontal,
      globalPosition: globalPosition,
      reversed: rtl,
    );
    if (slot == null || !controller.pageSlotMoves(from, slot)) return null;
    final leading =
        rtl ? PdfThumbnailDropEdge.right : PdfThumbnailDropEdge.left;
    final trailing =
        rtl ? PdfThumbnailDropEdge.left : PdfThumbnailDropEdge.right;
    if (slot >= pageCount) {
      return (page: pageCount - 1, edge: trailing, slot: slot);
    }
    if (slot == 0) return (page: 0, edge: leading, slot: slot);
    final before = _tileRect(slot - 1);
    final after = _tileRect(slot);
    if (before == null ||
        after == null ||
        (before.top - after.top).abs() < 1 ||
        _distance(after, globalPosition) <= _distance(before, globalPosition)) {
      return (page: slot, edge: leading, slot: slot);
    }
    return (page: slot - 1, edge: trailing, slot: slot);
  }

  /// Cell [page]'s laid-out rect in global coordinates, or null while it has
  /// no render box.
  Rect? _tileRect(int page) {
    final box = _tileKeys[page]?.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  /// Squared distance from [point] to [rect] (zero inside it).
  static double _distance(Rect rect, Offset point) {
    final dx =
        math.max(0.0, math.max(rect.left - point.dx, point.dx - rect.right));
    final dy =
        math.max(0.0, math.max(rect.top - point.dy, point.dy - rect.bottom));
    return dx * dx + dy * dy;
  }

  void _updateReorderMark(int from, Offset globalPosition) {
    final mark = _reorderMarkAt(from, globalPosition);
    if (mark != _reorderMark) setState(() => _reorderMark = mark);
  }

  void _clearReorderMark() {
    if (_reorderMark != null && mounted) setState(() => _reorderMark = null);
  }

  /// How close to the grid's top or bottom edge a reorder drag starts
  /// scrolling it; the speed grows the deeper the pointer goes.
  static const double _autoScrollEdge = 48;

  void _reorderDragAt(int from, Offset globalPosition) {
    _dragFrom = from;
    _dragPointer = globalPosition;
    _updateReorderMark(from, globalPosition);
    _autoScrollFor(globalPosition);
  }

  void _endReorderDrag() {
    _autoScroller?.stopAutoScroll();
    _dragPointer = null;
    _dragFrom = null;
    _clearReorderMark();
  }

  /// Hands the auto-scroller a sliver around the pointer - it scrolls while
  /// any of that sliver lies outside the viewport, i.e. while the pointer
  /// is within [_autoScrollEdge] of the top or bottom.
  void _autoScrollFor(Offset globalPosition) {
    final wrapContext = _wrapKey.currentContext;
    final scrollable =
        wrapContext == null ? null : Scrollable.maybeOf(wrapContext);
    final viewport = scrollable?.context.findRenderObject();
    if (scrollable == null || viewport is! RenderBox || !viewport.hasSize) {
      return;
    }
    var scroller = _autoScroller;
    if (scroller == null || scroller.scrollable != scrollable) {
      scroller?.stopAutoScroll();
      scroller = _autoScroller = EdgeDraggingAutoScroller(
        scrollable,
        onScrollViewScrolled: _onAutoScrolled,
        velocityScalar: 50,
      );
    }
    // the auto-scroller asserts its target fits the viewport
    final reach = math.min(_autoScrollEdge, viewport.size.height / 2 - 1);
    if (reach <= 0) return;
    scroller.startAutoScrollIfNecessary(
        Rect.fromCenter(center: globalPosition, width: 1, height: reach * 2));
  }

  /// An auto-scroll step moved the cells under a still pointer: re-aim the
  /// insertion bar and keep scrolling while the pointer stays at the edge.
  void _onAutoScrolled() {
    final pointer = _dragPointer;
    final from = _dragFrom;
    if (!mounted || pointer == null || from == null) return;
    _updateReorderMark(from, pointer);
    _autoScrollFor(pointer);
  }

  /// Drops page [from] (with its selection) into the gap under [pointer] and
  /// slides every cell from where it was to where it lands - the carried
  /// pages from the drop point, the rest from their old cells.
  void _dropReorder(int from, Offset pointer) {
    final mark = _reorderMarkAt(from, pointer);
    _endReorderDrag();
    if (mark == null) return;
    final controller = widget.controller;
    final order = controller.pageSlotOrder(from, mark.slot);
    if (order == null) return;
    final starts =
        _slideStarts(order, controller.pagesMovingWith(from).toSet(), pointer);
    if (!controller.movePageToSlot(from, mark.slot)) return;
    if (starts.isEmpty) return;
    setState(() => _reorderSlideFrom = starts);
    _reorderSlide.forward(from: 0);
  }

  /// The offset each cell (by its index in [order], the new page order)
  /// starts its slide from, relative to the position the [Wrap] will lay it
  /// out at once [order] lands. Computed before the move, so the first frame
  /// of the new order already paints every cell where it was - no flash of
  /// the end state. Empty when a cell has no layout to measure.
  Map<int, Offset> _slideStarts(
      List<int> order, Set<int> carried, Offset pointer) {
    final wrap = _wrapKey.currentContext?.findRenderObject();
    if (wrap is! RenderBox || !wrap.hasSize) return const {};
    final old = <Rect>[];
    for (var i = 0; i < order.length; i++) {
      final box = _tileKeys[i]?.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.attached || !box.hasSize) return const {};
      // where the cell shows now, mid-slide included
      old.add((box.localToGlobal(Offset.zero, ancestor: wrap) & box.size)
          .shift(_slideOffset(i)));
    }
    final landing = _wrapPositions(
      [for (final index in order) old[index].size],
      wrap.size.width,
      rtl: Directionality.of(context) == TextDirection.rtl,
    );
    final drop = wrap.globalToLocal(pointer);
    return {
      for (var i = 0; i < order.length; i++)
        i: (carried.contains(order[i])
                ? drop - old[order[i]].size.center(Offset.zero)
                : old[order[i]].topLeft) -
            landing[i],
    };
  }

  /// Where the grid's [Wrap] (spacing and run spacing 12, start-aligned)
  /// places children of [sizes] across [width] - the layout a reorder will
  /// land in, predicted before the rebuild.
  static List<Offset> _wrapPositions(List<Size> sizes, double width,
      {bool rtl = false}) {
    const spacing = 12.0;
    final positions = <Offset>[];
    var x = 0.0;
    var y = 0.0;
    var runHeight = 0.0;
    for (var i = 0; i < sizes.length; i++) {
      final size = sizes[i];
      if (i > 0 && x + size.width > width) {
        y += runHeight + spacing;
        x = 0;
        runHeight = 0;
      }
      positions.add(Offset(rtl ? width - x - size.width : x, y));
      x += size.width + spacing;
      runHeight = math.max(runHeight, size.height);
    }
    return positions;
  }

  /// Cell [index]'s current slide offset (zero when nothing is sliding).
  Offset _slideOffset(int index) {
    final from = _reorderSlideFrom[index];
    if (from == null) return Offset.zero;
    return from * (1 - Curves.easeOutCubic.transform(_reorderSlide.value));
  }

  /// Wraps the grid's scrolling area in the reorder drop target: the whole
  /// area accepts a dragged cell - gaps between cells included - and the
  /// insertion bar ([_reorderMark]) shows where it will land.
  Widget _reorderTarget(Widget child) {
    if (!widget.allowPageEditing) return child;
    return DragTarget<int>(
      key: _gridAreaKey,
      onWillAcceptWithDetails: (details) {
        _reorderDragAt(details.data, details.offset);
        return true;
      },
      // the drag feedback is anchored on the pointer, so its offset is
      // where the pointer is
      onMove: (details) => _reorderDragAt(details.data, details.offset),
      onLeave: (_) => _endReorderDrag(),
      onAcceptWithDetails: (details) =>
          _dropReorder(details.data, details.offset),
      builder: (context, candidate, rejected) => child,
    );
  }

  void _onPreferences() {
    if (mounted) setState(() {});
  }

  /// The gate the shared cache's background warm consults: true while the
  /// viewer still has foreground page work in flight. See
  /// [PdfThumbnailCache.bindForegroundGate].
  bool _viewerRenderBusy() => widget.viewerController.isPageRenderBusy;

  /// Pushes the grid's scroll position into the shared cache as the render
  /// focus, so the rows on screen render before the rest of the document and
  /// scrolling re-prioritizes toward what just came into view.
  void _onScroll() {
    if (!_scroll.hasClients) return;
    _cache.focus = _thumbnailFocusFromScroll(
        _scroll, widget.controller.document.pageCount);
  }

  bool _onKeyEvent(KeyEvent event) {
    final shift = HardwareKeyboard.instance.isShiftPressed;
    if (shift != _shiftHeld && mounted) setState(() => _shiftHeld = shift);
    return false;
  }

  void _setHover(int index, bool hovering) {
    final next = hovering ? index : (_hoverPage == index ? null : _hoverPage);
    if (next == _hoverPage) return;
    _hoverPage = next;
    if ((_shiftHeld || pdfPanelControlsRevealOnHover()) && mounted) {
      setState(() {});
    }
  }

  void _focusPage(int index) {
    _keyboardPage = index;
    _focusNode.requestFocus();
  }

  int _keyboardBase() {
    final selected = widget.controller.selectedPages;
    final count = widget.controller.document.pageCount;
    final base = _keyboardPage ??
        (selected.isNotEmpty
            ? selected.last
            : widget.viewerController.currentPage);
    return base.clamp(0, math.max(0, count - 1)).toInt();
  }

  void _moveKeyboardSelection(int delta) {
    final count = widget.controller.document.pageCount;
    if (count == 0) return;
    final target = _steppedShownPage(
        widget.viewerController, _keyboardBase(), delta, count);
    _focusPage(target);
    if (HardwareKeyboard.instance.isShiftPressed) {
      widget.controller.selectPageRange(target);
    } else {
      widget.controller.selectPage(target);
    }
    _cache.focus = target;
    _revealPage(target);
  }

  /// The pages a copy/cut shortcut acts on: the grid's selection, or the
  /// keyboard/current page when nothing is selected.
  List<int> _clipboardTargets() {
    final selected = widget.controller.selectedPages;
    if (selected.isNotEmpty) return selected;
    if (widget.controller.document.pageCount == 0) return const [];
    return [_keyboardBase()];
  }

  void _copyPages() => widget.controller.copyPages(_clipboardTargets());

  void _cutPages() => widget.controller.cutPages(_clipboardTargets());

  /// The page a paste would drop the clipboard's pages after while the mouse
  /// hovers the grid: the cell under the cursor, once the shared page
  /// clipboard holds something. Null when nothing is copied, no cell is
  /// hovered, or the platform has no reliable hover (touch). Drives both the
  /// cell's insertion indicator and where [_pastePages] lands - the strip's
  /// rule, see [_PdfThumbnailSidebarState._pasteInsertionPage].
  int? get _pasteInsertionPage => widget.allowPageEditing &&
          widget.controller.hasPageClipboard &&
          _hoverPage != null &&
          pdfPanelControlsRevealOnHover()
      ? _hoverPage
      : null;

  /// Pastes the shared clipboard's pages after the selection (or the
  /// keyboard/current page) and reveals where they landed. A live hover over
  /// the grid - the case the insertion indicator marks - aims the paste at
  /// the hovered cell instead, so ⌘/Ctrl+V drops the pages where the mark
  /// shows.
  void _pastePages() {
    final selected = widget.controller.selectedPages;
    final base = _pasteInsertionPage ??
        (selected.isNotEmpty ? selected.last : _keyboardBase());
    final at = base + 1;
    if (!widget.controller.pastePages(at: at)) return;
    _focusPage(at);
    _revealPage(at);
  }

  /// Deletes the grid's selection, or the keyboard/current page when
  /// nothing is selected - the last remaining page is kept either way.
  void _deletePages() {
    if (widget.controller.hasPageSelection) {
      widget.controller.removeSelectedPages();
    } else if (widget.controller.document.pageCount > 0) {
      widget.controller.removePage(_keyboardBase());
    }
  }

  Map<ShortcutActivator, VoidCallback> _keyboardShortcuts(int columns) => {
        const SingleActivator(LogicalKeyboardKey.keyA, meta: true):
            widget.controller.selectAllPages,
        const SingleActivator(LogicalKeyboardKey.keyA, control: true):
            widget.controller.selectAllPages,
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _moveKeyboardSelection(-1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _moveKeyboardSelection(1),
        SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            _moveKeyboardSelection(-columns),
        SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            _moveKeyboardSelection(columns),
        const SingleActivator(LogicalKeyboardKey.arrowLeft, shift: true): () =>
            _moveKeyboardSelection(-1),
        const SingleActivator(LogicalKeyboardKey.arrowRight, shift: true): () =>
            _moveKeyboardSelection(1),
        SingleActivator(LogicalKeyboardKey.arrowUp, shift: true): () =>
            _moveKeyboardSelection(-columns),
        SingleActivator(LogicalKeyboardKey.arrowDown, shift: true): () =>
            _moveKeyboardSelection(columns),
        if (widget.allowPageEditing) ...{
          const SingleActivator(LogicalKeyboardKey.keyC, meta: true):
              _copyPages,
          const SingleActivator(LogicalKeyboardKey.keyC, control: true):
              _copyPages,
          const SingleActivator(LogicalKeyboardKey.keyX, meta: true): _cutPages,
          const SingleActivator(LogicalKeyboardKey.keyX, control: true):
              _cutPages,
          const SingleActivator(LogicalKeyboardKey.keyV, meta: true):
              _pastePages,
          const SingleActivator(LogicalKeyboardKey.keyV, control: true):
              _pastePages,
          const SingleActivator(LogicalKeyboardKey.delete): _deletePages,
          const SingleActivator(LogicalKeyboardKey.backspace): _deletePages,
          ..._undoShortcuts(widget.controller),
        },
      };

  void _revealPage(int index) {
    final context = _tileKeys[index]?.currentContext;
    if (context == null) return;
    for (final policy in const [
      ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      ScrollPositionAlignmentPolicy.keepVisibleAtStart,
    ]) {
      unawaited(Scrollable.ensureVisible(context,
          alignmentPolicy: policy,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic));
    }
  }

  /// Renders one page's thumbnail straight into the shared cache - the idle
  /// background fill (see [PdfThumbnailCache.setWarm]). Lower worker priority
  /// and no UI-thread fallback, so a visible tile always preempts it.
  Future<void> _warmRender(int index, int pixelWidth) async {
    final controller = widget.controller;
    if (index >= controller.document.pageCount) return;
    final cache = _cache;
    final key = thumbnailKey(
        controller, index, widget.pageColor, widget.showAnnotations, pixelWidth,
        hiddenAnnotationSubtypes: widget.hiddenAnnotationSubtypes);
    if (cache.contains(key)) return;
    final image = await rasterizeThumbnail(
      controller: controller,
      pageIndex: index,
      pageColor: widget.pageColor,
      annotations: widget.showAnnotations,
      hiddenAnnotationSubtypes: widget.hiddenAnnotationSubtypes,
      pixelWidth: pixelWidth,
      worker: widget.renderWorker,
      priority: 3,
      skipIfWorkerDeclines: true,
      deferUiWork: _viewerRenderBusy,
      reason: 'warm',
      disk: controller.pageMatchesOpenedFile(index) ? cache.disk : null,
      previews: widget.viewerController.pagePreviewCache,
    );
    if (image == null) return;
    PdfThumbnailSidebar.debugRasterizations++;
    cache.put(key, image);
  }

  void _openPage(int index) {
    unawaited(widget.viewerController.jumpToPage(index));
    widget.onOpenPage?.call(index);
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final tileWidth = _tileWidth;
    // persist thumbnails to disk (bound to this document) so a re-opened grid
    // loads already-rendered pages instead of re-interpreting them
    _cache.disk = widget.rasterCache;
    // (re)arm the idle background prerender of every page at the cell's
    // thumbnail resolution (the tile pads ~21px around the thumbnail). A
    // paced loop that yields to every visible cell, so it never delays one.
    final pixelWidth = _thumbnailBucket(
        (tileWidth - 21) * MediaQuery.devicePixelRatioOf(context));
    // see the strip's copy: the warm stands down while the viewer renders
    _cache.bindForegroundGate(
        widget.viewerController.pageRenderActivity, _viewerRenderBusy);
    if (pdfShouldWarmThumbnails(controller.document.pageCount)) {
      _cache.setWarm(
        this,
        controller.document.pageCount,
        '$pixelWidth|${widget.pageColor.toARGB32()}|${widget.showAnnotations}'
        '|${hiddenAnnotationSubtypesKey(widget.hiddenAnnotationSubtypes)}',
        (index) => _warmRender(index, pixelWidth),
      );
    } else {
      _cache.clearWarm(this);
      _cache.bindForegroundGate(
          widget.viewerController.pageRenderActivity, _viewerRenderBusy);
    }
    // the scrollbar overlays the grid's right edge; keep content clear of it
    const barClearance = PdfScrollbar.hitExtent;
    return LayoutBuilder(builder: (context, constraints) {
      final gridWidth = math.max(0, constraints.maxWidth - 24 - barClearance);
      final columns =
          math.max(1, ((gridWidth + 12) / (tileWidth + 12)).floor());
      // opaque so the grid eats every pointer in its area - a host overlays it
      // over the live viewer, and a tap in a header/inter-tile gap must not
      // fall through to the page underneath
      return CallbackShortcuts(
        bindings: _keyboardShortcuts(columns),
        child: Focus(
          focusNode: _focusNode,
          autofocus: true,
          child: Listener(
            behavior: HitTestBehavior.opaque,
            child: Material(
              color: Theme.of(context).colorScheme.surfaceContainerLow,
              // only document changes rebuild the grid - viewer scrolling
              // repaints the per-tile viewport indicators alone
              child: ListenableBuilder(
                listenable: controller,
                builder: (context, _) {
                  final rangePreview = _rangePreview;
                  // the cell a paste would land after while the mouse hovers
                  // - computed inside the controller's builder so filling/
                  // clearing the clipboard re-evaluates it (see the strip)
                  final pasteInsertionPage = _pasteInsertionPage;
                  // the slot an external PDF being dragged over the grid
                  // would drop into - marked on the leading edge of the
                  // cell its pages would land before
                  final dropIndex = widget.fileDropController
                      ?.indicatorIndexFor(_dropResolver);
                  final rtl = Directionality.of(context) == TextDirection.rtl;
                  // the pages the viewer's filter hides have no cell
                  final filtered = widget.viewerController.hasPageFilter;
                  return Column(
                    children: [
                      // header: title, the tile-size control, and the page-actions menu
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                            12, 6, 4 + barClearance, 4),
                        child: Row(children: [
                          Expanded(
                            child: controller.selectedPageCount > 1
                                ? _PageSelectionBar(
                                    controller: controller,
                                    allowPageEditing: widget.allowPageEditing,
                                    onExportPages: widget.onExportPages,
                                    compact: true,
                                  )
                                : Text(pdfL10n(context).thumbPages,
                                    style:
                                        Theme.of(context).textTheme.titleSmall,
                                    overflow: TextOverflow.ellipsis),
                          ),
                          const SizedBox(width: 8),
                          _ThumbnailSizeControl(
                            value: tileWidth,
                            min: widget.minTileWidth,
                            max: widget.maxTileWidth,
                            onChanged: (value) =>
                                _preferences.thumbnailViewTileWidth = value,
                          ),
                          if (widget.onPickPdfToInsert != null ||
                              widget.onPickPdfFilesToInsert != null ||
                              widget.onExportPages != null ||
                              widget.onSplitPages != null ||
                              (widget.allowPageEditing &&
                                  controller.hasPageClipboard))
                            _PageActionsButton(
                              controller: controller,
                              viewerController: widget.viewerController,
                              allowPageEditing: widget.allowPageEditing,
                              onPickPdfToInsert: widget.onPickPdfToInsert,
                              onPickPdfFilesToInsert:
                                  widget.onPickPdfFilesToInsert,
                              onExportPages: widget.onExportPages,
                              onSplitPages: widget.onSplitPages,
                            ),
                        ]),
                      ),
                      const Divider(height: 1),
                      Expanded(
                        child: Stack(children: [
                          Positioned.fill(
                            child: _reorderTarget(ScrollConfiguration(
                              // replaced by the viewer-style bar below
                              behavior: ScrollConfiguration.of(context)
                                  .copyWith(scrollbars: false),
                              child: SingleChildScrollView(
                                controller: _scroll,
                                padding: const EdgeInsets.fromLTRB(
                                    12, 12, 12 + barClearance, 12),
                                child: Wrap(
                                  key: _wrapKey,
                                  spacing: 12,
                                  runSpacing: 12,
                                  children: [
                                    for (var i = 0;
                                        i < controller.document.pageCount;
                                        i++)
                                      // the viewer's page filter hides a
                                      // page here too
                                      if (!filtered ||
                                          widget.viewerController
                                              .isPageVisible(i))
                                        KeyedSubtree(
                                          key: _tileKeys[i] ??= GlobalKey(),
                                          // always present (offset zero at
                                          // rest) so a slide starting never
                                          // remounts the cell
                                          child: AnimatedBuilder(
                                            animation: _reorderSlide,
                                            builder: (context, child) =>
                                                Transform.translate(
                                              offset: _slideOffset(i),
                                              child: child,
                                            ),
                                            child: SizedBox(
                                              key: ValueKey(
                                                  'pdf-thumbnail-grid-cell-$i'),
                                              width: tileWidth,
                                              child: _GridPageCell(
                                                controller: controller,
                                                viewerController:
                                                    widget.viewerController,
                                                pageIndex: i,
                                                pageColor: widget.pageColor,
                                                showAnnotations:
                                                    widget.showAnnotations,
                                                hiddenAnnotationSubtypes: widget
                                                    .hiddenAnnotationSubtypes,
                                                allowPageEditing:
                                                    widget.allowPageEditing,
                                                onExportPages:
                                                    widget.onExportPages,
                                                pageMenuActionsBuilder: widget
                                                    .pageMenuActionsBuilder,
                                                pageThumbnailOverlayBuilder: widget
                                                    .pageThumbnailOverlayBuilder,
                                                cache: _cache,
                                                // the tile pads ~21px around the thumbnail
                                                tileWidth: tileWidth - 21,
                                                renderWorker:
                                                    widget.renderWorker,
                                                onActivatePage: _openPage,
                                                reorderable: !filtered,
                                                inRangePreview:
                                                    rangePreview.contains(i),
                                                showPasteIndicator:
                                                    pasteInsertionPage == i,
                                                reversed: rtl,
                                                dropEdge: _reorderMark != null
                                                    ? (_reorderMark!.page == i
                                                        ? _reorderMark!.edge
                                                        : null)
                                                    : _tileDropEdge(
                                                        dropIndex,
                                                        i,
                                                        controller
                                                            .document.pageCount,
                                                        Axis.horizontal,
                                                        reversed: rtl,
                                                      ),
                                                showPageActions:
                                                    !pdfPanelControlsRevealOnHover() ||
                                                        _hoverPage == i,
                                                onHover: (hovering) =>
                                                    _setHover(i, hovering),
                                                onFocusPage: _focusPage,
                                                dimmed: _dragPage != null &&
                                                    i != _dragPage &&
                                                    controller.isPageSelected(
                                                        _dragPage!) &&
                                                    controller
                                                        .isPageSelected(i),
                                                onDragStarted: () => setState(
                                                    () => _dragPage = i),
                                                onDragEnded: () {
                                                  if (mounted) {
                                                    setState(
                                                        () => _dragPage = null);
                                                    _endReorderDrag();
                                                  }
                                                },
                                              ),
                                            ),
                                          ),
                                        ),
                                  ],
                                ),
                              ),
                            )),
                          ),
                          Positioned(
                            top: 0,
                            bottom: 0,
                            right: 0,
                            child: PdfScrollbar(
                              scroll: _scroll,
                              thumbKey: const ValueKey(
                                  'pdf-thumbnail-view-scrollbar-thumb'),
                            ),
                          ),
                          // the grid reads as the drop target while a file
                          // drag hovers it
                          if (dropIndex != null)
                            Positioned.fill(
                              child: IgnorePointer(
                                child: DecoratedBox(
                                  key: const ValueKey(
                                      'pdf-thumbnail-view-drop-outline'),
                                  decoration: BoxDecoration(
                                    border: Border.all(
                                      color:
                                          Theme.of(context).colorScheme.primary,
                                      width: 2,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ]),
                      ),
                      // a footer to append a blank page; editable grids only
                      if (widget.allowPageEditing)
                        Padding(
                          padding: const EdgeInsets.all(4),
                          child: TextButton.icon(
                            key: const ValueKey('pdf-thumbnail-view-add-page'),
                            icon: const Icon(Icons.add, size: 18),
                            label: Text(pdfL10n(context).thumbAddPage),
                            onPressed: () => controller.addBlankPage(),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      );
    });
  }
}

/// The header slider that sets the grid's tile width, flanked by small/
/// large thumbnail glyphs.
class _ThumbnailSizeControl extends StatelessWidget {
  const _ThumbnailSizeControl({
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.photo_size_select_small, size: 18, color: color),
        SizedBox(
          width: 120,
          child: Slider(
            key: const ValueKey('pdf-thumbnail-view-size'),
            value: value.clamp(min, max),
            min: min,
            max: max,
            onChanged: onChanged,
          ),
        ),
        Icon(Icons.photo_size_select_large, size: 22, color: color),
      ],
    );
  }
}

/// One cell of the thumbnail grid: a [_PageTile] wrapped for drag-to-
/// reorder. A mouse picks a tile up immediately (it hovers first, so the
/// cell knows a pointer is present); touch and stylus need a long press,
/// so a finger drag still scrolls the grid. The grid is the drop target:
/// an insertion bar marks the gap nearest the pointer and the drop moves
/// the page into it ([PdfEditingController.movePageToSlot]); if that page
/// is part of a multi-page selection, the entire selection moves together.
/// With [allowPageEditing] off the cell is the bare tile - read-only grids
/// only navigate.
class _GridPageCell extends StatefulWidget {
  const _GridPageCell({
    required this.controller,
    required this.viewerController,
    required this.pageIndex,
    required this.pageColor,
    required this.showAnnotations,
    required this.hiddenAnnotationSubtypes,
    required this.allowPageEditing,
    required this.onExportPages,
    this.pageMenuActionsBuilder,
    this.pageThumbnailOverlayBuilder,
    required this.cache,
    required this.tileWidth,
    required this.renderWorker,
    this.onActivatePage,
    this.activateOnTap = false,
    this.reorderable = true,
    required this.dimmed,
    required this.onDragStarted,
    required this.onDragEnded,
    this.inRangePreview = false,
    this.showPasteIndicator = false,
    this.reversed = false,
    this.dropEdge,
    this.showPageActions = true,
    this.onHover,
    this.onFocusPage,
  });

  final PdfEditingController controller;
  final PdfViewerController viewerController;
  final int pageIndex;
  final Color pageColor;
  final bool showAnnotations;

  /// Annotation subtypes thumbnails leave out - pass the viewer's
  /// [PdfViewer.hiddenAnnotationSubtypes] so they match the pages.
  final Set<String> hiddenAnnotationSubtypes;
  final bool allowPageEditing;
  final void Function(Uint8List bytes)? onExportPages;

  /// Adds host entries to each page tile's right-click menu; see
  /// [PdfPageMenuActionsBuilder]. Null adds none.
  final PdfPageMenuActionsBuilder? pageMenuActionsBuilder;

  /// Adds host widgets over each page thumbnail, in both the sidebar strip
  /// and the grid view - status badges, counts, review marks. Called per
  /// tile with its page; see [PdfPageThumbnailOverlayBuilder]. Null adds none.
  final PdfPageThumbnailOverlayBuilder? pageThumbnailOverlayBuilder;
  final PdfThumbnailCache cache;
  final double tileWidth;
  final PdfRenderWorker? renderWorker;

  /// See [_PageTile.onActivatePage] / [_PageTile.activateOnTap]: the grid
  /// opens a page on double-click; the strip's spread rows keep tap-to-jump.
  final void Function(int pageIndex)? onActivatePage;
  final bool activateOnTap;

  /// Whether the cell can be dragged to reorder (with [allowPageEditing]).
  /// Off while the viewer's page filter hides pages: a drop between two shown
  /// pages could not say where among the hidden ones the page belongs.
  final bool reorderable;
  final bool dimmed;
  final VoidCallback onDragStarted;
  final VoidCallback onDragEnded;
  final bool inRangePreview;

  /// Whether to mark this cell as the one a paste would land after: a bar
  /// along its reading-order end, the gap the pasted pages fill. See
  /// [_PageTile.showPasteIndicator].
  final bool showPasteIndicator;

  /// Whether the grid flows right-to-left, which puts the paste mark on
  /// the cell's left edge.
  final bool reversed;

  /// The edge carrying the file-drop insertion marker, if this cell is the
  /// one the hovering drag would insert against. See [_PageTile.dropEdge].
  final PdfThumbnailDropEdge? dropEdge;
  final bool showPageActions;
  final void Function(bool hovering)? onHover;
  final void Function(int pageIndex)? onFocusPage;

  @override
  State<_GridPageCell> createState() => _GridPageCellState();
}

class _GridPageCellState extends State<_GridPageCell> {
  // hovering with a mouse switches the cell to an immediate drag; touch
  // never hovers, so it falls through to the long-press recognizer and a
  // finger drag still scrolls the grid.
  bool _hasMouse = false;

  Widget _tile() => _PageTile(
        controller: widget.controller,
        viewerController: widget.viewerController,
        pageIndex: widget.pageIndex,
        pageColor: widget.pageColor,
        showAnnotations: widget.showAnnotations,
        hiddenAnnotationSubtypes: widget.hiddenAnnotationSubtypes,
        allowPageEditing: widget.allowPageEditing,
        onExportPages: widget.onExportPages,
        pageMenuActionsBuilder: widget.pageMenuActionsBuilder,
        pageThumbnailOverlayBuilder: widget.pageThumbnailOverlayBuilder,
        cache: widget.cache,
        tileWidth: widget.tileWidth,
        renderWorker: widget.renderWorker,
        onActivatePage: widget.onActivatePage,
        activateOnTap: widget.activateOnTap,
        inRangePreview: widget.inRangePreview,
        // the grid flows like a horizontal strip, so the paste mark trails
        // the cell at its reading-order end
        scrollAxis: Axis.horizontal,
        reversed: widget.reversed,
        showPasteIndicator: widget.showPasteIndicator,
        dropEdge: widget.dropEdge,
        // half the grid's 12px spacing: the marker sits mid-gap
        dropMarkerOutset: 6,
        showPageActions: widget.showPageActions,
        onHover: widget.onHover,
        onFocusPage: widget.onFocusPage,
      );

  @override
  Widget build(BuildContext context) {
    final tile = _tile();
    if (!widget.allowPageEditing || !widget.reorderable) return tile;

    final draggable = AnimatedOpacity(
      key: ValueKey('pdf-thumbnail-grid-reorder-companion-${widget.pageIndex}'),
      opacity: widget.dimmed ? 0.35 : 1,
      duration: const Duration(milliseconds: 120),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hasMouse = true),
        onExit: (_) => setState(() => _hasMouse = false),
        child: _draggable(tile),
      ),
    );
    // the drop target is the whole grid (see
    // _PdfThumbnailViewState._reorderTarget), so a cell dropped into the gap
    // between two others lands there, marked by an insertion bar
    return draggable;
  }

  Widget _draggable(Widget tile) {
    final selectedCount = widget.controller.isPageSelected(widget.pageIndex)
        ? widget.controller.selectedPageCount
        : 0;
    final feedback = _DragFeedback(
      label: selectedCount > 1
          ? _dragPageCountLabel(context, selectedCount)
          : pdfL10n(context).thumbPageNumber(widget.pageIndex + 1),
      width: widget.tileWidth,
    );
    // dim the page being dragged in place, leaving a gap-marker
    final placeholder = Opacity(opacity: 0.3, child: tile);
    return _hasMouse
        ? Draggable<int>(
            data: widget.pageIndex,
            onDragStarted: widget.onDragStarted,
            onDragEnd: (_) => widget.onDragEnded(),
            dragAnchorStrategy: pointerDragAnchorStrategy,
            feedback: feedback,
            childWhenDragging: placeholder,
            child: tile,
          )
        : LongPressDraggable<int>(
            data: widget.pageIndex,
            onDragStarted: widget.onDragStarted,
            onDragEnd: (_) => widget.onDragEnded(),
            dragAnchorStrategy: pointerDragAnchorStrategy,
            feedback: feedback,
            childWhenDragging: placeholder,
            child: tile,
          );
  }
}

String _dragPageCountLabel(BuildContext context, int count) =>
    '$count ${pdfL10n(context).thumbPages.toLowerCase()}';

/// Marks the reorder proxy as representing every selected page rather than
/// only the thumbnail under the pointer.
class _MultiPageDragProxy extends StatelessWidget {
  const _MultiPageDragProxy({required this.count, required this.child});

  final int count;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
        clipBehavior: Clip.none,
        children: [
          child,
          Positioned(
            top: 8,
            right: 8,
            child: Material(
              key: const ValueKey('pdf-thumbnail-reorder-count'),
              color: Theme.of(context).colorScheme.primary,
              borderRadius: BorderRadius.circular(16),
              elevation: 3,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                child: Text(
                  _dragPageCountLabel(context, count),
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ],
      );
}

/// The little card that rides the cursor while a grid tile is dragged.
class _DragFeedback extends StatelessWidget {
  const _DragFeedback({required this.label, required this.width});

  final String label;
  final double width;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: Colors.transparent,
      child: Container(
        width: (width * 0.8).clamp(120.0, 260.0),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: scheme.primary, width: 1.5),
          boxShadow: const [
            BoxShadow(
                color: Colors.black26, blurRadius: 8, offset: Offset(0, 4)),
          ],
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.description_outlined, size: 18, color: scheme.primary),
          const SizedBox(width: 8),
          Flexible(
            child: Text(label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: scheme.onSurface)),
          ),
        ]),
      ),
    );
  }
}

/// ⌘/Ctrl+Z undo and ⌘/Ctrl+Shift+Z / Ctrl+Y redo for a thumbnail panel.
/// The viewer binds the same keys, but only while it holds focus - a
/// panel that just pasted, cut, or deleted pages keeps the focus itself,
/// so without these the edit it made couldn't be taken back from the
/// keyboard.
Map<ShortcutActivator, VoidCallback> _undoShortcuts(
        PdfEditingController controller) =>
    {
      const SingleActivator(LogicalKeyboardKey.keyZ, meta: true):
          controller.undo,
      const SingleActivator(LogicalKeyboardKey.keyZ, control: true):
          controller.undo,
      const SingleActivator(LogicalKeyboardKey.keyZ, meta: true, shift: true):
          controller.redo,
      const SingleActivator(LogicalKeyboardKey.keyZ,
          control: true, shift: true): controller.redo,
      const SingleActivator(LogicalKeyboardKey.keyY, control: true):
          controller.redo,
    };

/// Starts a tile drag immediately for mouse pointers (the desktop
/// expectation - a mouse drag never means scrolling) but only after a
/// long press for touch and stylus, so finger drags still scroll the
/// list. Plain taps are unaffected either way: both recognizers claim
/// the pointer only once it moves past the slop.
class _ReorderDragStartListener extends ReorderableDragStartListener {
  const _ReorderDragStartListener({
    super.key,
    required super.index,
    required super.child,
  });

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (event) {
        // a right- or middle-click is for the context menu, not a reorder
        // drag - let the tile's secondary-tap recognizer have the pointer
        if (event.kind == PointerDeviceKind.mouse &&
            event.buttons != kPrimaryButton) {
          return;
        }
        SliverReorderableList.maybeOf(context)?.startItemDragReorder(
          index: index,
          event: event,
          recognizer: (event.kind == PointerDeviceKind.mouse
              ? ImmediateMultiDragGestureRecognizer(debugOwner: this)
              : DelayedMultiDragGestureRecognizer(debugOwner: this))
            ..gestureSettings = MediaQuery.maybeGestureSettingsOf(context),
        );
      },
      child: child,
    );
  }
}

/// One page's thumbnail with its "Page N" / delete footer.
class _PageTile extends StatefulWidget {
  const _PageTile({
    super.key,
    required this.controller,
    required this.viewerController,
    required this.pageIndex,
    required this.pageColor,
    required this.showAnnotations,
    required this.hiddenAnnotationSubtypes,
    required this.allowPageEditing,
    required this.onExportPages,
    this.pageMenuActionsBuilder,
    this.pageThumbnailOverlayBuilder,
    required this.cache,
    required this.tileWidth,
    required this.renderWorker,
    this.scrollAxis = Axis.vertical,
    this.reversed = false,
    this.onActivatePage,
    this.activateOnTap = true,
    this.inRangePreview = false,
    this.showPasteIndicator = false,
    this.dropEdge,
    this.dropMarkerOutset = 0,
    this.showPageActions = true,
    this.onHover,
    this.onFocusPage,
  });

  final PdfEditingController controller;
  final PdfViewerController viewerController;
  final int pageIndex;
  final Color pageColor;
  final bool showAnnotations;

  /// Annotation subtypes thumbnails leave out - pass the viewer's
  /// [PdfViewer.hiddenAnnotationSubtypes] so they match the pages.
  final Set<String> hiddenAnnotationSubtypes;
  final bool allowPageEditing;
  final void Function(Uint8List bytes)? onExportPages;

  /// Adds host entries to each page tile's right-click menu; see
  /// [PdfPageMenuActionsBuilder]. Null adds none.
  final PdfPageMenuActionsBuilder? pageMenuActionsBuilder;

  /// Adds host widgets over each page thumbnail, in both the sidebar strip
  /// and the grid view - status badges, counts, review marks. Called per
  /// tile with its page; see [PdfPageThumbnailOverlayBuilder]. Null adds none.
  final PdfPageThumbnailOverlayBuilder? pageThumbnailOverlayBuilder;
  final PdfThumbnailCache cache;
  final double tileWidth;
  final PdfRenderWorker? renderWorker;

  /// The containing strip's scroll axis. Paste markers trail a vertical
  /// strip at the bottom and a horizontal strip (or the flowing grid) at
  /// its reading-order end.
  final Axis scrollAxis;

  /// Whether the horizontal reading direction runs right-to-left.
  final bool reversed;

  /// Whether a shift-click on this tile would add it to the selection
  /// right now - painted as a faint preview of the selection chip while
  /// the strip's Shift hover is live. Ignored when already [selected].
  final bool inRangePreview;

  /// Whether to paint a paste-insertion bar along this tile's trailing edge:
  /// bottom in a vertical strip, reading-order end in a horizontal one. The
  /// strip and the grid set it on the hovered tile while the page clipboard
  /// has pages, marking where ⌘/Ctrl+V will drop them.
  final bool showPasteIndicator;

  /// The edge to paint a file-drop insertion marker on while a PDF dragged
  /// in from outside the app hovers the panel: the pages would land in the
  /// gap the marker fills. Null (the usual case) paints nothing. See
  /// [PdfThumbnailDropController].
  final PdfThumbnailDropEdge? dropEdge;

  /// How far outside [dropEdge] to centre the insertion marker. Zero hugs the
  /// edge (the strip); the grid passes half its cell spacing so the marker
  /// sits in the middle of the gap - one point between two pages, wherever
  /// the pointer is inside that gap.
  final double dropMarkerOutset;

  /// The mouse entering (true) or leaving (false) this tile, so the strip
  /// can track the hovered page for its Shift range preview. Null off the
  /// strip (the grid does its own hover handling).
  final void Function(bool hovering)? onHover;

  /// Overrides what a plain tap does after selecting the page. The strip
  /// leaves this null and just scrolls the viewer to the page; the
  /// full-area grid passes a handler for double-click activation. Shift/⌘
  /// clicks are unaffected - they only extend the multi-selection, never
  /// navigate.
  final void Function(int pageIndex)? onActivatePage;

  /// Whether a plain tap should also activate the page. The strip keeps
  /// the historical tap-to-jump behavior; the grid sets this false so a
  /// single click selects and a double-click opens.
  final bool activateOnTap;

  /// Whether per-page action buttons should be visible. Hidden actions
  /// retain their layout space to avoid row shifts on hover.
  final bool showPageActions;

  /// Notifies the owning strip/grid that this page was interacted with,
  /// so its keyboard focus and arrow-navigation anchor follow the tile.
  final void Function(int pageIndex)? onFocusPage;

  @override
  State<_PageTile> createState() => _PageTileState();
}

class _PageTileState extends State<_PageTile> {
  DateTime? _lastPlainTapAt;

  PdfEditingController get controller => widget.controller;
  PdfViewerController get viewerController => widget.viewerController;
  int get pageIndex => widget.pageIndex;
  Color get pageColor => widget.pageColor;
  bool get showAnnotations => widget.showAnnotations;
  Set<String> get hiddenAnnotationSubtypes => widget.hiddenAnnotationSubtypes;
  bool get allowPageEditing => widget.allowPageEditing;
  void Function(Uint8List bytes)? get onExportPages => widget.onExportPages;
  PdfPageMenuActionsBuilder? get pageMenuActionsBuilder =>
      widget.pageMenuActionsBuilder;
  PdfPageThumbnailOverlayBuilder? get pageThumbnailOverlayBuilder =>
      widget.pageThumbnailOverlayBuilder;
  PdfThumbnailCache get cache => widget.cache;
  double get tileWidth => widget.tileWidth;
  PdfRenderWorker? get renderWorker => widget.renderWorker;
  Axis get scrollAxis => widget.scrollAxis;
  bool get reversed => widget.reversed;
  bool get inRangePreview => widget.inRangePreview;
  bool get showPasteIndicator => widget.showPasteIndicator;
  PdfThumbnailDropEdge? get dropEdge => widget.dropEdge;
  void Function(bool hovering)? get onHover => widget.onHover;
  void Function(int pageIndex)? get onActivatePage => widget.onActivatePage;
  bool get activateOnTap => widget.activateOnTap;
  bool get showPageActions => widget.showPageActions;
  void Function(int pageIndex)? get onFocusPage => widget.onFocusPage;

  /// WCAG-style contrast ratio between two opaque colors.
  static double _contrast(Color a, Color b) {
    final la = a.computeLuminance();
    final lb = b.computeLuminance();
    return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
  }

  /// Tapping a tile selects it for the strip's multi-select and (for a
  /// plain tap) navigates there. Shift extends a range from the anchor;
  /// ⌘/Ctrl toggles the tile in the selection - neither navigates, so the
  /// reader can build a selection without the viewport jumping around.
  void _onTap() {
    onFocusPage?.call(pageIndex);
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isShiftPressed) {
      controller.selectPageRange(pageIndex);
      return;
    }
    if (keyboard.isMetaPressed || keyboard.isControlPressed) {
      controller.togglePageSelection(pageIndex);
      return;
    }
    final now = DateTime.now();
    final doubleClick = !activateOnTap &&
        _lastPlainTapAt != null &&
        now.difference(_lastPlainTapAt!) <= kDoubleTapTimeout;
    _lastPlainTapAt = now;
    controller.selectPage(pageIndex);
    if (!activateOnTap && !doubleClick) return;
    _activate();
  }

  void _activate() {
    final activate = onActivatePage;
    if (activate != null) {
      activate(pageIndex);
    } else {
      unawaited(viewerController.jumpToPage(pageIndex));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final selected = controller.isPageSelected(pageIndex);
    // the viewport mark paints over the paper, not the app surface: a
    // dark theme's light primary vanishes on a white thumbnail, so pick
    // whichever accent actually contrasts with the page color
    final indicator = _contrast(scheme.primary, pageColor) >=
            _contrast(scheme.inversePrimary, pageColor)
        ? scheme.primary
        : scheme.inversePrimary;
    final document = controller.document;
    // a shift-click would add this tile to the selection: paint a fainter
    // version of the selected chip so the would-be range reads ahead of
    // the click. The selected look always wins.
    final preview = inRangePreview && !selected;
    final tile = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _onTap,
      // a right-click (or control-click on macOS) opens the page context
      // menu - rotate / duplicate / insert / export / delete - operating
      // on the strip's selection when this tile belongs to it
      onSecondaryTapUp: (details) {
        onFocusPage?.call(pageIndex);
        _showPageTileMenu(
          context: context,
          position: details.globalPosition,
          controller: controller,
          viewerController: viewerController,
          pageIndex: pageIndex,
          allowPageEditing: allowPageEditing,
          onExportPages: onExportPages,
          pageMenuActionsBuilder: pageMenuActionsBuilder,
        );
      },
      // a selected tile reads as a primary-framed, tinted chip behind the
      // thumbnail. The 1.5px frame is always laid out (transparent when
      // unselected) and paid back out of the padding, so selecting a tile
      // never nudges its contents - per-tile layout, _tileWidth's -26, and
      // _estimateOffset all still hold (each side still totals 12/4px).
      child: Container(
        // a stable key (never toggles, so it doesn't churn the thumbnail
        // raster) the strip's tests read the chip decoration through
        key: ValueKey('pdf-thumbnail-tile-chip-$pageIndex'),
        padding: const EdgeInsets.fromLTRB(10.5, 2.5, 10.5, 2.5),
        decoration: BoxDecoration(
          color: selected
              ? scheme.primary.withValues(alpha: 0.20)
              : (preview ? scheme.primary.withValues(alpha: 0.08) : null),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: selected
                ? scheme.primary
                : (preview
                    ? scheme.primary.withValues(alpha: 0.45)
                    : Colors.transparent),
            width: 1.5,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // the current-page outline and the viewport mark track the
            // viewer per tile, without rebuilding the page image: the frame
            // listens itself and rebuilds only when this tile's answer
            // changes, and the thumbnail and overlays are built here so a
            // frame rebuild hands Flutter the same widgets and skips them
            _TileViewportFrame(
              viewerController: viewerController,
              pageIndex: pageIndex,
              currentColor: scheme.primary,
              idleColor: scheme.outlineVariant,
              indicator: indicator,
              // the boundary keeps scroll-driven indicator repaints from
              // re-uploading the thumbnail
              thumbnail: RepaintBoundary(
                child: _PageThumbnail(
                  controller: controller,
                  viewerController: viewerController,
                  pageIndex: pageIndex,
                  pageColor: pageColor,
                  showAnnotations: showAnnotations,
                  hiddenAnnotationSubtypes: hiddenAnnotationSubtypes,
                  cache: cache,
                  tileWidth: tileWidth,
                  renderWorker: renderWorker,
                ),
              ),
              overlays: [
                // host overlays (status badges and the like) sit under the
                // devtools overlays, which must stay readable on top
                ...?pageThumbnailOverlayBuilder?.call(context, pageIndex),
                // Devtools overlay: each page's cached tiles (green) and
                // legacy detail patch (purple), scaled into the thumbnail.
                Positioned.fill(
                  child: ValueListenableBuilder<bool>(
                    valueListenable: pdfDebugPaintDetailBounds,
                    builder: (context, on, _) {
                      if (!on) return const SizedBox.shrink();
                      final store = PdfPageView.debugTileStoreOverride ??
                          PdfTileStore.instanceOrNull;
                      return ListenableBuilder(
                        listenable: Listenable.merge([
                          PdfDebugDetailRegions.instance,
                          if (store != null) store,
                        ]),
                        builder: (context, _) => IgnorePointer(
                          child: CustomPaint(
                            painter: _DetailBoundsPainter(
                              store?.debugTileFractionsForPage(pageIndex) ??
                                  const [],
                              PdfDebugDetailRegions.instance
                                  .patchFractionOf(pageIndex),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                // Devtools overlay: mark the pages whose page-view state
                // is live (the lazy list's render window) - the pages
                // whose retained scenes/rasters hold real memory.
                Positioned.fill(
                  child: ValueListenableBuilder<bool>(
                    valueListenable: pdfDebugShowRenderWindow,
                    builder: (context, on, _) => !on
                        ? const SizedBox.shrink()
                        : ListenableBuilder(
                            listenable: PdfLivePageRegistry.instance,
                            builder: (context, _) => !PdfLivePageRegistry
                                    .instance
                                    .contains(pageIndex)
                                ? const SizedBox.shrink()
                                : IgnorePointer(
                                    child: DecoratedBox(
                                      key: ValueKey(
                                          'pdf-thumbnail-live-$pageIndex'),
                                      decoration: BoxDecoration(
                                        border: Border.all(
                                          // teal: live render window
                                          color: const Color(0xCC009688),
                                          width: 2,
                                        ),
                                      ),
                                    ),
                                  ),
                          ),
                  ),
                ),
              ],
            ),
            SizedBox(
              height: 28,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    // the label echoes the selection so the cue carries into
                    // the footer row, below the framed thumbnail
                    child: Text(pdfL10n(context).thumbPageNumber(pageIndex + 1),
                        overflow: TextOverflow.ellipsis,
                        style:
                            Theme.of(context).textTheme.labelMedium?.copyWith(
                                  color: selected ? scheme.primary : null,
                                  fontWeight: selected ? FontWeight.w600 : null,
                                )),
                  ),
                  // No Tooltip on these buttons: a Tooltip is an OverlayPortal,
                  // and an OverlayPortal inside a ReorderableListView item
                  // crashes when the item is reactivated during a layout pass
                  // (the strip's bottom-sheet LayoutBuilder, or a reorder) - it
                  // mutates the overlay's RenderObject mid-layout. A Semantics
                  // label keeps the buttons accessible without one.
                  if (allowPageEditing)
                    Visibility(
                      visible: showPageActions,
                      child: Semantics(
                        label: pdfL10n(context).thumbRotatePageRight,
                        button: true,
                        child: IconButton(
                          key: ValueKey('pdf-thumbnail-rotate-$pageIndex'),
                          icon: const Icon(Icons.rotate_right, size: 16),
                          style: IconButton.styleFrom(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(28, 28),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: () =>
                              controller.rotatePages([pageIndex], 90),
                        ),
                      ),
                    ),
                  if (allowPageEditing && document.pageCount > 1)
                    Visibility(
                      visible: showPageActions,
                      child: Semantics(
                        label: pdfL10n(context).thumbDeletePages(1),
                        button: true,
                        child: IconButton(
                          key: ValueKey('pdf-thumbnail-delete-$pageIndex'),
                          icon: const Icon(Icons.delete_outline, size: 16),
                          style: IconButton.styleFrom(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(28, 28),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: () => controller.removePage(pageIndex),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    // an insertion bar hugging the bottom edge marks where a paste would
    // drop the clipboard's pages (right after this page) while the mouse
    // hovers the strip; it never eats a pointer, so tap/drag still work
    Widget content = tile;
    if (showPasteIndicator) {
      final horizontal = scrollAxis == Axis.horizontal;
      content = Stack(
        children: [
          content,
          Positioned(
            left: horizontal && !reversed ? null : 0,
            right: horizontal && reversed ? null : 0,
            top: horizontal ? 0 : null,
            bottom: 0,
            child: IgnorePointer(
              child: _InsertionMarker(
                key: ValueKey('pdf-thumbnail-paste-indicator-$pageIndex'),
                color: scheme.primary,
                axis: horizontal ? Axis.vertical : Axis.horizontal,
              ),
            ),
          ),
        ],
      );
    }
    // the same bar, on the edge a file dragged in from outside the app
    // would drop its pages into
    final dropEdge = this.dropEdge;
    if (dropEdge != null) {
      final vertical = dropEdge == PdfThumbnailDropEdge.left ||
          dropEdge == PdfThumbnailDropEdge.right;
      // with an outset the bar's centre line (its caps are 6 wide) sits that
      // far outside the edge - the middle of the gap to the next tile -
      // instead of hugging the tile
      final outset = widget.dropMarkerOutset;
      final edgeInset = outset > 0 ? -(outset + 3) : 0.0;
      content = Stack(
        clipBehavior: Clip.none,
        children: [
          content,
          Positioned(
            left: dropEdge == PdfThumbnailDropEdge.right
                ? null
                : (dropEdge == PdfThumbnailDropEdge.left ? edgeInset : 0),
            right: dropEdge == PdfThumbnailDropEdge.left
                ? null
                : (dropEdge == PdfThumbnailDropEdge.right ? edgeInset : 0),
            top: dropEdge == PdfThumbnailDropEdge.bottom
                ? null
                : (dropEdge == PdfThumbnailDropEdge.top ? edgeInset : 0),
            bottom: dropEdge == PdfThumbnailDropEdge.top
                ? null
                : (dropEdge == PdfThumbnailDropEdge.bottom ? edgeInset : 0),
            child: IgnorePointer(
              child: _InsertionMarker(
                key: ValueKey(
                    'pdf-thumbnail-drop-indicator-$pageIndex-${dropEdge.name}'),
                color: scheme.primary,
                axis: vertical ? Axis.vertical : Axis.horizontal,
              ),
            ),
          ),
        ],
      );
    }
    final onHover = this.onHover;
    if (onHover == null) return content;
    return MouseRegion(
      onEnter: (_) => onHover(true),
      onExit: (_) => onHover(false),
      child: content,
    );
  }
}

/// A slim bar with rounded end caps, painted along a page tile's edge to
/// mark where pages will be inserted - a paste (right after the tile it
/// sits under) or a file dragged in from outside the app (into the gap the
/// bar fills). Purely decorative - the insert runs from the strip's
/// paste/drop handling - so it ignores pointers.
class _InsertionMarker extends StatelessWidget {
  const _InsertionMarker({
    super.key,
    required this.color,
    this.axis = Axis.horizontal,
  });

  final Color color;

  /// The bar's own direction: horizontal along a top/bottom edge (the
  /// stacked strip), vertical along a left/right one (the flowing grid).
  final Axis axis;

  @override
  Widget build(BuildContext context) {
    Widget cap() => Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        );
    final bar = Expanded(
      child: Container(
        height: axis == Axis.horizontal ? 3 : null,
        width: axis == Axis.vertical ? 3 : null,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(1.5),
        ),
      ),
    );
    return Padding(
      padding: axis == Axis.horizontal
          ? const EdgeInsets.symmetric(horizontal: 8)
          : const EdgeInsets.symmetric(vertical: 8),
      child: axis == Axis.horizontal
          ? Row(children: [cap(), bar, cap()])
          : Column(children: [cap(), bar, cap()]),
    );
  }
}

/// The page actions a thumbnail's right-click (secondary tap) menu offers.
enum _PageTileAction {
  rotateLeft,
  rotateRight,
  rotate180,
  resize,
  duplicate,
  copy,
  cut,
  paste,
  insertBefore,
  insertAfter,
  export,
  delete,
}

/// Shows the thumbnail context menu at [position] (global coordinates) for
/// the page right-clicked. When that page is already part of a multi-page
/// strip selection the actions span the whole selection; otherwise the
/// menu first selects just that page (so its target is unambiguous), then
/// acts on it alone. Resolves when the menu closes, after the picked
/// action ran.
///
/// [allowPageEditing] gates the structural entries (rotate, resize,
/// duplicate, insert, delete); [onExportPages] gates Export - each is omitted when
/// unavailable, so a read-only strip with no export handler never opens a
/// menu at all.
Future<void> _showPageTileMenu({
  required BuildContext context,
  required Offset position,
  required PdfEditingController controller,
  required PdfViewerController viewerController,
  required int pageIndex,
  required bool allowPageEditing,
  required void Function(Uint8List bytes)? onExportPages,
  PdfPageMenuActionsBuilder? pageMenuActionsBuilder,
}) async {
  final canExport = onExportPages != null;
  if (!allowPageEditing && !canExport && pageMenuActionsBuilder == null) {
    return;
  }
  // right-clicking a tile that isn't already selected selects just it (a
  // right-click on a tile that is part of a multi-selection keeps the
  // selection), so the pages the menu acts on always include this one
  if (!controller.isPageSelected(pageIndex)) controller.selectPage(pageIndex);
  final targets = controller.selectedPages;
  final multi = targets.length > 1;
  final pageCount = controller.document.pageCount;
  final l10n = pdfL10n(context);
  // "Duplicate page" / "Export 3 pages" - the verb's object reflects how
  // many pages the action spans (each verb is its own ICU plural)
  final count = targets.length;
  final hostActions = pageMenuActionsBuilder?.call(
          context, pageIndex, List.unmodifiable(targets)) ??
      const <PdfPageMenuAction>[];

  // Object-typed so the host's entries (picked as their PdfPageMenuAction)
  // share the menu with the built-in _PageTileAction rows
  final items = <PdfMenuEntry<Object>>[
    if (allowPageEditing) ...[
      _pageMenuRow(context, _PageTileAction.rotateLeft,
          tileKey: 'pdf-thumbnail-menu-rotate-left',
          icon: Icons.rotate_left,
          label: l10n.thumbRotateLeft),
      _pageMenuRow(context, _PageTileAction.rotateRight,
          tileKey: 'pdf-thumbnail-menu-rotate-right',
          icon: Icons.rotate_right,
          label: l10n.thumbRotateRight),
      _pageMenuRow(context, _PageTileAction.rotate180,
          tileKey: 'pdf-thumbnail-menu-rotate-180',
          icon: Icons.cached,
          label: l10n.thumbRotate180),
      _pageMenuRow(context, _PageTileAction.resize,
          tileKey: 'pdf-thumbnail-menu-resize',
          icon: Icons.aspect_ratio,
          label: l10n.thumbResizePages(count)),
      _pageMenuRow(context, _PageTileAction.duplicate,
          tileKey: 'pdf-thumbnail-menu-duplicate',
          icon: Icons.copy_all_outlined,
          label: l10n.thumbDuplicatePages(count)),
      // copy/cut fill the shared page clipboard (cross-tab); paste drops
      // its pages after the right-clicked page. Cut can't empty the
      // document, so it dims when it would take every page.
      _pageMenuRow(context, _PageTileAction.copy,
          tileKey: 'pdf-thumbnail-menu-copy',
          icon: Icons.copy_outlined,
          label: l10n.thumbCopyPages(count)),
      _pageMenuRow(context, _PageTileAction.cut,
          tileKey: 'pdf-thumbnail-menu-cut',
          icon: Icons.content_cut,
          label: l10n.thumbCutPages(count),
          enabled: multi ? targets.length < pageCount : pageCount > 1),
      _pageMenuRow(context, _PageTileAction.paste,
          tileKey: 'pdf-thumbnail-menu-paste',
          icon: Icons.content_paste,
          label: l10n.thumbPastePages(controller.pageClipboard.pageCount),
          enabled: controller.hasPageClipboard),
      // insert is relative to the right-clicked page - a single insertion
      // point - so it stays singular even under a multi-selection
      _pageMenuRow(context, _PageTileAction.insertBefore,
          tileKey: 'pdf-thumbnail-menu-insert-before',
          icon: Icons.vertical_align_top,
          label: l10n.thumbInsertBlankBefore),
      _pageMenuRow(context, _PageTileAction.insertAfter,
          tileKey: 'pdf-thumbnail-menu-insert-after',
          icon: Icons.vertical_align_bottom,
          label: l10n.thumbInsertBlankAfter),
    ],
    for (final action in hostActions) _hostPageMenuRow(context, action),
    if (canExport)
      _pageMenuRow(context, _PageTileAction.export,
          tileKey: 'pdf-thumbnail-menu-export',
          icon: Icons.file_download_outlined,
          label: l10n.thumbExportPagesMenu(count)),
    if (allowPageEditing)
      _pageMenuRow(context, _PageTileAction.delete,
          tileKey: 'pdf-thumbnail-menu-delete',
          icon: Icons.delete_outline,
          label: l10n.thumbDeletePages(count),
          // a document must keep at least one page
          enabled: multi ? targets.length < pageCount : pageCount > 1),
  ];
  if (items.isEmpty) return;

  final picked = await PdfEditorPresenter.of(context).menu(
    context,
    PdfMenuRequest<Object>.at(position, entries: items),
  );
  switch (picked) {
    case null:
      return;
    case PdfPageMenuAction(:final onSelected):
      onSelected();
    case _PageTileAction.rotateLeft:
      controller.rotatePages(targets, -90);
    case _PageTileAction.rotateRight:
      controller.rotatePages(targets, 90);
    case _PageTileAction.rotate180:
      controller.rotatePages(targets, 180);
    case _PageTileAction.resize:
      // seeded with the right-clicked page's size as displayed
      final page = controller.document.page(pageIndex);
      final size = PdfPageRenderer.pageSize(page, rotation: page.rotation);
      if (!context.mounted) return;
      final request = await showPdfPageResizeDialog(
        context,
        width: size.width,
        height: size.height,
        pageCount: targets.length,
      );
      if (request == null) return;
      controller.resizePages(targets, request.width, request.height,
          mode: request.mode);
    case _PageTileAction.duplicate:
      controller.duplicatePages(targets);
    case _PageTileAction.copy:
      controller.copyPages(targets);
    case _PageTileAction.cut:
      controller.cutPages(targets);
    case _PageTileAction.paste:
      final pastedAt = pageIndex + 1;
      if (controller.pastePages(at: pastedAt)) {
        unawaited(_jumpToInsertedPage(viewerController, pastedAt));
      }
    case _PageTileAction.insertBefore:
      controller.addBlankPage(at: pageIndex);
    case _PageTileAction.insertAfter:
      final insertedPage = pageIndex + 1;
      controller.addBlankPage(at: insertedPage);
      unawaited(_jumpToInsertedPage(viewerController, insertedPage));
    case _PageTileAction.export:
      onExportPages?.call(controller.exportPages(targets));
    case _PageTileAction.delete:
      controller.removeSelectedPages();
  }
}

Future<void> _jumpToInsertedPage(
  PdfViewerController viewerController,
  int pageIndex,
) async {
  // The controller notification first rebuilds the viewer with the new page
  // list and restores its existing reading anchor. Navigate on the following
  // frame, after both the new list metrics and that restoration have landed,
  // so this deliberate reveal of the inserted page wins. `endOfFrame`
  // schedules a frame when idle and avoids leaving a test-host timer behind.
  await SchedulerBinding.instance.endOfFrame;
  await SchedulerBinding.instance.endOfFrame;
  await viewerController.jumpToPage(pageIndex);
}

/// A host [PdfPageMenuAction] as a dense menu row matching [_pageMenuRow];
/// picking it resolves the menu to the action itself.
PdfMenuItem<Object> _hostPageMenuRow(
  BuildContext context,
  PdfPageMenuAction action,
) {
  final enabled = action.enabled;
  final icon = action.icon;
  final key = action.key;
  final disabledColor = Theme.of(context).disabledColor;
  return PdfMenuItem<Object>(
    // ValueKey<String> exactly: the presenter reads the key back only from
    // that type (a ValueKey<String?> is silently dropped)
    key: key == null ? null : ValueKey<String>(key),
    value: action,
    label: action.label,
    icon: icon,
    enabled: enabled,
    height: _densePopupMenuHeight,
    child: Row(children: [
      if (icon != null)
        Icon(icon, size: 16, color: enabled ? null : disabledColor)
      else
        const SizedBox(width: 16),
      const SizedBox(width: 8),
      Flexible(
        child: Text(
          action.label,
          overflow: TextOverflow.ellipsis,
          style: _densePopupTextStyle(context,
              color: enabled ? null : disabledColor),
        ),
      ),
    ]),
  );
}

PdfMenuItem<_PageTileAction> _pageMenuRow(
  BuildContext context,
  _PageTileAction action, {
  required String tileKey,
  required IconData icon,
  required String label,
  bool enabled = true,
}) =>
    PdfMenuItem<_PageTileAction>(
      key: ValueKey(tileKey),
      value: action,
      label: label,
      icon: icon,
      enabled: enabled,
      height: _densePopupMenuHeight,
      child: Row(children: [
        // PopupMenuItem dims only its text when disabled; match it on the icon
        Icon(icon,
            size: 16, color: enabled ? null : Theme.of(context).disabledColor),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: _densePopupTextStyle(context,
                color: enabled ? null : Theme.of(context).disabledColor),
          ),
        ),
      ]),
    );

/// Renders a page to a tile-resolution bitmap, served from the session's
/// shared [PdfThumbnailCache] and keyed by the page's render stamp - an
/// edit elsewhere reuses the raster, and a tile already drawn by the strip
/// or grid (or the background warm) shows instantly. While a fresh raster
/// is still rendering it paints the viewer's matching low-res preview as a
/// soft placeholder, falling back to blank paper when there is none.
class _PageThumbnail extends StatefulWidget {
  const _PageThumbnail({
    required this.controller,
    required this.viewerController,
    required this.pageIndex,
    required this.pageColor,
    required this.showAnnotations,
    required this.hiddenAnnotationSubtypes,
    required this.cache,
    required this.tileWidth,
    required this.renderWorker,
  });

  final PdfEditingController controller;
  final PdfViewerController viewerController;
  final int pageIndex;
  final Color pageColor;
  final bool showAnnotations;

  /// Annotation subtypes thumbnails leave out - pass the viewer's
  /// [PdfViewer.hiddenAnnotationSubtypes] so they match the pages.
  final Set<String> hiddenAnnotationSubtypes;
  final PdfThumbnailCache cache;
  final double tileWidth;
  final PdfRenderWorker? renderWorker;

  @override
  State<_PageThumbnail> createState() => _PageThumbnailState();
}

class _PageThumbnailState extends State<_PageThumbnail> {
  ui.Image? _image; // this tile's clone; the cache owns the original
  String? _imageKey;
  String? _pendingKey;

  /// A soft low-res placeholder cloned from the viewer's preview cache,
  /// shown until the sharp raster lands. The tile owns this clone.
  ui.Image? _placeholder;

  @override
  void didUpdateWidget(_PageThumbnail old) {
    super.didUpdateWidget(old);
    // a different edit session: render stamps restart at zero, so the
    // new document's keys collide with the shown image's - drop it, and
    // withdraw any pending render against the old shared cache
    if (!identical(old.controller, widget.controller)) {
      old.cache.cancel(this);
      _image?.dispose();
      _image = null;
      _imageKey = null;
      _pendingKey = null;
      _placeholder?.dispose();
      _placeholder = null;
    }
    // a different viewer: its preview cache is the one to watch now (build
    // re-syncs too, but never leave a listener on the old controller)
    if (!identical(old.viewerController, widget.viewerController)) {
      _syncSeedWatch();
    }
  }

  @override
  void dispose() {
    _stopSeedWatch();
    // withdraw this tile's pending render from the shared queue - it scrolled
    // out of the lazy strip, or its panel went away
    widget.cache.cancel(this);
    _pendingKey = null;
    _image?.dispose();
    _image = null;
    _placeholder?.dispose();
    _placeholder = null;
    super.dispose();
  }

  void _enqueue(String key, int pixelWidth) {
    _pendingKey = key;
    final controller = widget.controller;
    final pageIndex = widget.pageIndex;
    final pageColor = widget.pageColor;
    final annotations = widget.showAnnotations;
    final hiddenSubtypes = widget.hiddenAnnotationSubtypes;
    final cache = widget.cache;
    final worker = widget.renderWorker;
    final previews = widget.viewerController.pagePreviewCache;
    cache.request(this, pageIndex, () async {
      // superseded (newer revision, resize) or already landed - skip
      if (!mounted || _pendingKey != key) return;
      // another surface (the grid, the warm prerender) may have rendered
      // this exact raster while we waited our turn - adopt it, no re-render
      if (cache.contains(key)) {
        setState(() {
          _pendingKey = null;
          _image?.dispose();
          _image = cache.claim(key);
          _imageKey = key;
        });
        return;
      }
      // nothing may escape: a single failing page must neither poison the
      // queue nor surface - it just keeps its placeholder
      try {
        var deferred = false;
        final image = await rasterizeThumbnail(
          controller: controller,
          pageIndex: pageIndex,
          pageColor: pageColor,
          annotations: annotations,
          hiddenAnnotationSubtypes: hiddenSubtypes,
          pixelWidth: pixelWidth,
          worker: worker,
          // The task may have been granted before a fast scroll and return
          // from its worker during the render hold. Do not replay/rasterize
          // that stale result on the platform thread; keep the viewer preview
          // and let the shared queue retry after its foreground gate clears.
          deferUiWork: () {
            final value = cache.shouldDeferUiWork;
            deferred |= value;
            return value;
          },
          // only persist/read disk for pages untouched this session - the
          // disk key is content-derived and render stamps reset per session
          disk: controller.pageMatchesOpenedFile(pageIndex) ? cache.disk : null,
          previews: previews,
        );
        if (image == null) {
          if (deferred && mounted && _pendingKey == key) {
            // This request has already been removed from the queue. Put the
            // same token back while the gate is closed; its activity listener
            // will grant it when the viewer becomes idle again.
            _enqueue(key, pixelWidth);
          }
          return;
        }
        PdfThumbnailSidebar.debugRasterizations++;
        cache.put(key, image);
        if (!mounted || _pendingKey != key) return;
        setState(() {
          _pendingKey = null;
          _image?.dispose();
          _image = cache.claim(key);
          _imageKey = key;
        });
      } catch (_) {
        // keep the placeholder; the queue moves on to the next page
      }
    });
  }

  /// The viewer's low-res preview for this page, cloned once, as a soft
  /// placeholder until the sharp raster is ready. Best-effort: missed
  /// previews just leave blank paper as before.
  void _seedPlaceholder() {
    if (_placeholder != null) return;
    _placeholder =
        widget.viewerController.pagePreviewCache?.imageFor(widget.pageIndex);
  }

  // The seed watch. [_seedPlaceholder] only runs from build, and the tile no
  // longer rebuilds on every viewer tick (its [_TileViewportFrame] absorbs
  // those) - so while it has nothing to show, it listens for the viewer's
  // preview of its page itself: on the viewer and viewport signals that used
  // to rebuild it, and on the preview cache, whose identity follows the
  // viewer's state and is re-read on each of those. Once it has a placeholder
  // or its own raster it stops listening. Without this, a tile that mounted
  // before its page's preview existed stays blank paper for a whole scroll:
  // the shared queue holds its own render while the viewer is busy.
  PdfViewerController? _seedViewer;
  PdfPagePreviewCache? _seedPreviews;
  bool _seedCheckQueued = false;

  void _syncSeedWatch() {
    final viewer =
        _image == null && _placeholder == null ? widget.viewerController : null;
    if (!identical(viewer, _seedViewer)) {
      _seedViewer
        ?..removeListener(_onSeedTick)
        ..viewportChanges.removeListener(_onSeedTick);
      _seedViewer = viewer;
      viewer
        ?..addListener(_onSeedTick)
        ..viewportChanges.addListener(_onSeedTick);
    }
    final previews = viewer?.pagePreviewCache;
    if (!identical(previews, _seedPreviews)) {
      _seedPreviews?.removeListener(_onSeedTick);
      _seedPreviews = previews;
      previews?.addListener(_onSeedTick);
    }
    assert(
        _seedViewer == null || identical(_seedViewer, widget.viewerController));
  }

  void _onSeedTick() {
    if (!mounted || _image != null || _placeholder != null) return;
    // the viewer defers its own notifications past a frame, but the preview
    // cache notifies wherever it changes - including from the viewer's
    // didUpdateWidget - and a strip tile is not the viewer's descendant, so
    // re-check after the frame rather than mark it dirty mid-build
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      if (_seedCheckQueued) return;
      _seedCheckQueued = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _seedCheckQueued = false;
        _onSeedTick();
      });
      return;
    }
    final previews = widget.viewerController.pagePreviewCache;
    if (previews?.has(widget.pageIndex) ?? false) {
      setState(() {}); // build seeds the placeholder and detaches the watch
    } else if (!identical(previews, _seedPreviews)) {
      _syncSeedWatch(); // the viewer swapped its state, and its cache
    }
  }

  void _stopSeedWatch() {
    _seedViewer
      ?..removeListener(_onSeedTick)
      ..viewportChanges.removeListener(_onSeedTick);
    _seedViewer = null;
    _seedPreviews?.removeListener(_onSeedTick);
    _seedPreviews = null;
  }

  @override
  Widget build(BuildContext context) {
    final page = widget.controller.pageAt(widget.pageIndex);
    final size = PdfPageRenderer.pageSize(page);
    final pixelWidth = _thumbnailBucket(
        widget.tileWidth * MediaQuery.devicePixelRatioOf(context));
    final key = thumbnailKey(widget.controller, widget.pageIndex,
        widget.pageColor, widget.showAnnotations, pixelWidth,
        hiddenAnnotationSubtypes: widget.hiddenAnnotationSubtypes);
    if (_imageKey != key) {
      final cached = widget.cache.claim(key);
      if (cached != null) {
        _image?.dispose();
        _image = cached;
        _imageKey = key;
        _pendingKey = null;
        _placeholder?.dispose();
        _placeholder = null;
      } else if (_pendingKey != key) {
        _enqueue(key, pixelWidth);
      }
    }
    if (_image == null) _seedPlaceholder();
    _syncSeedWatch();
    // while a re-render is in flight the previous raster (or the soft
    // preview placeholder) keeps showing
    final shown = _image ?? _placeholder;
    return AspectRatio(
      aspectRatio:
          size.width <= 0 || size.height <= 0 ? 1 : size.width / size.height,
      child: shown == null
          ? ColoredBox(color: widget.pageColor)
          : RawImage(image: shown, fit: BoxFit.contain),
    );
  }
}

/// The shared-cache key a page's thumbnail is stored under: the page's
/// identity (its indirect reference, so a reordered page keeps its raster and
/// the slot it left doesn't - a reorder bumps no stamps, see #1025), its
/// render stamp (so an edit re-renders only the pages it touched), the paper
/// color, the raster width bucket, and which annotations are drawn. The
/// tile, the grid cell, and the background warm all derive the same key, so
/// they reuse one another's rasters.
String thumbnailKey(PdfEditingController controller, int pageIndex,
        Color pageColor, bool annotations, int pixelWidth,
        {Set<String> hiddenAnnotationSubtypes = const {}}) =>
    '${controller.pageRenderIdentity(pageIndex)}'
    '|${controller.pageRenderStamp(pageIndex)}'
    '|${pageColor.toARGB32()}|$pixelWidth${annotations ? '' : '|noannots'}'
    '${!annotations || hiddenAnnotationSubtypes.isEmpty ? '' : '|hide:${hiddenAnnotationSubtypesKey(hiddenAnnotationSubtypes)}'}';

/// Whole-document thumbnail warming policy.
///
/// Native platforms can rasterize tile-sized pictures away from the Flutter
/// web platform-thread bottleneck. On web, a dense vector page still costs
/// hundreds of milliseconds in CanvasKit even at 128 px, so proactively
/// warming every page of a long document creates periodic frame drops before
/// the user ever visits those pages. Such documents render visible tiles on
/// demand and show the viewer's 200 px preview meanwhile.
@visibleForTesting
bool pdfShouldWarmThumbnails(int pageCount, {bool? web}) =>
    !(web ?? kIsWeb) || pageCount <= 24;

/// Raster widths snap to 64px steps so a resize drag doesn't re-render every
/// page per pixel.
int _thumbnailBucket(double px) => ((px / 64).ceil() * 64).clamp(64, 1024);

/// The page index nearest the scroll viewport, used as the shared cache's
/// render focus. A coarse estimate from the scroll fraction - enough to
/// order "render what's on screen first" without per-tile layout math.
int _thumbnailFocusFromScroll(ScrollController scroll, int pageCount) {
  if (!scroll.hasClients || pageCount <= 1) return 0;
  final max = scroll.position.maxScrollExtent;
  if (max <= 0) return 0;
  final fraction = (scroll.position.pixels / max).clamp(0.0, 1.0);
  return (fraction * (pageCount - 1)).round();
}

/// Interprets [pageIndex] and rasterizes it to a tile-resolution image, off
/// the UI thread via [worker] when one is active and locally otherwise.
/// Returns null when the page has no area or can't be rendered.
///
/// [priority] orders the worker's queue (lower served first): on-screen
/// tiles use 2, the background warm a lower 3, so a tile the user is looking
/// at preempts an in-flight warm render. When [skipIfWorkerDeclines] is true
/// (the warm pass) a page the worker won't offload - or whose render the
/// worker preempted for a higher-priority tile - returns null instead of
/// falling back to a heavy UI-thread interpret, so warming never blocks a
/// frame.
///
/// [previews] is the viewer's preview cache. When it still holds the page's
/// recorded scene from the last time the page was on screen, the tile is
/// replayed straight out of it - no content-stream walk and no image decode,
/// which is what the local fallback below otherwise pays in full to fill a
/// 128px tile (55 ms per tile in the #699 field trace).
Future<ui.Image?> rasterizeThumbnail({
  required PdfEditingController controller,
  required int pageIndex,
  required Color pageColor,
  required bool annotations,
  Set<String> hiddenAnnotationSubtypes = const {},
  required int pixelWidth,
  required PdfRenderWorker? worker,
  int priority = 2,
  bool skipIfWorkerDeclines = false,
  bool Function()? deferUiWork,
  String reason = 'tile',
  PdfRasterCache? disk,
  PdfPagePreviewCache? previews,
  bool? allowSoftPreview,
}) async {
  final page = controller.pageAt(pageIndex);
  final size = PdfPageRenderer.pageSize(page);
  if (size.width <= 0 || size.height <= 0) return null;
  final ratio = pixelWidth / size.width;
  // an unedited page reopened in a later session can come straight off disk -
  // no interpret at all. [disk] is supplied already gated to such pages (its
  // key is content-derived, and render stamps reset per session), so loading
  // it back is always for the right pixels.
  if (disk != null) {
    final stored = await disk.loadThumbnail(pageIndex, pixelWidth,
        pageColor: pageColor.toARGB32(),
        annotations: annotations,
        hiddenAnnotationSubtypes: hiddenAnnotationSubtypes);
    if (stored != null) {
      PdfPerfLog.log(
          'thumbnail page=$pageIndex $reason px=$pixelWidth disk-hit');
      return stored;
    }
  }
  // a DevTools-timeline span for the whole thumbnail render (free when no
  // trace is recording; appears when you capture one), split into its phases
  // so a trace shows where the time actually goes - and matching gated
  // PdfPerfLog console lines for `--dart-define=PDF_PERF_LOG=true` / `?perf=1`.
  final trace = TimelineTask()
    ..start('thumbnail', arguments: {
      'page': pageIndex,
      'pixelWidth': pixelWidth,
      'priority': priority,
      'reason': reason,
    });
  final sw = Stopwatch()..start();
  try {
    // Reuse pixels the viewer already produced before replaying its retained
    // command scene. Intermediate previews can be sharper than the requested
    // tile; on web, the base 200 px preview is also accepted for a nearby
    // 256 px request. That small softness avoids the trace's 223 ms CanvasKit
    // replay of 39k commands (and the resulting 248 ms raster frame).
    final preview = previews?.thumbnailImageFor(
      pageIndex,
      page,
      width: pixelWidth,
      height: math.max(1, (size.height * ratio).ceil()),
      minimumScale: (allowSoftPreview ?? kIsWeb) ? 0.75 : 1,
    );
    if (preview != null) {
      final previewMs = sw.elapsedMicroseconds / 1000.0;
      trace.instant('preview hit', arguments: {
        'ms': previewMs,
        'width': preview.width,
        'height': preview.height,
      });
      PdfPerfLog.log('thumbnail page=$pageIndex $reason px=$pixelWidth '
          'preview-hit ${preview.width}x${preview.height} '
          'lookup=${_traceMs(previewMs)}');
      return preview;
    }
    // Cheapest live path first: the page's own retained scene. It is already
    // interpreted and its images are already decoded, so a tile costs a
    // command replay plus its (tiny) raster - no worker round trip, and none
    // of the local walk below. The lookup must name the exact display plan the
    // tile wants; a scene recorded under a view rotation, a different paper
    // colour, or with annotations the tile does not show simply misses and
    // every path below is unchanged.
    final retained = _retainedSceneForTile(previews, pageIndex, page,
        pageColor: pageColor,
        annotations: annotations,
        hiddenAnnotationSubtypes: hiddenAnnotationSubtypes);
    if (retained != null) {
      try {
        final sceneImageRatio = retained.imagePixelRatio;
        // A scene whose images were decoded below the tile's own ratio would
        // draw them softer than a fresh render; leave those to the paths
        // below. A tile ratio is a fraction of any display ratio, so this
        // holds in practice - it is a guard, not a common case.
        if ((sceneImageRatio == null || sceneImageRatio >= ratio) &&
            !(deferUiWork?.call() ?? false)) {
          final image = await retained.scene.rasterize(pixelRatio: ratio);
          final retainedMs = sw.elapsedMicroseconds / 1000.0;
          trace.instant('retained replay+raster', arguments: {
            'ms': retainedMs,
            'commands': retained.scene.commands.length,
          });
          PdfPerfLog.log('thumbnail page=$pageIndex $reason px=$pixelWidth '
              'retained replay+raster=${_traceMs(retainedMs)} '
              'commands=${retained.scene.commands.length}');
          disk?.storeThumbnail(pageIndex, pixelWidth, image,
              pageColor: pageColor.toARGB32(),
              annotations: annotations,
              hiddenAnnotationSubtypes: hiddenAnnotationSubtypes);
          return image;
        }
      } finally {
        retained.dispose();
      }
    }
    // the heavy interpret runs on the isolate, only the small replay + raster
    // stays here. Image pages and the web fallback return null and rasterize
    // locally.
    final usingWorker = worker != null && worker.isActive;
    final commands = usingWorker
        ? await worker.record(pageIndex,
            annotations: annotations,
            hiddenAnnotationSubtypes: hiddenAnnotationSubtypes,
            priority: priority,
            imagePixelRatio: ratio)
        : null;
    final recordMs = sw.elapsedMicroseconds / 1000.0;
    if (commands != null) {
      // A thumbnail may have started while the viewer was idle, then received
      // its worker result after scrolling began. Do not turn that result into
      // a picture/raster on the platform thread now: the tile already has a
      // soft viewer preview, and foreground motion wins. A visible tile is
      // re-queued; a warm pass may leave the page for its on-demand render.
      if (deferUiWork?.call() ?? false) {
        trace.instant('defer ui replay', arguments: {'ms': recordMs});
        PdfPerfLog.log('thumbnail page=$pageIndex $reason px=$pixelWidth '
            'defer ui replay record=${_traceMs(recordMs)}');
        return null;
      }
      trace.instant('worker.record',
          arguments: {'ms': recordMs, 'commands': commands.length});
      sw.reset();
      // The replay is the one part of a thumbnail that CANNOT leave the
      // platform thread, so it gets the tile's own resolution too: any image
      // the worker's codec declined arrives un-decoded, and without the cap it
      // would decode at native size here - a 10-megapixel scan run through the
      // pure-Dart codec to fill a 256px tile (#603). Sliced into the timeline
      // as its own span so a trace attributes it to the thumbnail rather than
      // to whatever frame it lands in.
      final picture = await _timedReplay(
          pageIndex,
          reason,
          () => PdfPageRenderer.pictureFromCommands(page, commands,
              pageColor: pageColor, maxImagePixelRatio: ratio));
      final replayMs = sw.elapsedMicroseconds / 1000.0;
      sw.reset();
      try {
        // pictureFromCommands can yield while resolving resources. Re-check
        // before the much more expensive CanvasKit raster in case scrolling
        // began during that replay.
        if (deferUiWork?.call() ?? false) {
          trace.instant('defer ui raster',
              arguments: {'recordMs': recordMs, 'replayMs': replayMs});
          PdfPerfLog.log('thumbnail page=$pageIndex $reason px=$pixelWidth '
              'defer ui raster record=${_traceMs(recordMs)} '
              'replay=${_traceMs(replayMs)}');
          return null;
        }
        final image = await PdfPageRenderer.rasterize(picture, size, ratio);
        final rasterMs = sw.elapsedMicroseconds / 1000.0;
        trace.instant('rasterize', arguments: {'ms': rasterMs});
        PdfPerfLog.log(
            'thumbnail page=$pageIndex $reason px=$pixelWidth worker '
            'record=${_traceMs(recordMs)} replay=${_traceMs(replayMs)} '
            'raster=${_traceMs(rasterMs)}');
        // write through so this page opens straight from disk next session
        disk?.storeThumbnail(pageIndex, pixelWidth, image,
            pageColor: pageColor.toARGB32(),
            annotations: annotations,
            hiddenAnnotationSubtypes: hiddenAnnotationSubtypes);
        return image;
      } finally {
        picture.dispose();
      }
    }
    // The warm pass skips whenever it cannot get a worker result: the worker
    // may have declined/preempted the page, or there may be no active worker
    // (web worker script missing, or a caller omitted renderWorker). On-screen
    // tiles still fall back to a local interpret as before.
    if (skipIfWorkerDeclines) {
      trace.instant('skip local fallback', arguments: {'ms': recordMs});
      PdfPerfLog.log('thumbnail page=$pageIndex $reason px=$pixelWidth '
          'skip local fallback record=${_traceMs(recordMs)} '
          '${usingWorker ? '(worker declined)' : '(no worker)'}');
      return null;
    }
    // The worker may have declined only after the viewer started moving. A
    // visible tile normally falls back to a local interpret here, which is
    // even more disruptive than replaying a returned command buffer; defer it
    // under the same gate and retry after settle.
    if (deferUiWork?.call() ?? false) {
      trace.instant('defer ui local fallback', arguments: {'ms': recordMs});
      PdfPerfLog.log('thumbnail page=$pageIndex $reason px=$pixelWidth '
          'defer ui local fallback record=${_traceMs(recordMs)}');
      return null;
    }
    sw.reset();
    final image = await PdfPageRenderer.renderImage(page,
        pixelRatio: ratio,
        pageColor: pageColor,
        annotations: annotations,
        hiddenAnnotationSubtypes: hiddenAnnotationSubtypes);
    final localMs = sw.elapsedMicroseconds / 1000.0;
    trace.instant('local interpret+raster', arguments: {'ms': localMs});
    PdfPerfLog.log('thumbnail page=$pageIndex $reason px=$pixelWidth '
        'local interpret+raster=${_traceMs(localMs)} '
        '${usingWorker ? '(worker declined)' : '(no worker)'}');
    disk?.storeThumbnail(pageIndex, pixelWidth, image,
        pageColor: pageColor.toARGB32(),
        annotations: annotations,
        hiddenAnnotationSubtypes: hiddenAnnotationSubtypes);
    return image;
  } finally {
    trace.finish();
  }
}

/// Leases the retained scene a tile of [page] can replay, or null.
///
/// The scene has to have been recorded under a display that draws the same
/// pixels the tile wants, which is not the same as an identical
/// [PdfPageRenderPlan] - two of the plan's inputs have spellings that coincide:
///
///  * **Rotation.** A plan carrying the page's own /Rotate and a plan carrying
///    null both render the page unrotated relative to itself, and different
///    producers write different ones (the viewer always resolves an explicit
///    angle, a bare [PdfPageView] may not).
///  * **Annotations.** The viewer bakes annotations into the page picture only
///    when it is not drawing them in a live overlay layer - and an editing
///    session, which is when this strip exists, always draws them in the
///    overlay. So its scenes are recorded annotation-free while the strip asks
///    for annotations, and on a page that carries none those are the same
///    pixels. Only such a page tries the other spelling.
///
/// Everything else - a view rotation, another paper colour, or annotations on
/// a page that actually has some - misses, as it should: the scene would not
/// draw what the tile is asking for, and every path below it is unchanged.
PdfRetainedSceneHandle? _retainedSceneForTile(
  PdfPagePreviewCache? previews,
  int pageIndex,
  PdfPage page, {
  required Color pageColor,
  required bool annotations,
  Set<String> hiddenAnnotationSubtypes = const {},
}) =>
    // A tile always asks for the page's own rotation, so
    // [PdfPagePreviewCache.retainedSceneForDisplay] - which the preview ladder
    // shares - covers both of its spellings.
    previews?.retainedSceneForDisplay(
      pageIndex,
      page,
      pageColor: pageColor,
      annotations: annotations,
      hiddenAnnotationSubtypes: hiddenAnnotationSubtypes,
      rotation: null,
    );

String _traceMs(double v) => '${v.toStringAsFixed(1)}ms';

/// Wraps a thumbnail's command replay in its own async timeline slice.
///
/// The replay builds a `ui.Picture` on the platform thread - the same thread
/// the visible page's build needs - so in a DevTools capture it is otherwise
/// indistinguishable from foreground work. A named slice per page/reason is
/// what lets a trace say "this frame went to warming page 47's thumbnail"
/// (#603). Free when nothing is recording.
Future<T> _timedReplay<T>(
    int pageIndex, String reason, Future<T> Function() replay) async {
  final flow = TimelineTask()
    ..start('thumbnail replay',
        arguments: {'page': pageIndex, 'reason': reason});
  try {
    return await replay();
  } finally {
    flow.finish();
  }
}

/// Marks the viewer's viewport on a thumbnail: [region] is the visible
/// part of the page as fractions of its area.
/// Devtools: strokes a page's cached tile grid (green, dimmer the coarser
/// the rung relative to the sharpest present) and its legacy detail patch
/// (purple) into the thumbnail. Rects arrive as page fractions.
class _DetailBoundsPainter extends CustomPainter {
  const _DetailBoundsPainter(this.tiles, this.patch);

  final List<({Rect fraction, int rung})> tiles;
  final Rect? patch;

  @override
  void paint(Canvas canvas, Size size) {
    Rect scale(Rect f) => Rect.fromLTRB(f.left * size.width,
        f.top * size.height, f.right * size.width, f.bottom * size.height);
    if (tiles.isNotEmpty) {
      final sharpest = tiles.map((t) => t.rung).reduce((a, b) => a > b ? a : b);
      for (final tile in tiles) {
        final paint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = const Color(0xFF00C853)
              .withValues(alpha: tile.rung == sharpest ? 0.9 : 0.35);
        canvas.drawRect(scale(tile.fraction), paint);
      }
    }
    if (patch != null) {
      canvas.drawRect(
        scale(patch!),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = const Color(0xCCAA00FF),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _DetailBoundsPainter old) => true;
}

/// The current-page outline and viewport mark of one strip or grid tile.
/// Listens to the viewer itself and rebuilds only when *this* tile's answer
/// (is it the current page, which fraction of it is on screen) changes. A
/// scroll tick moves the mark of the one or two tiles whose pages are on
/// screen; every other mounted tile pays one comparison instead of a subtree
/// rebuild. [thumbnail] and [overlays] arrive prebuilt from the tile, so a
/// rebuild here hands Flutter the same widget instances and it skips them.
///
/// Not a CustomPainter repainting off `viewportChanges`: that would repaint
/// every mounted tile's mark on every tick, where this repaints only the
/// tiles whose region actually moved.
class _TileViewportFrame extends StatefulWidget {
  const _TileViewportFrame({
    required this.viewerController,
    required this.pageIndex,
    required this.currentColor,
    required this.idleColor,
    required this.indicator,
    required this.thumbnail,
    required this.overlays,
  });

  final PdfViewerController viewerController;
  final int pageIndex;
  final Color currentColor;
  final Color idleColor;
  final Color indicator;
  final Widget thumbnail;
  final List<Widget> overlays;

  @override
  State<_TileViewportFrame> createState() => _TileViewportFrameState();
}

class _TileViewportFrameState extends State<_TileViewportFrame> {
  late bool _current;
  Rect? _region;

  @override
  void initState() {
    super.initState();
    _read();
    _listen(widget.viewerController);
  }

  @override
  void didUpdateWidget(_TileViewportFrame old) {
    super.didUpdateWidget(old);
    if (!identical(old.viewerController, widget.viewerController)) {
      _unlisten(old.viewerController);
      _listen(widget.viewerController);
    }
    _read();
  }

  @override
  void dispose() {
    _unlisten(widget.viewerController);
    super.dispose();
  }

  void _listen(PdfViewerController c) => c
    ..addListener(_onViewer)
    ..viewportChanges.addListener(_onViewer);

  void _unlisten(PdfViewerController c) => c
    ..removeListener(_onViewer)
    ..viewportChanges.removeListener(_onViewer);

  void _read() {
    _current = widget.viewerController.currentPage == widget.pageIndex;
    _region = widget.viewerController.visiblePageRegion(widget.pageIndex);
  }

  void _onViewer() {
    final current = widget.viewerController.currentPage == widget.pageIndex;
    final region = widget.viewerController.visiblePageRegion(widget.pageIndex);
    if (current == _current && region == _region) return;
    setState(() {
      _current = current;
      _region = region;
    });
  }

  @override
  Widget build(BuildContext context) {
    final current = _current;
    final viewport = _region;
    // Container, not DecoratedBox: the border must inset the child (Container
    // adds the decoration's padding), or the full-bleed thumbnail paints over
    // the 1-2px ring and neither the current-page outline nor the hairline
    // shows
    return Container(
      decoration: BoxDecoration(
        border: Border.all(
          color: current ? widget.currentColor : widget.idleColor,
          width: current ? 2 : 1,
        ),
      ),
      child: Stack(children: [
        widget.thumbnail,
        if (viewport != null)
          Positioned.fill(
            child: CustomPaint(
              painter: _ViewportPainter(viewport, widget.indicator),
            ),
          ),
        ...widget.overlays,
      ]),
    );
  }
}

class _ViewportPainter extends CustomPainter {
  const _ViewportPainter(this.region, this.color);

  final Rect region;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTRB(
      region.left * size.width,
      region.top * size.height,
      region.right * size.width,
      region.bottom * size.height,
    );
    canvas
      ..drawRect(rect, Paint()..color = color.withValues(alpha: 0.10))
      ..drawRect(
          rect.deflate(0.75),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = color);
  }

  @override
  bool shouldRepaint(_ViewportPainter old) =>
      old.region != region || old.color != color;
}
