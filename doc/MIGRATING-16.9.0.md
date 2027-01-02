# Migrating from DartPDF 16.8.0 to 16.9.0

Update the eight lockstep packages together. Existing calls need no new
arguments. Subclasses inherit the new members.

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
