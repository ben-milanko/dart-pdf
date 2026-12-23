# The resting markup layer is one image

In an editing session markups are not part of the page raster. They sit in
`_AnnotationAppearanceLayer` as one `ui.Picture` each, and every frame of the
viewer replays all of them: moving a cursor over a sheet with 1,500 markups
rastered in 118 ms per frame, against 22 ms for the bare sheet (headless
Chrome, software GL).

## What changed

After 300 ms without a change, the layer rasters its pictures into one image at
the resolution on screen and paints that. Anything that changes the pictures
(an edit, a hidden subtype, a new revision) drops the image in the same frame
and the layer draws pictures until it is still again. A zoom stretches the
image, as it does the page raster, and redoes it when the zoom settles.

- **Below 64 pictures** nothing is flattened.
- **Above 8 megapixels** (deep zoom) nothing is flattened. Most markups are off
  screen there.
- **Blending markups stay pictures.** A highlight multiplies with the page
  under it, which an image of the markups alone cannot reproduce.
  `ImageCollector.readsBackdrop` reports any blend mode other than Normal, or
  overprint. A later markup whose rectangle meets one that was left out is left
  out too, so stacking order holds.
- The image counts in `PdfLiveRasterBudget` and goes with the page's other
  rasters under memory pressure. At most 32 MB per visible page.

## Measured

| moving the pen, median raster per frame | before | after |
|---|---|---|
| no markups | 22 ms | (unchanged) |
| 300 markups per sheet (4 runs) | 68-79 ms | 34-42 ms |
| 1,500 markups per sheet (2 runs) | 118, 119 ms | 33, 33 ms |

The cost no longer grows with the number of markups. "Before" is the branch
with cold-markup batching (2026-12-22-cold-markups-web-batching.md).

On a real GPU (M1 Pro, Chrome 159, Metal), 300 markups per sheet, three runs
each: median raster per frame 5.1-5.4 ms before, 0.33-0.35 ms after. In
CanvasKit that is the time spent issuing the drawing, not the GPU's own time.
Screenshots there differ by at most 3 levels in 255.

In software, screenshots of the marked-up plan at device pixel ratios 1, 1.5 and 2 differ
from the picture-drawn layer by at most 10 levels in 255 on any channel. A page
resting at a fractional pixel offset resamples the image, exactly as the page
raster under it is resampled.

A sheet whose markups are mostly overlapping highlights gains little.
