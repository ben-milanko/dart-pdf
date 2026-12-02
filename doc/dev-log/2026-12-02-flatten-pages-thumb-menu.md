# Flatten selected pages from the thumbnail menu; menu split out

## What landed

- **`PdfEditor.flattenPages(pages)`** (`pdf_document/lib/src/form_admin.dart`,
  on `PdfFormAdmin` because it needs the form helpers). Bakes every paintable
  annotation on the given pages - markup and form widgets alike - into page
  content, and leaves every other page alone. Out-of-range indices are
  ignored.
  - Form fields: a field whose widgets are **all** on the target pages is
    removed (as `flattenForm` removes it). A field that **also** shows on
    another page (a name repeated in each page's header, a radio group across
    pages) stays interactive there: only its target-page widgets are
    flattened and detached from the page /Annots and the field's /Kids
    (`_detachWidgetsOn`). Widget pages are read **before** flattening,
    because flattening takes widgets off /Annots and `widgetPageIndex` falls
    back to scanning /Annots.
  - Missing widget appearances are generated first
    (`_prepareFieldForFlatten`), same as `flattenForm`.
  - XFA is removed whenever any widget was touched - otherwise an XFA-aware
    viewer would re-draw the field over the baked appearance.
- **`PdfEditingController.flattenPages` / `flattenSelectedPages` /
  `canFlattenPages`**. One revision (one undo). The page selection is kept
  (indices don't shift); the slot-based annotation selection is cleared
  because annotations were removed from under it (restored if nothing
  changed, like `flattenSelectedAnnotations`).
- **Thumbnail context menu**: a "Flatten page / Flatten N pages" row
  (`pdf-thumbnail-menu-flatten`, `thumbFlattenPages` in all 23 ARBs),
  dimmed when `canFlattenPages` is false.

## Menu split out

The right-click menu moved out of `editing_thumbnails.dart` into
`editing_thumbnail_menu.dart` (`showPageTileMenu`, `jumpToInsertedPage`,
`densePopupMenuHeight`/`densePopupTextStyle` shared with the strip's header
actions button). The file is not exported from the barrel. It imports
material_ui (Icons, Theme), so it is in the design-import baseline - code
moved out of a file that was already listed, not new Material coupling.

The menu now comes in divider-separated groups: page shape (rotate, resize,
flatten) | clipboard (duplicate, copy, cut, paste) | insert | host entries +
Export | Delete. Empty groups leave no stray divider (a read-only strip with
just host entries still shows a single group). Row keys are unchanged.

## Tests

- `pdf_document/test/form_admin_test.dart`: `flattenPages` bakes only the
  given pages, keeps a cross-page radio group interactive on the other page,
  removes single-page fields; no-op on a page with nothing to flatten.
- `dart_pdf_editor/test/editing_page_ops_test.dart`: menu flattens a
  2-page selection in one undo, dims on an empty page; divider grouping.
