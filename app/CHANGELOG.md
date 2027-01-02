# Changelog

## 16.9.0+67

- Fix a Windows crash when moving the mouse over a closing window and a delay when closing without further input.
- Open PNG and JPEG pictures as new PDFs, or drop them onto thumbnails to insert pages.
- After saving on iOS, remove unchanged scanner pictures for the pages in the saved PDF.
- Limit zoomed scrolling and scrollbar thumbs to the displayed pages, including short sheets and mixed page sizes.
- On phones, keep **Add page** and the last thumbnails above the system navigation area, and remove the extra space under the toolbar.
- Open documents faster and draw detailed pages faster.

## 16.1.0+54

- Save edits back to the original PDF on Android and iOS when the file provider supports writing.
- Filter annotations by type and author.
- Improve rendering performance and reduce compressed-content buffer copying.

## 16.0.0+53

- Restore document windows when reopening the app and sort tabs by file name.
- Save named print presets, preview printer margins and use a smoother print preview.
- Keep links in copied snapshots and convert selected page text into a movable text box.
- Optionally replace redacted pages with images; text on those pages is no longer selectable or searchable. Improve redaction cleanup and whole-word removal.
- Improve form fonts and deep-zoom rendering.

## 15.0.0+52

- Fix #1255: applying redactions removes covered image pixels, nested form content, form fields and hidden text copies. Metadata and attachments are removed by default; shared content may also be removed elsewhere.
- Preserve unsaved edits when sharing is dismissed or when further edits arrive during a save; prevent competing saves for one tab.
- Restore browser screenshot pasting and keep masked PDF content visible while zooming.
- Improve command discovery, accessible menu controls, the drawing-scale dialog and automatic OCR recovery.
- Keep the phone toolbar stable during scroll spring-back.

## 14.0.0+51

- Read consecutive pages in continuous two-page spreads, with an optional separate cover and matching thumbnails.
- Export pages with Ctrl/Cmd+Shift+X.
- Correct rotated images and dashed lines in Windows vector printing, and report cancelled print dialogs.
- Delay recent-file tile tooltips so they do not interrupt navigation.

## 13.0.0+50

- Import and export form data and comments with FDF, XFDF and XDP files.
- Edit existing links and read comment threads beside their annotations. Keep several note cards open at once.
- Select several document tabs to share together and use the redesigned welcome screen.
- Show loading feedback while opening cloud files and fix Android PDF-handler discovery and shared-file opening.
- Remember skipped update versions and offer updates only when a compatible download is available.
- Align CAD text-selection bands, hit-test annotation strokes and match callout leader previews to saved geometry.
- Re-arm the last editing tool with X, autosize text boxes with Alt+Z while typing, and hide the status bar in full-screen reading.
- Open print preview on the selected pages and name recognised scans consistently.

## 12.0.0+49

- Add cloud callouts with an attached note and a marked cloud or polygon area.
- Search for text to mark for redaction, individually or in bulk. Review marks before applying them, or mark selected text directly.
- Save pasted vector snapshots as PNG images.
- Keep rulers visible when zoomed and cursor guides under the pointer while scrolling.
- Use more compact floating toolbars and simpler side docks.
- Submit page-number changes from the keyboard, dismiss it by tapping outside and use shortcuts immediately after opening a document.
- Fix redaction removing nearby text and keep the print-preview page range in sync.

## 11.0.0+48

- Create editable tables and exchange cells with spreadsheets.
- Resume text recognition from saved-page checkpoints after an interruption.
- Replace colours in snapshots and annotations, align text vertically and duplicate library stamps.
- Pan with Space-drag or the middle mouse button.
- Fix text wrapping, remembered fonts, rotated snapshots and annotation resize previews.
- Fix detection of a running 64-bit app by the Windows installer.

## 10.0.0

- Type the value shown on a drawing into a measurement, even without setting a scale.
- Edit whole words when a PDF stores their letters separately. Links over empty regions now have a link badge, and a long press on an empty page offers note and text-selection actions.
- Keep reading controls clear of display folds. On phones, the header and toolbar hide while reading and return when needed. Documents now open in Hand mode on mobile.
- Choose whether to keep automatic OCR after its first run, and fix an image-lifetime crash when recognising large scans.
- Keep edited annotations visible after deselection, improve image-crop handles and simplify callout selection.
- Add GitHub and email feedback links under Settings > About and improve the welcome panel layout.
- Speed up Indexed image decoding.
- Update to the 10.0.0 package suite and app build 47.

## 9.0.0

- Group annotations so they move, resize, rotate, copy and paste together, and rotate a selection around its shared centre or each object's own centre.
- Automatically OCR scanned documents so their text can be selected and searched, unless turned off in Settings. Scans are named after their capture date.
- Optionally save the page colour into saved and exported PDFs.
- Bold, italic and underline shortcuts for selected text, and separate styling for callout arrows.
- Polyline placement with middle-button pan, edge scroll and Ctrl+Z to remove a vertex. The page grid shows drop markers, auto-scrolls and animates reordering.
- Touch: long-press-drag draws a selection box, selection happens on lift, and tool-sheet tabs arm their first tool.
- Unembedded serif fonts draw in a serif face, substituted text keeps level baselines, and rotated images sharpen on deep zoom.
- Fixes for documents showing another document's images, OCR and Sigstore sign-in on iOS, iOS Recents after updates, first launch in unsupported languages and the mobile web status bar.
- Warn when a recent document's file has moved. The Windows installer offers to close and relaunch a running DartPDF.
- Smoother scrolling past neighbouring pages.
- Update to the 9.0.0 package suite and app build 46.

## 8.1.0

- Change dropdown and list-box form fonts, size, colour and alignment.
- Open New, Open, Print and Sign actions from a phone-friendly bottom sheet.
- Preserve text fonts, wrapping, baselines and caret position when editing.
- Improve iOS inline keyboards, text-selection menus and share-sheet filenames.
- Show the full colour palette for mobile pens and highlighters.
- Restore Linux AppImage compatibility with Ubuntu 22.04 and correct desktop metadata and website download links.
- Update to the 8.1.0 package suite and app build 45.

## 8.0.0

- Combine PDFs opened together and insert pages from several documents, with
  page choices, bookmarks and interleaving.
- Capture polygon snapshots, crop pasted snapshots and preview their paste
  position in the page grid.
- Add multiple callout leaders and move the text box without moving arrow
  targets. Apply text style changes while editing.
- Bulk-edit selected form fields' style and size.
- Show stored thumbnails for unopened tabs and correct thumbnails after page
  reordering. Refresh fields in pasted template stamps.
- Restore desktop file drag-and-drop, preserve transparency in pasted images,
  and open and combine long file paths and larger file selections.
- Speed up scanned document decoding, preserve enlarged Controls accessibility,
  place polygon vertices without delay and add Central Kurdish localization.
- Update to the 8.0.0 package suite. Custom render-worker implementers should
  read `doc/MIGRATING-8.0.0.md`.


## 7.0.0

- Read small print and technical drawings more accurately with OCR, with
  faster processing and clearer progress. Repeat OCR skips text already
  present, and text on rotated pages follows the page's reading direction.
- Open documents in Select mode. Follow links and select text with a long
  press there; Cmd/Ctrl+A selects page text in Select and Hand modes.
- Bring search matches into view horizontally when zoomed in.
- Keep freehand ink previews at the chosen opacity, and include annotations
  in exported vector snapshots.

- The app is built on `material_ui`, the package Flutter's Material widgets
  are moving to, instead of the retiring `package:flutter/material.dart`.
  Nothing should look or behave differently: the editor now takes the app's
  theme directly instead of through a compatibility layer.

## 6.0.0

- Select page text with the Select tool; double-click a word in Hand mode.
- Render pages faster with less worker memory, and release cached decodes
  when memory is tight or the mobile app enters the background.
- Fix missing deep-zoom detail after zooming quickly.
- Read-only mode keeps one header bar, like editing: the document controls
  share the app bar instead of a second bar under it.
- The developer tools panel (F12) docks with the editor's own panels on a
  wide window and can be dragged to any edge.

## 5.1.1

- Fix ink disappearing while you write quickly. Writing one character right
  after another with the ink tool made each earlier one vanish from the page
  until it re-drew, even though the annotation list showed them all. Every
  stroke now stays on screen.

## 5.1.0

- Draw your signature with a finger on the trackpad, the way Preview does, on
  macOS, Windows and Android. Pick "Use trackpad" on the signature pad: the
  trackpad maps onto the pad, touching it puts the pen down, and any key
  finishes. The option only appears when a trackpad is attached.
- See each annotation as it looks on the page in the annotation list and the
  annotation library, instead of a generic icon.
- On phones and tablets, a row's actions in the annotation list and the
  bookmarks panel (lock, delete, add child, edit) now live in its ⋮ menu
  instead of a row of icons.
- Fix a moved stamp leaving a white box over the page while it re-drew. On a
  large drawing the box could hide the page underneath for seconds.
- Open a PDF from a fast local disk straight into editing on the desktop,
  instead of showing a read-only preview first and then reloading the page.
  Files on network shares, USB sticks and other slow storage still show the
  preview first.
- Keep dragging the stroke width and opacity sliders smooth: moving them no
  longer rebuilds the whole window on every tick. Installed fonts are now
  scanned in the background instead of while the editor first appears.
- Fix blank pages and missing text in the web app for PDFs whose compressed
  streams carry a stray byte at the end, and stop Reduce file size in the web
  app emptying those streams in the saved file. One such stream no longer
  sends every later page to slower rendering either.
- P-521 ECDSA signatures now validate. They were all reported invalid.
- Faster throughout: password-protected (AES) files open, render and undo
  faster; checking signatures is several times quicker, no longer re-runs
  after every edit, and on large signed files runs in the background outside
  the web app; JPEG 2000
  images decode about twice as fast; large drawings, scanned pages, pages
  with overprint and pages set in unembedded fonts render sooner; edits,
  undo and redo reach the page faster, and in the web app no longer restart
  the page renderer; Reduce file size and redaction are faster on large
  files; and page operations on documents with thousands of pages are
  immediate.
- Fix page edits (move, delete, insert, append) that could drop a page from
  some PDFs whose page tree declares the wrong page count.

## 5.0.0

- Fill forms that calculate, format and check their own values. The built-in
  Acrobat helpers most forms use now run: totals and other calculated fields
  update as you type into the fields they add up, numbers, percentages, dates,
  times, phone numbers and postcodes show in the form's own format, a number
  field won't take letters, and a value the form rejects is explained under
  the field instead of being saved. Custom scripts still don't run.
- Press Tab to move to the next form field and Shift+Tab to go back, across
  pages, in the order the form defines. Space ticks check boxes and radio
  buttons; a drop-down opens its list.
- Pick several options in a multi-select list box, and see every option of a
  list box with the chosen ones highlighted.
- Fill comb fields one character per box, stop text fields at their maximum
  length, and hide what you type in password fields. A password you type into
  a form is kept in the device's secure storage, not written into the PDF
  (on the web it is kept only until you close the tab).
- Create radio button groups, drop-downs, list boxes and empty signature
  fields with the form tool, edit a choice field's options, and convert any
  field to one of these types.
- Say so when a form only works as XFA and can't be shown, instead of showing
  no fields. Filling a form that carries both kinds now drops the outdated
  XFA copy, so other PDF readers show the values you entered.
- Sign password-protected PDFs. Every way of signing used to refuse an
  encrypted document, and signatures on encrypted files from other tools now
  validate correctly too.
- Check whether a signer's certificate has been revoked. The signature panel
  asks the certificate's authority online, shows a Revoked status (or that
  the revocation came after a trusted timestamp), and says whether the check
  was made online, from data inside the document, or could not be made. It
  also says when a signer is self-signed and names an untrusted issuer. The
  web app checks only the data inside the document.
- Trust signatures from qualified EU trust service providers. When you open a
  signed document, DartPDF fetches the EU trusted lists, verifies their
  signatures and keeps them for a week. Not available in the web app.
- Trust signatures from Adobe Approved Trust List authorities, one click and
  opt-in. Turn on "Trust Adobe Approved Trust List" in Settings > Signatures,
  or from the button under an unknown signer in the signature panel. DartPDF
  then downloads Adobe's list from Adobe, checks it weekly, and says which list
  a trusted signer's authority came from. Nothing about your documents is
  sent. Turning it off removes the list. Not available in the web app.
- Fix digital signature boxes cropping their text. Placing a signature on a
  short, wide line cut the top off "Digitally signed by ..." and the bottom off
  the last line; the box now sizes its text to the room it actually has, and a
  handwritten signature fills more of a short box.
- Switch to the page grid in one window and only that window switches. The view
  mode (Pages / Reflow text / Page grid) was stored once for the whole app, so
  picking one changed every open window at once; it now belongs to the window
  you picked it in, shared by that window's tabs. The choice is still
  remembered as the mode the next window - and the next launch - opens in.
- Search open tabs by name in the tabs view, which now opens scrolled to the
  tab you are on. Enter switches to the first match.
- Right-click (or long-press) a recent file on the start screen or in the
  full recent-files list to open it, open it in a new window, show it in the
  file manager, copy its path or name, or remove it from the list.
- Drag pages from the thumbnail strip into another DartPDF window to move
  them there. Undo and redo now work while the thumbnail strip or page grid
  has focus.
- Hold Shift while dragging a point of a line, polyline or polygon to snap
  that segment to the nearest 45° angle, as it already did while drawing.
- Show a loading tab for every file straight away when you open several at
  once, instead of leaving the start screen up while slow network files are
  read one by one.
- Bring DartPDF to the front when you open a PDF from the file manager on
  macOS, Windows and Linux.
- Show pages that carry hundreds of stamps or other markups much sooner, and
  keep the loading indicator up until the markups are actually on screen.
- Draw unembedded Calibri text, common in documents printed from Office, in
  the metric-compatible Carlito font instead of a wider Helvetica look-alike,
  so letters no longer crowd into each other.
- Keep thin lines in scanned drawings solid when the page is zoomed out,
  instead of breaking them into dashes.
- Keep the spaces between words in the reading view for justified text that
  used to run together into one long word.
- Stop the print dialog showing the previous document's page range, and print
  multiple copies on desktop without rendering every copy again; progress now
  counts pages, not pages times copies.
- Stop the page cache on Windows from shrinking to its minimum and staying
  there when memory was only briefly tight, so pages you go back to no longer
  have to be redrawn.

## 4.5.0

- Ship the release notes with the app: **What's new** (Settings > About, or the
  command palette) reads the bundled `CHANGELOG.md` and marks the section the
  running build came from, so the notes can't drift from the binary and need no
  network call.
- Fix jagged, broken-looking PDF text and line art on Linux. Pages rendered
  without antialiasing on most desktop graphics drivers, so thin serifs and
  hairlines broke up. The Linux app now renders with Skia.
- Open exported pages in a new tab after saving them, and report whether the
  export was written.
- Choose between Pages, Reflow text and Page grid as one view-mode picker
  instead of two checkmarks that silently cleared each other.
- Space unembedded Helvetica, Times and Courier text as it was written, using
  bundled metric-compatible faces instead of whatever the host has installed.
- Keep a text selection that spans separately drawn runs as one continuous
  box per line, without bridging the gutter between columns.
- Select Chinese, Japanese and Korean text across the full height of the
  characters.
- Draw outlined (stroked) text at a visible weight, including text stroked
  with a zero line width.
- Double-clicking a page in the page grid now opens that page, not page 1.

## 4.4.0

- Print directly on Windows from the app's own preview: choose the printer,
  colour, two-sided printing and paper source there, open the driver's advanced
  properties when needed, and go straight to the queue with no second Windows
  dialog. Print settings are remembered between jobs.
- Move printing into the optional `dart_pdf_printing` plugin, so a host that
  does not print no longer carries the native code for it.
- Zoom to 10000%, with 3000%, 5000% and 10000% presets. Dense engineering
  drawings stay responsive at extreme zoom: a small viewport now replays only
  the commands it needs, even on pages that use transparency groups or soft
  masks.
- Open and scroll dense vector drawings faster, and prepare text for selection
  and search from the render worker's own pass over the page rather than a
  second one.
- Add persistent vertical alignment for text form fields.
- Reveal the saved file in File Explorer after a Save As on Windows.
- Stop stretching substituted glyphs across their character spacing, so text
  drawn with a fallback font keeps its intended spacing.

## 4.3.0

- Split PDFs into separate documents, erase page content with rectangle or polygon
  selections, and exchange vector snapshots through the desktop clipboard.
- Print with page ranges, scaling, multiple pages per sheet, and booklet layouts.

- Hide shortcut hints and shortcut settings on Android and iOS when no physical
  keyboard is connected, updating menus and tooltips as keyboards attach or detach.
- Separate panel buttons from Settings and Reflow in the mobile Controls menu.
- Rename a PDF on Android and iOS by tapping its title (the active tab on
  tablets). Keep the new name in Recent files, session recovery, and sharing.
- Fix Android document scanning failing before the camera opens in release
  builds. Preserve ML Kit's reflection constructors during code shrinking and
  check the packaged APK before publishing release artifacts.
- Submit dialogs with Enter or numpad Enter; use Shift+Enter for multiline text.
  Keep validation, disabled actions, and keyboard-focused Cancel buttons intact.
- Apply US and UK/Australian English spellings consistently across app dialogs,
  editor controls and OCR messages, with CI checks for regional bundle drift.
- Keep the browser responsive during PDF optimisation with a dedicated worker;
  Cancel stops the job immediately. Use **Optimise** throughout the Australian
  and UK English dialog, retaining **Optimize** for US English.
- Section the app menu: a **Search actions… (⌘K)** row on top, then File, This
  document and App under quiet headers, ordered by how often each entry is
  reached. A header is only drawn over two rows or more, so with nothing open
  the menu keeps a bare divider. **Switch to read-only** becomes a **Read-only**
  switch that shows the current mode instead of a verb that rewrites its label.
- Add an app-wide **command palette** (⌘K / Ctrl+K, from anywhere, or the
  menu's first row): one index over the menu's actions, the 35 editing tools,
  the panels, the view options and the recent files. Every result names the
  surface it came from and its shortcut, and commands that need an open
  document stay listed - dimmed, with the reason - rather than disappearing.
- Add **Reduce file size…** with lossless, screen, eBook, and print presets,
  independent optimization settings, a savings report, and **Save copy…**.
  Lossy image changes are opt-in; the open document and undo history stay intact.
- Add **Insert document…** to the app menu: insert a PDF after the current page
  as one undo step, with the existing tab identity and session recovery.
- Preserve imported form fields, bookmarks, and named links when inserting PDFs.

## 4.2.0

- Keep nearby pages sharp during slow scrolling and warm pages ahead of the
  scroll direction using spare GPU capacity, while fast scrolling continues to
  prioritize responsiveness.
- Prefer the Flutter GPU renderer by default, with the existing Canvas
  fallback for scenes it cannot draw exactly.
- Add annotation alignment guides and page rulers for precise placement.
- Zoom around the pointer with `Ctrl`/`Cmd`+wheel, on desktop and on the web.
- Fix annotation selection, resizing, and text editing on rotated pages, where
  a square annotation could be handled as though it were turned a quarter turn.
- Fix selecting multi-line highlights, and keep text under them sharp.
- Allow panning between lines of text instead of starting a selection.

## 4.1.0

- Save and manage named handwritten signatures, and reuse saved annotations
  across documents from a searchable library.
- Add cursor guides, a visible page grid, and optional grid snapping for
  precise annotation placement and resizing.
- Reposition selected page content and drag it between pages.
- Fix importing private keys and certificate chains for digital signatures in
  the cross-origin-isolated web app.
- Allow a visible digital signature to be selected and removed, with
  confirmation and undo.
- Keep the colour eyedropper responsive across every page and expose it from
  the colour dialog.
- Improve rendering speed and fidelity for complex blends, transparency,
  overprint, images, and large engineering drawings.
- Fix sparse remote-PDF loading and a colorant clip error that could display a
  blank page.

## 4.0.0

- Add slimmer, dockable editor controls and improve page, panel, and
  recent-document navigation.
- Auto-fit free text to its box, flatten selected annotations, and reliably
  flatten empty form fields.
- Render demanding print files more faithfully with complete Ghent V5 colour
  and transparency coverage, including output intents, overprint, soft masks,
  high-bit-depth images, and substituted fonts.
- Accelerate more blends, transparency groups, images, hairlines, and exact
  text through the optional GPU renderer, with idle preparation to keep first
  use smooth.
- Improve drag-and-drop, document scanning, file-opening errors, and thumbnail
  persistence across document sessions.

## 3.8.0

- Browse recent PDFs with searchable page previews.
- Place and edit annotations beyond the page edge, style compatible mixed
  selections together, and choose any signature colour and pen thickness.
- Preview print jobs before sending them.
- Scroll and deep-zoom large, image-heavy drawings more smoothly with faster
  rendering and steadier page caches.
- Fix text-caret alignment, popup placement, browser JPEG decoding, and several
  annotation and rendering crashes.

## 3.7.0

- Pages now render as you scroll past them instead of arriving half a second
  after you stop. Scrolling back to a page you have already read shows it
  immediately.
- Add find and replace to the search panel: replace the current match or every
  match at once, in a single undo step.
- Fix the content tool showing scrambled characters - and editing the wrong
  text - on documents whose fonts renumber their character codes, which is
  common in forms and any file with subsetted fonts.
- Fix "Replace text" in the element strip changing every matching line on the
  page rather than the one selected.
- Fix the app closing when you chose Open or Save on Windows.
- Fix the Mac App Store build being rejected over the bundled command-line
  helper; the helper still ships with every other download.

## 3.6.1

- Fix the Linux app exiting at launch: the experimental multi-window bootstrap
  is disabled on Linux only (upstream: flutter/flutter#191166), restoring the
  classic single-window startup. Windows and macOS keep multi-window support.
- Fix the Snap package failing to start under strict confinement by allowing
  the app to own its `dev.milanko.dartpdf` D-Bus name.
- Add blocking launch smoke tests for every desktop platform to CI and the
  release pipeline.

## 3.6.0

- Open documents in multiple native desktop windows and drag tabs between
  windows, with crash-safe session ownership and correct input routing.
- Bundle the new `dartpdf` command-line and MCP sidecar in desktop releases for
  inspecting PDFs, extracting bounded text, and listing forms or annotations.
- Sandbox the bundled command-line helper correctly in Mac App Store archives.
- Make annotation panels easier to navigate, keep selections visible across
  edits, and preserve FreeText opacity while editing and rendering.
- Preserve Bluebeam FreeText alignment, spacing, and caret placement.
- Fix stale page rendering after edits on macOS, reveal cloud-backed files in
  Finder reliably, and improve substituted text spacing on the web.

## 3.5.1

- Fix Open in Finder for PDFs stored in sandboxed OneDrive folders.
- Fix scanned MRC and JBIG2 pages whose text, background, or mask layers could
  be missing or opaque.
- Fix soft-masked images that could render as black blocks with Impeller or the
  optional GPU renderer.
- Fix Android document scans that returned a `content://` URI, and show the
  actual read-back error instead of treating every failure as cancellation.

## 3.5.0

- Large and visually dense PDFs stay responsive while scrolling, panning, and
  zooming, with the visible region sharpening before bounded background work.
- Fast navigation now moves through progressively clearer page previews rather
  than waiting on one final full-detail raster.
- Keep pages sharp and visible as they cross viewport edges, reduce redundant
  off-screen detail work, and make remote and web document loading faster and
  more memory-predictable.
- Add a live Canvas/flutter_gpu tile-backend switch to Developer tools, along
  with persistent texture/geometry ceilings and diagnostics for actual route,
  fallback reasons, compile/replay time, cache pressure, uploads/readbacks,
  and live resource leases. Export all GPU metrics in the JSON snapshot. PR
  web previews link to downloadable macOS, Windows, and Linux native builds so
  the real Impeller backend can be tested even though flutter_gpu has no web
  runtime. The ad-hoc macOS preview/release packages now omit the provisioned
  Keychain entitlement so macOS can launch them normally.

## 3.4.0

- Copy and paste annotations between open documents, save placed stamps back
  to the stamp collection, and show the selected annotation colour in the
  toolbar.
- Drop a PDF between page thumbnails to insert its pages at that exact
  position, and optionally show document chapters on the scrollbar.
- Improve proportional-font selection and substituted-font placement, keep
  touch selection menus aligned while zoomed, and hide page-colour editing in
  view mode.
- Improve tab-grid scrolling, trackpad pinch-out scrolling, progressive file
  access, and print-preview reliability.

## 3.3.1

- Changing annotation properties no longer creates a duplicate in PDFs that
  store annotation lists indirectly.
- Text colour changes now preserve embedded fonts, and cloud/polygon live
  previews retain the configured pattern scale.
- Multi-page reordering has clearer group feedback and moves the selected page
  set reliably.

## 3.3.0

- Pages you revisit can open immediately from full-resolution memory and disk
  caches, while optional idle warming prepares more pages before you navigate
  to them.
- Deep zoom is sharper on scanned and image-backed PDFs because visible tiles
  re-decode the source image at the requested detail.
- Touch panning responds sooner and works reliably from the canvas around a
  page. Rectangle corner radius is available in the properties panel, newly
  inserted PDF pages stay in view, and the floating toolbar no longer obscures
  the end of a document.
- Linux users can install from the preferred GPG-signed Flatpak repository or
  the secondary Snap package, with AppImage and portable archives retained as
  fallbacks.

## 3.2.0

- Page caching now adapts to device memory and system pressure, and the render
  pipeline avoids redundant full-page and detail work. Large and dense
  documents stay responsive while using a larger cache where the device can
  afford it.
- Third-party FreeText boxes and callouts render more faithfully, including
  wrapping, alignment, fills, borders, and leader lines. Multi-line text
  markups select only where their visible quads are painted.
- Fix loading pauses on macOS, keep remote session restoration responsive, and
  preserve Ctrl/Cmd-wheel zoom after drawing a Shift-constrained line.
- Add opt-in nightly Windows updates for users who want the newest fixes
  between stable releases.

## 3.1.1

- Smoother scrolling on large and visually dense PDFs, with the page renderer
  staying responsive through rapid mouse-wheel gestures.
- Page previews remain visible during fast scrolling and settle cleanly into
  full-detail renders, with fewer dropped frames.

## 3.1.0

- Scan documents straight into a PDF: scan to a new document or insert a scan
  into the open one, and take a photo with the camera on mobile.
- Never lose work to a crash: unsaved changes are mirrored in the background
  and restored when the document is reopened.
- New editing tools: hyperlinks (web and in-document), cropping for placed
  images, annotation lock/unlock, and keyboard shortcuts for every tool.
- Faithful overprint rendering — print-oriented PDFs that rely on overprint
  (knockouts, spot inks) now display the way they print.
- Pages reveal progressively as they render, and rendering is much faster on
  large or image-heavy files; search text is extracted in the background.
- Recent files can show as a grid of page thumbnails.
- Shrink a PDF's file size losslessly from the save flow.
- The app updates itself in place on desktop — "Update now" downloads and
  applies the new version without a browser visit.

## 3.0.0

- The app is now available in 10 languages, with full right-to-left layout
  for Arabic.
- More accurate overprint, blend-mode and soft-mask rendering.
- Hold Shift to draw straight lines, and set a default style for annotations.
- Redesigned, smoother document tabs.
- Faster rendering and lower memory use on large files.

## 2.1.0

- Reflow reading view: read a document as flowing text instead of fixed
  pages, with lazy scrolling, quick navigation, a remembered reading
  position, and a figure viewer for images and diagrams.
- Faster opening and rendering, especially on large or image-heavy files;
  saving an edit is proportional to the size of the change, and very wide
  drawings use less memory.
- Crisper hairlines, so fine linework stays legible when zoomed out.
- Better colour on gradients and indexed images; Symbol and ZapfDingbats
  characters render instead of empty boxes.

## 2.0.0

- Deep zoom now shows crisp detail on every platform: zoom past the normal
  limit and the visible area re-renders at full resolution instead of looking
  blurry.
- Large files and cloud documents open much faster — the first page appears
  while the rest of the file is still loading, instead of waiting for the whole
  download or read to finish.
- Digitally sign a document with one tap: create a signing identity in the app
  (self-signed, or keyless via Sigstore) and sign without setting up
  certificates by hand.
- Rearrange the workspace: side panels can be dragged and docked to any edge,
  placed side by side or grouped into tabs, and the layout is remembered.
  Press F12 for a developer-tools overlay.
- The font menu lists the document's own fonts and your recent picks, and the
  toolbar shows the actual embedded typeface.
- The annotation list supports multi-select (ctrl/shift) and a hover menu.
- Better colour accuracy for certain CMYK photos, and assorted mobile polish.

## 1.4.7

- Printing now goes through each platform's own print system, so
  documents that open here but trip up other engines print reliably —
  and printing no longer crashes the app on Windows.
- Scanned and image-heavy pages, especially large print exports, render
  much faster and use less memory; the app also frees cached images when
  the system is low on memory.
- Rectangle shapes can now have rounded corners, and dash and cloud
  patterns can be scaled independently of line thickness.
- Copy, cut, and paste whole pages in the page thumbnail view — including
  between open document tabs — with the usual keyboard shortcuts.
- The colour picker now shows a swatch grid with the colours you recently
  used and the colours already in the open document.
- Nudge a selected annotation with the arrow keys, add or remove points on
  polyline and polygon shapes, and recolour a pasted vector snapshot.
- Add a visible signature box when signing, showing the signer's name and
  details (and an optional handwritten-signature or logo graphic).
- Free-text boxes gain line spacing, letter spacing, width, and underline
  controls, and Save now works on a brand-new untitled document.

## 1.4.6

- Hover a document tab on desktop to preview the page before switching to it,
  and open a grid of all open documents to jump between them.
- Edit, style, and markup actions are now offered directly when you select text
  in a document.
- Tightened the desktop menus so more fits on screen without scrolling.
- Arabic search now matches text copied out of a page, marks and vowel signs
  stay attached to their letters when selecting or copying, and pasted Arabic
  renders with a bundled font.
- Large scanned pages open faster and use less memory.

## 1.4.5

- Correct Arabic and other right-to-left page-text extraction, selection, and
  copy ordering, including multi-word lines.

## 1.4.4

- Ship the regenerated editor web worker so browser builds include the current
  form and fragmented-strip rendering fixes.

## 1.4.3

- Enlarge the DartPDF corner badge on PDF document thumbnails so it remains
  recognizable at smaller Finder and Explorer icon sizes.
- Keep drag-time thickness, opacity, and measurement indicators aligned and
  consistently sized when the document is zoomed.
- Make form-field right-click select the field and move its edit, rename,
  conversion, delete, flatten, and style actions into the toolbar.
- Remove the redundant selected-text copy button from the desktop app header;
  keyboard and context-menu copy remain available.
- Add proper certificate-backed PAdES digital signatures from the app menu,
  using an RSA private key and X.509 certificate chain entirely in memory.
- Create new blank PDFs from page-size and orientation presets, including
  Ctrl/Cmd+N and correct unsaved-document handling.
- Make Save As adopt the selected filename and writable origin for subsequent
  saves while preserving the active editing and viewer sessions.

## 1.4.1

- Windows: Snapshots now copy to the system clipboard instead of failing with
  "Could not copy snapshot to clipboard". The desktop clipboard channel had no
  Windows handler, so the image never reached the OS clipboard.
- Mobile: Recent files and the last session now reopen without a fresh pick.
  Opened PDFs are snapshotted into the app's private store, so tapping a Recent
  entry (or relaunching) reopens the document directly instead of showing "Pick
  again to reopen".
- Add callout annotations and rich-text styling for in-place document text
  edits.
- Capture a local diagnostic log and attach it to feedback, making rendering
  and workflow issues easier to investigate without collecting user data.
- Greatly improve large CAD and illustration documents with adaptive retained
  rendering, visible-region prioritization, exact raster reuse, and off-thread
  strip planning on native and web.
- Keep page edges reachable after pinch gestures on Android and improve glyph
  and image sharpness while zooming and panning.
- Improve macOS document opening, branded PDF file icons, store/web marketing
  assets, and production web startup reliability.

## 1.4.0

- Add color processing for replacing document colors across selected pages or
  the full document, including multi-source selection, document color swatches,
  custom picker colors, transparent replacement, and background processing for
  larger files.
- Add full bookmark management, cloud polygon markups, freehand highlighting,
  stamp hover previews, stamp import/export, annotation apply-to-pages, and
  image export from selected PDF content.
- Improve desktop workflows with Open Recent, visible shortcut labels,
  feedback links, multi-file picker selection, and more reliable macOS
  open-with and OneDrive/security-scoped file access.
- Polish page and annotation navigation: hover-only desktop controls,
  arrow-key page navigation, page-grid click-to-select/double-click-to-open,
  and fixes for thumbnail/search layout overflow.
- Fix eraser misses across separate ink annotations, highlighter style leakage,
  color-lock handling, and several popup/menu layout issues.

## 1.3.2

- Editing polish from the 1.3.2 package suite: no-flicker annotation
  appearance updates, zoom-stable chrome, improved gesture rendering, right-click
  form-field editing, and more direct highlight styling.
- Custom stamps can now be built from vector templates with dynamic fields,
  saved signatures, image components, metadata, and configurable date/time
  placeholders.
- macOS release builds more reliably re-sign embedded native libraries.

## 1.3.1

- Text boxes can use installed platform fonts through the editor font menu;
  selected fonts are embedded so documents render and print consistently.
- Includes the 1.3.1 package-suite updates for custom editor toolbar chrome,
  OCR rasterization, rendering, annotation editing robustness, and interpreter
  color handling.

## 1.2.3

- Print the open document through the OS print dialog on every platform
  (browser print on the web), from ⌘P / Ctrl+P or the DartPDF menu.

## 1.2.2

- View rotation, deeper zoom, and smoother touch scrolling in the viewer.
- Free-text editing improvements: any embedded TrueType/OpenType font,
  paste-to-text-box, autosize, right-to-left text, and fixes for non-Latin
  glyphs and rotated pages.
- Background render worker preempts superseded jobs and recovers from a slow
  or silent worker, so large CAD drawings no longer hang while scrolling.
- Save As (Ctrl/Cmd+Shift+S), "Set up as default application", and "Open
  containing folder" in the tab context menu.
- Windows on-device OCR model path staging fix.
- Android: support 16 KB memory page sizes.
