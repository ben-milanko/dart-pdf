# Pan-ahead tiles are paced while the exact patch covers the view

After a zoom settles the page paints one exact patch over the viewport, then
hands over to the tile pyramid so the next pan has tiles waiting. The pyramid
did not know the patch was there: tiles inside the viewport counted as visible
misses and went out as one eight-tile slab. On `diagram-dense-3p` that slab held
a frame for 400-600 ms, about 100 ms after the sharp pixels had landed and just
when a pan would start.

`_detailPatchSuffices` recognises that state (patch current, at least as sharp
as the zoom asks, covering the whole visible slice, and no sharper
region-decoded image scene pending) and `tileHeadroomMaxNewTilesPerPaint` then
admits two tiles a paint. Without a covering patch, admission is unchanged.

Chrome profile build, `zoom-hatch` params, software GL, four runs each with the
order swapped every run. Frames after the first page was ready, mean per run:

| fixture | admission | frames >200 ms | second-worst frame | frames >50 ms | busy, whole run |
|---|---|---|---|---|---|
| diagram-dense-3p | slab | 7 | 652 ms | 27 | 11.5 s |
| | two a paint | 3 | 223 ms | 38 | 11.8 s |
| plan-set-16p | slab | 8 | 343 ms | 40 | 10.5 s |
| | two a paint | 5 | 309 ms | 50 | 10.8 s |

It moves work, it does not remove it: long stalls become more mid-length frames
and the total rises 2-3%. One tile a paint was tried too: little shorter at the
top, with more frames over 50 ms again.

## Tried and dropped

- **Letting a frame out between the page raster and the sharp patch.** On web
  `Picture.toImage` is synchronous, so replay, page raster and patch run as one
  ~1 s block when a dense page is entered zoomed. Yielding before the patch took
  that frame from 1,200 to 1,066 ms (three runs) and changed nothing else.
- **Avoiding the readback.** CanvasKit's `toImage` and `toImageSync` are the
  same code and both read the pixels back to the CPU, so every raster on the web
  UI thread pays it. The only levers are fewer rasters, or rasterizing off the
  UI thread.
