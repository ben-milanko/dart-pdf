part of 'editor.dart';

/// The replies and review states of some annotations, detached from their
/// document like the annotations' own [PdfAnnotationSnapshot]s, so that a
/// discussion can follow the markup it is about to another page or document.
///
/// Each reply keeps its /NM. Paste a discussion only where [names] says none
/// of it is already present ([isIn]).
class PdfDiscussionSnapshot {
  PdfDiscussionSnapshot._(this._replies, this._parents, this.names);

  final List<PdfAnnotationSnapshot> _replies;

  /// What each reply answers: a root's index, or past the roots, a reply's.
  final List<int> _parents;

  /// The /NM of every reply and state. One that had none is given one.
  final Set<String> names;

  bool get isEmpty => _replies.isEmpty;

  /// Captures what hangs off [roots] on page [pageIndex]. Their order is what
  /// [PdfDiscussionClipboard.pasteDiscussion] matches the new roots to; a null
  /// keeps a place for one whose discussion stays behind. [where] picks the
  /// replies to take, by default all; the answers to one left out move up to
  /// what it answered.
  static PdfDiscussionSnapshot capture(
    PdfDocument document,
    int pageIndex,
    List<PdfAnnotation?> roots, {
    bool Function(PdfAnnotation reply)? where,
  }) {
    final page = document.page(pageIndex);
    final all = PdfCommentThread.repliesTo(
        document, pageIndex, roots.whereType<PdfAnnotation>());
    final replies = <PdfAnnotationSnapshot>[];
    final parents = <int>[];
    final names = <String>{};
    final indexOf = Map<CosDictionary, int>.identity();
    for (var i = 0; i < roots.length; i++) {
      if (roots[i] case final root?) indexOf[root.dict] = i;
    }
    // a parent always comes before its replies
    for (final (reply, parent) in all) {
      final above = indexOf[parent.dict]!;
      final snapshot = where != null && !where(reply)
          ? null
          : PdfAnnotationSnapshot.capture(document, reply,
              keepName: true, sourcePageRotation: page.rotation);
      if (snapshot == null) {
        indexOf[reply.dict] = above;
        continue;
      }
      // a missing name, or one the file uses twice
      if (snapshot.name == null || names.contains(snapshot.name)) {
        snapshot._dict['NM'] = CosString.fromText(_generateAnnotationName());
      }
      names.add(snapshot.name!);
      indexOf[reply.dict] = roots.length + replies.length;
      parents.add(above);
      // linked by position: the name of what it answers may change
      replies.add(PdfAnnotationSnapshot._(
          snapshot._dict, snapshot.subtype, snapshot.rect,
          sourceRotation: snapshot.sourceRotation));
    }
    return PdfDiscussionSnapshot._(replies, parents, names);
  }

  /// Whether any of it is on a page of [document].
  bool isIn(PdfDocument document) =>
      names.isNotEmpty &&
      document.pages.any((page) => page.annotations.any((a) {
            final name = a.name;
            return name != null && names.contains(name);
          }));
}

/// Putting a [PdfDiscussionSnapshot] back under its markups.
extension PdfDiscussionClipboard on PdfEditor {
  /// Adds [discussion] to page [pageIndex], linked to [roots]: the new copies
  /// of the annotations it was captured from, in the same order.
  void pasteDiscussion(
    int pageIndex,
    PdfDiscussionSnapshot discussion,
    List<PdfAnnotation> roots, {
    double dx = 0,
    double dy = 0,
  }) {
    if (discussion.isEmpty) return;
    final first = document.page(pageIndex).annotations.length;
    for (final reply in discussion._replies) {
      pasteAnnotation(pageIndex, reply, dx: dx, dy: dy);
    }
    final items = [
      ...roots,
      ...document.page(pageIndex).annotations.skip(first),
    ];
    for (var i = 0; i < discussion._parents.length; i++) {
      final parent =
          document.cos.referenceTo(items[discussion._parents[i]].dict);
      if (parent == null) continue;
      items[roots.length + i].dict['IRT'] = parent;
    }
  }
}
