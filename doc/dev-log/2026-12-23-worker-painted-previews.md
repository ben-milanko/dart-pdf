# Worker-painted rasters on a real GPU, and previews painted there too

Follows 2026-12-22-worker-painted-rasters.md, which left "no GPU here" open.
`PdfPageView.webWorkerRaster` is still off by default.

## On a GPU

M1 Pro, Chrome 159 (ANGLE Metal), headless, device pixel ratio 2, profile build
of `cffea55`, `workerRaster` off and on, three runs each, order alternated.
Blocked time is the sum of the browser's long tasks (over 50 ms) from one second
after navigation.

| | page 1 ready, ms | blocked time, ms |
| --- | --- | --- |
| diagram-dense-3p, zoom | 618-662 -> 375-382 | 1165-1255 -> 373-427 |
| dashed-linework-4p, zoom | 349-373 -> 253-289 | 1415-1447 -> 201-209 |
| plan-set-16p, zoom | 412-425 -> 246-252 | 897-1090 -> 697-767 |
| plan-set-16p, wheel | 415-430 -> 246-261 | 1099-1276 -> 841-889 |

No raster failed or was declined. `hatch-sections-4p`, `cad-labels-6p` and
`text-report-40p` never ask for a worker raster (they are shown as live
pictures), and did not change. In one of three dashed runs a single frame during
opening took 350 ms with the switch on; not explained. How the pages look on the
GPU was not compared.

## The freeze that was left

On `diagram-dense-3p` the longest freeze got *worse* with the switch on: 177 ->
373-386 ms. The log puts it on `prerender page=2`: 285-298 ms for the 200 px
preview of a neighbouring page, then about 52 ms each for the 400 and 800 px
ones. The page view had moved to the worker but the preview warm had not. It
still fetched the neighbour's commands and painted them on the UI thread.

`PdfPagePreviewCache.renderPreview` now asks the worker for each size first, and
takes the old path when the worker declines (asked once per warm). It covers the
image-complete warms only. The vector-first previews of a fast scroll keep their
own path: they stop after 2,000 operations.

Software GL, switch on in both builds, two runs each, order swapped,
`zoom-hatch` on `dashed-linework-4p`:

| | before | after |
| --- | --- | --- |
| longest freeze after opening | 445, 446 ms | 247, 249 ms |
| freezes over 100 ms | 4, 6 | 1, 1 |

The warm that froze `diagram-dense-3p` on the Mac never started in software,
even with a 5 s dwell, so that file is not re-measured. Nor is the new code
measured on a GPU yet.
