# Escape returns to the navigation mode you used last

Report: Escape didn't clear the current tool. Follow-up ask: Escape should
go back to whichever of Hand or Select was used last.

## Focus

The viewer's Escape (`PdfDismissIntent` → `_PdfViewerState._onEscape`) only
fires while the viewer's focus node holds the keyboard. Of the
`PdfEditorCommands` paths that change the mode, only `toggleToolNow` called
`viewerController.requestKeyboardFocus()`. `openGroup`, which since #1333 arms
the group's last-used tool and is how most tools get armed, did not. Neither
did the Hand/Select dock, `clearTool`, `applyMarkup`, the stamp menu's arm, or
the measure/signature disarm branches. If focus was anywhere else (a host's
tab strip, a sidebar, a dialog's opener), Escape did nothing until you clicked
the page, and with a tool armed that click also placed something. All of those
now go through `PdfEditorCommands._returnKeyboard()`. `armStampTool`
refocuses *before* its `MenuAnchor` opens, so focus comes back to the viewer
when the menu closes.

## Where Escape lands

Hand and Select are the **navigation modes**, the places Escape comes to rest.
`PdfEditingController` records the last one entered in `_enterMode`
(`navigationMode`; plain `PdfReaderMode` until either is used, so a host that
never offers them keeps the old back-out-to-reader behaviour).
`returnToNavigationMode()` enters it, committing pending ink like any mode
change. In `_onEscape`, any mode that isn't Hand, Select or reader backs out
there: an armed tool, a markup kind, or a saved-annotation placement
(`cancelSavedAnnotationPlacement` uses it too). Escape in Hand or Select only
clears selections. It no longer drops Select to the reader.
The signature box (`escapesFirst`) still lands on Select when no navigation
mode has been used.

Toolbar strip: the viewer goes through `PdfEditorCommands.returnToNavigationMode`
when a `PdfEditorCommandsScope` covers it, so the open strip follows. A bare
`PdfEditingToolbar` scopes the commands to its own subtree, though, so the
viewer usually can't see them. For that case `_trackRecentTool` closes the
open strip whenever the controller enters Hand mode by any route. Hand never
has a strip open, and on Select the armed group already wins `currentGroupId`.

The mobile sheet's tab switch (`_armSheetGroupDefault`) doesn't return focus.
That's deliberate: the sheet can be modal.

Test: `packages/dart_pdf_editor/test/editing_escape_after_toolbar_test.dart`.
It parks focus on an unrelated `Focus` before using the toolbar. Without that
the viewer already has focus in a bare test harness and the focus bug doesn't
reproduce.
