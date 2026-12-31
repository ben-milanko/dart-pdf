import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:pdf_cos/pdf_cos.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:pdf_graphics/pdf_graphics.dart';

import 'editing/editing_bookmarks.dart';
import 'editing/editing_controller.dart';
import 'editing/editing_interaction.dart';
import 'editing/editing_menu.dart';
import 'editing/editing_preferences.dart';
import 'editing/editing_thumbnails.dart';
import 'editing/page_menu_action.dart';
import 'l10n/pdf_l10n.dart';
import 'page_number_field.dart';
import 'performance_policy.dart';
import 'pdf_reflow_view.dart';
import 'pdf_viewer.dart';
import 'preview_cache.dart';
import 'raster_warm.dart';
import 'progressive_source.dart';
import 'raster_cache.dart';
import 'search_panel.dart';
import 'shell_chrome.dart';
import 'shell_session.dart';
import 'theme.dart';
import 'tile_raster_backend.dart';
import 'design/auto_hide_chrome.dart';
import 'design/editor_presenter.dart';
import 'design/editor_theme.dart';
import 'design/header_parts.dart';

/// Which pieces of chrome a [PdfReader] shows. Everything defaults on;
/// turn features off rather than rebuilding the layout by hand.
class PdfReaderFeatures {
  const PdfReaderFeatures({
    this.headerBar = true,
    this.search = true,
    this.pageNumber = true,
    this.thumbnails = true,
    this.bookmarks = true,
    this.viewOptions = true,
    this.pageColorEditable = true,
    this.fillForms = true,
    this.autoHideChrome = true,
  });

  /// Just the pages: no header bar and no panels.
  const PdfReaderFeatures.none()
      : this(
          headerBar: false,
          search: false,
          pageNumber: false,
          thumbnails: false,
          bookmarks: false,
          viewOptions: false,
        );

  /// The slim bar above the viewer. With it off the remaining features
  /// lose their buttons, so most are moot - panels still follow the
  /// persisted preferences.
  final bool headerBar;

  /// The search field (with live results stepping) and the ⌘F/Ctrl+F
  /// shortcut.
  final bool search;

  /// The editable "page / count" field.
  final bool pageNumber;

  /// The page-thumbnail sidebar and its header toggle. Read-only here:
  /// tiles navigate, but pages can't be reordered or deleted.
  final bool thumbnails;

  /// The PDF bookmarks/outline sidebar and its header toggle. Read-only
  /// here: items navigate but cannot be authored.
  final bool bookmarks;

  /// The view-options menu: annotation visibility, form-field
  /// highlight, and page (paper) color - display settings only.
  final bool viewOptions;

  /// Whether the view-options menu offers "Page color…". With it false
  /// the paper color can't be changed from the UI - for hosts that set
  /// the page color from the document programmatically and lock it.
  final bool pageColorEditable;

  /// Whether form fields can be filled in (text entry, check boxes,
  /// radio buttons, drop-downs) - the only document mutation the reader
  /// allows, since forms are made to be filled. Filled values live in
  /// the reader's session for the life of the widget; surfacing them as
  /// bytes (to save) needs the full [PdfEditorView]. Off makes the
  /// reader strictly display-only.
  final bool fillForms;

  /// Whether, on a compact (phone) layout, the header slides away while the
  /// user scrolls on through the document and comes back on a scroll back
  /// or a tap on the page. It stays put while a panel sheet is open or the
  /// header has focus. Wide layouts never hide it. See
  /// [PdfEditorFeatures.autoHideChrome].
  final bool autoHideChrome;
}

/// A drop-in, view-only PDF widget: the [PdfViewer] plus a slim header
/// with search, a page-number field, view options, and a navigational
/// thumbnail sidebar. No editing - for the full editor, use
/// [PdfEditorView].
///
/// ```dart
/// PdfReader(bytes: pdfBytes)
/// ```
///
/// All chrome follows the ambient Material [Theme]; the viewer's own
/// colors can be tuned with [viewerTheme] (or an inherited
/// [PdfViewerTheme]). Features toggle off via [features]. Display
/// preferences (panel visibility and widths, page color) persist on the
/// device through [PdfEditingPreferences] - pass [preferences] to share
/// one instance across widgets, or leave null for a self-contained one.
///
/// The widget is a plain body: give it bounded space (a [Scaffold]
/// body, an [Expanded]...). Swapping [bytes] for a different document
/// reopens in place.
///
/// ## Progressive open from a source
///
/// [PdfReader.source] points the reader at a [PdfByteSource] (an HTTP URL via
/// [PdfHttpByteSource], a host's own file or cloud source) and paints page one
/// from ranged reads before the whole file has downloaded, then swaps the
/// complete buffer in behind the scenes:
///
/// ```dart
/// PdfReader.source(
///   PdfHttpByteSource(Uri.parse(url)),
///   documentId: url,
///   onProgress: (received, total) => setDownloadFraction(received, total),
/// )
/// ```
class PdfReader extends StatefulWidget {
  const PdfReader({
    super.key,
    required Uint8List this.bytes,
    this.documentId,
    this.controller,
    this.preferences,
    this.viewMode,
    this.performance,
    this.tileRasterBackend = const PdfCanvasTileRasterBackend(),
    this.autoRenderWorker = true,
    this.features = const PdfReaderFeatures(),
    this.onAction,
    this.onAnnotationTap,
    this.onLaunchUrl,
    this.onShareReflowImage,
    this.pageOverlayBuilder,
    this.textMenuBuilder,
    this.textMenuEntries,
    this.contextMenuEnabled = true,
    this.onContextMenuRequested,
    this.pageMenuActionsBuilder,
    this.pageThumbnailOverlayBuilder,
    this.pageLayout = const PdfPageLayout.verticalContinuous(),
    this.initialFit = PdfViewerFit.page,
    this.backgroundColor,
    this.pageColor,
    this.viewerTheme,
    this.rasterCache,
    this.textCache,
    this.pagePreviewLodPolicy = const PdfPagePreviewLodPolicy(),
    this.pageRasterCachePolicy = const PdfPageRasterCachePolicy(),
    this.pageRasterWarmPolicy = const PdfPageRasterWarmPolicy.disabled(),
    this.presenter,
    this.headerBuilder,
    this.viewerShortcuts,
  })  : source = null,
        options = const PdfSourceLoadOptions(
          firstPaintPages: 1,
          completeFirstPaintPageTree: false,
        ),
        onProgress = null,
        onFirstPaint = null,
        loadingBuilder = null,
        errorBuilder = null;

  /// A view-only reader that opens progressively from a [PdfByteSource].
  ///
  /// Page one paints from a sparse first-paint open ([options],
  /// defaulting to the first page) while the rest of the file downloads in the
  /// background; when it lands the full buffer swaps in place. Pass a stable
  /// [documentId] (the URL or path) so remembered scroll/zoom survive the swap.
  /// [onProgress] reports the background read; [onFirstPaint] fires when
  /// the first page is ready. Falls back to a plain full read (no early paint)
  /// when the source can't serve useful ranges. The in-flight load is cancelled
  /// when the widget is disposed; the [source] is host-owned and not closed.
  const PdfReader.source(
    PdfByteSource this.source, {
    super.key,
    this.options = const PdfSourceLoadOptions(
      firstPaintPages: 1,
      completeFirstPaintPageTree: false,
    ),
    this.documentId,
    this.onProgress,
    this.onFirstPaint,
    this.loadingBuilder,
    this.errorBuilder,
    this.controller,
    this.preferences,
    this.viewMode,
    this.performance,
    this.tileRasterBackend = const PdfCanvasTileRasterBackend(),
    this.autoRenderWorker = true,
    this.features = const PdfReaderFeatures(),
    this.onAction,
    this.onAnnotationTap,
    this.onLaunchUrl,
    this.onShareReflowImage,
    this.pageOverlayBuilder,
    this.textMenuBuilder,
    this.textMenuEntries,
    this.contextMenuEnabled = true,
    this.onContextMenuRequested,
    this.pageMenuActionsBuilder,
    this.pageThumbnailOverlayBuilder,
    this.pageLayout = const PdfPageLayout.verticalContinuous(),
    this.initialFit = PdfViewerFit.page,
    this.backgroundColor,
    this.pageColor,
    this.viewerTheme,
    this.rasterCache,
    this.textCache,
    this.pagePreviewLodPolicy = const PdfPagePreviewLodPolicy(),
    this.pageRasterCachePolicy = const PdfPageRasterCachePolicy(),
    this.pageRasterWarmPolicy = const PdfPageRasterWarmPolicy.disabled(),
    this.presenter,
    this.headerBuilder,
    this.viewerShortcuts,
  }) : bytes = null;

  /// The PDF to show. Replacing it (by identity) opens the new
  /// document in place. Null when opened from a [source].
  final Uint8List? bytes;

  /// The source to open progressively (via [PdfReader.source]); null for the
  /// byte-based reader.
  final PdfByteSource? source;

  /// First-paint tuning for the [source] open. See
  /// [PdfProgressiveSourceBuilder.options].
  final PdfSourceLoadOptions options;

  /// Background full-read progress for the [source] open, `(received, total)`.
  final void Function(int received, int? total)? onProgress;

  /// Fires when the first page painted from the [source].
  final VoidCallback? onFirstPaint;

  /// Shown while the first-paint bytes are still loading (source mode only).
  final WidgetBuilder? loadingBuilder;

  /// Shown when a [source] open fails before any page could paint.
  final Widget Function(BuildContext context, Object error)? errorBuilder;

  /// Optional persistent on-disk preview cache (see [PdfRasterCache]).
  /// Keyed by [documentId] (or the bytes' [pdfContentKey]), so reopening
  /// a previously-seen document paints soft page content immediately.
  /// Share one instance across the app to pool its byte budget.
  final PdfRasterCache? rasterCache;

  /// Optional persistent on-disk text cache (see [PdfPageTextCache]). Keyed
  /// by [documentId], so reopening a document searches it without re-walking
  /// every page's content stream.
  final PdfPageTextCache? textCache;

  /// Intermediate fast-scroll preview levels and their shared memory budget.
  /// See [PdfViewer.pagePreviewLodPolicy].
  final PdfPagePreviewLodPolicy pagePreviewLodPolicy;

  /// Memory policy for exact full-resolution rasters of previously visited
  /// pages. See [PdfViewer.pageRasterCachePolicy].
  final PdfPageRasterCachePolicy pageRasterCachePolicy;

  /// Whether idle time is spent baking exact page rasters ahead of
  /// navigation. See [PdfViewer.pageRasterWarmPolicy].
  final PdfPageRasterWarmPolicy pageRasterWarmPolicy;

  /// How the reader presents its menus, sheets, notices and prompts.
  /// Installs a [PdfEditorScope] over the reader; null uses the nearest
  /// scope above it (or the stock presenter).
  final PdfEditorPresenter? presenter;

  /// Builds the header bar from the stock [PdfHeaderParts] - the page
  /// number, zoom, search, view options and panel switch - for a host that
  /// lays out its own header (its app bar, a platform nav bar), exactly as
  /// [PdfEditorView.headerBuilder] does. The reader has no save button, so
  /// [PdfHeaderParts.save] is always null. Null builds the stock header
  /// ([PdfHeaderParts.stock]). Ignored when [PdfReaderFeatures.headerBar]
  /// is off.
  final PdfHeaderBuilder? headerBuilder;

  /// The viewer's key bindings - see [PdfViewer.shortcuts]. Null keeps the
  /// stock ones ([pdfViewerDefaultShortcuts]).
  final Map<ShortcutActivator, Intent>? viewerShortcuts;

  /// A stable identifier for this document, used to remember its scroll
  /// position and zoom across sessions (persisted in [preferences]). Null
  /// derives a key from the bytes; pass a file path or URL when you have
  /// one, so the position survives the bytes being re-read.
  final String? documentId;

  /// Optional external viewer controller, for hosts that navigate or
  /// search programmatically.
  final PdfViewerController? controller;

  /// The persisted display preferences. Defaults to a private instance.
  final PdfEditingPreferences? preferences;

  /// The window's live view mode (pages / reflow).
  ///
  /// The mode belongs to the window, not to the process: a host with more
  /// than one window creates one [PdfViewModeController] per window and
  /// passes the same one to every shell that window builds, so switching this
  /// one to reflow leaves the other windows on their own mode. Null makes the
  /// reader own a controller seeded from - and written back to - the
  /// preferences, which is what a single-window host wants.
  final PdfViewModeHolder? viewMode;

  /// Optional adaptive/fixed performance controller. Null creates an owned
  /// Auto controller. Pass one to select fixed worker settings at runtime or
  /// expose [PdfPerformanceController.diagnostics] in host UI.
  final PdfPerformanceController? performance;

  /// See [PdfViewer.tileRasterBackend].
  final PdfTileRasterBackend tileRasterBackend;

  /// Whether the reader starts an off-main-thread page render worker.
  ///
  /// Defaults to true. [PdfReader.source] temporarily disables it for the
  /// sparse first-paint buffer: that buffer has the full file's address space,
  /// so handing it to a worker can copy hundreds of megabytes before page one
  /// appears. The complete-buffer handoff turns the worker back on.
  final bool autoRenderWorker;

  final PdfReaderFeatures features;

  /// See [PdfViewer.onAction].
  final PdfActionHandler? onAction;

  /// See [PdfViewer.onAnnotationTap].
  final PdfAnnotationTapHandler? onAnnotationTap;

  /// See [PdfViewer.onLaunchUrl].
  final PdfUrlLauncher? onLaunchUrl;

  /// Saves or shares a figure the reader taps to open fullscreen in the text
  /// reflow view (see [PdfReflowView.onShareImage]). Null still allows
  /// fullscreen pan/pinch-zoom viewing; it just hides the share action.
  final PdfReflowImageShareHandler? onShareReflowImage;

  /// See [PdfViewer.pageOverlayBuilder].
  final PdfPageOverlayBuilder? pageOverlayBuilder;

  /// See [PdfViewer.textMenuBuilder]. A reader has no editing session,
  /// so the request's controller is always null here.
  final PdfTextMenuBuilder? textMenuBuilder;

  /// See [PdfViewer.textMenuEntries]: rewrites the text menu's rows.
  final PdfTextMenuEntriesBuilder? textMenuEntries;

  /// See [PdfViewer.contextMenuEnabled].
  final bool contextMenuEnabled;

  /// See [PdfViewer.onContextMenuRequested].
  final PdfContextMenuHost? onContextMenuRequested;

  /// Adds host entries to the right-click menu on each page thumbnail in the
  /// reader's sidebar strip. The reader allows no page edits, so these are the
  /// only rows that menu shows, and it opens only when this is set. Called per
  /// right-click with the clicked page; see [PdfPageMenuActionsBuilder].
  final PdfPageMenuActionsBuilder? pageMenuActionsBuilder;

  /// Adds host widgets over each page thumbnail, in both the sidebar strip
  /// and the grid view - status badges, counts, review marks. Called per
  /// tile with its page; see [PdfPageThumbnailOverlayBuilder]. Null adds none.
  final PdfPageThumbnailOverlayBuilder? pageThumbnailOverlayBuilder;

  /// See [PdfViewer.pageLayout].
  final PdfPageLayout pageLayout;

  /// See [PdfViewer.initialFit].
  final PdfViewerFit initialFit;

  /// See [PdfViewer.backgroundColor].
  final Color? backgroundColor;

  /// The paper color. Null follows the persisted preference (white by
  /// default); setting it pins the color and hides nothing else.
  final Color? pageColor;

  /// Viewer colors (selection, search matches, scrollbar...). Null
  /// uses an inherited [PdfViewerTheme] or the stock look.
  final PdfViewerThemeData? viewerTheme;

  @override
  State<PdfReader> createState() => _PdfReaderState();
}

class _PdfReaderState extends State<PdfReader> {
  late PdfShellSessionLifecycle _shell;

  /// Whether the header shows on a compact layout - see
  /// [PdfReaderFeatures.autoHideChrome].
  late final _chrome = PdfChromeAutoHide(
    contentScale: () => _viewer.scrollScale,
    onHeaderResized: (dy) => _viewer.holdPageThroughHeader(dy),
  );

  PdfEditingController get _session => _shell.session;
  PdfViewerController get _viewer => _shell.viewer;
  PdfEditingPreferences get _prefs => _shell.preferences;
  PdfPerformanceController get _performance => _shell.performance;
  String get _documentKey => _shell.documentKey!;
  TextEditingController get _searchField => _shell.searchController;
  FocusNode get _searchFocus => _shell.searchFocus;

  bool get _isSource => widget.source != null;

  /// Owned only when the host passes no view mode of its own - a
  /// single-window host, where the mode may as well follow the preferences
  /// it is persisted in.
  PdfViewModeController? _ownedViewMode;

  PdfViewModeHolder get _viewMode => widget.viewMode ?? _ownedViewMode!;

  /// Keeps the owned controller in step with who owns the mode and which
  /// preferences it persists into - both can change under a live reader.
  void _syncOwnedViewMode() {
    final owned = _ownedViewMode;
    if (widget.viewMode != null) {
      _ownedViewMode = null;
      owned?.dispose();
      return;
    }
    if (owned != null && identical(owned.preferences, _prefs)) return;
    // The window's mode outlives the swap; only where it persists changes.
    _ownedViewMode = PdfViewModeController(
        preferences: _prefs, initialMode: owned?.viewMode);
    owned?.dispose();
  }

  @override
  void initState() {
    super.initState();
    // In source mode the shell is owned by the inner byte-based PdfReader the
    // progressive builder mounts once the first-paint bytes arrive.
    if (_isSource) return;
    _shell = PdfShellSessionLifecycle(
      bytes: widget.bytes,
      controller: null,
      preferences: widget.preferences,
      viewerController: widget.controller,
      performance: widget.performance,
      documentId: widget.documentId,
      renderWorkerEnabled: widget.autoRenderWorker,
    );
    _syncOwnedViewMode();
  }

  @override
  void didUpdateWidget(PdfReader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_isSource) return;
    _shell.update(
      bytes: widget.bytes,
      controller: null,
      preferences: widget.preferences,
      viewerController: widget.controller,
      performanceController: widget.performance,
      documentId: widget.documentId,
      renderWorkerEnabled: widget.autoRenderWorker,
    );
    _syncOwnedViewMode();
  }

  @override
  void dispose() {
    _chrome.dispose();
    _ownedViewMode?.dispose();
    if (!_isSource) _shell.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => pdfInstallPresenter(context,
      presenter: widget.presenter,
      // built below the presenter scope and the host wrapper, so its theme
      // and localizations lookups see them
      child: Builder(builder: _buildReader));

  /// The header: the host's [PdfReader.headerBuilder] over the stock
  /// [PdfHeaderParts], or the stock bar. Each part is built once and shared
  /// by the stock bar and the parts, like [PdfEditorView]'s header.
  Widget _buildHeader(
    BuildContext context, {
    required PdfEditingPreferences prefs,
    required bool reflowActive,
    required bool showThumbnails,
    required bool compact,
  }) {
    final features = widget.features;
    final l = pdfL10n(context);
    final search = features.search && !reflowActive
        ? PdfSearchField(
            controller: _viewer,
            searchController: _searchField,
            focusNode: _searchFocus,
            preferences: prefs,
          )
        : null;
    final pageNumber = features.pageNumber && !reflowActive
        ? Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: PdfPageNumberField(controller: _viewer),
          )
        : null;
    final zoom = reflowActive ? null : PdfShellZoomControl(controller: _viewer);
    final viewOptions = features.viewOptions
        ? PdfShellViewOptionsButton(
            preferences: prefs,
            viewMode: _viewMode,
            reflow: true,
            pageColor: features.pageColorEditable)
        : null;
    final panelSwitch = PdfShellPanelSwitch(
      key: const ValueKey('pdf-shell-panels'),
      items: [
        if (features.thumbnails)
          PdfShellPanelItem(
            key: const ValueKey('pdf-shell-thumbnails-toggle'),
            icon: Icons.grid_view,
            tooltip: l.shellPanelPages,
            selected: showThumbnails,
            onPressed: () => prefs.showThumbnailSidebar = !showThumbnails,
          ),
        if (features.bookmarks)
          PdfShellPanelItem(
            key: const ValueKey('pdf-shell-bookmarks-toggle'),
            icon: Icons.bookmarks_outlined,
            tooltip: l.shellPanelBookmarks,
            selected: prefs.showBookmarkSidebar,
            onPressed: () =>
                prefs.showBookmarkSidebar = !prefs.showBookmarkSidebar,
          ),
      ],
    );
    final sheetChildren = <Widget>[if (zoom != null) zoom];
    final compactControls = <PdfShellControlItem>[
      // Pages / Reflow as one exclusive choice, at one tap. The reader
      // offers no page grid, so the set is a pair.
      ...pdfShellViewModeControls(context, viewMode: _viewMode, reflow: true),
      if (features.viewOptions)
        PdfShellControlItem(
          key: const ValueKey('pdf-shell-view-options'),
          group: PdfShellControlGroup.actions,
          icon: Icons.display_settings_outlined,
          label: l.shellSettings,
          onPressed: () {
            showPdfShellViewOptionsSheet(
              context,
              preferences: prefs,
              pageColor: features.pageColorEditable,
            );
          },
        ),
      if (features.thumbnails)
        PdfShellControlItem(
          group: PdfShellControlGroup.panels,
          key: const ValueKey('pdf-shell-thumbnails-toggle'),
          icon: Icons.grid_view,
          label: l.shellPanelPages,
          selected: showThumbnails,
          onPressed: () => prefs.showThumbnailSidebar = !showThumbnails,
        ),
      if (features.bookmarks)
        PdfShellControlItem(
          group: PdfShellControlGroup.panels,
          key: const ValueKey('pdf-shell-bookmarks-toggle'),
          icon: Icons.bookmarks_outlined,
          label: l.shellPanelBookmarks,
          selected: prefs.showBookmarkSidebar,
          onPressed: () =>
              prefs.showBookmarkSidebar = !prefs.showBookmarkSidebar,
        ),
    ];
    final stock = PdfShellBar(
      leading: [
        if (search != null) search,
        if (pageNumber != null) pageNumber,
        if (zoom != null) zoom,
      ],
      compactLeading: [
        if (search != null) search,
        if (pageNumber != null) pageNumber,
      ],
      trailing: [
        if (viewOptions != null) viewOptions,
        panelSwitch,
      ],
      compactSheetChildren: sheetChildren,
      compactControls: compactControls,
    );
    final builder = widget.headerBuilder;
    if (builder == null) return stock;
    return builder(
      context,
      PdfHeaderParts(
        compact: compact,
        stock: stock,
        pageNumber: pageNumber,
        zoom: zoom,
        search: search,
        viewOptions: viewOptions,
        panelSwitch: panelSwitch,
        barBuilder: (leading, trailing, color) => PdfShellBar(
            leading: leading,
            trailing: trailing,
            adaptive: false,
            color: color),
        // the reader has no save: [includeSave] has nothing to add
        controlsBuilder: (includeSave) {
          if (compactControls.isEmpty && sheetChildren.isEmpty) return null;
          return PdfShellControlsButton(
              controls: compactControls, sheetChildren: sheetChildren);
        },
      ),
    );
  }

  Widget _buildReader(BuildContext context) {
    if (_isSource) return _buildFromSource();
    final features = widget.features;
    Widget body = LayoutBuilder(builder: (context, constraints) {
      return ListenableBuilder(
        listenable: Listenable.merge([_prefs, _viewMode]),
        builder: (context, _) {
          final prefs = _prefs;
          final reflowActive = _viewMode.viewMode == PdfViewMode.reflow;
          final pageColor = widget.pageColor ?? prefs.pageColor;
          final showThumbnails = pdfShellShowThumbnailSidebar(
              prefs, constraints,
              compactWidth: pdfCompactWidthOf(context));
          // on a narrow screen the strip floats up from the bottom as a
          // sheet instead of docking to the side and crowding the page
          final useSheets = pdfShellUseBottomSheets(constraints,
              compactWidth: pdfCompactWidthOf(context));
          // Pages and Bookmarks stay available in the reflow reading view -
          // they drive it through the shared controller (page taps scroll the
          // reader, the strip tracks the reading position).
          final showThumbnailsPanel = features.thumbnails && showThumbnails;
          final showBookmarksPanel =
              features.bookmarks && prefs.showBookmarkSidebar;

          // Distinct keys for docked vs sheet so the strip is remounted, not
          // reparented, when the breakpoint flips - reparenting reactivates
          // the tiles' Tooltip overlays mid-layout (a RenderObject mutation
          // assertion). See the matching note in pdf_editor_view.dart.
          PdfThumbnailSidebar thumbnails({required bool bottomSheet}) =>
              PdfThumbnailSidebar(
                key: ValueKey(
                    'pdf-shell-thumbnails-${bottomSheet ? 'sheet' : 'docked'}'),
                controller: _session,
                viewerController: _viewer,
                pageColor: pageColor,
                showAnnotations: prefs.showAnnotations,
                hiddenAnnotationSubtypes: prefs.hiddenAnnotationSubtypes,
                allowPageEditing: false,
                pageMenuActionsBuilder: widget.pageMenuActionsBuilder,
                pageThumbnailOverlayBuilder: widget.pageThumbnailOverlayBuilder,
                // group the tiles into the same spreads the viewer shows
                pageLayout: prefs.twoPageView
                    ? widget.pageLayout
                        .withFacing(true, coverPage: prefs.twoPageCoverPage)
                    : widget.pageLayout,
                bottomSheet: bottomSheet,
                // the sheet chrome carries its own close button
                onClose: bottomSheet
                    ? null
                    : () => prefs.showThumbnailSidebar = false,
                renderWorker: _shell.worker,
              );
          PdfBookmarkSidebar bookmarks({required bool bottomSheet}) =>
              PdfBookmarkSidebar(
                key: ValueKey(
                    'pdf-shell-bookmarks-${bottomSheet ? 'sheet' : 'docked'}'),
                controller: _session,
                viewerController: _viewer,
                editable: false,
                bottomSheet: bottomSheet,
                onClose: bottomSheet
                    ? null
                    : () => prefs.showBookmarkSidebar = false,
              );
          final compact = constraints.maxWidth < pdfCompactWidthOf(context);
          final autoHide = features.autoHideChrome && compact;
          // the header stays while a panel sheet it opened is up
          _chrome.pinned = !autoHide ||
              // a screen reader can neither see that the bars have gone nor
              // tap an empty bit of page to call them back
              MediaQuery.accessibleNavigationOf(context) ||
              (useSheets && (showThumbnailsPanel || showBookmarksPanel));
          return Column(children: [
            if (features.headerBar)
              PdfAutoHideBar(
                controller: _chrome,
                edge: AxisDirection.up,
                enabled: autoHide,
                // under the bar, so a header sized by the status-bar inset
                // reads the one the bar holds steady
                child: Builder(
                  builder: (context) => _buildHeader(
                    context,
                    prefs: prefs,
                    reflowActive: reflowActive,
                    showThumbnails: showThumbnails,
                    compact: compact,
                  ),
                ),
              ),
            Expanded(
              child: PdfShellPanelLayout(
                leadingPanels: [
                  if (showThumbnailsPanel && !useSheets)
                    thumbnails(bottomSheet: false),
                  if (showBookmarksPanel && !useSheets)
                    bookmarks(bottomSheet: false),
                ],
                // rebuilds on session changes too: filling a form produces a
                // revision, so the viewer must track _session.document, not
                // the build-time snapshot
                viewer: PdfChromeAutoHideListener(
                  controller: _chrome,
                  child: ListenableBuilder(
                    listenable: _session,
                    builder: (context, _) => reflowActive
                        ? PdfReflowView(
                            document: _session.document,
                            controller: _viewer,
                            onShareImage: widget.onShareReflowImage,
                            backgroundColor: widget.backgroundColor,
                          )
                        : PdfViewer(
                            // PdfViewer binds its controller once, in initState: a host
                            // handing in a different one (its own in place of ours)
                            // gets a fresh viewer bound to it, not one left driving
                            // the replaced controller
                            key: ObjectKey(_viewer),
                            document: _session.document,
                            controller: _viewer,
                            formController:
                                features.fillForms ? _session : null,
                            onAction: widget.onAction,
                            onAnnotationTap: widget.onAnnotationTap,
                            onPlainTap: autoHide ? _chrome.toggle : null,
                            onLaunchUrl: widget.onLaunchUrl,
                            pageOverlayBuilder: widget.pageOverlayBuilder,
                            textMenuBuilder: widget.textMenuBuilder,
                            textMenuEntries: widget.textMenuEntries,
                            contextMenuEnabled: widget.contextMenuEnabled,
                            onContextMenuRequested:
                                widget.onContextMenuRequested,
                            pageLayout: prefs.twoPageView
                                ? widget.pageLayout.withFacing(true,
                                    coverPage: prefs.twoPageCoverPage)
                                : widget.pageLayout,
                            initialFit: widget.initialFit,
                            backgroundColor: widget.backgroundColor,
                            pageColor: pageColor,
                            showAnnotations: prefs.showAnnotations,
                            hiddenAnnotationSubtypes:
                                prefs.hiddenAnnotationSubtypes,
                            showScrollbarChapters: prefs.showScrollbarChapters,
                            highlightFormFields: prefs.highlightFormFields,
                            renderWorker: _shell.worker,
                            autoRenderWorker: widget.autoRenderWorker,
                            performance: _performance,
                            tileRasterBackend: widget.tileRasterBackend,
                            rasterCache: widget.rasterCache,
                            textCache: widget.textCache,
                            pagePreviewLodPolicy: widget.pagePreviewLodPolicy,
                            pageRasterCachePolicy: widget.pageRasterCachePolicy,
                            pageRasterWarmPolicy: widget.pageRasterWarmPolicy,
                            documentId: _documentKey,
                            shortcuts: widget.viewerShortcuts,
                          ),
                  ),
                ),
                bottomSheets: [
                  if (useSheets && showThumbnailsPanel)
                    PdfPanelBottomSheet(
                      key: const ValueKey('pdf-shell-thumbnails-sheet'),
                      title: pdfL10n(context).shellPanelPages,
                      closeKey:
                          const ValueKey('pdf-shell-thumbnails-sheet-close'),
                      onClose: () => prefs.showThumbnailSidebar = false,
                      child: thumbnails(bottomSheet: true),
                    ),
                  if (useSheets && showBookmarksPanel)
                    PdfPanelBottomSheet(
                      key: const ValueKey('pdf-shell-bookmarks-sheet'),
                      title: pdfL10n(context).shellPanelBookmarks,
                      closeKey:
                          const ValueKey('pdf-shell-bookmarks-sheet-close'),
                      onClose: () => prefs.showBookmarkSidebar = false,
                      child: bookmarks(bottomSheet: true),
                    ),
                ],
              ),
            ),
          ]);
        },
      );
    });
    if (widget.viewerTheme != null) {
      body = PdfViewerTheme(data: widget.viewerTheme!, child: body);
    }
    if (features.headerBar && features.search) {
      body = CallbackShortcuts(
        bindings: _shell.searchShortcuts(enabled: true),
        child: body,
      );
    }
    return body;
  }

  /// The progressive-open path: paint page one from the sparse first-paint
  /// buffer, then swap the full buffer in place. The inner byte-based
  /// [PdfReader] owns the session/worker, so it reopens in place across the
  /// swap and (with a stable [PdfReader.documentId]) keeps its scroll position.
  Widget _buildFromSource() {
    return PdfProgressiveSourceBuilder(
      source: widget.source!,
      options: widget.options,
      onProgress: widget.onProgress,
      onFirstPaint: widget.onFirstPaint,
      loadingBuilder: widget.loadingBuilder,
      errorBuilder: widget.errorBuilder,
      builder: (context, bytes, complete) => PdfReader(
        bytes: bytes,
        documentId: widget.documentId,
        controller: widget.controller,
        preferences: widget.preferences,
        viewMode: widget.viewMode,
        performance: widget.performance,
        tileRasterBackend: widget.tileRasterBackend,
        autoRenderWorker: complete && widget.autoRenderWorker,
        features: widget.features,
        onAction: widget.onAction,
        onAnnotationTap: widget.onAnnotationTap,
        onLaunchUrl: widget.onLaunchUrl,
        pageMenuActionsBuilder: widget.pageMenuActionsBuilder,
        pageThumbnailOverlayBuilder: widget.pageThumbnailOverlayBuilder,
        pageOverlayBuilder: widget.pageOverlayBuilder,
        pageLayout: widget.pageLayout,
        initialFit: widget.initialFit,
        backgroundColor: widget.backgroundColor,
        pageColor: widget.pageColor,
        viewerTheme: widget.viewerTheme,
        headerBuilder: widget.headerBuilder,
        viewerShortcuts: widget.viewerShortcuts,
        // The first-paint buffer only holds the first page(s); its later pages
        // render blank (and its text extracts empty). Keep the persistent
        // content-keyed caches off until the full buffer lands so those blanks
        // aren't written under the document's stable id and served back after
        // the swap (and across app restarts).
        rasterCache: complete ? widget.rasterCache : null,
        textCache: complete ? widget.textCache : null,
      ),
    );
  }
}
