# Zoom-aware creation thresholds (small shapes at high zoom)

**Symptom:** deep in (say 20x), dragging out a small rectangle/ellipse, line,
text box, stamp, redaction, link… placed nothing, and closely spaced polygon
clicks collapsed into one vertex.

**Cause:** the editing overlay lives *inside* the viewer's zoom transform, so
its view space is pre-zoom. The "this drag was really a click" tests were raw
view-space constants - `_isClick` (box side < 4), `_isSegmentClick`
(length < 4) in `editing_tool_behavior.dart`, the callout aim (8), and the
poly vertex dedupe (2) in `editing_overlay.dart`. On screen those grow with the
zoom: at 20x a shape had to be 80 px a side before it counted, which is exactly
the small shape deep zoom exists to draw.

**Fix:** the thresholds are now screen-pixel constants scaled by `1 / zoom`,
the same pattern `_dragClickSlop` already used for selection drags:

- `PdfToolHost.chromeScale` (internal interface) exposes the overlay's
  `_chromeScale`; `_isClick(host, box)` / `_isSegmentClick(host, …)` multiply
  `pdfRegionClickSlop` (4 px) by it; the cloud callout uses
  `pdfCalloutAimSlop` (8 px).
- The overlay's callout preview (`_calloutPlacementRect`, `_calloutBoxPreview`)
  uses `_calloutAimSlop`, so preview and commit agree.
- Poly vertex dedupe / simplification / hover edge use `_polyVertexSlop`
  (2 px on screen); the poly double-tap pairing scales `kDoubleTapSlop` (which
  Flutter defines in screen space) the same way.
- The live style/measure readouts' "has it moved" checks scale too.

Tests: `editing_chrome_test.dart` "drawing small shapes deep in" (real
`PdfViewer` at 20x fit-width: a 30 px rectangle drag, polygon clicks 30 px
apart - both failed before) and `editing_tool_lifecycle_test.dart` (the
behaviour-level thresholds against a host with `chromeScale = 1/20`).

Any new gesture threshold in the overlay or a tool behaviour should be a
screen constant times `_chromeScale` / `host.chromeScale`, never a bare
view-space number.
