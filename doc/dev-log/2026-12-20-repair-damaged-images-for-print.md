# Acrobat "The document could not be printed": repairing damaged images

A report: PDFs from a dart-pdf host opened and displayed fine in Acrobat, but
**File > Print** failed at once with "The document could not be printed".
The suspicion was the dart-pdf cover page and stamps. It was not.

## Diagnosis

There is no Acrobat for Linux, but **Adobe Reader 9.5.5 for Linux** still
downloads (`ardownload2.adobe.com/pub/adobe/reader/unix/9.x/9.5.5/enu/
AdbeRdr9.5.5-1_i386linux_enu.deb`) and runs headless:
`xvfb-run acroread -toPostScript -pairs in.pdf out.ps` drives Adobe's own
print path. A failed job writes no `.ps` at all, which is the same failure
Acrobat's dialog reports. It's a 2013 build, so treat it as strong evidence
rather than proof, but it failed and recovered in step with the fix below
on every file. Setup on Ubuntu noble: `dpkg --add-architecture i386`, then
`libgtk2.0-0:i386 libxml2:i386 libstdc++6:i386 libxt6:i386 libidn12:i386`
plus xvfb. `libgdk-pixbuf-xlib-2.0-0:i386` isn't in noble, so take it from
Debian bookworm's pool.

Bisecting with single-page cuts and `-start/-end` ranges pinned it to one
object: a **CCITT Group 4 image (2051x864) inside a markup tool's snapshot
stamp**. Its rows overrun `/Columns` (MuPDF: "overflow in 2d faxd"; poppler:
"CCITTFax row is wrong length (2053)"), and the stream ends in `0xFF`
filler. No `/Columns`, `/K`, `/EncodedByteAlign` or `/BlackIs1` variant
decodes it cleanly, so the data really is damaged. Replacing only that
object made Adobe print all 93 pages. A pdf-lib merge of the same packs,
which dart-pdf never wrote, failed on the same page. dart-pdf's own output
(cover, stamps, incremental page inserts) came through Adobe clean.

Things that looked suspicious and **weren't** the cause (Adobe prints
them): pages with no `/Contents` (annotation-only covers), annotations whose
`/P` names an orphan page object, zero-size stamps with non-embedded
Identity-H CID fonts at size 0, and 135 dangling named destinations.

## pdf_cos: `CcittDecoder.damaged` / `decodedRows`

The decoder was already lenient: it clamped overrunning runs to the width
and stopped on a coding error. It now *says* so. `damaged` is set inside
the existing clamp branches and the `_CodingError` catch, so well-formed
data runs exactly the same instructions as before. `decodedRows` counts
real rows, not the padding out to `rows`. Running out of data is not
reported as damage (`rows == 0` streams end that way legitimately); callers
that know `/Height` compare against `decodedRows`. The golden test now also
asserts that the encoder-built corpora (`well-formed`, `span-alignment`)
never read as damaged, because a false positive would re-encode a healthy
scan. A/B on the VM: decoding those corpora plus a 2400x3300 synthetic Group
4 page, 15 runs, alternating builds. Medians 6.43/6.55/6.53 ms with the
change against 6.47/6.58/6.45 ms without, which is noise.

## pdf_document: `PdfEditor.repairDamagedImages()` (`image_repair.dart`)

- Walks every image a page can draw: page resources, nested forms, tiling
  patterns, Type 3 font resources, `/SMask`/`/Mask` images, and every
  `/AP` state (N/R/D). The visited set resets per page, so a shared form
  credits its images to each page while cycles still end. Images are
  judged once by object number.
- CCITT only, for now: it decodes with `rows: /Height` (junk after the
  last row is never drawn, so it isn't damage) and flags `corrupt`
  (`damaged`) or `truncated` (`decodedRows < /Height`).
- The repair stores the decoder's output **verbatim** as FlateDecode under
  the same object number, so `/Decode`, `/ImageMask` and `/BlackIs1`
  polarity mean exactly what they did. Every dictionary entry carries over
  except the filter keys (and external-file keys). The pixels are the
  lenient reading this library always drew, so nothing changes on screen.
- A sound file stages nothing (`hasChanges` stays false), so a host can run
  it before every export. `save()` itself always appends an update
  section, even an empty one, so check `hasChanges` rather than comparing
  bytes.

Real packs: one damaged image each (the same snapshot, reused), found in
120-290 ms over 93 pages. Each fix adds about 8 KB.

## Not covered yet

Inline images (`BI`...`EI`), JBIG2 (MMR shares the CCITT decoder, but the
generic-region path has no damage report), truncated Flate/LZW sample data,
and DCT/JPX. None of these were tried against Adobe's print path. Wire the
pass into the host's export (Trax) so damaged images get rewritten before
users print.
