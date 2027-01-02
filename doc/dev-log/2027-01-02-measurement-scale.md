# Measurement scales belong to drawings

Two controllers shared preferences. Calibrating a 72-point line to 100 inches
in one made the other report 100 inches before it had a scale. The only
callers of the viewport adoption and persistence helpers were in a test.

The controller reads the target page's /VP /Measure on demand. A uniform
drawing takes one calibration across its pages in one incremental revision.
When pages differ, including missing viewports, only the target page changes.
Save, undo, redo and recovered revisions therefore carry the scale. Existing
annotations retain their own /Measure. Takeoff groups use their caption
format, and the panel separates grand totals by unit.

A signature changes the storage choice. Even an incremental viewport edit
would leave the signed revision behind the current one. Keep the override
in local preferences keyed by the first signature's digest and the page's
indirect reference. This follows the page through reordering and avoids
hashing a large drawing. It stays on this device and outside PDF undo.

For package hosts, set the controller's measurementScale or call
setMeasurementScale(pageIndex, scale). The old preferences property supplies
only the dialog suggestion. The no-index controller accessors use page zero.
Commands and the toolbar follow the viewer's current page. Gestures resolve
the page under the pointer, including when a tool stays armed after undo.
