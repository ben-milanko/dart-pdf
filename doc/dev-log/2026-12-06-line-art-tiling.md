# Scanned line art: tile drawings past one image's size

## The miss

A 79-page Rasterex pack (2005, same producer as the original line-art file)
saved nothing with **Convert line art** on. Its page 61 is a 4110 x 1191 pt
sheet (about 1.45 m long) scanned at 400 dpi and written as 513,804
horizontal hairlines, a 19.4 MB content stream (3.5 MB deflated). Every scan
gate passed: both lattices fitted 100% (pitch 0.6425 under a 0.280164 CTM),
`0 w`, all segments lifted. The block was dropped by the bitmap cap: the mask
is 6443 x 22546 = 145 MP, over `_maxBitmapPixels` (128 MP). The pass skips a
block silently, so the survey also reported 0 unconverted strokes and the
dialog showed no hint.

## The fix (`compressor_line_art.dart`)

- The total cap went to 512 MP (64 MB of 1-bit samples, A0 at ~570 dpi).
  It now only bounds the pass's working memory.
- A block's bitmap is written as a grid of abutting `/ImageMask` tiles,
  each at most `pdfLineArtMaxTilePixels` (16 MP, Safari's canvas limit) and
  `pdfLineArtMaxTileEdge` (8192 px) on a side. Columns split on byte
  boundaries, so every tile row is a byte slice of the full bitmap. Tiles
  with nothing painted are dropped. One tile emits exactly the old
  `q fill M cm /Name Do Q`. Several tiles share the fill and each gets
  `q M cm /Name Do Q`.
- `CanvasPdfDevice.drawImage` already draws images without edge
  antialiasing, because scanners and PowerPoint write strips, so tiles
  leave no seam. Poppler shows none either.

`convertPdfScannedLineArt(maxTilePixels:, maxTileEdge:)` exposes the limits
for the test (`a drawing past the tile limits is written as abutting tiles`
reassembles the tiles by their placement and compares the result with the
single-image mask).

## Result on page 61

9 tiles (7520 x 2231 and smaller), about 300 KB of image in place of the
3.5 MB stream. The file went from 22.1 MB to 19.0 MB. Poppler at 400 dpi
matches the original except for 532k pixels, almost all one pixel at a run
end: a hairline covers its endpoint pixel, and the mask stops at the pixel
edge. Poppler also renders the page twice as fast (0.69 s to 0.34 s at 72 dpi).
Detection plus bitmap building costs about 1.4 s for the whole document on
the VM, against 155 ms to tokenize the page.
