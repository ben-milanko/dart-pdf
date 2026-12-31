# Migrating from DartPDF 16.6.0 to 16.8.0

Update the eight lockstep packages together. Existing calls need no new arguments.
Check custom localizations, exhaustive switches, overrides and mocks.

## Custom localizations

The shipped translations already cover the new strings. If you implement
`DartPdfEditorLocalizations` directly or extend it without inheriting a
translation, add 70 `String` getters and 10 methods returning `String`.
Use the [English template](../packages/dart_pdf_editor/lib/l10n/dart_pdf_editor_en.arb)
for messages and placeholders. If you use ARB, update your files and rerun the generator.

**Drawing comparison** (22)

`compareAdded`, `compareAlignAllPages`, `compareAlignAutomatic`,
`compareAlignDetail(double scale, double distance)`, `compareAllHidden`,
`compareChangeList`, `compareChanged`, `compareComparing`,
`compareFailedPage(int page)`, `compareLineUp`, `compareMoveLeft`,
`compareMoveRight`, `comparePageAdded(int page)`,
`comparePageOnlyBefore(int page)`, `comparePageRemoved(int page)`,
`comparePickNew(int number)`, `comparePickOld(int number)`,
`comparePickPoints`, `comparePointsDoNotFit`, `compareRemoved`, `compareSwap`,
`compareUnchanged`.

**Markups list** (25)

`markupsComment`, `markupsCount(int shown, int total)`, `markupsCreated`,
`markupsCurrentPage`, `markupsEmpty`, `markupsExport`,
`markupsExportAll(int count)`, `markupsExportShown(int count)`,
`markupsLocked`, `markupsMeasurement`, `markupsModified`, `markupsNoMatches`,
`markupsPageLabel`, `markupsReading`, `markupsReplies`, `markupsSearchHint`,
`markupsSetStatus`, `markupsSort`, `markupsSortAscending`,
`markupsSortDescending`, `markupsStatus`, `markupsSubject`, `markupsTitle`,
`markupsUnit`, `markupsValue`.

**Toolbar layout** (33)

`tbBarGrip`, `tbCustomizeToolbars`, `tbCustomizeToolbarsHint`, `tbDockBottom`,
`tbDockLeft`, `tbDockRight`, `tbDockTop`, `tbDockWithMainToolbar`,
`tbFloatingToolbar`, `tbFloatingToolbars`, `tbFloatingToolbarsHint`,
`tbMainInHeader`, `tbMainInHeaderHint`, `tbMoveEarlier`, `tbMoveLater`,
`tbPackToolbars`, `tbPackToolbarsHint`, `tbPropertiesHint`,
`tbSeparateStyleBar`, `tbShowToolbarNames`, `tbShowToolbarNamesHint`,
`tbStyleInToolBars`, `tbToolbarDocked`, `tbToolbarFloating`,
`tbToolbarLayout`, `tbToolbarLayoutMain`, `tbToolbarLayoutPropertiesHint`,
`tbToolbarLayoutReset`, `tbToolbarLayoutStyle`, `tbToolbarLayoutStyleHint`,
`tbToolbarLayoutToolBars`, `tbToolbarLayoutToolBarsHint`, `tbToolbarMode`.

## Exhaustive switches

- Handle `PdfDiffStyle.layers` for a diff with separate change channels.
  Use `PdfPixelDiff.toImage()` for the usual before/after colours.
- Handle `PdfDockablePanel.markups` for the markups list. To hide the
  feature in the stock editor, set `PdfEditorFeatures(markupsList: false)`.
  The switch still needs a case even if the feature is disabled.

## Overrides and mocks

Add the following optional named parameters to overrides and forward them
when delegating to the SDK.

| Method | New parameter |
| --- | --- |
| `PdfEditorThemeData.copyWith` | `Color? iconSecondaryAccent` |
| `PdfAnnotationSnapshotClipboard.set` | `List<PdfDiscussionSnapshot> discussions = const []` |
| `PdfRetainedScene.replay` | `double? devicePixelRatio` |
| `PdfInterpreter.drawPageOperationsAsync` in `pdf_graphics` | `Future<void>? Function()? pause` |

Import `PdfDiscussionSnapshot` from `package:pdf_document/pdf_document.dart`.
Regenerate mocks and run `dart analyze` on hand-written implementations.
Dart's `implements` requires new concrete members too. For example,
`implements PdfRenderWorker` needs `supportsRegionRaster` and
`rasterizeRegion`. Return `false` and a future completing with `null` if
unsupported. Subclasses inherit these defaults. In `pdf_cos`, check
`CcittDecoder`, `CosDocument` and `CosSerializer` implementations against
the [16.7 changes](../packages/pdf_cos/CHANGELOG.md#1670). Add
`CosDocument.withDecodedStreams` and the serializer members `buffered`,
`flush`, `writeByte` and `writeText`. In `pdf_graphics`, add `PdfImageDecodeCache.contains`.

## Defaults to check

- The desktop toolbar now starts at the top. Saved placements still win.
  To restore the old placement, set `toolbarDock` to `PdfPanelDock.bottom`
  after `PdfEditingPreferences.ready`.
- `PdfComparisonView` now finds drawing changes progressively. Wait for
  `isPairingSettled` before retaining pair indices and check `isComplete`
  and `failedPairs` before reporting no differences. For text and structure
  alone, use `PdfComparisonController.build()` or set `compareDrawings: false`
  with `buildPaced()`.
- `PdfComparisonController.pixelDiff` now aligns drawings automatically
  unless manually aligned, tolerates a one-pixel edge shift and returns
  layers. Call `PdfPageComparison.comparePages` directly for unaligned,
  zero-tolerance edges. Its new `maxPixels` limit defaults to `24 << 20`.
  Use the returned `PdfPageDiff.pixelRatio` for coordinates on large pages.
