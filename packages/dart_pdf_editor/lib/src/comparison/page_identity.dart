import 'package:pdf_cos/pdf_cos.dart';
import 'package:pdf_document/pdf_document.dart';

/// Whether two pages are certain to draw the same thing: everything they are
/// made of is byte for byte the same. Most sheets of a reissued set are, and
/// they need no rendering to compare.
///
/// False says nothing: the pages may still look alike.
bool pdfPagesAreIdentical(PdfPage a, PdfPage b) {
  if (a.rotation != b.rotation ||
      a.cropBox != b.cropBox ||
      a.mediaBox != b.mediaBox) {
    return false;
  }
  final match = _GraphMatch(a.document.cos, b.document.cos);
  CosObject? layers(PdfPage p) => p.document.cos.catalog['OCProperties'];
  return match.same(layers(a), layers(b)) &&
      match.same(a.resources, b.resources) &&
      match.pages(a.dict, b.dict);
}

class _GraphMatch {
  _GraphMatch(this.a, this.b);

  final CosDocument a;
  final CosDocument b;

  /// Which object of [b] stands for each object of [a] met so far.
  final Map<CosReference, CosReference> _pairs = {};
  int _depth = 0;

  /// Entries of a page that lead back up the document or say nothing about how
  /// the page looks. Resources are named freely - a form can well be called
  /// `A` or `P` - so nothing is left out of any other dictionary by its name.
  static const _ofPage = {
    'Parent', 'StructParents', 'Metadata', 'PieceInfo', 'LastModified', //
    'Thumb', 'B', 'AA', 'Annots', 'Resources',
  };

  /// The same for an annotation.
  static const _ofAnnotation = {
    'Parent', 'P', 'StructParent', 'A', 'AA', 'Dest', 'Popup', 'IRT', //
  };

  /// The same for a stream, whose dictionary holds no names of the author's.
  static const _ofStream = {
    'StructParent', 'StructParents', 'Metadata', 'PieceInfo', //
    'LastModified',
  };

  /// Compares two page dictionaries, but for their (inheritable) resources.
  bool pages(CosDictionary x, CosDictionary y) {
    if (!_dictionaries(x, y, _ofPage)) return false;
    final p = a.resolve(x['Annots']), q = b.resolve(y['Annots']);
    if (p is! CosArray || q is! CosArray) return p == q;
    if (p.items.length != q.items.length) return false;
    for (var i = 0; i < p.items.length; i++) {
      final m = a.resolve(p.items[i]), n = b.resolve(q.items[i]);
      if (m is CosDictionary && n is CosDictionary
          ? !_dictionaries(m, n, _ofAnnotation)
          : !same(m, n)) {
        return false;
      }
    }
    return true;
  }

  bool same(CosObject? x, CosObject? y) {
    if (x is CosReference && y is CosReference) {
      final known = _pairs[x];
      if (known != null) return known == y;
      _pairs[x] = y;
    }
    final p = a.resolve(x), q = b.resolve(y);
    if (_depth > 200) return false;
    _depth++;
    try {
      return switch ((p, q)) {
        (final CosDictionary m, final CosDictionary n) => _dictionaries(m, n),
        (final CosStream m, final CosStream n) =>
          _bytes(m.rawBytes, n.rawBytes) &&
              _dictionaries(m.dictionary, n.dictionary, _ofStream),
        (final CosArray m, final CosArray n) => _arrays(m, n),
        (final CosDictionary _, _) || (_, final CosDictionary _) => false,
        _ => p == q,
      };
    } finally {
      _depth--;
    }
  }

  bool _arrays(CosArray x, CosArray y) {
    if (x.items.length != y.items.length) return false;
    for (var i = 0; i < x.items.length; i++) {
      if (!same(x.items[i], y.items[i])) return false;
    }
    return true;
  }

  bool _dictionaries(CosDictionary x, CosDictionary y,
      [Set<String> skipped = const {}]) {
    bool counts(MapEntry<String, CosObject> e) => !skipped.contains(e.key);
    final mine = x.entries.entries.where(counts).toList();
    if (mine.length != y.entries.entries.where(counts).length) return false;
    for (final e in mine) {
      final other = y.entries[e.key];
      if (other == null || !same(e.value, other)) return false;
    }
    return true;
  }

  static bool _bytes(List<int> x, List<int> y) {
    if (identical(x, y)) return true;
    if (x.length != y.length) return false;
    for (var i = 0; i < x.length; i++) {
      if (x[i] != y[i]) return false;
    }
    return true;
  }
}
