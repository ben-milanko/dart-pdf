# Drawing labels: one paragraph per label

Follow-up to 2026-09-26-substituted-text-cold-paint-649.md, reversing its
item 4 (glyph composition).

A CPU trace of the `zoom-hatch` journey (open, page, four zooms) in Chrome put
substituted text at the top of the UI thread on `plan-set-16p`, and at the top
of everything on `cad-labels-6p`. It was not cache eviction, which was the
first guess: run-cache misses equal the number of distinct labels. Two costs:

- **Composed labels draw one paragraph per character.** Composition saved
  shaping a label once, then multiplied its draw calls by its length in every
  replay after that: previews, tiles, each zoom. On a page of 660 coordinates
  that is about 11,000 `drawParagraph` calls instead of 660.
- **Everything else drew one paragraph per word**, and a drawing's words
  ("D-5591", "4010mm") are as unique as its labels, so the word cache does not
  help.

`_wholeLabel` shapes such a run once, spaces included. Two checks at 0.002 em
decide it: the glyphs' own advances must reproduce every PDF offset (rules out
Tw, `TJ` gaps and mismatched substitutes before shaping anything), and the
shaped width must equal their sum (rules out kerning). Otherwise it is drawn
word by word as before. Only runs that are at least a third digits are tried;
prose repeats words and kerns, so it stays with the word cache. Composition and
its kerning probe are gone from exact placement; single characters still come
from the glyph cache.

## Numbers

Chrome profile build, `zoom-hatch` params, software GL, medians of two runs
with the order swapped between them. No GPU here, so raster figures say how
much work there is, not what a real machine's frame rate is.

| fixture | | paragraphs shaped | main thread busy | raster | worst frame | first page build |
|---|---|---|---|---|---|---|
| cad-labels-6p | before | 15 | 14,781 ms | 10,151 ms | 1,605 ms | 270 ms |
| | after | 3,974 | 5,241 ms | 2,434 ms | 510 ms | 468 ms |
| plan-set-16p | before | 8,048 | 13,915 ms | 6,851 ms | 1,201 ms | 758 ms |
| | after | 4,614 | 13,307 ms | 6,633 ms | 1,204 ms | 771 ms |
| diagram-dense-3p | before | 5,854 | 16,165 ms | 7,727 ms | 2,264 ms | 1,501 ms |
| | after | 3,273 | 14,972 ms | 6,789 ms | 1,732 ms | 1,135 ms |

(diagram-dense "before" is one run.) Text layout itself: plan-set 2,461 ->
1,693 ms, diagram-dense 1,573 -> 1,023 ms.

**The cost:** a page made only of coordinates builds about 0.2 s later on first
view in Chrome (270 -> 468 ms), because it now shapes its labels. Natively it is
about 20 ms a page (flutter_tester: three pages cold 39-51 -> 103-105 ms), with
warm replay halved (14-21 -> 6-7 ms) and raster 39-42 -> 26-33 ms. Resident
memory showed no difference above noise.

Pixels: the first two pages of every `test_corpora` PDF at 1x and 2.7x, with
the bundled faces registered. 517 of 521 renders are byte-identical; the other
four differ in 20-69 of 4 million pixels (subpixel rounding).

## Harness

`app/tool/perf_harness` now depends on `dart_pdf_editor_assets`. Without the
bundled faces it drew unembedded text in a system face that kerns, so
composition never ran and its cost never showed. Text figures from before this
date are not comparable. It also reports `textPainterBuilds` and
`textLayoutMisses`.
