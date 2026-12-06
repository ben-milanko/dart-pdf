# Suggest Reduce file size for scanned line art

Follow-up to [tiling large line-art drawings](2026-12-06-line-art-tiling.md).
An experiment (`exp/render-time-line-art`, not merged) tried converting
scanned line art inside the render pipeline. The scan costs 3-4x a whole
vector render (1.2 s on a 514k-stroke page against ~350 ms to draw it,
thanks to `coalesceHairlineStrokes`). It only paid off on re-renders, which
the viewer's caches already absorb. The conversion therefore stays in the
optimiser, and the viewer now **suggests** it instead.

## Flow

- `PdfCompressor.countScannedLineArtStrokes(document)` (pdf_document) is the
  survey the optimiser already ran for
  `PdfCompressionResult.unconvertedLineArtStrokes`, as a public entry point.
- `PdfLineArtSurveyTask` (dart_pdf_editor `compression_worker.dart`) runs it
  off the UI thread on the optimiser's worker. Native spawns an isolate. Web
  uses a dedicated instance of the render-worker script with the existing
  `compressionHello`/`compressionReady` version handshake, then a
  `lineArtSurvey` → `lineArtSurveyResult` message. Errors reuse
  `compressionError`. The worker protocol went to **version 3**.
- `EditorScreen._maybeSuggestLineArt` runs once per tab
  (`DocumentTab.lineArtChecked`), next to `_maybeAutoOcr` in
  `_advanceActiveTab`. It skips documents under 256 KB, encrypted ones and
  partially loaded ones. It waits 3 s (so the worker never competes with the
  first paint) and surveys only if the tab is still the active one;
  otherwise it re-arms for the tab's next showing. Above 50,000 strokes it
  shows a 10 s toast whose **Reduce size** action opens the dialog with
  `showPdfOptimizerDialog(convertScannedLineArt: true)`: lossless, plus line
  art. The timer and any running task are cancelled in `dispose`.
- Seam for tests: `EditorScreen.surveyLineArt`, the same pattern as
  `compressDocument`.

## Thresholds

- 50,000 strokes: the two real files carry 299k and 514k. A few thousand
  save too little to interrupt for, and the dialog still offers to convert
  any count once it is open.
- 256 KB: 50k strokes are at least 700 KB of decoded content, so smaller
  files cannot qualify. They never spawn a worker.
- The survey now skips tokenizing a page whose single content stream is
  under `pdfLineArtMinStrokes * 14` bytes, since it cannot hold a qualifying
  block. A page split across several streams is still scanned in full,
  because a short stream can set state for the next one. A 40-page letterhead
  report surveys in 4 ms. The reported 79-page pack surveys in 1.3 s
  (513,804 strokes).

## Strings

`lineArtSuggestion` and `lineArtSuggestionAction` were added to all 22 app
ARBs, inserted textually after `reduceSizeIncomplete`, then `flutter gen-l10n`.
