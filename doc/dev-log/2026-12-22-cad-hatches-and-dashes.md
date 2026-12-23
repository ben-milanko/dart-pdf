# Hatches and dashes: closing two CAD outliers

Question behind the session: how does DartPDF reach Bluebeam's speed on
drawings? Bluebeam is Windows-only and closed, so PDFium (pypdfium2) stood in
for it. Full page renders at 1x, up to two pages per fixture, before this work:

| Fixture | DartPDF | PDFium |
|---|---|---|
| diagram-dense | 1184 ms | 1228 ms |
| plan-set | 347 ms | 353 ms |
| line-art | 298 ms | 676 ms |
| cad-sheet | 145 ms | 107 ms |
| hatch-sections | 426 ms | 65 ms |
| cad-labels | 56 ms | 12 ms |
| raster-underlay | 1629 ms | 458 ms |

Dense linework is level or ahead. The gap is in particular kinds of content.

## Hatches (`tiled_cell_merge.dart`)

`drawTiledCell` stamped a picture per tile, each with its own clip: tens of
thousands on a hatched sheet. `mergeTiledCell` draws each paint command once
for the whole grid, after proving that repeats cannot overlap and that the
/BBox clip can be applied geometrically. Everything unproven (text, images,
gradients, groups, nested clips, blend modes, curves leaving the box) is still
stamped. `CanvasPdfDevice.debugMergeTiledCells` switches it off.

- Worker transcripts carry float32 coordinates, so the tolerances are in page
  units (`_slack`), not a relative epsilon.
- `repeatHairlines` joins lines that continue into the next cell. Stamping
  left a gap at every cell edge, so the pixels change on purpose: 0.46% differ
  by more than 8 levels offline at 1x, 6.4% in Chrome at fit-page zoom.
- The interpreter dropped a pattern needing more than 4096 tiles without
  painting anything. Line-work cells now go to 65536.

## Dashes (`dash_path.dart`)

`PathMetrics.extractPath` allocates per dash on the UI thread. Straight-line
paths are now cut with arithmetic, and stretches outside the cull window are
skipped. Curved dashed paths keep the engine route.
`debugDashLinesDirectly` switches it off. Two traps:

- `drawRawPoints` drops caps on hairlines in Skia: square caps shortened and
  the dots of a dash-dot line vanished. Point pairs are used for butt caps only.
- A pattern that starts with a zero-length dash is a dot, not nothing.

No fixture had dashes, so `dashed-linework-4p.pdf` was added.

## Chrome, five interleaved runs, medians

Headless Chromium, software raster (no GPU), base `b558d4f`:

| | Base | Now |
|---|---|---|
| zoom-hatch raster, total | 15297 ms | 4106 ms |
| zoom-hatch raster, worst frame | 4104 ms | 624 ms |
| scroll-hatch raster, total | 30401 ms | 7121 ms |
| hatched page's retained scene | 70.7 MB | 5.5 MB |
| zoom-dashed first page build | 797 ms | 196 ms |
| scroll-dashed first page build | 771 ms | 245 ms |

Dash raster time is unchanged.

**Swap the run order before believing a small difference.** Summed UI-thread
build time looked 8-9% worse in all four scenarios. The new build had always
run first in each pair; with the base first (three more runs each) it came out
7-14% better in three scenarios and 6% worse in scroll-dashed, all inside the
run-to-run spread.

`bench.mjs` does not print raster time, so its table misses all of this; the
numbers come from the `JANK` lines (`PERF_VERBOSE=true`). Its `pagesVisited`
fell from 2 to 1 on zoom-hatch. That is the scene cache working, not a skipped
page: at 71 MB the scene was refused, so page 2 was interpreted again on
arrival; at 5.5 MB it is a cache hit. In a Linux container set `PERF_CHROME`.

## Tried and dropped

Replacing the `~/ 255` in the scaled mask kernel (`image_pixels.dart`) with a
shift made no measurable difference to a real decode.

## Still behind

Dimension text in cad-labels, the first decode of raster underlays, and curved
dashes. The structural step is raster off the main thread or on the GPU
(#1001); these measurements had no GPU, so they say nothing about frame rate on
real hardware. Nobody has yet timed Bluebeam itself on the same file.
