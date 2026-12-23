import 'package:flutter/foundation.dart';
import 'package:pdf_document/pdf_document.dart';

import '../ui_pause.dart';
import 'editing_controller.dart';

/// The rows of the open document's markups list, kept up to date as it is
/// edited.
///
/// Each page is read once and read again only after an edit, undo or redo
/// that touched its annotations ([PdfEditingController.pageAnnotationStamp]),
/// so an edit in a long document costs one page. A document with thousands
/// of markups is read in slices that leave frames in between; [isReading] is
/// true until the first full set lands, and [markups] keeps the last one.
class PdfMarkupListSource extends ChangeNotifier {
  PdfMarkupListSource(this.controller) {
    controller.addListener(_onController);
    _read();
  }

  final PdfEditingController controller;

  /// Every markup in the document, page by page.
  List<PdfMarkup> get markups => _markups;
  List<PdfMarkup> _markups = const [];

  /// The document's page labels, for naming pages the way the drawing does.
  PdfPageLabels get pageLabels => _pageLabels;
  PdfPageLabels _pageLabels = const PdfPageLabels([]);

  /// Whether pages are still being read, so [markups] is behind.
  bool get isReading => _reading;
  bool _reading = false;

  /// How many pages have been read since this source was made. An edit adds
  /// one, however long the document.
  @visibleForTesting
  int debugPagesRead = 0;

  final List<((int, int) stamp, List<PdfMarkup> rows)?> _pages = [];
  int? _revision;
  bool _disposed = false;

  void _onController() {
    if (controller.revisionId != _revision) _read();
  }

  Future<void> _read() async {
    final revision = _revision = controller.revisionId;
    final document = controller.document;
    final count = document.pageCount;
    if (_pages.length > count) _pages.length = count;
    while (_pages.length < count) {
      _pages.add(null);
    }
    _reading = true;
    final pause = PdfUiPause();
    for (var i = 0; i < count; i++) {
      final stamp = controller.pageAnnotationStamp(i);
      if (_pages[i]?.$1 == stamp) continue;
      if (pause() case final wait?) {
        notifyListeners();
        await wait;
        // a newer revision's read carries on from the pages done so far
        if (_disposed || _revision != revision) return;
      }
      _pages[i] = (stamp, _rowsOf(i));
      debugPagesRead++;
    }
    _reading = false;
    _pageLabels = PdfPageLabels.of(document);
    _markups = [for (final page in _pages) ...page!.$2];
    notifyListeners();
  }

  List<PdfMarkup> _rowsOf(int page) {
    try {
      return PdfMarkup.onPage(controller.pageAt(page), page);
    } catch (_) {
      return const []; // one unreadable page does not lose the others
    }
  }

  @override
  void dispose() {
    _disposed = true;
    controller.removeListener(_onController);
    super.dispose();
  }
}
