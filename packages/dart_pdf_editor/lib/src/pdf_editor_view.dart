import 'dart:async' show unawaited;

import 'package:flutter/foundation.dart' show defaultTargetPlatform, mapEquals;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:pdf_cos/pdf_cos.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:pdf_graphics/pdf_graphics.dart';

import 'design/pdf_icon.dart';
import 'editing/editing_bookmarks.dart';
import 'editing/editing_annotation_library.dart';
import 'editing/editing_controller.dart';
import 'editing/editing_interaction.dart';
import 'editing/editing_markups.dart';
import 'editing/editing_menu.dart';
import 'editing/editing_panel.dart';
import 'editing/editor_panel.dart';
import 'editing/editing_pencil.dart';
import 'editing/editing_preferences.dart';
import 'editing/editing_properties.dart';
import 'editing/page_menu_action.dart';
import 'editing/editing_sidebar.dart';
import 'editing/editing_stamps.dart';
import 'editing/editing_thumbnail_drop.dart';
import 'editing/editing_thumbnails.dart';
import 'editing/editing_tool_catalog.dart';
import 'editing/editing_toolbar.dart';
import 'editing/editor_commands.dart';
import 'editing/text_prompt.dart';
import 'editing/text_style_prompt.dart';
import 'editing/tool_shortcuts.dart';
import 'insert_pages_dialog.dart';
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
import 'design/header_parts.dart';
import 'design/editor_theme.dart';

/// Builds the editing toolbar for [PdfEditorView].
///
/// Hosts can return [PdfEditingToolbar] with their own configuration, wrap it,
/// or replace it entirely with custom Material chrome that drives the supplied
/// [PdfEditingController] and [PdfViewerController]. Returning null hides the
/// toolbar for this build while leaving editing gestures and keyboard shortcuts
/// active.
typedef PdfEditorToolbarBuilder = Widget? Function(
  BuildContext context,
  PdfEditingController controller,
  PdfViewerController viewerController,
);

/// Which pieces of chrome a [PdfEditorView] shows. Everything defaults
/// on; turn features off rather than rebuilding the layout by hand.
class PdfEditorFeatures {
  const PdfEditorFeatures({
    this.headerBar = true,
    this.search = true,
    this.searchResultsPanel = true,
    this.pageNumber = true,
    this.author = true,
    this.authorEditable = true,
    this.viewOptions = true,
    this.reflowView = true,
    this.pageColorEditable = true,
    this.thumbnails = true,
    this.bookmarks = true,
    this.pageEditing = true,
    this.annotationSidebar = true,
    this.annotationLibrary = true,
    this.markupsList = true,
    this.propertiesPanel = true,
    this.toolbar = true,
    this.markup = true,
    this.undoRedo = true,
    this.colorControls = true,
    this.styleControls = true,
    this.flatten = true,
    this.colorProcessing = true,
    this.pencilEraserToggle = true,
    this.autoHideChrome = true,
    this.tools,
    this.toolGroups,
  });

  /// The slim bar above the viewer (search, page number, panel
  /// toggles). With it off, panels still follow the persisted
  /// preferences - they just lose their toggles.
  final bool headerBar;

  /// The search field, the ⌘F/Ctrl+F shortcut, and (with
  /// [searchResultsPanel]) the results panel.
  final bool search;

  /// The dockable search-results panel and its toggle.
  final bool searchResultsPanel;

  /// The editable "page / count" field.
  final bool pageNumber;

  /// The author-name button; the name stamps new annotations' /T.
  final bool author;

  /// Whether the properties panel's "Author" row is shown, letting the
  /// user edit a selected annotation's author. Independent of [author]
  /// (the header button), so a host that sets the author
  /// programmatically can lock it while leaving the button as it likes.
  final bool authorEditable;

  /// The view-options menu: annotation visibility, form-field
  /// highlight, text reflow, page (paper) color, cursor guides, and the snap
  /// grid - display and interaction settings only.
  final bool viewOptions;

  /// Whether the view-options menu offers "Reflow text". Reflow is a
  /// display-only reading view over the current document revision; while it
  /// is active, canvas-bound editing panels and the editing toolbar are
  /// hidden because there is no page canvas to manipulate.
  final bool reflowView;

  /// Whether the view-options menu offers "Page color…". With it false
  /// the paper color can't be changed from the UI - for hosts that set
  /// the page color from the document programmatically and lock it.
  final bool pageColorEditable;

  /// The page-thumbnail sidebar and its toggle.
  final bool thumbnails;

  /// The PDF bookmarks/outline sidebar and its toggle.
  final bool bookmarks;

  /// Whether the thumbnail strip can reorder (drag) and delete pages.
  final bool pageEditing;

  /// The annotation-list sidebar and its toggle.
  final bool annotationSidebar;

  /// The markups list - every markup in the document as a sortable table -
  /// and its toggle.
  final bool markupsList;

  /// The reusable annotation-library panel and its toggle.
  final bool annotationLibrary;

  /// The annotation properties panel and its toggle.
  final bool propertiesPanel;

  /// The floating, edge-dockable editing toolbar.
  final bool toolbar;

  /// The toolbar's text-markup buttons (highlight, underline...).
  final bool markup;

  /// The toolbar's undo/redo buttons (⌘Z works regardless).
  final bool undoRedo;

  /// The toolbar's color controls: the palette swatches, the "More
  /// colors…" picker, the eyedropper, and the text-box fill/border color
  /// rows in the style popup. Split from [styleControls] so a
  /// color-locked session can hide the color changer while keeping
  /// stroke/opacity/font editable - pass `colorControls: false,
  /// styleControls: true`.
  final bool colorControls;

  /// The toolbar's style popup (stroke width, opacity, and font
  /// controls). Independent of [colorControls].
  final bool styleControls;

  /// The toolbar's document-wide annotation and form-field flatten button.
  final bool flatten;

  /// The toolbar's "Color processing" action: find and replace page-content
  /// drawing colors across selected pages or the whole document.
  final bool colorProcessing;

  /// Whether the Apple Pencil's hardware double-tap toggles the eraser
  /// (iOS only; a no-op elsewhere, where the gesture doesn't exist). The
  /// shell binds the native gesture via [PdfPencilInteraction]; see
  /// [PdfEditingController.togglePencilEraser].
  final bool pencilEraserToggle;

  /// Whether, on a compact (phone) layout, the header and the docked
  /// toolbar slide away while the user scrolls on through the document and
  /// come back on a scroll back or a tap on the page - the immersive reading
  /// mobile PDF apps offer. The chrome stays put while a tool is armed,
  /// something is selected, a panel sheet is open or the header has focus.
  /// Wide layouts never hide it.
  final bool autoHideChrome;

  /// The tool buttons to offer, null meaning all of them. See
  /// [PdfEditingToolbar.tools].
  final Set<PdfEditTool>? tools;

  /// The tool *types* (dock groups - Select, Markup, Draw, Shapes,
  /// Insert, Measure, Edit) to offer, null meaning all of them. This is
  /// the way to disable a whole tool type at once. See
  /// [PdfEditingToolbar.groups].
  final Set<PdfEditToolGroup>? toolGroups;
}

/// A drop-in PDF editor: the [PdfViewer] with every editing tool wired
/// up - header with search and panel toggles, thumbnail/annotation/
/// properties panels, and the bottom editing toolbar. For a view-only
/// widget, use [PdfReader].
///
/// ```dart
/// PdfEditorView(
///   bytes: pdfBytes,
///   onSave: (bytes) => File('out.pdf').writeAsBytes(bytes),
/// )
/// ```
///
/// All chrome follows the ambient Material [Theme]; the viewer's own
/// colors can be tuned with [viewerTheme] (or an inherited
/// [PdfViewerTheme]). Features and tools toggle off via [features].
/// Tool styles, panel visibility/widths, and display settings persist
/// on the device through [PdfEditingPreferences] - pass [preferences]
/// to share one instance across widgets, or leave null for a
/// self-contained one.
///
/// The widget owns the edit session (undo/redo, revisions). Hosts that
/// need programmatic access pass their own [controller] instead of
/// [bytes] - exactly one of the two must be given. [onSave] receives
/// the current revision's bytes from the toolbar's save button or the
/// ⌘S / Ctrl+S shortcut. [onSaveAs] receives the same bytes from
/// ⌘⇧S / Ctrl+Shift+S; [onDocumentChanged] fires after every revision
/// (edit, undo, redo) for hosts that autosave.
///
/// The widget is a plain body: give it bounded space (a [Scaffold]
/// body, an [Expanded]...). Swapping [bytes] for a different document
/// opens a fresh session in place.
class PdfEditorView extends StatefulWidget {
  const PdfEditorView({
    super.key,
    this.bytes,
    this.documentId,
    this.controller,
    this.viewerController,
    this.preferences,
    this.viewMode,
    this.performance,
    this.tileRasterBackend = const PdfCanvasTileRasterBackend(),
    this.autoRenderWorker = true,
    this.features = const PdfEditorFeatures(),
    this.onSave,
    this.onSaveAs,
    this.showSaveButton = true,
    this.saveButtonIcon = Icons.save_alt,
    this.saveButtonLabel,
    this.alwaysAllowSave = false,
    this.onDocumentChanged,
    this.onPickPdfToInsert,
    this.onPickPdfFilesToInsert,
    this.onExportPages,
    this.pageMenuActionsBuilder,
    this.pageThumbnailOverlayBuilder,
    this.onSplitPages,
    this.thumbnailDropController,
    this.onAction,
    this.onAnnotationTap,
    this.pageOverlayBuilder,
    this.annotationMenuBuilder,
    this.textMenuBuilder,
    this.annotationMenuEntries,
    this.textMenuEntries,
    this.formFieldMenuEntries,
    this.contextMenuEnabled = true,
    this.showSelectionChip = true,
    this.showInlineTextStyleChip = true,
    this.onContextMenuRequested,
    this.formImagePicker,
    this.imagePicker,
    this.systemPdfPasteProvider,
    this.systemImagePasteProvider,
    this.systemImagePasteOverridesLocalClipboard = false,
    this.systemTextPasteProvider,
    this.onExportSelectedContentImage,
    this.onExportCustomStamps,
    this.onExportMarkups,
    this.onImportCustomStamps,
    this.customStamps = const [],
    this.fontPicker,
    this.onSnapshot,
    this.onPlaceSignature,
    this.onShareReflowImage,
    this.textPrompt,
    this.styledTextPrompt,
    this.presenter,
    this.palette = PdfEditingToolbar.defaultPalette,
    this.toolShortcuts = pdfEditToolShortcuts,
    this.toolbarLeading = const [],
    this.toolbarTrailing = const [],
    this.toolbarBuilder,
    this.toolGroups = pdfToolGroups,
    this.commands,
    this.pageLayout = const PdfPageLayout.verticalContinuous(),
    this.initialFit = PdfViewerFit.page,
    this.backgroundColor,
    this.pageColor,
    this.viewerTheme,
    this.theme,
    this.headerBuilder,
    this.viewerShortcuts,
    this.extraPanels = const [],
    this.rasterCache,
    this.textCache,
    this.pagePreviewLodPolicy = const PdfPagePreviewLodPolicy(),
    this.pageRasterCachePolicy = const PdfPageRasterCachePolicy(),
    this.pageRasterWarmPolicy = const PdfPageRasterWarmPolicy.disabled(),
  })  : source = null,
        options = const PdfSourceLoadOptions(
          firstPaintPages: 1,
          completeFirstPaintPageTree: false,
        ),
        onProgress = null,
        onFirstPaint = null,
        loadingBuilder = null,
        errorBuilder = null,
        assert((bytes == null) != (controller == null),
            'Provide bytes or a controller, not both.'),
        assert(controller == null || preferences == null,
            'With an external controller, preferences come from it.');

  /// An editor that opens progressively from a [PdfByteSource].
  ///
  /// Page one paints from a sparse first-paint open ([options],
  /// defaulting to the first page) while the rest of the file downloads in the
  /// background; when it lands the full buffer swaps in place. Editing stays
  /// disabled until the whole file is present - the first-paint buffer is
  /// deliberately incomplete, so it must not be edited or saved - then the full
  /// toolbar and [onSave]/[onSaveAs]/[onDocumentChanged] callbacks come alive.
  ///
  /// Pass a stable [documentId] (the URL or path) so remembered scroll/zoom
  /// survive the swap. [onProgress] reports the background read;
  /// [onFirstPaint] fires when the first page is ready. Falls back to a plain
  /// full read (no early paint) when the source can't serve useful ranges. The
  /// in-flight load is cancelled when the widget is disposed; the [source] is
  /// host-owned and not closed.
  const PdfEditorView.source(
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
    this.viewerController,
    this.preferences,
    this.viewMode,
    this.performance,
    this.tileRasterBackend = const PdfCanvasTileRasterBackend(),
    this.autoRenderWorker = true,
    this.features = const PdfEditorFeatures(),
    this.onSave,
    this.onSaveAs,
    this.showSaveButton = true,
    this.saveButtonIcon = Icons.save_alt,
    this.saveButtonLabel,
    this.alwaysAllowSave = false,
    this.onDocumentChanged,
    this.onPickPdfToInsert,
    this.onPickPdfFilesToInsert,
    this.onExportPages,
    this.pageMenuActionsBuilder,
    this.pageThumbnailOverlayBuilder,
    this.onSplitPages,
    this.thumbnailDropController,
    this.onAction,
    this.onAnnotationTap,
    this.pageOverlayBuilder,
    this.annotationMenuBuilder,
    this.textMenuBuilder,
    this.annotationMenuEntries,
    this.textMenuEntries,
    this.formFieldMenuEntries,
    this.contextMenuEnabled = true,
    this.showSelectionChip = true,
    this.showInlineTextStyleChip = true,
    this.onContextMenuRequested,
    this.formImagePicker,
    this.imagePicker,
    this.systemPdfPasteProvider,
    this.systemImagePasteProvider,
    this.systemImagePasteOverridesLocalClipboard = false,
    this.systemTextPasteProvider,
    this.onExportSelectedContentImage,
    this.onExportCustomStamps,
    this.onExportMarkups,
    this.onImportCustomStamps,
    this.customStamps = const [],
    this.fontPicker,
    this.onSnapshot,
    this.onPlaceSignature,
    this.onShareReflowImage,
    this.textPrompt,
    this.styledTextPrompt,
    this.presenter,
    this.palette = PdfEditingToolbar.defaultPalette,
    this.toolShortcuts = pdfEditToolShortcuts,
    this.toolbarLeading = const [],
    this.toolbarTrailing = const [],
    this.toolbarBuilder,
    this.toolGroups = pdfToolGroups,
    this.commands,
    this.pageLayout = const PdfPageLayout.verticalContinuous(),
    this.initialFit = PdfViewerFit.page,
    this.backgroundColor,
    this.pageColor,
    this.viewerTheme,
    this.theme,
    this.headerBuilder,
    this.viewerShortcuts,
    this.extraPanels = const [],
    this.rasterCache,
    this.textCache,
    this.pagePreviewLodPolicy = const PdfPagePreviewLodPolicy(),
    this.pageRasterCachePolicy = const PdfPageRasterCachePolicy(),
    this.pageRasterWarmPolicy = const PdfPageRasterWarmPolicy.disabled(),
  })  : bytes = null,
        controller = null;

  /// The PDF to edit. The widget owns the session; replacing the bytes
  /// (by identity) opens a fresh session in place. Null when opened from a
  /// [source] or an external [controller].
  final Uint8List? bytes;

  /// The source to open progressively (via [PdfEditorView.source]); null
  /// otherwise.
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

  /// Whether the editor's reader surface starts an off-main-thread render
  /// worker. Defaults to true. A source-backed editor disables it only for the
  /// sparse, read-only first-paint buffer and restores it with the complete
  /// editable document.
  final bool autoRenderWorker;

  /// Optional persistent on-disk preview cache (see [PdfRasterCache]).
  /// Keyed by [documentId] (or, with [bytes], their [pdfContentKey]), so
  /// reopening a previously-seen document paints soft page content
  /// immediately. Share one instance across the app to pool its budget.
  final PdfRasterCache? rasterCache;

  /// Optional persistent on-disk text cache (see [PdfPageTextCache]).
  /// Threaded to the viewer, but only consulted in read-only mode - an
  /// active edit session mutates page content, so its text is never served
  /// from the content-keyed persistent cache (in-memory only).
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

  /// A stable identifier for this document, used to remember its scroll
  /// position and zoom across sessions (persisted in the preferences).
  /// With [bytes] a key is derived from the content when this is null;
  /// with an external [controller] (no bytes) pass one explicitly to
  /// enable the memory - a file path or URL is ideal.
  final String? documentId;

  /// An external edit session, for hosts that drive edits
  /// programmatically (then [bytes] must be null). The host keeps
  /// ownership and disposes it.
  final PdfEditingController? controller;

  /// Optional external viewer controller, for hosts that navigate or
  /// search programmatically.
  final PdfViewerController? viewerController;

  /// The persisted preferences backing tool styles and panel state.
  /// Only with [bytes]; an external [controller] brings its own.
  final PdfEditingPreferences? preferences;

  /// The window's live view mode (pages / reflow / page grid).
  ///
  /// The mode belongs to the window, not to the process: a host with more
  /// than one window creates one [PdfViewModeController] per window and
  /// passes the same one to every shell that window builds, so switching this
  /// one to the page grid leaves the other windows on their own mode. Null
  /// makes the shell own a controller seeded from - and written back to - the
  /// preferences, which is what a single-window host wants.
  final PdfViewModeHolder? viewMode;

  /// Optional adaptive/fixed performance controller. Null creates an owned
  /// Auto controller. Worker-count recommendations apply only when this shell
  /// naturally restarts its revision-bound worker.
  final PdfPerformanceController? performance;

  /// See [PdfViewer.tileRasterBackend].
  final PdfTileRasterBackend tileRasterBackend;

  final PdfEditorFeatures features;

  /// Receives the current revision's bytes when the toolbar's save
  /// button is pressed or ⌘S / Ctrl+S is hit; the button (and the
  /// shortcut) are off when null. Writing the bytes somewhere is the
  /// app's job.
  final void Function(Uint8List bytes)? onSave;

  /// Receives the current revision's bytes when ⌘⇧S / Ctrl+Shift+S is hit;
  /// the save-as dialog or share/download flow is the app's job.
  final void Function(Uint8List bytes)? onSaveAs;

  /// Whether the stock shell chrome shows its Save button when [onSave]
  /// is present. Hosts can set this false when they provide their own
  /// save affordance while still keeping [onSave] and the keyboard
  /// shortcut active.
  final bool showSaveButton;

  /// Icon used by the stock save affordance. A mobile host whose save flow
  /// opens the platform share sheet can pass [Icons.share_outlined].
  final IconData saveButtonIcon;

  /// Optional replacement for the localized stock "Save" label.
  final String? saveButtonLabel;

  /// Keeps Save (the button and ⌘S / Ctrl+S) enabled even when the
  /// document has no unsaved edits. Hosts set this for a document that has
  /// never been written to disk - a new untitled file - so the first Save
  /// can create the file before any edit is made. Defaults to false, where
  /// Save is gated on [PdfEditingController.isModified] as usual.
  final bool alwaysAllowSave;

  /// Called after every revision - edits, undo, redo - with the new
  /// current bytes. For autosaving hosts.
  final void Function(Uint8List bytes)? onDocumentChanged;

  /// Picks a PDF whose pages are inserted after the current page (the
  /// host shows a file picker and returns the bytes, or null to cancel).
  /// When null the thumbnail strip's "Insert PDF…" action is hidden. Needs
  /// [PdfEditorFeatures.pageEditing].
  final Future<Uint8List?> Function()? onPickPdfToInsert;

  /// Picks one or more PDFs to insert (empty = cancelled). When given, the
  /// strip's "Insert PDF…" opens the multi-document insert dialog
  /// ([showPdfInsertPagesDialog]: per-file page ranges, odd/even, reverse,
  /// before/after placement, interleave, bookmarks) and takes precedence
  /// over [onPickPdfToInsert]. Needs [PdfEditorFeatures.pageEditing].
  final PdfPickInsertFiles? onPickPdfFilesToInsert;

  /// Receives a standalone PDF of a user-chosen page range to save (the
  /// thumbnail strip's "Export pages…" action asks for the range, then
  /// hands the bytes here). When null the action is hidden.
  final void Function(Uint8List bytes)? onExportPages;

  /// Adds host entries to the right-click menu on each page thumbnail, in
  /// both the sidebar strip and the grid view (the menu's rotate, duplicate,
  /// insert, export and delete actions stay). Called per right-click with the
  /// clicked page; see [PdfPageMenuActionsBuilder]. Null adds none.
  final PdfPageMenuActionsBuilder? pageMenuActionsBuilder;

  /// Adds host widgets over each page thumbnail, in both the sidebar strip
  /// and the grid view - status badges, counts, review marks. Called per
  /// tile with its page; see [PdfPageThumbnailOverlayBuilder]. Null adds none.
  final PdfPageThumbnailOverlayBuilder? pageThumbnailOverlayBuilder;

  /// Receives all standalone PDFs from the thumbnail menu's "Split PDF…"
  /// action in one call, in range order. The host saves or opens each result.
  /// When null, the action is hidden. Does not modify the editing session.
  final void Function(List<Uint8List> documents)? onSplitPages;

  /// Lets a PDF dragged in from outside the app be dropped at a chosen
  /// position in the page thumbnails (strip or full-area grid) instead of
  /// only being appended: the panels paint an insertion marker where the
  /// pages would land, and the host reads the index back on drop. Only the
  /// host sees the platform's drag stream, so it drives the controller -
  /// see [PdfThumbnailDropController] for the wiring. Needs
  /// [PdfEditorFeatures.pageEditing].
  final PdfThumbnailDropController? thumbnailDropController;

  /// See [PdfViewer.onAction].
  final PdfActionHandler? onAction;

  /// See [PdfViewer.onAnnotationTap].
  final PdfAnnotationTapHandler? onAnnotationTap;

  /// See [PdfViewer.pageOverlayBuilder].
  final PdfPageOverlayBuilder? pageOverlayBuilder;

  /// See [PdfViewer.annotationMenuBuilder].
  final PdfAnnotationMenuBuilder? annotationMenuBuilder;

  /// See [PdfViewer.textMenuBuilder].
  final PdfTextMenuBuilder? textMenuBuilder;

  /// See [PdfViewer.annotationMenuEntries].
  final PdfAnnotationMenuEntriesBuilder? annotationMenuEntries;

  /// See [PdfViewer.textMenuEntries].
  final PdfTextMenuEntriesBuilder? textMenuEntries;

  /// See [PdfViewer.formFieldMenuEntries].
  final PdfFormFieldMenuEntriesBuilder? formFieldMenuEntries;

  /// See [PdfViewer.contextMenuEnabled].
  final bool contextMenuEnabled;

  /// See [PdfViewer.showSelectionChip].
  final bool showSelectionChip;

  /// See [PdfViewer.showInlineTextStyleChip].
  final bool showInlineTextStyleChip;

  /// See [PdfViewer.onContextMenuRequested].
  final PdfContextMenuHost? onContextMenuRequested;

  /// See [PdfViewer.formImagePicker].
  final PdfFormImagePicker? formImagePicker;

  /// How the Insert group's image tool ([PdfEditTool.image]) sources a
  /// picture to insert. Supply this to enable the tool; when null it is
  /// hidden from the toolbar rather than left as a no-op button. See
  /// [PdfViewer.imagePicker].
  final PdfImagePicker? imagePicker;

  /// See [PdfViewer.systemImagePasteProvider].
  final PdfSystemImagePasteProvider? systemImagePasteProvider;

  /// See [PdfViewer.systemImagePasteOverridesLocalClipboard].
  final bool systemImagePasteOverridesLocalClipboard;

  /// Supplies an external PDF for vector paste before the in-app clipboard.
  /// See [PdfSystemPdfPasteProvider] for ownership and precedence.
  final PdfSystemPdfPasteProvider? systemPdfPasteProvider;

  /// See [PdfViewer.systemTextPasteProvider].
  final PdfSystemTextPasteProvider? systemTextPasteProvider;

  /// See [PdfEditingToolbar.onExportSelectedContentImage]. Also saves a
  /// pasted vector snapshot from its context menu's "Save as image…"
  /// ([PdfViewer.onSaveAnnotationImage]).
  final PdfSelectedContentImageHandler? onExportSelectedContentImage;

  /// Host-provided export for user-saved custom stamps in the stock Manage
  /// Stamps dialog. When null, the Export button is hidden.
  final PdfStampExportCallback? onExportCustomStamps;

  /// Saves the CSV file the markups list exports. When null, its Export
  /// button is hidden.
  final PdfMarkupsExportCallback? onExportMarkups;

  /// Host-provided import for user-saved custom stamps in the stock Manage
  /// Stamps dialog. When null, the Import button is hidden.
  final PdfStampImportCallback? onImportCustomStamps;

  /// Stamps supplied by the host app. These appear in the stock stamp picker
  /// alongside user-saved stamps but are not persisted or deletable there.
  final List<PdfCustomStamp> customStamps;

  /// How the font menu's "Load font…" entry loads a custom `.ttf`/`.otf`
  /// font to embed for new text. When null, only the standard families
  /// and bundled fonts are offered.
  final PdfFontPicker? fontPicker;

  /// See [PdfViewer.onSnapshot]. The snapshot tool always keeps a vector
  /// copy on the clipboard for in-app paste; this callback additionally
  /// exports the captured raster image (copy/save/share).
  final PdfSnapshotHandler? onSnapshot;

  /// See [PdfViewer.onPlaceSignature]. Supply this to enable the digital-
  /// signature box tool; when null it is hidden from the stock toolbar rather
  /// than left as a no-op button.
  final PdfSignaturePlacer? onPlaceSignature;

  /// Saves or shares a figure the reader taps to open fullscreen in the text
  /// reflow view (see [PdfReflowView.onShareImage]). Null still allows
  /// fullscreen pan/pinch-zoom viewing; it just hides the share action.
  final PdfReflowImageShareHandler? onShareReflowImage;

  /// How dialog-based tools ask for text. Defaults to
  /// [PdfEditorPresenter.text] ([showPdfTextPrompt], a Material dialog,
  /// unless [presenter] overrides it). When set, it answers every text
  /// prompt in this editor, the ones stock dialogs open included.
  final PdfTextPrompt? textPrompt;

  /// How selected page-content text is edited together with its rich style.
  /// Defaults to [PdfEditorPresenter.styledText]
  /// ([showPdfStyledTextPrompt]). When set, it takes precedence over the
  /// presenter's.
  final PdfStyledTextPrompt? styledTextPrompt;

  /// How the editor presents dialogs, menus, sheets, notices and prompts -
  /// override [PdfEditorPresenter] methods to replace any of them. Installs
  /// a [PdfEditorScope] over the editor; null uses the nearest scope above
  /// it (or the stock presenter). [textPrompt] and [styledTextPrompt], when
  /// set, take precedence over its text prompts.
  final PdfEditorPresenter? presenter;

  /// The toolbar's color palette.
  final List<Color> palette;

  /// Single-key shortcuts for arming editing tools. Threaded to both the
  /// embedded [PdfViewer] bindings and [PdfEditingToolbar] tooltip labels.
  /// Pass an empty map to disable tool shortcuts.
  final Map<PdfEditTool, PdfToolShortcut> toolShortcuts;

  /// Custom widgets shown before the stock editing toolbar controls.
  ///
  /// Builders receive this editor view's edit session and viewer
  /// controller, including the internally owned ones when [bytes] is
  /// used.
  final List<PdfEditingToolbarWidgetBuilder> toolbarLeading;

  /// Custom widgets shown after the stock editing toolbar controls.
  final List<PdfEditingToolbarWidgetBuilder> toolbarTrailing;

  /// Builds or replaces the bottom editing toolbar.
  ///
  /// This is the escape hatch for apps that need fully custom editor
  /// components. The stock toolbar already supports hiding tool groups,
  /// filtering individual tools, and adding [toolbarLeading] /
  /// [toolbarTrailing] actions; use [toolbarBuilder] when the whole toolbar
  /// should be host-owned instead. The builder receives the active edit session
  /// and viewer controller, including internally owned instances when [bytes]
  /// is used.
  ///
  /// [PdfEditorFeatures.toolbar] still gates this builder. Set that feature to
  /// false to disable all toolbar chrome regardless of this value.
  final PdfEditorToolbarBuilder? toolbarBuilder;

  /// The stock toolbar's tool groups, in dock order - see
  /// [PdfEditingToolbar.toolGroups]. [PdfEditorFeatures.toolGroups] and
  /// [PdfEditorFeatures.tools] still filter it.
  final List<PdfToolGroup> toolGroups;

  /// The editor's [PdfEditorCommands], when the host wants to own them -
  /// to run them from a command palette or menu that lives above this
  /// widget. Null: the view owns its own.
  ///
  /// Either way the view keeps them pointed at its live session, viewer,
  /// [toolGroups], [features] and save callbacks while it is mounted, and
  /// provides them to everything beneath it, the toolbar and the viewer's
  /// tool shortcuts included ([PdfEditorCommands.of]). A host-owned object
  /// is not disposed by the view.
  final PdfEditorCommands? commands;

  /// See [PdfViewer.pageLayout].
  final PdfPageLayout pageLayout;

  /// See [PdfViewer.initialFit].
  final PdfViewerFit initialFit;

  /// See [PdfViewer.backgroundColor].
  final Color? backgroundColor;

  /// The paper color. Null follows the persisted preference (white by
  /// default).
  final Color? pageColor;

  /// Viewer colors (selection, search matches, scrollbar...). Null
  /// uses an inherited [PdfViewerTheme] or the stock look.
  final PdfViewerThemeData? viewerTheme;

  /// The editor's design tokens (status colours, section labels, the
  /// compact width, the notice lift, and canvas tokens in
  /// [PdfEditorThemeData.viewer]), merged over an inherited
  /// [PdfEditorScope]'s. [viewerTheme], when set, still replaces the canvas
  /// tokens wholesale. Null keeps the inherited (or stock) look.
  final PdfEditorThemeData? theme;

  /// Builds the header bar from the stock [PdfHeaderParts] - page number,
  /// zoom, search, view options, panel switch, save - so the host can lay
  /// out its own header (adding its own controls, or turning it into a
  /// platform nav bar). Null builds the stock header ([PdfHeaderParts.stock]).
  /// [PdfEditorFeatures.headerBar] still gates it.
  final PdfHeaderBuilder? headerBuilder;

  /// The viewer's key bindings - see [PdfViewer.shortcuts]. Null keeps the
  /// stock ones ([pdfViewerDefaultShortcuts]).
  final Map<ShortcutActivator, Intent>? viewerShortcuts;

  /// The host's own dock panels, shown beside the stock ones: a toggle in
  /// the panel switch, a frame on their dock that the user can resize and
  /// drag to another edge, a bottom sheet on compact layouts. Their dock,
  /// width and visibility persist in the preferences by
  /// [PdfEditorPanel.id]. See [PdfEditorPanel].
  final List<PdfEditorPanel> extraPanels;

  @override
  State<PdfEditorView> createState() => _PdfEditorViewState();
}

class _PdfEditorViewState extends State<PdfEditorView> {
  late PdfShellSessionLifecycle _shell;

  /// Whether the header and docked toolbar show on a compact layout - see
  /// [PdfEditorFeatures.autoHideChrome].
  late final _chrome = PdfChromeAutoHide(
    contentScale: () => _viewer.scrollScale,
    onHeaderResized: (dy) => _viewer.holdPageThroughHeader(dy),
  );

  // Routes the Apple Pencil's native double-tap to the session's eraser
  // toggle. Created only on iOS (the only platform with the gesture) so the
  // method-channel handler isn't claimed needlessly elsewhere.
  PdfPencilInteraction? _pencil;

  late Map<PdfEditTool, PdfToolShortcut> _toolShortcuts;

  /// The commands this view owns when the host passes none
  /// ([PdfEditorView.commands]).
  PdfEditorCommands? _ownedCommands;

  PdfEditorCommands get _commands => widget.commands ?? _ownedCommands!;

  /// The revision length last reported through onDocumentChanged -
  /// revisions are byte prefixes of one buffer, so equal length means
  /// the same revision.
  late int _reportedLength;

  PdfEditingController get _session => _shell.session;
  PdfViewerController get _viewer => _shell.viewer;
  PdfEditingPreferences get _prefs => _shell.preferences;

  /// The margin the viewer leaves below the last page when no floating bar
  /// covers the bottom of the viewer.
  static const double _lastPageGap = 12;

  /// Whether any floating toolbar bar sits on the bottom edge, where the
  /// viewer needs a scrollable tail so the last page can clear it.
  static bool _toolbarUsesBottom(PdfEditingPreferences prefs) =>
      prefs.toolbarDock == PdfPanelDock.bottom ||
      prefs.styleBarDock == PdfPanelDock.bottom ||
      prefs.toolStripDocks.containsValue(PdfPanelDock.bottom);
  PdfPerformanceController get _performance => _shell.performance;
  TextEditingController get _searchField => _shell.searchController;
  FocusNode get _searchFocus => _shell.searchFocus;

  /// A stable key for the open document, or null when there is nothing to
  /// key a remembered position on - an external controller with no
  /// [documentId]. With [bytes] one is derived from the content.
  String? get _documentKey => _shell.documentKey;

  bool get _isSource => widget.source != null;

  /// Owned only when the host passes no view mode of its own - a
  /// single-window host, where the mode may as well follow the preferences
  /// it is persisted in.
  PdfViewModeController? _ownedViewMode;

  PdfViewModeHolder get _viewMode => widget.viewMode ?? _ownedViewMode!;

  /// Keeps the owned controller in step with who owns the mode and which
  /// preferences it persists into - both can change under a live shell.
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
    _toolShortcuts = Map<PdfEditTool, PdfToolShortcut>.of(widget.toolShortcuts);
    // In source mode the shell is owned by the inner byte-based PdfEditorView
    // the progressive builder mounts once the first-paint bytes arrive.
    if (_isSource) return;
    _shell = PdfShellSessionLifecycle(
      bytes: widget.bytes,
      controller: widget.controller,
      preferences: widget.preferences,
      viewerController: widget.viewerController,
      performance: widget.performance,
      documentId: widget.documentId,
      renderWorkerEnabled: widget.autoRenderWorker,
      prepareSession: _prepareSession,
      onSessionChanged: _onSessionChanged,
    );
    _reportedLength = _session.bytes.length;
    _syncOwnedViewMode();
    _attachPencil();
    _syncOwnedCommands();
  }

  void _syncOwnedCommands() {
    if (widget.commands != null) {
      _ownedCommands?.dispose();
      _ownedCommands = null;
      return;
    }
    _ownedCommands ??= PdfEditorCommands(
      controller: _session,
      viewerController: _viewer,
      toolGroups: widget.toolGroups,
    );
  }

  /// Points the commands at what this view shows right now: the live
  /// session and viewer (a new session restarts the recent tools but keeps
  /// the open group), the tool groups, and the surfaces and save callbacks
  /// the catalog lists. Plain field writes - nothing notifies from build.
  void _bindCommands({
    required Set<PdfEditTool>? tools,
    required Map<PdfEditTool, PdfToolShortcut> shortcuts,
  }) {
    _commands
      ..controller = _session
      ..viewerController = _viewer
      ..toolGroups = widget.toolGroups
      ..preferences = _prefs
      ..viewMode = _viewMode
      ..features = widget.features
      // the toolbar drops the image tool without a picker; so does the
      // catalog
      ..tools = widget.imagePicker != null
          ? tools
          : {
              for (final tool in tools ?? PdfEditTool.values)
                if (tool != PdfEditTool.image) tool,
            }
      ..toolShortcuts = shortcuts
      ..textPrompt = widget.textPrompt
      ..imagePicker = widget.imagePicker
      ..onExportStamps = widget.onExportCustomStamps
      ..onImportStamps = widget.onImportCustomStamps
      ..onSave = widget.onSave == null ? null : _save
      ..saveEnabled = widget.onSave == null ? null : _saveEnabled
      ..onSaveAs = widget.onSaveAs == null ? null : _saveAs;
  }

  bool _saveEnabled() => _canSave;

  void _prepareSession(PdfEditingController session) {
    session
      ..providedCustomStamps = widget.customStamps
      ..colorLocked = !widget.features.colorControls;
  }

  /// Binds the Apple Pencil double-tap to the session's eraser toggle on
  /// iOS, where the gesture exists. The shell stays plugin-free - the host's
  /// iOS runner registers the `UIPencilInteraction` and forwards it over
  /// [PdfPencilInteraction.channel]; this is the Dart end.
  void _attachPencil() {
    if (!widget.features.pencilEraserToggle) return;
    if (defaultTargetPlatform != TargetPlatform.iOS) return;
    (_pencil ??= PdfPencilInteraction()).attach(_session);
  }

  void _onSessionChanged(PdfEditingController session) {
    final length = session.bytes.length;
    if (length == _reportedLength) return;
    _reportedLength = length;
    widget.onDocumentChanged?.call(session.bytes);
  }

  @override
  void didUpdateWidget(PdfEditorView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!mapEquals(widget.toolShortcuts, oldWidget.toolShortcuts)) {
      _toolShortcuts =
          Map<PdfEditTool, PdfToolShortcut>.of(widget.toolShortcuts);
    }
    if (_isSource) return;
    final sourceChanging = widget.controller != oldWidget.controller ||
        !identical(widget.bytes, oldWidget.bytes) ||
        (widget.controller == null &&
            !identical(widget.preferences, oldWidget.preferences));
    if (sourceChanging) {
      _pencil?.dispose();
      _pencil = null;
    }
    final update = _shell.update(
      bytes: widget.bytes,
      controller: widget.controller,
      preferences: widget.preferences,
      viewerController: widget.viewerController,
      performanceController: widget.performance,
      documentId: widget.documentId,
      renderWorkerEnabled: widget.autoRenderWorker,
      prepareSession: _prepareSession,
      onSessionChanged: _onSessionChanged,
    );
    if (update.sessionChanged) {
      _reportedLength = _session.bytes.length;
      _attachPencil();
    }
    _syncOwnedViewMode();
    _syncOwnedCommands();
    final previous = oldWidget.commands;
    if (previous != null && !identical(previous, widget.commands)) {
      _unbindHostCommands(previous);
    }
  }

  /// Drops this view's callbacks from host-owned commands it no longer
  /// drives, so they cannot save through a view that is gone.
  void _unbindHostCommands(PdfEditorCommands commands) {
    if (commands.onSave == _save) commands.onSave = null;
    if (commands.onSaveAs == _saveAs) commands.onSaveAs = null;
    if (commands.saveEnabled == _saveEnabled) commands.saveEnabled = null;
  }

  @override
  void dispose() {
    _chrome.dispose();
    _pencil?.dispose();
    _ownedCommands?.dispose();
    if (widget.commands case final commands?) _unbindHostCommands(commands);
    _ownedViewMode?.dispose();
    if (!_isSource) _shell.dispose();
    super.dispose();
  }

  /// The progressive-open path: paint page one from the sparse first-paint
  /// buffer, then swap the full buffer in place. The inner byte-based
  /// [PdfEditorView] owns the session/worker, so it reopens in place across the
  /// swap. Editing is gated off until the full file lands - the first-paint
  /// buffer is deliberately incomplete, so it must not be edited or saved.
  Widget _buildFromSource() {
    return PdfProgressiveSourceBuilder(
      source: widget.source!,
      options: widget.options,
      onProgress: widget.onProgress,
      onFirstPaint: widget.onFirstPaint,
      loadingBuilder: widget.loadingBuilder,
      errorBuilder: widget.errorBuilder,
      builder: (context, bytes, complete) => PdfEditorView(
        bytes: bytes,
        documentId: widget.documentId,
        viewerController: widget.viewerController,
        preferences: widget.preferences,
        viewMode: widget.viewMode,
        performance: widget.performance,
        tileRasterBackend: widget.tileRasterBackend,
        autoRenderWorker: complete && widget.autoRenderWorker,
        features: complete ? widget.features : _gatedFeatures(widget.features),
        // The first-paint buffer is incomplete: no save/change/insert/export
        // until the whole file is present.
        onSave: complete ? widget.onSave : null,
        onSaveAs: complete ? widget.onSaveAs : null,
        showSaveButton: widget.showSaveButton,
        saveButtonIcon: widget.saveButtonIcon,
        saveButtonLabel: widget.saveButtonLabel,
        alwaysAllowSave: complete && widget.alwaysAllowSave,
        onDocumentChanged: complete ? widget.onDocumentChanged : null,
        onPickPdfToInsert: complete ? widget.onPickPdfToInsert : null,
        onPickPdfFilesToInsert: complete ? widget.onPickPdfFilesToInsert : null,
        onExportPages: complete ? widget.onExportPages : null,
        pageMenuActionsBuilder: widget.pageMenuActionsBuilder,
        pageThumbnailOverlayBuilder: widget.pageThumbnailOverlayBuilder,
        onSplitPages: complete ? widget.onSplitPages : null,
        thumbnailDropController:
            complete ? widget.thumbnailDropController : null,
        onAction: widget.onAction,
        onAnnotationTap: widget.onAnnotationTap,
        pageOverlayBuilder: widget.pageOverlayBuilder,
        annotationMenuBuilder: widget.annotationMenuBuilder,
        textMenuBuilder: widget.textMenuBuilder,
        annotationMenuEntries: widget.annotationMenuEntries,
        textMenuEntries: widget.textMenuEntries,
        formFieldMenuEntries: widget.formFieldMenuEntries,
        contextMenuEnabled: widget.contextMenuEnabled,
        showSelectionChip: widget.showSelectionChip,
        showInlineTextStyleChip: widget.showInlineTextStyleChip,
        onContextMenuRequested: widget.onContextMenuRequested,
        formImagePicker: widget.formImagePicker,
        imagePicker: widget.imagePicker,
        systemPdfPasteProvider: widget.systemPdfPasteProvider,
        systemImagePasteProvider: widget.systemImagePasteProvider,
        systemImagePasteOverridesLocalClipboard:
            widget.systemImagePasteOverridesLocalClipboard,
        systemTextPasteProvider: widget.systemTextPasteProvider,
        onExportSelectedContentImage: widget.onExportSelectedContentImage,
        onExportCustomStamps: widget.onExportCustomStamps,
        onExportMarkups: widget.onExportMarkups,
        onImportCustomStamps: widget.onImportCustomStamps,
        customStamps: widget.customStamps,
        fontPicker: widget.fontPicker,
        onSnapshot: widget.onSnapshot,
        onPlaceSignature: widget.onPlaceSignature,
        textPrompt: widget.textPrompt,
        styledTextPrompt: widget.styledTextPrompt,
        presenter: widget.presenter,
        palette: widget.palette,
        toolShortcuts: widget.toolShortcuts,
        toolbarLeading: widget.toolbarLeading,
        toolbarTrailing: widget.toolbarTrailing,
        toolbarBuilder: widget.toolbarBuilder,
        toolGroups: widget.toolGroups,
        commands: widget.commands,
        pageLayout: widget.pageLayout,
        initialFit: widget.initialFit,
        backgroundColor: widget.backgroundColor,
        pageColor: widget.pageColor,
        viewerTheme: widget.viewerTheme,
        theme: widget.theme,
        headerBuilder: widget.headerBuilder,
        viewerShortcuts: widget.viewerShortcuts,
        extraPanels: widget.extraPanels,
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

  /// A read-only projection of [features] for the incomplete first-paint view:
  /// the viewer, search, and navigation panels stay, but every editing
  /// surface - the toolbar, page editing, markup, undo/redo, the
  /// annotation/properties panels - is off until the full buffer lands.
  static PdfEditorFeatures _gatedFeatures(PdfEditorFeatures f) =>
      PdfEditorFeatures(
        headerBar: f.headerBar,
        search: f.search,
        searchResultsPanel: f.searchResultsPanel,
        pageNumber: f.pageNumber,
        author: false,
        authorEditable: false,
        viewOptions: f.viewOptions,
        reflowView: f.reflowView,
        pageColorEditable: f.pageColorEditable,
        thumbnails: f.thumbnails,
        bookmarks: f.bookmarks,
        pageEditing: false,
        annotationSidebar: false,
        markupsList: false,
        propertiesPanel: false,
        toolbar: false,
        markup: false,
        undoRedo: false,
        colorControls: f.colorControls,
        styleControls: f.styleControls,
        flatten: false,
        colorProcessing: false,
        pencilEraserToggle: false,
        autoHideChrome: f.autoHideChrome,
        tools: f.tools,
        toolGroups: f.toolGroups,
      );

  /// Whether there's anything to save: false while the document still
  /// matches what was opened, which disables the Save button (and makes
  /// the ⌘S / Ctrl+S shortcut a no-op). A host that flags the document as
  /// never-saved ([PdfEditorView.alwaysAllowSave]) keeps Save enabled so a
  /// brand-new file can be written before its first edit.
  bool get _canSave => _session.isModified || widget.alwaysAllowSave;

  void _save() {
    if (!_canSave) return;
    widget.onSave?.call(_session.bytes);
  }

  /// The save button a host asked to keep live without changes
  /// ([PdfHeaderParts.saveButton]): saves whatever is there.
  void _saveUnchanged() => widget.onSave?.call(_session.bytes);

  void _saveAs() => widget.onSaveAs?.call(_session.bytes);

  /// ⌘⇧X / Ctrl+Shift+X: exports pages through the host's [onExportPages].
  /// With pages selected in the thumbnails those go out directly (the
  /// selection bar's export); otherwise it asks for a range, pre-filled
  /// with the current page (the strip's "Export pages…").
  Future<void> _exportPages() async {
    final onExport = widget.onExportPages;
    if (onExport == null) return;
    final session = _session;
    final selected = session.exportSelectedPages();
    if (selected != null) {
      onExport(selected);
      return;
    }
    final document = session.document;
    final current = _viewer.currentPage;
    final ui = _ui;
    final range = await PdfEditorPresenter.of(ui).pageRange(
      ui,
      PdfPageRangeRequest(
        pageCount: document.pageCount,
        initialStart: current,
        initialEnd: current,
      ),
    );
    // a revision landed under the prompt: its range may no longer fit
    if (range == null || !mounted || !identical(session.document, document)) {
      return;
    }
    onExport(session.exportPageRange(range.start, range.end));
  }

  Future<void> _promptAuthor() async {
    final session = _session;
    final ui = _ui;
    final name = await pdfPresentTextPrompt(ui,
        title: pdfL10n(ui).editorViewAuthorNameTitle,
        initial: session.preferences.author ?? '');
    if (name == null) return;
    session.preferences.author = name.trim().isEmpty ? null : name.trim();
  }

  /// Redocks [panel] standalone onto [dock] (an edge drop zone): writes its
  /// dock and splits it out of any tab group. The pref change notifies and
  /// rebuilds, re-routing the panel. Wired to
  /// [PdfShellPanelLayout.onPanelDock].
  void _setPanelDock(PdfDockablePanel panel, PdfPanelDock dock) {
    _prefs.setPanelDock(panel, dock);
    _prefs.setPanelGroup(panel, _prefs.standalonePanelGroup(panel));
  }

  /// Tabs [panel] into the group at [dock]/[group] (a drop onto another
  /// panel): matches its dock and group id so the two render as one tabbed
  /// panel. Wired to [PdfPanelTabDropRegion.onJoin].
  void _joinPanel(PdfDockablePanel panel, PdfPanelDock dock, int group) {
    _prefs.setPanelDock(panel, dock);
    _prefs.setPanelGroup(panel, group);
  }

  /// A context below the [PdfEditorScope] this view installs - what its own
  /// prompts open from, so they ask [PdfEditorView.presenter].
  BuildContext? _scopedContext;

  BuildContext get _ui {
    final scoped = _scopedContext;
    return scoped != null && scoped.mounted ? scoped : context;
  }

  @override
  Widget build(BuildContext context) => pdfInstallPresenter(
        context,
        presenter: widget.presenter,
        textPrompt: widget.textPrompt,
        styledTextPrompt: widget.styledTextPrompt,
        theme: widget.theme,
        // built in the scoped context, below the presenter scope and the
        // host wrapper, so its theme and localizations lookups see them
        child: Builder(builder: (scoped) {
          _scopedContext = scoped;
          return _buildView(scoped);
        }),
      );

  /// The header: the host's [PdfEditorView.headerBuilder] over the stock
  /// [PdfHeaderParts], or the stock bar.
  Widget _buildHeader(
    BuildContext context, {
    required bool altView,
    required PdfEditingPreferences prefs,
    required PdfViewModeHolder viewMode,
    required PdfEditorFeatures features,
    required PdfEditingController session,
    required Map<PdfEditTool, PdfToolShortcut> availableShortcuts,
    required Set<PdfEditTool>? availableTools,
    required List<PdfShellPanelItem> panelItems,
    required List<PdfShellControlItem> viewModeControls,
    required PdfShellControlItem viewOptionsControl,
    required bool compact,
    required bool roomy,
    Widget? tools,
  }) {
    final pageNumber = features.pageNumber && !altView
        ? Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: PdfPageNumberField(controller: _viewer),
          )
        : null;
    final zoom = altView ? null : PdfShellZoomControl(controller: _viewer);
    final search = features.search && !altView
        ? PdfSearchField(
            controller: _viewer,
            searchController: _searchField,
            focusNode: _searchFocus,
            preferences: prefs,
            // the match-case / whole-word / regex controls live in the
            // results panel here, keeping the header compact
            showOptions: !features.searchResultsPanel,
          )
        : null;
    final viewOptions = features.viewOptions
        ? PdfShellViewOptionsButton(
            preferences: prefs,
            viewMode: viewMode,
            reflow: features.reflowView,
            pageGrid: features.thumbnails,
            pageColor: features.pageColorEditable,
            editingGuides: true,
            // the stock toolbar's bars can be rearranged; a host's own
            // toolbar ([toolbarBuilder]) arranges itself
            toolbarLayout: features.toolbar && widget.toolbarBuilder == null,
            toolbarGroups: features.toolGroups,
            toolGroups: widget.toolGroups,
            author: features.author,
            authorName: session.preferences.author,
            onAuthorPressed: _promptAuthor,
            toolShortcuts: availableShortcuts,
            onToolShortcutsChanged: (value) =>
                setState(() => _toolShortcuts = value),
            tools: availableTools)
        : null;
    final panelSwitch = PdfShellPanelSwitch(
      key: const ValueKey('pdf-shell-panels'),
      items: panelItems,
      showLabel: roomy,
    );
    final hasSave = widget.onSave != null && widget.showSaveButton;
    // Save sits in the header, not in the floating toolbar - ⌘S/Ctrl+S
    // takes the same path.
    Widget saveButton({required bool enabledWhenUnchanged}) =>
        FilledButton.icon(
          key: const ValueKey('pdf-shell-save'),
          style: FilledButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 12),
          ),
          icon: PdfIcon(widget.saveButtonIcon, size: 18),
          label: Text(widget.saveButtonLabel ?? pdfL10n(context).save),
          onPressed: _canSave
              ? _save
              : enabledWhenUnchanged
                  ? _saveUnchanged
                  : null,
        );
    final save = hasSave ? saveButton(enabledWhenUnchanged: false) : null;
    List<PdfShellControlItem> compactControls({required bool includeSave}) => [
          ...viewModeControls,
          if (features.viewOptions) viewOptionsControl,
          for (final item in panelItems)
            PdfShellControlItem(
              group: PdfShellControlGroup.panels,
              key: item.key,
              icon: item.icon,
              label: item.tooltip,
              selected: item.selected,
              onPressed: item.onPressed,
            ),
          if (hasSave && includeSave)
            PdfShellControlItem(
              group: PdfShellControlGroup.actions,
              key: const ValueKey('pdf-shell-save'),
              icon: widget.saveButtonIcon,
              label: widget.saveButtonLabel ?? pdfL10n(context).save,
              enabled: _canSave,
              onPressed: _save,
            ),
        ];
    final sheetChildren = <Widget>[if (zoom != null) zoom];
    final stock = PdfShellBar(
      leading: [
        if (pageNumber != null) pageNumber,
        if (zoom != null) zoom,
        if (search != null) search,
        if (tools != null && !compact) tools,
      ],
      compactLeading: [
        if (pageNumber != null) pageNumber,
        if (search != null) search,
      ],
      trailing: [
        if (viewOptions != null) viewOptions,
        panelSwitch,
        if (save != null) save,
      ],
      compactSheetChildren: sheetChildren,
      compactControls: compactControls(includeSave: true),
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
        tools: compact ? null : tools,
        viewOptions: viewOptions,
        panelSwitch: panelSwitch,
        save: save,
        saveBuilder: (enabledWhenUnchanged) => hasSave
            ? saveButton(enabledWhenUnchanged: enabledWhenUnchanged)
            : null,
        barBuilder: (leading, trailing, color) => PdfShellBar(
            leading: leading,
            trailing: trailing,
            adaptive: false,
            color: color),
        controlsBuilder: (includeSave) {
          final controls = compactControls(includeSave: includeSave);
          if (controls.isEmpty && sheetChildren.isEmpty) return null;
          return PdfShellControlsButton(
              controls: controls, sheetChildren: sheetChildren);
        },
      ),
    );
  }

  /// The narrowest window that shows the main toolbar in the header
  /// (`PdfEditingPreferences.toolbarMainInHeader`); below it the toolbar
  /// keeps it, so the header never has to scroll its panel switch away.
  static const _mainInHeaderMinWidth = 1100.0;

  /// Whether a host header ([PdfEditorView.headerBuilder]) has mounted
  /// [PdfHeaderParts.tools]. Until it does, the main toolbar stays in the
  /// toolbar area, so a header that leaves the part out never loses undo.
  bool _headerToolsMounted = false;

  void _setHeaderToolsMounted(bool mounted) {
    if (_headerToolsMounted == mounted || !this.mounted) return;
    setState(() => _headerToolsMounted = mounted);
  }

  Widget _buildView(BuildContext context) {
    if (_isSource) return _buildFromSource();
    final features = widget.features;
    // A signature box is only a placement request; the host still has to
    // supply the identity/signing flow. Do not advertise an inert tool in the
    // stock shell when that callback is absent.
    final availableTools = widget.onPlaceSignature != null
        ? features.tools
        : <PdfEditTool>{
            for (final tool in features.tools ?? PdfEditTool.values)
              if (tool != PdfEditTool.signatureBox) tool,
          };
    final availableShortcuts =
        Map<PdfEditTool, PdfToolShortcut>.of(_toolShortcuts);
    if (widget.onPlaceSignature == null) {
      availableShortcuts.remove(PdfEditTool.signatureBox);
    }
    _bindCommands(tools: availableTools, shortcuts: availableShortcuts);
    Widget body = LayoutBuilder(builder: (context, constraints) {
      return ListenableBuilder(
        // the session owns the document revisions: the viewer must
        // rebuild with the current document whenever it notifies
        listenable: Listenable.merge([
          _session,
          _prefs,
          _viewMode,
          for (final panel in widget.extraPanels)
            if (panel.open case final open?) open,
        ]),
        builder: (context, _) {
          final session = _session;
          final prefs = _prefs;
          final viewMode = _viewMode;
          final pageColor = widget.pageColor ?? prefs.pageColor;
          // the persistent thumbnail cache, bound to this document, so the
          // page grid/strip persist their rasters and reopen onto them
          final key = _documentKey;
          final thumbnailDisk = (widget.rasterCache != null && key != null)
              ? widget.rasterCache!.forDocument(key)
              : null;
          final showThumbnails = pdfShellShowThumbnailSidebar(
              prefs, constraints,
              compactWidth: pdfCompactWidthOf(context));
          // on a narrow screen the panels float up from the bottom as
          // sheets instead of docking to the side and crowding the page
          final useSheets = pdfShellUseBottomSheets(constraints,
              compactWidth: pdfCompactWidthOf(context));

          // The docked and bottom-sheet variants carry DISTINCT keys: when
          // the responsive breakpoint flips, the panel must be disposed and
          // remounted, never reparented across the docked<->sheet boundary.
          // Reparenting reactivates any OverlayPortal in the subtree (the
          // thumbnail tiles' delete-button Tooltips) during the enclosing
          // LayoutBuilder's layout pass, which trips a RenderObject mutation
          // assertion. A fresh mount has no such overlay reactivation.
          PdfThumbnailSidebar thumbnails({
            required bool bottomSheet,
            Axis? scrollDirection,
          }) =>
              PdfThumbnailSidebar(
                key: ValueKey(
                    'pdf-shell-thumbnails-${bottomSheet ? 'sheet' : 'docked'}'),
                controller: session,
                viewerController: _viewer,
                pageColor: pageColor,
                showAnnotations: prefs.showAnnotations,
                hiddenAnnotationSubtypes: prefs.hiddenAnnotationSubtypes,
                allowPageEditing: features.pageEditing,
                dock: prefs.thumbnailSidebarDock,
                scrollDirection: scrollDirection,
                bottomSheet: bottomSheet,
                // the sheet chrome carries its own close button
                onClose: bottomSheet
                    ? null
                    : () => prefs.showThumbnailSidebar = false,
                // page-level file actions live in the strip's footer; insert
                // needs page editing on, export stands on its own
                onPickPdfToInsert:
                    features.pageEditing ? widget.onPickPdfToInsert : null,
                onPickPdfFilesToInsert:
                    features.pageEditing ? widget.onPickPdfFilesToInsert : null,
                onExportPages: widget.onExportPages,
                pageMenuActionsBuilder: widget.pageMenuActionsBuilder,
                pageThumbnailOverlayBuilder: widget.pageThumbnailOverlayBuilder,
                onSplitPages: widget.onSplitPages,
                // dropping a PDF between two tiles inserts it there; a
                // read-only shell takes no structural page edits
                fileDropController: features.pageEditing
                    ? widget.thumbnailDropController
                    : null,
                renderWorker: _shell.worker,
                rasterCache: thumbnailDisk,
                // group the tiles into the same spreads the viewer shows
                pageLayout: prefs.twoPageView
                    ? widget.pageLayout
                        .withFacing(true, coverPage: prefs.twoPageCoverPage)
                    : widget.pageLayout,
              );
          PdfSearchResultsPanel searchResults({required bool bottomSheet}) =>
              PdfSearchResultsPanel(
                key: ValueKey(
                    'pdf-shell-search-panel-${bottomSheet ? 'sheet' : 'docked'}'),
                controller: _viewer,
                // find *and* replace wherever the editing toolbar (and with
                // it the content tool) is available; a read-only shell keeps
                // the panel a pure find panel
                editing: features.toolbar ? session : null,
                preferences: prefs,
                dock: prefs.searchPanelDock,
                bottomSheet: bottomSheet,
                onClose: bottomSheet
                    ? null
                    : () => prefs.showSearchResultsPanel = false,
              );
          PdfBookmarkSidebar bookmarks({required bool bottomSheet}) =>
              PdfBookmarkSidebar(
                key: ValueKey(
                    'pdf-shell-bookmarks-${bottomSheet ? 'sheet' : 'docked'}'),
                controller: session,
                viewerController: _viewer,
                editable: true,
                dock: prefs.bookmarkSidebarDock,
                bottomSheet: bottomSheet,
                onClose: bottomSheet
                    ? null
                    : () => prefs.showBookmarkSidebar = false,
              );
          PdfAnnotationSidebar annotations({required bool bottomSheet}) =>
              PdfAnnotationSidebar(
                key: ValueKey(
                    'pdf-shell-annotations-${bottomSheet ? 'sheet' : 'docked'}'),
                controller: session,
                viewerController: _viewer,
                dock: prefs.annotationSidebarDock,
                bottomSheet: bottomSheet,
                onClose: bottomSheet
                    ? null
                    : () => prefs.showAnnotationSidebar = false,
              );
          PdfMarkupsPanel markups({required bool bottomSheet}) =>
              PdfMarkupsPanel(
                key: ValueKey(
                    'pdf-shell-markups-${bottomSheet ? 'sheet' : 'docked'}'),
                controller: session,
                shortcuts: widget.viewerShortcuts,
                viewerController: _viewer,
                dock: prefs.markupsPanelDock,
                bottomSheet: bottomSheet,
                onClose:
                    bottomSheet ? null : () => prefs.showMarkupsPanel = false,
                onExport: widget.onExportMarkups,
              );
          PdfAnnotationPropertiesPanel properties(
                  {required bool bottomSheet}) =>
              PdfAnnotationPropertiesPanel(
                key: ValueKey(
                    'pdf-shell-properties-${bottomSheet ? 'sheet' : 'docked'}'),
                controller: session,
                showAuthor: features.authorEditable,
                dock: prefs.propertiesPanelDock,
                bottomSheet: bottomSheet,
                onClose: bottomSheet
                    ? null
                    : () => prefs.showPropertiesPanel = false,
                fontPicker: widget.fontPicker,
              );
          PdfAnnotationLibraryPanel annotationLibrary(
                  {required bool bottomSheet}) =>
              PdfAnnotationLibraryPanel(
                key: ValueKey(
                    'pdf-shell-annotation-library-${bottomSheet ? 'sheet' : 'docked'}'),
                controller: session,
                dock: prefs.annotationLibraryPanelDock,
                bottomSheet: bottomSheet,
                onClose: bottomSheet
                    ? null
                    : () => prefs.showAnnotationLibraryPanel = false,
                imagePicker: widget.imagePicker,
                onExportStamps: widget.onExportCustomStamps,
                onImportStamps: widget.onImportCustomStamps,
              );
          // the dedicated full-area page grid, overlaid on the (still
          // mounted) viewer so a tapped page can scroll it before the grid
          // closes to reveal the page
          PdfThumbnailView pageGrid() => PdfThumbnailView(
                key: const ValueKey('pdf-shell-page-grid'),
                controller: session,
                viewerController: _viewer,
                pageColor: pageColor,
                showAnnotations: prefs.showAnnotations,
                hiddenAnnotationSubtypes: prefs.hiddenAnnotationSubtypes,
                allowPageEditing: features.pageEditing,
                onPickPdfToInsert:
                    features.pageEditing ? widget.onPickPdfToInsert : null,
                onPickPdfFilesToInsert:
                    features.pageEditing ? widget.onPickPdfFilesToInsert : null,
                onExportPages: widget.onExportPages,
                pageMenuActionsBuilder: widget.pageMenuActionsBuilder,
                pageThumbnailOverlayBuilder: widget.pageThumbnailOverlayBuilder,
                onSplitPages: widget.onSplitPages,
                fileDropController: features.pageEditing
                    ? widget.thumbnailDropController
                    : null,
                onOpenPage: (_) => viewMode.viewMode = PdfViewMode.pages,
                renderWorker: _shell.worker,
                rasterCache: thumbnailDisk,
              );

          // the full-area page grid replaces the page viewer; it wins over
          // reflow if both prefs are somehow on (the toggle below also
          // clears reflow). [altView] is "the viewer is hidden" - it
          // suppresses the docked panels, the editing toolbar, and the
          // viewer-only header controls, just as reflow does.
          final gridActive =
              features.thumbnails && viewMode.viewMode == PdfViewMode.pageGrid;
          final reflowActive = features.reflowView &&
              viewMode.viewMode == PdfViewMode.reflow &&
              !gridActive;
          final altView = reflowActive || gridActive;
          // The navigational panels (Pages, Bookmarks) drive the reflow view
          // through the shared controller, so they stay available while
          // reading; only the full-area page grid hides them. The canvas-bound
          // panels (search results, annotations, properties) have no page to
          // act on in reflow, so they still yield to [altView].
          final showThumbnailsPanel =
              features.thumbnails && showThumbnails && !gridActive;
          final showSearchPanel = features.search &&
              features.searchResultsPanel &&
              prefs.showSearchResultsPanel &&
              !altView;
          final showBookmarksPanel =
              features.bookmarks && prefs.showBookmarkSidebar && !gridActive;
          final showAnnotationsPanel = features.annotationSidebar &&
              prefs.showAnnotationSidebar &&
              !altView;
          final showMarkupsPanel =
              features.markupsList && prefs.showMarkupsPanel && !altView;
          final showAnnotationLibraryPanel = features.annotationLibrary &&
              prefs.showAnnotationLibraryPanel &&
              !altView;
          final showPropertiesPanel =
              features.propertiesPanel && prefs.showPropertiesPanel && !altView;

          // the host's own panels: open per their [PdfEditorPanel.open] or
          // the preferences, docked where the user left them; like Pages and
          // Bookmarks they stay through reflow and yield to the page grid
          bool extraOpen(PdfEditorPanel panel) =>
              panel.open?.value ?? prefs.extraPanelOpen(panel.id);
          void setExtraOpen(PdfEditorPanel panel, bool open) {
            if (panel.open case final notifier?) {
              notifier.value = open;
            } else {
              prefs.setExtraPanelOpen(panel.id, open);
            }
          }

          PdfPanelDock extraDock(PdfEditorPanel panel) =>
              prefs.extraPanelDock(panel.id) ?? panel.defaultDock;
          final visibleExtras = [
            for (final panel in widget.extraPanels)
              if (!gridActive && extraOpen(panel)) panel,
          ];
          Widget extraFrame(PdfEditorPanel panel,
                  {required bool bottomSheet}) =>
              PdfSidebarPanelFrame(
                key: ValueKey('pdf-shell-panel-${panel.id}-'
                    '${bottomSheet ? 'sheet-body' : 'docked'}'),
                width: panel.width,
                minWidth: panel.minWidth,
                maxWidth: panel.maxWidth,
                persistedWidth: prefs.extraPanelWidth(panel.id),
                onPersistWidth: (width) =>
                    prefs.setExtraPanelWidth(panel.id, width),
                dock: bottomSheet ? PdfPanelDock.bottom : extraDock(panel),
                hostPanel: panel,
                resizable: true,
                bottomSheet: bottomSheet,
                gripKey: ValueKey('pdf-shell-panel-${panel.id}-grip'),
                // the sheet chrome carries its own close button
                onClose: bottomSheet ? null : () => setExtraOpen(panel, false),
                builder: panel.builder,
              );

          // The visible docked panels, in canonical order. Each is placed on
          // its persisted edge ([PdfEditingPreferences.panelDock]) and, within
          // that edge, its persisted tab group ([panelGroup]): panels sharing
          // an edge and a group id render as one tabbed panel, otherwise as
          // side-by-side panels. Dragging a panel's handle onto an edge zone
          // redocks it standalone; dragging it onto another panel tabs them.
          final visiblePanels = <PdfDockablePanel>[
            if (showThumbnailsPanel && !useSheets) PdfDockablePanel.thumbnails,
            if (showSearchPanel && !useSheets) PdfDockablePanel.search,
            if (showBookmarksPanel && !useSheets) PdfDockablePanel.bookmarks,
            if (showAnnotationsPanel && !useSheets)
              PdfDockablePanel.annotations,
            if (showPropertiesPanel && !useSheets) PdfDockablePanel.properties,
            if (showAnnotationLibraryPanel && !useSheets)
              PdfDockablePanel.annotationLibrary,
            if (showMarkupsPanel && !useSheets) PdfDockablePanel.markups,
          ];
          Widget standalonePanel(PdfDockablePanel p) => switch (p) {
                PdfDockablePanel.thumbnails => thumbnails(bottomSheet: false),
                PdfDockablePanel.search => searchResults(bottomSheet: false),
                PdfDockablePanel.bookmarks => bookmarks(bottomSheet: false),
                PdfDockablePanel.annotations => annotations(bottomSheet: false),
                PdfDockablePanel.properties => properties(bottomSheet: false),
                PdfDockablePanel.annotationLibrary =>
                  annotationLibrary(bottomSheet: false),
                PdfDockablePanel.markups => markups(bottomSheet: false),
              };
          // a chromeless body for use inside a tab group (the group supplies
          // the frame, tab strip, and close buttons); reuses the panels'
          // bottom-sheet content mode
          Widget tabBody(PdfDockablePanel p, PdfPanelDock dock) => switch (p) {
                PdfDockablePanel.thumbnails => thumbnails(
                    bottomSheet: true,
                    scrollDirection:
                        dock.isHorizontal ? Axis.vertical : Axis.horizontal,
                  ),
                PdfDockablePanel.search => searchResults(bottomSheet: true),
                PdfDockablePanel.bookmarks => bookmarks(bottomSheet: true),
                PdfDockablePanel.annotations => annotations(bottomSheet: true),
                PdfDockablePanel.properties => properties(bottomSheet: true),
                PdfDockablePanel.annotationLibrary =>
                  annotationLibrary(bottomSheet: true),
                PdfDockablePanel.markups => markups(bottomSheet: true),
              };
          VoidCallback closePanel(PdfDockablePanel p) => switch (p) {
                PdfDockablePanel.thumbnails => () =>
                    prefs.showThumbnailSidebar = false,
                PdfDockablePanel.search => () =>
                    prefs.showSearchResultsPanel = false,
                PdfDockablePanel.bookmarks => () =>
                    prefs.showBookmarkSidebar = false,
                PdfDockablePanel.annotations => () =>
                    prefs.showAnnotationSidebar = false,
                PdfDockablePanel.properties => () =>
                    prefs.showPropertiesPanel = false,
                PdfDockablePanel.annotationLibrary => () =>
                    prefs.showAnnotationLibraryPanel = false,
                PdfDockablePanel.markups => () =>
                    prefs.showMarkupsPanel = false,
              };
          List<Widget> dockedPanels(PdfPanelDock dock) {
            final onDock = [
              for (final p in visiblePanels)
                if (prefs.panelDock(p) == dock) p
            ];
            // partition into tab groups by group id, preserving the order in
            // which each group first appears
            final order = <int>[];
            final byGroup = <int, List<PdfDockablePanel>>{};
            for (final p in onDock) {
              final g = prefs.panelGroup(p);
              if (!byGroup.containsKey(g)) {
                byGroup[g] = [];
                order.add(g);
              }
              byGroup[g]!.add(p);
            }
            final children = <Widget>[];
            for (final g in order) {
              final members = byGroup[g]!;
              final Widget child;
              if (members.length == 1) {
                child = standalonePanel(members.first);
              } else {
                child = PdfPanelTabGroup(
                  key: ValueKey('pdf-panel-tabgroup-${dock.name}-$g'),
                  dock: dock,
                  width: 300,
                  minWidth: 200,
                  maxWidth: 560,
                  persistedWidth: prefs.panelGroupWidth(dock),
                  onPersistWidth: (w) => prefs.setPanelGroupWidth(dock, w),
                  gripKey: ValueKey('pdf-panel-tabgroup-grip-${dock.name}-$g'),
                  entries: [
                    for (final m in members)
                      PdfPanelTabEntry(
                        panel: m,
                        body: tabBody(m, dock),
                        onClose: closePanel(m),
                      ),
                  ],
                );
              }
              // dropping another panel onto this one tabs it into this group
              children.add(PdfPanelTabDropRegion(
                members: members.toSet(),
                onJoin: (dragged) => _joinPanel(dragged, dock, g),
                child: child,
              ));
            }
            // host panels dock standalone, after the stock ones
            if (!useSheets) {
              for (final panel in visibleExtras) {
                if (extraDock(panel) == dock) {
                  children.add(extraFrame(panel, bottomSheet: false));
                }
              }
            }
            return children;
          }

          final sheets = !useSheets
              ? const <Widget>[]
              : <Widget>[
                  if (showThumbnailsPanel)
                    PdfPanelBottomSheet(
                      key: const ValueKey('pdf-shell-thumbnails-sheet'),
                      title: pdfL10n(context).shellPanelPages,
                      closeKey:
                          const ValueKey('pdf-shell-thumbnails-sheet-close'),
                      onClose: () => prefs.showThumbnailSidebar = false,
                      child: thumbnails(bottomSheet: true),
                    ),
                  if (showSearchPanel)
                    PdfPanelBottomSheet(
                      key: const ValueKey('pdf-shell-search-sheet'),
                      title: pdfL10n(context).shellPanelSearchResults,
                      closeKey: const ValueKey('pdf-shell-search-sheet-close'),
                      onClose: () => prefs.showSearchResultsPanel = false,
                      child: searchResults(bottomSheet: true),
                    ),
                  if (showBookmarksPanel)
                    PdfPanelBottomSheet(
                      key: const ValueKey('pdf-shell-bookmarks-sheet'),
                      title: pdfL10n(context).shellPanelBookmarks,
                      closeKey:
                          const ValueKey('pdf-shell-bookmarks-sheet-close'),
                      onClose: () => prefs.showBookmarkSidebar = false,
                      child: bookmarks(bottomSheet: true),
                    ),
                  if (showAnnotationsPanel)
                    PdfPanelBottomSheet(
                      key: const ValueKey('pdf-shell-annotations-sheet'),
                      title: pdfL10n(context).shellPanelAnnotations,
                      closeKey:
                          const ValueKey('pdf-shell-annotations-sheet-close'),
                      onClose: () => prefs.showAnnotationSidebar = false,
                      child: annotations(bottomSheet: true),
                    ),
                  if (showMarkupsPanel)
                    PdfPanelBottomSheet(
                      key: const ValueKey('pdf-shell-markups-sheet'),
                      title: pdfL10n(context).markupsTitle,
                      closeKey: const ValueKey('pdf-shell-markups-sheet-close'),
                      onClose: () => prefs.showMarkupsPanel = false,
                      child: markups(bottomSheet: true),
                    ),
                  if (showPropertiesPanel)
                    PdfPanelBottomSheet(
                      key: const ValueKey('pdf-shell-properties-sheet'),
                      title: pdfL10n(context).shellPanelProperties,
                      closeKey:
                          const ValueKey('pdf-shell-properties-sheet-close'),
                      onClose: () => prefs.showPropertiesPanel = false,
                      child: properties(bottomSheet: true),
                    ),
                  if (showAnnotationLibraryPanel)
                    PdfPanelBottomSheet(
                      key: const ValueKey('pdf-shell-annotation-library-sheet'),
                      title: pdfL10n(context).annotationLibraryTitle,
                      closeKey: const ValueKey(
                          'pdf-shell-annotation-library-sheet-close'),
                      onClose: () => prefs.showAnnotationLibraryPanel = false,
                      child: annotationLibrary(bottomSheet: true),
                    ),
                  for (final panel in visibleExtras)
                    PdfPanelBottomSheet(
                      key: ValueKey('pdf-shell-panel-${panel.id}-sheet'),
                      title: panel.label,
                      closeKey:
                          ValueKey('pdf-shell-panel-${panel.id}-sheet-close'),
                      onClose: () => setExtraOpen(panel, false),
                      child: extraFrame(panel, bottomSheet: true),
                    ),
                ];
          // On a phone the toolbar collapses to a solid bar (below the
          // compact width - the same breakpoint as the header and panels);
          // floating it over the page there hides the bottom of the content
          // behind it, so dock it below the viewer instead, where it takes
          // its own layout space. Above the breakpoint it stays a set of
          // transparent floating cards with the page showing through the
          // gaps.
          final showToolbar = features.toolbar && sheets.isEmpty && !altView;
          final dockToolbar =
              showToolbar && constraints.maxWidth < pdfCompactWidthOf(context);
          // the stock toolbar docks as solid bands around the content (the
          // default) or floats over the viewer; a host's own toolbar floats
          final floatToolbar =
              prefs.toolbarFloating || widget.toolbarBuilder != null;
          // the docked main toolbar can sit in the header's free space
          // (toolbarMainInHeader) while it is on top and a header shows it;
          // a host header that leaves PdfHeaderParts.tools out keeps it below
          final mainInHeaderWanted = features.headerBar &&
              showToolbar &&
              !dockToolbar &&
              !floatToolbar &&
              !altView &&
              prefs.toolbarMainInHeader &&
              prefs.toolbarDock == PdfPanelDock.top &&
              // page number + zoom + search + the main toolbar + view
              // options + the panel switch (+ save) need about this much;
              // narrower, the header would scroll its panel switch away
              constraints.maxWidth >= _mainInHeaderMinWidth;
          final mainInHeader = mainInHeaderWanted &&
              (widget.headerBuilder == null || _headerToolsMounted);
          PdfEditingToolbar stockToolbar(
                  {Widget? body, bool mainToolbarOnly = false}) =>
              PdfEditingToolbar(
                controller: session,
                viewerController: _viewer,
                // save lives in the header now, not the dock
                textPrompt: widget.textPrompt ?? pdfPresentTextPrompt,
                styledTextPrompt:
                    widget.styledTextPrompt ?? pdfPresentStyledTextPrompt,
                imagePicker: widget.imagePicker,
                formImagePicker: widget.formImagePicker,
                onExportSelectedContentImage:
                    widget.onExportSelectedContentImage,
                fontPicker: widget.fontPicker,
                onExportCustomStamps: widget.onExportCustomStamps,
                onImportCustomStamps: widget.onImportCustomStamps,
                onAnnotationLibraryPressed: features.annotationLibrary
                    ? () => prefs.showAnnotationLibraryPanel =
                        !prefs.showAnnotationLibraryPanel
                    : null,
                onFindToRedact: features.search && features.searchResultsPanel
                    ? _commands.findToRedact
                    : null,
                palette: widget.palette,
                tools: availableTools,
                groups: features.toolGroups,
                toolGroups: widget.toolGroups,
                toolShortcuts: availableShortcuts,
                showMarkup: features.markup,
                showUndoRedo: features.undoRedo,
                showColor: features.colorControls,
                showStyle: features.styleControls,
                showFlatten: features.flatten,
                showColorProcessing: features.colorProcessing,
                showAnnotationLibrary: features.annotationLibrary,
                dock: prefs.toolbarDock,
                // floating, the bars spread over the viewer's edges and
                // each one can be dragged (or menu-placed) to another;
                // the phone bar stays one fixed bar
                onDock: dockToolbar ? null : (dock) => prefs.toolbarDock = dock,
                onFloatingChanged: dockToolbar
                    ? null
                    : (value) => prefs.toolbarFloating = value,
                overlay: !dockToolbar && body == null,
                body: body,
                toolStripDocks: prefs.toolStripDocks,
                onToolStripDock: dockToolbar ? null : prefs.setToolStripDock,
                styleBarDock: prefs.styleBarDock,
                packToolbars: prefs.toolbarPackTightly,
                mainInHeader: mainInHeader,
                mainToolbarOnly: mainToolbarOnly,
                showNames: prefs.toolbarShowNames,
                // the grips (move to an edge, reorder) show only while the
                // user customizes the toolbars; the phone bar has none
                showGrips: prefs.toolbarCustomizing,
                onDoneCustomizing: () => prefs.toolbarCustomizing = false,
                layoutPreferences: prefs,
                toolStripOrder: prefs.toolStripOrder,
                onToolStripOrder: dockToolbar
                    ? null
                    : (order) => prefs.toolStripOrder = order,
                onStyleBarDock:
                    dockToolbar ? null : (dock) => prefs.styleBarDock = dock,
                compact: dockToolbar,
                cardAlignment: switch (prefs.toolbarDock) {
                  PdfPanelDock.left => Alignment.centerLeft,
                  PdfPanelDock.right => Alignment.centerRight,
                  PdfPanelDock.top || PdfPanelDock.bottom => Alignment.center,
                },
                leading: widget.toolbarLeading,
                trailing: widget.toolbarTrailing,
              );
          final toolbar = !showToolbar || (!dockToolbar && !floatToolbar)
              ? null
              : widget.toolbarBuilder?.call(context, session, _viewer) ??
                  stockToolbar();
          final barsDocked = showToolbar && !dockToolbar && !floatToolbar;
          final toolbarFrame = barsDocked
              ? (Widget content) => stockToolbar(body: content)
              : null;
          final viewOptionsControl = PdfShellControlItem(
            key: const ValueKey('pdf-shell-view-options'),
            group: PdfShellControlGroup.actions,
            icon: Icons.display_settings_outlined,
            label: pdfL10n(context).shellSettings,
            onPressed: () {
              showPdfShellViewOptionsSheet(
                context,
                preferences: prefs,
                pageColor: features.pageColorEditable,
                editingGuides: true,
                author: features.author,
                authorName: session.preferences.author,
                onAuthorPressed: _promptAuthor,
                toolShortcuts: availableShortcuts,
                onToolShortcutsChanged: (value) =>
                    setState(() => _toolShortcuts = value),
                tools: availableTools,
              );
            },
          );
          // Every view mode gets a one-tap tile in the compact Controls
          // sheet. Reflow had one already - phone readers reach for it often -
          // and Page grid, which is just as much a mode, was reachable only by
          // opening Settings from here and scrolling to a checkbox.
          final viewModeControls = pdfShellViewModeControls(
            context,
            viewMode: viewMode,
            reflow: features.reflowView,
            pageGrid: features.thumbnails,
          );
          final panelItems = [
            if (features.searchResultsPanel)
              PdfShellPanelItem(
                key: const ValueKey('pdf-shell-search-results-toggle'),
                icon: Icons.manage_search,
                tooltip: pdfL10n(context).shellPanelSearchResults,
                selected: prefs.showSearchResultsPanel,
                onPressed: () => prefs.showSearchResultsPanel =
                    !prefs.showSearchResultsPanel,
              ),
            if (features.thumbnails)
              PdfShellPanelItem(
                key: const ValueKey('pdf-shell-thumbnails-toggle'),
                icon: Icons.grid_view,
                tooltip: pdfL10n(context).shellPanelPages,
                selected: showThumbnails,
                onPressed: () => prefs.showThumbnailSidebar = !showThumbnails,
              ),
            if (features.bookmarks)
              PdfShellPanelItem(
                key: const ValueKey('pdf-shell-bookmarks-toggle'),
                icon: Icons.bookmarks_outlined,
                tooltip: pdfL10n(context).shellPanelBookmarks,
                selected: prefs.showBookmarkSidebar,
                onPressed: () =>
                    prefs.showBookmarkSidebar = !prefs.showBookmarkSidebar,
              ),
            if (features.annotationSidebar)
              PdfShellPanelItem(
                key: const ValueKey('pdf-shell-annotations-toggle'),
                icon: Icons.list_alt,
                tooltip: pdfL10n(context).shellPanelAnnotations,
                selected: prefs.showAnnotationSidebar,
                onPressed: () =>
                    prefs.showAnnotationSidebar = !prefs.showAnnotationSidebar,
              ),
            if (features.markupsList)
              PdfShellPanelItem(
                key: const ValueKey('pdf-shell-markups-toggle'),
                icon: Icons.table_chart_outlined,
                tooltip: pdfL10n(context).markupsTitle,
                selected: prefs.showMarkupsPanel,
                onPressed: () =>
                    prefs.showMarkupsPanel = !prefs.showMarkupsPanel,
              ),
            if (features.annotationLibrary)
              PdfShellPanelItem(
                key: const ValueKey('pdf-shell-annotation-library-toggle'),
                icon: Icons.collections_bookmark_outlined,
                tooltip: pdfL10n(context).annotationLibraryTitle,
                selected: prefs.showAnnotationLibraryPanel,
                onPressed: () => prefs.showAnnotationLibraryPanel =
                    !prefs.showAnnotationLibraryPanel,
              ),
            if (features.propertiesPanel)
              PdfShellPanelItem(
                key: const ValueKey('pdf-shell-properties-toggle'),
                icon: Icons.tune,
                tooltip: pdfL10n(context).shellPanelProperties,
                selected: prefs.showPropertiesPanel,
                onPressed: () =>
                    prefs.showPropertiesPanel = !prefs.showPropertiesPanel,
              ),
            for (final panel in widget.extraPanels)
              if (panel.showInPanelSwitch)
                PdfShellPanelItem(
                  key: ValueKey('pdf-shell-panel-${panel.id}-toggle'),
                  icon: panel.icon,
                  tooltip: panel.label,
                  selected: extraOpen(panel),
                  onPressed: () => setExtraOpen(panel, !extraOpen(panel)),
                ),
          ];
          final compact = constraints.maxWidth < pdfCompactWidthOf(context);
          final header = features.headerBar
              // under the bar, so a header sized by the status-bar inset
              // reads the one the bar holds steady
              ? Builder(
                  builder: (context) => _buildHeader(
                    context,
                    altView: altView,
                    prefs: prefs,
                    viewMode: viewMode,
                    features: features,
                    session: session,
                    availableShortcuts: availableShortcuts,
                    availableTools: availableTools,
                    panelItems: panelItems,
                    viewModeControls: viewModeControls,
                    viewOptionsControl: viewOptionsControl,
                    compact: compact,
                    tools: mainInHeaderWanted
                        ? _HeaderToolsSlot(
                            onMounted: _setHeaderToolsMounted,
                            child: stockToolbar(mainToolbarOnly: true),
                          )
                        : null,
                    roomy: constraints.maxWidth >= 960,
                  ),
                )
              : null;
          // Phone chrome steps aside for reading (scroll on to hide, back or
          // tap to show) but never while it is in use: a drawing/editing
          // tool armed, something selected, a sheet up, or the grid it
          // navigates from.
          final autoHide = features.autoHideChrome && compact;
          _chrome.pinned = !autoHide ||
              // a screen reader can neither see that the bars have gone nor
              // tap an empty bit of page to call them back
              MediaQuery.accessibleNavigationOf(context) ||
              sheets.isNotEmpty ||
              gridActive ||
              // Select is the resting mode the app opens in - reading, not
              // a tool in use; a selection it makes pins below
              (session.tool != null && session.tool != PdfEditTool.select) ||
              session.markupTool != null ||
              session.hasAnnotationSelection ||
              session.selectedElement != null;
          Widget autoHideBar(Widget child, AxisDirection edge) =>
              PdfAutoHideBar(
                controller: _chrome,
                edge: edge,
                enabled: autoHide,
                child: child,
              );
          return Column(children: [
            if (header != null) autoHideBar(header, AxisDirection.up),
            Expanded(
              child: PdfShellPanelLayout(
                leadingPanels: dockedPanels(PdfPanelDock.left),
                topPanels: dockedPanels(PdfPanelDock.top),
                bottomPanels: dockedPanels(PdfPanelDock.bottom),
                onPanelDock: _setPanelDock,
                onHostPanelDock: widget.extraPanels.isEmpty
                    ? null
                    : (panel, dock) => prefs.setExtraPanelDock(panel.id, dock),
                viewer: PdfChromeAutoHideListener(
                  controller: _chrome,
                  child: reflowActive
                      ? PdfReflowView(
                          document: session.document,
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
                          document: session.document,
                          controller: _viewer,
                          editing: session,
                          onAction: widget.onAction,
                          onAnnotationTap: widget.onAnnotationTap,
                          onPlainTap: autoHide ? _chrome.toggle : null,
                          pageOverlayBuilder: widget.pageOverlayBuilder,
                          annotationMenuBuilder: widget.annotationMenuBuilder,
                          onSaveAnnotationImage:
                              widget.onExportSelectedContentImage,
                          textMenuBuilder: widget.textMenuBuilder,
                          annotationMenuEntries: widget.annotationMenuEntries,
                          textMenuEntries: widget.textMenuEntries,
                          formFieldMenuEntries: widget.formFieldMenuEntries,
                          contextMenuEnabled: widget.contextMenuEnabled,
                          showSelectionChip: widget.showSelectionChip,
                          showInlineTextStyleChip:
                              widget.showInlineTextStyleChip,
                          onContextMenuRequested: widget.onContextMenuRequested,
                          formImagePicker: widget.formImagePicker,
                          imagePicker: widget.imagePicker,
                          systemPdfPasteProvider: widget.systemPdfPasteProvider,
                          systemImagePasteProvider:
                              widget.systemImagePasteProvider,
                          systemImagePasteOverridesLocalClipboard:
                              widget.systemImagePasteOverridesLocalClipboard,
                          systemTextPasteProvider:
                              widget.systemTextPasteProvider,
                          onSnapshot: widget.onSnapshot,
                          onPlaceSignature: widget.onPlaceSignature,
                          editingTextPrompt: widget.textPrompt,
                          editingStyledTextPrompt: widget.styledTextPrompt,
                          editingPalette: widget.palette,
                          textSelectionEditing: (availableTools == null ||
                                  availableTools
                                      .contains(PdfEditTool.content)) &&
                              (features.toolGroups == null ||
                                  features.toolGroups!
                                      .contains(PdfEditToolGroup.edit)),
                          textSelectionMarkup: features.markup &&
                              (features.toolGroups == null ||
                                  features.toolGroups!
                                      .contains(PdfEditToolGroup.markup)),
                          // The desktop toolbar floats over the viewer. Leave a
                          // scrollable tail tall enough for its dock and
                          // contextual strip, so the last page can move fully
                          // clear of the controls instead of being trapped
                          // underneath them.
                          trailingPadding: showToolbar &&
                                  !dockToolbar &&
                                  floatToolbar &&
                                  _toolbarUsesBottom(prefs)
                              ? 144
                              : _lastPageGap,
                          pageLayout: prefs.twoPageView
                              ? widget.pageLayout.withFacing(true,
                                  coverPage: prefs.twoPageCoverPage)
                              : widget.pageLayout,
                          initialFit: widget.initialFit,
                          toolShortcuts: availableShortcuts,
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
                          // while the full-area page grid overlays the viewer,
                          // pause the viewer entirely: its (invisible) page
                          // renders and preview prerender both compete for the
                          // single render worker and would starve the grid's own
                          // thumbnails. It stays laid out, so tapping a grid
                          // page still scrolls it before the grid closes.
                          active: !gridActive,
                        ),
                ),
                trailingPanels: dockedPanels(PdfPanelDock.right),
                bottomSheets: sheets,
                // a list to work down: keep each markup it opens in sight
                bottomSheetsInsetViewer: showMarkupsPanel,
                overlays: [
                  // the page grid covers the (still-mounted) viewer: a tap can
                  // scroll the live viewer underneath, then the grid closes to
                  // reveal the chosen page. Opaque, so the viewer takes no
                  // taps while it shows.
                  if (gridActive) Positioned.fill(child: pageGrid()),
                ],
                // on wide screens the toolbar floats over the bottom of the
                // content, Acrobat/Bluebeam-style; on phones it docks below
                // (see dockToolbar) so its solid bar never hides the page
                floatingToolbar:
                    toolbar != null && !dockToolbar ? toolbar : null,
                floatingToolbarDock: prefs.toolbarDock,
                // the stock toolbar lays its bars out on every edge itself
                floatingToolbarFillsViewer: widget.toolbarBuilder == null,
                dockedToolbar: toolbar != null && dockToolbar
                    ? autoHideBar(toolbar, AxisDirection.down)
                    : null,
                toolbarFrame: toolbarFrame,
                onToolbarDock: (toolbar != null || barsDocked) && !dockToolbar
                    ? (dock) => prefs.toolbarDock = dock
                    : null,
              ),
            ),
          ]);
        },
      );
    });
    if (widget.viewerTheme != null) {
      body = PdfViewerTheme(data: widget.viewerTheme!, child: body);
    }
    // one set of commands for the toolbar, the viewer's tool shortcuts and
    // anything the host builds in (toolbarBuilder, overlays)
    body = PdfEditorCommandsScope(commands: _commands, child: body);
    final bindings = <ShortcutActivator, VoidCallback>{
      ..._shell.searchShortcuts(enabled: features.headerBar && features.search),
      // ⌘S / Ctrl+S saves through the host's [onSave], the same path the
      // toolbar's save button takes. ⌘⇧S / Ctrl+Shift+S invokes the
      // host's Save As path when one is provided.
      if (widget.onSave != null) ...{
        const SingleActivator(LogicalKeyboardKey.keyS, meta: true): _save,
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): _save,
      },
      if (widget.onSaveAs != null) ...{
        const SingleActivator(LogicalKeyboardKey.keyS, meta: true, shift: true):
            _saveAs,
        const SingleActivator(LogicalKeyboardKey.keyS,
            control: true, shift: true): _saveAs,
      },
      // ⌘⇧X / Ctrl+Shift+X exports pages (the selection, else a range)
      if (widget.onExportPages != null) ...{
        const SingleActivator(LogicalKeyboardKey.keyX, meta: true, shift: true):
            () => unawaited(_exportPages()),
        const SingleActivator(LogicalKeyboardKey.keyX,
            control: true, shift: true): () => unawaited(_exportPages()),
      },
    };
    if (bindings.isNotEmpty) {
      body = CallbackShortcuts(bindings: bindings, child: body);
    }
    return body;
  }
}

/// Reports whether the header tools part is mounted (see
/// `_PdfEditorViewState._headerToolsMounted`), after the frame that mounts
/// or drops it.
class _HeaderToolsSlot extends StatefulWidget {
  const _HeaderToolsSlot({required this.onMounted, required this.child});

  final ValueChanged<bool> onMounted;
  final Widget child;

  @override
  State<_HeaderToolsSlot> createState() => _HeaderToolsSlotState();
}

class _HeaderToolsSlotState extends State<_HeaderToolsSlot> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.onMounted(true));
  }

  @override
  void dispose() {
    final onMounted = widget.onMounted;
    WidgetsBinding.instance.addPostFrameCallback((_) => onMounted(false));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
        key: const ValueKey('pdf-header-tools'),
        padding: const EdgeInsetsDirectional.only(start: 12),
        child: widget.child,
      );
}
