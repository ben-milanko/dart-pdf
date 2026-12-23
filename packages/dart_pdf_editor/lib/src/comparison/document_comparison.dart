import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

import 'package:flutter/foundation.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:pdf_graphics/pdf_graphics.dart';

import '../page_geometry.dart';
import '../renderer.dart';
import '../ui_pause.dart';
import 'change_clusters.dart';
import 'page_alignment.dart';
import 'page_comparison.dart';
import 'page_identity.dart';

/// How two documents' pages line up.
enum PdfPagePairKind {
  /// Both documents have the page (compared in place).
  matched,

  /// Only the after document has it (added).
  inserted,

  /// Only the before document had it (removed).
  removed,
}

/// One aligned page pair.
class PdfPagePair {
  const PdfPagePair({this.beforeIndex, this.afterIndex});

  /// Page index in the before document, or null when inserted.
  final int? beforeIndex;

  /// Page index in the after document, or null when removed.
  final int? afterIndex;

  PdfPagePairKind get kind => beforeIndex == null
      ? PdfPagePairKind.inserted
      : afterIndex == null
          ? PdfPagePairKind.removed
          : PdfPagePairKind.matched;
}

/// What a [PdfDiffChange] is.
enum PdfDiffChangeKind {
  inserted,
  deleted,
  replaced,
  pageInserted,
  pageRemoved
}

/// A single navigation stop in the diff - a place on a page where the drawing
/// or its text changed, or a whole inserted/removed page. Carries the
/// page-space bounds on each side so a side-by-side view can frame both panes
/// and an overlay can frame one.
class PdfDiffChange {
  const PdfDiffChange({
    required this.kind,
    required this.label,
    this.beforePage,
    this.afterPage,
    this.beforeBounds,
    this.afterBounds,
  });

  final PdfDiffChangeKind kind;

  /// The text that changed, for the navigator list. Empty for a change to the
  /// drawing alone.
  final String label;

  final int? beforePage;
  final int? afterPage;

  /// Where the change is on each page. A place where only one page draws
  /// something still has bounds on the other: the same spot on the sheet.
  final PdfRect? beforeBounds;
  final PdfRect? afterBounds;

  /// The page index to surface this change on in the after document (or the
  /// before document for a pure removal).
  int get displayPage => afterPage ?? beforePage ?? 0;
}

/// Drives a document comparison view: it pairs the two documents' pages, lines
/// each pair up, finds what changed in the drawing and in the text, and
/// exposes the result as an ordered, navigable list - the model behind the
/// diff navigator panel.
///
/// Pages pair by their text, so a sheet put into or taken out of the middle of
/// a set does not shift every sheet after it. Documents with the same number
/// of pages pair by position unless the text clearly says otherwise.
///
/// [build] compares structure and text alone. [buildPaced] goes on to compare
/// the drawings: each pair is rendered, the before page is laid over the after
/// page (see [PdfAlignmentEstimator]), and nearby changes become one stop.
/// Only the stops are kept; [pixelDiff] makes a page's picture again.
class PdfComparisonController extends ChangeNotifier {
  PdfComparisonController({
    required this.before,
    required this.after,
    this.pixelRatio = 1.5,
    this.compareDrawings = true,
  });

  final PdfDocument before;
  final PdfDocument after;

  /// Resolution the pages are compared at, in pixels per point.
  final double pixelRatio;

  /// Whether [buildPaced] compares the drawings as well as the text.
  final bool compareDrawings;

  /// The after page being read, which is compared first.
  int Function()? readingPage;

  List<PdfPagePair>? _pairs;
  List<PdfPagePair> get pairs => _pairs ??= _pairByPosition();
  bool _pairingSettled = false;

  /// Whether [pairs] is final. Until then an index into it may come to mean
  /// other pages, and a page's alignment may be against the wrong sheet.
  bool get isPairingSettled => _pairingSettled;

  /// Starts from the pairs of [other], which compares the same two documents
  /// the other way round, if it has them.
  @internal
  void startFromReverse(PdfComparisonController other) {
    if (!other._pairingSettled) return;
    _pairs = [
      for (final p in other.pairs)
        PdfPagePair(beforeIndex: p.afterIndex, afterIndex: p.beforeIndex)
    ];
    _pairingSettled = true;
  }

  late List<_PairWork> _work = [for (final _ in pairs) _PairWork()];

  List<PdfDiffChange> _changes = const [];
  bool _building = false;
  bool _wantsDrawings = false;
  bool _disposed = false;
  int _current = -1;

  /// The ordered change list. Empty until [build] runs; grows page by page
  /// during [buildPaced].
  List<PdfDiffChange> get changes => _changes;

  /// Index into [changes] of the active stop, or -1 before the first step.
  int get currentChange => _current;

  bool get hasChanges => _changes.isNotEmpty;

  bool _isDone(_PairWork work) =>
      work.textDone && (work.drawingDone || !_wantsDrawings);

  /// Whether every page pair has been compared, so an empty [changes] means
  /// the documents do not differ - in their text alone, if only [build] ran.
  bool get isComplete => _pairingSettled && _work.every(_isDone);

  /// The share of the comparison done so far, 0 to 1.
  double get progress {
    if (_work.isEmpty) return 1;
    final each = _wantsDrawings ? 2 : 1;
    var done = 0;
    for (final work in _work) {
      if (work.textDone) done++;
      if (_wantsDrawings && work.drawingDone) done++;
    }
    return done / (each * _work.length);
  }

  /// Pairs that could not be compared, so that no changes there is not read
  /// as no difference.
  List<PdfPagePair> get failedPairs => [
        for (var i = 0; i < _work.length; i++)
          if (_work[i].failed) pairs[i]
      ];

  /// Computes the text- and structure-level change list. Synchronous (no
  /// rasterization); interprets each matched page once per side. Idempotent.
  void build() {
    if (_work.every((w) => w.textDone) && _pairingSettled) return;
    if (!_pairingSettled) {
      for (final _ in _matchEnds()) {}
      final ends = _unmatched;
      if (_needsPairing(ends)) {
        _usePairs(_pairByText(
          ends.head,
          [for (final i in ends.before) _words(before, i, _beforeText)],
          [for (final i in ends.after) _words(after, i, _afterText)],
        ));
      }
      _pairingSettled = true;
    }
    for (var i = 0; i < _work.length; i++) {
      if (!_work[i].textDone) _buildText(i);
    }
    _listChanges();
  }

  /// [build] and then the drawings, pausing so frames and input run.
  /// Listeners hear about changes as they are found.
  Future<void> buildPaced() async {
    if (_building || _disposed) return;
    _wantsDrawings = compareDrawings;
    if (isComplete) return;
    _building = true;
    final pause = PdfUiPause();
    final started = Stopwatch()..start();
    var settled = false;
    try {
      if (!_pairingSettled) {
        for (final _ in _matchEnds()) {
          await pause();
          if (_disposed || _pairingSettled) break;
        }
        final ends = _unmatched;
        if (!_disposed && !_pairingSettled && _needsPairing(ends)) {
          final mine = <Set<String>>[], theirs = <Set<String>>[];
          final n = ends.before.length, m = ends.after.length;
          for (var i = 0; i < math.max(n, m); i++) {
            if (i < n) mine.add(_words(before, ends.before[i], _beforeText));
            await pause();
            if (i < m) theirs.add(_words(after, ends.after[i], _afterText));
            await pause();
            if (_disposed || _pairingSettled) break;
            // A sheet that is plainly still in its place - next to no words
            // changed, or it is less like the ones beside it - need not wait
            // for the rest of a long set to be read.
            bool stays(int i) {
              final inPlace = _shared(mine[i], theirs[i]);
              if (inPlace > 0.97) return true;
              if (inPlace < 0.5 || i + 1 >= mine.length) return false;
              return i + 1 < theirs.length &&
                  inPlace > _shared(mine[i + 1], theirs[i]) + 0.02 &&
                  inPlace > _shared(mine[i], theirs[i + 1]) + 0.02;
            }

            for (final at in [i - 1, i]) {
              if (at < 0 || at >= math.min(n, m)) continue;
              if (_work[ends.head + at].textDone || !stays(at)) continue;
              _buildText(ends.head + at);
              _listChanges();
              await pause();
            }
          }
          // [build] may have run in the meantime
          if (!_disposed && !_pairingSettled) {
            _usePairs(_pairByText(ends.head, mine, theirs));
          }
        }
        _pairingSettled = true;
        // with text still to compare, the list coming next says so
        if (!_disposed && _work.every((w) => w.textDone)) notifyListeners();
      }
      while (!_disposed && !isComplete) {
        // The text list comes first: it is quick, and the reader can start on
        // it. In a long set the page being read does not wait for all of it.
        final text = _work.indexWhere((w) => !w.textDone);
        final drawing = _nextDrawing();
        final reading = drawing >= 0 && _work[drawing].textDone;
        if (text >= 0 &&
            !(reading &&
                started.elapsedMilliseconds > 1500 &&
                _isReading(drawing))) {
          Future<void>? wait;
          var at = text;
          while (wait == null && at >= 0) {
            _buildText(at);
            wait = pause();
            at = _work.indexWhere((w) => !w.textDone, at);
          }
          _listChanges();
          await wait;
        } else if (_foreground != null) {
          // a page the reader is waiting for goes first
          await _foreground;
        } else {
          if (!settled) {
            // lets the list, and the pages themselves, reach the screen
            // before the heavier work begins
            settled = true;
            await Zone.root.run(
                () => Future<void>.delayed(const Duration(milliseconds: 100)));
            continue;
          }
          await _compareInBackground(drawing);
          await pause();
        }
      }
    } finally {
      _building = false;
    }
  }

  bool _isReading(int pair) {
    final page = readingPage?.call() ?? 0;
    return pairs[pair].afterIndex == page;
  }

  /// The undone pair nearest the page being read, or -1.
  int _nextDrawing() {
    if (!_wantsDrawings) return -1;
    final page = readingPage?.call() ?? 0;
    final at = math.max(0, pairForAfterPage(page));
    var best = -1;
    for (var i = 0; i < _work.length; i++) {
      if (_work[i].drawingDone) continue;
      if (best < 0 || (i - at).abs() < (best - at).abs()) best = i;
    }
    return best;
  }

  void _listChanges() {
    if (_disposed) return;
    final at = _current < 0 ? null : _changes[_current];
    _changes = [for (final work in _work) ...work.changes];
    if (at != null) _current = _indexLike(at);
    notifyListeners();
  }

  /// Where [change] went once its page was looked at more closely: a change to
  /// a word becomes part of the change around it.
  int _indexLike(PdfDiffChange change) {
    final same = _changes.indexWhere((c) => identical(c, change));
    if (same >= 0) return same;
    var best = -1;
    var nearest = double.infinity;
    for (var i = 0; i < _changes.length; i++) {
      final c = _changes[i];
      if (c.beforePage != change.beforePage ||
          c.afterPage != change.afterPage) {
        continue;
      }
      final p = c.afterBounds ?? c.beforeBounds;
      final q = change.afterBounds ?? change.beforeBounds;
      if (p == null || q == null) continue;
      final gap = math.max(0.0, math.max(p.left - q.right, q.left - p.right)) +
          math.max(0.0, math.max(p.bottom - q.top, q.bottom - p.top));
      final off = ((p.left + p.right) - (q.left + q.right)).abs() +
          ((p.bottom + p.top) - (q.bottom + q.top)).abs();
      if (gap * 1e6 + off < nearest) {
        nearest = gap * 1e6 + off;
        best = i;
      }
    }
    return best;
  }

  @override
  void dispose() {
    _disposed = true;
    _running?.token.cancelled = true;
    _pixelCache.clear();
    _beforeText.clear();
    _afterText.clear();
    super.dispose();
  }

  // ----- stepping -----

  /// Kinds of change left out of the list and of stepping.
  final Set<PdfDiffChangeKind> _hidden = {};

  bool isKindShown(PdfDiffChangeKind kind) => !_hidden.contains(kind);

  /// Shows or hides changes of [kind]; an added page goes with added work and
  /// a removed page with removed work.
  void setKindShown(PdfDiffChangeKind kind, bool shown) {
    final kinds = switch (kind) {
      PdfDiffChangeKind.inserted || PdfDiffChangeKind.pageInserted => const [
          PdfDiffChangeKind.inserted,
          PdfDiffChangeKind.pageInserted
        ],
      PdfDiffChangeKind.deleted || PdfDiffChangeKind.pageRemoved => const [
          PdfDiffChangeKind.deleted,
          PdfDiffChangeKind.pageRemoved
        ],
      PdfDiffChangeKind.replaced => const [PdfDiffChangeKind.replaced],
    };
    if (shown) {
      _hidden.removeAll(kinds);
    } else {
      _hidden.addAll(kinds);
      if (_current >= 0 && _hidden.contains(_changes[_current].kind)) {
        _current = -1;
      }
    }
    notifyListeners();
  }

  /// Indexes into [changes] of the ones that show.
  List<int> get shownChanges => [
        for (var i = 0; i < _changes.length; i++)
          if (!_hidden.contains(_changes[i].kind)) i
      ];

  /// Whether there are changes, but none of a kind that shows.
  bool get isEverythingHidden =>
      _changes.isNotEmpty && _changes.every((c) => _hidden.contains(c.kind));

  /// Counts the times a reader went to a change, so that a view can tell a
  /// step from the list changing around the current one.
  int get visits => _visits;
  int _visits = 0;

  void goToChange(int index) {
    if (index < 0 || index >= _changes.length) return;
    _current = index;
    _visits++;
    notifyListeners();
  }

  void nextChange() {
    final shown = shownChanges;
    if (shown.isEmpty) return;
    goToChange(
        shown.firstWhere((i) => i > _current, orElse: () => shown.first));
  }

  void previousChange() {
    final shown = shownChanges;
    if (shown.isEmpty) return;
    goToChange(shown.lastWhere((i) => i < _current, orElse: () => shown.last));
  }

  // ----- lining up -----

  /// How the before page of pair [pairIndex] lies on its after page.
  PdfPageAlignment alignmentOf(int pairIndex) =>
      _work[pairIndex].alignment ?? PdfPageAlignment.identity;

  /// Whether [alignmentOf] was set with [setAlignment] rather than worked out.
  bool isAlignedByHand(int pairIndex) => _work[pairIndex].byHand;

  /// Whether the drawings of pair [pairIndex] have been compared with the
  /// alignment they have now.
  bool isCompared(int pairIndex) => _work[pairIndex].drawingDone;

  /// Counts the times pair [pairIndex] was realigned, for telling an old
  /// picture of it from a current one.
  int alignmentRevision(int pairIndex) => _work[pairIndex].revision;

  /// Lays the before page of pair [pairIndex] - or, with [allPages], of every
  /// pair - on its after page by [alignment], and compares them again.
  void setAlignment(int pairIndex, PdfPageAlignment alignment,
          {bool allPages = false}) =>
      _realign(pairIndex, alignment, true, allPages);

  /// Goes back to working the alignment out from the drawings.
  void autoAlign(int pairIndex, {bool allPages = false}) =>
      _realign(pairIndex, null, false, allPages);

  void _realign(
      int pairIndex, PdfPageAlignment? alignment, bool byHand, bool allPages) {
    for (var i = 0; i < _work.length; i++) {
      if (i != pairIndex && !allPages) continue;
      if (pairs[i].kind != PdfPagePairKind.matched) continue;
      final work = _work[i];
      if (i != pairIndex &&
          byHand &&
          work.byHand &&
          work.alignment == alignment) {
        continue;
      }
      work
        ..alignment = alignment
        ..byHand = byHand
        ..drawingDone = false
        ..failed = false
        ..revision += 1;
      _pixelCache.remove(i);
      if (_running?.pair == i) _running!.token.cancelled = true;
    }
    notifyListeners();
    if (_wantsDrawings) unawaited(buildPaced());
  }

  /// What the two drawings of pair [pairIndex] say about how they line up;
  /// changes nothing.
  Future<PdfPageAlignment> estimateAlignment(int pairIndex) {
    final pair = pairs[pairIndex];
    return estimatePageAlignment(
        before.page(pair.beforeIndex!), after.page(pair.afterIndex!));
  }

  /// The alignment that puts two points of the before page on two points of
  /// the after page (page space), or null when they are too close together or
  /// would put the sheet somewhere, or at a size, that cannot be meant.
  /// The drawings settle the last fraction of a point.
  Future<PdfPageAlignment?> alignmentFromPoints(
    int pairIndex, {
    required (double, double) before1,
    required (double, double) after1,
    required (double, double) before2,
    required (double, double) after2,
  }) async {
    final pair = pairs[pairIndex];
    final a = before.page(pair.beforeIndex!), b = after.page(pair.afterIndex!);
    Offset at(PdfPage page, (double, double) p) =>
        _geometry(page).toViewOffset(p.$1, p.$2);
    final picked = PdfPageAlignment.fromPoints(
      before1: at(a, before1),
      after1: at(b, after1),
      before2: at(a, before2),
      after2: at(b, after2),
    );
    if (picked == null ||
        !picked.isPlausible(
            PdfPageRenderer.pageSize(a), PdfPageRenderer.pageSize(b))) {
      return null;
    }
    try {
      return await estimatePageAlignment(a, b, from: picked);
    } catch (_) {
      return picked;
    }
  }

  // ----- comparing the drawings -----

  /// Pixel diffs by pair, least recently used first. An entry holds five
  /// bytes per pixel - 45 MB for a drawing sheet at the default ratio - so
  /// only the last few are kept.
  final Map<int, Future<PdfPageDiff>> _pixelCache = {};
  static const int _maxPixelDiffs = 2;

  /// Whether anyone has asked for a picture, so that the ones made on the way
  /// to the list are worth keeping.
  bool _picturesWanted = false;

  ({int pair, PdfCancellationToken token})? _running;
  Future<void>? _foreground;

  /// The pixel diff for pair [pairIndex]. The last few are cached.
  ///
  /// One pair is compared at a time. A call for a page the background has not
  /// reached stops what it is doing, so the reader does not wait for a page
  /// they are not looking at.
  ///
  /// Throws [PdfCancelledException] when the pages were paired differently
  /// while it waited.
  Future<PdfPageDiff> pixelDiff(int pairIndex) async {
    _picturesWanted = true;
    final asked = pairs[pairIndex];
    final cached = _pixelCache.remove(pairIndex);
    if (cached != null) {
      _pixelCache[pairIndex] = cached;
      return cached;
    }
    final done = Completer<void>();
    final earlier = _foreground;
    _foreground = done.future;
    try {
      _running?.token.cancelled = true;
      await earlier;
      final now = pairs.indexWhere((p) =>
          p.beforeIndex == asked.beforeIndex &&
          p.afterIndex == asked.afterIndex);
      if (now < 0) throw const PdfCancelledException();
      return await (_pixelCache[now] ?? _compare(now));
    } finally {
      if (identical(_foreground, done.future)) _foreground = null;
      done.complete();
    }
  }

  Future<void> _compareInBackground(int pairIndex) async {
    try {
      _takeDrawing(
          pairIndex, await (_pixelCache[pairIndex] ?? _compare(pairIndex)));
      // a diff is large; with no picture on show nobody will ask for it
      if (!_picturesWanted) _pixelCache.remove(pairIndex);
    } on PdfCancelledException {
      // its turn comes again
    } catch (error, stack) {
      _pageFailed(pairIndex, error, stack, 'while comparing page drawings');
      _listChanges();
    }
  }

  void _pageFailed(
      int pairIndex, Object error, StackTrace stack, String doing) {
    // one unreadable page does not cost the rest of the list
    final work = _work[pairIndex];
    work
      ..textDone = true
      ..drawingDone = true
      ..failed = true
      // places found with another alignment are not where anything is now
      ..changes = work.textChanges;
    FlutterError.reportError(FlutterErrorDetails(
      exception: error,
      stack: stack,
      library: 'dart_pdf_editor',
      context: ErrorDescription(doing),
    ));
  }

  /// Makes pair [pairIndex] one that could not be compared.
  @visibleForTesting
  void debugFailPair(int pairIndex) {
    _work[pairIndex]
      ..changes = const []
      ..failed = true;
    _listChanges();
  }

  Future<PdfPageDiff> _compare(int pairIndex) {
    final token = PdfCancellationToken();
    final running = (pair: pairIndex, token: token);
    _running = running;
    late final Future<PdfPageDiff> diff;
    Future<PdfPageDiff> run() async {
      try {
        final pair = pairs[pairIndex];
        final work = _work[pairIndex];
        final result = await PdfPageComparison.comparePages(
          pair.beforeIndex == null ? null : before.page(pair.beforeIndex!),
          pair.afterIndex == null ? null : after.page(pair.afterIndex!),
          pixelRatio: pixelRatio,
          style: PdfDiffStyle.layers,
          edgeTolerance: 1,
          autoAlign: !work.byHand,
          alignment: work.alignment ?? PdfPageAlignment.identity,
          cancellation: token,
        );
        if (token.cancelled) throw const PdfCancelledException();
        _takeDrawing(pairIndex, result);
        return result;
      } catch (_) {
        // a failure is not worth remembering
        if (identical(_pixelCache[pairIndex], diff)) {
          _pixelCache.remove(pairIndex);
        }
        rethrow;
      } finally {
        if (identical(_running, running)) _running = null;
      }
    }

    diff = Future.microtask(run);
    _pixelCache[pairIndex] = diff;
    while (_pixelCache.length > _maxPixelDiffs) {
      _pixelCache.remove(_pixelCache.keys.first);
    }
    return diff;
  }

  /// Turns the pixels of [diff] into the stops of pair [pairIndex], unless
  /// it has them. A picture made ahead of the page's text waits for it.
  void _takeDrawing(int pairIndex, PdfPageDiff diff) {
    final work = _work[pairIndex];
    if (_disposed || work.drawingDone || !work.textDone) return;
    final pair = pairs[pairIndex];
    work.drawingDone = true;
    if (!work.byHand) work.alignment = diff.alignment;
    if (pair.kind == PdfPagePairKind.matched) {
      work.changes = _drawingChanges(
        diff,
        work.hunks,
        pair: pair,
        before: before.page(pair.beforeIndex!),
        after: after.page(pair.afterIndex!),
      );
    }
    _listChanges();
  }

  /// The pair index that displays after-document page [afterIndex], or -1.
  int pairForAfterPage(int afterIndex) =>
      pairs.indexWhere((p) => p.afterIndex == afterIndex);

  /// The pair index that displays before-document page [beforeIndex], or -1.
  int pairForBeforePage(int beforeIndex) =>
      pairs.indexWhere((p) => p.beforeIndex == beforeIndex);

  // ----- pairing -----

  List<PdfPagePair> _pairByPosition() {
    final n = before.pageCount;
    final m = after.pageCount;
    return [
      for (var i = 0; i < math.max(n, m); i++)
        PdfPagePair(
          beforeIndex: i < n ? i : null,
          afterIndex: i < m ? i : null,
        ),
    ];
  }

  void _usePairs(List<PdfPagePair> pairs) {
    final was = this.pairs;
    final work = _work;
    if (was.length == pairs.length &&
        was.indexed.every((e) =>
            e.$2.beforeIndex == pairs[e.$1].beforeIndex &&
            e.$2.afterIndex == pairs[e.$1].afterIndex)) {
      return;
    }
    _PairWork carry(PdfPagePair pair) {
      for (var i = 0; i < was.length; i++) {
        if (pair.afterIndex == null || was[i].afterIndex != pair.afterIndex) {
          continue;
        }
        if (was[i].beforeIndex == pair.beforeIndex) return work[i];
        // a picture already made of this page is against the wrong one
        return _PairWork()..revision = work[i].revision + 1;
      }
      return _PairWork();
    }

    _work = [for (final pair in pairs) carry(pair)];
    _pairs = pairs;
    // what is under way or finished for a pair that stays put still holds
    bool holds(int i) =>
        i < was.length &&
        i < pairs.length &&
        was[i].beforeIndex == pairs[i].beforeIndex &&
        was[i].afterIndex == pairs[i].afterIndex;
    _pixelCache.removeWhere((i, _) => !holds(i));
    final running = _running;
    if (running != null && !holds(running.pair)) {
      running.token.cancelled = true;
    }
    notifyListeners();
  }

  /// Text read to pair the pages up, until the text pass has used it too.
  final Map<int, PdfPageText> _beforeText = {}, _afterText = {};

  static Set<String> _words(
      PdfDocument document, int page, Map<int, PdfPageText> texts) {
    try {
      return (texts[page] = PdfTextExtractor.extract(document, page))
          .text
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .toSet();
    } catch (_) {
      return const {};
    }
  }

  /// How much two pages' words have in common, 0 to 1.
  static double _shared(Set<String> a, Set<String> b) => a.isEmpty || b.isEmpty
      ? 0
      : 2 * a.where(b.contains).length / (a.length + b.length);

  /// Matches the byte-identical pages at the start and the end of both
  /// documents, a step at a time, and leaves the others in [_unmatched].
  Iterable<void> _matchEnds() sync* {
    final n = before.pageCount, m = after.pageCount;
    bool same(int i, int j) {
      try {
        return pdfPagesAreIdentical(before.page(i), after.page(j));
      } catch (_) {
        return false;
      }
    }

    var head = 0, tail = 0;
    while (head < n && head < m && same(head, head)) {
      _identical.add((head, head));
      head++;
      yield null;
    }
    while (n - tail > head &&
        m - tail > head &&
        same(n - tail - 1, m - tail - 1)) {
      tail++;
      _identical.add((n - tail, m - tail));
      yield null;
    }
    _unmatched = (
      head: head,
      before: [for (var i = head; i < n - tail; i++) i],
      after: [for (var j = head; j < m - tail; j++) j],
    );
  }

  /// The pages still to pair, after [head] matched ones at the start.
  ({int head, List<int> before, List<int> after}) _unmatched =
      (head: 0, before: const [], after: const []);

  /// Pairs of pages already known to be the same, byte for byte.
  final Set<(int, int)> _identical = {};

  /// Whether the text of what [_matchEnds] left can pair it in more than one
  /// way.
  static bool _needsPairing(
          ({int head, List<int> before, List<int> after}) left) =>
      left.before.length != left.after.length || left.before.length > 1;

  /// Lines the two page sequences up so that the most text agrees, keeping
  /// both in order. [mine] and [theirs] are the words of the pages after the
  /// first [head], which are paired already, as are those that follow.
  List<PdfPagePair> _pairByText(
      int head, List<Set<String>> mine, List<Set<String>> theirs) {
    final n = mine.length, m = theirs.length;
    // Sheets of a set share a title block and notes. A word says more about
    // which sheet it is the fewer of them have it.
    final sheets = <String, int>{};
    for (final page in mine.followedBy(theirs)) {
      for (final word in page) {
        sheets[word] = (sheets[word] ?? 0) + 1;
      }
    }
    double tells(String word) => math.log((n + m) / sheets[word]!);
    double weight(Set<String> page) =>
        page.fold(0, (sum, word) => sum + tells(word));
    final mineWeight = [for (final page in mine) weight(page)];
    final theirWeight = [for (final page in theirs) weight(page)];
    // 0 to 1: half for the words shared, half for how telling they are
    double alike(int i, int j) {
      final a = mine[i], b = theirs[j];
      if (a.isEmpty && b.isEmpty) return 0.5;
      if (a.isEmpty || b.isEmpty) return 0;
      var shared = 0, told = 0.0;
      for (final word in a) {
        if (!b.contains(word)) continue;
        shared++;
        told += tells(word);
      }
      final plain = 2 * shared / (a.length + b.length);
      final all = mineWeight[i] + theirWeight[j];
      return all < 1e-9 ? plain : plain / 2 + told / all;
    }

    // a pairing is worth having when about a third of the words are shared
    const least = 0.3;
    // in a long set, sheets this far from their old place are not looked for
    final reach = n * m <= 10000 ? n + m : (n - m).abs() + 50;
    final best = [for (var i = 0; i <= n; i++) Float64List(m + 1)];
    final worth = [
      for (var i = 0; i < n; i++)
        [
          for (var j = 0; j < m; j++)
            (i - j).abs() > reach ? -1.0 : alike(i, j) - least
        ]
    ];
    for (var i = n - 1; i >= 0; i--) {
      for (var j = m - 1; j >= 0; j--) {
        best[i][j] = math.max(math.max(best[i + 1][j], best[i][j + 1]),
            best[i + 1][j + 1] + worth[i][j]);
      }
    }
    final found = <(int?, int?)>[];
    var i = 0, j = 0;
    while (i < n || j < m) {
      if (i < n &&
          j < m &&
          worth[i][j] > 0 &&
          best[i][j] <= best[i + 1][j + 1] + worth[i][j]) {
        found.add((i++, j++));
      } else if (i < n && (j == m || best[i][j] <= best[i + 1][j])) {
        found.add((i++, null));
      } else {
        found.add((null, j++));
      }
    }
    if (n == m) {
      // Position is the better guess unless the sheets that would move are
      // clearly the same ones, and clearly not those in their places now.
      final moved = [
        for (final (i, j) in found)
          if (i != null && j != null && i != j) (i, j)
      ];
      final clear = moved.where((p) {
        final (i, j) = p;
        return worth[i][j] + least >= 0.6 &&
            worth[i][j] - math.max(worth[i][i], worth[j][j]) >= 0.2;
      }).length;
      if (clear == 0 || clear * 3 < moved.length * 2) {
        return _pairByPosition();
      }
    }
    final tail = before.pageCount - head - n;
    return [
      for (var i = 0; i < head; i++) PdfPagePair(beforeIndex: i, afterIndex: i),
      for (final (i, j) in found)
        PdfPagePair(
            beforeIndex: i == null ? null : head + i,
            afterIndex: j == null ? null : head + j),
      for (var i = 0; i < tail; i++)
        PdfPagePair(beforeIndex: head + n + i, afterIndex: head + m + i),
    ];
  }

  // ----- comparing the text -----

  void _buildText(int pairIndex) {
    final pair = pairs[pairIndex];
    final work = _work[pairIndex];
    try {
      switch (pair.kind) {
        case PdfPagePairKind.inserted:
          work
            ..changes = [
              PdfDiffChange(
                kind: PdfDiffChangeKind.pageInserted,
                afterPage: pair.afterIndex,
                label: 'Page ${pair.afterIndex! + 1} added',
              )
            ]
            ..drawingDone = true;
        case PdfPagePairKind.removed:
          work
            ..changes = [
              PdfDiffChange(
                kind: PdfDiffChangeKind.pageRemoved,
                beforePage: pair.beforeIndex,
                label: 'Page ${pair.beforeIndex! + 1} removed',
              )
            ]
            ..drawingDone = true;
        case PdfPagePairKind.matched:
          final i = pair.beforeIndex!, j = pair.afterIndex!;
          if (_identical.contains((i, j)) ||
              pdfPagesAreIdentical(before.page(i), after.page(j))) {
            work.drawingDone = true;
          } else {
            final beforeText =
                _beforeText.remove(i) ?? PdfTextExtractor.extract(before, i);
            final afterText =
                _afterText.remove(j) ?? PdfTextExtractor.extract(after, j);
            work.hunks = PdfTextDiff.between(beforeText, afterText).hunks;
            work.changes = work.textChanges = [
              for (final hunk in work.hunks)
                PdfDiffChange(
                  kind: _textKind(hunk.before, hunk.after),
                  beforePage: pair.beforeIndex,
                  afterPage: pair.afterIndex,
                  beforeBounds: _unionTokens(hunk.before),
                  afterBounds: _unionTokens(hunk.after),
                  label: _textLabel(hunk.before, hunk.after),
                )
            ];
          }
      }
      work.textDone = true;
    } catch (error, stack) {
      _pageFailed(pairIndex, error, stack, 'while comparing page text');
    }
  }
}

/// How far one page pair has got.
class _PairWork {
  bool textDone = false;
  bool drawingDone = false;
  bool failed = false;

  /// What the text comparison found, kept so that a realigned page can be
  /// matched up with its words again.
  List<PdfTextDiffHunk> hunks = const [];
  List<PdfDiffChange> changes = const [];

  /// [changes] as the text alone has them.
  List<PdfDiffChange> textChanges = const [];

  /// Null until worked out, or set by hand.
  PdfPageAlignment? alignment;
  bool byHand = false;
  int revision = 0;
}

PdfPageGeometry _geometry(PdfPage page) => PdfPageGeometry(
    cropBox: page.cropBox,
    rotation: page.rotation,
    viewSize: PdfPageRenderer.pageSize(page));

/// Words that changed together, with the box around them on the after page as
/// displayed.
class _Words {
  final List<PdfTextToken> before = [];
  final List<PdfTextToken> after = [];
  final List<Rect> boxes = [];
}

/// The words of [hunks] by place. A drawing lists its labels in no useful
/// order, so words next to each other in the text can be sheets apart, and a
/// label that merely moved in the list did not change at all.
List<_Words> _placeWords(
    List<PdfTextDiffHunk> hunks,
    Rect? Function(PdfTextToken) onBefore,
    Rect? Function(PdfTextToken) onAfter) {
  // the same word in the same spot on both pages is no change
  final arrived = <String, List<(PdfTextToken, Offset)>>{};
  for (final hunk in hunks) {
    for (final t in hunk.after) {
      final box = onAfter(t);
      if (box != null) (arrived[t.text] ??= []).add((t, box.center));
    }
  }
  final unmoved = <PdfTextToken>{};
  for (final hunk in hunks) {
    for (final t in hunk.before) {
      final box = onBefore(t);
      final there = arrived[t.text];
      if (box == null || there == null) continue;
      final at =
          there.indexWhere((e) => (e.$2 - box.center).distanceSquared < 16);
      if (at < 0) continue;
      unmoved
        ..add(t)
        ..add(there.removeAt(at).$1);
    }
  }

  final out = <_Words>[];
  for (final hunk in hunks) {
    final groups = <_Words>[];
    void place(PdfTextToken token, Rect? box, bool isAfter) {
      if (unmoved.contains(token)) return;
      _Words? home;
      if (box == null) {
        home = groups.isEmpty ? null : groups.last;
      } else {
        final near = Rect.fromLTRB(box.left - box.height, box.top - 2,
            box.right + box.height, box.bottom + box.height * 0.6);
        for (final g in groups.reversed.take(40).toList()) {
          if (!g.boxes.any(near.overlaps)) continue;
          if (home == null) {
            home = g;
          } else {
            // this word joins two groups
            g
              ..before.addAll(home.before)
              ..after.addAll(home.after)
              ..boxes.addAll(home.boxes);
            groups.remove(home);
            home = g;
          }
        }
      }
      if (home == null) groups.add(home = _Words());
      (isAfter ? home.after : home.before).add(token);
      if (box != null) home.boxes.add(box);
    }

    for (final t in hunk.before) {
      place(t, onBefore(t), false);
    }
    for (final t in hunk.after) {
      place(t, onAfter(t), true);
    }
    out.addAll(groups);
  }
  return out;
}

/// The stops of one compared page: changed pixels gathered into places, each
/// with the words that changed there.
List<PdfDiffChange> _drawingChanges(
  PdfPageDiff diff,
  List<PdfTextDiffHunk> hunks, {
  required PdfPagePair pair,
  required PdfPage before,
  required PdfPage after,
}) {
  final ratio = diff.pixelRatio;
  final beforeGeometry = _geometry(before), afterGeometry = _geometry(after);
  final back = diff.alignment.inverse;
  final words = _placeWords(hunks, (t) {
    final b = t.bounds;
    return b == null
        ? null
        : diff.alignment.applyRect(beforeGeometry.toViewRect(b));
  }, (t) {
    final b = t.bounds;
    return b == null ? null : afterGeometry.toViewRect(b);
  });
  final places = PdfChangeClusters.of(diff.pixels,
      cell: math.max(4, (10 * ratio).round()));

  // drawing places first, then groups of words; those that touch are one
  final drawn = places.clusters.length;
  final parent = List<int>.generate(drawn + words.length, (i) => i);
  int find(int i) {
    while (parent[i] != i) {
      i = parent[i] = parent[parent[i]];
    }
    return i;
  }

  for (var w = 0; w < words.length; w++) {
    for (final box in words[w].boxes) {
      final reach =
          Rect.fromPoints(box.topLeft * ratio, box.bottomRight * ratio);
      for (final id in places.touching(reach)) {
        parent[find(id)] = find(drawn + w);
      }
    }
  }
  final groups = <int, List<int>>{};
  for (var i = 0; i < parent.length; i++) {
    (groups[find(i)] ??= []).add(i);
  }

  final found = <_Stop>[];
  final beforePaper = Offset.zero & beforeGeometry.viewSize;
  final afterPaper = Offset.zero & afterGeometry.viewSize;
  PdfRect? onPage(Rect box, Rect paper, PdfPageGeometry geometry) =>
      box.overlaps(paper) ? geometry.toPageRect(box.intersect(paper)) : null;
  for (final members in groups.values) {
    Rect? box;
    var inserted = 0, deleted = 0, replaced = 0;
    final gone = <PdfTextToken>[], came = <PdfTextToken>[];
    final labels = <String>[];
    void reach(Rect r) => box = box?.expandToInclude(r) ?? r;
    for (final m in members) {
      if (m < drawn) {
        final place = places.clusters[m];
        inserted += place.inserted;
        deleted += place.deleted;
        replaced += place.replaced;
        final r = place.bounds;
        reach(Rect.fromPoints(r.topLeft / ratio, r.bottomRight / ratio));
      } else {
        final w = words[m - drawn];
        gone.addAll(w.before);
        came.addAll(w.after);
        w.boxes.forEach(reach);
        labels.add(_textLabel(w.before, w.after));
      }
    }
    final total = inserted + deleted + replaced;
    // new words over old ones are a change, however little ink the old had
    final reworded = gone.isNotEmpty && came.isNotEmpty;
    final kind = total == 0 || reworded
        ? _textKind(gone, came)
        // a few stray pixels of the other kind do not make it a change
        : inserted >= total * 0.92
            ? PdfDiffChangeKind.inserted
            : deleted >= total * 0.92
                ? PdfDiffChangeKind.deleted
                : PdfDiffChangeKind.replaced;
    found.add(_Stop(kind, box,
        _cap(labels.where((l) => l.isNotEmpty).join('; '), max: 120)));
  }
  _joinStops(found, afterPaper);
  // reading order: across the sheet in bands, then down
  final band = math.max(1.0, afterPaper.height / 8);
  double top(_Stop s) => s.box?.center.dy ?? 0;
  found.sort((p, q) {
    final rows = (top(p) ~/ band).compareTo(top(q) ~/ band);
    return rows != 0 ? rows : (p.box?.left ?? 0).compareTo(q.box?.left ?? 0);
  });
  return [
    for (final stop in found)
      PdfDiffChange(
        kind: stop.kind,
        label: stop.label,
        beforePage: pair.beforeIndex,
        afterPage: pair.afterIndex,
        beforeBounds: stop.box == null
            ? null
            : onPage(back.applyRect(stop.box!), beforePaper, beforeGeometry),
        afterBounds: stop.box == null
            ? null
            : onPage(stop.box!, afterPaper, afterGeometry),
      ),
  ];
}

/// One change on a page, with its box on the after page as displayed.
class _Stop {
  _Stop(this.kind, this.box, this.label);

  final PdfDiffChangeKind kind;
  Rect? box;
  String label;
}

/// Makes one stop of what a reader sees as one thing: the name inside a room
/// that was added with it, and the cells of one row of a table.
void _joinStops(List<_Stop> stops, Rect paper) {
  // beyond this it is a rewritten page, not a list of places
  if (stops.length > 300) return;
  final most = paper.width * paper.height / 8;
  bool belongs(_Stop inner, _Stop outer) {
    final a = inner.box, b = outer.box;
    if (a == null || b == null || inner.kind != outer.kind) return false;
    if (b.width * b.height <= most &&
        b.inflate(2).contains(a.topLeft) &&
        b.inflate(2).contains(a.bottomRight)) {
      return true;
    }
    if (inner.label.isEmpty || outer.label.isEmpty) return false;
    final height = math.min(a.height, b.height);
    if (math.max(a.height, b.height) > height * 1.6) return false;
    final shared = math.min(a.bottom, b.bottom) - math.max(a.top, b.top);
    final gap = math.max(a.left, b.left) - math.min(a.right, b.right);
    return shared > height * 0.6 && gap < height * 6;
  }

  for (var i = 0; i < stops.length; i++) {
    for (var j = 0; j < stops.length; j++) {
      if (i == j || !belongs(stops[j], stops[i])) continue;
      final into = stops[i], from = stops[j];
      final first = into.box!.left <= from.box!.left ? into : from;
      final second = identical(first, into) ? from : into;
      into
        ..label = _cap(
            [first.label, second.label].where((l) => l.isNotEmpty).join(' '),
            max: 120)
        ..box = into.box!.expandToInclude(from.box!);
      stops.removeAt(j);
      // the larger box may reach one passed over before
      if (j < i) i--;
      j = -1;
    }
  }
}

PdfDiffChangeKind _textKind(
        List<PdfTextToken> before, List<PdfTextToken> after) =>
    before.isEmpty
        ? PdfDiffChangeKind.inserted
        : after.isEmpty
            ? PdfDiffChangeKind.deleted
            : PdfDiffChangeKind.replaced;

PdfRect? _unionTokens(List<PdfTextToken> tokens) {
  PdfRect? box;
  for (final t in tokens) {
    final b = t.bounds;
    if (b == null) continue;
    box = box == null
        ? b
        : PdfRect(
            math.min(box.left, b.left),
            math.min(box.bottom, b.bottom),
            math.max(box.right, b.right),
            math.max(box.top, b.top),
          );
  }
  return box;
}

String _textLabel(List<PdfTextToken> before, List<PdfTextToken> after) {
  String text(List<PdfTextToken> tokens) => tokens.map((t) => t.text).join(' ');
  if (before.isEmpty) return _cap(text(after));
  if (after.isEmpty) return _cap(text(before));
  return '${_cap(text(before))} → ${_cap(text(after))}';
}

String _cap(String s, {int max = 60}) {
  final collapsed = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (collapsed.length <= max) return collapsed;
  return '${collapsed.substring(0, max - 1)}…';
}
