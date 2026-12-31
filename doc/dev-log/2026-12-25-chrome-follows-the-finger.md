# The phone chrome follows the finger

Swiping in and out of full screen felt awkward. Measured on the old code, a
frame at a time with a finger moving 6 px per frame:

- nothing moved for the first 24 px, then the bars left on a 200 ms timer
  that ignored the finger, its speed and any change of mind;
- the header collapses in layout, so its height was added to the scroll. The
  page moved up to 17 px for the finger's 6, and for a few frames after a
  reversal it moved the *opposite* way to the finger;
- a tap in or out of full screen moved the page by the header's height;
- with Select armed the first frame of every pan jumped by the whole pan slop
  (36 px): the overlay's detector uses `DragStartBehavior.down` so a stroke
  starts where the pen landed, and the page pan inherited it.

## What it does now

`design/auto_hide_chrome.dart`:

- While one finger scrolls a vertical layout, `PdfChromeAutoHide.follow` is
  the share of the bars on screen. The header moves 1:1 with the finger and
  the docked toolbar in proportion. Both bars read the one value.
- Lift-off: 300 px/s or more goes the way the finger was going, else the
  nearer end wins. The slide's length is set so its first frame carries the
  finger's speed. Momentum afterwards has no say (`_followed`).
- Wheel, mouse drags and sideways pages keep the 24 px threshold and slide.
- The bars never eat the last of the document: with less scroll left than the
  toolbar's height they stop following, because hiding the toolbar would push
  the page back down against the finger.

## Why the page holds still

The bars still collapse rather than float (nothing is ever under a bar), so
the viewer's top edge moves. `_RenderBarHeight` reports the pixels the slide
added while the bar lays out, and the viewer, laid out after it in the same
frame, corrects its scroll offset by them (`_holdPageThroughHeader`,
`ScrollPosition.correctBy`). It has to be in layout: a ballistic tick in the
same frame sets an absolute offset and would undo a correction made earlier.
`correctBy` leaves a drag or fling running; `jumpTo` would end it.

At the very top there is nothing above the page to uncover, so there it stays
attached to the header and moves with it.

## Gotchas

- `ScrollPosition.correctBy` notifies nobody, hence one `_onScroll` after the
  frame.
- Past the top the viewer's own pan (Select, zoomed) clamps silently, where a
  list reports overscroll. It sends `PdfTopPullNotification` so bars hidden on
  page 1 can be pulled back down.
- Hiding the system bars on Android zeroes the insets, and asking for them
  back returns them some frames later. The bars lay out with the insets they
  had (`_insetsFor`) so the header doesn't change height mid-swipe. The shells
  build their header in a `Builder` under the bar so it reads those.
- The clock goes at 80% and returns at 90%: later, and the header's title
  slides up through it.
- `reduceMotion` / `disableAnimations`: the bars still follow, the slide is
  dropped. `accessibleNavigation` pins them.

Tests: `packages/dart_pdf_editor/test/chrome_follows_finger_test.dart`.
Not tried on a device: how the system bars' own fade looks mid-swipe, and the
frame rate of a relayout per frame on an older phone.
