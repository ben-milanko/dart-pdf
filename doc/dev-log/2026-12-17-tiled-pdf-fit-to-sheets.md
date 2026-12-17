# Tiled PDF export: fit to a number of sheets

The Export tiled PDF dialog (`app/lib/tiled_pdf_export.dart`) only took a
scale %, so "put this drawing on four A3 sheets" meant guessing percentages
until the live sheet count came out right. It now has a **Size** choice:
*Set a scale* (the old behaviour, still the default at 100%) or *Fit to a
number of sheets*, which takes a sheet count and works out the scale.

## Library (`dart_pdf_printing/lib/src/plot_tiles.dart`)

- `PlotTileSettings.sheets` (int?, 1..`maxPlotTilePages`): when set, `scale`
  is ignored and `planPlotTiles` picks the largest scale that fits the plot
  on at most that many sheets.
- `PlotTileSettings.landscape` is now `bool?`. Null means "choose for me":
  with `sheets` it takes the orientation that prints the plot larger; in
  scale mode the one that needs fewer sheets. Ties go to landscape (the old
  default), which the default `true` still gives.
- `PlotTilePlan.scale` / `.landscape` report the resolved values, and
  `_placement` reads the plan's scale, not the settings'.
- `_fitScale` tries every `columns x rows` grid with `columns * rows <=
  sheets`. A grid of `n` sheets covers `n * usable - (n - 1) * overlap`
  along an axis. Then `_tileCount` works the real grid back out from that
  scale, so a budget the plot doesn't need goes unspent. For example, a
  square on 3 A3 sheets comes out as 1x2, not 1x3.
- The fitted scale is shaved by `1e-9` relative. Without that, an exact fit
  could round an ulp over the covered extent, and `ceil` would add a row or
  column of blank paper.
- With the orientation left open, a refusal from one orientation (too many
  sheets) falls through to the other. If both fail, the last refusal is
  rethrown.

## Dialog

- The orientation dropdown gained *Best fit* (a private `_Orientation`
  enum, not `bool?`: `PdfDropdown`'s menu returns null for "dismissed", so a
  null item value can never be picked). Best fit is now the default in both
  modes, so a letter page at 100% now asks for 1 A3 sheet, not 2 landscape.
- The summary line is now `tiledPdfLayout`, "Sheets: 4 (2 across × 2 down)
  at 252%", in both modes. It replaces `tiledPdfSheets`, and the scale is
  formatted with the locale's `NumberFormat` (at most one decimal).
- The dialog returns the unresolved settings, and the isolate re-plans them
  with the same pure code, so the export matches the summary.

Tests: `print_composer_test.dart` ("plot tiles fit the largest print onto a
sheet budget", "automatic orientation in scale mode needs the fewest
sheets", and extra rejects) and `app/test/tiled_pdf_export_test.dart` (fit
mode end to end).

## Layout preview

The dialog also previews the layout: `TiledPdfPreview` in
`app/lib/tiled_pdf_export.dart` draws the page at the plan's scale, with
each sheet's printable area outlined and numbered in print order (numbers
are left off above 60 sheets). The overlap bands are shaded, and paper the
plot leaves blank is grey. Invalid settings show the page without a grid.

- Geometry comes from `PlotTilePlan.plotWidth`/`plotHeight`/`overlap` and
  `sheetOffset(row, column)`, the same arithmetic as `_placement` in
  assembled-poster coordinates. The print_composer test checks the two
  against each other on every sheet of a real export.
- The page is rendered **once** per dialog, at most 1200 px on its long
  side or 4 MP. Off the web it is recorded on a throwaway
  `PdfRenderWorker.startUncached`, as print preview does, and rasterised
  here. Changing a setting only repaints the overlay.
  `TiledPdfPreview.debugRenderWorkerEnabled` is turned off in
  `app/test/flutter_test_config.dart`, like the print preview's flag.
- The box's height follows the layout's aspect, up to 220pt, through
  `ConstrainedBox` + `AspectRatio`. Don't use a `LayoutBuilder` there:
  `AlertDialog` measures its content with `IntrinsicWidth`, and
  `LayoutBuilder` throws on intrinsics.
