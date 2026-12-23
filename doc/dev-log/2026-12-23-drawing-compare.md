# Drawing compare: line up, colour, step

The comparison view already had two synced panes, a pixel overlay and a list
of text changes. For drawings it fell short: linework never reached the list,
a replotted sheet differed everywhere, and nothing said what the colours meant.

## How it works now

`PdfComparisonController.buildPaced` runs in two passes. The text pass lists
word changes at once. The drawing pass then renders one page pair at a time,
the page being read first, and replaces that pair's entries with places on the
sheet. Only the places are kept; the last two pixel diffs stay cached.

1. **Pairs.** By the words on each page, so one inserted sheet does not shift
   the rest. Half the score is the words shared, half is how telling they are:
   sheets of a set share a title block, so a word on every sheet says nothing.
   With the same page count, position wins unless most of the sheets that would
   move are clearly the same ones (0.6 alike, and 0.2 more than in place), so
   scans and sheets that read alike stay put. Byte-identical pages at both ends
   are matched first and cost no text. `_usePairs` keeps what is already done
   for pairs that do not move, and bumps the revision of those that do so their
   picture is made again.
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

- **Resource names are the author's.** A form XObject can be called `A` or `P`.
  `pdfPagesAreIdentical` leaves entries out of page and annotation
  dictionaries only; leaving them out by name everywhere hid real changes.
- **Switching the view mounts other viewers.** `_keepingPlace` carries the
  place across, and tells it from the page being read (`_viewportOn`). The page
  at the upper edge is often a different one, and round an added sheet its
  partner is somewhere else.
- `_PdfSyncLink` follows one pane per frame. It used to drop every later event
  of that frame too, and a jump reports its final position last.

## Timing

`tool/perf.sh webdiff`, five interleaved runs, software-rendered Chromium on a
shared machine, so only the ratios mean anything:

| | Before | Now |
| --- | --- | --- |
| Side by side: change list shows | 591 ms | 913 ms |
| Side by side: longest single frame build | 161 ms | 202 ms |
| Side by side: longest stop | 822 ms | 767 ms |
| Overlay: change list shows | 670 ms | 768 ms |
| Overlay: first difference picture | 8227 ms | 6940 ms |
| Overlay: longest stop | 927 ms | 782 ms |
| Memory (side by side / overlay) | | -12% / -3% |

Side by side was measured on the final code; an earlier run of the same
scenario, before identical pages were matched in steps, gave 761 to 929 ms for
the list. The overlay rows are from that earlier code and were not repeated.

The list shows 0.1 to 0.3 s later than before the change, and this is not
fixed. In two traced runs the first changes were known about 0.5 s after
opening; most of the rest is the wait for the frame that also paints the sheets
for the first time. Listing them before that paint starts was tried
and is slower still (about 0.95 s), because the list then shares its frame with
both sheets. The longest single frame build is up too (overlay: 143 to 194 ms).
A 60-sheet A1 set, every sheet changed, took about 4.4 s a sheet in the
background there.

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

### Independent review

A second reviewer drove the build with sets of their own and found eight things
to fix, all confirmed with a failing test first (`comparison_review_test.dart`):

| Found | Now |
| --- | --- |
| Sheets that differ only in a form called A or P: "No changes" | listed |
| Pick two points past the first sheet: both panes jump to page 1 | stays on the sheet; so does every change of view, zoom included |
| Side by side drifts to the wrong sheet round an added or removed one | follows the sheet being read |
| One sheet out and one in, same page count: 57 false stops | the two sheets are listed, the rest pair up |
| Overlay does not say which file is Before | both names over it, each with its colour |
| No Cancel while lining up | Cancel next to Done |
| "No changes" after a page failed, or with every kind hidden | a message says which |
| A mis-pick blew the sheet up to 9,849% and used up memory | refused, with a plain message; the canvas is capped after placing too |

A retest found one more: **an index into `pairs` goes stale when the pairing
lands**, one to four seconds into a long set. Line up opened before that threw,
dropped the line-up on Done, or put it on the sheet next to the one lined up. `isPairingSettled` now holds Line up sheets back
until the pairs are final; before that there is no right sheet to line up
against. Checking everything else that keeps an index over that moment found two
more: swapping a set that had shifted lost its hand line-ups (the swapped
comparison now starts from the pairs already found), and a difference picture
waiting its turn was made of the wrong two sheets (`pixelDiff` looks its pair up
again). The current change is kept by its pages, the panes follow the new pairs,
and picked points and Use on all pages only exist once the pairs are final.

Also from that review: while lining up, the signs next to the names show what
the two colours stand for and the change filters step aside; a locked or
damaged file gives a message and leaves no dead tab; swapping keeps the legend
as it was.

Checked by tests: 200% text, right to left, 360 px wide, 40 px targets.

## Left

- A set plotted turned without /Rotate is not turned back, and gives false
  changes. A noisy scan gives false stops.
- About 300 text-heavy sheets hold the app up for about 1 s while they are
  paired.
- Two neighbouring sheets that swap places show as one removed and one added.
- Scans without text pair by position, also when one sheet is removed and
  another added.
- More than 60 changes on one sheet are merged into fewer.
- A change of line weight alone is not detected.
- Hiding Changed takes those places off the list, but their ink still shows
  where it counts as added or removed.
- Unchanged linework is faint at fit zoom on A0 and A1.
- Use on all pages replaces other sheets' hand line-ups.
- The app has no password prompt, so a locked file cannot be compared.
- The difference picture has 1.5 px per point, so it is soft when zoomed far.
- Very thin white text on a dark fill is caught by its words, not its pixels.
- Changes cannot be saved as markups yet.
- `PdfViewer.didChangeViewFocus` throws a null check on the web when the file
  picker takes focus. Nothing visible breaks. That file is unchanged here.
