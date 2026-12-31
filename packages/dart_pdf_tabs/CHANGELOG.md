## 0.2.0

- Add `DocumentTabIconTheme` to customise icons across the tab strip, compact button and overview.

## 0.1.2

- Add an example and shorten the package description.

## 0.1.1

- `DocumentTabs.add(background: true)` appends a tab without moving the
  selection (it still takes focus when the strip is empty), for documents
  that finish on their own rather than at the user's request.

## 0.1.0

- Initial release, extracted from the DartPDF app: `DocumentTabs` (the
  tab-set model), `DocumentTabStrip` + `DocumentTabStripController` (the
  Chrome-style strip), `DocumentTabsOverview` + `DocumentTabTile` (the
  searchable, multi-select tabs grid), `DocumentTabsButton`,
  `DocumentTabDragStartListener`, `MiddleEllipsisText` and
  `compareTabTitles`.
- `DocumentTabStrip.activeTabColor` / `tabColor` override the tab fills.
