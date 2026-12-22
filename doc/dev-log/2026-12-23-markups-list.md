# Markups list

A register of every markup in the document: sort it, filter it, set a status,
jump to one, and export the lot as CSV. Panel button, DartPDF menu, palette.

## Where things are

- `pdf_document/markup_list.dart`: `PdfMarkup` (one row), `PdfMarkup.of` /
  `ofPage`, `PdfMarkupFilter`, `PdfMarkupSort`, `pdfMarkupsCsv`. `csv.dart` is
  the encoder. No Flutter, so a server can write the same CSV.
- `dart_pdf_editor/editing/markup_list_source.dart`: the rows, cached per page.
  `PdfEditingController.pageAnnotationStamp(i)` says whether a page's
  annotations changed, so an edit or undo re-reads one page. The first read is
  sliced with `PdfUiPause`.
- `editing/editing_markups.dart`: `PdfMarkupsPanel`. `annotation_list.dart`
  holds what it shares with the annotation sidebar (row selection, status
  chips, search field).
- The app saves through `saveDataFileAs`, the form-data export path.

## What counts as a row

Links, form fields, popups, replies and review states are not rows. Replies
are counted on their parent. A group is one row, for its lead, and adds up its
measurements where the units agree.

## Choices

| Choice | Instead of | Why |
| --- | --- | --- |
| A second panel beside Annotations | Replacing it | The sidebar is for reading and replying page by page, links and fields included; the list is a register |
| Docked at the bottom | At the side | Thirteen columns want width |
| Cards under 600 px | A table that scrolls sideways | Readable on a phone and in a side dock |
| Sort, columns and size are remembered; filters are not | Remember all | A list should never open with markups quietly missing |
| Export goes straight through unfiltered, and asks "shown or all" when filtered | Always ask | One tap in the common case, no surprise in the other |
| The arrow keys move a cursor; Enter opens | Arrows jump at once | Locked markups can be reached, and the page does not lurch |
| Status set on one selected row goes on every selected row on show, in one undo step | One at a time | A review is closed out in batches |
| On a phone the page shrinks to the space above this sheet | Leaving it behind the sheet | Jumps centre in the viewer, so half of each markup sat behind the sheet. Other sheets are unchanged |

CSV: RFC 4180, UTF-8 with a byte order mark, `yyyy-mm-dd hh:mm:ss` local time,
the measured number and its unit in columns of their own, and a leading `'` on
text a spreadsheet would run as a formula.

## Speed

VM, JIT, synthetic files, one machine (so relative more than absolute):

| Markups / pages | First read | Re-read after an edit | Sort | Filter | CSV |
| --- | --- | --- | --- | --- | --- |
| 1,000 / 100 | 55 ms | 0.25 ms | 4 ms | 0.8 ms | 25 ms |
| 5,000 / 100 | 170-250 ms | 0.6-1.6 ms | 13-36 ms | 4 ms | 53 ms |
| 20,000 / 200 | 650-710 ms | 1.1 ms | 65-98 ms | 10 ms | 225-300 ms |

Release web build in Chromium on a software GPU, one run, where an idle frame
already took up to 127 ms: opening the list with 5,000 markups settled within
1.9 s with no frame over 297 ms; with 20,000 no frame was over 294 ms in open,
sort, scroll, search or jump.

Closed, the list costs nothing: its panel, listeners and reading exist only
while it is open. Ten scroll steps rebuild the same widgets with the feature on
or off; ten setting changes or edits rebuild one more (its button), which hands
back what it built before. A test holds this.

## Review, after driving the web build

Clicks in DartPDF. Bluebeam was compared from knowledge of it, not side by
side.

| Journey | Clicks |
| --- | --- |
| Open the list | 1 (panel button), 2 from the menu |
| Go to a markup | 1 |
| Sort, then reverse | 1, 1 |
| Filter to one person | 2 |
| Back to everything | 1 |
| Set a status | 2 |
| Export | 1, or 2 when filtered |

Found and fixed while driving it:

- On a phone the opened markup was half behind the sheet.
- "Clear filters" scrolled out of reach on narrow widths. It now sits by the
  count.
- Escape did not close a menu opened with the mouse.
- Status chips were coloured text on the same colour, too faint. The text is
  now mixed with the text colour. This also changes the annotation sidebar.
  Statuses are always named, so colour is never the only signal.
- "Page" was cut to "Pa..." once sorted; heading and comment tips covered the
  rows under them.
- In a right-to-left app `26.46 m`, dates and `#D32F2F` came out reordered.
- The extra panel button pushed Properties off a header 800 px wide. The word
  "Panels" now goes below 960 px.

An independent review then found these, all fixed with tests:

- Deleting a markup left its replies and states behind. The replies became
  "Note" rows, and `PdfCommentThread` gave the stray state to the first comment
  on the page, so deleting one markup changed another's status, in the CSV too.
  A state whose comment is gone is now dropped, and
  `PdfEditingController.deleteAnnotation(s)` takes the thread
  (`PdfCommentThread.repliesTo`) in the same undo step. Only those two do:
  `PdfEditor.removeAnnotations` does not, because edits, moves and imports
  remove a markup to write it again and count on its replies staying.
- Taking the thread on delete made cut and paste lose it, and a move to another
  page had always left it behind. `PdfDiscussionSnapshot` carries replies and
  states detached, linked by position because a pasted markup gets a new /NM.
  A cut puts it on the clipboard; a copy does not. It is pasted only while the
  document that last held it no longer does, so it is never in two places, and
  undoing the paste makes it available again.
- That rewriting (editing a callout's words) had been losing the status, since
  /IRT still points at the old object. Threads now fall back to its /NM.
- A status set on a selection also changed selected rows the filter hid.
- Undo, redo and Delete did nothing once a row was clicked. Delete, too, only
  reaches rows on show. The toolbar's delete still acts on the whole selection,
  which it counts.
- The status menu did not take the arrow keys: they moved the table behind it.
- Opening a small note zoomed to 822%. The list keeps the zoom in use when the
  markup reads at it, else shows at least 240 x 160 pt around it.
- Without /NM the keyboard cursor could land on another markup after a delete.
  It now follows the object number.
- Tabbing into the table showed nothing. It starts on the selected or first row.

Left:

- Erasing ink away still leaves its replies on the page as notes.
- "All markups" exports every row, but only the columns on show, and under the
  same file name as a filtered export.
- The counts in the filter menus ignore the other filters.
- Read-only mode hides the list.

- Columns cannot be dragged wider or into another order, and there are no
  custom columns or saved column sets. Bluebeam has these.
- No summary to PDF, and no totals row.
- Excel in regions that use `;` opens the CSV in one column, and may read page
  labels such as `1-2` as dates.
- "Current page" filters to the page you were on; it does not follow you.
- Cards have no column chooser, though their export uses the saved columns.
- On the web with a screen reader on, the browser drops focus when the clicked
  row scrolls away, so arrow keys stop until the next click. Without one the
  keys keep working.
- Save results ("Saved to...") are English only, as for every other export.

## For hosts

- New strings (`markups*`) mean new getters for custom localizations.
- `PdfDockablePanel.markups` is a new enum value: exhaustive switches need it.
- `PdfEditorFeatures.markupsList` turns it off. Without `onExportMarkups` the
  list has no export button.
