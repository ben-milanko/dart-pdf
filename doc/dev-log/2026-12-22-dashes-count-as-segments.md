# Dashed sheets stop being replayed on every frame

A page is presented as its retained picture, with no raster in between, when it
is simple: at most 5,000 commands and 24,000 path verbs. A dashed line is one
short path in the transcript, so `dashed-linework-4p` passed as simple. It is
painted as one piece per dash, so every frame of a pan or zoom re-stroked tens
of thousands of dashes.

`pdfCommandsPathSegmentCount` now adds the verbs a dash pattern turns a stroke
into (length over period, curves measured along their control polygon). Such a
sheet takes the raster and tile route like any other dense drawing. The same
count feeds the motion-replay and vector-first gates.

Measured on `dashed-linework-4p` in the Chrome profile build with software GL
(no GPU here, so this shows the amount of work, not a real frame rate).
`scroll-dashed` is one run before and two after; `zoom-dashed` likewise.

| | before | after |
| --- | --- | --- |
| scroll: frames over 100 ms | 33 | 2 |
| scroll: UI thread busy | 7.9 s | 5.1 s |
| zoom: frames over 200 ms | 15 | 8 |
| zoom: frames over 100 ms | 21 | 26 |
| zoom: UI thread busy | 8.9 s | 11.3 s |

Zooming is a trade: fewer very long frames, more work in total, because
CanvasKit rasterizes the new tiles on the UI thread. That is what
[worker-painted rasters](2026-12-22-worker-painted-rasters.md) address.

## Tried and dropped: merging thin solid strokes

`coalesceHairlineStrokes` only joins `0 w` strokes. Letting it join any opaque
solid stroke under 1 pt cut `diagram-dense-3p` from 10,674 strokes to about
2,200 paths, but the merged paths cover more of the page, so region culling
finds less to skip and each tile replays more. Zooming the diagram went from
1-2 frames over 200 ms to 9-10 (two runs each, order swapped), and
`plan-set-16p` did not move outside its noise. It would also have needed a
disjointness test to be pixel-safe. Not kept.
