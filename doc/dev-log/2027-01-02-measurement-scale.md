# Measurement scales belong to drawings

Two controllers shared preferences. Calibrating a 72-point line to 100 inches
in one made the other report 100 inches before it had a scale. The only
callers of the viewport adoption and persistence helpers were in a test.

A sheet can contain a plan and details at different scales. PdfPage.measure
keeps returning the first viewport measure for existing readers. For edits,
pdfPageMeasureForEditing uses an explicit DartPDF calibration first. Otherwise
the rectilinear viewports must agree on units and conversion factors. A
conflict prompts for a page scale and excludes the sheet from bulk calibration.
Per-viewport scales are not yet applied separately according to where the
measurement is drawn.

“This page” is the default. “All pages without a scale” collects unscaled
pages before editing, then applies the calibration in one revision. The
same choice follows a reference-line gesture until the user leaves the tool.
A dedicated /DartPdfCalibration marker lets recalibration replace its own
viewport while preserving regional, geospatial and unrelated viewports.
Save, undo, redo and recovered revisions therefore carry the scale. Existing
annotations retain their own /Measure. Takeoff groups use their caption
format, and the panel separates grand totals by unit.

A signature changes the storage choice. Even an incremental viewport edit
would leave the signed revision behind the current one. Keep the override
in local preferences keyed by the first signature's digest and the page's
indirect reference. This follows the page through reordering and avoids
hashing a large drawing. When encryption permissions restrict page edits,
the document's permanent ID and page reference serve the same purpose.
These preferences stay on this device and outside PDF undo.

For package hosts, set the controller's measurementScale or call
setMeasurementScale(pageIndex, scale). The old preferences property supplies
only the dialog suggestion. The old persistScaleToDocument call is redundant.
The no-index controller accessors use page zero.
Commands and the toolbar follow the viewer's current page. Gestures resolve
the page under the pointer, including when a tool stays armed after undo.

The side-dock test caught the scale label widening the Measure strip to
170.25 px. Capture the dock orientation while building the strip, before
the page listener runs and the temporary dock has been restored. The side
strip keeps its icon and shows the current page’s scale in the tooltip.

## Review captures

The same second drawing after calibrating the first to 1:100, using the
stock editor widgets and a generated two-page fixture.

| Width | Before | Default | Scope menu | Reference line |
| --- | --- | --- | --- | --- |
| 1400 px | [before](../measurement-scale/scale-before-1400.png) | [after](../measurement-scale/scale-after-1400.png) | [scope](../measurement-scale/scale-scope-1400.png) | [calibrate](../measurement-scale/scale-calibrate-1400.png) |
| 390 px | [before](../measurement-scale/scale-before-390.png) | [after](../measurement-scale/scale-after-390.png) | [scope](../measurement-scale/scale-scope-390.png) | [calibrate](../measurement-scale/scale-calibrate-390.png) |
