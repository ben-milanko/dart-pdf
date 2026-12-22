/// The pure-Dart half of image-XObject decoding: everything that turns an
/// image stream into RGBA pixels without touching `dart:ui`.
///
/// This is `dart:ui`-free on purpose, so it runs on a bare worker - a native
/// background isolate, and (crucially) a Web Worker, which has no Flutter
/// engine at all. The `dart:ui` glue (the platform JPEG codec and
/// `decodeImageFromPixels`) lives one layer up in `dart_pdf_editor`'s
/// `image_decoder.dart`, which calls [decodePdfImagePixels] as a fast path and
/// reuses the exported helpers below for the residual JPEG path.
///
/// See `doc/render_worker_web.md` and issue #73: moving this decode off the UI
/// thread is what stops raster-heavy CAD sheets from blocking frames while the
/// page goes crisp.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:pdf_cos/pdf_cos.dart';
import 'package:pdf_cos/perf.dart';

import 'calibrated_color.dart';
import 'color.dart';
import 'color_context.dart';
import 'color_space.dart';
import 'icc.dart';
import 'unit_clamp.dart';

/// A fully decoded image: premultiplied RGBA8888, ready to hand straight to
/// `decodeImageFromPixels` with no further per-pixel work. [decodePdfImagePixels]
/// produces this for every image it can decode without the platform codec.
class PdfDecodedPixels {
  PdfDecodedPixels(this.rgba, this.width, this.height);

  /// Premultiplied RGBA, row-major, `width * height * 4` bytes.
  final Uint8List rgba;
  final int width;
  final int height;
}

/// Four-channel JPEG samples in PDF CMYK polarity (0 = no ink, 255 = full
/// ink), before the image XObject's colour space and `/Decode` are applied.
///
/// An embedding renderer may install [pdfDctCmykDecoder] to replace the
/// portable `package:image` entropy/IDCT stage with an accelerated codec. The
/// colour-management, masking, downsampling, and premultiplication pipeline
/// remains here, so accelerated and fallback decoders share PDF semantics.
final class PdfDctCmykSamples {
  const PdfDctCmykSamples(this.samples, this.width, this.height);

  final Uint8List samples;
  final int width;
  final int height;
}

/// Grayscale samples returned by a platform DCT accelerator.
final class PdfDctGraySamples {
  const PdfDctGraySamples(this.samples, this.width, this.height);

  final Uint8List samples;
  final int width;
  final int height;
}

/// Opaque RGBA samples returned by a platform DCT accelerator.
final class PdfDctRgbaSamples {
  const PdfDctRgbaSamples(this.samples, this.width, this.height);

  final Uint8List samples;
  final int width;
  final int height;
}

/// Synchronous accelerator seam for four-component DCT images.
///
/// The decoder may return the native JPEG dimensions or a smaller result near
/// [targetWidth] x [targetHeight]. Invalid output, exceptions, and null all
/// fall back to the pure-Dart decoder. The hook is isolate-local; render-worker
/// implementations must install it inside each worker.
typedef PdfDctCmykDecoder = PdfDctCmykSamples? Function(
  Uint8List jpegBytes, {
  int? targetWidth,
  int? targetHeight,
});

/// Optional four-component JPEG accelerator used by [decodePdfImageBase].
///
/// Null preserves the portable pure-Dart implementation. Renderers should set
/// this once at isolate/worker startup rather than changing it between calls.
PdfDctCmykDecoder? pdfDctCmykDecoder;

/// Optional grayscale JPEG accelerator, primarily for large `/SMask` images.
typedef PdfDctGrayDecoder = PdfDctGraySamples? Function(
  Uint8List jpegBytes, {
  int? targetWidth,
  int? targetHeight,
});

/// Isolate-local grayscale JPEG accelerator installed by the UI package.
PdfDctGrayDecoder? pdfDctGrayDecoder;

/// Optional RGB JPEG accelerator used by the `dart:ui` residual pipeline.
typedef PdfDctRgbaDecoder = PdfDctRgbaSamples? Function(
  Uint8List jpegBytes, {
  int? targetWidth,
  int? targetHeight,
});

/// Isolate-local RGB-to-RGBA JPEG accelerator installed by the UI package.
PdfDctRgbaDecoder? pdfDctRgbaDecoder;

/// Optional bulk converter for unmanaged DeviceCMYK samples.
///
/// The callback must implement the same SWOP-class transform as
/// [PdfColor.cmyk] and return opaque RGBA bytes. It is used only for identity
/// `/Decode`, no ICC profile, and no colour-key mask; all managed or keyed
/// images retain the portable per-pixel path below.
typedef PdfDeviceCmykToRgba = Uint8List? Function(Uint8List samples);

/// Isolate-local unmanaged DeviceCMYK bulk conversion accelerator.
PdfDeviceCmykToRgba? pdfDeviceCmykToRgba;

/// Optional exact box-filter accelerator for packed 8-bit component samples.
///
/// The callback must return `targetWidth * targetHeight * components` bytes
/// using the same integer-cell average as the portable implementation. Invalid
/// output, exceptions, and null all retain the pure-Dart fallback. Keeping the
/// hook here lets a renderer accelerate Flate masks and non-DCT colour planes,
/// not only samples produced by its JPEG codec.
typedef PdfComponentBoxDownsampler = Uint8List? Function(
  Uint8List samples,
  int width,
  int height,
  int components,
  int targetWidth,
  int targetHeight,
);

/// Isolate-local packed-component box-filter accelerator.
PdfComponentBoxDownsampler? pdfComponentBoxDownsampler;

/// A grayscale alpha plane lifted from an /SMask or stencil /Mask
/// (§11.6.5.2 / §8.9.6.3), to be baked into a base image's alpha channel.
class PdfImageSoftMask {
  PdfImageSoftMask(
    this.alpha,
    this.width,
    this.height, {
    this.matte,
    this.sampleStride = 1,
  }) : assert(sampleStride > 0);

  /// Bytes containing the mask samples. Normally this is a compact one-byte
  /// plane. A platform codec may instead expose an RGBA buffer with
  /// [sampleStride] 4; retaining that view avoids a full-image channel-copy
  /// before the mask is consumed.
  final Uint8List alpha;
  final int width;
  final int height;

  /// Distance in [alpha] between consecutive coverage samples. The coverage
  /// byte is always the first byte of each sample.
  final int sampleStride;

  /// The /Matte colour (§11.6.5.3) the base image was preblended against,
  /// as straight sRGB bytes `[r, g, b]`, or null when the mask carries no
  /// /Matte. When present, [pdfApplyImageAlpha] un-preblends each covered
  /// pixel so the matte fringe does not bleed at partially transparent edges.
  final List<int>? matte;
}

/// The base image samples decoded to straight-alpha RGBA, with **no** /SMask
/// or stencil /Mask applied yet. [decodePdfImageBase] produces this; the
/// caller bakes in the mask (which may need the platform codec for a DCT
/// /SMask) and premultiplies.
class PdfImageBase {
  PdfImageBase(this.rgba, this.width, this.height, {required this.opaque});

  /// Straight-alpha RGBA, row-major. Color-key /Mask transparency (§8.9.6.4)
  /// and /ImageMask stencil alpha are already written here; a soft/stencil
  /// /Mask is not.
  final Uint8List rgba;
  final int width;
  final int height;

  /// True when every base pixel is fully opaque (no color-key, not a stencil):
  /// premultiplication is then the identity, and a soft mask is the only thing
  /// that can introduce transparency.
  final bool opaque;
}

/// Decodes the base image samples of [stream] to straight-alpha RGBA, WITHOUT
/// applying any /SMask or stencil /Mask. Returns null for a non-CMYK DCTDecode
/// base (needs the platform codec) or an undecodable image.
///
/// CMYK JPEGs decode here (the component decode is pure, via `package:image`),
/// as do Flate/raw DeviceRGB/Gray/Indexed, CCITT, JBIG2, JPX, and /ImageMask
/// stencils. Splitting the base out lets the `dart:ui` layer pair a purely
/// decoded base with a DCT-encoded soft mask (e.g. a CMYK image under a JPEG
/// /SMask) without re-decoding the base.
///
/// [targetWidth]/[targetHeight] may request a smaller base. For the expensive
/// 8-bit Separation/DeviceN and CMYK paths, component samples are reduced
/// before the tint/ICC/device conversion, so a masked page image does not
/// allocate and colour-convert a native RGBA surface merely to shrink it one
/// layer up. Other formats retain their established full-resolution decode.
PdfImageBase? decodePdfImageBase(
  CosDocument cos,
  CosStream stream, {
  int? targetWidth,
  int? targetHeight,
  bool luminosityMask = false,
}) {
  final dict = stream.dictionary;
  final filters = pdfImageFilters(cos, dict);
  final isMask = cos.resolve(dict['ImageMask']) == const CosBoolean(true);

  // A color-key /Mask (an array of sample ranges, §8.9.6.4) is the only thing
  // besides an /SMask or stencil /Mask that can turn a base pixel transparent.
  final colorKeyed = cos.resolve(dict['Mask']) is CosArray;

  final dctName = filters.contains('DCTDecode')
      ? 'DCTDecode'
      : filters.contains('DCT')
          ? 'DCT'
          : null;
  if (!isMask && dctName != null) {
    // undo any wrapping filters (e.g. [/FlateDecode /DCTDecode])
    final jpeg = cos.decodeStreamData(stream, stopBeforeFilter: dctName);
    final family = pdfImageColorFamily(cos, dict);
    // A platform JPEG codec returns display RGB and discards the source gray
    // sample. That is fine for an unmanaged page, but a PDF/X OutputIntent
    // defines DeviceGray as the output condition's K-only ramp. Decode the Y
    // plane portably while that context is active so an 8-bit JPEG reference
    // and a 16-bit Flate test image take the same colour transform (GWG183).
    if (family == 'DeviceGray' &&
        (luminosityMask ||
            PdfColorContext.forDocument(cos).outputProfile != null)) {
      final gray = _decodeDctGray(
        jpeg,
        targetWidth: targetWidth,
        targetHeight: targetHeight,
      );
      if (gray == null) return null;
      final rgba = _toRgba(
        cos,
        dict,
        gray.samples,
        gray.width,
        gray.height,
        8,
        icc: _iccProfileFor(cos, dict),
        luminosityMask: luminosityMask,
      );
      if (rgba == null) return null;
      return PdfImageBase(rgba, gray.width, gray.height, opaque: !colorKeyed);
    }
    if (family != 'DeviceCMYK') {
      return null; // non-CMYK JPEG → platform codec
    }
    final cmyk = _decodeDctCmyk(
      jpeg,
      targetWidth: targetWidth,
      targetHeight: targetHeight,
    );
    if (cmyk == null) return null;
    final colorT0 = PdfPerf.begin();
    final rgba = _toRgba(
      cos,
      dict,
      cmyk.samples,
      cmyk.width,
      cmyk.height,
      8,
      icc: _iccProfileFor(cos, dict),
    );
    PdfPerf.end(PdfPerfPhase.imageColorConvert, colorT0);
    if (rgba == null) return null;
    return PdfImageBase(rgba, cmyk.width, cmyk.height, opaque: !colorKeyed);
  }

  if (filters.contains('JPXDecode')) {
    // A smaller requested base skips JPX resolution levels, as the unmasked
    // scaled path does: a masked scan layer (MRC copier output puts every
    // page's colour under a stencil) otherwise ran the full entropy decode and
    // wavelet only to be shrunk one layer up. Never for /Indexed - its samples
    // are palette indices, which must not be resolution-averaged.
    final reduce = targetWidth == null ||
            targetHeight == null ||
            luminosityMask ||
            pdfImageColorFamily(cos, dict) == 'Indexed'
        ? 0
        : _jpxReduceLevels(_intOf(cos.resolve(dict['Width'])),
            _intOf(cos.resolve(dict['Height'])), targetWidth, targetHeight);
    final jpx = JpxDecoder.decode(
        cos.decodeStreamData(stream, stopBeforeFilter: 'JPXDecode'),
        reduceLevels: reduce);
    if (jpx == null) return null;
    // An /Indexed JPX carries palette indices in its single component, not
    // colour: the samples must run through the lookup table, exactly as a raw
    // /Indexed image does. Treating them as gray paints the raw index value -
    // for a single-entry palette (hival 0) that is index 0 → solid black,
    // which is how GWG170/GWG172 rendered a black square over the "no X must
    // be visible" marker (issue #431).
    final rgba = pdfImageColorFamily(cos, dict) == 'Indexed'
        ? _jpxIndexedToRgba(cos, dict, jpx)
        : _jpxToRgba(cos, jpx, intent: _imageRenderingIntent(cos, dict));
    if (rgba == null) return null;
    // The mappers write alpha 255 throughout (JPX carries no color key).
    return PdfImageBase(rgba, jpx.width, jpx.height, opaque: true);
  }

  // CCITTFaxDecode runs as a regular stream filter (pure-Dart decoder in
  // pdf_cos) and lands here as 1-bit gray samples.
  final width = _intOf(cos.resolve(dict['Width']));
  final height = _intOf(cos.resolve(dict['Height']));
  if (width <= 0 || height <= 0) return null;
  final bits = _intOf(cos.resolve(dict['BitsPerComponent']), fallback: 8);
  final Uint8List data;
  if (filters.contains('JBIG2Decode')) {
    final decoded = Jbig2Decoder.decode(
      data: cos.decodeStreamData(stream, stopBeforeFilter: 'JBIG2Decode'),
      globals: _jbig2Globals(cos, dict),
      width: width,
      height: height,
    );
    if (decoded == null) return null;
    data = decoded;
  } else {
    data = cos.decodeStreamData(stream);
  }

  final family = pdfImageColorFamily(cos, dict);
  // An opaque, unmasked /Indexed image asked for a smaller base is averaged
  // straight out of its palette: the box filter over the expanded pixels is a
  // sum of palette entries, so the native RGBA surface (and its second read in
  // the downsample) never needs to exist. A masked image keeps the native base
  // its compositing paths expect.
  if (targetWidth != null &&
      targetHeight != null &&
      !isMask &&
      !colorKeyed &&
      !luminosityMask &&
      family == 'Indexed' &&
      cos.resolve(dict['SMask']) is! CosStream &&
      cos.resolve(dict['Mask']) is! CosStream) {
    final colorT0 = PdfPerf.begin();
    final scaled = _indexedToRgbaDownsampled(
        cos, dict, data, width, height, bits, targetWidth, targetHeight);
    PdfPerf.end(PdfPerfPhase.imageColorConvert, colorT0);
    if (scaled != null) {
      return PdfImageBase(scaled.rgba, scaled.width, scaled.height,
          opaque: true);
    }
  }
  final alternate = _alternateColorSpaceFor(cos, dict);
  final components = alternate?.channels ??
      switch (family) {
        'DeviceCMYK' => 4,
        _ => 0,
      };
  final shouldScale = targetWidth != null &&
      targetHeight != null &&
      !isMask &&
      !colorKeyed &&
      bits == 8 &&
      components > 0 &&
      (family == 'Separation' || family == 'DeviceN' || family == 'DeviceCMYK');
  final colorT0 = PdfPerf.begin();
  final converted = shouldScale
      ? _convertAndDownsampleRgba(
          cos,
          dict,
          data,
          width,
          height,
          bits,
          components,
          targetWidth,
          targetHeight,
        )
      : null;
  final rgba = converted?.rgba ??
      (isMask
          ? _stencilToRgba(cos, dict, data, width, height)
          : _toRgba(cos, dict, data, width, height, bits,
              icc: _iccProfileFor(cos, dict), luminosityMask: luminosityMask));
  PdfPerf.end(PdfPerfPhase.imageColorConvert, colorT0);
  if (rgba == null) return null;
  // An /ImageMask decodes to a stencil with real (0/255) alpha.
  return PdfImageBase(
      rgba, converted?.width ?? width, converted?.height ?? height,
      opaque: !isMask && !colorKeyed);
}

/// Converts nonlinear ink spaces before box filtering, matching the historical
/// full-RGBA decode byte-for-byte without retaining that full RGBA surface.
///
/// Separation/DeviceN tint transforms, ICC profiles, and the DeviceCMYK
/// polynomial do not commute with averaging: converting the average component
/// tuple is not the same colour as averaging the converted source pixels. The
/// former was faster but visibly shifted raster artwork and failed the Ghent
/// overprint baselines. Convert bounded stripes of source rows, box-filter all
/// output rows fed by each stripe, then release it. A stripe amortizes tint/
/// ICC lookup construction across many output rows without retaining the full
/// native RGBA image. Peak temporary RGBA is bounded to about 4 MiB (or one
/// source-to-output row group when that alone is larger), while the output
/// remains identical to
/// `downsamplePdfDecodedPixels(decodePdfImagePixels(...))` for opaque bases.
({Uint8List rgba, int width, int height})? _convertAndDownsampleRgba(
  CosDocument cos,
  CosDictionary dict,
  Uint8List samples,
  int sourceWidth,
  int sourceHeight,
  int bits,
  int components,
  int targetWidth,
  int targetHeight,
) {
  if (bits != 8 ||
      components <= 0 ||
      samples.length < sourceWidth * sourceHeight * components ||
      targetWidth <= 0 ||
      targetHeight <= 0 ||
      (targetWidth >= sourceWidth && targetHeight >= sourceHeight)) {
    return null;
  }
  final width = targetWidth.clamp(1, sourceWidth);
  final height = targetHeight.clamp(1, sourceHeight);
  final output = Uint8List(width * height * 4);
  final icc = _iccProfileFor(cos, dict);
  const maxStripeBytes = 4 * 1024 * 1024;
  final maxStripeRows = math.max(1, maxStripeBytes ~/ (sourceWidth * 4));
  var targetY = 0;

  while (targetY < height) {
    final stripeTargetY0 = targetY;
    final stripeSourceY0 = stripeTargetY0 * sourceHeight ~/ height;
    var stripeTargetY1 = stripeTargetY0 + 1;
    while (stripeTargetY1 < height) {
      final nextSourceY1 = (stripeTargetY1 + 1) * sourceHeight ~/ height;
      if (nextSourceY1 - stripeSourceY0 > maxStripeRows) break;
      stripeTargetY1++;
    }
    final stripeSourceY1 = stripeTargetY1 * sourceHeight ~/ height;
    final stripeSamples = Uint8List.sublistView(
      samples,
      stripeSourceY0 * sourceWidth * components,
      stripeSourceY1 * sourceWidth * components,
    );
    final stripeHeight = stripeSourceY1 - stripeSourceY0;
    final converted = _toRgba(
      cos,
      dict,
      stripeSamples,
      sourceWidth,
      stripeHeight,
      bits,
      icc: icc,
    );
    if (converted == null) return null;

    for (; targetY < stripeTargetY1; targetY++) {
      final sourceY0 = targetY * sourceHeight ~/ height;
      final sourceY1 = (targetY + 1) * sourceHeight ~/ height;
      final localSourceY0 = sourceY0 - stripeSourceY0;
      final localSourceY1 = sourceY1 - stripeSourceY0;
      var outputOffset = targetY * width * 4;
      for (var targetX = 0; targetX < width; targetX++) {
        final sourceX0 = targetX * sourceWidth ~/ width;
        final sourceX1 = (targetX + 1) * sourceWidth ~/ width;
        var red = 0, green = 0, blue = 0, alpha = 0, count = 0;
        for (var row = localSourceY0; row < localSourceY1; row++) {
          var sourceOffset = (row * sourceWidth + sourceX0) * 4;
          for (var sourceX = sourceX0; sourceX < sourceX1; sourceX++) {
            red += converted[sourceOffset];
            green += converted[sourceOffset + 1];
            blue += converted[sourceOffset + 2];
            alpha += converted[sourceOffset + 3];
            sourceOffset += 4;
            count++;
          }
        }
        output[outputOffset] = red ~/ count;
        output[outputOffset + 1] = green ~/ count;
        output[outputOffset + 2] = blue ~/ count;
        output[outputOffset + 3] = alpha ~/ count;
        outputOffset += 4;
      }
    }
  }
  return (rgba: output, width: width, height: height);
}

({Uint8List samples, int width, int height}) _targetSizedColorSamples(
  Uint8List samples,
  int width,
  int height,
  int components,
  int? targetWidth,
  int? targetHeight,
) {
  if (targetWidth == null ||
      targetHeight == null ||
      targetWidth <= 0 ||
      targetHeight <= 0 ||
      (targetWidth >= width && targetHeight >= height) ||
      samples.length < width * height * components) {
    return (samples: samples, width: width, height: height);
  }
  final tw = targetWidth.clamp(1, width);
  final th = targetHeight.clamp(1, height);
  final accelerator = pdfComponentBoxDownsampler;
  if (accelerator != null) {
    try {
      final accelerated = accelerator(
        samples,
        width,
        height,
        components,
        tw,
        th,
      );
      if (accelerated != null && accelerated.length == tw * th * components) {
        return (samples: accelerated, width: tw, height: th);
      }
    } catch (_) {
      // Acceleration is opportunistic; retain the exact portable reducer.
    }
  }
  final out = Uint8List(tw * th * components);
  final sums = Int32List(components);
  var di = 0;
  for (var ty = 0; ty < th; ty++) {
    final sy0 = ty * height ~/ th;
    var sy1 = (ty + 1) * height ~/ th;
    if (sy1 <= sy0) sy1 = sy0 + 1;
    for (var tx = 0; tx < tw; tx++) {
      final sx0 = tx * width ~/ tw;
      var sx1 = (tx + 1) * width ~/ tw;
      if (sx1 <= sx0) sx1 = sx0 + 1;
      sums.fillRange(0, components, 0);
      var count = 0;
      for (var sy = sy0; sy < sy1; sy++) {
        var si = (sy * width + sx0) * components;
        for (var sx = sx0; sx < sx1; sx++) {
          for (var c = 0; c < components; c++) {
            sums[c] += samples[si + c];
          }
          si += components;
          count++;
        }
      }
      for (var c = 0; c < components; c++) {
        out[di++] = sums[c] ~/ count;
      }
    }
  }
  return (samples: out, width: tw, height: th);
}

/// Decodes an image XObject [stream] to premultiplied, codec-ready RGBA
/// **purely** (no `dart:ui`), or returns null when the platform JPEG codec is
/// needed - a non-CMYK DCTDecode base, or any image paired with a DCTDecode-
/// encoded base - or the image can't be decoded. DCT grayscale soft masks are
/// decoded portably through `package:image`, so a Flate/CMYK base under one can
/// stay entirely on a render worker. On null the caller falls back to the
/// `dart:ui` decode path ([decodePdfImageBase] + the codec).
PdfDecodedPixels? decodePdfImagePixels(CosDocument cos, CosStream stream,
    {bool luminosityMask = false}) {
  final dict = stream.dictionary;
  final isStencil = cos.resolve(dict['ImageMask']) == const CosBoolean(true);

  final base = decodePdfImageBase(cos, stream, luminosityMask: luminosityMask);
  if (base == null) return null;

  if (isStencil) {
    // A stencil's alpha is already in base.rgba; no soft mask applies.
    return _finish(base.rgba, base.width, base.height, hasAlpha: true);
  }
  final mask = pdfImageSoftMask(cos, dict) ?? pdfImageStencilMask(cos, dict);
  // A declared DCT mask that failed the portable JPEG decoder is not the same
  // as no mask. Let the dart:ui layer try its platform codec instead of
  // silently painting the base opaque.
  if (mask == null && pdfImageDctSoftMaskBytes(cos, dict) != null) return null;
  if (mask == null) {
    return _finish(base.rgba, base.width, base.height, hasAlpha: !base.opaque);
  }
  final m = pdfApplyImageAlpha(
    base.rgba,
    base.width,
    base.height,
    mask,
    premultiply: true,
  );
  return PdfDecodedPixels(m.$1, m.$2, m.$3);
}

/// A rectangular source-pixel region of an image, in the top-left origin of
/// decoded samples (the same coordinates a decode produces). Hand one to
/// [decodePdfImage] to decode only the visible slice of a large raster.
class PdfImageRegion {
  const PdfImageRegion(
      this.sourceX, this.sourceY, this.sourceWidth, this.sourceHeight);

  final int sourceX;
  final int sourceY;
  final int sourceWidth;
  final int sourceHeight;
}

/// Decodes image XObject [stream] to premultiplied, codec-ready RGBA by
/// stating *what pixels you want*, not which decoder can produce them:
///
///  * [region] - decode only this source-pixel rectangle (deep-zoom detail
///    renders that must not ship the whole raster underlay).
///  * [targetWidth]/[targetHeight] - the display size to decode to; a target
///    smaller than the source (or region) avoids expanding a huge native
///    raster only to downsample it. Omit both to decode at native size.
///  * [samplesAreDecoded] - [stream.rawBytes] already contains decoded samples
///    supplied by a platform decompressor. This is false for normal PDF image
///    streams so unfiltered document images keep the established full-decode
///    resampling path.
///
/// The façade picks the narrowest fast path that fits - region-scaled,
/// whole-image scaled, or a plain full decode - and, when that fast path
/// can't handle the stream (a stacked filter, an Indexed-8/ICC/Lab space, a
/// 16-bit image, or a masked one outside the exact masked kernel's shapes; the
/// fast paths only cover single-filter Flate/CCITT, explicitly pre-decoded
/// samples, and - for a region or a whole-image downscale alike - an 8-bit
/// DeviceRGB/DeviceGray Flate image under a same-size stencil /Mask or 8-bit
/// /SMask), transparently falls back to a full decode cropped and downsampled
/// to the request. That fall-back-and-downscale policy used to be copied into
/// each caller.
///
/// Returns null only when even the full pure-Dart decode can't produce pixels
/// - a non-CMYK DCTDecode base, or an image under a DCT-encoded /SMask, needs
/// the platform JPEG codec. Those callers decode the base via
/// [decodePdfImageBase] and pair it with the platform codec one layer up.
PdfDecodedPixels? decodePdfImage(
  CosDocument cos,
  CosStream stream, {
  PdfImageRegion? region,
  int? targetWidth,
  int? targetHeight,
  bool samplesAreDecoded = false,
  bool luminosityMask = false,
}) {
  if (luminosityMask) {
    final full = decodePdfImagePixels(cos, stream, luminosityMask: true);
    if (full == null) return null;
    if (region != null) {
      return cropDownsamplePdfDecodedPixels(
        full,
        region.sourceX,
        region.sourceY,
        region.sourceWidth,
        region.sourceHeight,
        targetWidth ?? region.sourceWidth,
        targetHeight ?? region.sourceHeight,
      );
    }
    if (targetWidth != null && targetHeight != null) {
      return downsamplePdfDecodedPixels(full, targetWidth, targetHeight);
    }
    return full;
  }
  if (region != null) {
    final tw = targetWidth ?? region.sourceWidth;
    final th = targetHeight ?? region.sourceHeight;
    final fast = decodePdfImagePixelsRegionScaled(
      cos,
      stream,
      region.sourceX,
      region.sourceY,
      region.sourceWidth,
      region.sourceHeight,
      tw,
      th,
      samplesAreDecoded: samplesAreDecoded,
    );
    if (fast != null) return fast;
    final full = decodePdfImagePixels(cos, stream);
    if (full == null) return null;
    return cropDownsamplePdfDecodedPixels(
      full,
      region.sourceX,
      region.sourceY,
      region.sourceWidth,
      region.sourceHeight,
      tw,
      th,
    );
  }

  if (targetWidth != null && targetHeight != null) {
    final fast = decodePdfImagePixelsScaled(
      cos,
      stream,
      targetWidth,
      targetHeight,
      samplesAreDecoded: samplesAreDecoded,
    );
    if (fast != null) return fast;
    final targeted = _decodePdfImagePixelsTargeted(
      cos,
      stream,
      targetWidth,
      targetHeight,
    );
    if (targeted != null) return targeted;
    final full = decodePdfImagePixels(cos, stream);
    if (full == null) return null;
    return downsamplePdfDecodedPixels(full, targetWidth, targetHeight);
  }

  return decodePdfImagePixels(cos, stream);
}

/// Target-aware form of the general portable decode.
///
/// The narrow scaled fast paths above intentionally decline alternate colour
/// spaces and masked images. Falling straight back to [decodePdfImagePixels]
/// used to throw the requested size away: a display-sized render of a press
/// JPEG or DeviceN/Flate image under a soft mask expanded and colour-converted
/// every native sample, composited every native pixel, and only then shrank
/// the RGBA result. Keep those general PDF semantics, but pass the target into
/// the base and mask halves before they meet.
///
/// A masked 8-bit DeviceRGB/DeviceGray Flate image (a CAD tile under its
/// stencil /Mask, an underlay under its soft mask) takes the exact single-pass
/// kernel instead, which is the full decode box-filtered to the target. The
/// halves-then-composite path point-samples a target-sized mask onto the
/// native base, so along mask edges it averaged in base colour the mask hides
/// (and disagreed with the deep-zoom slices, which are the full decode); the
/// kernel is also several times cheaper, since it never builds the native
/// RGBA surface.
PdfDecodedPixels? _decodePdfImagePixelsTargeted(
  CosDocument cos,
  CosStream stream,
  int targetWidth,
  int targetHeight,
) {
  final dict = stream.dictionary;
  final isStencil = cos.resolve(dict['ImageMask']) == const CosBoolean(true);
  if (!isStencil &&
      (cos.resolve(dict['Mask']) is CosStream ||
          cos.resolve(dict['SMask']) is CosStream)) {
    final width = _intOf(cos.resolve(dict['Width']));
    final height = _intOf(cos.resolve(dict['Height']));
    if (targetWidth < width || targetHeight < height) {
      final exact = _scaledMaskedDirect8Region(cos, stream, width, height, 0, 0,
          width, height, targetWidth, targetHeight);
      if (exact != null) return exact;
    }
  }
  final base = decodePdfImageBase(
    cos,
    stream,
    targetWidth: targetWidth,
    targetHeight: targetHeight,
  );
  if (base == null) return null;

  PdfDecodedPixels decoded;
  if (isStencil) {
    decoded = _finish(base.rgba, base.width, base.height, hasAlpha: true);
  } else {
    final mask = pdfImageSoftMask(
          cos,
          dict,
          targetWidth: targetWidth,
          targetHeight: targetHeight,
        ) ??
        pdfImageStencilMask(
          cos,
          dict,
          targetWidth: targetWidth,
          targetHeight: targetHeight,
        );
    if (mask == null && pdfImageDctSoftMaskBytes(cos, dict) != null) {
      return null;
    }
    if (mask == null) {
      decoded = _finish(
        base.rgba,
        base.width,
        base.height,
        hasAlpha: !base.opaque,
      );
    } else {
      final applied = pdfApplyImageAlpha(
        base.rgba,
        base.width,
        base.height,
        mask,
        premultiply: true,
      );
      decoded = PdfDecodedPixels(applied.$1, applied.$2, applied.$3);
    }
  }

  if (decoded.width == targetWidth && decoded.height == targetHeight) {
    return decoded;
  }
  return downsamplePdfDecodedPixels(decoded, targetWidth, targetHeight);
}

/// Crops premultiplied [decoded] to the source rectangle and downsamples it to
/// [targetWidth]×[targetHeight]. Returns null when the rectangle falls outside
/// [decoded]. Shared by [decodePdfImage]'s full-decode fallback and callers
/// that already hold a decoded image to slice (a cached whole-image raster).
PdfDecodedPixels? cropDownsamplePdfDecodedPixels(
  PdfDecodedPixels decoded,
  int sourceX,
  int sourceY,
  int sourceWidth,
  int sourceHeight,
  int targetWidth,
  int targetHeight,
) {
  if (sourceX < 0 ||
      sourceY < 0 ||
      sourceWidth <= 0 ||
      sourceHeight <= 0 ||
      sourceX + sourceWidth > decoded.width ||
      sourceY + sourceHeight > decoded.height) {
    return null;
  }
  var tw = targetWidth < 1 ? 1 : targetWidth;
  var th = targetHeight < 1 ? 1 : targetHeight;
  if (tw >= sourceWidth && th >= sourceHeight) {
    final cropped = Uint8List(sourceWidth * sourceHeight * 4);
    final srcStride = decoded.width * 4;
    final rowBytes = sourceWidth * 4;
    for (var y = 0; y < sourceHeight; y++) {
      final srcOffset = (sourceY + y) * srcStride + sourceX * 4;
      final dstOffset = y * rowBytes;
      cropped.setRange(
          dstOffset, dstOffset + rowBytes, decoded.rgba, srcOffset);
    }
    return PdfDecodedPixels(cropped, sourceWidth, sourceHeight);
  }
  if (tw > sourceWidth) tw = sourceWidth;
  if (th > sourceHeight) th = sourceHeight;

  // Fused crop + box-filter downsample: reads directly from [decoded.rgba]
  // without allocating an intermediate cropped RGBA buffer.
  final scaleT0 = PdfPerf.begin();
  try {
    final src = decoded.rgba;
    final fullW = decoded.width;
    final dst = Uint8List(tw * th * 4);
    var di = 0;
    for (var ty = 0; ty < th; ty++) {
      final sy0 = sourceY + ty * sourceHeight ~/ th;
      var sy1 = sourceY + (ty + 1) * sourceHeight ~/ th;
      if (sy1 <= sy0) sy1 = sy0 + 1;
      for (var tx = 0; tx < tw; tx++) {
        final sx0 = sourceX + tx * sourceWidth ~/ tw;
        var sx1 = sourceX + (tx + 1) * sourceWidth ~/ tw;
        if (sx1 <= sx0) sx1 = sx0 + 1;
        var r = 0, g = 0, b = 0, a = 0, n = 0;
        for (var sy = sy0; sy < sy1; sy++) {
          var si = (sy * fullW + sx0) * 4;
          for (var sx = sx0; sx < sx1; sx++) {
            r += src[si];
            g += src[si + 1];
            b += src[si + 2];
            a += src[si + 3];
            si += 4;
            n++;
          }
        }
        dst[di] = r ~/ n;
        dst[di + 1] = g ~/ n;
        dst[di + 2] = b ~/ n;
        dst[di + 3] = a ~/ n;
        di += 4;
      }
    }
    return PdfDecodedPixels(dst, tw, th);
  } finally {
    PdfPerf.end(PdfPerfPhase.imageDownsample, scaleT0);
  }
}

/// Decodes a simple Flate/raw or CCITT image directly to
/// [targetWidth]×[targetHeight], or returns null when the stream needs the full
/// general decoder.
///
/// This is the first region/tile-decode fast path for CAD sheets split into
/// many large Flate tiles: the worker already knows the capped display size,
/// so expanding a 2048×2048 tile to native RGBA and then downsampling it wastes
/// both CPU and memory. The implementation is deliberately narrow and
/// correctness-first: RGB/gray 8-bit streams with identity decode and no masks,
/// plus 1-bit gray, Indexed, and /ImageMask streams. The 1-bit route matters
/// especially for large CCITT scans: the filter expands to a compact packed
/// bitmap, which can be averaged straight into the display raster without
/// ever allocating the native-size RGBA buffer. Everything else falls back to
/// [decodePdfImagePixels]. A masked image is declined here even where the
/// region kernel could take it: [decodePdfImage] sends a whole-image masked
/// downscale through its targeted path instead.
PdfDecodedPixels? decodePdfImagePixelsScaled(
  CosDocument cos,
  CosStream stream,
  int targetWidth,
  int targetHeight, {
  bool samplesAreDecoded = false,
}) {
  final dict = stream.dictionary;
  final width = _intOf(cos.resolve(dict['Width']));
  final height = _intOf(cos.resolve(dict['Height']));
  final jpx = _decodeJpxScaled(
      cos, stream, dict, width, height, targetWidth, targetHeight);
  if (jpx != null) return jpx;
  return decodePdfImagePixelsRegionScaled(
      cos, stream, 0, 0, width, height, targetWidth, targetHeight,
      wholeImageOnlyIfDownscaled: true, samplesAreDecoded: samplesAreDecoded);
}

/// Decodes a plain (colour, unmasked, non-Indexed) JPXDecode image at a reduced
/// resolution level when it is shown much smaller than native, then box-filters
/// that already-small raster to the exact target. This is PDFium's `cp_reduce`
/// (OpenJPEG `resolution_levels_to_skip`): rather than fully decoding ~O(pixels)
/// and discarding most of it in the downsample, the JPX decoder skips the
/// entropy decode and inverse wavelet of the finest resolutions.
///
/// Returns null - and the caller falls back to a full decode - for anything the
/// reduced path deliberately does not cover: non-JPX streams, an image not
/// meaningfully downscaled, Indexed palettes (the samples are palette indices,
/// not colour, so they must never be resolution-averaged), and masked images
/// (a stencil/soft mask would have to be reduced in lockstep). Correctness over
/// coverage: the omitted cases are exactly the ones where a reduced luminance
/// plane would be wrong, not merely slower.
PdfDecodedPixels? _decodeJpxScaled(
  CosDocument cos,
  CosStream stream,
  CosDictionary dict,
  int width,
  int height,
  int targetWidth,
  int targetHeight,
) {
  if (width <= 0 || height <= 0 || targetWidth <= 0 || targetHeight <= 0) {
    return null;
  }
  if (!pdfImageFilters(cos, dict).contains('JPXDecode')) return null;
  if (cos.resolve(dict['ImageMask']) == const CosBoolean(true)) return null;
  if (dict.containsKey('SMask') || dict.containsKey('Mask')) return null;
  if (pdfImageColorFamily(cos, dict) == 'Indexed') return null;

  final reduce = _jpxReduceLevels(width, height, targetWidth, targetHeight);
  if (reduce < 1) return null;

  final jpx = JpxDecoder.decode(
      cos.decodeStreamData(stream, stopBeforeFilter: 'JPXDecode'),
      reduceLevels: reduce);
  if (jpx == null) return null;
  final rgba = _jpxToRgba(cos, jpx, intent: _imageRenderingIntent(cos, dict));
  if (rgba == null) return null;
  // JPX carries no colour key; the mapper writes opaque alpha throughout.
  final decoded = _finish(rgba, jpx.width, jpx.height, hasAlpha: false);
  return downsamplePdfDecodedPixels(decoded, targetWidth, targetHeight);
}

/// JPX resolution levels to skip for a [width]x[height] image wanted at
/// [targetWidth]x[targetHeight]: the most that still leave the reduced image
/// (ceil(w / 2^r) x ceil(h / 2^r), how JPX sizes a resolution level) at least
/// as large as the target on both axes, so the box filter after it only ever
/// shrinks. Comparing against the reduced size rather than requiring
/// w / tw >= 2 matters at exactly half size: an odd-width image shown at
/// ceil(w / 2) has a ratio just under 2 and used to miss the reduce entirely,
/// paying for a full decode it then threw away. The decoder clamps the result
/// to the codestream's decomposition depth.
int _jpxReduceLevels(int width, int height, int targetWidth, int targetHeight) {
  if (width <= 0 || height <= 0 || targetWidth <= 0 || targetHeight <= 0) {
    return 0;
  }
  int ceilShift(int value, int shift) => (value + (1 << shift) - 1) >> shift;
  var reduce = 0;
  while (reduce < 30 &&
      ceilShift(width, reduce + 1) >= targetWidth &&
      ceilShift(height, reduce + 1) >= targetHeight) {
    reduce++;
  }
  return reduce;
}

/// Decodes a rectangular source-region of a simple Flate/raw or CCITT image
/// directly to [targetWidth]×[targetHeight], or returns null when the stream
/// needs the full general decoder.
///
/// [sourceX], [sourceY], [sourceWidth], and [sourceHeight] are native image
/// pixels in the same top-left origin as decoded image samples. Unlike
/// [decodePdfImagePixelsScaled], this may return a result even when
/// [targetWidth]×[targetHeight] is the same size as the requested region: the
/// crop itself is the saving. Used by deep-zoom worker detail renders, where a
/// visible page slice should not ship the whole raster underlay.
///
/// A region of a masked 8-bit image takes the exact masked kernel: a
/// single-Flate DeviceRGB/DeviceGray base with identity /Decode under a
/// same-size 1-bit stencil /Mask or 8-bit /SMask without /Matte, byte-identical
/// to the full decode cropped and box-filtered. A whole-image call made with
/// [wholeImageOnlyIfDownscaled] leaves masked images to the caller.
PdfDecodedPixels? decodePdfImagePixelsRegionScaled(
  CosDocument cos,
  CosStream stream,
  int sourceX,
  int sourceY,
  int sourceWidth,
  int sourceHeight,
  int targetWidth,
  int targetHeight, {
  bool wholeImageOnlyIfDownscaled = false,
  bool samplesAreDecoded = false,
}) {
  final dict = stream.dictionary;
  final width = _intOf(cos.resolve(dict['Width']));
  final height = _intOf(cos.resolve(dict['Height']));
  if (width <= 0 || height <= 0 || targetWidth <= 0 || targetHeight <= 0) {
    return null;
  }
  final sx = sourceX.clamp(0, width - 1);
  final sy = sourceY.clamp(0, height - 1);
  final sw = sourceWidth.clamp(1, width - sx);
  final sh = sourceHeight.clamp(1, height - sy);
  var tw = targetWidth.clamp(1, sw);
  var th = targetHeight.clamp(1, sh);
  final wholeImage = sx == 0 && sy == 0 && sw == width && sh == height;
  if (wholeImage && wholeImageOnlyIfDownscaled && tw >= width && th >= height) {
    return null;
  }

  final filters = pdfImageFilters(cos, dict);
  if (filters.length > 1) return null;
  final filter = filters.singleOrNull;
  if (samplesAreDecoded && filter != null) return null;
  final supportedFilter = samplesAreDecoded ||
      filter == 'FlateDecode' ||
      filter == 'Fl' ||
      filter == 'CCITTFaxDecode' ||
      filter == 'CCF';
  if (!supportedFilter) return null;

  final isMask = cos.resolve(dict['ImageMask']) == const CosBoolean(true);
  final mask = cos.resolve(dict['Mask']);
  // A masked 8-bit colour slice (deep-zoom detail of a stencil-masked CAD
  // tile or a soft-masked underlay) takes one exact pass over just the
  // region's samples. The general fallback it replaces - decode, composite
  // and premultiply the whole native image, then crop and box-filter it -
  // produces the same bytes from the same inflated samples, but touches every
  // native pixel. Whole-image downscales are not taken here:
  // [_decodePdfImagePixelsTargeted] routes them to the same kernel.
  if (!isMask &&
      !samplesAreDecoded &&
      !wholeImageOnlyIfDownscaled &&
      (mask is CosStream || dict.containsKey('SMask'))) {
    final masked = _scaledMaskedDirect8Region(cos, stream, width, height,
        sourceX, sourceY, sourceWidth, sourceHeight, targetWidth, targetHeight);
    if (masked != null) return masked;
  }
  if (!isMask && dict.containsKey('SMask')) return null;
  final bits = _intOf(cos.resolve(dict['BitsPerComponent']), fallback: 8);
  final space = pdfImageColorFamily(cos, dict);
  final directComponents = switch (space) {
    'DeviceRGB' => 3,
    'DeviceGray' => 1,
    _ => 0,
  };

  // Establish that one of the narrow scaled paths can actually consume the
  // samples *before* inflating them. The old order decoded every declined
  // alternate-colour image here, then decoded it a second time in the general
  // fallback below. Large DeviceN/Separation Flate images (common in exported
  // press artwork) therefore paid two inflates and two predictor buffers just
  // to discover that this direct-device fast path did not apply. Apart from
  // the duplicated CPU, those short-lived multi-megabyte planes caused GC
  // pauses between the instrumented inflate/scale/colour phases.
  final supported = isMask ||
      (space == 'DeviceGray' &&
          bits == 1 &&
          (mask is CosNull || mask is CosArray) &&
          _isDirectDeviceColorSpace(cos, dict, space)) ||
      (space == 'Indexed' &&
          bits == 1 &&
          (mask is CosNull || mask is CosStream)) ||
      (mask is CosNull &&
          bits == 8 &&
          directComponents != 0 &&
          _isDirectDeviceColorSpace(cos, dict, space) &&
          pdfImageDecodeRanges(cos, dict, directComponents) == null);
  if (!supported) return null;

  // A platform-decompressor handoff already contains decoded samples. Keep it
  // explicit: treating every unfiltered PDF image as this fast path changed
  // the established interpolation of Type 3 bitmap fonts and Ghent imagery.
  final data =
      samplesAreDecoded ? stream.rawBytes : cos.decodeStreamData(stream);
  if (isMask) {
    return _scaledImageMaskRegion(
        cos, dict, data, width, height, sx, sy, sw, sh, tw, th);
  }
  if (space == 'DeviceGray' && bits == 1) {
    return _scaledGray1Region(
        cos, dict, data, width, height, sx, sy, sw, sh, tw, th);
  }
  if (space == 'Indexed' && bits == 1) {
    return _scaledIndexed1Region(cos, dict, data, width, height, sx, sy, sw, sh,
        tw, th, mask is CosStream ? mask : null);
  }
  return directComponents == 3
      ? _scaledRgb8Region(data, width, height, sx, sy, sw, sh, tw, th)
      : _scaledGray8Region(data, width, height, sx, sy, sw, sh, tw, th);
}

bool _isDirectDeviceColorSpace(
    CosDocument cos, CosDictionary dict, String family) {
  final space = cos.resolve(dict['ColorSpace']);
  if (space is! CosName) return false;
  return switch ((family, space.value)) {
    ('DeviceRGB', 'DeviceRGB') || ('DeviceRGB', 'RGB') => true,
    ('DeviceGray', 'DeviceGray') || ('DeviceGray', 'G') => true,
    _ => false,
  };
}

/// Wraps decoded straight-alpha [rgba] as a codec-ready result: premultiplies
/// when the pixels can carry transparency, skips the scan when they're opaque
/// (premultiplying by alpha 255 is the identity).
PdfDecodedPixels _finish(Uint8List rgba, int width, int height,
    {required bool hasAlpha}) {
  if (hasAlpha) pdfPremultiplyRgba(rgba);
  return PdfDecodedPixels(rgba, width, height);
}

/// Area-average (box filter) downsample of premultiplied RGBA [pixels] to
/// [targetWidth]×[targetHeight]. Each destination pixel is the mean of the
/// source pixels in its cell, so a large raster underlay shrinks to the
/// resolution it is actually displayed at - the whole point on heavy CAD
/// sheets, where a 160-megapixel scan blocks the raster thread (and blows the
/// decoded-image cache) when drawn into a page only a few thousand pixels wide.
///
/// Averaging premultiplied samples directly is correct: alpha rides along with
/// the colour it weights. Never upscales - returns [pixels] unchanged when the
/// target is at least as large on both axes. The caller passes target
/// dimensions that already preserve the aspect it wants; this only resamples.
PdfDecodedPixels downsamplePdfDecodedPixels(
    PdfDecodedPixels pixels, int targetWidth, int targetHeight) {
  final scaleT0 = PdfPerf.begin();
  try {
    return _downsamplePdfDecodedPixelsUnprofiled(
      pixels,
      targetWidth,
      targetHeight,
    );
  } finally {
    PdfPerf.end(PdfPerfPhase.imageDownsample, scaleT0);
  }
}

PdfDecodedPixels _downsamplePdfDecodedPixelsUnprofiled(
    PdfDecodedPixels pixels, int targetWidth, int targetHeight) {
  final sw = pixels.width;
  final sh = pixels.height;
  var tw = targetWidth < 1 ? 1 : targetWidth;
  var th = targetHeight < 1 ? 1 : targetHeight;
  if (tw >= sw && th >= sh) return pixels; // already small enough; no upscale
  if (tw > sw) tw = sw;
  if (th > sh) th = sh;
  final src = pixels.rgba;
  final dst = Uint8List(tw * th * 4);
  var di = 0;
  for (var ty = 0; ty < th; ty++) {
    final sy0 = ty * sh ~/ th;
    var sy1 = (ty + 1) * sh ~/ th;
    if (sy1 <= sy0) sy1 = sy0 + 1;
    for (var tx = 0; tx < tw; tx++) {
      final sx0 = tx * sw ~/ tw;
      var sx1 = (tx + 1) * sw ~/ tw;
      if (sx1 <= sx0) sx1 = sx0 + 1;
      // Local int accumulators: a cell spans (sw/tw)·(sh/th) source pixels, so
      // the worst sum is bounded by the source pixel count × 255 - well within
      // a 64-bit int (native) and float64's 2^53 (web).
      var r = 0, g = 0, b = 0, a = 0, n = 0;
      for (var sy = sy0; sy < sy1; sy++) {
        var si = (sy * sw + sx0) * 4;
        for (var sx = sx0; sx < sx1; sx++) {
          r += src[si];
          g += src[si + 1];
          b += src[si + 2];
          a += src[si + 3];
          si += 4;
          n++;
        }
      }
      dst[di] = r ~/ n;
      dst[di + 1] = g ~/ n;
      dst[di + 2] = b ~/ n;
      dst[di + 3] = a ~/ n;
      di += 4;
    }
  }
  return PdfDecodedPixels(dst, tw, th);
}

PdfDecodedPixels? _scaledRgb8Region(
  Uint8List data,
  int width,
  int height,
  int sourceX,
  int sourceY,
  int sourceWidth,
  int sourceHeight,
  int targetWidth,
  int targetHeight,
) {
  if (data.length < width * height * 3) return null;
  final out = Uint8List(targetWidth * targetHeight * 4);
  if (sourceX == 0 &&
      sourceY == 0 &&
      sourceWidth == width &&
      sourceHeight == height &&
      targetWidth == width &&
      targetHeight == height) {
    var si = 0;
    var di = 0;
    while (si < width * height * 3) {
      out[di] = data[si];
      out[di + 1] = data[si + 1];
      out[di + 2] = data[si + 2];
      out[di + 3] = 255;
      si += 3;
      di += 4;
    }
    return PdfDecodedPixels(out, targetWidth, targetHeight);
  }
  // Horizontal sampling geometry is identical for every row and channel.
  // Computing it inside the pixel loop used to allocate one record and run a
  // floating-point division per output pixel. On scanned pages that was ~1.4M
  // records per render in dart2js. Hoist it once per column; the arithmetic and
  // rounding below remain byte-for-byte identical.
  final x0s = Int32List(targetWidth);
  final x1s = Int32List(targetWidth);
  final wxs = Int32List(targetWidth);
  for (var x = 0; x < targetWidth; x++) {
    final sx =
        _sourceCoordInRegion(x, sourceX, sourceWidth, width, targetWidth);
    x0s[x] = sx.$1;
    x1s[x] = sx.$2;
    wxs[x] = _fixedImageWeight(sx.$3);
  }
  var di = 0;
  for (var y = 0; y < targetHeight; y++) {
    final sy =
        _sourceCoordInRegion(y, sourceY, sourceHeight, height, targetHeight);
    final y0 = sy.$1;
    final y1 = sy.$2;
    final wy = _fixedImageWeight(sy.$3);
    for (var x = 0; x < targetWidth; x++) {
      final x0 = x0s[x];
      final x1 = x1s[x];
      final wx = wxs[x];
      final i00 = (y0 * width + x0) * 3;
      final i01 = (y0 * width + x1) * 3;
      final i10 = (y1 * width + x0) * 3;
      final i11 = (y1 * width + x1) * 3;
      out[di] = _bilinearByteFixed(
          data[i00], data[i01], data[i10], data[i11], wx, wy);
      out[di + 1] = _bilinearByteFixed(
          data[i00 + 1], data[i01 + 1], data[i10 + 1], data[i11 + 1], wx, wy);
      out[di + 2] = _bilinearByteFixed(
          data[i00 + 2], data[i01 + 2], data[i10 + 2], data[i11 + 2], wx, wy);
      out[di + 3] = 255;
      di += 4;
    }
  }
  return PdfDecodedPixels(out, targetWidth, targetHeight);
}

PdfDecodedPixels? _scaledGray8Region(
  Uint8List data,
  int width,
  int height,
  int sourceX,
  int sourceY,
  int sourceWidth,
  int sourceHeight,
  int targetWidth,
  int targetHeight,
) {
  if (data.length < width * height) return null;
  final out = Uint8List(targetWidth * targetHeight * 4);
  if (sourceX == 0 &&
      sourceY == 0 &&
      sourceWidth == width &&
      sourceHeight == height &&
      targetWidth == width &&
      targetHeight == height) {
    var di = 0;
    for (var si = 0; si < width * height; si++) {
      final value = data[si];
      out[di] = out[di + 1] = out[di + 2] = value;
      out[di + 3] = 255;
      di += 4;
    }
    return PdfDecodedPixels(out, targetWidth, targetHeight);
  }
  final x0s = Int32List(targetWidth);
  final x1s = Int32List(targetWidth);
  final wxs = Int32List(targetWidth);
  for (var x = 0; x < targetWidth; x++) {
    final sx =
        _sourceCoordInRegion(x, sourceX, sourceWidth, width, targetWidth);
    x0s[x] = sx.$1;
    x1s[x] = sx.$2;
    wxs[x] = _fixedImageWeight(sx.$3);
  }
  var di = 0;
  for (var y = 0; y < targetHeight; y++) {
    final sy =
        _sourceCoordInRegion(y, sourceY, sourceHeight, height, targetHeight);
    final y0 = sy.$1;
    final y1 = sy.$2;
    final wy = _fixedImageWeight(sy.$3);
    for (var x = 0; x < targetWidth; x++) {
      final x0 = x0s[x];
      final x1 = x1s[x];
      final wx = wxs[x];
      final v = _bilinearByteFixed(data[y0 * width + x0], data[y0 * width + x1],
          data[y1 * width + x0], data[y1 * width + x1], wx, wy);
      out[di] = out[di + 1] = out[di + 2] = v;
      out[di + 3] = 255;
      di += 4;
    }
  }
  return PdfDecodedPixels(out, targetWidth, targetHeight);
}

PdfDecodedPixels? _scaledIndexed1Region(
  CosDocument cos,
  CosDictionary dict,
  Uint8List data,
  int width,
  int height,
  int sourceX,
  int sourceY,
  int sourceWidth,
  int sourceHeight,
  int targetWidth,
  int targetHeight,
  CosStream? mask,
) {
  final paletteInfo =
      _indexedPalette(cos, dict, intent: _imageRenderingIntent(cos, dict));
  if (paletteInfo == null) return null;
  final palette = paletteInfo.$1;
  final paletteCount = paletteInfo.$2;
  final rowBytes = (width + 7) ~/ 8;
  if (data.length < rowBytes * height) return null;

  Uint8List? maskData;
  var maskInverted = false;
  if (mask != null) {
    final filters = pdfImageFilters(cos, mask.dictionary);
    // An unfiltered mask is legal, and is also how a platform inflater hands
    // already-decoded packed samples back into this shared fast path. Keep the
    // existing single-Flate gate for compressed masks; all other filter stacks
    // still fall back to the general decoder.
    if (filters.isNotEmpty &&
        (filters.length != 1 ||
            (filters.single != 'FlateDecode' && filters.single != 'Fl'))) {
      return null;
    }
    final mw = _intOf(cos.resolve(mask.dictionary['Width']));
    final mh = _intOf(cos.resolve(mask.dictionary['Height']));
    final mbits =
        _intOf(cos.resolve(mask.dictionary['BitsPerComponent']), fallback: 1);
    if (mw != width || mh != height || mbits != 1) return null;
    final decode = cos.resolve(mask.dictionary['Decode']);
    maskInverted = decode is CosArray &&
        decode.length > 0 &&
        _numOf(cos.resolve(decode[0])) == 1;
    maskData = cos.decodeStreamData(mask);
    if (maskData.length < rowBytes * height) return null;
  }

  final out = Uint8List(targetWidth * targetHeight * 4);
  var di = 0;
  for (var y = 0; y < targetHeight; y++) {
    final sy = (sourceY + (y + 0.5) * sourceHeight / targetHeight)
        .floor()
        .clamp(0, height - 1);
    final row = sy * rowBytes;
    for (var x = 0; x < targetWidth; x++) {
      final sx = (sourceX + (x + 0.5) * sourceWidth / targetWidth)
          .floor()
          .clamp(0, width - 1);
      final bit = (data[row + (sx >> 3)] >> (7 - (sx & 7))) & 1;
      final index = bit >= paletteCount ? 0 : bit;

      var alpha = 255;
      if (maskData != null) {
        final maskBit = (maskData[row + (sx >> 3)] >> (7 - (sx & 7))) & 1;
        final masked = maskInverted ? maskBit == 0 : maskBit == 1;
        alpha = masked ? 0 : 255;
      }

      final pi = index * 3;
      out[di] = alpha == 0 ? 0 : palette[pi];
      out[di + 1] = alpha == 0 ? 0 : palette[pi + 1];
      out[di + 2] = alpha == 0 ? 0 : palette[pi + 2];
      out[di + 3] = alpha;
      di += 4;
    }
  }
  return PdfDecodedPixels(out, targetWidth, targetHeight);
}

PdfDecodedPixels? _scaledGray1Region(
  CosDocument cos,
  CosDictionary dict,
  Uint8List data,
  int width,
  int height,
  int sourceX,
  int sourceY,
  int sourceWidth,
  int sourceHeight,
  int targetWidth,
  int targetHeight,
) {
  final rowBytes = (width + 7) ~/ 8;
  if (data.length < rowBytes * height) return null;

  final ranges = pdfImageDecodeRanges(cos, dict, 1);
  final (min, max) = ranges?[0] ?? (0.0, 1.0);
  final values = (
    (min * 255).round().clamp(0, 255),
    (max * 255).round().clamp(0, 255),
  );
  final colorKey = pdfImageColorKeyRanges(cos, dict, 1);
  final alpha0 =
      colorKey != null && 0 >= colorKey[0].$1 && 0 <= colorKey[0].$2 ? 0 : 255;
  final alpha1 =
      colorKey != null && 1 >= colorKey[0].$1 && 1 <= colorKey[0].$2 ? 0 : 255;
  final premultiplied0 = alpha0 == 0 ? 0 : values.$1;
  final premultiplied1 = alpha1 == 0 ? 0 : values.$2;

  // Fast path: opaque 1-bit gray with standard [0 1] or [1 0] decode reuses
  // [_stencilCoverage]'s 32-bit blank-word skipping + popcount LUT, producing
  // byte-identical area-averaged pixels without a per-bit inner loop.
  if (targetWidth <= sourceWidth &&
      targetHeight <= sourceHeight &&
      alpha0 == 255 &&
      alpha1 == 255 &&
      ((premultiplied0 == 0 && premultiplied1 == 255) ||
          (premultiplied0 == 255 && premultiplied1 == 0))) {
    final coverage = _stencilCoverage(
      data,
      width,
      premultiplied1 == 255,
      sourceX,
      sourceY,
      sourceWidth,
      sourceHeight,
      targetWidth,
      targetHeight,
    );
    final out = Uint8List(targetWidth * targetHeight * 4);
    for (var i = 0, di = 0; i < coverage.length; i++, di += 4) {
      final v = coverage[i];
      out[di] = out[di + 1] = out[di + 2] = v;
      out[di + 3] = 255;
    }
    return PdfDecodedPixels(out, targetWidth, targetHeight);
  }

  // Match [downsamplePdfDecodedPixels]' area-average exactly, but count the
  // two possible packed samples instead of first expanding every source pixel
  // to four RGBA bytes. Besides preserving thin scanned linework better than
  // point sampling, this makes the fast result pixel-identical to the old
  // full-decode-then-downsample fallback.
  final out = Uint8List(targetWidth * targetHeight * 4);
  var di = 0;
  for (var ty = 0; ty < targetHeight; ty++) {
    final sy0 = sourceY + ty * sourceHeight ~/ targetHeight;
    var sy1 = sourceY + (ty + 1) * sourceHeight ~/ targetHeight;
    if (sy1 <= sy0) sy1 = sy0 + 1;
    for (var tx = 0; tx < targetWidth; tx++) {
      final sx0 = sourceX + tx * sourceWidth ~/ targetWidth;
      var sx1 = sourceX + (tx + 1) * sourceWidth ~/ targetWidth;
      if (sx1 <= sx0) sx1 = sx0 + 1;

      var ones = 0;
      for (var sy = sy0; sy < sy1; sy++) {
        final row = sy * rowBytes;
        for (var sx = sx0; sx < sx1; sx++) {
          ones += (data[row + (sx >> 3)] >> (7 - (sx & 7))) & 1;
        }
      }
      final count = (sx1 - sx0) * (sy1 - sy0);
      final zeros = count - ones;
      final value = (zeros * premultiplied0 + ones * premultiplied1) ~/ count;
      final alpha = (zeros * alpha0 + ones * alpha1) ~/ count;
      out[di] = out[di + 1] = out[di + 2] = value;
      out[di + 3] = alpha;
      di += 4;
    }
  }
  return PdfDecodedPixels(out, targetWidth, targetHeight);
}

/// Set-bit count of every byte value, for [_scaledImageMaskRegion].
final Uint8List _popcount8 = () {
  final table = Uint8List(256);
  for (var i = 1; i < 256; i++) {
    table[i] = table[i >> 1] + (i & 1);
  }
  return table;
}();

PdfDecodedPixels? _scaledImageMaskRegion(
  CosDocument cos,
  CosDictionary dict,
  Uint8List data,
  int width,
  int height,
  int sourceX,
  int sourceY,
  int sourceWidth,
  int sourceHeight,
  int targetWidth,
  int targetHeight,
) {
  final rowBytes = (width + 7) ~/ 8;
  if (data.length < rowBytes * height) return null;
  final decode = cos.resolve(dict['Decode']);
  final inverted = decode is CosArray &&
      decode.length > 0 &&
      _numOf(cos.resolve(decode[0])) == 1;
  final coverage = _stencilCoverage(data, width, inverted, sourceX, sourceY,
      sourceWidth, sourceHeight, targetWidth, targetHeight);
  final out = Uint8List(targetWidth * targetHeight * 4);
  for (var i = 0, di = 0; i < coverage.length; i++, di += 4) {
    // Premultiplied white coverage: the device tints it through srcIn.
    final v = coverage[i];
    out[di] = out[di + 1] = out[di + 2] = out[di + 3] = v;
  }
  return PdfDecodedPixels(out, targetWidth, targetHeight);
}

/// The fraction of painting bits in each [targetWidth]x[targetHeight] cell of
/// the source region of a 1-bit stencil (MSB-first rows of `(width + 7) ~/ 8`
/// bytes), as 0-255 bytes, row-major. A bit paints when it is 0, or 1 when
/// [inverted] (/Decode [1 0]) - for a /Mask stencil, "paints" is "shows the
/// image". Requires targetWidth <= sourceWidth and targetHeight <=
/// sourceHeight, and the caller to have checked [data] covers the rows.
///
/// Truncating `count * 255 ~/ cellArea` over the same cell partition as
/// [downsamplePdfDecodedPixels] and [_targetSizedSoftMask], so it is
/// pixel-identical to expanding every bit and box-filtering the result.
Uint8List _stencilCoverage(
  Uint8List data,
  int width,
  bool inverted,
  int sourceX,
  int sourceY,
  int sourceWidth,
  int sourceHeight,
  int targetWidth,
  int targetHeight,
) {
  final rowBytes = (width + 7) ~/ 8;
  // Area coverage, not point sampling. A scanned drawing stencil (a 7360px
  // CCITT sheet shown ~1500px wide) is mostly 1-2px linework: picking one
  // source bit per destination pixel dropped whole strokes and broke the rest
  // into dashes. Each destination pixel's alpha is instead the fraction of
  // painting bits in its cell - the same box filter [_scaledGray1Region] and
  // [downsamplePdfDecodedPixels] apply (truncating like them, so this stays
  // pixel-identical to the full-decode fallback) - so a thin line survives as
  // a lighter but continuous stroke, the way PDFium/Acrobat/Bluebeam show
  // these sheets.
  //
  // Cells partition the source region exactly (tw <= sw, th <= sh), so every
  // painting bit is counted once. Rows are walked a byte at a time: a byte
  // with no painting bits (blank paper - nearly all of a drawing) is skipped
  // outright, and any other byte is split at cell boundaries and counted with
  // a popcount per piece, so a dense or /Decode-inverted stencil (where the
  // paper is what paints) stays within a few times the sparse cost.
  //
  // That byte walk still touched every source byte, so the cost was flat in
  // the target size: a fit view or thumbnail of a drawing paid as much as
  // native size. Blank paper is now stepped over a 32-bit word at a time
  // wherever the samples are word-aligned - a real CAD stencil is ~98% blank
  // bytes and ~83% blank rows - and only the bytes of a word with ink go
  // through the unchanged per-byte piece count, so the counts, and the
  // pixels, are exactly those of the byte walk.
  final columnOf = Int32List(sourceWidth);
  final columnEnd = Int32List(targetWidth);
  final columnSpan = Int32List(targetWidth);
  for (var tx = 0; tx < targetWidth; tx++) {
    final sx0 = tx * sourceWidth ~/ targetWidth;
    final sx1 = (tx + 1) * sourceWidth ~/ targetWidth;
    columnSpan[tx] = sx1 - sx0;
    columnEnd[tx] = sourceX + sx1;
    for (var sx = sx0; sx < sx1; sx++) {
      columnOf[sx] = tx;
    }
  }
  // Every row splits its bytes at the same cell boundaries, so the split is
  // planned once: byte b of the region owns pieces pieceStart[b - firstByte]
  // up to the next byte's start, each a (column, bit mask) pair. Bits outside
  // the region are simply in no piece.
  final sourceEnd = sourceX + sourceWidth;
  final firstByte = sourceX >> 3;
  final byteCount = ((sourceEnd - 1) >> 3) - firstByte + 1;
  final pieceStart = Int32List(byteCount + 1);
  final pieceColumn = Int32List(sourceWidth);
  final pieceMask = Uint8List(sourceWidth);
  var pieces = 0;
  for (var i = 0; i < byteCount; i++) {
    pieceStart[i] = pieces;
    final x0 = (firstByte + i) << 3;
    final byteEnd = x0 + 8 < sourceEnd ? x0 + 8 : sourceEnd;
    var x = x0 > sourceX ? x0 : sourceX;
    while (x < byteEnd) {
      final column = columnOf[x - sourceX];
      final cellEnd = columnEnd[column];
      final end = cellEnd < byteEnd ? cellEnd : byteEnd;
      pieceColumn[pieces] = column;
      // Bits x..end-1 of the byte, MSB first.
      pieceMask[pieces++] = (0xff >> (x - x0)) & (0xff << (x0 + 8 - end));
      x = end;
    }
  }
  pieceStart[byteCount] = pieces;
  // Whole-byte cells (region and cell edges on byte boundaries: a width that
  // divides into multiples of 8) give every byte a single full piece.
  var onePiecePerByte = pieces == byteCount;
  for (var i = 0; onePiecePerByte && i < byteCount; i++) {
    if (pieceMask[i] != 0xff) onePiecePerByte = false;
  }
  // paint = byte ^ flip: the painting bits whatever the /Decode polarity.
  final flip = inverted ? 0 : 0xff;
  // All-blank words read the same in either byte order, so the view needs no
  // endian handling; Uint32List is exact under dart2js too. The view needs a
  // 4-aligned start (a platform decompressor's samples can be at any offset),
  // else the byte walk alone runs.
  final blankWord = inverted ? 0 : 0xffffffff;
  final words = (data.offsetInBytes & 3) == 0
      ? data.buffer.asUint32List(data.offsetInBytes, data.length >> 2)
      : null;
  final counts = Int32List(targetWidth);
  final out = Uint8List(targetWidth * targetHeight);
  var di = 0;
  for (var ty = 0; ty < targetHeight; ty++) {
    final sy0 = sourceY + ty * sourceHeight ~/ targetHeight;
    final sy1 = sourceY + (ty + 1) * sourceHeight ~/ targetHeight;
    counts.fillRange(0, targetWidth, 0);
    for (var sy = sy0; sy < sy1; sy++) {
      final row = sy * rowBytes + firstByte;
      final rowEnd = row + byteCount;
      // Words wholly inside the row end before this one.
      final wordsEnd = rowEnd >> 2;
      var at = row;
      while (at < rowEnd) {
        if (words != null && (at & 3) == 0) {
          var wi = at >> 2;
          while (wi < wordsEnd && words[wi] == blankWord) {
            wi++;
          }
          at = wi << 2;
          if (at >= rowEnd) break;
        }
        final paint = data[at] ^ flip;
        if (paint != 0) {
          final i = at - row;
          if (onePiecePerByte) {
            counts[pieceColumn[i]] += _popcount8[paint];
          } else {
            final end = pieceStart[i + 1];
            for (var p = pieceStart[i]; p < end; p++) {
              counts[pieceColumn[p]] += _popcount8[paint & pieceMask[p]];
            }
          }
        }
        at++;
      }
    }
    final rows = sy1 - sy0;
    for (var tx = 0; tx < targetWidth; tx++) {
      out[di++] = counts[tx] * 255 ~/ (columnSpan[tx] * rows);
    }
  }
  return out;
}

/// Exact region decode of a masked 8-bit image: a single-Flate DeviceRGB or
/// DeviceGray base with identity /Decode under either a same-size 1-bit
/// stencil `/Mask` (honouring its /Decode) or a same-size 8-bit `/SMask`
/// without /Matte. Returns null for any other shape, and for anything the
/// reference path would treat differently, so the caller's general path runs.
///
/// Byte-identical to cropping and box-filtering the full decode
/// ([decodePdfImagePixels] -> [cropDownsamplePdfDecodedPixels]): each cell
/// sums the premultiplied samples the composite would have produced (a
/// masked-out pixel contributes nothing, an opaque one its colour, a partial
/// one `c * a ~/ 255`) and divides by the cell's pixel count, truncating like
/// [downsamplePdfDecodedPixels]. The base colours are the identity bytes
/// `_toRgba` copies for a direct device space - except DeviceGray under a
/// PDF/X OutputIntent, which maps through the output condition, so that
/// declines.
///
/// A stencil walks only its visible bits: blank (fully masked) words and
/// bytes are skipped whole, the way [_scaledImageMaskRegion] skips blank
/// paper, so a sparse CAD mask costs little more than its inflate.
PdfDecodedPixels? _scaledMaskedDirect8Region(
  CosDocument cos,
  CosStream stream,
  int width,
  int height,
  int sourceX,
  int sourceY,
  int sourceWidth,
  int sourceHeight,
  int targetWidth,
  int targetHeight,
) {
  final dict = stream.dictionary;
  // The crop fallback returns null outside the image rather than clamping.
  if (sourceX < 0 ||
      sourceY < 0 ||
      sourceWidth <= 0 ||
      sourceHeight <= 0 ||
      sourceX + sourceWidth > width ||
      sourceY + sourceHeight > height ||
      targetWidth <= 0 ||
      targetHeight <= 0) {
    return null;
  }
  if (_intOf(cos.resolve(dict['BitsPerComponent']), fallback: 8) != 8) {
    return null;
  }
  final family = pdfImageColorFamily(cos, dict);
  final components = switch (family) {
    'DeviceRGB' => 3,
    'DeviceGray' => 1,
    _ => 0,
  };
  if (components == 0 || !_isDirectDeviceColorSpace(cos, dict, family)) {
    return null;
  }
  if (pdfImageDecodeRanges(cos, dict, components) != null) return null;
  if (components == 1 &&
      PdfColorContext.forDocument(cos).outputProfile != null) {
    return null;
  }
  final filters = pdfImageFilters(cos, dict);
  if (filters.length != 1 ||
      (filters.single != 'FlateDecode' && filters.single != 'Fl')) {
    return null;
  }
  final sw = sourceWidth, sh = sourceHeight;
  final tw = targetWidth < sw ? targetWidth : sw;
  final th = targetHeight < sh ? targetHeight : sh;
  // A column sum holds up to one cell of premultiplied samples.
  if ((sw ~/ tw + 1) * (sh ~/ th + 1) * 255 >= 0x80000000) return null;

  // Same mask precedence as the full decode: an /SMask stream wins.
  final softMask = cos.resolve(dict['SMask']);
  final stencilMask = cos.resolve(dict['Mask']);
  final CosStream maskStream;
  if (softMask is CosStream) {
    maskStream = softMask;
  } else if (stencilMask is CosStream) {
    maskStream = stencilMask;
  } else {
    return null;
  }
  final soft = softMask is CosStream;
  final maskDict = maskStream.dictionary;
  if (soft && maskDict.containsKey('Matte')) return null;
  // A soft mask's /Decode remaps its coverage ([pdfApplySoftMaskDecode]);
  // this kernel reads the samples raw, so only the identity is exact here.
  if (soft && _softMaskDecodeTable(cos, maskDict) != null) return null;
  if (_intOf(cos.resolve(maskDict['Width'])) != width ||
      _intOf(cos.resolve(maskDict['Height'])) != height ||
      _intOf(cos.resolve(maskDict['BitsPerComponent']),
              fallback: soft ? 8 : 1) !=
          (soft ? 8 : 1)) {
    return null;
  }
  for (final filter in pdfImageFilters(cos, maskDict)) {
    if (filter == 'DCTDecode' ||
        filter == 'DCT' ||
        filter == 'JPXDecode' ||
        filter == 'JBIG2Decode') {
      return null;
    }
  }
  final decode = cos.resolve(maskDict['Decode']);
  final inverted = !soft &&
      decode is CosArray &&
      decode.length > 0 &&
      _numOf(cos.resolve(decode[0])) == 1;
  final samples = _decodeMaskedSamples(cos, maskStream, stream);
  if (samples == null) return null; // the full decode's own handling applies
  final (maskData, data) = samples;
  final rowBytes1 = (width + 7) >> 3;
  if (maskData.length < (soft ? width * height : rowBytes1 * height) ||
      data.length < width * height * components) {
    return null;
  }

  final t0 = PdfPerf.begin();
  final out = Uint8List(tw * th * 4);
  final colStart = Int32List(tw + 1);
  for (var tx = 0; tx <= tw; tx++) {
    colStart[tx] = sourceX + tx * sw ~/ tw;
  }
  final sumR = Int32List(tw),
      sumG = Int32List(tw),
      sumB = Int32List(tw),
      sumA = Int32List(tw);
  final rgb = components == 3;
  // A same-size slice (deep zoom at or past native resolution) has one pixel
  // per cell, so each premultiplied sample is written straight out: summing
  // it into a column and dividing by one per channel cost more than the
  // whole-image decode it replaces under dart2js, where `~/` is a checked
  // call.
  final direct = tw == sw && th == sh;

  // Stencil only: each region column's cell, and the bit walk's constants.
  final xEnd = sourceX + sw;
  final firstByte = sourceX >> 3;
  final lastByte = (xEnd - 1) >> 3;
  final headMask = 0xff >> (sourceX & 7);
  final tailMask = (0xff << (7 - ((xEnd - 1) & 7))) & 0xff;
  // visible = byte ^ flip: the bits that let the base show (§8.9.6.3).
  final flip = inverted ? 0 : 0xff;
  final blankWord = inverted ? 0 : 0xffffffff;
  Int32List? columnOf;
  Uint32List? words;
  Uint32List? maskWords;
  if (soft) {
    if ((maskData.offsetInBytes & 3) == 0) {
      maskWords = maskData.buffer
          .asUint32List(maskData.offsetInBytes, maskData.length >> 2);
    }
  } else {
    if (!direct) {
      columnOf = Int32List(sw);
      for (var tx = 0; tx < tw; tx++) {
        for (var x = colStart[tx]; x < colStart[tx + 1]; x++) {
          columnOf[x - sourceX] = tx;
        }
      }
    }
    if ((maskData.offsetInBytes & 3) == 0) {
      words = maskData.buffer
          .asUint32List(maskData.offsetInBytes, maskData.length >> 2);
    }
  }

  var di = 0;
  for (var ty = 0; ty < th; ty++) {
    final sy0 = sourceY + ty * sh ~/ th;
    final sy1 = sourceY + (ty + 1) * sh ~/ th;
    var opaqueRows = 0;
    for (var sy = sy0; sy < sy1; sy++) {
      final rowBase = sy * width;
      if (soft && direct) {
        var d = di;
        for (var x = sourceX; x < xEnd; x++, d += 4) {
          final alpha = maskData[rowBase + x];
          if (alpha == 0) continue; // `out` is already transparent black
          final si = (rowBase + x) * components;
          if (alpha == 255) {
            if (rgb) {
              out[d] = data[si];
              out[d + 1] = data[si + 1];
              out[d + 2] = data[si + 2];
            } else {
              final v = data[si];
              out[d] = v;
              out[d + 1] = v;
              out[d + 2] = v;
            }
          } else if (rgb) {
            out[d] = data[si] * alpha ~/ 255;
            out[d + 1] = data[si + 1] * alpha ~/ 255;
            out[d + 2] = data[si + 2] * alpha ~/ 255;
          } else {
            final v = data[si] * alpha ~/ 255;
            out[d] = v;
            out[d + 1] = v;
            out[d + 2] = v;
          }
          out[d + 3] = alpha;
        }
        continue;
      }
      if (soft) {
        if (maskWords != null &&
            _isOpaqueRun(maskData, maskWords, rowBase + sourceX, sw)) {
          opaqueRows++;
          if (rgb) {
            _addOpaqueRgbRow(data, rowBase, colStart, tw, sumR, sumG, sumB);
          } else {
            _addOpaqueGrayRow(data, rowBase, colStart, tw, sumR);
          }
        } else if (rgb) {
          _addSoftMaskedRgbRow(
              data, maskData, rowBase, colStart, tw, sumR, sumG, sumB, sumA);
        } else {
          _addSoftMaskedGrayRow(
              data, maskData, rowBase, colStart, tw, sumR, sumA);
        }
        continue;
      }
      final row = sy * rowBytes1;
      final rowEnd = row + lastByte + 1;
      final wordsEnd = rowEnd >> 2;
      var at = row + firstByte;
      while (at < rowEnd) {
        if (words != null && (at & 3) == 0) {
          var wi = at >> 2;
          while (wi < wordsEnd && words[wi] == blankWord) {
            wi++;
          }
          at = wi << 2;
          if (at >= rowEnd) break;
        }
        final byteIndex = at - row;
        var visible = maskData[at] ^ flip;
        if (byteIndex == firstByte) visible &= headMask;
        if (byteIndex == lastByte) visible &= tailMask;
        if (visible != 0) {
          final x0 = byteIndex << 3;
          for (var bit = 0; bit < 8; bit++) {
            if ((visible & (0x80 >> bit)) == 0) continue;
            final x = x0 + bit;
            final si = (rowBase + x) * components;
            if (direct) {
              final d = di + (x - sourceX) * 4;
              if (rgb) {
                out[d] = data[si];
                out[d + 1] = data[si + 1];
                out[d + 2] = data[si + 2];
              } else {
                final v = data[si];
                out[d] = v;
                out[d + 1] = v;
                out[d + 2] = v;
              }
              out[d + 3] = 255;
              continue;
            }
            final tx = columnOf![x - sourceX];
            if (rgb) {
              sumR[tx] += data[si];
              sumG[tx] += data[si + 1];
              sumB[tx] += data[si + 2];
            } else {
              final v = data[si];
              sumR[tx] += v;
              sumG[tx] += v;
              sumB[tx] += v;
            }
            sumA[tx] += 255;
          }
        }
        at++;
      }
    }
    if (direct) {
      di += sw * 4;
      continue;
    }
    // Opaque rows left alpha to be added here: it is the same for every pixel.
    _writeCellMeans(out, di, colStart, tw, sy1 - sy0, opaqueRows * 255, sumR,
        rgb || !soft ? sumG : sumR, rgb || !soft ? sumB : sumR, sumA);
    di += tw * 4;
  }
  // One fused pass is both the composite and the box filter.
  PdfPerf.end(PdfPerfPhase.imageAlpha, t0);
  PdfPerf.end(PdfPerfPhase.imageDownsample, t0);
  return PdfDecodedPixels(out, tw, th);
}

/// Whether [mask] is 255 throughout the [length] samples at [start]. [words]
/// is the same buffer four samples at a time.
bool _isOpaqueRun(Uint8List mask, Uint32List words, int start, int length) {
  final end = start + length;
  var at = start;
  while (at < end && (at & 3) != 0) {
    if (mask[at++] != 255) return false;
  }
  final wordEnd = end >> 2;
  var w = at >> 2;
  while (w < wordEnd) {
    if (words[w] != 0xffffffff) return false;
    w++;
  }
  if (w << 2 > at) at = w << 2;
  while (at < end) {
    if (mask[at++] != 255) return false;
  }
  return true;
}

// The row passes below are separate functions, each with one shape of loop,
// so a JIT compiles them tight: inside the kernel they shared one very large
// function with every other mask kind.

/// Adds one fully opaque RGB row to the column sums.
void _addOpaqueRgbRow(Uint8List data, int rowBase, Int32List colStart, int tw,
    Int32List sumR, Int32List sumG, Int32List sumB) {
  var x = colStart[0];
  var si = (rowBase + x) * 3;
  for (var tx = 0; tx < tw; tx++) {
    final x1 = colStart[tx + 1];
    var r = 0, g = 0, b = 0;
    for (; x < x1; x++) {
      r += data[si];
      g += data[si + 1];
      b += data[si + 2];
      si += 3;
    }
    sumR[tx] += r;
    sumG[tx] += g;
    sumB[tx] += b;
  }
}

/// Adds one fully opaque gray row to the column sums.
void _addOpaqueGrayRow(
    Uint8List data, int rowBase, Int32List colStart, int tw, Int32List sum) {
  var x = colStart[0];
  for (var tx = 0; tx < tw; tx++) {
    final x1 = colStart[tx + 1];
    var v = 0;
    for (; x < x1; x++) {
      v += data[rowBase + x];
    }
    sum[tx] += v;
  }
}

/// Adds one RGB row to the column sums, premultiplied by its soft mask.
void _addSoftMaskedRgbRow(
    Uint8List data,
    Uint8List mask,
    int rowBase,
    Int32List colStart,
    int tw,
    Int32List sumR,
    Int32List sumG,
    Int32List sumB,
    Int32List sumA) {
  var x = colStart[0];
  for (var tx = 0; tx < tw; tx++) {
    final x1 = colStart[tx + 1];
    var r = 0, g = 0, b = 0, a = 0;
    for (; x < x1; x++) {
      final alpha = mask[rowBase + x];
      if (alpha == 0) continue;
      final si = (rowBase + x) * 3;
      if (alpha == 255) {
        r += data[si];
        g += data[si + 1];
        b += data[si + 2];
      } else {
        r += data[si] * alpha ~/ 255;
        g += data[si + 1] * alpha ~/ 255;
        b += data[si + 2] * alpha ~/ 255;
      }
      a += alpha;
    }
    if (a == 0) continue;
    sumR[tx] += r;
    sumG[tx] += g;
    sumB[tx] += b;
    sumA[tx] += a;
  }
}

/// Adds one gray row to the column sums, premultiplied by its soft mask.
void _addSoftMaskedGrayRow(Uint8List data, Uint8List mask, int rowBase,
    Int32List colStart, int tw, Int32List sum, Int32List sumA) {
  var x = colStart[0];
  for (var tx = 0; tx < tw; tx++) {
    final x1 = colStart[tx + 1];
    var v = 0, a = 0;
    for (; x < x1; x++) {
      final alpha = mask[rowBase + x];
      if (alpha == 0) continue;
      v += alpha == 255 ? data[rowBase + x] : data[rowBase + x] * alpha ~/ 255;
      a += alpha;
    }
    if (a == 0) continue;
    sum[tx] += v;
    sumA[tx] += a;
  }
}

/// Writes one target row of `sum ~/ cellPixels` from [di] in [out], then
/// zeroes the sums for the next. [addAlpha] is per column pixel.
///
/// Small cells divide by multiplying: with m = 2^23 ~/ n + 1, the product
/// overshoots sum * 2^23 / n by at most sum, so shifting truncates exactly as
/// `~/` does while sum * n < 2^23, which 255 * n * n bounds. Under dart2js
/// `~/` by a variable is a checked call, four per target pixel.
void _writeCellMeans(
    Uint8List out,
    int di,
    Int32List colStart,
    int tw,
    int rows,
    int addAlpha,
    Int32List sumR,
    Int32List sumG,
    Int32List sumB,
    Int32List sumA) {
  var n = 0, m = 0;
  for (var tx = 0; tx < tw; tx++) {
    final columns = colStart[tx + 1] - colStart[tx];
    final cell = columns * rows;
    if (cell != n) {
      n = cell;
      m = n <= 181 ? (1 << 23) ~/ n + 1 : 0;
    }
    final r = sumR[tx], g = sumG[tx], b = sumB[tx];
    final a = sumA[tx] + addAlpha * columns;
    if (m != 0) {
      out[di] = (r * m & 0x7fffffff) >> 23;
      out[di + 1] = (g * m & 0x7fffffff) >> 23;
      out[di + 2] = (b * m & 0x7fffffff) >> 23;
      out[di + 3] = (a * m & 0x7fffffff) >> 23;
    } else {
      out[di] = r ~/ n;
      out[di + 1] = g ~/ n;
      out[di + 2] = b ~/ n;
      out[di + 3] = a ~/ n;
    }
    di += 4;
  }
  for (var tx = 0; tx < tw; tx++) {
    sumR[tx] = 0;
    sumG[tx] = 0;
    sumB[tx] = 0;
    sumA[tx] = 0;
  }
}

/// The mask's and the base's inflated samples for
/// [_scaledMaskedDirect8Region], or null when either fails to decode.
///
/// The `try` lives here, not in the kernel, on purpose: dart2js gives a local
/// assigned inside a `try` no concrete type, so every sample read in the
/// kernel's loops compiled to an interceptor call (`J.$index$asx`) instead of
/// a native typed-array index - several times slower on the web worker for a
/// dense soft mask. Locals destructured from this record keep their type.
/// test/image_kernels_dart2js_test.dart holds the kernel to that.
(Uint8List, Uint8List)? _decodeMaskedSamples(
    CosDocument cos, CosStream maskStream, CosStream stream) {
  try {
    return (cos.decodeStreamData(maskStream), cos.decodeStreamData(stream));
  } on Exception {
    return null;
  }
}

(int, int, double) _sourceCoordInRegion(
  int dst,
  int sourceStart,
  int sourceSize,
  int fullSize,
  int dstSize,
) {
  final p = sourceStart + (dst + 0.5) * sourceSize / dstSize - 0.5;
  final i0 = p.floor().clamp(0, fullSize - 1);
  final i1 = (i0 + 1).clamp(0, fullSize - 1);
  return (i0, i1, p - i0);
}

int _fixedImageWeight(double weight) => (weight * 256).round();

int _bilinearByteFixed(
  int v00,
  int v01,
  int v10,
  int v11,
  int wx,
  int wy,
) {
  // 8.8 fixed-point weights keep the complete two-axis accumulator within a
  // signed 32-bit integer. That maps to cheap integer arithmetic in dart2js;
  // the old double implementation ran six floating-point multiplies for every
  // output channel (millions per scan page). Quantising the interpolation
  // weights can move a channel by at most one level, below the renderer's
  // existing image-comparison tolerance.
  final top = v00 * (256 - wx) + v01 * wx;
  final bottom = v10 * (256 - wx) + v11 * wx;
  return ((top * (256 - wy) + bottom * wy + 32768) >> 16).clamp(0, 255);
}

/// The pixel size an image should be decoded/stored at so it is no sharper than
/// [headroom]× its on-screen footprint. `serializeCommands` passes its own 1×
/// worker budget while native rendering keeps the 2× default. This is a pure
/// function so every branch is unit-testable without a giant fixture image.
///
/// [srcWidth]/[srcHeight] are the image's native pixels; [widthPts]/[heightPts]
/// are its drawn size on the page in points (the column lengths of its CTM);
/// [ratio] is screen pixels per point (device pixel ratio included). The target
/// is `headroom × drawnPixels`, never upscaled past the source, and never past
/// the hard ceilings ([maxDimension] per edge, [maxPixels] total) that keep a
/// sheet-sized raster underlay within a GPU texture limit and the decoded-image
/// cache. Returns `(srcWidth, srcHeight)` unchanged when no worthwhile
/// reduction applies (already small enough, a degenerate transform, or a
/// non-positive ratio) - the caller then ships the native pixels as-is.
(int, int) cappedImagePixelSize(int srcWidth, int srcHeight, double widthPts,
    double heightPts, double ratio,
    {double headroom = 2.0,
    int maxPixels = 1 << 24,
    double maxDimension = 8192}) {
  if (srcWidth < 1 || srcHeight < 1) return (srcWidth, srcHeight);
  if (!(ratio > 0) || !(widthPts > 0) || !(heightPts > 0)) {
    return (srcWidth, srcHeight);
  }
  // ceil() of a positive double is >= 1, so tw/th never under-run 1px.
  var tw = (widthPts * ratio * headroom).ceil();
  var th = (heightPts * ratio * headroom).ceil();
  if (tw >= srcWidth && th >= srcHeight) return (srcWidth, srcHeight); // no up
  if (tw > srcWidth) tw = srcWidth;
  if (th > srcHeight) th = srcHeight;

  final maxEdge = math.max(tw, th);
  if (maxEdge > maxDimension) {
    final s = maxDimension / maxEdge;
    tw = (tw * s).floor().clamp(1, srcWidth);
    th = (th * s).floor().clamp(1, srcHeight);
  }
  if (tw * th > maxPixels) {
    final s = math.sqrt(maxPixels / (tw * th));
    tw = (tw * s).floor().clamp(1, srcWidth);
    th = (th * s).floor().clamp(1, srcHeight);
  }

  // Not worth a full-buffer resample for a sliver - keep the native pixels.
  if (tw * th >= srcWidth * srcHeight * 0.9) return (srcWidth, srcHeight);
  return (tw, th);
}

/// Exact integer `t ~/ 255` for `0 <= t <= 65025` (every `c * a` with
/// `0 <= c, a <= 255`), avoiding per-channel integer division.
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
int _div255(int t) => (t + (t >> 8) + 1) >> 8;

/// Premultiplies straight-alpha RGBA in place. `decodeImageFromPixels` treats
/// rgba8888 as premultiplied, so straight alpha would make transparent-but-
/// colored pixels (a white backdrop under an /SMask cutout) composite
/// additively as solid color.
void pdfPremultiplyRgba(Uint8List rgba) {
  final len = rgba.length;
  for (var i = 0; i < len; i += 4) {
    final a = rgba[i + 3];
    if (a == 255) continue;
    if (a == 0) {
      rgba[i] = 0;
      rgba[i + 1] = 0;
      rgba[i + 2] = 0;
      continue;
    }
    rgba[i] = _div255(rgba[i] * a);
    rgba[i + 1] = _div255(rgba[i + 1] * a);
    rgba[i + 2] = _div255(rgba[i + 2] * a);
  }
}

class _DctCmykImage {
  const _DctCmykImage(this.samples, this.width, this.height);

  final Uint8List samples;
  final int width;
  final int height;
}

class _DctGrayImage {
  const _DctGrayImage(this.samples, this.width, this.height);

  final Uint8List samples;
  final int width;
  final int height;
}

/// Decodes the luminance component of a JPEG without `dart:ui`.
///
/// A soft mask is DeviceGray by definition. Baseline encoders normally store
/// one component; accepting the first (Y) component also handles a needlessly
/// RGB/Y'CbCr-encoded mask without paying for colour conversion. The component
/// line representation is the same one the CMYK decoder below uses and keeps
/// the worker result to one byte per source pixel until the parent applies it.
_DctGrayImage? _decodeDctGray(
  Uint8List jpegBytes, {
  int? targetWidth,
  int? targetHeight,
}) {
  final dctT0 = PdfPerf.begin();
  try {
    final accelerator = pdfDctGrayDecoder;
    if (accelerator != null) {
      try {
        final decoded = accelerator(
          jpegBytes,
          targetWidth: targetWidth,
          targetHeight: targetHeight,
        );
        if (decoded != null &&
            decoded.width > 0 &&
            decoded.height > 0 &&
            decoded.samples.length == decoded.width * decoded.height) {
          final sized = _targetSizedSoftMask(
            PdfImageSoftMask(
              decoded.samples,
              decoded.width,
              decoded.height,
            ),
            targetWidth,
            targetHeight,
          );
          return _DctGrayImage(sized.alpha, sized.width, sized.height);
        }
      } catch (_) {
        // Acceleration is opportunistic; preserve the portable JPEG decoder.
      }
    }
    return _decodeDctGrayPortable(jpegBytes);
  } finally {
    PdfPerf.end(PdfPerfPhase.dct, dctT0);
  }
}

_DctGrayImage? _decodeDctGrayPortable(Uint8List jpegBytes) {
  final jpeg = img.JpegData()..read(jpegBytes);
  if (jpeg.components.isEmpty) return null;
  final width = jpeg.width;
  final height = jpeg.height;
  if (width == null || height == null || width <= 0 || height <= 0) {
    return null;
  }
  final component = jpeg.components.first;
  final out = Uint8List(width * height);
  for (var y = 0; y < height; y++) {
    final line = component.lines[y >> component.vScaleShift];
    if (line == null) return null;
    final row = y * width;
    for (var x = 0; x < width; x++) {
      out[row + x] = line[x >> component.hScaleShift];
    }
  }
  return _DctGrayImage(out, width, height);
}

/// Decodes 4-component JPEG samples in PDF polarity: 0 = no ink,
/// 255 = full ink. Platform codecs convert these directly to RGB as Adobe
/// inverted CMYK and lose the original K, producing very dark images.
_DctCmykImage? _decodeDctCmyk(
  Uint8List jpegBytes, {
  int? targetWidth,
  int? targetHeight,
}) {
  final accelerator = pdfDctCmykDecoder;
  if (accelerator != null) {
    try {
      final decoded = accelerator(
        jpegBytes,
        targetWidth: targetWidth,
        targetHeight: targetHeight,
      );
      if (decoded != null &&
          decoded.width > 0 &&
          decoded.height > 0 &&
          decoded.samples.length == decoded.width * decoded.height * 4) {
        final scaled = _targetSizedColorSamples(
          decoded.samples,
          decoded.width,
          decoded.height,
          4,
          targetWidth,
          targetHeight,
        );
        return _DctCmykImage(scaled.samples, scaled.width, scaled.height);
      }
    } catch (_) {
      // An accelerator is an optimization only. Malformed JPEG handling and
      // platform/library availability must retain the portable fallback.
    }
  }

  final jpeg = img.JpegData()..read(jpegBytes);
  if (jpeg.components.length != 4) return null;
  final width = jpeg.width;
  final height = jpeg.height;
  if (width == null || height == null || width <= 0 || height <= 0) {
    return null;
  }

  final component1 = jpeg.components[0];
  final component2 = jpeg.components[1];
  final component3 = jpeg.components[2];
  final component4 = jpeg.components[3];
  final ycck = (jpeg.adobe?.transformCode ?? 0) != 0;

  // A display-sized render needs only a fraction of a large press JPEG. Fuse
  // the existing box reduction with component extraction: every source sample
  // is still transformed and accumulated in the same order, but the native
  // width*height*4 CMYK staging buffer and the second full-image walk vanish.
  // JPEG entropy/IDCT remains in package:image; this removes the avoidable
  // allocation and copy around it on every platform.
  final reduce = targetWidth != null &&
      targetHeight != null &&
      targetWidth > 0 &&
      targetHeight > 0 &&
      !(targetWidth >= width && targetHeight >= height);
  if (reduce) {
    final tw = targetWidth.clamp(1, width);
    final th = targetHeight.clamp(1, height);
    final out = Uint8List(tw * th * 4);
    final sums = Int32List(4);
    var di = 0;
    for (var ty = 0; ty < th; ty++) {
      final sy0 = ty * height ~/ th;
      var sy1 = (ty + 1) * height ~/ th;
      if (sy1 <= sy0) sy1 = sy0 + 1;
      for (var tx = 0; tx < tw; tx++) {
        final sx0 = tx * width ~/ tw;
        var sx1 = (tx + 1) * width ~/ tw;
        if (sx1 <= sx0) sx1 = sx0 + 1;
        sums.fillRange(0, 4, 0);
        var count = 0;
        for (var y = sy0; y < sy1; y++) {
          final line1 = component1.lines[y >> component1.vScaleShift];
          final line2 = component2.lines[y >> component2.vScaleShift];
          final line3 = component3.lines[y >> component3.vScaleShift];
          final line4 = component4.lines[y >> component4.vScaleShift];
          if (line1 == null ||
              line2 == null ||
              line3 == null ||
              line4 == null) {
            return null;
          }
          for (var x = sx0; x < sx1; x++) {
            var c = line1[x >> component1.hScaleShift];
            var m = line2[x >> component2.hScaleShift];
            var yy = line3[x >> component3.hScaleShift];
            final k = line4[x >> component4.hScaleShift];
            if (ycck) {
              final cr = yy - 128;
              final cb = m - 128;
              final yScaled = c << 8;
              c = 255 - clampByte(_shiftR(yScaled + 359 * cr, 8));
              m = 255 - clampByte(_shiftR(yScaled - 88 * cb - 183 * cr, 8));
              yy = 255 - clampByte(_shiftR(yScaled + 454 * cb, 8));
            }
            sums[0] += c;
            sums[1] += m;
            sums[2] += yy;
            sums[3] += k;
            count++;
          }
        }
        out[di++] = sums[0] ~/ count;
        out[di++] = sums[1] ~/ count;
        out[di++] = sums[2] ~/ count;
        out[di++] = sums[3] ~/ count;
      }
    }
    return _DctCmykImage(out, tw, th);
  }

  final out = Uint8List(width * height * 4);
  for (var y = 0; y < height; y++) {
    final y1 = y >> component1.vScaleShift;
    final y2 = y >> component2.vScaleShift;
    final y3 = y >> component3.vScaleShift;
    final y4 = y >> component4.vScaleShift;
    final line1 = component1.lines[y1];
    final line2 = component2.lines[y2];
    final line3 = component3.lines[y3];
    final line4 = component4.lines[y4];
    if (line1 == null || line2 == null || line3 == null || line4 == null) {
      return null;
    }
    for (var x = 0; x < width; x++) {
      final x1 = x >> component1.hScaleShift;
      final x2 = x >> component2.hScaleShift;
      final x3 = x >> component3.hScaleShift;
      final x4 = x >> component4.hScaleShift;
      var c = line1[x1];
      var m = line2[x2];
      var yy = line3[x3];
      var k = line4[x4];

      if (ycck) {
        final cr = yy - 128;
        final cb = m - 128;
        final yScaled = c << 8;
        // YCCK -> CMYK per pdf.js's _convertYcckToCmyk: Adobe stores the
        // chroma/luma of the inverted CMY, so the converted channels are
        // inverted back to PDF ink polarity (0 = no ink). K passes through
        // unchanged - pdf.js leaves it to a /Decode array, and matching the
        // reference renderer matters more than MuPDF's all-four-inverted
        // convention, which disagrees on K.
        c = 255 - clampByte(_shiftR(yScaled + 359 * cr, 8));
        m = 255 - clampByte(_shiftR(yScaled - 88 * cb - 183 * cr, 8));
        yy = 255 - clampByte(_shiftR(yScaled + 454 * cb, 8));
      }

      final i = (y * width + x) * 4;
      out[i] = c;
      out[i + 1] = m;
      out[i + 2] = yy;
      out[i + 3] = k;
    }
  }
  return _DctCmykImage(out, width, height);
}

int _shiftR(int value, int count) => (value >> count).toSigned(32);

/// JPX samples to RGBA by component count (per §7.4.9 the embedded
/// color description governs; gray, RGB, and CMYK cover PDF practice).
Uint8List? _jpxToRgba(CosDocument cos, JpxImage jpx,
    {PdfRenderingIntent intent = PdfRenderingIntent.relativeColorimetric}) {
  final count = jpx.width * jpx.height;
  final out = Uint8List(count * 4);
  final samples = jpx.samples;
  switch (jpx.components) {
    case 1:
      for (var i = 0; i < count; i++) {
        out[i * 4] = out[i * 4 + 1] = out[i * 4 + 2] = samples[i];
        out[i * 4 + 3] = 255;
      }
    case 3:
      for (var i = 0; i < count; i++) {
        out[i * 4] = samples[i * 3];
        out[i * 4 + 1] = samples[i * 3 + 1];
        out[i * 4 + 2] = samples[i * 3 + 2];
        out[i * 4 + 3] = 255;
      }
    case 4:
      final context = PdfColorContext.forDocument(cos);
      for (var i = 0; i < count; i++) {
        final color = context.deviceCmyk(
            samples[i * 4] / 255,
            samples[i * 4 + 1] / 255,
            samples[i * 4 + 2] / 255,
            samples[i * 4 + 3] / 255,
            intent: intent);
        out[i * 4] = (color.red * 255).round();
        out[i * 4 + 1] = (color.green * 255).round();
        out[i * 4 + 2] = (color.blue * 255).round();
        out[i * 4 + 3] = 255;
      }
    default:
      return null;
  }
  return out;
}

/// Maps an /Indexed JPX image's index samples through its palette. JPX stores
/// the indices in a single component (§7.4.9 / the /Indexed base governs the
/// colour), so `jpx.samples` are palette indices, not colour. Out-of-range
/// indices clamp to 0, matching [_indexedToRgba]. Returns null when the
/// palette can't be resolved.
Uint8List? _jpxIndexedToRgba(
    CosDocument cos, CosDictionary dict, JpxImage jpx) {
  if (jpx.components != 1) return null;
  final paletteInfo =
      _indexedPalette(cos, dict, intent: _imageRenderingIntent(cos, dict));
  if (paletteInfo == null) return null;
  final palette = paletteInfo.$1;
  final paletteCount = paletteInfo.$2;
  final count = jpx.width * jpx.height;
  final samples = jpx.samples;
  if (samples.length < count) return null;
  final out = Uint8List(count * 4);
  for (var i = 0; i < count; i++) {
    final raw = samples[i];
    final index = raw >= paletteCount ? 0 : raw;
    final o = i * 4;
    out[o] = palette[index * 3];
    out[o + 1] = palette[index * 3 + 1];
    out[o + 2] = palette[index * 3 + 2];
    out[o + 3] = 255;
  }
  return out;
}

/// The /JBIG2Globals stream from /DecodeParms (dict or filter-aligned
/// array form), decoded, or null.
Uint8List? _jbig2Globals(CosDocument cos, CosDictionary dict) {
  final parms = cos.resolve(dict['DecodeParms'] ?? dict['DP']);
  CosObject? globalsRef;
  if (parms is CosDictionary) globalsRef = parms['JBIG2Globals'];
  if (parms is CosArray) {
    for (final entry in parms.items) {
      final resolved = cos.resolve(entry);
      if (resolved is CosDictionary && resolved.containsKey('JBIG2Globals')) {
        globalsRef = resolved['JBIG2Globals'];
        break;
      }
    }
  }
  final globals = cos.resolve(globalsRef);
  if (globals is! CosStream) return null;
  try {
    return cos.decodeStreamData(globals);
  } on Exception {
    return null;
  }
}

/// The DCTDecode-encoded /SMask's JPEG bytes (wrapping filters undone), or null
/// when the /SMask is absent or not DCT. The `dart:ui` layer decodes these
/// with the platform codec to recover the alpha plane.
Uint8List? pdfImageDctSoftMaskBytes(CosDocument cos, CosDictionary dict) {
  final smask = cos.resolve(dict['SMask']);
  if (smask is! CosStream) return null;
  if (!pdfImageFilters(cos, smask.dictionary).contains('DCTDecode')) {
    return null;
  }
  try {
    return cos.decodeStreamData(smask, stopBeforeFilter: 'DCTDecode');
  } on Exception {
    return null;
  }
}

/// The decoded samples of a mask stream - an /SMask or a stencil /Mask -
/// together with the shape they came out in.
///
/// A mask is an image XObject, so it may be encoded with an image codec rather
/// than a stream filter, and `decodeStreamData` throws
/// `UnsupportedFilterException` on /JBIG2Decode and /JPXDecode. The mask
/// helpers swallow that and return null, which paints the masked image fully
/// opaque - on a scanned MRC page (a low-resolution JPX colour layer stencilled
/// by a high-resolution JBIG2 text mask, the shape every MRC scanner emits)
/// that covers the whole sheet with the dark colour layer. Route those two
/// through the same decoders [decodePdfImageBase] uses.
///
/// The codec, not the dictionary, is authoritative about the samples it
/// produced: JPX carries its own dimensions and always yields 8-bit samples.
({Uint8List data, int width, int height, int bits})? _maskSampleData(
  CosDocument cos,
  CosStream stream,
  int width,
  int height,
  int bits,
) {
  final filters = pdfImageFilters(cos, stream.dictionary);
  if (filters.contains('JBIG2Decode')) {
    final decoded = Jbig2Decoder.decode(
      data: cos.decodeStreamData(stream, stopBeforeFilter: 'JBIG2Decode'),
      globals: _jbig2Globals(cos, stream.dictionary),
      width: width,
      height: height,
    );
    if (decoded == null) return null;
    return (data: decoded, width: width, height: height, bits: 1);
  }
  if (filters.contains('JPXDecode')) {
    final jpx = JpxDecoder.decode(
        cos.decodeStreamData(stream, stopBeforeFilter: 'JPXDecode'));
    // Only a single-component codestream is an alpha plane; a colour one
    // carries no mask this layer can read.
    if (jpx == null || jpx.components != 1) return null;
    if (jpx.samples.length < jpx.width * jpx.height) return null;
    return (
      data: jpx.samples,
      width: jpx.width,
      height: jpx.height,
      bits: 8,
    );
  }
  return (
    data: cos.decodeStreamData(stream),
    width: width,
    height: height,
    bits: bits,
  );
}

/// Decodes an /SMask: a grayscale image whose samples become the alpha channel
/// of its parent image (§11.6.5.2). Baseline DCT masks use the portable JPEG
/// component decoder so render workers can composite them without `dart:ui`.
/// The mask's own /Decode is honoured ([pdfApplySoftMaskDecode]).
/// Returns null when there is no /SMask or its shape is unsupported.
PdfImageSoftMask? pdfImageSoftMask(
  CosDocument cos,
  CosDictionary dict, {
  int? targetWidth,
  int? targetHeight,
}) {
  final mask = _pdfImageSoftMaskSamples(
    cos,
    dict,
    targetWidth: targetWidth,
    targetHeight: targetHeight,
  );
  return mask == null ? null : pdfApplySoftMaskDecode(cos, dict, mask);
}

/// [mask] - the coverage samples of [imageDict]'s /SMask - mapped through
/// that mask's /Decode array.
///
/// A soft mask is an image, so its samples go through /Decode like any other
/// (§8.9.5.2) before they become alpha. LibreOffice exports every transparent
/// PNG as a DCT colour image under a Flate /SMask written with
/// `/Decode [1 0]` and inverted samples; ignoring the array paints each icon
/// as its matte background with the artwork punched out of it. Returns [mask]
/// itself for the identity `[0 1]` (or an absent/malformed array), otherwise
/// a fresh compact plane - the samples may be a cached stream decode, so they
/// are never rewritten in place.
///
/// The platform-codec DCT mask paths in `dart:ui` call this on the plane they
/// read back; [pdfImageSoftMask] applies it itself.
PdfImageSoftMask pdfApplySoftMaskDecode(
  CosDocument cos,
  CosDictionary imageDict,
  PdfImageSoftMask mask,
) {
  final smask = cos.resolve(imageDict['SMask']);
  if (smask is! CosStream) return mask;
  final table = _softMaskDecodeTable(cos, smask.dictionary);
  if (table == null) return mask;
  final count = mask.width * mask.height;
  final stride = mask.sampleStride;
  final source = mask.alpha;
  if (source.length < (count - 1) * stride + 1) return mask;
  final out = Uint8List(count);
  for (var i = 0, si = 0; i < count; i++, si += stride) {
    out[i] = table[source[si]];
  }
  return PdfImageSoftMask(out, mask.width, mask.height, matte: mask.matte);
}

/// The 256-entry coverage -> alpha table of a soft mask's /Decode
/// `[Dmin Dmax]`, or null for the identity mapping (absent, malformed, or
/// exactly `[0 1]`).
Uint8List? _softMaskDecodeTable(CosDocument cos, CosDictionary maskDict) {
  final decode = cos.resolve(maskDict['Decode']);
  if (decode is! CosArray || decode.length < 2) return null;
  final low = cos.resolve(decode[0]);
  final high = cos.resolve(decode[1]);
  if ((low is! CosInteger && low is! CosReal) ||
      (high is! CosInteger && high is! CosReal)) {
    return null;
  }
  final dMin = _numOf(low);
  final dMax = _numOf(high);
  if (dMin == 0 && dMax == 1) return null;
  final table = Uint8List(256);
  for (var i = 0; i < 256; i++) {
    final value = (dMin + (dMax - dMin) * i / 255) * 255;
    table[i] = value.round().clamp(0, 255);
  }
  return table;
}

PdfImageSoftMask? _pdfImageSoftMaskSamples(
  CosDocument cos,
  CosDictionary dict, {
  int? targetWidth,
  int? targetHeight,
}) {
  final smask = cos.resolve(dict['SMask']);
  if (smask is! CosStream) return null;
  try {
    final filters = pdfImageFilters(cos, smask.dictionary);
    final matte = _matteColor(cos, dict, smask.dictionary);
    if (filters.contains('DCTDecode')) {
      final bytes = cos.decodeStreamData(
        smask,
        stopBeforeFilter: 'DCTDecode',
      );
      final gray = _decodeDctGray(
        bytes,
        targetWidth: targetWidth,
        targetHeight: targetHeight,
      );
      if (gray == null) return null;
      return _targetSizedSoftMask(
        PdfImageSoftMask(
          gray.samples,
          gray.width,
          gray.height,
          matte: matte,
        ),
        targetWidth,
        targetHeight,
      );
    }
    final declaredWidth = _intOf(cos.resolve(smask.dictionary['Width']));
    final declaredHeight = _intOf(cos.resolve(smask.dictionary['Height']));
    if (declaredWidth <= 0 || declaredHeight <= 0) return null;
    final samples = _maskSampleData(
      cos,
      smask,
      declaredWidth,
      declaredHeight,
      _intOf(cos.resolve(smask.dictionary['BitsPerComponent']), fallback: 8),
    );
    if (samples == null) return null;
    final data = samples.data;
    final width = samples.width;
    final height = samples.height;
    final bits = samples.bits;

    if (bits == 8 && data.length >= width * height) {
      return _targetSizedSoftMask(
        PdfImageSoftMask(data, width, height, matte: matte),
        targetWidth,
        targetHeight,
      );
    }
    if (bits == 1) {
      final rowBytes = (width + 7) ~/ 8;
      if (data.length < rowBytes * height) return null;
      final alpha = Uint8List(width * height);
      for (var y = 0; y < height; y++) {
        for (var x = 0; x < width; x++) {
          final bit = (data[y * rowBytes + (x >> 3)] >> (7 - (x & 7))) & 1;
          alpha[y * width + x] = bit == 1 ? 255 : 0;
        }
      }
      return _targetSizedSoftMask(
        PdfImageSoftMask(alpha, width, height, matte: matte),
        targetWidth,
        targetHeight,
      );
    }
    return null;
  } on Exception {
    return null; // unsupported mask: leave the image opaque
  }
}

/// The /Matte colour of a soft mask (§11.6.5.3), converted to straight sRGB
/// bytes through the *parent* image's colour space (the matte is specified in
/// that space). Null when the mask has no /Matte or its colour can't be
/// resolved - in which case no un-preblending happens.
List<int>? _matteColor(
    CosDocument cos, CosDictionary imageDict, CosDictionary maskDict) {
  final raw = cos.resolve(maskDict['Matte']);
  if (raw is! CosArray || raw.items.isEmpty) return null;
  final components = [for (final v in raw.items) _numOf(cos.resolve(v))];
  try {
    final space =
        PdfColorSpace.parse(cos, cos.resolve(imageDict['ColorSpace']));
    if (space.channels != 0 && space.channels != components.length) return null;
    final srgb = space.toSrgb(components);
    return [
      (srgb.red * 255).round().clamp(0, 255),
      (srgb.green * 255).round().clamp(0, 255),
      (srgb.blue * 255).round().clamp(0, 255),
    ];
  } on Exception {
    return null;
  }
}

/// An explicit /Mask stencil stream (§8.9.6.3): 1-bit samples where 1
/// means "masked out" (transparent); /Decode [1 0] flips the polarity.
PdfImageSoftMask? pdfImageStencilMask(
  CosDocument cos,
  CosDictionary dict, {
  int? targetWidth,
  int? targetHeight,
}) {
  final mask = cos.resolve(dict['Mask']);
  if (mask is! CosStream) return null;
  try {
    final declaredWidth = _intOf(cos.resolve(mask.dictionary['Width']));
    final declaredHeight = _intOf(cos.resolve(mask.dictionary['Height']));
    if (declaredWidth <= 0 || declaredHeight <= 0) return null;
    final declaredBits =
        _intOf(cos.resolve(mask.dictionary['BitsPerComponent']), fallback: 1);
    if (declaredBits != 1) return null;
    final decode = cos.resolve(mask.dictionary['Decode']);
    final inverted = decode is CosArray &&
        decode.length > 0 &&
        _numOf(cos.resolve(decode[0])) == 1;
    final samples =
        _maskSampleData(cos, mask, declaredWidth, declaredHeight, declaredBits);
    // A codec that hands back wider samples is not a stencil (§8.9.6.3
    // requires 1 bit per sample), whatever the dictionary declared.
    if (samples == null || samples.bits != 1) return null;
    final data = samples.data;
    final width = samples.width;
    final height = samples.height;
    final rowBytes = (width + 7) ~/ 8;
    if (data.length < rowBytes * height) return null;
    if (targetWidth != null &&
        targetHeight != null &&
        targetWidth > 0 &&
        targetHeight > 0 &&
        (targetWidth < width || targetHeight < height)) {
      // Count the shown bits per target cell straight from the packed rows
      // instead of expanding a byte per source pixel and box-filtering that:
      // the same pixels (see [_stencilCoverage]), without the native-size
      // plane - a 300 ppi scan's page mask is 17 megapixels.
      final tw = targetWidth < width ? targetWidth : width;
      final th = targetHeight < height ? targetHeight : height;
      final scaleT0 = PdfPerf.begin();
      final coverage =
          _stencilCoverage(data, width, inverted, 0, 0, width, height, tw, th);
      PdfPerf.end(PdfPerfPhase.imageDownsample, scaleT0);
      return PdfImageSoftMask(coverage, tw, th);
    }
    // Shown (alpha 255) where the sample is 0, or 1 when /Decode inverts.
    final flip = inverted ? 0 : 0xff;
    final alpha = Uint8List(width * height);
    final wholeBytes = width >> 3;
    for (var y = 0; y < height; y++) {
      final row = y * rowBytes;
      var o = y * width;
      for (var b = 0; b < wholeBytes; b++, o += 8) {
        final shown = data[row + b] ^ flip;
        if (shown == 0) continue; // the plane starts out all masked
        if (shown == 0xff) {
          alpha.fillRange(o, o + 8, 255);
          continue;
        }
        for (var k = 0; k < 8; k++) {
          if ((shown << k) & 0x80 != 0) alpha[o + k] = 255;
        }
      }
      for (var x = wholeBytes << 3; x < width; x++, o++) {
        final bit = (data[row + (x >> 3)] >> (7 - (x & 7))) & 1;
        if (bit != (flip & 1)) alpha[o] = 255;
      }
    }
    return PdfImageSoftMask(alpha, width, height);
  } on Exception {
    return null; // unsupported mask: leave the image opaque
  }
}

PdfImageSoftMask _targetSizedSoftMask(
  PdfImageSoftMask mask,
  int? targetWidth,
  int? targetHeight,
) {
  final scaleT0 = PdfPerf.begin();
  try {
    return _targetSizedSoftMaskUnprofiled(mask, targetWidth, targetHeight);
  } finally {
    PdfPerf.end(PdfPerfPhase.imageDownsample, scaleT0);
  }
}

PdfImageSoftMask _targetSizedSoftMaskUnprofiled(
  PdfImageSoftMask mask,
  int? targetWidth,
  int? targetHeight,
) {
  if (targetWidth == null ||
      targetHeight == null ||
      targetWidth <= 0 ||
      targetHeight <= 0 ||
      (targetWidth >= mask.width && targetHeight >= mask.height)) {
    return mask;
  }
  final width = targetWidth.clamp(1, mask.width);
  final height = targetHeight.clamp(1, mask.height);
  final accelerator = pdfComponentBoxDownsampler;
  if (mask.sampleStride == 1 && accelerator != null) {
    try {
      final accelerated = accelerator(
        mask.alpha,
        mask.width,
        mask.height,
        1,
        width,
        height,
      );
      if (accelerated != null && accelerated.length == width * height) {
        return PdfImageSoftMask(
          accelerated,
          width,
          height,
          matte: mask.matte,
        );
      }
    } catch (_) {
      // Acceleration is opportunistic; retain the exact portable reducer.
    }
  }
  final alpha = Uint8List(width * height);
  var output = 0;
  for (var y = 0; y < height; y++) {
    final sourceY0 = y * mask.height ~/ height;
    var sourceY1 = (y + 1) * mask.height ~/ height;
    if (sourceY1 <= sourceY0) sourceY1 = sourceY0 + 1;
    for (var x = 0; x < width; x++) {
      final sourceX0 = x * mask.width ~/ width;
      var sourceX1 = (x + 1) * mask.width ~/ width;
      if (sourceX1 <= sourceX0) sourceX1 = sourceX0 + 1;
      var sum = 0;
      var count = 0;
      for (var sourceY = sourceY0; sourceY < sourceY1; sourceY++) {
        var source = (sourceY * mask.width + sourceX0) * mask.sampleStride;
        for (var sourceX = sourceX0; sourceX < sourceX1; sourceX++) {
          sum += mask.alpha[source];
          source += mask.sampleStride;
          count++;
        }
      }
      alpha[output++] = sum ~/ count;
    }
  }
  return PdfImageSoftMask(
    alpha,
    width,
    height,
    matte: mask.matte,
  );
}

/// Per-component (min, max) pairs from /Decode, or null when absent or
/// not matching [components].
List<(double, double)>? pdfImageDecodeRanges(
    CosDocument cos, CosDictionary dict, int components) {
  final raw = cos.resolve(dict['Decode']);
  if (raw is! CosArray || raw.length < components * 2) return null;
  final values = <double>[];
  for (var i = 0; i < components * 2; i++) {
    final n = cos.resolve(raw[i]);
    if (n is CosInteger) {
      values.add(n.value.toDouble());
    } else if (n is CosReal) {
      values.add(n.value);
    } else {
      return null;
    }
  }
  final ranges = [
    for (var c = 0; c < components; c++) (values[c * 2], values[c * 2 + 1]),
  ];
  // identity decode: skip the lookup work
  if (ranges.every((r) => r.$1 == 0 && r.$2 == 1)) return null;
  return ranges;
}

/// A 256-entry lookup table mapping a raw 8-bit sample through a /Decode
/// range back to an 8-bit value. Filled with int-typed values for the same
/// dart2js reason as the Indexed palette (see [_indexedPalette]).
Uint8List _decodeLut((double, double) range) {
  final (min, max) = range;
  final lut = Uint8List(256);
  for (var s = 0; s < 256; s++) {
    lut[s] = clampByte(((min + s / 255 * (max - min)) * 255).round());
  }
  return lut;
}

/// Color-key masking ranges (§8.9.6.4): /Mask as an array of [min max]
/// pairs in *raw sample* space; samples inside every range go transparent.
List<(int, int)>? pdfImageColorKeyRanges(
    CosDocument cos, CosDictionary dict, int components) {
  final raw = cos.resolve(dict['Mask']);
  if (raw is! CosArray || raw.length < components * 2) return null;
  final values = <int>[];
  for (var i = 0; i < components * 2; i++) {
    final n = cos.resolve(raw[i]);
    if (n is! CosInteger) return null;
    values.add(n.value);
  }
  return [
    for (var c = 0; c < components; c++) (values[c * 2], values[c * 2 + 1]),
  ];
}

/// A stencil mask carries no colors: 1-bit samples select where the fill
/// color paints. Decode to white pixels with alpha; the device tints them.
/// Default /Decode [0 1] paints where the sample is 0 (§8.9.6.2).
Uint8List? _stencilToRgba(CosDocument cos, CosDictionary dict, Uint8List data,
    int width, int height) {
  final decode = cos.resolve(dict['Decode']);
  final inverted = decode is CosArray &&
      decode.length > 0 &&
      _numOf(cos.resolve(decode[0])) == 1;
  final rowBytes = (width + 7) ~/ 8;
  if (data.length < rowBytes * height) return null;
  final out = Uint8List(width * height * 4);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final bit = (data[y * rowBytes + (x >> 3)] >> (7 - (x & 7))) & 1;
      final paint = inverted ? bit == 1 : bit == 0;
      final i = (y * width + x) * 4;
      out[i] = out[i + 1] = out[i + 2] = 255;
      out[i + 3] = paint ? 255 : 0;
    }
  }
  return out;
}

/// Applies a /Decode lookup and color-key transparency to RGBA pixels in
/// place. Keying compares the pre-/Decode samples (§8.9.6.4), so it runs
/// before the lookup.
void pdfApplyImageDecodeAndColorKey(Uint8List rgba, int components,
    List<(double, double)>? ranges, List<(int, int)>? colorKey) {
  final luts = ranges == null
      ? null
      : [for (var c = 0; c < components; c++) _lutFor(ranges, c)];
  for (var i = 0; i < rgba.length; i += 4) {
    if (colorKey != null) {
      var inside = true;
      for (var c = 0; c < components; c++) {
        final sample = rgba[i + (components == 1 ? 0 : c)];
        if (sample < colorKey[c].$1 || sample > colorKey[c].$2) {
          inside = false;
          break;
        }
      }
      if (inside) rgba[i + 3] = 0;
    }
    if (luts != null) {
      if (components == 1) {
        rgba[i] = rgba[i + 1] = rgba[i + 2] = luts[0][rgba[i]];
      } else {
        rgba[i] = luts[0][rgba[i]];
        rgba[i + 1] = luts[1][rgba[i + 1]];
        rgba[i + 2] = luts[2][rgba[i + 2]];
      }
    }
  }
}

/// Bakes [mask]'s alpha into [rgba], returning the resulting (bytes, width,
/// height). When the mask is HIGHER resolution than the base image - common
/// for /Mask stencils where a tiny colour image carries a large crisp cutout
/// (issue4246: a 50x40 gradient under a 1000x800 letter mask) - the result is
/// built at the mask's resolution with the colour bilinearly upsampled, so the
/// cutout's detail survives instead of being crushed to the base grid (which
/// the device would then upscale into visible blocks). Otherwise the mask is
/// point-sampled onto the base in place. When [premultiply] is true, RGB is
/// premultiplied by the new coverage in the same pixel walk; codec-ready paths
/// use this to avoid immediately scanning the whole image a second time.
(Uint8List, int, int) pdfApplyImageAlpha(
  Uint8List rgba,
  int width,
  int height,
  PdfImageSoftMask mask, {
  bool premultiply = false,
}) {
  final alphaT0 = PdfPerf.begin();
  try {
    return _pdfApplyImageAlphaUnprofiled(
      rgba,
      width,
      height,
      mask,
      premultiply: premultiply,
    );
  } finally {
    PdfPerf.end(PdfPerfPhase.imageAlpha, alphaT0);
  }
}

(Uint8List, int, int) _pdfApplyImageAlphaUnprofiled(
  Uint8List rgba,
  int width,
  int height,
  PdfImageSoftMask mask, {
  required bool premultiply,
}) {
  final matte = mask.matte;
  final mw = mask.width;
  final mh = mask.height;
  final maskAlpha = mask.alpha;
  final stride = mask.sampleStride;

  // Fast path: same-size mask (overwhelming common case) walks linearly with
  // zero per-pixel divisions or coordinate remapping.
  if (mw == width && mh == height) {
    final len = width * height * 4;
    for (var i = 0, m = 0; i < len; i += 4, m += stride) {
      final a = maskAlpha[m];
      rgba[i + 3] = a;
      if (a == 255) continue;
      if (a == 0) {
        if (premultiply) {
          rgba[i] = 0;
          rgba[i + 1] = 0;
          rgba[i + 2] = 0;
        }
        continue;
      }
      if (matte != null) {
        _unpreblend(rgba, i, a, matte);
      }
      if (premultiply) {
        rgba[i] = _div255(rgba[i] * a);
        rgba[i + 1] = _div255(rgba[i + 1] * a);
        rgba[i + 2] = _div255(rgba[i + 2] * a);
      }
    }
    return (rgba, width, height);
  }

  if (mw * mh <= width * height) {
    final maskXs = Int32List(width);
    for (var x = 0; x < width; x++) {
      maskXs[x] = (x * mw ~/ width) * stride;
    }
    for (var y = 0; y < height; y++) {
      final maskRow = (y * mh ~/ height) * mw * stride;
      var i = y * width * 4;
      for (var x = 0; x < width; x++, i += 4) {
        final a = maskAlpha[maskRow + maskXs[x]];
        rgba[i + 3] = a;
        if (a == 255) continue;
        if (a == 0) {
          if (premultiply) {
            rgba[i] = 0;
            rgba[i + 1] = 0;
            rgba[i + 2] = 0;
          }
          continue;
        }
        if (matte != null) {
          _unpreblend(rgba, i, a, matte);
        }
        if (premultiply) {
          rgba[i] = _div255(rgba[i] * a);
          rgba[i + 1] = _div255(rgba[i + 1] * a);
          rgba[i + 2] = _div255(rgba[i + 2] * a);
        }
      }
    }
    return (rgba, width, height);
  }

  // Higher-resolution mask: hoist horizontal lookup tables once and read mask
  // alpha first so fully transparent pixels skip RGB bilinear interpolation.
  final out = Uint8List(mw * mh * 4);
  final x0Off = Int32List(mw);
  final x1Off = Int32List(mw);
  final wxTable = Int32List(mw);
  final maxX = width - 1;
  final maxY = height - 1;
  for (var mx = 0; mx < mw; mx++) {
    final fx = (mx + 0.5) * width / mw - 0.5;
    final x0 = fx.floor();
    final wx = _fixedImageWeight(fx - x0);
    final x0c = x0 < 0 ? 0 : (x0 > maxX ? maxX : x0);
    final x1 = x0 + 1;
    final x1c = x1 < 0 ? 0 : (x1 > maxX ? maxX : x1);
    x0Off[mx] = x0c * 4;
    x1Off[mx] = x1c * 4;
    wxTable[mx] = wx;
  }
  final rowStride = width * 4;
  for (var my = 0; my < mh; my++) {
    final fy = (my + 0.5) * height / mh - 0.5;
    final y0 = fy.floor();
    final wy = _fixedImageWeight(fy - y0);
    final y0c = y0 < 0 ? 0 : (y0 > maxY ? maxY : y0);
    final y1 = y0 + 1;
    final y1c = y1 < 0 ? 0 : (y1 > maxY ? maxY : y1);
    final row0 = y0c * rowStride;
    final row1 = y1c * rowStride;
    var o = my * mw * 4;
    var m = my * mw * stride;
    for (var mx = 0; mx < mw; mx++, o += 4, m += stride) {
      final a = maskAlpha[m];
      if (a == 0 && premultiply) {
        // [out] is zero-initialized; premultiplied alpha-0 pixel is (0,0,0,0).
        continue;
      }
      final xo0 = x0Off[mx];
      final xo1 = x1Off[mx];
      final wx = wxTable[mx];
      final i00 = row0 + xo0;
      final i01 = row0 + xo1;
      final i10 = row1 + xo0;
      final i11 = row1 + xo1;
      final r = _bilinearByteFixed(
          rgba[i00], rgba[i01], rgba[i10], rgba[i11], wx, wy);
      final g = _bilinearByteFixed(
          rgba[i00 + 1], rgba[i01 + 1], rgba[i10 + 1], rgba[i11 + 1], wx, wy);
      final b = _bilinearByteFixed(
          rgba[i00 + 2], rgba[i01 + 2], rgba[i10 + 2], rgba[i11 + 2], wx, wy);
      out[o] = r;
      out[o + 1] = g;
      out[o + 2] = b;
      out[o + 3] = a;
      if (a == 255) continue;
      if (matte != null && a > 0) {
        _unpreblend(out, o, a, matte);
      }
      if (premultiply) {
        out[o] = _div255(out[o] * a);
        out[o + 1] = _div255(out[o + 1] * a);
        out[o + 2] = _div255(out[o + 2] * a);
      }
    }
  }
  return (out, mw, mh);
}

/// Reverses the /Matte preblend for one RGBA pixel at byte offset [i]
/// (§11.6.5.3): a stored sample is `c' = m + a·(c − m)`, so the true colour is
/// `c = m + (c' − m)/a`. [a] is the coverage byte (0-255); [matte] is the
/// straight sRGB matte `[r, g, b]`. Only meaningful for `0 < a < 255`.
void _unpreblend(Uint8List rgba, int i, int a, List<int> matte) {
  for (var c = 0; c < 3; c++) {
    final m = matte[c];
    final recovered = m + (rgba[i + c] - m) * 255 / a;
    rgba[i + c] = recovered.round().clamp(0, 255);
  }
}

/// The parsed ICC profile of an ICCBased image color space, when the
/// engine supports its shape; null falls back to the device family. Gated on
/// the family name so a non-ICCBased image never parses its (potentially
/// expensive) colour space just to discover there is no profile.
/// Parsed ICC profiles, scoped to the document that owns their streams.
///
/// [PdfColorSpace.parse] takes an `iccCache` for exactly this and the
/// interpreter keeps one, but the image path had no way to pass one through
/// its public entry points, so every image re-parsed its profile stream - and
/// a page of tiles shares one profile across all of them. An Expando keeps the
/// cache document-scoped (and collectable with the document) without widening
/// the public signatures.
final Expando<Map<CosStream, IccProfile?>> _iccProfileCache =
    Expando<Map<CosStream, IccProfile?>>('pdfIccProfiles');

IccProfile? _iccProfileFor(CosDocument cos, CosDictionary dict) {
  final space = cos.resolve(dict['ColorSpace']);
  if (space is! CosArray || space.length < 1) return null;
  final family = cos.resolve(space[0]);
  if (family is! CosName || family.value != 'ICCBased') return null;
  final cache = _iccProfileCache[cos] ??= <CosStream, IccProfile?>{};
  return PdfColorSpace.parse(cos, space, iccCache: cache).iccProfile;
}

Uint8List? _toRgba(CosDocument cos, CosDictionary dict, Uint8List data,
    int width, int height, int bits,
    {IccProfile? icc, bool luminosityMask = false}) {
  final count = width * height;
  final out = Uint8List(count * 4);
  final colorContext = PdfColorContext.forDocument(cos);
  final renderingIntent = _imageRenderingIntent(cos, dict);

  final space = pdfImageColorFamily(cos, dict);
  final alternate = _alternateColorSpaceFor(cos, dict);
  final components = alternate?.channels ??
      switch (space) {
        'DeviceRGB' => 3,
        'DeviceGray' => 1,
        'DeviceCMYK' => 4,
        _ => 0,
      };
  final ranges =
      components > 0 ? pdfImageDecodeRanges(cos, dict, components) : null;
  final colorKey = components > 0
      ? pdfImageColorKeyRanges(cos, dict, components)
      : space == 'Indexed'
          ? pdfImageColorKeyRanges(cos, dict, 1)
          : null;

  if (space == 'DeviceGray' && bits == 1) {
    final (min, max) = ranges?[0] ?? (0.0, 1.0);
    final values = [
      clampByte((min * 255).round()),
      clampByte((max * 255).round()),
    ];
    final key = colorKey;
    // A 1-bit sample has only two values, so convert each once into a
    // two-entry RGBA table and expand the bits through it. Converting per
    // pixel cost a PdfColor and three round/clamps each - and, under a CMYK
    // OutputIntent, a full A2B evaluation - on every JBIG2 page (JBIG2 has no
    // scaled path) and every 1-bit image the scaled path does not take.
    final table = Uint8List(8);
    for (var on = 0; on < 2; on++) {
      final color = luminosityMask
          ? PdfColor.gray(values[on] / 255)
          : colorContext.deviceGray(values[on] / 255, intent: renderingIntent);
      table[on * 4] = clampByte((color.red * 255).round());
      table[on * 4 + 1] = clampByte((color.green * 255).round());
      table[on * 4 + 2] = clampByte((color.blue * 255).round());
      table[on * 4 + 3] =
          key != null && on >= key[0].$1 && on <= key[0].$2 ? 0 : 255;
    }
    final rowBytes = (width + 7) ~/ 8;
    // Each table entry is one RGBA pixel. Read back as a 32-bit word through
    // the table's own buffer it is in host byte order - exactly how a word
    // store lays it into [out] - so a pixel is one store, eight per byte.
    final entries = Uint32List.view(table.buffer);
    final off = entries[0], on = entries[1];
    final pixels = Uint32List.view(out.buffer, out.offsetInBytes, count);
    final wholeBytes = width >> 3;
    var i = 0;
    for (var y = 0; y < height; y++) {
      final row = y * rowBytes;
      for (var b = 0; b < wholeBytes; b++) {
        final byte = data[row + b];
        pixels[i] = (byte & 0x80) != 0 ? on : off;
        pixels[i + 1] = (byte & 0x40) != 0 ? on : off;
        pixels[i + 2] = (byte & 0x20) != 0 ? on : off;
        pixels[i + 3] = (byte & 0x10) != 0 ? on : off;
        pixels[i + 4] = (byte & 0x08) != 0 ? on : off;
        pixels[i + 5] = (byte & 0x04) != 0 ? on : off;
        pixels[i + 6] = (byte & 0x02) != 0 ? on : off;
        pixels[i + 7] = (byte & 0x01) != 0 ? on : off;
        i += 8;
      }
      for (var x = wholeBytes << 3; x < width; x++) {
        pixels[i++] =
            ((data[row + (x >> 3)] >> (7 - (x & 7))) & 1) != 0 ? on : off;
      }
    }
    return out;
  }
  if (space == 'Indexed') {
    return _indexedToRgba(cos, dict, data, width, height, bits, out,
        colorKey: colorKey);
  }
  if (bits == 16) {
    return _toRgba16(
      data,
      width,
      height,
      out,
      space,
      components,
      ranges,
      colorKey,
      alternate,
      icc,
      colorContext,
      renderingIntent,
    );
  }
  if (bits != 8) return null;
  if (alternate != null) {
    return _alternateToRgba(
      data,
      width,
      height,
      out,
      alternate,
      ranges,
      colorKey,
    );
  }

  switch (space) {
    case 'DeviceRGB':
      if (data.length < count * 3) return null;
      // An sRGB-equivalent profile is an 8-bit no-op - take the unmanaged
      // path (#531, the single most common ICCBased RGB case).
      final rgbIcc = icc != null &&
              icc.channels == 3 &&
              (!icc.isSrgb || colorContext.outputProfile != null)
          ? icc
          : null;
      // Fast path: no colour management, identity /Decode, no color key - the
      // RGB samples copy straight through (the LUTs would be identity and the
      // alpha is a constant 255), with no per-pixel list allocation.
      if (rgbIcc == null && ranges == null && colorKey == null) {
        for (var i = 0; i < count; i++) {
          final s = i * 3, o = i * 4;
          out[o] = data[s];
          out[o + 1] = data[s + 1];
          out[o + 2] = data[s + 2];
          out[o + 3] = 255;
        }
        return out;
      }
      final lut0 = _lutFor(ranges, 0),
          lut1 = _lutFor(ranges, 1),
          lut2 = _lutFor(ranges, 2);
      final key = colorKey;
      // Matrix/TRC profiles transform allocation-free straight from bytes
      // (#531); with an identity /Decode the samples pass through untouched.
      final rgb8 =
          colorContext.outputProfile == null ? rgbIcc?.rgb8Transform : null;
      if (rgb8 != null && ranges == null && key == null) {
        for (var i = 0; i < count; i++) {
          final s = i * 3, o = i * 4;
          rgb8(data, s, out, o);
          out[o + 3] = 255;
        }
        return out;
      }
      // Under a CMYK OutputIntent (#755) every ICC RGB pixel runs the whole
      // source A2B -> black-point compensation -> output B2A -> output A2B
      // chain, which is nearly all of such a decode. #399 measured this tuple
      // memo flat when a miss was one matrix transform; with that chain a
      // miss costs microseconds, and flat press artwork repeats a few hundred
      // tuples across megapixels. A hit is the exact value the chain produced
      // for the exact tuple, so the output is unchanged byte for byte.
      final memo = rgbIcc == null ? null : _ColorMemo.forPixels(count, 3);
      // Reused across misses: the conversion reads it and keeps no reference.
      final iccValues = rgbIcc == null ? null : Float64List(3);
      for (var i = 0; i < count; i++) {
        final s = i * 3, o = i * 4;
        final r = data[s], g = data[s + 1], b = data[s + 2];
        if (rgbIcc != null) {
          var rgb = memo!.lookup(data, s);
          if (rgb < 0) {
            iccValues![0] = lut0[r] / 255;
            iccValues[1] = lut1[g] / 255;
            iccValues[2] = lut2[b] / 255;
            final c = colorContext.iccToSrgb(rgbIcc, iccValues,
                intent: renderingIntent);
            // `& 0xff` is exactly what the unclamped byte store did.
            rgb = (((c.red * 255).round() & 0xff) << 16) |
                (((c.green * 255).round() & 0xff) << 8) |
                ((c.blue * 255).round() & 0xff);
            memo.store(data, s, rgb);
          }
          out[o] = (rgb >> 16) & 0xff;
          out[o + 1] = (rgb >> 8) & 0xff;
          out[o + 2] = rgb & 0xff;
        } else {
          out[o] = lut0[r];
          out[o + 1] = lut1[g];
          out[o + 2] = lut2[b];
        }
        out[o + 3] = key != null &&
                r >= key[0].$1 &&
                r <= key[0].$2 &&
                g >= key[1].$1 &&
                g <= key[1].$2 &&
                b >= key[2].$1 &&
                b <= key[2].$2
            ? 0
            : 255;
      }
      return out;
    case 'DeviceGray':
      if (data.length < count) return null;
      final lut = _lutFor(ranges, 0);
      if (luminosityMask) {
        final key = colorKey;
        for (var i = 0; i < count; i++) {
          final o = i * 4, s = data[i], value = lut[s];
          out[o] = out[o + 1] = out[o + 2] = value;
          out[o + 3] =
              key != null && s >= key[0].$1 && s <= key[0].$2 ? 0 : 255;
        }
        return out;
      }
      final grayIcc = icc != null &&
              icc.channels == 1 &&
              (!icc.isSrgb || colorContext.outputProfile != null)
          ? icc
          : null;
      final key = colorKey;
      // Fast path: identity /Decode, no ICC, no color key - replicate the gray
      // sample into RGB with constant 255 alpha, no per-pixel allocation.
      if (grayIcc == null &&
          colorContext.outputProfile == null &&
          ranges == null &&
          key == null) {
        for (var i = 0; i < count; i++) {
          final o = i * 4, v = data[i];
          out[o] = out[o + 1] = out[o + 2] = v;
          out[o + 3] = 255;
        }
        return out;
      }
      final grayLut = grayIcc != null
          ? [
              for (var v = 0; v < 256; v++)
                colorContext.iccToSrgb(grayIcc, [lut[v] / 255],
                    intent: renderingIntent)
            ]
          : colorContext.outputProfile == null
              ? null
              : [
                  for (var v = 0; v < 256; v++)
                    colorContext.deviceGray(lut[v] / 255,
                        intent: renderingIntent)
                ];
      for (var i = 0; i < count; i++) {
        final o = i * 4, s = data[i];
        if (grayLut != null) {
          final c = grayLut[s];
          out[o] = (c.red * 255).round();
          out[o + 1] = (c.green * 255).round();
          out[o + 2] = (c.blue * 255).round();
        } else {
          out[o] = out[o + 1] = out[o + 2] = lut[s];
        }
        out[o + 3] = key != null && s >= key[0].$1 && s <= key[0].$2 ? 0 : 255;
      }
      return out;
    case 'DeviceCMYK':
      if (data.length < count * 4) return null;
      final lut0 = _lutFor(ranges, 0),
          lut1 = _lutFor(ranges, 1),
          lut2 = _lutFor(ranges, 2),
          lut3 = _lutFor(ranges, 3);
      final cmykIcc = icc != null && icc.channels == 4 ? icc : null;
      final outputIcc = colorContext.outputProfile?.channels == 4
          ? colorContext.outputProfile
          : null;
      final cmykTransform = cmykIcc ?? outputIcc;
      final key = colorKey;
      final accelerator = pdfDeviceCmykToRgba;
      if (accelerator != null && cmykTransform == null && key == null) {
        try {
          // Stream decoders may legally leave trailing bytes after the image
          // samples. Do not make an otherwise valid fast path fail its output
          // length check, or ask a native/WASM converter to read them.
          var samples = data.length == count * 4
              ? data
              : Uint8List.sublistView(data, 0, count * 4);
          // `/Decode` is semantic sample mapping, not colour management. Fold
          // its four tiny lookup tables into one linear byte pass, then retain
          // the bulk converter for the expensive CMYK polynomial. This is
          // particularly important for Adobe CMYK JPEGs, which commonly carry
          // `/Decode [1 0 1 0 1 0 1 0]`: falling back to the per-pixel Dart
          // polynomial made a display-sized scan hundreds of milliseconds
          // slower in dart2js even though its JPEG IDCT was already native.
          if (ranges != null) {
            final decoded = Uint8List(count * 4);
            for (var i = 0; i < decoded.length; i += 4) {
              decoded[i] = lut0[samples[i]];
              decoded[i + 1] = lut1[samples[i + 1]];
              decoded[i + 2] = lut2[samples[i + 2]];
              decoded[i + 3] = lut3[samples[i + 3]];
            }
            samples = decoded;
          }
          final accelerated = accelerator(samples);
          if (accelerated != null && accelerated.length == count * 4) {
            return accelerated;
          }
        } catch (_) {
          // As with the JPEG hook, native/WASM acceleration is opportunistic;
          // malformed output or a missing runtime keeps the portable path.
        }
      }
      // CMYK→RGB is the heaviest per-pixel path by a wide margin: a quadratic
      // polynomial, or - for an ICCBased CMYK press profile - a 4-D CLUT
      // interpolation over 16 cell corners. Measured at ratio 2.0 on the Ghent
      // suite, DeviceCMYK images are 55% of all image-decode time in a record
      // serialize, at 0.15 µs/px unmanaged and 0.85 µs/px through an ICC v4
      // profile (issue #451).
      //
      // The tuple → colour memo is the same trick [_alternateToRgba] already
      // uses for tint transforms, and it pays here for the same reason: press
      // artwork reuses a handful of inks, so the distinct-tuple count is a
      // small fraction of the pixel count. A hit returns the value the
      // conversion would have computed for that exact tuple, so the output is
      // unchanged byte for byte - only the number of conversions falls.
      final memo = _ColorMemo.forPixels(count, 4);
      // Reused across pixels: the ICC transform reads its input and keeps no
      // reference to it, so one buffer serves the whole image.
      final iccValues = cmykTransform == null ? null : Float64List(4);
      for (var i = 0; i < count; i++) {
        final base = i * 4;
        final s0 = data[base],
            s1 = data[base + 1],
            s2 = data[base + 2],
            s3 = data[base + 3];
        var rgb = memo == null ? -1 : memo.lookup(data, base);
        if (rgb < 0) {
          if (cmykTransform != null) {
            iccValues![0] = lut0[s0] / 255;
            iccValues[1] = lut1[s1] / 255;
            iccValues[2] = lut2[s2] / 255;
            iccValues[3] = lut3[s3] / 255;
            final color = cmykIcc != null
                ? colorContext.iccToSrgb(cmykIcc, iccValues,
                    intent: renderingIntent)
                : cmykTransform.toSrgb(iccValues, intent: renderingIntent);
            rgb = (clampByte((color.red * 255).round()) << 16) |
                (clampByte((color.green * 255).round()) << 8) |
                clampByte((color.blue * 255).round());
          } else {
            rgb = _deviceCmykRgb8(lut0[s0], lut1[s1], lut2[s2], lut3[s3]);
          }
          memo?.store(data, base, rgb);
        }
        out[base] = (rgb >> 16) & 0xff;
        out[base + 1] = (rgb >> 8) & 0xff;
        out[base + 2] = rgb & 0xff;
        out[base + 3] = key != null &&
                s0 >= key[0].$1 &&
                s0 <= key[0].$2 &&
                s1 >= key[1].$1 &&
                s1 <= key[1].$2 &&
                s2 >= key[2].$1 &&
                s2 <= key[2].$2 &&
                s3 >= key[3].$1 &&
                s3 <= key[3].$2
            ? 0
            : 255;
      }
      return out;
  }
  return null;
}

/// Converts big-endian 16-bit image samples without throwing away their low
/// byte before colour management. PDF permits 16-bit samples for every image
/// colour space (§8.9.5); the Ghent 180–184/181 patches pair the same artwork
/// at 16 and 8 bits specifically to expose renderers that reject this path.
Uint8List? _toRgba16(
  Uint8List data,
  int width,
  int height,
  Uint8List out,
  String space,
  int components,
  List<(double, double)>? ranges,
  List<(int, int)>? colorKey,
  PdfColorSpace? alternate,
  IccProfile? icc,
  PdfColorContext colorContext,
  PdfRenderingIntent renderingIntent,
) {
  final count = width * height;
  if (components <= 0 || data.length < count * components * 2) return null;
  final values = Float64List(components);
  final view = ByteData.sublistView(data);

  // The colour of [values], packed as 8-bit RGB.
  int convert() {
    final PdfColor color;
    if (alternate != null) {
      color = alternate.toSrgbIntent(values, renderingIntent);
    } else if (icc != null && icc.channels == components) {
      color = colorContext.iccToSrgb(icc, values, intent: renderingIntent);
    } else {
      color = switch (space) {
        'DeviceGray' =>
          colorContext.deviceGray(values[0], intent: renderingIntent),
        'DeviceCMYK' => colorContext.deviceCmyk(
            values[0], values[1], values[2], values[3],
            intent: renderingIntent),
        'DeviceRGB' => PdfColor(values[0], values[1], values[2]),
        _ => colorFromComponents(values, components),
      };
    }
    return (clampByte((color.red * 255).round()) << 16) |
        (clampByte((color.green * 255).round()) << 8) |
        clampByte((color.blue * 255).round());
  }

  if (components == 1) {
    // One component: the colour is a function of the raw sample alone, and
    // there are only 65536 of those, so convert each distinct sample once
    // into a table filled on demand. Under an OutputIntent (#755) a 16-bit
    // gray pixel is an ICC chain per pixel otherwise. Wider tuples are not
    // memoised: 16-bit RGB/CMYK samples almost never repeat.
    final (min, max) = ranges?[0] ?? (0.0, 1.0);
    final key = colorKey?[0];
    final table = Int32List(65536)..fillRange(0, 65536, -1);
    for (var pixel = 0; pixel < count; pixel++) {
      final raw = view.getUint16(pixel * 2);
      var rgb = table[raw];
      if (rgb < 0) {
        values[0] = clampUnit(min + raw / 65535 * (max - min));
        rgb = table[raw] = convert();
      }
      final output = pixel * 4;
      out[output] = rgb >> 16;
      out[output + 1] = (rgb >> 8) & 0xff;
      out[output + 2] = rgb & 0xff;
      out[output + 3] = key != null && raw >= key.$1 && raw <= key.$2 ? 0 : 255;
    }
    return out;
  }

  for (var pixel = 0; pixel < count; pixel++) {
    final sampleBase = pixel * components;
    var masked = colorKey != null;
    for (var c = 0; c < components; c++) {
      final raw = view.getUint16((sampleBase + c) * 2);
      final range = ranges?[c] ?? (0.0, 1.0);
      values[c] = clampUnit(range.$1 + raw / 65535 * (range.$2 - range.$1));
      if (colorKey != null && (raw < colorKey[c].$1 || raw > colorKey[c].$2)) {
        masked = false;
      }
    }
    final rgb = convert();
    final output = pixel * 4;
    out[output] = rgb >> 16;
    out[output + 1] = (rgb >> 8) & 0xff;
    out[output + 2] = rgb & 0xff;
    out[output + 3] = masked ? 0 : 255;
  }
  return out;
}

PdfRenderingIntent _imageRenderingIntent(CosDocument cos, CosDictionary dict) {
  final value = cos.resolve(dict['Intent']);
  return switch (value) {
    CosName(value: 'Perceptual') => PdfRenderingIntent.perceptual,
    CosName(value: 'Saturation') => PdfRenderingIntent.saturation,
    CosName(value: 'AbsoluteColorimetric') =>
      PdfRenderingIntent.absoluteColorimetric,
    _ => PdfRenderingIntent.relativeColorimetric,
  };
}

/// The DeviceCMYK polynomial from [PdfColor.cmyk], evaluated directly into
/// packed 8-bit sRGB for image pixels. The image path already has clamped
/// bytes, so constructing a three-double [PdfColor], clamping four normalized
/// inputs, and immediately quantizing it back to bytes is pure overhead in the
/// hottest decode loop.
int _deviceCmykRgb8(int cyan, int magenta, int yellow, int black) {
  final c = cyan / 255;
  final m = magenta / 255;
  final y = yellow / 255;
  final k = black / 255;

  final r = 255 +
      c *
          (-4.387332384609988 * c +
              54.48615194189176 * m +
              18.82290502165302 * y +
              212.25662451639585 * k +
              -285.2331026137004) +
      m *
          (1.7149763477362134 * m +
              -5.6096736904047315 * y +
              -17.873870861415444 * k +
              -5.497006427196366) +
      y *
          (-2.5217340131683033 * y +
              -21.248923337353073 * k +
              17.5119270841813) +
      k * (-21.86122147463605 * k + -189.48180835922747);

  final g = 255 +
      c *
          (8.841041422036149 * c +
              60.118027045597366 * m +
              6.871425592049007 * y +
              31.159100130055922 * k +
              -79.2970844816548) +
      m *
          (-15.310361306967817 * m +
              17.575251261109482 * y +
              131.35250912493976 * k +
              -190.9453302588951) +
      y * (4.444339102852739 * y + 9.8632861493405 * k + -24.86741582555878) +
      k * (-20.737325471181034 * k + -187.80453709719578);

  final b = 255 +
      c *
          (0.8842522430003296 * c +
              8.078677503112928 * m +
              30.89978309703729 * y +
              -0.23883238689178934 * k +
              -14.183576799673286) +
      m *
          (10.49593273432072 * m +
              63.02378494754052 * y +
              50.606957656360734 * k +
              -112.23884253719248) +
      y *
          (0.03296041114873217 * y +
              115.60384449646641 * k +
              -193.58209356861505) +
      k * (-22.33816807309886 * k + -180.12613974708367);

  return (clampByte(r.round()) << 16) |
      (clampByte(g.round()) << 8) |
      clampByte(b.round());
}

/// A fixed-size, direct-mapped memo from an 8-bit sample tuple to the packed
/// sRGB triple its colour conversion produces (issue #451).
///
/// Colour conversion is the dominant per-pixel cost of decoding a CMYK image
/// or anything behind a tint transform, and the tuples repeat heavily: press
/// artwork is built from a small ink palette, and even a photograph has strong
/// local coherence. A hit returns the value the conversion computed for that
/// **exact** tuple, so a decode is byte-identical with the memo on or off - it
/// only converts less often.
///
/// Direct-mapped rather than a `Map`: a fixed pair of typed arrays means no
/// hashing of boxed keys, no rehash growth, and no cliff when the working set
/// exceeds capacity - a colliding tuple simply evicts and is recomputed, where
/// a size-capped `Map` stops learning entirely and then pays a failed lookup
/// on every remaining pixel.
///
/// Keys are compared as raw component bytes rather than packed into one int.
/// A packed key is the obvious encoding and the wrong one here: past four
/// 8-bit components it exceeds 32 bits, where dart2js's bitwise operators wrap
/// and the VM's do not, so two different tuples would compare equal on the web
/// and silently take each other's colour.
class _ColorMemo {
  _ColorMemo._(this._components, int slots)
      : _mask = slots - 1,
        _keys = Uint8List(slots * _components),
        _rgb = Int32List(slots)..fillRange(0, slots, _empty);

  /// Packed sRGB is never negative, so -1 marks a slot that was never filled.
  static const int _empty = -1;

  /// Slot-count bounds. The floor is 256 because that is the number of
  /// distinct samples a single-colorant space can produce at all, so a
  /// Separation image is collision-free at the smallest table worth
  /// allocating. The ceiling keeps a large image's tables (~128 KB at four
  /// components) small against the megabytes of RGBA it decodes to.
  static const int _minSlots = 1 << 8;
  static const int _maxSlots = 1 << 14;

  /// Per-component multipliers for the slot hash. Every partial sum stays far
  /// inside the 53-bit range dart2js gives a plain int, so a tuple maps to the
  /// same slot on the VM and on the web.
  static const List<int> _hashPrimes = [
    7, 31, 127, 8191, 131071, 524287, 2097143, 8388593, //
  ];

  final int _components;
  final int _mask;
  final Uint8List _keys;
  final Int32List _rgb;

  /// The slot [lookup] last probed, so [store] fills it without rehashing.
  int _slot = 0;

  /// A memo for an image of [pixels] pixels in a [components]-channel space,
  /// or null when the space is wider than the hash can key.
  ///
  /// The table is sized to the image rather than gated behind a minimum pixel
  /// count. A fixed floor looks reasonable and gets the trade backwards: the
  /// case it excludes is the small image, which is exactly where a memo is
  /// most effective - a 90x90 spot-colour logo has at most 256 distinct
  /// samples and an expensive type 4 tint transform to evaluate for each, so
  /// a floor would make it pay 8100 evaluations to avoid allocating a table
  /// that only ever needed to be a couple of kilobytes.
  static _ColorMemo? forPixels(int pixels, int components) {
    if (components <= 0 || components > _hashPrimes.length) return null;
    var slots = _minSlots;
    while (slots < pixels && slots < _maxSlots) {
      slots <<= 1;
    }
    return _ColorMemo._(components, slots);
  }

  /// The packed sRGB remembered for the [_components] samples starting at
  /// [base] in [data], or -1 on a miss. After a miss the caller converts and
  /// hands the result to [store].
  int lookup(Uint8List data, int base) {
    var hash = 0;
    for (var c = 0; c < _components; c++) {
      hash += data[base + c] * _hashPrimes[c];
    }
    _slot = hash & _mask;
    final rgb = _rgb[_slot];
    if (rgb == _empty) return _empty;
    final keyBase = _slot * _components;
    for (var c = 0; c < _components; c++) {
      if (_keys[keyBase + c] != data[base + c]) return _empty;
    }
    return rgb;
  }

  /// Remembers [rgb] as the colour of the tuple at [base], in the slot the
  /// matching [lookup] probed. The tuple is re-read rather than cached because
  /// a miss may be an eviction, which has to overwrite the resident key too.
  void store(Uint8List data, int base, int rgb) {
    final keyBase = _slot * _components;
    for (var c = 0; c < _components; c++) {
      _keys[keyBase + c] = data[base + c];
    }
    _rgb[_slot] = rgb;
  }
}

/// Separation and DeviceN samples reach the alternate space through a tint
/// transform, which - a type 4 calculator especially - costs orders of
/// magnitude more per pixel than the device spaces' copy. Samples are 8 bits,
/// so one colorant has at most 256 distinct inputs and two at most 65536,
/// against the millions of pixels in a scan: evaluate each distinct tuple
/// once and index the answer afterwards, the way [_indexedToRgba] resolves
/// its palette up front.
Uint8List? _alternateToRgba(
  Uint8List data,
  int width,
  int height,
  Uint8List out,
  PdfColorSpace alternate,
  List<(double, double)>? ranges,
  List<(int, int)>? colorKey,
) {
  final count = width * height;
  final components = alternate.channels;
  if (data.length < count * components) return null;
  final luts = [for (var c = 0; c < components; c++) _lutFor(ranges, c)];
  // A one-colorant Separation/DeviceN image has only 256 possible input
  // tuples. Resolve the tint transform once per byte value and use a direct
  // LUT instead of hashing and comparing the same one-byte key for every
  // pixel. This is exact (the LUT calls the same transform with the same
  // decoded sample) and is the common press-artwork case.
  if (components == 1) {
    final rgbLut = Int32List(256);
    final values = Float64List(1);
    final key = colorKey?.first;
    for (var sample = 0; sample < 256; sample++) {
      values[0] = luts[0][sample] / 255;
      final color = alternate.toSrgb(values);
      rgbLut[sample] = ((color.red * 255).round().clamp(0, 255) << 16) |
          ((color.green * 255).round().clamp(0, 255) << 8) |
          (color.blue * 255).round().clamp(0, 255);
    }

    // RGBA8888 is one native-endian 32-bit word on every supported browser
    // and mainstream Flutter target. Expanding the 8-bit tint image one word
    // at a time instead of four indexed byte stores removes most of this hot
    // loop's dart2js overhead while retaining a portable byte-order fallback.
    if (Endian.host == Endian.little) {
      final rgbaLut = Uint32List(256);
      for (var sample = 0; sample < 256; sample++) {
        final rgb = rgbLut[sample];
        final alpha =
            key != null && sample >= key.$1 && sample <= key.$2 ? 0 : 0xff;
        rgbaLut[sample] = (alpha << 24) |
            ((rgb & 0xff) << 16) |
            (rgb & 0xff00) |
            ((rgb >> 16) & 0xff);
      }
      final words = Uint32List.view(out.buffer, out.offsetInBytes, count);
      for (var i = 0; i < count; i++) {
        words[i] = rgbaLut[data[i]];
      }
      return out;
    }
    for (var i = 0; i < count; i++) {
      final sample = data[i];
      final rgb = rgbLut[sample];
      final outBase = i * 4;
      out[outBase] = (rgb >> 16) & 0xff;
      out[outBase + 1] = (rgb >> 8) & 0xff;
      out[outBase + 2] = rgb & 0xff;
      out[outBase + 3] =
          key != null && sample >= key.$1 && sample <= key.$2 ? 0 : 255;
    }
    return out;
  }
  final memo = _ColorMemo.forPixels(count, components);
  // Reused across pixels: evaluateAt reads its input and keeps no reference.
  final values = Float64List(components);

  for (var i = 0; i < count; i++) {
    final base = i * components;
    var rgb = memo == null ? -1 : memo.lookup(data, base);
    if (rgb < 0) {
      for (var c = 0; c < components; c++) {
        values[c] = luts[c][data[base + c]] / 255;
      }
      final color = alternate.toSrgb(values);
      rgb = ((color.red * 255).round().clamp(0, 255) << 16) |
          ((color.green * 255).round().clamp(0, 255) << 8) |
          ((color.blue * 255).round().clamp(0, 255));
      memo?.store(data, base, rgb);
    }
    out[i * 4] = (rgb >> 16) & 0xff;
    out[i * 4 + 1] = (rgb >> 8) & 0xff;
    out[i * 4 + 2] = rgb & 0xff;
    var masked = false;
    if (colorKey != null) {
      masked = true;
      for (var c = 0; c < components; c++) {
        final sample = data[base + c];
        if (sample < colorKey[c].$1 || sample > colorKey[c].$2) {
          masked = false;
          break;
        }
      }
    }
    out[i * 4 + 3] = masked ? 0 : 255;
  }
  return out;
}

final Uint8List _identityLut =
    Uint8List.fromList([for (var i = 0; i < 256; i++) i]);

Uint8List _lutFor(List<(double, double)>? ranges, int component) =>
    ranges == null ? _identityLut : _decodeLut(ranges[component]);

/// Indexed images: samples are palette indices at 1/2/4/8 bits per pixel;
/// the palette lives in any base space we can map to RGB (DeviceRGB and
/// -Gray and -CMYK, directly or behind ICCBased/CalRGB/CalGray, the /Lab CIE
/// space, or a Separation/DeviceN tint transform).
Uint8List? _indexedToRgba(CosDocument cos, CosDictionary dict, Uint8List data,
    int width, int height, int bits, Uint8List out,
    {List<(int, int)>? colorKey}) {
  final paletteInfo =
      _indexedPalette(cos, dict, intent: _imageRenderingIntent(cos, dict));
  if (paletteInfo == null) return null;
  final palette = paletteInfo.$1;
  final paletteCount = paletteInfo.$2;
  if (bits != 1 && bits != 2 && bits != 4 && bits != 8) return null;
  if (paletteCount == 0) return null;

  final rowBytes = (width * bits + 7) ~/ 8;
  if (data.length < rowBytes * height) return null;

  // Every possible sample resolves to one RGBA pixel, so build that table
  // once - out-of-range indices clamp to entry 0, and color-key ranges compare
  // the raw index sample (§8.9.6.4) - and expand each sample with a single
  // 32-bit store. Read back through the table's own buffer a word is in host
  // byte order, exactly how a word store lays it into [out]. The per-pixel
  // palette arithmetic, color-key test and four byte stores this replaces
  // dominated CAD sheets that tile a drawing into thousands of small
  // Indexed images.
  final entryCount = 1 << bits;
  final table = Uint8List(entryCount * 4);
  for (var raw = 0; raw < entryCount; raw++) {
    final index = raw >= paletteCount ? 0 : raw;
    table[raw * 4] = palette[index * 3];
    table[raw * 4 + 1] = palette[index * 3 + 1];
    table[raw * 4 + 2] = palette[index * 3 + 2];
    table[raw * 4 + 3] =
        colorKey != null && raw >= colorKey[0].$1 && raw <= colorKey[0].$2
            ? 0
            : 255;
  }
  final entries = Uint32List.view(table.buffer);
  final pixels = Uint32List.view(out.buffer, out.offsetInBytes, width * height);
  var i = 0;
  if (bits == 8) {
    for (var y = 0; y < height; y++) {
      final row = y * rowBytes;
      for (var x = 0; x < width; x++) {
        pixels[i++] = entries[data[row + x]];
      }
    }
    return out;
  }
  final perByte = 8 ~/ bits;
  final mask = entryCount - 1;
  final wholeBytes = width ~/ perByte;
  for (var y = 0; y < height; y++) {
    final row = y * rowBytes;
    for (var b = 0; b < wholeBytes; b++) {
      final byte = data[row + b];
      for (var shift = 8 - bits; shift >= 0; shift -= bits) {
        pixels[i++] = entries[(byte >> shift) & mask];
      }
    }
    for (var x = wholeBytes * perByte; x < width; x++) {
      final byte = data[row + x ~/ perByte];
      final shift = 8 - bits * (x % perByte + 1);
      pixels[i++] = entries[(byte >> shift) & mask];
    }
  }
  return out;
}

/// [_indexedToRgba] followed by [downsamplePdfDecodedPixels], in one pass and
/// byte-for-byte identical to it for an opaque (unkeyed) image: the same cell
/// geometry, no upscale, and each channel the truncated mean of the palette
/// entries the cell's samples name. Returns null where [_indexedToRgba] would.
({Uint8List rgba, int width, int height})? _indexedToRgbaDownsampled(
    CosDocument cos,
    CosDictionary dict,
    Uint8List data,
    int width,
    int height,
    int bits,
    int targetWidth,
    int targetHeight) {
  var tw = targetWidth < 1 ? 1 : targetWidth;
  var th = targetHeight < 1 ? 1 : targetHeight;
  if (tw >= width && th >= height) return null; // the full decode is the size
  if (tw > width) tw = width;
  if (th > height) th = height;
  if (bits != 1 && bits != 2 && bits != 4 && bits != 8) return null;
  final paletteInfo =
      _indexedPalette(cos, dict, intent: _imageRenderingIntent(cos, dict));
  if (paletteInfo == null) return null;
  final palette = paletteInfo.$1;
  final paletteCount = paletteInfo.$2;
  if (paletteCount == 0) return null;
  final rowBytes = (width * bits + 7) ~/ 8;
  if (data.length < rowBytes * height) return null;

  // Per-sample channel tables (out-of-range indices clamp to entry 0).
  final entryCount = 1 << bits;
  final reds = Int32List(entryCount);
  final greens = Int32List(entryCount);
  final blues = Int32List(entryCount);
  for (var raw = 0; raw < entryCount; raw++) {
    final index = raw >= paletteCount ? 0 : raw;
    reds[raw] = palette[index * 3];
    greens[raw] = palette[index * 3 + 1];
    blues[raw] = palette[index * 3 + 2];
  }
  // Unpack one source row of samples at a time; 8-bit rows are read in place.
  final samples = bits == 8 ? null : Uint8List(width);
  final x0s = Int32List(tw);
  final x1s = Int32List(tw);
  for (var tx = 0; tx < tw; tx++) {
    final sx0 = tx * width ~/ tw;
    var sx1 = (tx + 1) * width ~/ tw;
    if (sx1 <= sx0) sx1 = sx0 + 1;
    x0s[tx] = sx0;
    x1s[tx] = sx1;
  }
  final r = Int32List(tw), g = Int32List(tw), b = Int32List(tw);
  final out = Uint8List(tw * th * 4);
  var di = 0;
  for (var ty = 0; ty < th; ty++) {
    final sy0 = ty * height ~/ th;
    var sy1 = (ty + 1) * height ~/ th;
    if (sy1 <= sy0) sy1 = sy0 + 1;
    r.fillRange(0, tw, 0);
    g.fillRange(0, tw, 0);
    b.fillRange(0, tw, 0);
    for (var sy = sy0; sy < sy1; sy++) {
      final row = sy * rowBytes;
      final Uint8List line;
      final int base;
      if (samples == null) {
        line = data;
        base = row;
      } else {
        if (bits == 4) {
          var x = 0;
          var bi = row;
          final pairs = width >> 1;
          for (var k = 0; k < pairs; k++) {
            final v = data[bi++];
            samples[x++] = v >> 4;
            samples[x++] = v & 0x0F;
          }
          if (x < width) samples[x] = data[bi] >> 4;
        } else if (bits == 2) {
          var x = 0;
          var bi = row;
          final quads = width >> 2;
          for (var k = 0; k < quads; k++) {
            final v = data[bi++];
            samples[x++] = v >> 6;
            samples[x++] = (v >> 4) & 3;
            samples[x++] = (v >> 2) & 3;
            samples[x++] = v & 3;
          }
          if (x < width) {
            final v = data[bi];
            for (var shift = 6; x < width; shift -= 2) {
              samples[x++] = (v >> shift) & 3;
            }
          }
        } else {
          // bits == 1
          var x = 0;
          var bi = row;
          final full = width >> 3;
          for (var k = 0; k < full; k++) {
            final v = data[bi++];
            samples[x++] = (v >> 7) & 1;
            samples[x++] = (v >> 6) & 1;
            samples[x++] = (v >> 5) & 1;
            samples[x++] = (v >> 4) & 1;
            samples[x++] = (v >> 3) & 1;
            samples[x++] = (v >> 2) & 1;
            samples[x++] = (v >> 1) & 1;
            samples[x++] = v & 1;
          }
          if (x < width) {
            final v = data[bi];
            for (var shift = 7; x < width; shift--) {
              samples[x++] = (v >> shift) & 1;
            }
          }
        }
        line = samples;
        base = 0;
      }
      for (var tx = 0; tx < tw; tx++) {
        var cr = 0, cg = 0, cb = 0;
        final end = base + x1s[tx];
        for (var i = base + x0s[tx]; i < end; i++) {
          final raw = line[i];
          cr += reds[raw];
          cg += greens[raw];
          cb += blues[raw];
        }
        r[tx] += cr;
        g[tx] += cg;
        b[tx] += cb;
      }
    }
    final rows = sy1 - sy0;
    for (var tx = 0; tx < tw; tx++) {
      final n = rows * (x1s[tx] - x0s[tx]);
      out[di] = r[tx] ~/ n;
      out[di + 1] = g[tx] ~/ n;
      out[di + 2] = b[tx] ~/ n;
      out[di + 3] = 255;
      di += 4;
    }
  }
  return (rgba: out, width: tw, height: th);
}

/// Document-scoped cache of decoded /Indexed RGB palettes, keyed by the
/// color-space [CosArray] and indexed by [PdfRenderingIntent.index]. Avoids
/// re-running ICC/DeviceN/CMYK palette conversion on shared palettes or tiled
/// indexed images.
final Expando<Map<CosArray, List<(Uint8List, int)?>>> _indexedPaletteCache =
    Expando<Map<CosArray, List<(Uint8List, int)?>>>('pdfIndexedPalettes');

(Uint8List, int)? _indexedPalette(CosDocument cos, CosDictionary dict,
    {PdfRenderingIntent intent = PdfRenderingIntent.relativeColorimetric}) {
  final space = cos.resolve(dict['ColorSpace']);
  if (space is! CosArray || space.length < 4) return null;
  final docCache =
      _indexedPaletteCache[cos] ??= <CosArray, List<(Uint8List, int)?>>{};
  final byIntent = docCache[space];
  if (byIntent != null) {
    final hit = byIntent[intent.index];
    if (hit != null) return hit;
  }
  // A Lab base palette is decoded through the CIE machinery - without this it
  // falls through to DeviceGray and the L*/a*/b* triples read as three
  // separate gray samples, banding a smooth gradient into diagonal stripes.
  // (CalRGB/CalGray keep their existing device decode to avoid baseline churn.)
  final baseObj = cos.resolve(space[1]);
  final baseFamily = baseObj is CosArray && baseObj.length > 0
      ? cos.resolve(baseObj[0])
      : null;
  final labBase = baseFamily is CosName && baseFamily.value == 'Lab'
      ? PdfCalibratedColorSpace.parse(cos, baseObj)
      : null;
  // A Separation/DeviceN base reaches its alternate space through a tint
  // transform (§8.6.6.4): each palette entry runs through it exactly as
  // _alternateToRgba does for a non-indexed Separation/DeviceN image. Without
  // this the base fell to the device switch's `_ => 0` and the whole image was
  // dropped - both images on the Ghent DeviceN page are this shape (issue
  // #430). PdfColorSpace already covers the /Lab alternate these files use.
  final tintBase = labBase == null &&
          baseFamily is CosName &&
          (baseFamily.value == 'Separation' || baseFamily.value == 'DeviceN')
      ? PdfColorSpace.parse(cos, baseObj)
      : null;
  final iccBase = labBase == null &&
          tintBase == null &&
          baseFamily is CosName &&
          baseFamily.value == 'ICCBased'
      ? PdfColorSpace.parse(cos, baseObj)
      : null;
  final components = labBase?.components ??
      tintBase?.channels ??
      iccBase?.channels ??
      switch (_familyOf(cos, space[1])) {
        'DeviceRGB' => 3,
        'DeviceGray' => 1,
        'DeviceCMYK' => 4,
        _ => 0,
      };
  if (components == 0) return null;

  final lookupObj = cos.resolve(space[3]);
  final Uint8List lookup;
  if (lookupObj is CosString) {
    lookup = lookupObj.bytes;
  } else if (lookupObj is CosStream) {
    lookup = cos.decodeStreamData(lookupObj);
  } else {
    return null;
  }
  // convert the palette to RGB once, indices then just copy triplets.
  // Store int-typed values only: a `.clamp(0, 255)` result is typed `num`, and
  // dart2js carries that into this list and makes every per-pixel store from
  // it in [_indexedToRgba] a checked, out-of-line `$indexSet`.
  final paletteCount = lookup.length ~/ components;
  final palette = Uint8List(paletteCount * 3);
  final colorContext = PdfColorContext.forDocument(cos);
  final managedBase = tintBase ?? iccBase;
  for (var p = 0; p < paletteCount; p++) {
    final src = p * components;
    if (labBase != null) {
      final samples = [for (var c = 0; c < components; c++) lookup[src + c]];
      final fallback = labBase.toSrgbFromSamples(samples);
      final color = colorContext.pcsToSrgb(
          labBase.toPcsFromSamples(samples), fallback,
          intent: intent);
      palette[p * 3] = clampByte((color.red * 255).round());
      palette[p * 3 + 1] = clampByte((color.green * 255).round());
      palette[p * 3 + 2] = clampByte((color.blue * 255).round());
      continue;
    }
    if (managedBase != null) {
      final color = managedBase.toSrgbFromSamplesIntent(
          [for (var c = 0; c < components; c++) lookup[src + c]], intent);
      palette[p * 3] = clampByte((color.red * 255).round());
      palette[p * 3 + 1] = clampByte((color.green * 255).round());
      palette[p * 3 + 2] = clampByte((color.blue * 255).round());
      continue;
    }
    switch (components) {
      case 3:
        palette[p * 3] = lookup[src];
        palette[p * 3 + 1] = lookup[src + 1];
        palette[p * 3 + 2] = lookup[src + 2];
      case 1:
        palette[p * 3] = palette[p * 3 + 1] = palette[p * 3 + 2] = lookup[src];
      case 4:
        final color = colorContext.deviceCmyk(lookup[src] / 255,
            lookup[src + 1] / 255, lookup[src + 2] / 255, lookup[src + 3] / 255,
            intent: intent);
        palette[p * 3] = (color.red * 255).round();
        palette[p * 3 + 1] = (color.green * 255).round();
        palette[p * 3 + 2] = (color.blue * 255).round();
    }
  }
  final result = (palette, paletteCount);
  final slots = byIntent ??
      (docCache[space] = List<(Uint8List, int)?>.filled(
          PdfRenderingIntent.values.length, null));
  slots[intent.index] = result;
  return result;
}

/// Maps the image's /ColorSpace to the device family used for decoding.
String pdfImageColorFamily(CosDocument cos, CosDictionary dict) =>
    _familyOf(cos, dict['ColorSpace']);

/// Maps any color-space object to the device family used for decoding:
/// names (with their inline-image abbreviations), ICCBased by component
/// count, and the CIE spaces by their device-family shape.
String _familyOf(CosDocument cos, CosObject? raw) {
  final space = cos.resolve(raw);
  if (space is CosName) {
    return switch (space.value) {
      'G' => 'DeviceGray',
      'RGB' => 'DeviceRGB',
      'CMYK' => 'DeviceCMYK',
      'I' => 'Indexed',
      final name => name,
    };
  }
  if (space is CosArray && space.length > 0) {
    final family = cos.resolve(space[0]);
    if (family is CosName) {
      switch (family.value) {
        case 'Indexed' || 'I':
          return 'Indexed';
        case 'CalRGB':
          return 'DeviceRGB';
        case 'CalGray':
          return 'DeviceGray';
        case 'ICCBased':
          if (space.length > 1) {
            final profile = cos.resolve(space[1]);
            if (profile is CosStream) {
              return switch (_intOf(cos.resolve(profile.dictionary['N']))) {
                1 => 'DeviceGray',
                4 => 'DeviceCMYK',
                _ => 'DeviceRGB',
              };
            }
          }
          return 'DeviceRGB';
        case 'DeviceN':
          return 'DeviceN';
        case 'Separation':
          return 'Separation';
      }
    }
  }
  return 'DeviceGray';
}

/// The Separation/DeviceN space of an image whose samples reach an alternate
/// space through a tint transform (§8.6.6.4), or null when the /ColorSpace is
/// not one of those (device, Indexed, and CIE spaces decode directly). The
/// returned space's [PdfColorSpace.channels] is the colorant count of the
/// samples and [PdfColorSpace.toSrgb] runs the tint transform into the
/// alternate space.
PdfColorSpace? _alternateColorSpaceFor(CosDocument cos, CosDictionary dict) {
  // Gate on the family name before the full parse: only Separation/DeviceN
  // need the tint transform decoded here, so device/Indexed/ICCBased images
  // must not pay to parse (and re-parse) their colour space.
  final space = cos.resolve(dict['ColorSpace']);
  if (space is! CosArray || space.length < 1) return null;
  final family = cos.resolve(space[0]);
  if (family is! CosName ||
      (family.value != 'Separation' && family.value != 'DeviceN')) {
    return null;
  }
  return PdfColorSpace.parse(cos, space);
}

/// The image's /Filter names in order (resolving the dict and array forms).
List<String> pdfImageFilters(CosDocument cos, CosDictionary dict) {
  final filter = cos.resolve(dict['Filter']);
  if (filter is CosName) return [filter.value];
  if (filter is CosArray) {
    return [
      for (final f in filter.items)
        if (cos.resolve(f) case CosName(:final value)) value,
    ];
  }
  return const [];
}

/// Whether a platform JPX codec can preserve every PDF semantic required by
/// [dict] without exposing the codestream's raw component samples.
///
/// Platform codecs commonly return display RGB. Keep the gate narrow so PDF
/// colour transforms, non-identity `/Decode`, colour-key masks, image-mask
/// stencils, and `/SMask` processing stay on the portable decoder. A caller
/// must separately check that its platform actually supplies a JPX codec.
bool pdfCanUsePlatformJpxCodec(
  CosDocument cos,
  CosDictionary dict, {
  required bool luminosityMask,
}) {
  if (luminosityMask || !pdfImageFilters(cos, dict).contains('JPXDecode')) {
    return false;
  }
  if (cos.resolve(dict['ImageMask']) == const CosBoolean(true) ||
      dict.containsKey('SMask')) {
    return false;
  }
  final space = cos.resolve(dict['ColorSpace']);
  if (space is! CosName ||
      !const {'DeviceRGB', 'RGB', 'DeviceGray', 'G'}.contains(space.value)) {
    return false;
  }
  final components = space.value == 'DeviceGray' || space.value == 'G' ? 1 : 3;
  if (pdfImageDecodeRanges(cos, dict, components) != null ||
      pdfImageColorKeyRanges(cos, dict, components) != null) {
    return false;
  }
  final mask = cos.resolve(dict['Mask']);
  return !dict.containsKey('Mask') || mask is CosStream;
}

double _numOf(CosObject? value) {
  if (value is CosInteger) return value.value.toDouble();
  if (value is CosReal) return value.value;
  return 0;
}

int _intOf(CosObject? value, {int fallback = 0}) =>
    value is CosInteger ? value.value : fallback;
