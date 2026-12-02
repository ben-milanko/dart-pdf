# Eyedropper tap no longer hides the app chrome

Report: "the colour picker is not working, clicking with it minimises the
app". On a phone (compact layout, `PdfReaderFeatures.autoHideChrome`), a
tap with the eyedropper armed sampled the colour - and then the header and
docked toolbar slid away and the status bar went with them, so the app
looked like it had collapsed to a bare page.

## Cause

Two handlers see the same press:

- The editing overlay's raw `Listener` commits the sample on pointer-up
  (`_onPointerUp` → `finishColorPick`), which disarms the eyedropper.
- The viewer's own `GestureDetector.onTapUp` (`_onTapUp`). For touch and
  stylus the viewer also has a `DoubleTapGestureRecognizer`, so the single
  tap is held in the arena until `kDoubleTapTimeout` (~300 ms) passes.

By the time `_onTapUp` ran, the sample had already landed and
`editing.isPickingColor` read **false**, so the "empty page tap while
reading" branch called `onPlainTap` - which `PdfEditorView` wires to
`_chrome.toggle` when auto-hide is on. The `!editing.isPickingColor`
guards in `_onTapUp` were checking the state at the wrong moment: after
the press, not at its start. (Mouse clicks were unaffected - no double-tap
recognizer, and the mouse is excluded from `onPlainTap` anyway.)

## Fix

`PdfViewer._onPointerDown` now seeds `_suppressTap` from
`editing.isPickingColor`: a press that *starts* with the eyedropper armed
belongs to the eyedropper, so the viewer's late tap for that press is
swallowed. `_suppressTap` was already the "a raw-pointer gesture consumed
this press" flag and is reset on every pointer down, so it cannot leak into
the next tap. This also stops an eyedropper tap from following a link or
clearing a text selection under the pointer.

Test: `auto_hide_chrome_test.dart` - "an eyedropper tap samples without
toggling the chrome" (fails without the fix: header hidden after the
sample).
