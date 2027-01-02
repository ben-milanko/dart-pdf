import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:dart_pdf_tabs/dart_pdf_tabs.dart';
import 'package:flutter/foundation.dart';

import 'form_secrets.dart';
import 'scanned_document.dart';
import 'unsaved_changes.dart';
import 'signature_trust.dart';

/// A detached snapshot used to move a live document into another native
/// window.
///
/// The current revision and its saved baseline travel together, preserving
/// the dirty/unsaved state and save destination. The receiving window creates
/// fresh editor and viewer controllers, so undo history and viewport state do
/// not cross the window boundary.
@immutable
class DocumentHandoff {
  const DocumentHandoff({
    required this.bytes,
    required this.title,
    required this.savedLength,
    this.originPath,
    this.originBookmark,
    this.originToken,
    this.originUri,
    this.cachePath,
  });

  /// Snapshots an editable tab without sharing its mutable controller with a
  /// second Flutter view. The source remains alive until the destination has
  /// accepted this handoff, so a failed native drop cannot lose edits.
  factory DocumentHandoff.fromTab(DocumentTab tab) {
    final session = tab.session;
    if (session == null) {
      throw StateError('Only editable document tabs can move between windows');
    }
    return DocumentHandoff(
      bytes: Uint8List.fromList(session.bytes),
      title: tab.title,
      savedLength: tab.savedLength,
      originPath: tab.originPath,
      originBookmark: tab.originBookmark,
      originToken: tab.originToken,
      originUri: tab.originUri,
      cachePath: tab.cachePath,
    );
  }

  final Uint8List bytes;
  final String title;
  final int savedLength;
  final String? originPath;
  final String? originBookmark;
  final String? originToken;
  final String? originUri;
  final String? cachePath;

  bool get isDirty => bytes.length != savedLength;
}

/// One open document. Holds its own edit session and viewer controller so
/// switching tabs preserves edits, undo history, and scroll position.
///
/// A tab is one of five kinds: a normal editable [document], a [loading]
/// placeholder, a read-only [preview] painting from a progressive first paint
/// while the full bytes stream in, an [error] placeholder, or a two-file
/// [comparison].
class DocumentTab implements DocumentTabEntry {
  late final pendingScans = PendingScans();

  /// Whether a new document opens in Hand mode rather than Select mode.
  ///
  /// On a phone or tablet (Android/iOS, native or mobile web) a finger on
  /// the page should scroll and pinch, not grab what is under it, so the
  /// document opens in Hand mode. Everywhere else it opens in Select mode,
  /// so a click picks, moves and resizes what is on the page straight away.
  /// Either way the other mode and every tool stay one toolbar tap away.
  static bool get opensInHandMode =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  static PdfEditingController _initialModeController(
    Uint8List bytes,
    PdfEditingPreferences preferences,
  ) {
    final controller = PdfEditingController(bytes,
        preferences: preferences, formSecretStore: appFormSecretStore);
    if (opensInHandMode) {
      controller.activateHandMode();
    } else {
      controller.tool = PdfEditTool.select;
    }
    // Off-web: live revocation checks + EU trusted list roots for the
    // signature panel (see signature_trust.dart).
    SignatureTrust.platformDefault?.attach(controller);
    return controller;
  }

  DocumentTab.loading(
      {required this.title,
      this.originPath,
      this.originBookmark,
      this.originToken,
      this.originUri,
      this.cachePath})
      : session = null,
        viewer = null,
        savedLength = 0,
        error = null,
        compareBefore = null,
        compareAfter = null,
        isLoading = true;

  DocumentTab.document({
    required this.title,
    required Uint8List bytes,
    required PdfEditingPreferences preferences,
    this.originPath,
    this.originBookmark,
    this.originToken,
    this.originUri,
    this.cachePath,
    bool initiallyDirty = false,
    int? savedLength,
  })  : session = _initialModeController(bytes, preferences),
        viewer = PdfViewerController(),
        // Normally the opened bytes *are* the saved baseline. Crash recovery is
        // the exception: it reopens a document at the revision that was in
        // flight, and passes the baseline the lost tab had, so the recovered
        // tab comes back dirty in exactly the same way (see autosave.dart).
        savedLength = savedLength ?? (initiallyDirty ? -1 : bytes.length),
        error = null,
        compareBefore = null,
        compareAfter = null,
        isLoading = false;

  /// The editable document a placeholder, [deferred] or [preview] tab
  /// becomes once its complete [bytes] are in hand, carrying its title and
  /// save destination forward. A mobile reference token is not carried: it
  /// only serves the progressive first paint, and the promoted tab is backed
  /// by its snapshot ([cachePath]) instead. A writable [originUri] is carried:
  /// it is where Save writes.
  DocumentTab.promoted(
    DocumentTab from, {
    required Uint8List bytes,
    required PdfEditingPreferences preferences,
  }) : this.document(
          title: from.title,
          bytes: bytes,
          preferences: preferences,
          originPath: from.originPath,
          originBookmark: from.originBookmark,
          originUri: from.originUri,
          cachePath: from.cachePath,
        );

  /// The editable document a [DocumentHandoff] from another window becomes:
  /// every origin field and the saved baseline travel with it, so the tab
  /// arrives exactly as dirty as it left.
  DocumentTab.fromHandoff(
    DocumentHandoff handoff, {
    required PdfEditingPreferences preferences,
  }) : this.document(
          title: handoff.title,
          bytes: handoff.bytes,
          preferences: preferences,
          originPath: handoff.originPath,
          originBookmark: handoff.originBookmark,
          originToken: handoff.originToken,
          originUri: handoff.originUri,
          cachePath: handoff.cachePath,
          savedLength: handoff.savedLength,
        );

  /// The document crash recovery reopens ([RecoveredDocument]) at the
  /// revision that was in flight, still pointed at its save destination and
  /// exactly as dirty as it was: the baseline is what had reached the real
  /// destination, not the recovered revision. [cachePath] overrides the
  /// record's snapshot key once it has been resolved to a live one.
  DocumentTab.recovered(
    RecoveredDocument recovered, {
    required PdfEditingPreferences preferences,
    String? cachePath,
  }) : this.document(
          title: recovered.record.title,
          bytes: recovered.bytes,
          preferences: preferences,
          originPath: recovered.record.originPath.isEmpty
              ? null
              : recovered.record.originPath,
          originBookmark: recovered.record.originBookmark,
          originUri: recovered.record.originUri,
          cachePath: cachePath ?? recovered.record.cachePath,
          savedLength: recovered.record.savedLength,
        );

  /// A document whose bytes are already in hand but not yet parsed: the
  /// expensive [PdfEditingController] construction (a synchronous PDF open,
  /// noticeable for large files) is postponed until this tab is first
  /// activated. Opening a batch of files this way keeps only the tab the user
  /// is looking at on the parse hot path; the rest materialize as they are
  /// visited. See [EditorScreen] materialization.
  DocumentTab.deferred({
    required this.title,
    required Uint8List bytes,
    this.originPath,
    this.originBookmark,
    this.originUri,
    this.cachePath,
  })  : session = null,
        viewer = null,
        savedLength = bytes.length,
        error = null,
        compareBefore = null,
        compareAfter = null,
        isLoading = false,
        deferredBytes = bytes;

  /// A file-backed document known only by its path (session restore), with no
  /// bytes read yet: reading and rendering are postponed until the tab is first
  /// shown, when it opens *progressively* (see [EditorScreen] materialization).
  /// This keeps launch cheap even when the last session held several big
  /// cloud-synced files - only the active tab pulls any bytes, and it first-
  /// paints from ranges rather than waiting on a whole-file read.
  DocumentTab.deferredPath({
    required this.title,
    this.originPath,
    this.originBookmark,
    this.cachePath,
  })  : session = null,
        viewer = null,
        savedLength = 0,
        error = null,
        compareBefore = null,
        compareAfter = null,
        isLoading = false {
    _deferredPath = true;
  }

  /// A read-only first paint from a progressive open: the ranged loader has
  /// assembled just enough of the file to render (a sparse buffer - live
  /// objects present, free space still zero), so the viewer paints in ~1-2 s
  /// even from a slow cloud-synced file while the complete bytes stream in
  /// behind it. [progress] tracks that background full read (0-1); [cancel]
  /// aborts both the read and any in-flight ranged fetch when the tab closes.
  /// When the full bytes land the app swaps this for a real
  /// [DocumentTab.document] (see EditorScreen), so edit affordances (Save,
  /// Digitally sign) light up only once the whole file is in hand.
  DocumentTab.preview({
    required this.title,
    required PdfDocument document,
    required Uint8List previewBytes,
    required this.progress,
    required this.cancel,
    this.originPath,
    this.originBookmark,
    this.originToken,
    this.cachePath,
  })  : session = null,
        viewer = PdfViewerController(),
        previewDocument = document,
        _previewBytes = previewBytes,
        savedLength = 0,
        error = null,
        compareBefore = null,
        compareAfter = null,
        isLoading = false;

  DocumentTab.error({required this.title, required this.error})
      : session = null,
        viewer = null,
        originPath = null,
        originBookmark = null,
        cachePath = null,
        savedLength = 0,
        compareBefore = null,
        compareAfter = null,
        isLoading = false;

  /// A document-comparison tab hosting a [PdfComparisonView] over two files.
  DocumentTab.comparison({
    required this.title,
    required Uint8List before,
    required Uint8List after,
    String? beforeName,
    String? afterName,
    bool overlay = false,
  })  : session = null,
        viewer = null,
        error = null,
        originPath = null,
        originBookmark = null,
        cachePath = null,
        savedLength = 0,
        compareBefore = before,
        compareAfter = after,
        isLoading = false {
    compareBeforeName = beforeName;
    compareAfterName = afterName;
    compareOverlay = overlay;
  }

  /// The filename shown by the tab. Save As updates it to the chosen file's
  /// name; mobile title taps rename the app's copy and its share filename.
  /// Both keep this tab's editing and viewer sessions alive.
  @override
  String title;
  final String? error;
  final bool isLoading;

  /// The unparsed bytes of a [DocumentTab.deferred] tab, held until the tab is
  /// activated and its edit session is built. Null on every other kind.
  Uint8List? deferredBytes;

  /// True while this tab holds bytes it has not yet parsed into a session.
  bool get isDeferred => deferredBytes != null;

  bool _deferredPath = false;

  /// True while this tab knows only its path and has read no bytes yet - it
  /// opens progressively the first time it is shown (see [DocumentTab.deferredPath]).
  bool get isDeferredPath => _deferredPath;

  /// A tab that has not opened its document yet: still loading, or deferred
  /// until first shown (see [DocumentTabs.focusOpened]).
  @override
  bool get isPlaceholder => isDeferredPath || isDeferred || isLoading;

  /// The read-only document rendered during a progressive first paint (see
  /// [DocumentTab.preview]); null on every other kind.
  PdfDocument? previewDocument;

  /// The sparse buffer the [previewDocument] renders from.
  Uint8List? _previewBytes;

  /// The sparse bytes a [preview] tab paints from until the full read lands.
  Uint8List? get previewBytes => _previewBytes;

  /// Progress (0-1) of the background full read behind a [preview] first paint.
  ValueNotifier<double>? progress;

  /// Cancels the progressive load (ranged fetch + background full read) when a
  /// [preview] tab is closed before its full bytes arrive.
  PdfCancelToken? cancel;

  /// True while this tab is a read-only progressive first paint awaiting its
  /// complete bytes.
  bool get isPreview => previewDocument != null;

  /// Guards against kicking off materialization more than once while the
  /// placeholder frame is still on screen (build can run several times).
  bool materializing = false;

  /// Whether automatic OCR has already looked at this tab's document (see
  /// `EditorScreen._maybeAutoOcr`), so it runs at most once per tab.
  bool autoOcrChecked = false;

  /// Whether the scanned line-art survey has looked at (or is about to look
  /// at) this tab's document (see `EditorScreen._maybeSuggestLineArt`).
  bool lineArtChecked = false;

  /// The writable on-disk origin (desktop), when the document was opened from
  /// a real path. Save writes back here; updated when a Save As lands on a new
  /// path. Null means save-as only.
  String? originPath;

  /// macOS security-scoped bookmark for [originPath], when available.
  String? originBookmark;

  /// Opaque native reference to a mobile pick's *original* file (Android
  /// persisted `content://` Uri; iOS security-scoped bookmark), when the tab
  /// was opened progressively through the mobile reference picker (#364). Used
  /// to build the ranged byte source and the full-read fallback while the
  /// progressive first paint is on screen; null on desktop/web and after the
  /// tab swaps to its complete, snapshotted bytes.
  String? originToken;

  /// The picked mobile file Save writes back into (#1304): the reference
  /// picker's token (an Android `content://` Uri the app holds a persisted
  /// *write* grant for, or an iOS security-scoped bookmark). Unlike
  /// [originToken] it outlives the progressive open - it is carried through
  /// promotion and persisted with the session and Recent files - and it is
  /// set only when the provider accepts writes; null means Save shares a copy
  /// instead. Reads still go through the private snapshot ([cachePath]) or,
  /// on reopen, the Uri itself.
  String? originUri;

  /// The app-private byte snapshot backing a mobile pick (see pdf_cache.dart),
  /// or null when the document has a real [originPath] (desktop) or can't be
  /// snapshotted (web). Carried so the tab re-persists into the session and
  /// keeps its Recent entry reopenable across edits. Written just after open on
  /// mobile, once the snapshot is on disk, so it stays off the open hot path.
  String? cachePath;

  /// Byte length of the last-saved revision. Revisions are byte prefixes of one
  /// buffer, so length uniquely identifies a revision - the document is dirty
  /// when the current [PdfEditingController.bytes] length differs from this.
  int savedLength;

  /// The two documents a comparison tab diffs; null on every other tab.
  final Uint8List? compareBefore;
  final Uint8List? compareAfter;

  /// The names shown over a comparison's two sides, and whether it opens with
  /// one laid over the other.
  String? compareBeforeName;
  String? compareAfterName;
  bool compareOverlay = false;

  bool get isComparison => compareAfter != null;

  /// True when the document has edits not yet written to disk.
  bool get isDirty =>
      session != null &&
      (session!.hasPendingInk || session!.bytes.length != savedLength);

  /// True until this document has been saved at least once. A brand-new
  /// document (created via New, [initiallyDirty]) has no saved baseline, so
  /// it is savable even before the first edit; [markSaved] establishes the
  /// baseline and clears this.
  bool get isUnsaved => session != null && savedLength < 0;

  /// Marks the revision written by a save as the baseline. An asynchronous
  /// destination may finish after further edits, so it supplies [length].
  void markSaved({int? length}) {
    if (session != null) savedLength = length ?? session!.bytes.length;
  }

  /// Null for an error or comparison tab. Preferences are owned by the app,
  /// so they outlive every tab.
  final PdfEditingController? session;
  final PdfViewerController? viewer;

  PdfEditorCommands? _commands;

  /// The editor's commands for this tab - the same object its
  /// [PdfEditorView] runs its toolbar and tool shortcuts through, so the
  /// command palette arms tools exactly as the toolbar does (a measure tool
  /// asks for its scale first). Created on first use; null while the tab has
  /// no edit session.
  PdfEditorCommands? get commands {
    final session = this.session;
    final viewer = this.viewer;
    if (session == null || viewer == null) return null;
    return _commands ??= PdfEditorCommands(
      controller: session,
      viewerController: viewer,
      features: const PdfEditorFeatures(),
    );
  }

  /// A stable identity per open document, used by the shells to remember the
  /// scroll position and zoom across reopens: the file it was opened from
  /// (or its private snapshot), so two different files that share a name do
  /// not share a remembered viewport. A document with neither falls back to
  /// its title.
  String get documentId {
    final path = originPath;
    if (path != null && path.isNotEmpty) return path;
    final cache = cachePath;
    if (cache != null && cache.isNotEmpty) return cache;
    return title;
  }

  @override
  void dispose() {
    // Closing a still-loading preview cancels its ranged fetch and background
    // full read so a closed tab stops pulling bytes.
    cancel?.cancel();
    progress?.dispose();
    _commands?.dispose();
    if (session case final session?) {
      SignatureTrust.platformDefault?.detach(session);
      session.dispose();
    }
    viewer?.dispose();
  }
}
