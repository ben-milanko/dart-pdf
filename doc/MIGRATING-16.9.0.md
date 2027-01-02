# Migrating from DartPDF 16.8.0 to 16.9.0

Update the eight lockstep packages together. If you use measurement tools,
review [drawing scales](#drawing-scales) before upgrading.

## Implementations and mocks

If you use `implements`, add the following members to your implementations.
Regenerate mocks and run `dart analyze` to check for missing members.

| Class | New member |
| --- | --- |
| `PdfMatrix` | `PdfMatrix preConcatValues(double a, double b, double c, double d, double e, double f)` |
| `CosSerializer` | `int get length` |
| `PdfScrollbar` | `(double, double, double)? Function()? get measure` |
| `PdfScrollbar` | `Listenable? get geometryChanges` |

In `pdf_cos`, `preConcatValues` returns the equivalent of
`PdfMatrix(a, b, c, d, e, f).concat(this)`. Count both the bytes in the
output sink and any bytes still buffered in `CosSerializer.length`.

In `dart_pdf_editor`, the `PdfScrollbar` constructor also accepts `measure`
and `geometryChanges` as optional named arguments. Both default to `null`.
Keep them null to use the existing scroll and transform measurements.
For custom measurements, return the offset, content length and visible
length in list coordinates, or null until those values are available.
Use `geometryChanges` to notify the scrollbar when the measurements change.

## Zoomed scrolling

`PdfViewer` now limits scrolling and scrollbar travel to the displayed
pages. If your tests scroll into empty space around short or mixed-size
pages, check the page edges instead.

## Drawing scales

`PdfEditingPreferences.measurementScale` now supplies only the scale dialog's
suggestion. To calibrate a page, use the editing controller with a zero-based
page index.

```dart
controller.setMeasurementScale(pageIndex, scale);
final current = controller.measurementScaleFor(pageIndex);
```

`controller.measurementScale` reads and writes page zero.
`hasMeasurementScale` and `adoptDocumentScale()` only report whether that
page has a scale. Remove calls to `persistScaleToDocument`. It is deprecated
and does nothing. On editable unsigned documents, calibration is an undoable
edit saved with the PDF. On signed PDFs and encrypted PDFs that disallow
modification, overrides stay in local preferences outside PDF undo.

Pass `allUnscaled: true` to `setMeasurementScale(pageIndex, scale)` to fill
only pages without an embedded or local scale. This skips even the target
page if it already has a scale. Pass `null` for a single page to clear its
override. Existing measurements keep their own scales.

### Controller overrides and custom dialogs

- Add optional named `int pageIndex = 0` to overrides of `calibrateScale`,
  `measuredDistance`, `measuredPerimeter`, `measuredArea`, `measuredVolume`,
  `measuredAngle`, `measuredSlope` and `measuredArc`. For `measuredNetArea`,
  add `pageIndex` as the third positional argument after `holes`, defaulting
  to zero.
- Add optional named `bool allUnscaled = false` to `calibrateScale` overrides.
  `beginCalibration` accepts the same argument. `calibrateAllUnscaled` reports
  the current reference-line scope.
  Implementations of `PdfEditingPreferences` also need `localPageScale` and
  `setLocalPageScale`.
- Forward `pageIndex` and `onScopeChanged` from `PdfMeasurementScaleRequest`
  to `showPdfScaleDialog` or `PdfScaleDialog`. Start with this page and
  report `true` for all unscaled pages. Forward `pageIndex` and `allUnscaled`
  from `PdfMeasurementInputRequest` to `showPdfCalibrationLengthDialog`.
- Custom `DartPdfEditorLocalizations` implementations need two `String`
  getters, `measThisPage` (“This page”) and `measAllUnscaled` (“All pages
  without a scale”). Regenerate localizations and mocks as needed.

### Page viewports and totals

In `pdf_document`, `PdfEditor.addMeasurement` uses an explicit `measure`
first, then `pdfPageMeasureForEditing(page)`, then the editor default.
Call `PdfEditor.setMeasurementScale` explicitly if you need that default.
`setPageMeasurementScale` and `clearPageMeasurementScale` replace or remove
only DartPDF's marked calibration, preserving other viewports.

`PdfPage.measure` still reads the first available measure. For editing,
an explicit DartPDF calibration wins. Otherwise, conflicting rectilinear
viewport scales return null from `pdfPageMeasureForEditing`. The stock editor
asks for a page scale and skips the sheet during bulk calibration.

`PdfMeasurementScale.fromMeasure` recognizes mm, cm and in in DartPDF ratio
labels and falls back to inches. `PdfTakeoffGroup` accepts an optional
`measure` for formatting. For mixed units, group length and area totals by
unit as `PdfTakeoffPanel` does.
