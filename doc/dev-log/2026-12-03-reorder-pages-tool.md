# Reorder pages: reverse, interleave, separate

## What landed

- **`PdfPageArrangement`** (`pdf_document/lib/src/page_arrange.dart`, a part
  of `editor.dart`). Four in-place rearrangements of a set of pages:
  `reverse`, `interleave` (first half woven with the second, one page each),
  `interleaveReversed` (second half taken last-to-first - the duplex scan
  from a single-sided feeder where the stack is flipped for the backs) and
  `separate` (odd positions, then even - the inverse of `interleave`).
  - **In place** is the key semantic: the chosen pages are read in document
    order and written back into the *same* slots in the new sequence; every
    other page stays put. Slots need not be contiguous, so reversing pages
    2, 5 and 9 swaps 2 and 9 and leaves 5 (and everything else) alone.
  - `sequence(list)` is the pure rearrangement (generic, so the dialog's
    preview runs it over page indices); `order(pageCount, indices)` lifts it
    into the full permutation `PdfPageOperations.reorderPages` takes;
    `changes(count)` is exactly when the sequence moves something (reverse
    needs 2 pages, the others 3 - two pages split into one-page halves).
  - Odd counts give the first half the extra page (`ceil(n/2)`), so it both
    starts and ends the woven run.
- **`PdfEditor.arrangePages(indices, arrangement)`** (extension
  `PdfPageArranging`) - returns false and stages nothing for a no-op.
  Bookmarks, links and annotations follow because `reorderPages` only
  re-threads the existing page objects.
- **`PdfEditingController.arrangePages` / `arrangeSelectedPages`**. One
  revision (one undo). The commit clears the page selection on any
  structural edit (`_commit` / `pageStructureChanged`), so - like
  `_moveSelectionTo` - it is put back afterwards when the arranged slots were
  exactly the selection: the slot set is unchanged, so a follow-up
  arrangement needs no re-select. Any other selection is cleared.
- **`showPdfPageArrangeDialog`** (`dart_pdf_editor/lib/src/page_arrange_dialog.dart`,
  exported). Radio list of the four arrangements with one-line hints, a
  selected-pages / all-pages scope toggle when 2+ pages are selected, and a
  live "New order: …" preview of the one-based page numbers (elided past 16).
  Confirm disables, and the preview says so, when the arrangement would
  change nothing. Routed through `pdfPresentDialog` like the resize dialog.
- **Entry points** - all three call `arrangePagesInteractively`
  (`editing_thumbnail_menu.dart`), which drops the result if a revision
  landed while the dialog was open:
  - thumbnail right-click menu: "Reorder pages…" (`pdf-thumbnail-menu-arrange`)
    in the page-shape group, dimmed on a one-page document;
  - the strip/grid selection bar: a swap icon
    (`pdf-thumbnail-arrange-selected`) when 2+ pages are selected;
  - the strip's page-actions menu: "Reorder pages…"
    (`pdf-thumbnail-arrange-pages`), whole document unless a selection exists.
- 15 new strings (`thumbArrangePages`, `pageArrange*`) in all 23 editor ARBs.

## Gotchas

- `page_arrange_dialog.dart` was hand-added to
  `tool/design_imports_baseline.json` (it is a Material `AlertDialog`, the
  same shape and precedent as `page_resize_dialog.dart` in #1342).
- `tool/sync_english_locales.dart --write` also reorders two unrelated keys
  in `app/lib/l10n/app_en_{AU,GB}.arb`; that drift is not this change's, so
  it was reverted rather than committed.

## Tests

- `pdf_document/test/page_arrange_test.dart` - sequences, inverse pairs,
  `changes()` agreement with `sequence()`, scattered slots, editor no-op.
- `dart_pdf_editor/test/editing_page_arrange_test.dart` - controller
  (selection survives, one undo, refused no-op) and the dialog from the
  context menu, the selection bar, scope switching and the disabled confirm.
