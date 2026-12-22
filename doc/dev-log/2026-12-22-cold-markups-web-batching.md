# Cold markups on the web: one per frame again

The annotation layer draws cold appearances in batches, 4 ms of drawing per
frame (`PdfPageRenderScheduler.appearanceFrameBudget`). On the web that
batching did nothing: a sheet with 300 markups on each of its first two pages
took over 40 seconds to finish, one markup per frame, and repainted the page
for every one of them.

## Why

`_renderMissing` awaited each appearance. An appearance with no image has
nothing to wait for, but the `await` still ends the current microtask. In a
browser CanvasKit rasters the pending frame in those same microtasks, so the
continuation ran after a whole raster, and the batch's stopwatch charged that
raster to the budget. The budget was spent after one markup, every time. The VM
runs microtasks between frame phases with no raster on the same thread, so
native apps batched as designed and the existing pacing tests passed.

The log line that gave it away: `image batch requests=0 ... work=34.2ms`.

## What changed

`PdfPageRenderer.renderAnnotationPicturesEager` returns the pictures themselves
when the appearance draws no images, and a future only when there is something
to decode. The layer awaits only the future. `renderAnnotationPictures` keeps
its signature.

**Do not add an `await` to the image-free path**, and be wary of any budget
loop that awaits between items on the web.

## Measured

`hover-markups` (new; 300 mixed markups on each of the first two sheets of
`plan-set-16p`), headless Chrome with software GL, profile build, three runs
each:

| | before | after |
|---|---|---|
| open to last markup drawn | 39.1, 40.7, 38.9 s | 5.5, 6.1, 5.1 s |
| frames until then | 603, 603, 604 | 44, 47, 41 |

Software raster dominates the seconds, so a real GPU will show a smaller gap in
time. The number of repaints does not depend on the GPU.

On a real GPU (M1 Pro, Chrome 159, Metal, three runs each) the last markup is
drawn after 1.4 s instead of 8.0-8.4 s, in 18-22 frames instead of 446-463.

## Follow-up

Every later frame redraws all the markup pictures on the page: moving the pen
over the same sheet rasters in 22 ms per frame without markups and 66 ms with
them. Fixed
separately: 2026-12-22-flattened-markup-layer.md.
