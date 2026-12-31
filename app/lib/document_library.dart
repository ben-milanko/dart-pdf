import 'dart:async';

import 'package:dart_pdf_tabs/dart_pdf_tabs.dart';
import 'package:flutter/foundation.dart';

import 'document_tab.dart';
import 'pdf_cache.dart';
import 'recents.dart';
import 'session_store.dart';

/// The app's private copies of opened PDFs that have no reusable file path
/// (mobile and web picks); see pdf_cache.dart.
abstract interface class PdfSnapshotStore {
  /// Whether this platform keeps snapshots at all.
  bool get available;

  /// Stores [bytes], returning their key, or null when the write failed.
  Future<String?> store(Uint8List bytes, {bool ocrResult = false});

  /// Deletes every snapshot not in [keep], returning the keys still present,
  /// or null when unknown.
  Future<Set<String>?> prune(Set<String> keep);
}

/// [PdfSnapshotStore] over the platform's pdf_cache backend.
class PlatformPdfSnapshots implements PdfSnapshotStore {
  const PlatformPdfSnapshots();

  @override
  bool get available => canCacheRecentPdfs;

  @override
  Future<String?> store(Uint8List bytes, {bool ocrResult = false}) =>
      cacheOpenedPdf(bytes, ocrResult: ocrResult);

  @override
  Future<Set<String>?> prune(Set<String> keep) => pruneCachedPdfs(keep);
}

/// How a just-opened document reaches Recent files and session restore.
enum RecentRecording {
  /// Record it now: it has a reusable file origin or an existing snapshot,
  /// or the platform keeps no snapshots (the entry is then not reopenable).
  now,

  /// Snapshot its bytes first, then record the snapshot.
  afterSnapshot,
}

/// The one rule for [RecentRecording].
RecentRecording recentRecordingFor({
  required String? originPath,
  required String? cachePath,
  required bool canSnapshot,
}) =>
    originPath != null || cachePath != null || !canSnapshot
        ? RecentRecording.now
        : RecentRecording.afterSnapshot;

/// What session restore reads back for [tabs]: one entry per writable origin
/// (desktop) or private snapshot (mobile file cache, web IndexedDB), in strip
/// order. Tabs with neither - a derived or comparison tab, an error tab, or a
/// web pick whose snapshot failed - can't be read back and are skipped.
List<SessionDocument> sessionDocumentsOf(Iterable<DocumentTab> tabs) {
  final documents = <SessionDocument>[];
  final seen = <String>{};
  for (final tab in tabs) {
    final path = tab.originPath;
    final cachePath = tab.cachePath;
    final key = (path != null && path.isNotEmpty) ? path : cachePath;
    if (key == null || key.isEmpty || !seen.add(key)) continue;
    documents.add(
      SessionDocument(
        title: tab.title,
        path: path ?? '',
        cachePath: cachePath,
        bookmark: tab.originBookmark,
        uri: tab.originUri,
      ),
    );
  }
  return documents;
}

/// The open documents' persistence: the session the next launch restores,
/// the Recent files they are recorded under, and the private snapshots that
/// make a path-less pick reopenable.
///
/// Every change to [tabs] persists the session (after [onTabsChanged], which
/// is where the crash-recovery mirror learns what to watch), so no transition
/// can forget to. Snapshot writes and pruning are serialized, so a prune
/// never deletes a snapshot between its write and its Recent entry.
class DocumentLibrary {
  DocumentLibrary({
    required this.tabs,
    required this.session,
    required this.recents,
    this.snapshots = const PlatformPdfSnapshots(),
    this.persistsSession = true,
    this.onTabsChanged,
  }) {
    tabs.addListener(_onTabsChanged);
  }

  final DocumentTabs<DocumentTab> tabs;
  final SessionPersistence session;
  final RecentsLog recents;
  final PdfSnapshotStore snapshots;

  /// False for a secondary window: only the application session's owner
  /// writes the restore list.
  final bool persistsSession;

  /// Runs before every persist with the current tabs.
  final void Function(List<DocumentTab> tabs)? onTabsChanged;

  /// Held until the last session has been read back, so a launch can't
  /// overwrite it with the handful of tabs open so far.
  bool sessionLoaded = false;

  Future<void> _cacheWork = Future<void>.value();
  // A saved copy also covers all earlier work in the serial queue. Closing
  // a window need not wait for unrelated reads or later cache maintenance.
  Future<void>? _savedCopies;

  /// Wait for saved copies before tearing down the window, including any
  /// queued while the first write was in flight.
  Future<void> finishSavedCopies() async {
    while (_savedCopies != null) {
      await _savedCopies;
    }
  }

  bool _disposed = false;

  void _onTabsChanged() => unawaited(persist());

  /// Saves the restore list for the tabs open now.
  Future<void> persist() async {
    if (_disposed) return;
    onTabsChanged?.call(tabs.tabs);
    if (!persistsSession || !sessionLoaded) return;
    await session.save(sessionDocumentsOf(tabs.tabs));
  }

  /// Records [tab], just opened from [bytes], as a recent - snapshotting the
  /// bytes first when it has no reusable source ([recentRecordingFor]). The
  /// snapshot runs off the open hot path; await the result only to know when
  /// it landed.
  Future<void> recordOpened(DocumentTab tab, Uint8List bytes) async {
    switch (_recordingFor(tab)) {
      case RecentRecording.now:
        await recents.add(
          title: tab.title,
          path: tab.originPath,
          cachePath: tab.cachePath,
          bookmark: tab.originBookmark,
          uri: tab.originUri,
        );
        return;
      case RecentRecording.afterSnapshot:
        return snapshot(tab, bytes);
    }
  }

  /// Snapshots [tab]'s [bytes] when it has no reusable source yet (a mobile
  /// progressive open, a fresh scan renamed into a document), recording the
  /// recent once the snapshot lands. False, doing nothing, otherwise.
  Future<bool> snapshotIfUnbacked(DocumentTab tab, Uint8List bytes) async {
    if (_recordingFor(tab) != RecentRecording.afterSnapshot) return false;
    await snapshot(tab, bytes);
    return true;
  }

  RecentRecording _recordingFor(DocumentTab tab) => recentRecordingFor(
        originPath: tab.originPath,
        cachePath: tab.cachePath,
        canSnapshot: snapshots.available,
      );

  /// Downloads and shares provide no reusable destination. A snapshot
  /// may still be queued from opening the document.
  bool needsSavedSnapshot(DocumentTab tab) =>
      tab.originPath == null &&
      tab.originUri == null &&
      (snapshots.available || tab.cachePath != null);

  /// Copies [bytes] into the private store as [tab]'s reopenable source, then
  /// records the recent and re-persists the session. A failed write still
  /// records a (non-reopenable) recent. A completed save still belongs
  /// in Recent files if the user closes the tab during the write.
  Future<void> snapshot(DocumentTab tab, Uint8List bytes,
      {bool saved = false}) {
    _cacheWork = _cacheWork.then((_) async {
      await _snapshotNow(tab, bytes, saved);
      await _pruneNow();
    }).catchError(_cacheError);
    if (saved) {
      final pending = _savedCopies = _cacheWork;
      unawaited(pending.then((_) {
        if (_savedCopies == pending) _savedCopies = null;
      }));
    }
    return _cacheWork;
  }

  /// Makes completed OCR output reopenable on all supported platforms,
  /// including desktop, without enabling caching for ordinary desktop picks.
  /// Even a tab closed before the write finishes is kept in Recent files;
  /// the session excludes that tab and the job need not deliver it again.
  Future<bool> retainOcrResult(DocumentTab tab, Uint8List bytes) {
    final work = _cacheWork.then((_) async {
      if (_disposed) return false;
      final key = await snapshots.store(bytes, ocrResult: true);
      if (_disposed || key == null) return false;
      if (!await recents.add(title: tab.title, cachePath: key)) return false;
      if (tabs.contains(tab)) tab.cachePath = key;
      await persist();
      await _pruneNow();
      return true;
    });
    _cacheWork = work.then<void>((_) {}).catchError(_cacheError);
    return work;
  }

  Future<void> _snapshotNow(
      DocumentTab tab, Uint8List bytes, bool saved) async {
    if (_disposed || (!saved && !tabs.contains(tab))) return;
    // Resolve inside the queue: an earlier open or save may just have
    // installed a different content key. URI-backed entries keep their id.
    final replaces = tab.originUri == null
        ? tab.cachePath ?? (saved ? tab.title : null)
        : null;
    String? key;
    try {
      key = await snapshots.store(bytes);
    } catch (_) {
      // Treat an unavailable store like a rejected write. In particular,
      // never fall back to a pre-redaction copy after a successful save.
    }
    if (_disposed || (!saved && !tabs.contains(tab))) return;
    if (key != null || tab.originUri == null) tab.cachePath = key;
    await recents.add(
      title: tab.title,
      replaces: replaces,
      cachePath: key,
      bookmark: tab.originBookmark,
      uri: tab.originUri,
    );
    await persist();
  }

  // Cache maintenance is best effort. A failure must not strand later saves.
  void _cacheError(Object error) {
    debugPrint('PDF cache operation failed: $error');
  }

  /// Called after every prune (thumbnail retention hangs off it).
  void Function()? onPruned;

  /// Deletes snapshots no Recent entry refers to, after any in-flight
  /// snapshot write.
  Future<void> prune() =>
      _cacheWork = _cacheWork.then((_) => _pruneNow()).catchError(_cacheError);

  Future<void> _pruneNow() async {
    if (_disposed) return;
    final keep = {
      for (final tab in tabs.tabs)
        if (tab.cachePath != null) tab.cachePath!,
      for (final entry in recents.items)
        if (entry.cachePath != null) entry.cachePath!,
    };
    if (snapshots is PlatformPdfSnapshots && !snapshots.available) {
      // Native desktop windows own separate Recent lists. Keep the backing
      // files named in the persisted multi-window session and current global
      // Recent list too, not just the entries visible from this window.
      final persistedRecents = RecentsStore();
      try {
        await persistedRecents.load();
        keep.addAll(persistedRecents.items.map((e) => e.cachePath).nonNulls);
        final documents = await SessionStore().load();
        keep.addAll(documents.map((doc) => doc.cachePath).nonNulls);
      } finally {
        persistedRecents.dispose();
      }
    }
    final available = await snapshots.prune(keep);
    if (_disposed) return;
    if (available != null) {
      await recents.updateCachedAvailability(keep, available);
    }
    onPruned?.call();
  }

  void dispose() {
    _disposed = true;
    tabs.removeListener(_onTabsChanged);
  }
}
