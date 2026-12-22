# Zooming back to a view shows its cached tiles

A zoom settle always rasterized the exact visible region first, then filled the
tile pyramid beneath it, so that nobody watches tiles arrive one by one. That
also happened when every tile of the view was already cached, which is the
ordinary way of reading a drawing: zoom in, zoom out for context, zoom back in.
Two things stood in the way:

- `_updateDetail` never looked at the store while `_awaitingExactDetailPaint`
  was set. `_reuseCompleteTiles` now does: if `PdfTileStore.hasCompleteView`
  says the whole view is there, the tiles are the view.
- Zooming out to where the page raster is sharp enough dropped the page's
  tiles. They are keyed by the content they show and bounded by the store's
  budget, so a zoom-only drop now keeps them (`_dropDetail(keepTiles:)`).

A view with even one tile missing still gets the exact patch, and an edit
changes the tile identity, so old tiles are never found for it.

Chrome, profile build, software GL, `zoom-hatch` with `zoomDwell=2500` (each
zoom level is looked at for 2.5 s), two runs per setting with the order swapped:

| | Sharp after zooming back | UI thread busy |
|---|---|---|
| dashed-linework-4p | 139-311 ms -> next frame | 18.7 -> 14.6 s |
| diagram-dense-3p | 169-190 ms -> next frame | 20.6 -> 16.6 s |
| plan-set-16p | 88-122 ms -> next frame | 13.8 -> 14.2 s (level) |

One of the twelve return zooms missed because its tiles were not finished yet.
With the harness's old 0.6 s per level most of them miss, and the figures are
level. Retained tiles cost no extra budget, but they now occupy it after a zoom
out, up to the store's existing limit.

`PdfPageView.reuseTilesAfterZoom` (harness: `reuseTiles=0`) switches it off.
