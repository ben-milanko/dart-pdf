# Masked images: browser inflate and a faster soft-mask kernel

A scan under a soft mask (`raster-underlay-1p`, two 9460x2918 RGB images each
with an 8-bit `/SMask`) kept the web worker busy for 2-3.5 s before the page
appeared. About half was inflating 220 MB of samples in Dart, half the kernel
that premultiplies and box-filters them.

## Inflate

`_browserFlateTarget` accepts only plain gray/RGB and Indexed images, so
anything with an `/SMask`, and colour under a stencil `/Mask`, used the Dart
inflater. `_decodeWithBrowserInflatedPlanes` now handles every other Flate
image by changing only where the bytes come from: the browser inflates the base
and its masks, the planes are lent to the document for one call
(`CosDocument.withDecodedStreams`), and the serializer's own decode function
(`decodeCommandImage`) reads them. Same function, same bytes, same pixels; a
test compares whole records. The planes are dropped after each image.

`seedDecodedStreamData` could not do this: its cache holds 16 MB, so an 83 MB
base evicts the mask seeded before it.

A region record cannot attach the result to the request, because the serializer
would crop it again; it passes through `serializeCommands(decodedImages:)`.

A browser stream costs about 10 ms whatever it holds. My first cut used it from
1 MiB of samples and made a sheet of 145 masked 700x600 tiles record 50% slower
(1.6 -> 2.4 s). `_worthLendingPlane` estimates the Dart time from both the
sample and the compressed size and needs 20 ms.

## Kernel

`_scaledMaskedDirect8Region`'s soft-mask rows are now separate small functions.
Rows whose mask is 255 throughout are found four pixels at a time and summed
without reading the mask again, and dividing by a small cell is a multiply and
shift (checked against `~/` for every sum of every cell size it covers). Under
dart2js each image went from about 450 to 215 ms at 1980x1399; AOT from about
230 to 165 ms.

## Result

Chrome profile build, `zoom-hatch`, two runs each, order swapped, against the
build that already had the released-image fix:

| | worker, first record | page ready |
|---|---|---|
| raster-underlay-1p | 2,110-2,693 -> 1,275-1,344 ms | 5.7-6.5 -> 2.5-2.6 s |
| 47 masked 2048x1754 tiles | 3,280-3,515 -> 2,616-2,893 ms | - |
| 145 masked 700x600 tiles | 1,525-1,839 -> 1,687-1,781 ms (level) | - |

The tiled sheets come from `gen_cad_image_pdf.dart ... faithful2`.

On the underlay the main thread is busier over the run (2.3 -> 3.1 s, frames
over 16 ms 6 -> 22). The traces show why: before, the records for the zoomed-in
view came back after the zoom had moved on, so its sharp patch and its 4x tiles
were never drawn. Now they are, and each costs a raster. The largest single
frame is still the 2x tile slab, 440-520 ms before and after on software GL.
