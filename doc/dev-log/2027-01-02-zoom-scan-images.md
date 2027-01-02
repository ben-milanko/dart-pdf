# Zoom bounds, scan storage and opening pictures

## Zoom bounds

A scroll position reports zero travel for a short list. Adding the viewport
length back overstates the paper length. Use the cached slot prefix sum and
the trailing inset for main-axis travel. The union of all shown pages supplies the
cross-axis edges, including each page's centring inset. This takes constant
time once the existing layout cache is built. Both scrollbar thumbs and the
public indicator use list-space measurements. Transform changes also cover
animated zoom and restored viewports that bypass pointer handlers.

A 200 × 600 viewport at twice fit previously reported 300 list pixels of
travel for one letter sheet. The regression also checks the first real
overflow, a restored viewport and a narrow filtered sheet in horizontal mode.

## iOS scan pictures

The document camera returns one timestamped PNG path per page in Documents.
Keep cleanup callbacks on the tab and bind them to page references after
insertion. Check the inserted revision as well, since an undo followed by a
different insertion can reuse object numbers. Resolve eligible pages before
opening the save sheet and run callbacks only on acknowledged Save or Save
As. Require a file write or a completed iOS Save to Files activity
(`com.apple.DocumentManagerUICore.SaveToFiles`). Other shares leave the
pictures pending for a later file save.

Each callback checks the direct parent, plugin filename, non-link file type,
length and modification time. There is no directory scan or persistent queue.

## Pictures as documents

The Open filters include PNG and JPEG on desktop, web and mobile. A known
picture name takes the whole-file route. The byte signature selects conversion
for picks, incoming files and drops. The camera orientation helper runs before
sizing the PDF page. Use one point per pixel and scale both dimensions down
together when the longer edge exceeds 842 points. Native conversion runs on
a worker isolate.

The result starts as an unsaved PDF. Clear the original path, bookmark and
mobile grants before replacing the loading tab so the first Save asks for a
destination. Tests edit and save an imported PNG and compare the original
bytes, exercise an EXIF quarter-turn, and insert a picture at a thumbnail.
The separate PDF-only dialogs retain their filters. The Open filter, drop prompts and
picture errors are translated in every app locale.
