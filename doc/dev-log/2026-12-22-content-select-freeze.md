# Selecting page content no longer freezes a dense sheet

Selecting an element with the content tool prepares the two page pictures a drag
floats (the page without the element, and the element alone). On a dense sheet
that interpreted the whole page in one go on the UI thread, so every click
stopped the app.

`PdfPageRenderer.renderPictureWithPlan(pacedUntil:)` now pauses every 30 ms, and
stops when its token is cancelled (`PdfInterpreter.drawPageOperationsAsync` takes
a `pause` callback for this). The pictures are the same ones.

Letting frames run in between exposed three things the freeze used to hide, all
handled in `_ensureElementLift`:

- A rebuild while the pair was being prepared started it again. A key now means
  ready or in progress.
- The previous selection's pair stayed in place until the new one landed, so an
  early drag would have floated the wrong drawing. It is dropped at once.
- A quick flick can commit before the pair exists. The pair is finished and then
  held as the move's afterimage, unless the new raster got there first
  (`_lateElementHold`).

Longest stop per click in Chrome (`grab-plan`, new scenario; two runs per build,
order swapped; four clicks each):

| | First click | Later clicks, median |
|---|---|---|
| `diagram-dense-3p` before | 867, 1331 ms | 351, 464 ms |
| after | 440, 437 ms | 138, 104 ms |
| `plan-set-16p` before | 561, 510 ms | 285, 199 ms |
| after | 287, 215 ms | 103, 91 ms |

The rest of the first click is indexing the page's elements, which is still one
step.
