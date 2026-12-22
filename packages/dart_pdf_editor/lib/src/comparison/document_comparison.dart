import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:pdf_graphics/pdf_graphics.dart';

import '../ui_pause.dart';
import 'page_comparison.dart';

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

/// A single navigation stop in the diff - a text hunk on a page, or a whole
/// inserted/removed page. Carries the page-space bounds on each side so a
/// side-by-side view can frame both panes and an overlay can frame one.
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

  /// A short description for the navigator list.
  final String label;

  final int? beforePage;
  final int? afterPage;
  final PdfRect? beforeBounds;
  final PdfRect? afterBounds;

  /// The page index to surface this change on in the after document (or the
  /// before document for a pure removal).
  int get displayPage => afterPage ?? beforePage ?? 0;
}

/// Drives a document comparison view: it pairs the two documents' pages,
/// computes a word-level text diff per matched page (a [PdfTextDiff]), and
/// exposes the resulting changes as an ordered, navigable list - the
/// model behind the diff navigator panel.
///
/// v1 pairs pages by index: matched in the common range, trailing extra
/// pages on either side become inserted/removed. Mid-document insertions
/// therefore mis-align following pages - a documented limitation; a
/// content-similarity pairing is the planned upgrade.
///
/// Pixel diffs (for the overlay mode and CAD-style drawings without text)
/// are produced lazily through [pixelDiff]; they are not part of the
/// navigator list, which is text- and structure-driven.
class PdfComparisonController extends ChangeNotifier {
  PdfComparisonController({
    required this.before,
    required this.after,
    this.pixelRatio = 1.5,
  });

  final PdfDocument before;
  final PdfDocument after;

  /// Resolution the overlay pixel diffs render at.
  final double pixelRatio;

  late final List<PdfPagePair> pairs = _pairPages();

  List<PdfDiffChange> _changes = const [];
  int _built = 0;
  bool _building = false;
  bool _disposed = false;
  int _current = -1;

  /// The ordered change list. Empty until [build] runs; grows page by page
  /// during [buildPaced].
  List<PdfDiffChange> get changes => _changes;

  /// Index into [changes] of the active stop, or -1.
  int get currentChange => _current;

  bool get hasChanges => _changes.isNotEmpty;

  /// Whether every page pair has been compared, so an empty [changes] means
  /// the documents' text does not differ.
  bool get isComplete => _built >= pairs.length;

  /// The share of page pairs compared so far, 0 to 1.
  double get progress => pairs.isEmpty ? 1 : _built / pairs.length;

  /// Computes the text- and structure-level change list. Synchronous (no
  /// rasterization); interprets each matched page once per side. Idempotent.
  void build() {
    if (isComplete) return;
    _changes = [..._changes];
    while (!isComplete) {
      _buildNext();
    }
    _changesFound();
  }

  /// [build], pausing between pages so frames and input run. Listeners hear
  /// about changes as they are found.
  Future<void> buildPaced() async {
    if (isComplete || _building) return;
    _building = true;
    final pause = PdfUiPause();
    while (!_disposed && !isComplete) {
      _changes = [..._changes];
      Future<void>? wait;
      while (wait == null && !isComplete) {
        try {
          _buildNext();
        } catch (error, stack) {
          // one unreadable page does not cost the rest of the list
          FlutterError.reportError(FlutterErrorDetails(
            exception: error,
            stack: stack,
            library: 'dart_pdf_editor',
            context: ErrorDescription('while comparing page text'),
          ));
        }
        wait = pause();
      }
      _changesFound();
      await wait;
    }
    _building = false;
  }

  void _changesFound() {
    if (_current < 0 && _changes.isNotEmpty) _current = 0;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void goToChange(int index) {
    if (index < 0 || index >= _changes.length) return;
    _current = index;
    notifyListeners();
  }

  void nextChange() {
    if (_changes.isEmpty) return;
    _current = (_current + 1) % _changes.length;
    notifyListeners();
  }

  void previousChange() {
    if (_changes.isEmpty) return;
    _current = (_current - 1 + _changes.length) % _changes.length;
    notifyListeners();
  }

  /// Pixel diffs by pair, least recently used first. An entry holds five
  /// bytes per pixel - 45 MB for a drawing sheet at the default ratio - so
  /// only the last few are kept.
  final Map<int, Future<PdfPageDiff>> _pixelCache = {};
  static const int _maxPixelDiffs = 2;

  /// The pixel diff for pair [pairIndex]. The last few are cached.
  Future<PdfPageDiff> pixelDiff(int pairIndex) async {
    final pair = pairs[pairIndex];
    final diff = _pixelCache.remove(pairIndex) ??
        PdfPageComparison.comparePages(
          pair.beforeIndex == null ? null : before.page(pair.beforeIndex!),
          pair.afterIndex == null ? null : after.page(pair.afterIndex!),
          pixelRatio: pixelRatio,
        );
    _pixelCache[pairIndex] = diff;
    if (_pixelCache.length > _maxPixelDiffs) {
      _pixelCache.remove(_pixelCache.keys.first);
    }
    try {
      return await diff;
    } catch (_) {
      // a failure is not worth remembering
      if (identical(_pixelCache[pairIndex], diff)) {
        _pixelCache.remove(pairIndex);
      }
      rethrow;
    }
  }

  /// The pair index that displays after-document page [afterIndex], or -1.
  int pairForAfterPage(int afterIndex) {
    for (var i = 0; i < pairs.length; i++) {
      if (pairs[i].afterIndex == afterIndex) return i;
    }
    return -1;
  }

  List<PdfPagePair> _pairPages() {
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

  /// Adds the changes of the next page pair to [_changes].
  void _buildNext() {
    final pair = pairs[_built++];
    final changes = _changes;
    switch (pair.kind) {
      case PdfPagePairKind.inserted:
        changes.add(PdfDiffChange(
          kind: PdfDiffChangeKind.pageInserted,
          afterPage: pair.afterIndex,
          label: 'Page ${pair.afterIndex! + 1} added',
        ));
      case PdfPagePairKind.removed:
        changes.add(PdfDiffChange(
          kind: PdfDiffChangeKind.pageRemoved,
          beforePage: pair.beforeIndex,
          label: 'Page ${pair.beforeIndex! + 1} removed',
        ));
      case PdfPagePairKind.matched:
        final beforeText = PdfTextExtractor.extract(before, pair.beforeIndex!);
        final afterText = PdfTextExtractor.extract(after, pair.afterIndex!);
        final diff = PdfTextDiff.between(beforeText, afterText);
        for (final hunk in diff.hunks) {
          changes.add(PdfDiffChange(
            kind: hunk.isInsertion
                ? PdfDiffChangeKind.inserted
                : hunk.isDeletion
                    ? PdfDiffChangeKind.deleted
                    : PdfDiffChangeKind.replaced,
            beforePage: pair.beforeIndex,
            afterPage: pair.afterIndex,
            beforeBounds: _unionTokens(hunk.before),
            afterBounds: _unionTokens(hunk.after),
            label: _hunkLabel(hunk),
          ));
        }
    }
  }
}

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

String _hunkLabel(PdfTextDiffHunk hunk) {
  String text(List<PdfTextToken> tokens) => tokens.map((t) => t.text).join(' ');
  if (hunk.isInsertion) return _cap(text(hunk.after));
  if (hunk.isDeletion) return _cap(text(hunk.before));
  return '${_cap(text(hunk.before))} → ${_cap(text(hunk.after))}';
}

String _cap(String s, {int max = 60}) {
  final collapsed = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (collapsed.length <= max) return collapsed;
  return '${collapsed.substring(0, max - 1)}…';
}
