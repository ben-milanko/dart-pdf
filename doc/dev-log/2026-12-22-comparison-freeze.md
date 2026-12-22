# Comparing drawing sets without freezing

Opening a comparison held the UI thread for the whole job. The change list
extracted the text of every page of both documents in one step. Overlay mode
then interpreted, rasterized and compared two 9-megapixel pages in one more.

What changed:

- `PdfComparisonController.buildPaced` compares page by page and publishes the
  list as it grows. `build()` is still synchronous. The navigator shows a thin
  progress bar until the list is complete, because an empty list used to mean
  "no differences".
- `PdfPageComparison.comparePages` interprets each page in slices, then
  rasterizes and compares in bands of about a megapixel. The result is
  byte-identical to comparing whole-page rasters (`comparison_test`).
- On opaque paper it reads `rawRgba`, which holds the same bytes as
  `rawStraightRgba` and skips a conversion. The compare loop works on whole
  pixels and skips paper.
- Overlay pictures are made one at a time, the page being read first. Pages
  scrolled past before their turn are skipped.
- Finished work is bounded. Every page ever viewed kept its diff map and mask
  (five bytes a pixel) plus its picture (four): about 80 MB for each of these
  sheets. Now the last two diffs and three pictures are kept, and a mounted
  overlay holds its own handle.

`PdfUiPause` (`ui_pause.dart`) is the shared "pause every 30 ms" helper, also
used by the content-drag preparation.

Chrome, scenarios `compare-plan` and `compare-overlay` (new), several runs per
build with the order mixed:

| | Before | After |
|---|---|---|
| Longest stop, side by side, `plan-set-16p` | 2.0, 1.6 s | 1.2, 1.1 s |
| Longest stop, side by side, `diagram-dense-3p` | 2.0, 1.3 s | 1.6, 1.1 s |
| Longest stop, overlay, `plan-set-16p` | 9.0, 6.5, 6.7 s | 1.0, 1.0 s |
| Longest stop, overlay, `diagram-dense-3p` | 12.0, 9.6, 9.2 s | 1.3, 1.5 s |
| Change list ready, overlay, `plan-set-16p` | 9.0, 6.5, 6.7 s | 0.8, 0.7 s |
| First overlay picture, `plan-set-16p` | 9.4, 6.9, 7.1 s | 8.2, 7.7 s |
| First overlay picture, `diagram-dense-3p` | 12.6, 10.0, 9.6 s | 9.6, 9.2 s |

The first picture is not faster: the raster and readback are the same work, now
shared with the page itself, which is readable long before. The stop that is
left is opening the two documents and the viewers' own first page.
