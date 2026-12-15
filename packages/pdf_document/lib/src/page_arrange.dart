part of 'editor.dart';

/// A rearrangement of a set of pages within the positions they already
/// occupy - see [PdfPageArrangement.order] and
/// [PdfPageArranging.arrangePages].
///
/// The chosen pages are taken in document order (`p1, p2, ... pn`) and
/// written back into the same positions in a new sequence; every other page
/// stays where it is. The positions need not be contiguous: arranging pages
/// 2, 5 and 9 shuffles only those three slots.
enum PdfPageArrangement {
  /// Last page first: `pn ... p2 p1`.
  reverse,

  /// The first half woven with the second half, one page each:
  /// `p1 p(h+1) p2 p(h+2) ...` where h is half the pages, rounded up. Joins
  /// fronts scanned as one batch with backs scanned as a second batch.
  interleave,

  /// [interleave] with the second half taken last-to-first:
  /// `p1 pn p2 p(n-1) ...`. Joins a duplex job scanned on a single-sided
  /// feeder, where the stack is flipped over for the backs so they come out
  /// in reverse order.
  interleaveReversed,

  /// Odd positions first, then even: `p1 p3 p5 ... p2 p4 p6 ...`. Undoes
  /// [interleave], pulling the fronts and backs of a duplex scan apart.
  separate;

  /// The page order that applies this arrangement to [indices] of a
  /// [pageCount]-page document - entry i is the current index of the page
  /// that ends up at position i, the shape [PdfPageOperations.reorderPages]
  /// takes. [indices] are de-duplicated and taken in ascending order;
  /// out-of-range entries throw a [RangeError].
  List<int> order(int pageCount, Iterable<int> indices) {
    RangeError.checkNotNegative(pageCount, 'pageCount');
    final slots = {...indices}.toList()..sort();
    for (final i in slots) {
      RangeError.checkValidIndex(i, null, 'indices', pageCount);
    }
    final arranged = sequence(slots);
    final order = [for (var i = 0; i < pageCount; i++) i];
    for (var i = 0; i < slots.length; i++) {
      order[slots[i]] = arranged[i];
    }
    return order;
  }

  /// [pages] rearranged by this arrangement - the sequence [order] writes
  /// back into the pages' own positions.
  List<T> sequence<T>(List<T> pages) {
    final n = pages.length;
    final half = (n + 1) ~/ 2;
    switch (this) {
      case reverse:
        return pages.reversed.toList();
      case interleave:
      case interleaveReversed:
        final first = pages.sublist(0, half);
        final rest = pages.sublist(half);
        final second = this == interleave ? rest : rest.reversed.toList();
        return [
          for (var i = 0; i < half; i++) ...[
            first[i],
            if (i < second.length) second[i],
          ],
        ];
      case separate:
        return [
          for (var i = 0; i < n; i += 2) pages[i],
          for (var i = 1; i < n; i += 2) pages[i],
        ];
    }
  }

  /// Whether applying this arrangement to [count] pages moves anything -
  /// fewer than two pages never change, and only [reverse] changes two
  /// (the other arrangements split them into one-page halves).
  bool changes(int count) => count >= (this == reverse ? 2 : 3);
}

/// Rearranging a set of pages in place.
extension PdfPageArranging on PdfEditor {
  /// Applies [arrangement] to the pages at [indices], leaving every other
  /// page in place (see [PdfPageArrangement]). Returns false, staging
  /// nothing, when the arrangement would leave the order as it is.
  bool arrangePages(Iterable<int> indices, PdfPageArrangement arrangement) {
    final order = arrangement.order(document.pageCount, indices);
    var moved = false;
    for (var i = 0; i < order.length && !moved; i++) {
      moved = order[i] != i;
    }
    if (!moved) return false;
    reorderPages(order);
    return true;
  }
}
