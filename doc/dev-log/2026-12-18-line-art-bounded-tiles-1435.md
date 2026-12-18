# Scanned line art: wide rounded plots, and tiles without a whole-page bitmap (#1435)

Follow-up to [tiling large line-art drawings](2026-12-06-line-art-tiling.md)
and #1412 (six-digit rounding of wide endpoints).

## The miss

The issue's ultra-wide plot (12883 x 1191 pt page, 120 rows of a 0.2049684
unit grid under a 0.878184 CTM, 21,600 runs spread over 14,000 units,
printed `%.6g`) surveyed **0 strokes** at 16.5.2. The same geometry printed
`%.12g`, or narrowed to 4,300 units, converted all 21,600. Above 10,000
units six significant digits print in 0.1-unit steps: 0.49 px of this grid.
#1412's rounding model stopped at 0.26 px, so 30% of the run ends failed.
The block needs 95%, so it was dropped.

Separately, `_BlockBuilder.finish` built the whole block's bitmap before it
tiled anything, in survey mode too. A drawing whose bounds passed 512 MP
(64 MP for translated runs) was skipped outright, without any message,
however little ink it had.

## Rounding (`_Lattice`)

- `_Lattice.fitScan` fits centres and edges the same way. The strict fit
  (95% within a tenth of a pixel) is tried first. Otherwise the grid is fitted
  on the **finely printed** coordinates (print step at most 0.2 px), and must
  hold 95% of them strictly. Then `rounded()` decides how coarse a print
  step that grid may absorb. Centres get the same treatment, so a wide plot
  of vertical runs (coarse x) works too.
- Steps up to 0.26 px are accepted value by value, as before. Each coarser
  magnitude band (one decimal exponent) is **verified on its own**: at least
  64 coordinates print at that step, and 95% of them lie within half a step
  (plus 1/200 px of fit error) of the grid. A random coordinate hits about
  half the time at 0.5 px, so 95% of 64 is not luck. The first band that
  fails, and every coarser one, stays unmatched.
- Steps past **0.75 px** are ambiguous: the nearest edge stops being
  clear-cut well before two edges share a decimal. That geometry stays
  vectors (test: the same plot on a 0.12-unit grid). A plot whose coarse
  coordinates drift 0.4 px before printing also stays vectors: they are on
  the decimal grid, but the band fails verification.

## Square pixels (a 16.5.2 false positive)

The issue lists periodic hatching as a negative control, so I probed it.
Evenly spaced hairlines (spacing 3/4.5/6 units) whose ends sit on a finer
1.5 grid **converted at 16.5.2**. The cross pitch was taken from the
spacing. The ends fell back to their own pitch (non-square pixels). Every
line was then "adjacent" to the next, so the touching gate passed, and the
hatch would have come back as a solid block. Translated runs already
required square pixels. Now every block does (`edge pitch / centre pitch`
within 1e-4). Scan vectorizers we have seen are square; a non-square scan
(fax) stays vectors. I measured a "border fraction" gate first and rejected
it: the issue's own valid fixture scores 5.6%, the hatch 18.5%.

## Memory (`_Runs`, `_Block.tiles`, `_RasterMeter`)

- Lifted segments become per-row merged half-open spans (`_Runs.merge`;
  the sort is skipped when the stream is already in raster order, which it
  is for every exporter seen). This takes memory in proportion to the
  strokes, not the area.
- The touching gate runs on the spans: per row, the union of the row's
  neighbours is intersected with it. It counts **distinct** painted cells.
  The bitmap version counted overlapping segments twice; scans never
  overlap.
- `tiles()` first lists the tiles any span touches (tile row -> columns),
  then builds each one alone: allocate, paint from the spans
  (binary-searched per row), deflate, release. Empty tiles are never
  allocated. A tile's samples are bounded by `maxTilePixels`, `maxTileEdge`
  **and** `maxRasterBytes` (default 2 MiB = one 16 MP tile). The tile width
  shrinks to the budget (still a multiple of 8) and the rows follow. The
  scan is never downsampled.
- `_RasterMeter` hands out every raster buffer and throws if the budget would
  be exceeded. Its peak is `PdfLineArtStats.peakRasterBytes`, so the tests
  assert measured peak memory, not just tile sizes. A survey reports 0.
- The area caps (`_maxBitmapPixels`, `_maxTranslatedPixels`) are gone.
  `maxInkPixels` (default 2^31 distinct painted pixels) bounds the work of
  painting. A qualifying drawing past it stays vectors and is listed in
  `PdfLineArtStats.skipped` with a reason. `PdfCompressor.optimize` copies
  those into `warnings`.
- Cancellation is unchanged: the optimiser and survey run on a worker that
  is killed (`compression_worker_*.dart`). The pass is synchronous with
  bounded tiles, so a kill loses no more than before.
- Total document and output buffering (the decoded content stream, the
  deflated tiles, the rewritten file) is a separate constraint and is
  unchanged.

## Equivalence and speed

Measured with AOT binaries of HEAD and this branch, median of 5 runs:

| input | survey old -> new | convert old -> new |
| --- | --- | --- |
| `line-art-scan-1p.pdf` (322k strokes) | 686 -> 691 ms | 2045 -> 2073 ms |
| issue narrow-rounded (21.6k) | 48 -> 41 ms | 52 -> 47 ms |
| issue wide-precise (21.6k) | 81 -> 58 ms | 99 -> 87 ms |

The two issue fixtures give byte-identical content and tiles. On the synthetic
A3 scan the tile split moves by 4 rows: the default limit is now bytes, and
16.5.2's first tile was 2,099,310 bytes (over 2 MiB, from row padding).
Total ink is identical (1,708,674 px).

## Tests (`compressor_line_art_test.dart`)

- The issue fixture, horizontal and vertical: rounded and precise both
  convert, reassembled pixel for pixel on the one native grid (every tile
  offset is an integer number of pixels from the true grid origin). Also the
  narrow control, the 0.83 px ambiguous negative, the drift negative, and
  periodic hatching at wide rounded coordinates.
- A detailed scan (a one-pixel line, two 5x7 glyphs) under a 200-byte budget
  with 64 px tile edges, in both orientations. Its full mask is over 20x the
  budget. Tiles meet at both horizontal and vertical seams and reassemble
  exactly. Measured peak is at most 200 bytes, and 0 for the survey. The
  neighbouring CAD and the periodic hatch (each in its own scope) and the
  annotation are preserved verbatim.
- A sparse 100,300 x 6,000 (602 MP) plot: converts with at most 4 tiles and
  peak at most 2 MiB (16.5.2 refused it outright).
- A `/Rotate 90` page with a rotation CTM, the work-limit skip reason, and
  hatching at spacings 3/4.5/6.
- Large sets are compared with `Set.difference`: the matcher's deep set
  `equals` is quadratic and took minutes on 240k pixels.
