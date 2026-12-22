# Rasters and tiles painted by the web worker (off by default)

CanvasKit's `toImage` paints and reads back on the UI thread. On a dense
drawing that is most of the remaining stall: a base raster or tile slab holds
the frame for 50-400 ms. The render worker already has the page's transcript
and a Canvas2D painter (built for the `domSurface` experiment), so it can paint
the slice itself, `transferToImageBitmap()` it, and leave the UI thread only
`createImageFromImageBitmap`. Unlike `domSurface` the result is an ordinary
`ui.Image`, so tiles, selection, overlays and editing are untouched.

`PdfPageView.webWorkerRaster` turns it on; `?workerRaster=1` does so in the app
and the perf harness. `_workerRasterOr` wraps the four raster sites (tiles, base
raster, retained and worker detail patches). A page the painter does not cover
is declined once and stays on the old path.

## Measured

`zoom-hatch`, same build with the flag off and on, two runs each with the order
swapped. Chrome profile build, software GL.

| | frames over 50 ms | over 100 ms | UI thread busy |
| --- | --- | --- | --- |
| plan-set-16p | 46 -> 16 | 10 -> 3 | 9.5 -> 7.7 s |
| diagram-dense-3p | 39 -> 16 | 22 -> 2 | 10.4 -> 6.2 s |
| dashed-linework-4p | 34 -> 12 | 24 -> 2 | 10.7 -> 6.8 s |

### The page picture is no longer recorded up front

The UI thread used to walk every command and shape every label into a page
picture whose only use on a dense page was to be flattened into the base
raster. With the worker painting that raster nothing needs it, so
`_DeferredPicture` hands out an empty stand-in and records the real one only if
something draws it (`_drawable`), which is what happens when the worker
declines. The page view runs the worker's own profile check first, so a page
that will be declined is not delayed.

With the flag on in both builds, two runs each, order swapped:

| | page 1 ready | longest frame while zooming |
| --- | --- | --- |
| plan-set-16p | 1537, 1865 -> 1188, 1318 ms | 238, 336 -> 205, 253 ms |
| diagram-dense-3p | 2335 -> 2135, 1834 ms | 480, 548 -> 201, 115 ms |

(One of the `diagram-dense-3p` "before" runs did not log its ready line.)

## What it took to look the same

- **Lines were 9% light.** At a width of one device pixel or less Skia's
  software canvas uses a hairline blitter that covers one pixel per row or
  column, whatever the angle. 1.002 pixels takes the ordinary stroker, and mean
  ink is then within 0.6% of the engine's.
- **Clips** are always antialiased in Canvas2D and never in our engine painter.
  Only axis-aligned rectangles are admitted, moved to whole device pixels.
- **Embedded fonts** are filled from their own outlines. On the 17 PDF.js files
  compared at 2x that the painter covers, files with embedded fonts and clips
  differ by more than 8 levels in at most 0.2% of pixels.
- **Tiles replay only what reaches them**, through the transcript's region
  index.
- **Image pages are declined.** The browser resamples differently, and a bitmap
  sits beside engine-painted ones.

## Why it is off

- Text without an embedded font is drawn by the browser, which smooths it
  differently: same positions, 6-10% more ink. Visible when compared side by
  side, and on a page that switches between the two painters.
- No GPU here. On real hardware the worker's canvas is GPU-backed and so is
  CanvasKit; the gain and the look both need checking there.
- Not covered yet, in order of what drawings need: tiling-pattern cells
  (hatches), non-rectangular clips, stencil images, gradients, soft masks.
- The bitmap path has no CI test, because CI does not run the worker in a
  browser. The decline path and the profile do.
