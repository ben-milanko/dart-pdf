# 2026-12-02 - /SMask honours its own /Decode

## Symptom

LibreOffice Impress exports (seen in a pitch-pack deck) drew every icon as a
dark block with the artwork punched out of it; iOS/Preview, poppler and
PDF.js drew the artwork. Each icon is a progressive DCT DeviceRGB base under a
Flate DeviceGray `/SMask` written with `/Decode [1 0]` and inverted samples
(0 = opaque). The JPEG's colour under the transparent area is the near-black
matte, so ignoring the array swapped artwork and background.

## Fix

- `pdfImageSoftMask` (pdf_graphics `image_pixels.dart`) now runs its result
  through `pdfApplySoftMaskDecode`, a 256-entry `[Dmin Dmax]` table built by
  `_softMaskDecodeTable` (null - and no copy - for the identity). It writes a
  fresh compact plane: the samples may be a cached stream decode, and a
  platform readback is strided RGBA.
- The `dart:ui` DCT-mask routes call it on what they read back:
  `_resolveDartUiMask` (both the accelerator and engine-codec branches) in
  `image_decoder.dart`, and the browser JPEG mask in
  `render_worker_web_entry.dart`.
- `_scaledMaskedDirect8Region` reads mask bytes raw, so it declines a
  non-identity soft-mask /Decode (its contract is byte-identity with the full
  decode). `_decodeSimpleSoftMaskImage` (GPU companion mask) already declined
  via `_isDefaultSoftMaskDecode`.

Stencil `/Mask` already honoured `/Decode [1 0]`; this was only the soft-mask
side. Tests: `image_pixels_test.dart` (portable + strided plane),
`image_masked_region_test.dart` (region kernel declines), and
`image_decoder_test.dart` (platform JPEG under a Flate and a DCT inverted
mask, drawn through `CanvasPdfDevice`). `tool/perf.sh gate` unchanged.
