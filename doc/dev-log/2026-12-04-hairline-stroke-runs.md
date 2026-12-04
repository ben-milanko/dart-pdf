# Hairline stroke runs: rendering raster-to-vector scans

Follow-up to [the scanned-line-art optimiser pass](2026-12-04-scanned-line-art-optimizer-package.md).
That pass shrinks such files once they are converted. This change makes the
**unconverted** page fast to view.

## Where the time went

The user's page is 298,870 vertical `0 w` `x y m x y' l S` strokes, one per
run of black pixels in a 400 dpi scan. Each one became its own device call,
`PdfStrokePathCommand`, codec record, deserialized command, replay step
(`canvas.drawLine`) and raster draw. Per-phase breakdown before the change, in
the debug-JIT `flutter test` engine at 2x:

| phase | ms |
|---|---:|
| record (parse + interpret + streaming codec) | ~125 |
| deserialize (UI isolate) | ~75 |
| replay into `ui.Canvas` (UI isolate) | ~120 |
| raster (`toImage` + readback) | ~210 |

Every phase scaled with the stroke count, not with the pixels drawn.

## The change (`PdfInterpreter.coalesceHairlineStrokes`, pdf_graphics)

The interpreter keeps a pending **hairline run**. A plain `S` joins it when the
stroke would composite plainly and identically to its neighbours:

- page-space width 0 (§8.4.3.2: one device pixel at any scale)
- full alpha, Normal blend, no soft mask, no overprint compositor or
  `/OP` (`_opaquePaint` plus overprint delivery already up to date)
- no dash, no pending `W` clip
- the same colour and stroke style (cap/join/miter) as the run

The run reaches the device as **one** stroked path holding every subpath, in
order. Skia rasterizes a hairline path one segment at a time through the same
blitter. So one path holding N hairline subpaths paints exactly what N
separate strokes painted, overlaps included. The pixel test checks this on the
scan shape at 0.5x, 1x and 2x (`hairline_coalescing_pixels_test.dart`), and
the Ghent/PDF.js baselines did not move. Impeller tessellates hairlines and
may blend an overlap within one draw differently from two draws. Only
opaque, same-colour runs merge, so any difference is confined to
antialiased edges where two of them cross.

**When a run ends.** Any operator outside path construction (`m l c v y h re`),
`S`/`s`, the device-free state operators (`w J j M cm`, `g G rg RG k K`)
flushes the run before it executes. The check is at the top of `_execOp` and
`_execNumeric`, guarded by `_hairlineCount > 0`, so it costs a compare per
operator. Every content loop also flushes on exit: `_run`, `_runCursor`,
`_runAsync` in their `finally`, and the resumable walk in `_endPageContent`. A
form, Type3 glyph, pattern cell or soft-mask form therefore closes its run
before its restore.

**Runs are capped at 4096 path verbs** (`_maxHairlineRunVerbs`). Scans emit
their runs column by column, so each merged path is a narrow vertical band.
`PdfRegionReplayIndex` can still cull it by bounds at deep zoom, and it stays
a reasonable entry for the retained native path cache. A single path longer
than half the cap is painted on its own, because it gains nothing from a run
and would only be copied. `PdfPathBuilder.addBuilder` appends the current
path into the run without materializing a `PdfPath` per stroke.

## Gotcha: chunked walks

The first version flushed at every `PdfPageContentWalk.advance` chunk
boundary, so a progressive snapshot would be complete. That made a chunked
walk record *different commands* from a one-shot walk: a run split at each
boundary. The `cursor_fast_path_test` seeded fuzz caught it, because it
compares the two byte for byte. A run now stays open across chunks; a
snapshot between chunks shows those strokes one chunk later. The flush is in
`_endPageContent`, so a walk ended by a malformed token or cancellation still
emits what the one-shot walk's `finally` would.

## Measurements

The user's page, recorded through `PdfStreamingCommandWriter` (the worker's
path), deserialized and replayed into a `ui.Canvas` at 2x. Six interleaved
on/off pairs in the debug-JIT `flutter test` engine, with RGBA compared on
the first pair:

| | off | on |
|---|---:|---:|
| commands | 299,136 | 428 |
| buffer | 7.20 MB | 5.41 MB |
| record | 111-200 ms | 95-115 ms |
| deserialize | 47-96 ms | 1-13 ms |
| replay | 97-144 ms | 19-56 ms |
| raster | 200-227 ms | 91-121 ms |
| differing bytes | | 0 |

The UI-isolate work (deserialize plus replay) drops from about 190 ms to about
30 ms, and raster time halves. A plain `fvm dart` VM sweep interprets the page
to a NullDevice in ~120 ms, half of it Flate, and does not change.

Formal render A/B (`benchmark_render_test.dart`, scale 2, repeat 5, three
interleaved runs against a worktree at the parent commit):

| page | before | after |
|---|---:|---:|
| `line-art-scan-1p.pdf` | 473 ms | 244 ms (-48%) |
| the user's page | 460 ms | 242 ms (-47%) |

## Replay: `drawRawPoints` for merged runs (dart_pdf_editor)

`CanvasPdfDevice.strokePath` checks for a hairline path made only of
`moveTo`/`lineTo` pairs, and draws it with
`canvas.drawRawPoints(PointMode.lines, ...)`. This is one call with one
`Float32List`, not one `ui.Path` verb per point; on the web each verb is a
call across the WASM boundary. The array is cached per `PdfPath` in an
`Expando`, the same way as the `ui.Path` cache. An empty array marks a path
that is not pairs, so the walk runs once. Skia's `drawPoints(lines)` is the
same primitive `drawLine` uses, so it is pixel-identical too: the pixel test
still reports 0 differing bytes. Native replay of the merged page drops from
~30 ms (merged `drawPath`) to ~10 ms; the original was ~120 ms.

## Web A/B (real Chrome)

`tool/perf.sh webdiff <parent> open-line-art --iterations 6`, both commits:

| metric | before | after |
|---|---:|---:|
| `openFirstContentMs` (progressive partial) | 716 ms | 656 ms (-8%) |
| agent memory | 398 MB | 102 MB (-74%) |
| build p95 | 64.6 ms | 59.9 ms |
| build p50 | 4.4 ms | 5.6 ms (flagged) |

**The build p50 flag is not a regression.** The scenario records only 8
frames. A per-frame dump (`window.__perfFrames` plus the `[perf]` lines, 3
runs a side) shows that the two builds produce different frame sequences.

Before the change:

- The worker interprets the page in 2.1-2.3 s (build 0.9-1.2 s, replay
  0.85-1.07 s).
- The page lands at ~2.6 s in one frame with 1.6-1.9 s of raster.
- The trace ends at ~4.3 s.

After the change:

- The worker interprets the page in 0.42-0.48 s (build 60-76 ms, replay
  15-24 ms).
- The page lands at ~0.9 s.
- The heaviest frame is 0.39-0.44 s, with a 13-26 ms build.
- The trace ends at ~1.9 s.

The median of eight frames moved because that one heavier-build frame
joined the set. No frame got slower. The progressive partial also shrank from
1,364 commands to 6, because each command is now a merged run.

## Fixture and scenarios

`buildSyntheticLineArtScan` (pdf_test_fixtures, `line_art_scan.dart`) is the
shape, profiled from the private file:

- A3, a `0.12` CTM over a 1.5-unit lattice
- six-digit coordinates and the same frame preamble
- a title block, table, lettering blobs, rings and slanted thick lines; a
  slanted line becomes one short run per column

At the default 800 lines it writes 322k strokes in 11.1 MB of content (the
real page has 299k in 10.4 MB). It is committed as
`test_corpora/dartpdf/line-art-scan-1p.pdf` (1.98 MB, `tool/gen_corpus.sh`)
and measured by:

- `line-art-scan-render` (flutter-render, `tool/perf/scenarios.json`)
- `open-line-art` / `zoom-line-art` (web harness, `app/tool/perf/scenarios.json`)
- the `dartpdf-corpus` VM sweep

The perf counter gate is unchanged: it counts parse and interpret work, not
device commands.

## Not done

- The codec still ships float32 coordinates for every point: 5.4 MB for the
  real page, down from 7.2 MB. A vertical-run encoding (x once, then y pairs)
  would roughly halve that.
- Non-zero thin widths (for example `0.1 w` that rasterizes under a pixel)
  are not merged. Whether Skia treats them as hairlines depends on the replay
  scale, which the interpreter does not know.
- Fills of one-pixel rectangles (the other way scan products write runs)
  are not merged. Opaque same-colour fills are order-independent, but a
  combined path changes edge AA where they abut (see
  `CanvasPdfDevice.batchEmbeddedTextOutlines`).
