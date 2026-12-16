# Impeller drops round-capped hairlines at deep zoom

**Symptom.** On iPad, a CAD sheet's table row lines (page 7 of a UPS
correlation drawing) showed at 166% but vanished at 479%. The table's vertical
edges stayed, and so did the closed outline rectangle.

**Cause.** The rows are single-segment `0.36 pt` strokes with `1 J 1 j` (drawn as
`6 w` under `0.06 cm`). The retained scene records with
`CanvasPdfDevice(pixelRatio: 1)`, so `strokeWidthFor` turns any stroke under
1 pt into a zero-width hairline (#426), which is one device pixel at every
replay scale. **Impeller paints nothing for a zero-width stroke with
`StrokeCap.round` once the canvas scale passes about 5x.** Butt and square caps
are fine at every scale, and Skia is fine with all three. A closed rectangle
has no caps, so it survived. The region-cull index and the strip and
flutter_gpu backends were all innocent: under Skia, and through flutter_gpu,
the same tile drew every line.

How it was found: `flutter test --enable-impeller --enable-flutter-gpu` gets a
real Impeller context in the cloud container. The Canvas tile only went blank
there, and a raw `Canvas.drawLine` sweep of cap × join × scale pinned it to
round caps at a scale of 6 or more.

**Fix.** `CanvasPdfDevice.strokeCapFor(cap, paintedWidth)` paints a round cap as
square when the painted width is 0. On a one-pixel hairline the two caps reach
the same half pixel past each end, so Skia output is unchanged (Ghent and
pdf.js baselines pass untouched). Text strokes already use the default butt
cap.

**Test.** `test/round_cap_hairline_test.dart` renders the PDF's own rule shape
(0.36 pt, and `0 w`) through `PdfRetainedScene.rasterizeRegion` on a tile that
both endpoints overshoot, at 2-16x. It passes on Skia either way, so it was
added to CI's "compositing on Impeller" step, next to #675's soft-mask test.
With the cap mapping reverted, it fails at 6x under `--enable-impeller`.

**Not changed.** Because the scene records at ratio 1, a 0.36 pt rule is still
a one-pixel hairline at 479% on the Canvas path. The flutter_gpu backend draws
it at its true ~3.4 px. That is #426's deliberate trade-off, not this bug.
