# Scanned line art in the optimiser + the `dart_pdf_optimizer` package

## The file

A user's single-page A3 drawing (Rasterex output from 2005) was 1.73 MB, and
**Reduce file size** saved 1.4 KB. Its one content stream inflates to
10.4 MB: 299,124 paths, **298,870 of them a single vertical hairline**
(`0 w`) `x y m x y' l S`, all on a 1.5-unit grid under a `0.12` CTM. That
is a 400 dpi scan written as one stroke per run of black pixels. Flate
already removes the textual redundancy (rounding numbers and merging `S`
saved under 3%), so the fix had to change the representation itself.

## The pass (`pdf_document/src/compressor_line_art.dart`)

`convertPdfScannedLineArt` walks each page content stream with the
`ContentOperationCursor` and tracks a small graphics state (stroke colour
re-spelled as fill operators, width, cap, dash, `gs` safety, `q`/`Q`, BT/ET).
A **block** is a run of consecutive `S`-stroked paths with no operator in
between. Every path in a block paints the same opaque colour, so the order
they paint in cannot be seen. That is what makes it safe to lift some paths
into an image and re-emit the rest afterwards.

Within a block, the two-point axis-aligned segments of the majority
orientation are fitted to a lattice (`_Lattice.fit`):

- **Cross-axis positions are pixel centres.** The median gap seeds the
  pitch. A walk assigns indices one gap at a time, so drift from the
  six-digit print noise never builds up. Least squares refits on the
  on-grid values, using a loose 25% gate first and the real 10% gate after.
  The first version used one loose gate, so an off-grid stroke leaked into
  the regression and shifted the placement by 0.02 units.
- **Run ends are pixel edges.** They are fitted with the cross pitch as the
  seed first (square pixels). In a ruled table the ends are sparse, so their
  own median gap is several pixels; the synthetic test caught that.
- **Gates:** at least `pdfLineArtMinStrokes` (1000) segments; 95% of
  positions and ends on the grid; stroke width at most one pitch (and a
  capped stroke must be a hairline); a bitmap of at most 128 MP; and **at
  least half of the painted pixels touching a neighbour across the run
  direction**. The last gate is what separates a scan (strokes several
  pixels thick) from vector hatching on a regular grid. The 243-file
  `test_corpora` sweep and the synthetic CAD strip convert nothing.

A block that qualifies is replaced, at its byte span, by
`q <fill colour> W 0 0 H X Y cm /DartPdfLineArtN Do Q`, followed by the
original bytes of every path that stayed vector. Everything else in the
stream is spliced through byte for byte, which is why `pdf_cos` gained
`ContentOperationCursor.offset`. The image is `/ImageMask true`, 1 bpc,
plain Flate (a PNG Up predictor came out 7% larger on the real file), with
0 meaning paint.

Not handled, on purpose: form XObjects (a form inherits its caller's
colour and alpha, so the image could not reproduce them), content streams
shared by two pages, dashed strokes, pattern colour, any transparency, blend
mode, soft mask or overprint `gs`, and text objects.

**Fidelity:** at 400 dpi, poppler renders before and after identically. At
screen zoom the original over-darkens, because every 0.18 pt hairline paints
a whole device pixel. The image downsamples by area (our renderer's
`_scaledImageMaskRegion`) and reads cleaner. It is not pixel-identical,
which is why the pass is opt-in (`convertScannedLineArt`, on in the
Screen/eBook/Print presets). The lossless pixel gate
(`compression_render_test.dart`) is unaffected.

**Result:** 1,730,032 → 163,491 bytes (−90.5%). The Flutter renderer draws
the page in 266 ms instead of 640 ms.

**Discoverability:** with the option off, the optimiser still surveys
(`apply: false`) and reports `PdfCompressionResult.unconvertedLineArtStrokes`.
The dialog turns that into a localized hint with a **Convert line art**
button that re-runs with only that option switched on. The survey costs
about 155 ms on a 200k-op synthetic CAD page (about 13% of a 1.16 s lossless
run), on the worker.

The image pass now skips `/ImageMask` stencils without a warning.
Otherwise every conversion would have reported its own mask as "preserved".

## The package (`packages/dart_pdf_optimizer`)

The app's `reduce_file_size.dart` moved here as `showPdfOptimizerDialog`,
alongside `optimizePdfInBackground`, `optimizedPdfFileName` and re-exports of
the engine and `PdfCompressionTask`. Its layout follows `dart_pdf_printing`:
its own gen-l10n (`DartPdfOptimizerLocalizations`, English fallback
`optimizerL10n`). The 39 strings moved out of the app ARBs, removed
textually so the rest of `app_en.arb` keeps its formatting.
`reduceSizeEncrypted`/`Incomplete` stay in the app, which runs those checks
before opening the dialog. Four new strings are translated into all 22 ARBs.
Instead of the app's `SaveResult`, the host save callback returns
`PdfOptimizerSaveOutcome.saved/cancelled/failed`. The worker stays in
`dart_pdf_editor`, because the web build compiles one worker script for
rendering and compression. The worker protocol went to version 2 for the
new fields.

Dialog-level tests moved to the package (`optimizer_dialog_test.dart`,
`optimizer_localization_test.dart`). `EditorScreen` integration tests stay
in `app/test/reduce_file_size_test.dart`. The package is in CI, publish-pub,
release-pub-tags and `tool/release.sh`.
