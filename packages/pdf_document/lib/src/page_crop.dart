part of 'editor.dart';

/// Non-destructive crop-box changes, in the original PDF coordinate space.
extension PdfPageCropping on PdfEditor {
  /// Tightens the visible box of each named page to its padded content bounds.
  ///
  /// The supplied bounds are intersected with the existing visible box.
  /// A non-overlapping result leaves the page unchanged. This operation does
  /// not scale or remove content, change the physical MediaBox, or transform
  /// any annotation. Cropping is not redaction.
  void cropPagesToBounds(Map<int, PdfRect> bounds) {
    // Validate the entire selection before changing any page.
    for (final entry in bounds.entries) {
      RangeError.checkValidIndex(entry.key, null, 'bounds', document.pageCount);
      final rect = entry.value;
      if (!rect.left.isFinite ||
          !rect.bottom.isFinite ||
          !rect.right.isFinite ||
          !rect.top.isFinite ||
          rect.width <= 0 ||
          rect.height <= 0) {
        throw ArgumentError.value(rect, 'bounds', 'must have finite area');
      }
    }
    final changed = <int>[];
    for (final entry in bounds.entries) {
      final page = document.page(entry.key);
      final original = page.cropBox;
      final cropped = original.intersect(entry.value);
      if (cropped.width <= 0 || cropped.height <= 0 || cropped == original) {
        continue;
      }
      page.dict['CropBox'] = _rectArray(cropped);
      _updater.markChanged(page.dict);
      changed.add(entry.key);
    }
    if (changed.isEmpty) return;
    document.invalidatePageCache();
    _markContent(changed);
  }
}
