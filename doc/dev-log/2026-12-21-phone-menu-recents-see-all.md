# Phone menu: See all recents, and recents surviving a cold-launch open

## See all

The phone app menu sheet (`app_menu_sheet.dart`) lists three recents inline
and only offered "See all" when more than three were left. Recents already
open in a tab are filtered out (`_availableRecentEntries`), so with several
tabs open the sheet could show one row and no way to the full Recent files
screen. "See all" now shows whenever the Recent section does, matching the
popup's always-present "View all recent files".

## Recents wiped by an early add

`RecentsStore.add` could run before `load()` had read SharedPreferences (the
editor calls `load()` in `initState` and then opens `initialDocument` straight
away; a cold launch into a file does the same). The add persisted a list of
one and the load then read that back, so the saved history was lost. Now
`load()` is memoised as `_loading`, `_persist` awaits it before writing, and
`_load` merges: entries added during the load stay, loaded entries with the
same id are dropped, then sort + cap. `_load`'s own re-anchor write uses
`_write()` directly (awaiting `_loading` there would wait on itself).
Regression: `recents_test.dart` "a document opened while the list loads does
not wipe it"; the sheet test seeds recents and opens a document.
