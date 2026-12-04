# Escape clears the tool the toolbar armed

Report: Escape didn't clear the current tool.

Two separate causes:

- **Focus.** The viewer's Escape (`PdfDismissIntent` → `_PdfViewerState._onEscape`)
  only fires while the viewer's focus node holds the keyboard. Of the
  `PdfEditorCommands` paths that change the mode, only `toggleToolNow` called
  `viewerController.requestKeyboardFocus()`. `openGroup`, which since #1333
  arms the group's last-used tool and is how most tools get armed, did not.
  Neither did the Hand/Select dock, `clearTool`, `applyMarkup`, the stamp
  menu's arm, or the measure/signature disarm branches. If focus was anywhere
  else (a host's tab strip, a sidebar, a dialog's opener), Escape did nothing
  until you clicked the page, and with a tool armed that click also placed
  something. All of those now go through `PdfEditorCommands._returnKeyboard()`.
  `armStampTool` refocuses *before* its `MenuAnchor` opens, so focus comes
  back to the viewer when the menu closes.
- **Hand mode.** `_onEscape` checked `editing.tool != null`, and Hand mode
  arms no tool, so Escape fell through to clearing the text selection.
  `isHandMode`'s docs already promised that Escape leaves Hand mode. It now
  checks `|| editing.isHandMode` too.

The mobile sheet's tab switch (`_armSheetGroupDefault`) is left alone on
purpose. The sheet can be modal, and pulling focus out of it would be wrong.

Test: `packages/dart_pdf_editor/test/editing_escape_after_toolbar_test.dart`.
It parks focus on an unrelated `Focus` before using the toolbar. Without that
the viewer already has focus in a bare test harness and the bug doesn't
reproduce.
