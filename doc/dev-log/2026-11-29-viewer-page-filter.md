# Viewer page filter (`PdfViewerController.visiblePages`)

A host can now lay out a subset of a document's pages:
`viewerController.visiblePages = {1, 4, 6}` (null shows every page). Trax uses
it to apply its page register filter (audited/unaudited, stamped, marked, open
actions, ...) to the document view itself instead of only to a list.

## Design

- **The set lives on the controller, not a widget parameter.** `PdfReader`,
  `PdfEditorView`, the thumbnail strip and the grid all already share a
  `PdfViewerController`, and hosts swap between the reader and the editor
  with the same controller, so the filter survives that swap with no plumbing
  through three widgets' feature flags. The setter copies the set into an
  unmodifiable one, so identity is the change signal everywhere downstream.
- **Indices are never renumbered.** Page 7 stays index 6 and label "7";
  annotations, search results, `currentPage`, `pageCount` and the page field
  keep their meaning. Only layout and navigation see the filter.
- **Display positions on top of the existing slot model.** The viewer already
  walked *slots* (one per page, or one per spread in a facing layout) for every
  main-axis computation. The slot helpers now walk display positions
  `0 … _shownCount` and map each to its page (`_pageAtPosition`). A hidden page
  simply has no slot. Loops that went `for i = _slotFirstPage(slot); i <=
  _slotLastPage(slot); i++` now go over `_slotFirstPosition`/
  `_slotLastPosition`, because under a filter a spread's two pages need not be
  consecutive (that loop would have walked the hidden pages between them).
- `_resolveShown()` caches the position tables keyed on the set's identity and
  the page count, so every lookup costs two identity checks in the common case.
  A set that names no page of the document, or all of them, resolves to "no
  filter": a blank viewer is never the right way to show an empty filter
  result; the host presents that.
- **Hidden pages resolve to a neighbour.** `_positionOf(hidden)` is the first
  shown page after it (the last shown page when none follows), so
  `jumpToPage`, links/destinations, saved viewports and `showRect`/`revealRect`
  (search hits) on a hidden page land on that neighbour. `_visibleFractionOf`
  returns null for a hidden page (no viewport indicator), the outline's
  scrollbar ticks skip hidden destinations, and the background host's
  `nearViewport` refuses hidden pages so they are never warmed.
- **Next/previous** step over slots whenever a filter is active, even in a
  continuous layout (`_steppedPage`), instead of `current ± 1`.
- **Changing the filter keeps the reading position.** The setter captures the
  viewport under the old layout before swapping the set, then the viewer
  rebuilds and restores it post-frame on `_nearestShown(anchor.page)`, and
  re-measures the current page explicitly (a restore that does not move the
  scroll offset fires no scroll listener). The rebuild defers past the frame
  when the host sets the filter during a build.
- `continuous(slot)` takes the slot, not the page: its leading spacing is
  keyed on `slot == 0`, and keying it on `page == 0` would have put a gap above
  the first shown page and drifted every offset by one spacing.

## Thumbnails

- `PdfThumbnailSidebar` keeps one `ReorderableListView` item per document page
  (indices stay the document's, so selection, drops and menus are unchanged)
  and builds hidden pages as zero-size keyed items. Under a filter the strip
  drops spread pairing (pairs would have holes), and **drag reordering is off**:
  a drop between two shown pages cannot say where among the hidden pages the
  page belongs. Page menus (rotate, delete, insert, export) still work.
- `PdfThumbnailView` (the grid) omits hidden cells and passes
  `_GridPageCell.reorderable: false`. It now listens to the viewer controller,
  but only rebuilds when the filter's identity changes.
- Arrow keys in both panels step over hidden pages (`_steppedShownPage`).
- `PdfViewerController.hasPageFilter` / `isPageVisible(i)` are the cheap checks
  the panels use; both answer without an attached viewer too.

## Not done

- Search still finds matches on hidden pages; navigating to one lands on its
  neighbour. A host that wants search confined to the filter can filter the
  results it shows.
- A structural edit does not remap the set (indices are the current order);
  the host re-applies its filter, as Trax does from its page register store.
- The reflow view ignores the filter.

Tests: `test/pdf_visible_pages_test.dart`.
