import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'devtools.dart';
import 'pdf_cache.dart';

/// One entry in the "recent documents" list shown on the welcome screen.
@immutable
class RecentFile {
  const RecentFile({
    required this.title,
    this.path,
    this.cachePath,
    this.cacheAvailable = true,
    this.bookmark,
    this.uri,
    required this.openedAt,
  });

  final String title;

  /// The on-disk path, when the document was opened from a real file (desktop).
  /// Null on web/mobile, where the picker hands back a sandboxed copy with no
  /// durable path. This is also the writable origin for an in-place save, so
  /// only a genuine picked path belongs here - never a [cachePath].
  final String? path;

  /// The app-private snapshot of a pick's bytes (a private file on mobile, an
  /// IndexedDB blob on web - see pdf_cache.dart). Lets the entry reopen without
  /// a fresh pick when there is no reusable [path]; not a writable origin, so
  /// saves still go through save-as.
  final String? cachePath;

  /// Evicted snapshots retain their identity/title in Recents, but need a pick.
  final bool cacheAvailable;

  /// macOS security-scoped bookmark for [path], when available.
  final String? bookmark;

  /// The picked mobile file Save writes back into (#1304) - an Android
  /// `content://` Uri with a persisted write grant or an iOS security-scoped
  /// bookmark (`DocumentTab.originUri`). The entry still reads back
  /// from [cachePath] when the Uri can't be read; this is what makes a
  /// reopened document save in place again.
  final String? uri;

  /// Epoch milliseconds of the most recent open - drives ordering.
  final int openedAt;

  /// Stable identity: the path when present (so the same file dedupes across
  /// renames of the tab title), else the writable mobile [uri] (which outlives
  /// the snapshot each in-place save re-takes), else the content-addressed
  /// cache path, else the title.
  String get id => path ?? uri ?? cachePath ?? title;

  /// The path to read the document back from - the real origin when present,
  /// otherwise the private snapshot. Null when neither is available (web).
  String? get readPath {
    if (path != null && path!.isNotEmpty) return path;
    if (cacheAvailable && cachePath != null && cachePath!.isNotEmpty) {
      return cachePath;
    }
    return null;
  }

  /// True when this entry can be reopened directly (we hold a usable path).
  bool get isReopenable => readPath != null;

  Map<String, dynamic> toJson() => {
        't': title,
        if (path != null) 'p': path,
        if (cachePath != null) 'c': cachePath,
        if (!cacheAvailable) 'a': false,
        if (bookmark != null) 'b': bookmark,
        if (uri != null) 'w': uri,
        'o': openedAt,
      };

  factory RecentFile.fromJson(Map<String, dynamic> j) => RecentFile(
        title: (j['t'] as String?) ?? 'Untitled',
        path: j['p'] as String?,
        cachePath: j['c'] as String?,
        cacheAvailable: j['a'] != false,
        bookmark: j['b'] as String?,
        uri: j['w'] as String?,
        openedAt: (j['o'] as num?)?.toInt() ?? 0,
      );
}

/// A persisted, most-recent-first list of opened documents, capped to a small
/// number. Backed by `shared_preferences`; when storage is unavailable (widget
/// tests) it degrades to an in-memory list so the UI stays deterministic with
/// no mocking, mirroring how [PdfEditingPreferences] handles the same case.
/// The Recent files list as the document library writes it (this is
/// [RecentsStore]; tests pass a fake).
abstract interface class RecentsLog {
  List<RecentFile> get items;

  /// Retires [replaces] in the same write when a snapshot changes identity.
  Future<bool> add(
      {required String title,
      String? replaces,
      String? path,
      String? cachePath,
      String? bookmark,
      String? uri});

  /// Marks which of the [checked] snapshot keys are still [available].
  Future<void> updateCachedAvailability(
      Set<String> checked, Set<String> available);
}

class RecentsStore extends ChangeNotifier implements RecentsLog {
  RecentsStore({CachedPdfKeyResolver? resolveCacheKey})
      : _resolveCacheKey = resolveCacheKey ?? resolveCachedPdfKey;

  static const _key = 'dart_pdf_editor_app.recents';
  static const _cap = 20;

  final CachedPdfKeyResolver _resolveCacheKey;
  final List<RecentFile> _items = [];
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  @override
  List<RecentFile> get items => List.unmodifiable(_items);
  bool get isEmpty => _items.isEmpty;

  /// Loads the persisted list. Safe to call more than once; a no-op after the
  /// first successful load.
  ///
  /// A document opened while the load is still reading (a cold launch
  /// straight into a file) is kept in front of the loaded entries, and no
  /// write lands until the load has merged: writing first used to replace
  /// the whole persisted list with that one document.
  Future<void> load() => _loading ??= _load();

  Future<void>? _loading;

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null) return;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      final loaded = [
        for (final m in decoded.whereType<Map>())
          RecentFile.fromJson(m.cast<String, dynamic>()),
      ];
      // An app update can move the private snapshot store (iOS changes the
      // data container path), so re-anchor each snapshot before trusting it.
      var rebased = false;
      for (var i = 0; i < loaded.length; i++) {
        final entry = loaded[i];
        final cachePath = entry.cachePath;
        if (cachePath == null) continue;
        final live = await _resolveCacheKey(cachePath);
        if (live == null || (live == cachePath && entry.cacheAvailable)) {
          continue;
        }
        loaded[i] = RecentFile(
          title: entry.title,
          path: entry.path,
          cachePath: live,
          bookmark: entry.bookmark,
          uri: entry.uri,
          openedAt: entry.openedAt,
        );
        rebased = true;
      }
      final early = {for (final entry in _items) entry.id};
      _items.addAll([
        for (final entry in loaded)
          if (!early.contains(entry.id)) entry,
      ]);
      _sort();
      if (_items.length > _cap) _items.removeRange(_cap, _items.length);
      notifyListeners();
      if (rebased) await _write();
    } catch (e) {
      // No storage (tests) - keep the in-memory list.
      AppDevTools.instance
          .addLog('recents load failed: $e', level: DevLogLevel.error);
    }
  }

  /// Records (or refreshes) a recently opened document at the front.
  @override
  Future<bool> add(
      {required String title,
      String? replaces,
      String? path,
      String? cachePath,
      String? bookmark,
      String? uri}) async {
    final entry = RecentFile(
      title: title,
      path: path,
      cachePath: cachePath,
      bookmark: bookmark,
      uri: uri,
      openedAt: DateTime.now().millisecondsSinceEpoch,
    );
    _items.removeWhere((e) => e.id == entry.id || e.id == replaces);
    _items.insert(0, entry);
    if (_items.length > _cap) _items.removeRange(_cap, _items.length);
    notifyListeners();
    return _persist();
  }

  Future<void> remove(String id) async {
    _items.removeWhere((e) => e.id == id);
    notifyListeners();
    await _persist();
  }

  /// Updates a document's display/share name, preserving its source and order.
  Future<void> rename(String id, String title) async {
    final index = _items.indexWhere((entry) => entry.id == id);
    if (index < 0 || _items[index].title == title) return;
    final entry = _items[index];
    _items[index] = RecentFile(
      title: title,
      path: entry.path,
      cachePath: entry.cachePath,
      cacheAvailable: entry.cacheAvailable,
      bookmark: entry.bookmark,
      uri: entry.uri,
      openedAt: entry.openedAt,
    );
    notifyListeners();
    await _persist();
  }

  Future<void> clear() async {
    _items.clear();
    notifyListeners();
    await _persist();
  }

  /// Reconciles only the keys inspected by the caller, so a concurrent add
  /// isn't marked missing using an older inventory. Keeps ordering/identity.
  @override
  Future<void> updateCachedAvailability(
      Set<String> checked, Set<String> available) async {
    if (_disposed) return;
    var changed = false;
    for (var i = 0; i < _items.length; i++) {
      final entry = _items[i];
      if (!checked.contains(entry.cachePath)) continue;
      final exists = available.contains(entry.cachePath);
      if (entry.cacheAvailable == exists) continue;
      _items[i] = RecentFile(
          title: entry.title,
          path: entry.path,
          cachePath: entry.cachePath,
          cacheAvailable: exists,
          bookmark: entry.bookmark,
          uri: entry.uri,
          openedAt: entry.openedAt);
      changed = true;
    }
    if (!changed) return;
    notifyListeners();
    await _persist();
  }

  void _sort() => _items.sort((a, b) => b.openedAt.compareTo(a.openedAt));

  Future<bool> _persist() async {
    // Never write over entries the load has not read yet.
    await _loading;
    return _write();
  }

  Future<bool> _write() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return await prefs.setString(
          _key, jsonEncode(_items.map((e) => e.toJson()).toList()));
    } catch (e) {
      // No storage - nothing to persist.
      AppDevTools.instance
          .addLog('recents persist failed: $e', level: DevLogLevel.error);
      return false;
    }
  }
}
