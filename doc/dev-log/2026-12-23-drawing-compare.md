# Drawing compare: line up, colour, step

The comparison view already had two synced panes, a pixel overlay and a list
of text changes. For drawings it fell short: linework never reached the list,
a replotted sheet differed everywhere, and nothing said what the colours meant.

## How it works now

`PdfComparisonController.buildPaced` runs in two passes. The text pass lists
word changes at once. The drawing pass then renders one page pair at a time,
the page being read first, and replaces that pair's entries with places on the
sheet. Only the places are kept; the last two pixel diffs stay cached.

1. **Pairs.** Same page count: by position. Otherwise by the words on each
   page, so one inserted sheet does not shift the rest (`_usePairs` keeps what
   is already done for pairs that do not move, and bumps the revision of those
   that do so their picture is made again). Byte-identical pages are skipped.
2. **Line up** (`page_alignment.dart`). Blurred ink maps of at most 1400 px;
   row and column profiles give shift and scale; matched tiles and a trimmed
   least-squares fit give the last fraction and a small turn. The result is
   used only when it matches the ink at least 0.03 better than doing nothing.
   Everything is in displayed page space, so /Rotate and paper size need no
   special case.
3. **Compare.** A pixel counts as changed only if nothing in the 3x3 around it
   on the other sheet matches (`edgeTolerance`), which removes antialiasing
   noise. The result is one picture with a channel per kind, coloured when it
   is painted, so the legend and the theme never cause another comparison.
4. **Places** (`change_clusters.dart`). Changed cells are joined with their
   neighbours, then with the words that changed there, then with what a reader
   sees as the same thing (a room and its name, the cells of a table row).

In the synthetic pair (moved wall, removed room, added lift, reworded note, new
revision row, replotted at 98.5% and shifted) this gives seven stops.

## Traps

- **A spinner starves the work it waits for.** `PdfUiPause` yields to the
  event loop every 30 ms; with something animating, each yield pays for a
  whole frame. On a software-rendered browser the comparison never finished.
  The waiting notice is a still icon for that reason.
- `PdfViewerController.zoom` is pixels per point, not magnification. Anything
  drawn in an overlay that should keep its weight uses `_screenPixel`.
- A `GestureDetector.onTapUp` fired by an assistive tool has no position, so
  the point picker is left out of semantics. Nudging and Automatic are the
  ways in without a pointer.
- `currentChange` is -1 until the first step. Opening shows the whole sheet.

## Timing

`tool/perf.sh webdiff`, five interleaved runs, software-rendered Chromium on a
shared machine, so only the ratios mean anything:

| | Before | Now |
| --- | --- | --- |
| Side by side: change list shows | 733 ms | 1065 ms |
| Side by side: longest stop | 1227 ms | 1121 ms |
| Overlay: first difference picture | 8958 ms | 7825 ms |
| Overlay: longest stop | 1053 ms | 970 ms |
| Memory (side by side / overlay) | | -4% / -4% |

The list shows later although the Dart work up to it takes as long as before
(about 500 ms in a widget test on both trees). What is left is most likely the
first paint of the fuller toolbar. A 60-sheet A1 set, every sheet changed, took
about 4.4 s a sheet in the background there.

## Choices

| Choice | Instead of | Why |
| --- | --- | --- |
| Blue added, red removed, orange changed | green and red | green and red look alike to the most common colour blindness; a test simulates it |
| Dashed frames for removed, plus and minus badges | colour alone | still readable in greyscale |
| The legend is the filter | separate legend and filter | one control, and stepping follows it |
| The before sheet is drawn onto the after sheet | moving the after sheet | the current revision stays put |
| Newer creation date is After; else the open document | always asking | swap is one click when it is wrong |
| Large sheets open overlaid, letters side by side | one default | drawings are read on top of each other |
| N and P step | arrows | arrows scroll, and nudge while lining up |
| Picked points are refined against the ink | using them as picked | a click is good to a pixel or two, not to a line width |

## UI and workflow review

Driven in the web build at 1440 and 390 wide, light and dark.

| Task | Before | Now |
| --- | --- | --- |
| Compare with an open document | file picker, find it again | 3 clicks (menu, Compare with, its name) |
| Next change, linework included | not possible | N, or 1 click |
| See only what was added | not possible | 2 clicks in the legend |
| Fix a sheet that will not line up | not possible | Line up sheets, Pick two points, 4 taps, Done |
| Swap before and after | start again | 1 click |

Found and fixed while driving it: the never-ending comparison above; frames
that grew thick when zoomed; a room and its name as two stops; reworded notes
called Added; an inserted sheet first shown against the wrong old sheet; a
page left without its picture; picking with accessibility on.

Compared with Bluebeam: automatic line-up, changes as a list, per-kind filters
and stepping are here. Bluebeam also turns changes into markups (clouds), lines
up on three points, and compares many files in a batch.

Checked by tests: 200% text, right to left, 360 px wide, 40 px targets.

## Left

- With equal page counts sheets are paired by position, so a set where one was
  added and another removed is misread between the two.
- The difference picture has 1.5 px per point, so it is soft when zoomed far.
- Very thin white text on a dark fill is caught by its words, not its pixels.
- Changes cannot be saved as markups yet.
- `PdfViewer.didChangeViewFocus` throws a null check on the web when the file
  picker takes focus. Nothing visible breaks. That file is unchanged here.
