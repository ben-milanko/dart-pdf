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
| plan-set-16p | 1799, 1562 -> 1153, 1118 ms | 283, 297 -> 272, 245 ms |
| diagram-dense-3p | 2430, 2401 -> 1882, 2017 ms | 498, 516 -> 215, 231 ms |

### Pages with a logo

Almost every issued sheet carries a logo or a stamp, and the first version
declined any page with an image. Pages whose images add up to at most one
megapixel (`pdfWorkerRasterMaxImagePixels`) are now painted in the worker too;
JPEGs go through the browser's codec, the rest through the portable decoder. A
scanned underlay still goes to the engine: the worker would decode it whole for
every tile. Test copies of two corpus sheets with a JPEG and a transparent PNG
stamped on every page, `zoom-hatch`, two runs per setting:

| | frames over 100 ms | UI thread busy |
| --- | --- | --- |
| diagram-dense-3p + logos | 18 -> 4 | 12.4 -> 7.0 s |
| plan-set-16p + logos | 21 -> 1 | 10.4 -> 8.4 s |

The images themselves match the engine closely: in the PDF.js files
`cmykjpeg`, `decodeACSuccessive` and `smaskdim`, under 0.13% of pixels are off
by more than 8 of 255 at any zoom tried.

The comparison also showed the worker's paper running to the edge of the
bitmap, where the engine's stops at the page and covers the last pixel row only
partly. It now stops in the same place.

### Hatches

Pattern cells and clips of any outline are covered too. `mergeTiledCell`, which
turns a hatch into one draw per paint command, no longer touches `dart:ui`, so
the worker uses the engine's own reduction. An outline that is not made of
rectangles gets softer edges than the engine's, so pictures inside one, which
would show a seam at the cut, still go to the engine. Of the first pages of the
178 files in the dartpdf and PDF.js corpora, the worker declined 44 before this;
what remains is mostly gradients, meshes, soft masks, stroked or clipping text
and stencils.

`hatch-sections-4p`, `zoom-hatch`, direct presentation off so that the page is
rasterized at all: frames over 100 ms 16 -> 1, page 1 ready 1.78 -> 1.41 s,
UI thread busy 9.9 -> 7.4 s. As shipped that page is light enough to be shown
as a live picture and never asks for a raster, so the switch changes nothing
there; hatches matter on sheets that are dense as well. Hatch lines come out
with up to 7% more ink at fit scale (2% at 3x), because the engine draws them
through a different Skia call than other lines.

Thin filled rules get the engine's one-pixel floor here as well.

## What it took to look the same

- **Lines were 9% light.** At a width of one device pixel or less Skia's
  software canvas uses a hairline blitter that covers one pixel per row or
  column, whatever the angle. 1.002 pixels takes the ordinary stroker, and mean
  ink is then within 0.6% of the engine's.
- **Clips** are always antialiased in Canvas2D and never in our engine painter.
  Axis-aligned rectangles are moved to whole device pixels, where the two agree;
  see Hatches for the others.
- **Embedded fonts** are filled from their own outlines. On the 17 PDF.js files
  compared at 2x that the painter covers, files with embedded fonts and clips
  differ by more than 8 levels in at most 0.2% of pixels.
- **Tiles replay only what reaches them**, through the transcript's region
  index.
- **Pages with large images are declined** (see above).

## Why it is off

- Text without an embedded font has 6-14% more ink than the engine's: same
  positions, visibly darker side by side, and on a page that switches between
  the two painters. It is the engine that is light. Filling the same bundled
  face's own outlines in the worker gives the browser's weight, not the
  engine's (mean ink on `letterhead-report-40p` at 3x: engine 29.1, browser
  text 32.3, outlines 33.1), so that experiment was dropped: it cannot make the
  two match. CanvasKit presumably thins dark text through its glyph gamma;
  embedded fonts, which both sides fill as paths, agree.
- No GPU here. On real hardware the worker's canvas is GPU-backed and so is
  CanvasKit; the gain and the look both need checking there.
- Not covered yet, in order of what drawings need: stencil images, large
  images, gradients, soft masks.
- The bitmap path has no CI test, because CI does not run the worker in a
  browser. The decline path and the profile do.
- The perf bundle keeps the worker beside `index.html`, where its
  `../fonts/` lookup found nothing, so before this note its worker drew
  unembedded text in the host's own face. `build.sh` now copies the bundled
  faces there. Shipped apps load the worker from the asset package and were
  never affected.
