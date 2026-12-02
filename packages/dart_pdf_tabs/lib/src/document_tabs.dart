import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

/// What [DocumentTabs] needs from one open tab.
///
/// Usable as an interface, a superclass or a mixin; the defaults suit a tab
/// that holds nothing to release and is never a restore placeholder.
abstract mixin class DocumentTabEntry {
  /// The tab's label, or empty for an untitled document. [DocumentTabs]
  /// sorts by it.
  String get title;

  /// Whether this tab is a placeholder put in the strip on the user's behalf
  /// (startup restore) that has not been opened yet: a document still
  /// loading, or one deferred until first shown. [DocumentTabs.focusOpened]
  /// moves such a tab to the end when the user then opens it.
  bool get isPlaceholder => false;

  /// Releases what the tab holds. [DocumentTabs] calls it once the tab has
  /// left the set, after the frame that unmounts its widgets.
  void dispose() {}
}

/// Schedules work after the next frame: how [DocumentTabs] disposes a tab it
/// dropped only once the frame that unmounts its widgets has been drawn.
typedef AfterFrame = void Function(VoidCallback callback);

void _postFrame(VoidCallback callback) =>
    SchedulerBinding.instance.addPostFrameCallback((_) => callback());

/// The open document tabs in strip order, which one is active, and how many
/// at the head of the strip startup restore put there.
///
/// Every tab-set change is one operation here, and every one notifies: a host
/// listens once to rebuild and persist its session, so no mutation can forget
/// to. A tab that leaves the set is disposed after the frame that unmounts it.
///
/// Hosts without a startup restore simply never pass `restored: true` to
/// [add]; [restoredCount] then stays zero and [focusOpened] is [activate] by
/// identity.
class DocumentTabs<T extends DocumentTabEntry> extends ChangeNotifier {
  DocumentTabs({AfterFrame? afterFrame})
      : _afterFrame = afterFrame ?? _postFrame;

  final AfterFrame _afterFrame;
  final List<T> _tabs = [];
  int _activeIndex = 0;
  int _restoredCount = 0;

  /// The tabs in strip order.
  List<T> get tabs => List.unmodifiable(_tabs);

  int get length => _tabs.length;
  bool get isEmpty => _tabs.isEmpty;
  bool get isNotEmpty => _tabs.isNotEmpty;
  T operator [](int index) => _tabs[index];
  int indexOf(T tab) => _tabs.indexOf(tab);
  bool contains(T tab) => _tabs.contains(tab);

  /// Index of the tab on screen; meaningless while [isEmpty].
  int get activeIndex => _activeIndex;

  /// The tab on screen, or null when none is open.
  T? get active =>
      _tabs.isEmpty ? null : _tabs[_activeIndex.clamp(0, _tabs.length - 1)];

  /// How many tabs at the head of the strip were put there by startup
  /// restore (for instance recovered unsaved work, then the last session's
  /// documents).
  ///
  /// Restore can race a document the user asked for at the same time (in the
  /// DartPDF app, the file the OS launched it with, which may arrive before,
  /// during or after the session read). Restored tabs therefore slot in at
  /// this index rather than at the end, so the document the user actually
  /// opened stays last in the strip - and keeps focus.
  int get restoredCount => _restoredCount;

  /// Adds [tab] to the strip and makes it active.
  ///
  /// A tab added by startup restore ([restored]) is the exception on both
  /// counts: it joins the restored block at the head of the strip instead of
  /// the end, and it takes focus only while nothing else is open. A document
  /// the user asked for keeps its place
  /// at the end and stays the one on screen, whichever order the two
  /// asynchronous sources happen to resolve in.
  ///
  /// A [background] tab - one that finished on its own, such as a job resumed
  /// from the last run - also joins at the end but leaves the tab on screen
  /// where it is, taking focus only while nothing else is open.
  void add(T tab, {bool restored = false, bool background = false}) {
    if (background && !restored) {
      _tabs.add(tab);
      if (_tabs.length == 1) _activeIndex = 0;
    } else if (!restored) {
      _tabs.add(tab);
      _activeIndex = _tabs.length - 1;
    } else {
      final at = _restoredCount.clamp(0, _tabs.length);
      // Anything at or past the restored block was opened explicitly this
      // launch; if one of those is active it stays active, just shifted along.
      final userTabActive = _tabs.isNotEmpty && _activeIndex >= at;
      _tabs.insert(at, tab);
      _restoredCount = at + 1;
      _activeIndex = userTabActive ? _activeIndex + 1 : at;
    }
    notifyListeners();
  }

  /// Inserts [tab] at [index] (clamped) and makes it active - a tab handed
  /// over from another window, dropped where the pointer let go.
  void insert(int index, T tab) {
    final at = index.clamp(0, _tabs.length);
    _tabs.insert(at, tab);
    if (at < _restoredCount) _restoredCount++;
    _activeIndex = at;
    notifyListeners();
  }

  /// Swaps [current] for [replacement] in place - a lifecycle step such as
  /// placeholder -> document, preview -> document | error, or deferred ->
  /// document - leaving the selection alone, and disposes [current] after
  /// the frame that unmounts it. False, disposing [replacement] instead, when
  /// [current] was closed meanwhile.
  bool replace(T current, T replacement) {
    final index = _tabs.indexOf(current);
    if (index == -1) {
      replacement.dispose();
      return false;
    }
    _tabs[index] = replacement;
    notifyListeners();
    _afterFrame(current.dispose);
    return true;
  }

  /// Puts the tab at [index] on screen.
  void activate(int index) {
    if (index < 0 || index >= _tabs.length || index == _activeIndex) return;
    _activeIndex = index;
    notifyListeners();
  }

  /// Puts [tab] on screen; when it is a restored placeholder the user never
  /// opened, it first moves to the end, where it would have landed had the
  /// user's open beaten restore to it. Re-slotting a placeholder is
  /// invisible; a document already on its feet keeps the place the user put
  /// it in.
  void focusOpened(T tab) {
    final index = _tabs.indexOf(tab);
    if (index == -1) return;
    final move = index < _restoredCount && tab.isPlaceholder;
    if (move) {
      _restoredCount--;
      _tabs.add(_tabs.removeAt(index));
    }
    _activeIndex = move ? _tabs.length - 1 : index;
    notifyListeners();
  }

  /// Moves the tab at [oldIndex] to [newIndex] (already adjusted for the
  /// removed item, the `onReorderItem` convention), keeping the active
  /// document active wherever it lands.
  void reorder(int oldIndex, int newIndex) {
    final active = this.active;
    final moved = _tabs.removeAt(oldIndex);
    _tabs.insert(newIndex, moved);
    if (active != null) _activeIndex = _tabs.indexOf(active);
    notifyListeners();
  }

  /// Sorts the strip by file name (case-insensitive, with digit runs compared
  /// by value so `sheet 2` precedes `sheet 10`), keeping the active document
  /// active wherever it lands. Untitled tabs go last; equal names keep their
  /// relative order.
  void sortByName() {
    if (_tabs.length < 2) return;
    final active = this.active;
    final order = {for (var i = 0; i < _tabs.length; i++) _tabs[i]: i};
    _tabs.sort((a, b) {
      final byName = compareTabTitles(a.title, b.title);
      return byName != 0 ? byName : order[a]!.compareTo(order[b]!);
    });
    if (active != null) _activeIndex = _tabs.indexOf(active);
    notifyListeners();
  }

  /// Removes [targets] and disposes them after the frame that unmounts them.
  /// The previously active document stays active wherever it lands; if it
  /// was removed, the selection falls to a surviving neighbour.
  void remove(Iterable<T> targets) {
    final active = this.active;
    final removed = <T>[];
    for (final tab in targets) {
      final index = _tabs.indexOf(tab);
      if (index == -1) continue;
      // Keep the restored-block count honest: a session document whose file
      // has vanished drops its placeholder mid-restore.
      if (index < _restoredCount) _restoredCount--;
      _tabs.removeAt(index);
      removed.add(tab);
    }
    if (removed.isEmpty) return;
    final keep = active == null ? -1 : _tabs.indexOf(active);
    if (keep >= 0) {
      _activeIndex = keep;
    } else {
      if (_activeIndex >= _tabs.length) _activeIndex = _tabs.length - 1;
      if (_activeIndex < 0) _activeIndex = 0;
    }
    notifyListeners();
    _afterFrame(() {
      for (final tab in removed) {
        tab.dispose();
      }
    });
  }

  /// Disposes every tab now (the screen is going away).
  @override
  void dispose() {
    for (final tab in _tabs) {
      tab.dispose();
    }
    _tabs.clear();
    super.dispose();
  }
}

/// Orders two tab titles the way a file browser does: case-insensitive, digit
/// runs by numeric value, and an empty (untitled) title after any name.
int compareTabTitles(String a, String b) {
  if (a.isEmpty || b.isEmpty) {
    return a.isEmpty == b.isEmpty ? 0 : (a.isEmpty ? 1 : -1);
  }
  final x = a.toLowerCase();
  final y = b.toLowerCase();
  var i = 0;
  var j = 0;
  while (i < x.length && j < y.length) {
    final cx = x.codeUnitAt(i);
    final cy = y.codeUnitAt(j);
    if (_isDigit(cx) && _isDigit(cy)) {
      final si = i;
      final sj = j;
      while (i < x.length && _isDigit(x.codeUnitAt(i))) {
        i++;
      }
      while (j < y.length && _isDigit(y.codeUnitAt(j))) {
        j++;
      }
      // Compare by value without parsing (runs can exceed int range): strip
      // leading zeros, then the longer run is larger, then lexically.
      final nx = x.substring(si, i).replaceFirst(RegExp('^0+'), '');
      final ny = y.substring(sj, j).replaceFirst(RegExp('^0+'), '');
      if (nx.length != ny.length) return nx.length.compareTo(ny.length);
      final byDigits = nx.compareTo(ny);
      if (byDigits != 0) return byDigits;
      continue;
    }
    if (cx != cy) return cx.compareTo(cy);
    i++;
    j++;
  }
  final byRest = (x.length - i).compareTo(y.length - j);
  return byRest != 0 ? byRest : a.compareTo(b);
}

bool _isDigit(int c) => c >= 0x30 && c <= 0x39;
