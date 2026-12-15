# A resumed OCR job no longer steals focus from the file you launched with

Report (Windows): double-clicking a PDF launched DartPDF, but the app then
switched to "unsaved work" instead of the file that was clicked.

## What it was

Startup restore was already order-safe: recovered unsaved changes and the
stored session join the restored block at the head of the strip and take
focus only when nothing else is open (`DocumentTabs.add(restored: true)`,
see 2026-08-20-os-file-open-tab-order.md). New tests confirm it for
recovered unsaved work in both race orders, and for the Windows shape (path
on the command line *and* answered by `getInitialFiles` after the runner's
500 ms settle).

The leak was the step after restore: `_restoreSession().then(_recoverOcr)`.
An OCR job left unfinished by the last run (an automatic OCR of a scan that
was still running when the app closed) completes on launch, and
`_openOcrResult` opened its result through `_openBytes` - a plain add that
always takes focus. The result is a new, unsaved document, and it arrives
seconds after the clicked file is already on screen.

## Fix

- `DocumentTabs.add(background: true)` (dart_pdf_tabs): append at the end,
  leave the selection alone, focus only an empty strip.
- `EditorScreen._addTab`/`_openBytes` forward `background`; `_openBytes`
  returns the tab it made, so `_openOcrResult` snapshots that tab instead of
  assuming it is `_active` (no longer true for a background tab).
- `_recoverOcr` opens results with `background: true`. OCR the user starts
  in this session still opens its result in front, as before.

## Tests

- `session_restore_test.dart`: *a resumed OCR job opens its result behind
  the clicked file* (fails before the fix), plus the recovered-unsaved-work
  races (macOS push order, Windows launch shape, with and without a stored
  session).
- `document_tabs_test.dart`: background add ordering and empty-strip focus.
