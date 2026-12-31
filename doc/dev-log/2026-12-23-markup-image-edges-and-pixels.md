# The markup image covers its markups and sits on the screen's pixels

2026-12-22-flattened-markup-layer.md draws a resting layer of 64 or more
markups as one image. Checked on a Mac GPU, it changed how markups look in two
ways: anything past the page edge was cut off, and text paled and thin lines
softened after a zoom.

## Causes

- **Cut off:** the image was exactly the size of the page. The pictures it
  replaces are not clipped, and a markup may hang over the edge
  (2026-08-20-annotations-past-the-page-edge.md).
- **Soft:** the image started at the page's corner, but a zoom, and most
  scrolls, leave that corner part-way across a physical pixel. Every image
  pixel was then spread over its neighbours. At the opening zoom the corner is
  usually on a whole pixel, which is why the first screenshots matched.

## What changed

- The image covers the union of its markups' rectangles. A markup reaching more
  than a tenth of the page's longer side past the edge is drawn directly, so
  one stray markup cannot stretch the image.
- `_screenGrid` reads the layer's transform to the screen, and the image starts
  on a whole physical pixel at the exact scale each way. It is redone when the
  page comes to rest more than 0.05 px from where the image was made for, or at
  any other scale (there used to be 0.5% of slack).
- The request is `PdfRenderMotionClass.held`, so a scroll never pays for an
  image it is about to outrun. Until it rests, the old image is drawn as is.

Only the screen is involved. The layer never touches the document, so saved
files were not affected; a test holds that.

## Cost

Headless Chrome, software GL, plan-set-16p with 300 markups per sheet:

| | before | after |
|---|---|---|
| Pen, median raster per frame (6 runs) | 28.8-33.5 ms | 31.2-36.8 ms |
| Pen, 1,500 markups per sheet (3 runs) | 31.3-36.2 ms | 31.6-34.7 ms |
| Six scrolls that rest between pixels, time over 50 ms (3 runs) | 90-118 ms | 515-544 ms |
| Four zooms, longest frame gap (3 runs) | 41-60 ms | 39-47 ms |

The scroll figure is one redraw of the image, about 80 ms, after each stop. A
scroll that rests on a whole pixel costs nothing. Before the markup image,
every frame drew all the markups. Not measured on a real GPU.

Moving the image to the nearest whole pixel would avoid the redraw, but leaves
the markups up to half a pixel off the page.
