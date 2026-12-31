import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdf_cos/pdf_cos.dart';
import 'package:pdf_cos/perf.dart';
import 'package:pdf_document/pdf_document.dart';

import 'color.dart';
import 'device.dart';
import 'image_decode_cache.dart';
import 'image_pixels.dart';
import 'mesh.dart';
import 'path.dart';
import 'cell_image_requests.dart';
import 'recording_device.dart' show RecordingPdfDevice;
import 'render_command.dart';
import 'shading.dart';
import 'text_extraction.dart';

/// Binary (de)serialization for a recorded [PdfRenderCommand] buffer.
///
/// The record/replay split produces a flat, `dart:ui`-free command list. To
/// move the recording onto another thread (a native isolate, or a Web Worker
/// reached over `postMessage`) the list has to cross a boundary that copies
/// only plain data - not live Dart objects. This codec flattens the buffer to
/// a [Uint8List] and back: re-serializing a decoded buffer yields the same
/// bytes. Path coordinates are carried at float32 precision (see [_writePath]),
/// which the render engine's own float32 truncation makes pixel-lossless;
/// everything else round-trips exactly.
///
/// Every command and value type the interpreter emits is a pure value
/// ([PdfPath], [PdfColor], [PdfMatrix], [PdfTextRun] with glyph outlines, …)
/// EXCEPT [PdfImageRequest], whose `stream` is a live [CosStream] (a COS
/// dictionary plus encoded bytes, often with nested references - colour
/// spaces, soft masks). Serializing that faithfully means serializing a slice
/// of the COS object graph: [serializeCommands] (given the source [CosDocument]
/// via `cos`) does exactly that for image XObjects - it inline-resolves the
/// image's stream subgraph (every [CosReference] replaced by a detached copy
/// of its resolved target, and every nested stream's bytes decrypted-but-still-
/// filtered so the consumer re-runs the filters), then writes that self-
/// contained tree. The consumer reconstructs the stream and decodes it with the
/// unchanged image decoder. This matters on CAD documents, whose drawing sheets
/// carry embedded raster underlays - without it the heaviest pages decline and
/// interpret synchronously on the UI thread.
///
/// Two cases still decline (the buffer serializes to `null`, and the caller
/// renders the page on the owning isolate): a COLOUR inline image
/// (`BI .. ID .. EI`), whose `/CS` may name a page-resource colour space that
/// isn't reachable from the stream alone; and any image when no `cos` is
/// supplied. An ImageMask (stencil) inline image has no colour space and
/// serializes fine (#554), so Type3 bitmap-glyph pages reach the worker.
/// Image-free pages - the dense vector/text pages that also dominate the
/// interpret cost - serialize regardless.
///
/// Format: little notion of versioning beyond a leading byte; the producer and
/// consumer are the same build, shipped together, and nothing persists a
/// buffer. A mismatch still happens in the field - a stale cached or
/// self-hosted web worker script, or mismatched editor/assets packages - so it
/// is checked on read and throws a [FormatException], which every caller
/// already turns into a local render instead of misparsing the buffer.
///
/// Version 10: fills and strokes carry their paint as changes against the
/// previous fill/stroke ([_writeFillPaint]), and paths are verb and
/// coordinate blocks rather than interleaved scalars ([_writePath]).
///
/// Version 11: a tiled cell's command list is written once per record and
/// referenced by id after that ([_writeTiledCellReference]), so the cell a
/// repeated Type3 glyph shares stays one list across the seam.
///
/// Version 12: a text run carries its font descriptor's Serif flag
/// ([PdfTextRun.serif]) after its font name, for the face a substituting
/// device picks.
///
/// Version 13: a text run carries [PdfTextRun.overlaysDrawnText] after its
/// invisible flag, so search over a worker recording bands CAD text layers
/// the way a fresh extraction does.
///
/// Version 14: float64 values are little-endian. `ByteData` byte-swaps every
/// big-endian value on the (little-endian) hosts this runs on, and a text
/// run's per-character offsets made that swap a third of a text page's
/// encode and half of its decode. The integer fields stay big-endian.
const int _formatVersion = 14;

/// Microseconds spent reconstructing worker command buffers on the consuming
/// isolate. Accumulated for performance probes; this is the UI-thread half of
/// the record path and intentionally mirrors `decodeStripPlanMicros`.
int deserializeCommandsMicros = 0;

/// Selects which otherwise-decodable images [serializeCommands] should turn
/// into embedded RGBA when `decodeImages` is enabled.
///
/// Returning false keeps that image's self-contained source stream in the
/// command buffer for the consumer's platform codec. Pixels already attached
/// to [PdfImageRequest.decoded] are always retained regardless of the filter.
typedef PdfCommandImageDecodeFilter = bool Function(
  CosDocument document,
  PdfImageRequest request,
);

// Command tags. Stable within a build; order mirrors the sealed hierarchy.
const int _tSave = 0;
const int _tRestore = 1;
const int _tFillPath = 2;
const int _tFillPathGradient = 3;
const int _tFillMesh = 4;
const int _tStrokePath = 5;
const int _tClipPath = 6;
const int _tDrawText = 7;
const int _tDrawImage = 8;
const int _tSetBlendMode = 9;
const int _tBeginGroup = 10;
const int _tEndGroup = 11;
const int _tBeginSoftMasked = 12;
const int _tEndSoftMasked = 13;
const int _tSetOverprint = 14;
const int _tDrawTiledCell = 15;

/// Thrown internally when an image cannot be serialized (an inline image, or
/// no [CosDocument] to resolve against); [serializeCommands] catches it and
/// returns `null` so the caller falls back to a local render.
class _UnserializableImage implements Exception {
  const _UnserializableImage();
}

/// Serializes [commands] to bytes, or returns `null` if the buffer draws an
/// image that cannot be serialized (see the class doc). Image XObjects are
/// serialized by inline-resolving their stream subgraph against [cos]; pass it
/// whenever the buffer may contain images.
/// When [decodeImages] is true, the serializer ALSO decodes each image's
/// pixels off-thread (via the pure-Dart [decodePdfImagePixels]) and embeds the
/// premultiplied RGBA beside the command, so the consumer skips the decode and
/// only runs the engine codec - issue #73's image-decode offload. Images that
/// need the platform JPEG codec carry no pixels and decode locally as before.
/// When [imagePlaceholders] is true and [decodeImages] is false, images that
/// cannot be serialized as self-contained streams are kept as draw-image
/// placeholders. Replaying the buffer with images disabled then preserves the
/// page's vector/text command stream without forcing the caller to render the
/// whole page locally.
///
/// [decodedImages] holds images already decoded for this record by
/// [decodeCommandImage], keyed by request identity.
///
/// [imageDecodeFilter] can defer selected images to the consumer's platform
/// codec while retaining worker decoding for the rest. Deferred images are
/// excluded from the aggregate embedded-pixel budget. Null preserves the
/// default of decoding every image supported by the pure-Dart decoder.
///
/// [maxImagePixelRatio] (screen pixels per page point, including the device
/// pixel ratio) caps the resolution of each decoded image to the pixels it
/// covers on screen - a giant raster underlay on a CAD sheet is shipped (and
/// later rasterized, and cached) at display resolution instead of its native
/// 100+ megapixels, which is what otherwise blocks the (single-threaded, on
/// web) raster thread for hundreds of milliseconds every time a settled scroll
/// re-rasters the page. Null leaves images at native resolution (the historic
/// behavior). Only consulted when [decodeImages] is true.
///
/// [pageRasterPixels] is how many pixels the raster this buffer will be drawn
/// into actually has (page area x [maxImagePixelRatio]^2, or the tile's own
/// width x height). It bounds the *total* decoded image pixels the buffer may
/// carry to a small multiple of what the raster can ever show. Null falls back
/// to the full-page raster cap, which is 17 MP - right for a page render,
/// wildly generous for a 256px thumbnail tile (#603). Only consulted when
/// [decodeImages] is true.
///
/// [imageDecodeRegion], when supplied, is a PDF page-space rectangle for the
/// visible detail patch. Image draws (axis-aligned, rotated, or skewed) are
/// decoded only for the intersecting source pixels and their image transform
/// is retargeted to the cropped page area; a degenerate transform falls back
/// to the full scaled decode. The total decoded-image budget is also reduced to the region's own
/// raster footprint, rather than the full-page raster budget.
///
/// [compactStateScopes] removes `save`/`restore` pairs whose scope never
/// changes the device clip or opens a layer inside it ([_ScopeCompactor]).
/// Recorded geometry, image transforms, paint, and blend state are already
/// explicit in the commands (the interpreter also emits blend restoration
/// explicitly), so those pairs are redundant for replay. Render workers enable
/// this to shrink dense command buffers before they cross to the UI isolate;
/// the default stays false so the public codec remains a lossless
/// command-transcript round trip. [PdfStreamingCommandWriter] writes the
/// same compacted bytes while the page is still being interpreted.
/// The page raster never exceeds this many pixels (the viewer's full-page
/// raster cap), so it is the ceiling on the page image budget - the fallback
/// unit when the caller does not say what raster the buffer is drawn into.
const int _maxImagePixels = 1 << 24;

/// Total decoded image pixels per page are bounded to this multiple of the
/// raster the buffer is drawn into. The per-image cap keeps each image near
/// its own on-screen footprint, but a sheet layered from dozens of overlapping
/// raster tiles can still sum to many times the page raster - only the topmost
/// layer per pixel is ever shown, so the rest is decoded, shipped, and cached
/// for nothing. This ceiling scales every image down to fit, bounding the
/// command buffer and the decoded-image cache no matter how the sheet is
/// layered. Larger keeps more sharpness on heavy overlap at the cost of a
/// bigger payload.
const double _imageBudgetFactor = 1.0;

/// The per-image cap ([cappedImagePixelSize]) keeps this much linear headroom
/// over an image's on-screen footprint, so ONE full-bleed image legitimately
/// carries this squared times the raster's pixels. The page budget starts
/// there, otherwise a single underlay would trip it on its own.
const double _imageBudgetHeadroom = 1.0;

int _imageBudgetPixels(double ratio, double factor,
    {PdfRect? imageDecodeRegion, int? pageRasterPixels}) {
  var budget = (factor * _maxImagePixels).round();
  // What the buffer is actually drawn into. `_maxImagePixels` is only the
  // *cap* on a full-page raster; a 256px thumbnail tile rasterizes ~85k
  // pixels, and budgeting it 17 MP of decoded images (200x what it can ever
  // show) is what let warm thumbnails ship ~10 MB records - and pay for every
  // one of those pixels again as main-thread `ui.Image` work at replay (#603).
  if (pageRasterPixels != null && pageRasterPixels > 0) {
    final scaled = (factor *
            _imageBudgetHeadroom *
            _imageBudgetHeadroom *
            pageRasterPixels)
        .round();
    if (scaled > 0 && scaled < budget) budget = scaled;
  }
  if (imageDecodeRegion != null &&
      imageDecodeRegion.width > 0 &&
      imageDecodeRegion.height > 0 &&
      ratio > 0) {
    final regionPixels =
        (imageDecodeRegion.width * imageDecodeRegion.height * ratio * ratio)
            .round();
    if (regionPixels > 0 && regionPixels < budget) {
      budget = (factor * regionPixels).round().clamp(1, budget);
    }
  }
  return budget;
}

/// How many pixels a page whose media/crop box is [box] rasterizes into at
/// [ratio] screen pixels per page point - `serializeCommands`'s
/// `pageRasterPixels`.
///
/// The render worker calls this for every record it serializes: it knows both
/// the page box and the ratio the caller asked for, so the buffer's image
/// budget can follow the raster the caller will actually draw (a 256px
/// thumbnail tile, a full-resolution page) instead of the worst-case full-page
/// raster cap. Null when [ratio] or the box is degenerate - the codec then
/// falls back to that cap, the historic behaviour.
int? pdfPageRasterPixels(PdfRect box, double? ratio) {
  if (ratio == null || !(ratio > 0)) return null;
  final width = box.width * ratio;
  final height = box.height * ratio;
  if (!(width > 0) || !(height > 0)) return null;
  final pixels = width * height;
  if (!pixels.isFinite) return null;
  return pixels.ceil();
}

/// The shared page-wide decoded-image scale used by [serializeCommands].
///
/// Browser render workers use this before serialization when they predecode a
/// Flate stream asynchronously. Exposing the exact calculation keeps that
/// predecode at the same dimensions as the subsequent command serializer;
/// otherwise layered pages can be decoded at native size only to be capped a
/// second time by the page raster budget.
double pdfCommandImageBudgetScale(
  List<PdfRenderCommand> commands,
  CosDocument cos,
  double ratio, {
  PdfRect? imageDecodeRegion,
  double imageBudgetFactor = _imageBudgetFactor,
  int? pageRasterPixels,
}) {
  if (!(ratio > 0)) return 1;
  return _imageBudgetScale(
    commands,
    cos,
    ratio,
    _imageBudgetPixels(
      ratio,
      imageBudgetFactor,
      imageDecodeRegion: imageDecodeRegion,
      pageRasterPixels: pageRasterPixels,
    ),
    imageDecodeRegion: imageDecodeRegion,
  );
}

Uint8List? serializeCommands(List<PdfRenderCommand> commands,
    {CosDocument? cos,
    bool decodeImages = false,
    double? maxImagePixelRatio,
    PdfRect? imageDecodeRegion,
    double imageBudgetFactor = _imageBudgetFactor,
    int? pageRasterPixels,
    bool imagePlaceholders = false,
    int? commandLimit,
    PdfImageDecodeCache? imageCache,
    PdfCommandImageDecodeFilter? imageDecodeFilter,
    Map<PdfImageRequest, PdfCommandImage>? decodedImages,
    bool compactStateScopes = false}) {
  final w = _Writer();
  w.u8(_formatVersion);
  // Page-pixel budget: a global downscale applied on top of the per-image
  // cap so the sum of all decoded images fits within a few page rasters. 1.0
  // (no-op) unless decoding with a per-image cap active and the page's images
  // overflow the budget. A compacted record counts the images of the
  // command-limited prefix it writes (compaction never drops an image); an
  // uncompacted one has always counted the whole list.
  var budgetScale = 1.0;
  if (decodeImages && maxImagePixelRatio != null && cos != null) {
    final limited = compactStateScopes &&
        commandLimit != null &&
        commandLimit < commands.length;
    budgetScale = pdfCommandImageBudgetScale(
      limited ? commands.sublist(0, math.max(0, commandLimit)) : commands,
      cos,
      maxImagePixelRatio,
      imageDecodeRegion: imageDecodeRegion,
      imageBudgetFactor: imageBudgetFactor,
      pageRasterPixels: pageRasterPixels,
    );
  }
  try {
    _writeCommands(w, commands, cos,
        decode: decodeImages,
        maxImageRatio: maxImagePixelRatio,
        imageDecodeRegion: imageDecodeRegion,
        budgetScale: budgetScale,
        imagePlaceholders: imagePlaceholders && !decodeImages,
        imageCache: imageCache,
        imageDecodeFilter: imageDecodeFilter,
        decodedImages: decodedImages,
        commandLimit: commandLimit,
        compact: compactStateScopes);
  } on _UnserializableImage {
    return null;
  }
  return w.takeBytes();
}

/// Online replay-state scope compaction, shared by [serializeCommands]
/// (`compactStateScopes`) and [PdfStreamingCommandWriter] so the two write the
/// same bytes by construction.
///
/// A recorded `q`/`Q` pair only has an observable device effect when a clip
/// is installed inside it, or a layer (group, soft mask, tiled cell) opens
/// inside it - a layer brackets its own device save, and a scope that is
/// written only once a later clip arrives would otherwise land inside that
/// layer while its restore lands outside. Paths are already transformed to
/// page space, every paint command owns its complete style, images own their
/// transform, and the interpreter emits an explicit blend-mode command when
/// `Q` restores a different blend.
///
/// The decision is made as commands arrive, so a streamed record can be
/// written without looking ahead:
/// - `save` opens a *pending* scope and writes nothing;
/// - before a clip, a group, a soft mask or a tiled cell, every pending scope
///   is written ([flush]), outermost first. So the written scopes are always
///   a bottom prefix of the open ones, and the device's save stack can never
///   be inverted;
/// - `restore` is written only when its scope was; a restore with no open
///   scope is written as is;
/// - scopes still pending when the list (or a partial) ends are not written.
///
/// Each soft-mask command list gets its own compactor; tiled-cell bodies are
/// written uncompacted.
final class _ScopeCompactor {
  /// Per open scope: 1 once its `save` was written.
  Uint8List _written = Uint8List(16);
  int _depth = 0;

  void save() {
    if (_depth == _written.length) {
      _written = Uint8List(_depth * 2)..setRange(0, _depth, _written);
    }
    _written[_depth++] = 0;
  }

  /// Whether this `restore` is written.
  bool restore() => _depth == 0 || _written[--_depth] == 1;

  /// Marks every pending scope written and returns how many `save`s to write
  /// (all the same byte, so their order needs no bookkeeping).
  int flush() {
    var n = 0;
    for (var d = _depth - 1; d >= 0 && _written[d] == 0; d--) {
      _written[d] = 1;
      n++;
    }
    return n;
  }
}

/// Linear downscale to apply to every image so the sum of the per-image-capped
/// target areas fits within [budgetPixels]. 1.0 when the page already fits.
/// Walks declared image dimensions only (no decode), descending soft-mask
/// groups, so it is a cheap pre-pass before the decoding write pass. Images
/// that ship un-decoded are counted too: they still consume decoded pixels in
/// the consumer, and excluding them would let the remaining worker images
/// monopolize the page budget before those local decodes even begin.
double _imageBudgetScale(List<PdfRenderCommand> commands, CosDocument cos,
    double ratio, int budgetPixels,
    {PdfRect? imageDecodeRegion}) {
  var total = 0;
  void walk(List<PdfRenderCommand> cmds) {
    for (final c in cmds) {
      if (c is PdfDrawImageCommand) {
        final regionPlan = imageDecodeRegion == null
            ? null
            : _imageRegionPlan(cos, c.request, imageDecodeRegion, ratio, 1);
        if (regionPlan != null) {
          total += regionPlan.targetWidth * regionPlan.targetHeight;
        } else {
          final size = _declaredCompositeImageSize(cos, c.request.stream);
          if (size == null) continue;
          final t = c.request.transform;
          final wPts = math.sqrt(t.a * t.a + t.b * t.b);
          final hPts = math.sqrt(t.c * t.c + t.d * t.d);
          final (tw, th) = cappedImagePixelSize(
            size.$1,
            size.$2,
            wPts,
            hPts,
            ratio,
            headroom: _imageBudgetHeadroom,
          );
          total += tw * th;
        }
      } else if (c is PdfEndSoftMaskedCommand) {
        walk(c.maskCommands);
      } else if (c is PdfDrawTiledCellCommand) {
        // A cell's images decode once and stamp per tile - count them once.
        walk(c.cellCommands);
      }
    }
  }

  walk(commands);
  if (total == 0 || total <= budgetPixels) return 1.0;
  return math.sqrt(budgetPixels / total);
}

/// The native pixel dimensions an image stream declares (`/Width`, `/Height`),
/// or null when absent/degenerate. Cheap - no pixels are decoded.
(int, int)? _declaredImageSize(CosDocument cos, CosStream stream) {
  final w = _cosInt(cos.resolve(stream.dictionary['Width']));
  final h = _cosInt(cos.resolve(stream.dictionary['Height']));
  if (w == null || h == null || w < 1 || h < 1) return null;
  return (w, h);
}

/// The resolution carried by an image after a separate `/SMask` or stencil
/// `/Mask` is applied. A scanner's MRC colour plane is commonly 75 DPI while
/// its 1-bit text mask is 300 DPI; the composited image can resolve the mask's
/// pixels, so treating only the colour plane as native crushes text detail and
/// also prevents the display-resolution cap from engaging.
(int, int)? _declaredCompositeImageSize(CosDocument cos, CosStream stream) {
  final base = _declaredImageSize(cos, stream);
  if (base == null) return null;
  final dict = stream.dictionary;
  final softMask = cos.resolve(dict['SMask']);
  final mask = softMask is CosStream ? softMask : cos.resolve(dict['Mask']);
  if (mask is! CosStream) return base;
  final maskSize = _declaredImageSize(cos, mask);
  if (maskSize == null || maskSize.$1 * maskSize.$2 <= base.$1 * base.$2) {
    return base;
  }
  return maskSize;
}

int? _cosInt(CosObject? o) {
  if (o is CosInteger) return o.value;
  if (o is CosReal) return o.value.round();
  return null;
}

/// Returns [decoded] resampled down to the pixels it occupies on screen
/// (see [cappedImagePixelSize], whose ceilings match the viewer's full-page
/// raster caps so a sheet-sized underlay stays within a GPU texture limit and
/// the decoded-image cache), or unchanged when it already fits. [transform]
/// maps the unit image square to page points, so its column lengths are the
/// image's drawn width/height in points; [ratio] is screen px per point.
/// [budgetScale] (≤1) is the page-budget downscale applied on top of the
/// per-image cap (see [_imageBudgetScale]); 1.0 leaves the per-image result.
PdfDecodedPixels _capImageResolution(
    PdfDecodedPixels decoded, PdfMatrix transform, double ratio,
    [double budgetScale = 1.0]) {
  final widthPts =
      math.sqrt(transform.a * transform.a + transform.b * transform.b);
  final heightPts =
      math.sqrt(transform.c * transform.c + transform.d * transform.d);
  final capped = cappedImagePixelSize(
    decoded.width,
    decoded.height,
    widthPts,
    heightPts,
    ratio,
    headroom: _imageBudgetHeadroom,
  );
  var tw = capped.$1;
  var th = capped.$2;
  if (budgetScale < 1.0) {
    tw = (tw * budgetScale).ceil().clamp(1, decoded.width);
    th = (th * budgetScale).ceil().clamp(1, decoded.height);
  }
  if (tw == decoded.width && th == decoded.height) return decoded;
  return downsamplePdfDecodedPixels(decoded, tw, th);
}

/// Reconstructs the command buffer written by [serializeCommands].
List<PdfRenderCommand> deserializeCommands(Uint8List bytes) {
  final sw = Stopwatch()..start();
  final r = _Reader(bytes);
  _checkFormatVersion(r.u8(), 'render command');
  final commands = _readCommands(r);
  deserializeCommandsMicros += sw.elapsedMicroseconds;
  return commands;
}

/// The number of top-level commands in a buffer written by
/// [serializeCommands] - the length [deserializeCommands] would return - read
/// from the header without decoding anything, or null when [bytes] is not a
/// buffer this build can read.
///
/// A worker reply's size is what decides whether its UI-isolate decode and
/// replay may run during a scroll; this lets a host make that call before
/// paying for the decode (#998).
int? serializedCommandCount(Uint8List bytes) {
  if (bytes.length < 5 || bytes[0] != _formatVersion) return null;
  return ByteData.sublistView(bytes).getUint32(1);
}

/// A buffer from another format version cannot be read - the layout changes
/// between versions - so it fails here, before anything is parsed, rather than
/// half-way through as a misread count or a plausible-looking wrong page.
void _checkFormatVersion(int version, String codec) {
  if (version != _formatVersion) {
    throw FormatException(
        '$codec buffer is format version $version, this build reads '
        '$_formatVersion');
  }
}

/// Serializes an extracted [PdfPageText] for the render worker → UI-isolate hop
/// (#396: off-thread text extraction). It is plain data - the page index, the
/// page text, and each run's geometry - so it crosses the boundary as a compact
/// byte buffer instead of a graph copy. The search quads/rects a match needs are
/// recomputed from the runs on the UI isolate, so they are not serialized.
Uint8List serializePageText(PdfPageText page) {
  final w = _Writer();
  w.u8(_formatVersion);
  w.u32(page.pageIndex);
  w.str(page.text);
  w.u32(page.runs.length);
  for (final run in page.runs) {
    w.str(run.text);
    w.u32(run.startIndex);
    w.boolean(run.mcid != null);
    w.u32(run.mcid ?? 0);
    _writeMatrix(w, run.transform);
    w.f64(run.width);
    w.f64(run.descent);
    w.f64(run.ascent);
    _writeRect(w, run.bounds);
    w.boolean(run.isRightToLeft);
    // Per-character advances (issue #647) - without them the UI isolate falls
    // back to interpolating a highlight across the run and misses the glyphs.
    final offsets = run.charOffsets;
    if (offsets == null) {
      w.u32(0);
    } else {
      w.f64List(offsets);
    }
  }
  return w.takeBytes();
}

/// Reconstructs the [PdfPageText] written by [serializePageText].
PdfPageText deserializePageText(Uint8List bytes) {
  final r = _Reader(bytes);
  _checkFormatVersion(r.u8(), 'page-text');
  final pageIndex = r.u32();
  final text = r.str();
  final count = r.u32();
  final runs = <PdfExtractedRun>[];
  for (var i = 0; i < count; i++) {
    final runText = r.str();
    final startIndex = r.u32();
    final hasMcid = r.boolean();
    final mcid = r.u32();
    final transform = _readMatrix(r);
    final width = r.f64();
    final descent = r.f64();
    final ascent = r.f64();
    final bounds = _readRect(r);
    final isRightToLeft = r.boolean();
    final offsetCount = r.u32();
    final offsets = offsetCount == 0 ? null : r.f64s(offsetCount);
    runs.add(PdfExtractedRun(
      text: runText,
      startIndex: startIndex,
      mcid: hasMcid ? mcid : null,
      transform: transform,
      width: width,
      descent: descent,
      ascent: ascent,
      bounds: bounds,
      // A table of the wrong length would throw out of quadsFor; drop it and
      // interpolate instead, like a run that never carried one.
      charOffsets: offsets != null && offsets.length == runText.length + 1
          ? offsets
          : null,
      isRightToLeft: isRightToLeft,
    ));
  }
  return PdfPageText(pageIndex: pageIndex, text: text, runs: runs);
}

void _writeCommands(
    _Writer w, List<PdfRenderCommand> commands, CosDocument? cos,
    {bool decode = false,
    double? maxImageRatio,
    PdfRect? imageDecodeRegion,
    double budgetScale = 1.0,
    bool imagePlaceholders = false,
    PdfImageDecodeCache? imageCache,
    PdfCommandImageDecodeFilter? imageDecodeFilter,
    Map<PdfImageRequest, PdfCommandImage>? decodedImages,
    int? commandLimit,
    bool compact = false}) {
  final length = commandLimit == null
      ? commands.length
      : math.min(commands.length, math.max(0, commandLimit));
  if (!compact) {
    w.u32(length);
    for (var i = 0; i < length; i++) {
      _writeCommand(w, commands[i], cos,
          decode: decode,
          maxImageRatio: maxImageRatio,
          imageDecodeRegion: imageDecodeRegion,
          budgetScale: budgetScale,
          imagePlaceholders: imagePlaceholders,
          imageCache: imageCache,
          imageDecodeFilter: imageDecodeFilter,
          decodedImages: decodedImages);
    }
    return;
  }
  // The count is only known once the scopes are decided: reserve, then patch.
  final countAt = w._len;
  w.u32(0);
  final scopes = _ScopeCompactor();
  var written = 0;
  for (var i = 0; i < length; i++) {
    final command = commands[i];
    switch (command) {
      case PdfSaveCommand():
        scopes.save();
        continue;
      case PdfRestoreCommand():
        if (!scopes.restore()) continue;
      case PdfClipPathCommand() ||
            PdfBeginGroupCommand() ||
            PdfBeginSoftMaskedCommand() ||
            PdfDrawTiledCellCommand():
        for (var n = scopes.flush(); n > 0; n--) {
          w.u8(_tSave);
          written++;
        }
      default:
        break;
    }
    _writeCommand(w, command, cos,
        decode: decode,
        maxImageRatio: maxImageRatio,
        imageDecodeRegion: imageDecodeRegion,
        budgetScale: budgetScale,
        imagePlaceholders: imagePlaceholders,
        imageCache: imageCache,
        imageDecodeFilter: imageDecodeFilter,
        decodedImages: decodedImages,
        compact: true);
    written++;
  }
  w._view.setUint32(countAt, written);
}

List<PdfRenderCommand> _readCommands(_Reader r) {
  final n = r.u32();
  // The wire format gives us the exact count. Pre-size instead of growing a
  // 100k-command CAD page through repeated capacity reallocations on the UI
  // isolate. Keep the list growable to preserve deserializeCommands' public
  // behavior for callers that append diagnostic commands.
  final out = List<PdfRenderCommand>.filled(
    n,
    const PdfSaveCommand(),
    growable: true,
  );
  for (var i = 0; i < n; i++) {
    out[i] = _readCommand(r);
  }
  return out;
}

/// Writes one command. [compact] compacts the state scopes of a soft mask's
/// nested list ([_ScopeCompactor]); a tiled cell's body is never compacted.
void _writeCommand(_Writer w, PdfRenderCommand command, CosDocument? cos,
    {bool decode = false,
    double? maxImageRatio,
    PdfRect? imageDecodeRegion,
    double budgetScale = 1.0,
    bool imagePlaceholders = false,
    PdfImageDecodeCache? imageCache,
    PdfCommandImageDecodeFilter? imageDecodeFilter,
    Map<PdfImageRequest, PdfCommandImage>? decodedImages,
    bool compact = false}) {
  switch (command) {
    case PdfSaveCommand():
      w.u8(_tSave);
    case PdfRestoreCommand():
      w.u8(_tRestore);
    case PdfFillPathCommand(
        :final path,
        :final color,
        :final rule,
        :final alpha
      ):
      w.u8(_tFillPath);
      _writePath(w, path);
      _writeFillPaint(w, color, rule, alpha);
    case PdfFillPathGradientCommand(
        :final path,
        :final rule,
        :final gradient,
        :final alpha
      ):
      w.u8(_tFillPathGradient);
      _writePath(w, path);
      w.u8(rule.index);
      _writeGradient(w, gradient);
      w.f64(alpha);
    case PdfFillMeshCommand(:final mesh, :final alpha):
      w.u8(_tFillMesh);
      _writeMesh(w, mesh);
      w.f64(alpha);
    case PdfStrokePathCommand(
        :final path,
        :final color,
        :final stroke,
        :final alpha
      ):
      w.u8(_tStrokePath);
      _writePath(w, path);
      _writeStrokePaint(w, color, stroke, alpha);
    case PdfClipPathCommand(:final path, :final rule):
      w.u8(_tClipPath);
      _writePath(w, path);
      w.u8(rule.index);
    case PdfDrawTextCommand(:final run):
      w.u8(_tDrawText);
      _writeTextRun(w, run);
    case PdfDrawImageCommand(:final request):
      // A COLOUR inline image can name a page-resource colour space unreachable
      // from the stream alone; decline it. An ImageMask (stencil) inline image
      // has no colour space - its paint is the stencil colour on the request -
      // so its stream is fully self-contained and serializes like any other
      // stencil (XObject ImageMasks already take the else branch). This is what
      // lets Type3 bitmap-glyph pages reach the worker (#554). XObjects serialize
      // as a self-contained (inline-resolved, decrypted) stream subgraph - any
      // failure inlining or decrypting it declines too, so the page falls back
      // to a local render rather than shipping a broken image.
      final declineInline = request.isInline && !request.isStencil;
      if (declineInline || cos == null) {
        if (!imagePlaceholders) throw const _UnserializableImage();
        _writeImageCommand(w, request, _imagePlaceholderStream, null, null);
      } else {
        final document = cos;
        PdfCommandImage? decodedImage;
        if (decode &&
            (request.decoded != null ||
                imageDecodeFilter == null ||
                imageDecodeFilter(document, request))) {
          final imageT0 = PdfPerf.begin();
          try {
            decodedImage = decodedImages?[request] ??
                _decodeImageForCommand(document, request, maxImageRatio,
                    budgetScale, imageDecodeRegion, imageCache);
          } finally {
            PdfPerf.end(PdfPerfPhase.imageDecode, imageT0);
          }
        }
        CosReference? sourceReference;
        CosObject? inlined = decodedImage?.streamForKey;
        if (inlined == null) {
          sourceReference =
              request.sourceReference ?? document.referenceTo(request.stream);
          if (sourceReference == null) {
            try {
              inlined = _inlineCos(document, request.stream, 0);
            } catch (_) {
              if (!imagePlaceholders) throw const _UnserializableImage();
              inlined = _imagePlaceholderStream;
            }
          }
        }
        _writeImageCommand(
          w,
          decodedImage?.request ?? request,
          inlined,
          sourceReference,
          decodedImage?.decoded,
        );
      }
    case PdfSetBlendModeCommand(:final mode):
      w.u8(_tSetBlendMode);
      w.u8(mode.index);
    case PdfSetOverprintCommand(:final fill, :final stroke, :final mode):
      w.u8(_tSetOverprint);
      w.boolean(fill);
      w.boolean(stroke);
      w.u8(mode);
    case PdfBeginGroupCommand(
        :final alpha,
        :final knockout,
        :final isolated,
        :final bounds,
        :final backdropColor
      ):
      w.u8(_tBeginGroup);
      w.f64(alpha);
      w.boolean(knockout);
      w.boolean(isolated);
      w.boolean(bounds != null);
      if (bounds != null) _writeRect(w, bounds);
      w.boolean(backdropColor != null);
      if (backdropColor != null) _writeColor(w, backdropColor);
    case PdfEndGroupCommand():
      w.u8(_tEndGroup);
    case PdfBeginSoftMaskedCommand():
      w.u8(_tBeginSoftMasked);
    case PdfEndSoftMaskedCommand(
        :final luminosity,
        :final backdrop,
        :final maskCommands,
        :final backdropLuminance,
        :final transferScale,
        :final transferOffset
      ):
      _writeEndSoftMaskedHeader(w, luminosity, backdrop, backdropLuminance,
          transferScale, transferOffset);
      _writeCommands(w, maskCommands, cos,
          decode: decode,
          maxImageRatio: maxImageRatio,
          imageDecodeRegion: imageDecodeRegion,
          budgetScale: budgetScale,
          imagePlaceholders: imagePlaceholders,
          imageCache: imageCache,
          imageDecodeFilter: imageDecodeFilter,
          decodedImages: decodedImages,
          compact: compact); // nested
    case PdfDrawTiledCellCommand(
        :final cellCommands,
        :final originsX,
        :final originsY
      ):
      w.u8(_tDrawTiledCell);
      w.f64List(originsX);
      w.f64List(originsY);
      if (_writeTiledCellReference(w, cellCommands)) return;
      _writeCommands(w, cellCommands, cos,
          decode: decode,
          maxImageRatio: maxImageRatio,
          imageDecodeRegion: imageDecodeRegion,
          budgetScale: budgetScale,
          imagePlaceholders: imagePlaceholders,
          imageCache: imageCache,
          imageDecodeFilter: imageDecodeFilter,
          decodedImages: decodedImages); // nested
  }
}

/// Everything an end-soft-masked record writes before its nested command
/// list (shared with [PdfStreamingCommandWriter.endSoftMasked]).
void _writeEndSoftMaskedHeader(_Writer w, bool luminosity, PdfRect backdrop,
    double backdropLuminance, double transferScale, double transferOffset) {
  w.u8(_tEndSoftMasked);
  w.boolean(luminosity);
  _writeRect(w, backdrop);
  w.f64(backdropLuminance);
  w.f64(transferScale);
  w.f64(transferOffset);
}

/// Writes a tiled cell's identity tag, and returns true when that is all the
/// cell needs: its command list was already written earlier in this record.
///
/// The interpreter records a Type3 glyph once and stamps it per occurrence as
/// a single-origin [PdfDrawTiledCellCommand] that shares the one recorded
/// list (#535). Written in full per occurrence, a page of bitmap-font text
/// carried every glyph's commands - and its image pixels - once per letter
/// (35,128 stamps of 156 cells over six pages of a TeX PK font document), and
/// the reader then built a fresh list per stamp, so the canvas's picture cache
/// keyed on that list missed on every one.
///
/// Tag byte: 1 = the cell's commands follow (and take the next id), 2 = a u32
/// id of a cell already written in this record. Keyed by list identity, as
/// the recorder shares it. A back-reference writes nothing else - the paint
/// state ([_writeFillPaint]) does not advance through it on either side, so
/// what follows is still a change against the last paint actually written.
///
/// Every occurrence of a shared cell used to serialize to the same bytes:
/// its images carry the cell's own transform and the page-wide budget scale,
/// and their decode is deterministic. So the back-reference is the same
/// record, minus the repetition.
bool _writeTiledCellReference(_Writer w, List<PdfRenderCommand> cellCommands) {
  final existing = w._cellIds[cellCommands];
  if (existing != null) {
    w.u8(2);
    w.u32(existing);
    return true;
  }
  w._cellIds[cellCommands] = w._cellIds.length;
  w.u8(1);
  return false;
}

/// Reads the cell list a tiled-cell command draws ([_writeTiledCellReference]).
/// A cell body's slot is reserved before the body is read, so a cell nested
/// in it numbers after it, exactly as the writer counted them.
List<PdfRenderCommand> _readTiledCell(_Reader r) {
  switch (r.u8()) {
    case 1:
      final slot = r._cells.length;
      r._cells.add(_pendingCell);
      final cell = _readCommands(r);
      r._cells[slot] = cell;
      return cell;
    case 2:
      final id = r.u32();
      if (id >= r._cells.length) {
        throw FormatException('tiled cell id $id out of range');
      }
      final cell = r._cells[id];
      if (identical(cell, _pendingCell)) {
        throw FormatException('tiled cell $id referenced inside its own body');
      }
      return cell;
    default:
      throw const FormatException('unknown tiled cell tag');
  }
}

/// Marks a reader cell slot whose body is still being read.
const List<PdfRenderCommand> _pendingCell = <PdfRenderCommand>[];

/// Decodes [request] exactly as [serializeCommands] would, ahead of it.
///
/// The serializer is synchronous, so a producer that can inflate an image's
/// planes asynchronously does that first, lends them to [cos] with
/// [CosDocument.withDecodedStreams] around this call, and hands the result to
/// `serializeCommands(decodedImages:)`. [budgetScale] is
/// [pdfCommandImageBudgetScale] for the same record.
PdfCommandImage? decodeCommandImage(
  CosDocument cos,
  PdfImageRequest request, {
  double? maxImagePixelRatio,
  double budgetScale = 1.0,
  PdfRect? imageDecodeRegion,
  PdfImageDecodeCache? imageCache,
}) =>
    _decodeImageForCommand(cos, request, maxImagePixelRatio, budgetScale,
        imageDecodeRegion, imageCache);

/// Whether [decodeCommandImage] would read [request]'s samples: false when
/// the image misses [imageDecodeRegion] or [imageCache] already holds the
/// decode, so inflating its planes ahead of time would be wasted.
bool commandImageReadsSamples(
  CosDocument cos,
  PdfImageRequest request, {
  double? maxImagePixelRatio,
  double budgetScale = 1.0,
  PdfRect? imageDecodeRegion,
  PdfImageDecodeCache? imageCache,
}) {
  if (request.decoded != null) return false;
  if (imageDecodeRegion != null) {
    final plan = _imageRegionPlan(
        cos, request, imageDecodeRegion, maxImagePixelRatio, budgetScale);
    if (plan != null) return !plan.outside;
  }
  if (imageCache == null) return true;
  final target = maxImagePixelRatio == null
      ? null
      : _targetDecodedSize(cos, request, maxImagePixelRatio, budgetScale);
  return !imageCache.contains(request.stream, target?.$1, target?.$2);
}

PdfCommandImage? _decodeImageForCommand(
  CosDocument document,
  PdfImageRequest request,
  double? maxImageRatio,
  double budgetScale,
  PdfRect? imageDecodeRegion,
  PdfImageDecodeCache? imageCache,
) {
  final predecoded = request.decoded;
  final regionPlan = imageDecodeRegion == null
      ? null
      : _imageRegionPlan(
          document, request, imageDecodeRegion, maxImageRatio, budgetScale);
  if (regionPlan != null) {
    // The façade decodes just the visible slice: the fast region decoder for
    // single-filter Flate/CCITT streams, else a full decode cropped and
    // downsampled to the region (so an Indexed-8/ICC/Lab/16-bit/SMask'd image
    // re-sharpens on deep zoom instead of staying at the full-page cap).
    // Images that need the platform JPEG codec decode null and ship
    // un-decoded at native resolution, so they are already sharp. When we
    // already hold decoded pixels, crop those directly.
    final region = PdfImageRegion(regionPlan.sourceX, regionPlan.sourceY,
        regionPlan.sourceWidth, regionPlan.sourceHeight);
    final PdfDecodedPixels? decoded;
    if (regionPlan.outside) {
      decoded = _transparentPixel;
    } else if (predecoded != null) {
      decoded = cropDownsamplePdfDecodedPixels(
        predecoded,
        regionPlan.sourceX,
        regionPlan.sourceY,
        regionPlan.sourceWidth,
        regionPlan.sourceHeight,
        regionPlan.targetWidth,
        regionPlan.targetHeight,
      );
    } else if (request.isLuminosityMask) {
      // A luminosity decode ignores the region: it decodes the whole mask and
      // crops it (decodePdfImage), so crop the retained native decode.
      final full = _luminosityMaskPixels(document, request.stream, imageCache);
      decoded = full == null
          ? null
          : cropDownsamplePdfDecodedPixels(
              full,
              regionPlan.sourceX,
              regionPlan.sourceY,
              regionPlan.sourceWidth,
              regionPlan.sourceHeight,
              regionPlan.targetWidth,
              regionPlan.targetHeight,
            );
    } else if (imageCache != null &&
        pdfImageDecodeIgnoresRegion(document, request.stream)) {
      // DCT has no region/scaled entropy path: decodePdfImage(region:) already
      // decodes the whole JPEG and then crops it. Retain that native result so
      // adjacent deep-zoom tiles and later zoom levels crop the same pixels
      // instead of repeating the expensive entropy/IDCT pass (notably CMYK).
      // This is byte-identical to the generic region fallback by definition of
      // pdfImageDecodeIgnoresRegion; formats with true region decoders never
      // enter this branch. Reusable: every later tile and zoom level crops it.
      final full = imageCache.decode(request.stream, null, null,
          () => decodePdfImagePixels(document, request.stream),
          reusable: true);
      decoded = full == null
          ? null
          : cropDownsamplePdfDecodedPixels(
              full,
              regionPlan.sourceX,
              regionPlan.sourceY,
              regionPlan.sourceWidth,
              regionPlan.sourceHeight,
              regionPlan.targetWidth,
              regionPlan.targetHeight,
            );
    } else {
      decoded = decodePdfImage(document, request.stream,
          region: region,
          targetWidth: regionPlan.targetWidth,
          targetHeight: regionPlan.targetHeight);
    }
    if (decoded != null) {
      final croppedRequest = _copyImageRequest(request,
          transform: regionPlan.transform, decoded: decoded);
      return PdfCommandImage._(croppedRequest, decoded,
          _regionKeyStream(request, regionPlan, decoded));
    }
  }
  if (predecoded != null) {
    // A producer may attach pixels that are already capped to this exact
    // display/page budget (the web worker's browser-native Flate path does).
    // Derive the final target from the source stream, not from the attached
    // plane: treating that smaller plane as native applies [budgetScale] a
    // second time, paying for another downsample and shipping blurry pixels.
    final target = maxImageRatio == null
        ? null
        : _targetDecodedSize(
            document,
            request,
            maxImageRatio,
            budgetScale,
          );
    final targetWidth = target == null
        ? predecoded.width
        : math.min(predecoded.width, target.$1);
    final targetHeight = target == null
        ? predecoded.height
        : math.min(predecoded.height, target.$2);
    final decoded =
        targetWidth == predecoded.width && targetHeight == predecoded.height
            ? predecoded
            : downsamplePdfDecodedPixels(
                predecoded,
                targetWidth,
                targetHeight,
              );
    return PdfCommandImage._(
        _copyImageRequest(request, decoded: decoded), decoded);
  }
  if (maxImageRatio != null) {
    final target =
        _targetDecodedSize(document, request, maxImageRatio, budgetScale);
    if (target != null) {
      // Decode straight to the display size: the scaled fast path when the
      // stream supports it, else a full decode downsampled to the target
      // (equivalent to a full decode through _capImageResolution, which caps
      // to the same cappedImagePixelSize).
      // Reuse a retained decode where one applies (#451). A page's repeat
      // records use *different* image pixel ratios - a full-page pass and a
      // 128px thumbnail tile - so exact-match reuse alone almost never fires
      // on the records that matter. For a stream whose decoder ignores the
      // target anyway, retain the native decode and downsample it here, which
      // is precisely what decodePdfImage(target) does internally.
      final PdfDecodedPixels? scaled;
      if (request.isLuminosityMask) {
        // Every luminosity decode ignores the target, whatever its filter.
        final full =
            _luminosityMaskPixels(document, request.stream, imageCache);
        scaled = full == null
            ? null
            : downsamplePdfDecodedPixels(full, target.$1, target.$2);
      } else if (imageCache == null) {
        scaled = decodePdfImage(document, request.stream,
            targetWidth: target.$1, targetHeight: target.$2);
      } else if (pdfImageDecodeIgnoresTarget(document, request.stream)) {
        // Native, downsampled per record: serves every ratio (reusable).
        final full = imageCache.decode(request.stream, null, null,
            () => decodePdfImagePixels(document, request.stream),
            reusable: true);
        scaled = full == null
            ? null
            : downsamplePdfDecodedPixels(full, target.$1, target.$2);
      } else {
        // One exact target size: only a repeat of this record at this ratio
        // hits it - the re-record after an edit or undo, which the host's
        // record cache cannot answer (see maxTransientEntryBytes).
        scaled = imageCache.decode(
            request.stream,
            target.$1,
            target.$2,
            () => decodePdfImage(document, request.stream,
                targetWidth: target.$1, targetHeight: target.$2),
            reusable: false);
      }
      if (scaled != null) {
        return PdfCommandImage._(
            _copyImageRequest(request, decoded: scaled), scaled);
      }
    }
  }
  final decoded = request.isLuminosityMask
      ? _luminosityMaskPixels(document, request.stream, imageCache)
      : imageCache == null
          ? decodePdfImagePixels(document, request.stream)
          // No ratio, or a target at or past native size: a native decode.
          // Reusable for every format: each record at or past native size
          // asks for this same key (a zoom between two past-native levels, a
          // scan revisited after the host's record cache dropped it), and DCT
          // entries above also crop and downsample it for every other record.
          : imageCache.decode(request.stream, null, null,
              () => decodePdfImagePixels(document, request.stream),
              reusable: true);
  if (decoded == null) return null;
  final capped = maxImageRatio == null
      ? decoded
      : _capImageResolution(
          decoded, request.transform, maxImageRatio, budgetScale);
  return PdfCommandImage._(_copyImageRequest(request, decoded: capped), capped);
}

/// A luminosity mask's native-resolution pixels, retained in [cache] under
/// its own key when there is one.
///
/// Luminosity masks used to skip the cache, so every record (full page,
/// thumbnail, detail patch) repeated the full native decode of every mask -
/// often a large gray JPEG. One entry serves them all because
/// `decodePdfImage(luminosityMask: true)` ignores target and region for every
/// format: it is exactly this native decode followed by
/// [cropDownsamplePdfDecodedPixels] or [downsamplePdfDecodedPixels], which the
/// callers apply to the retained entry. That is the #451 reuse argument, which
/// for ordinary images holds only for DCT ([pdfImageDecodeIgnoresTarget]).
/// The entry is keyed apart from the stream's ordinary decode: a luminosity
/// decode reads the raw samples, not the page's managed colour.
PdfDecodedPixels? _luminosityMaskPixels(
    CosDocument document, CosStream stream, PdfImageDecodeCache? cache) {
  PdfDecodedPixels? decode() =>
      decodePdfImagePixels(document, stream, luminosityMask: true);
  return cache == null
      ? decode()
      : cache.decode(
          stream, null, null, luminosityMask: true, reusable: true, decode);
}

(int, int)? _targetDecodedSize(
  CosDocument document,
  PdfImageRequest request,
  double ratio,
  double budgetScale,
) {
  final size = _declaredCompositeImageSize(document, request.stream);
  if (size == null) return null;
  final transform = request.transform;
  final widthPts =
      math.sqrt(transform.a * transform.a + transform.b * transform.b);
  final heightPts =
      math.sqrt(transform.c * transform.c + transform.d * transform.d);
  final capped = cappedImagePixelSize(
    size.$1,
    size.$2,
    widthPts,
    heightPts,
    ratio,
    headroom: _imageBudgetHeadroom,
  );
  var tw = capped.$1;
  var th = capped.$2;
  if (budgetScale < 1.0) {
    tw = (tw * budgetScale).ceil().clamp(1, size.$1);
    th = (th * budgetScale).ceil().clamp(1, size.$2);
  }
  if (tw == size.$1 && th == size.$2) return null;
  return (tw, th);
}

/// One command's image as [serializeCommands] writes it: decoded, sized and,
/// for a region record, cropped. Made by [decodeCommandImage].
class PdfCommandImage {
  const PdfCommandImage._(this.request, this.decoded, [this.streamForKey]);

  final PdfImageRequest request;
  final PdfDecodedPixels decoded;
  final CosStream? streamForKey;
}

class _ImageRegionPlan {
  const _ImageRegionPlan({
    required this.transform,
    required this.sourceX,
    required this.sourceY,
    required this.sourceWidth,
    required this.sourceHeight,
    required this.targetWidth,
    required this.targetHeight,
    this.outside = false,
  });

  final PdfMatrix transform;
  final int sourceX;
  final int sourceY;
  final int sourceWidth;
  final int sourceHeight;
  final int targetWidth;
  final int targetHeight;
  final bool outside;
}

final PdfDecodedPixels _transparentPixel =
    PdfDecodedPixels(Uint8List.fromList([0, 0, 0, 0]), 1, 1);

_ImageRegionPlan? _imageRegionPlan(
  CosDocument document,
  PdfImageRequest request,
  PdfRect region,
  double? ratio,
  double budgetScale,
) {
  // Region coordinates address the decoded pixel plane, not necessarily the
  // colour XObject's /Width and /Height. Word/MRC exports can use a 2x2 solid
  // colour plane with a high-resolution text mask; the decoder promotes the
  // composite to that mask's size. Cropping it in 2x2 coordinates selects only
  // a blank corner and makes the text disappear when detail tiles replace
  // the fitted page. Already-decoded requests use their actual (possibly
  // display-capped) dimensions; luminosity decoding ignores separate masks.
  final decoded = request.decoded;
  final size = decoded != null
      ? (decoded.width, decoded.height)
      : request.isLuminosityMask
          ? _declaredImageSize(document, request.stream)
          : _declaredCompositeImageSize(document, request.stream);
  if (size == null) return null;
  final imageWidth = size.$1;
  final imageHeight = size.$2;
  final t = request.transform;
  const eps = 1e-9;
  // Any invertible placement works, not just axis-aligned ones: drawings are
  // routinely placed rotated 90/270 degrees (a landscape sheet on a portrait
  // /MediaBox, a scan cut into hundreds of rotated tiles). The crop is taken
  // in source-pixel space and the cropped transform is the crop concatenated
  // with [t], so it lands exactly where the full image would.
  final det = t.a * t.d - t.b * t.c;
  if (!(det.abs() > eps) || !det.isFinite) return null;

  // The page-space bounding box of the unit square under [t].
  final xs = [t.e, t.e + t.a, t.e + t.c, t.e + t.a + t.c];
  final ys = [t.f, t.f + t.b, t.f + t.d, t.f + t.b + t.d];
  final visible = PdfRect(xs.reduce(math.min), ys.reduce(math.min),
          xs.reduce(math.max), ys.reduce(math.max))
      .intersect(region);
  final outsidePlan = _ImageRegionPlan(
    transform: t,
    sourceX: 0,
    sourceY: 0,
    sourceWidth: 1,
    sourceHeight: 1,
    targetWidth: 1,
    targetHeight: 1,
    outside: true,
  );
  if (visible.width <= eps || visible.height <= eps) return outsidePlan;

  // Map the visible box back into unit image space and take its bounds. For
  // an axis-aligned [t] that is exact; for a rotated or skewed one it is the
  // smallest axis-aligned source crop that covers everything visible.
  var uMin = double.infinity;
  var uMax = double.negativeInfinity;
  var vMin = double.infinity;
  var vMax = double.negativeInfinity;
  for (final (x, y) in [
    (visible.left, visible.bottom),
    (visible.right, visible.bottom),
    (visible.left, visible.top),
    (visible.right, visible.top),
  ]) {
    final dx = x - t.e;
    final dy = y - t.f;
    final u = (t.d * dx - t.c * dy) / det;
    final v = (t.a * dy - t.b * dx) / det;
    uMin = math.min(uMin, u);
    uMax = math.max(uMax, u);
    vMin = math.min(vMin, v);
    vMax = math.max(vMax, v);
  }
  uMin = uMin.clamp(0.0, 1.0);
  uMax = uMax.clamp(0.0, 1.0);
  vMin = vMin.clamp(0.0, 1.0);
  vMax = vMax.clamp(0.0, 1.0);
  if (uMax <= uMin || vMax <= vMin) return outsidePlan;

  final sx0 = (uMin * imageWidth).floor().clamp(0, imageWidth - 1);
  final sx1 = (uMax * imageWidth).ceil().clamp(sx0 + 1, imageWidth);
  // PDF image space is y-up; decoded samples are top-down. The visible v-range
  // therefore maps to source rows [1-vMax, 1-vMin).
  final sy0 = ((1 - vMax) * imageHeight).floor().clamp(0, imageHeight - 1);
  final sy1 = ((1 - vMin) * imageHeight).ceil().clamp(sy0 + 1, imageHeight);
  final sourceWidth = sx1 - sx0;
  final sourceHeight = sy1 - sy0;
  final unitX = sx0 / imageWidth;
  final unitY = 1 - sy1 / imageHeight;
  final unitWidth = sourceWidth / imageWidth;
  final unitHeight = sourceHeight / imageHeight;
  final croppedTransform =
      PdfMatrix(unitWidth, 0, 0, unitHeight, unitX, unitY).concat(t);

  var targetWidth = sourceWidth;
  var targetHeight = sourceHeight;
  if (ratio != null) {
    final widthPts = math.sqrt(croppedTransform.a * croppedTransform.a +
        croppedTransform.b * croppedTransform.b);
    final heightPts = math.sqrt(croppedTransform.c * croppedTransform.c +
        croppedTransform.d * croppedTransform.d);
    final capped = cappedImagePixelSize(
      sourceWidth,
      sourceHeight,
      widthPts,
      heightPts,
      ratio,
      headroom: _imageBudgetHeadroom,
    );
    targetWidth = capped.$1;
    targetHeight = capped.$2;
    if (budgetScale < 1.0) {
      targetWidth = (targetWidth * budgetScale).ceil().clamp(1, sourceWidth);
      targetHeight = (targetHeight * budgetScale).ceil().clamp(1, sourceHeight);
    }
  }
  return _ImageRegionPlan(
    transform: croppedTransform,
    sourceX: sx0,
    sourceY: sy0,
    sourceWidth: sourceWidth,
    sourceHeight: sourceHeight,
    targetWidth: targetWidth,
    targetHeight: targetHeight,
  );
}

PdfImageRequest _copyImageRequest(
  PdfImageRequest request, {
  PdfMatrix? transform,
  PdfDecodedPixels? decoded,
}) =>
    PdfImageRequest(
      stream: request.stream,
      transform: transform ?? request.transform,
      alpha: request.alpha,
      isStencil: request.isStencil,
      stencilColor: request.stencilColor,
      isInline: request.isInline,
      isLuminosityMask: request.isLuminosityMask,
      decoded: decoded ?? request.decoded,
      sourceReference: request.sourceReference,
    );

CosStream _regionKeyStream(
  PdfImageRequest request,
  _ImageRegionPlan plan,
  PdfDecodedPixels decoded,
) {
  final key = [
    'region-v1',
    _streamFingerprint(request.stream),
    plan.sourceX,
    plan.sourceY,
    plan.sourceWidth,
    plan.sourceHeight,
    decoded.width,
    decoded.height,
    plan.transform.a,
    plan.transform.b,
    plan.transform.c,
    plan.transform.d,
    plan.transform.e,
    plan.transform.f,
    plan.outside,
  ].join('|');
  return CosStream(
    CosDictionary({
      'DartPdfRegionKey': CosString(Uint8List.fromList(utf8.encode(key))),
    }),
    Uint8List(0),
  );
}

final Expando<String> _streamFingerprintCache =
    Expando<String>('renderCommandCodec.streamFingerprint');

String _streamFingerprint(CosStream stream) {
  final cached = _streamFingerprintCache[stream];
  if (cached != null) return cached;
  var hash = 0x811c9dc5;
  const prime = 0x01000193;
  final bytes = stream.rawBytes;
  for (final b in bytes) {
    hash ^= b;
    hash = (hash * prime) & 0xffffffff;
  }
  return _streamFingerprintCache[stream] =
      '${stream.dictionary}|${bytes.length}|$hash';
}

void _writeImageCommand(
  _Writer w,
  PdfImageRequest request,
  CosObject? inlined,
  CosReference? sourceReference,
  PdfDecodedPixels? decoded,
) {
  w.u8(_tDrawImage);
  _writeMatrix(w, request.transform);
  w.f64(request.alpha);
  w.boolean(request.isStencil);
  w.boolean(request.isLuminosityMask);
  _writeColor(w, request.stencilColor);
  w.boolean(sourceReference != null);
  if (sourceReference != null) {
    w.u32(sourceReference.objectNumber);
    w.u32(sourceReference.generation);
  } else {
    _writeCos(w, inlined!);
  }
  // Optional off-thread decode: the premultiplied pixels ride beside the
  // stream so the consumer skips the pure-Dart decode. The stream above is
  // still written, so the pixels cache by content like a local render.
  w.boolean(decoded != null);
  if (decoded != null) {
    w.u32(decoded.width);
    w.u32(decoded.height);
    w.bytes(decoded.rgba);
  }
}

final CosStream _imagePlaceholderStream =
    CosStream(CosDictionary(), Uint8List(0));

PdfRenderCommand _readCommand(_Reader r) {
  final tag = r.u8();
  switch (tag) {
    case _tSave:
      return const PdfSaveCommand();
    case _tRestore:
      return const PdfRestoreCommand();
    case _tFillPath:
      final path = _readPath(r);
      final flags = _readPaintFlags(r, _fillPaintFlags);
      final color = _readPaintColor(r, flags);
      final alpha = _readPaintAlpha(r, flags);
      final rule = flags >> _paintRuleShift;
      if (rule >= PdfFillRule.values.length) {
        throw FormatException('unknown fill rule $rule');
      }
      return PdfFillPathCommand(path, color, PdfFillRule.values[rule], alpha);
    case _tFillPathGradient:
      final path = _readPath(r);
      final rule = PdfFillRule.values[r.u8()];
      final gradient = _readGradient(r);
      final alpha = r.f64();
      return PdfFillPathGradientCommand(path, rule, gradient, alpha);
    case _tFillMesh:
      final mesh = _readMesh(r);
      final alpha = r.f64();
      return PdfFillMeshCommand(mesh, alpha);
    case _tStrokePath:
      final path = _readPath(r);
      final flags = _readPaintFlags(r, _strokePaintFlags);
      final color = _readPaintColor(r, flags);
      final PdfStroke stroke;
      if (flags & _paintNewStroke != 0) {
        stroke = r._paintStroke = _readStroke(r);
      } else {
        stroke = r._paintStroke ??
            (throw const FormatException('stroke reused before one was sent'));
      }
      final alpha = _readPaintAlpha(r, flags);
      return PdfStrokePathCommand(path, color, stroke, alpha);
    case _tClipPath:
      final path = _readPath(r);
      final rule = PdfFillRule.values[r.u8()];
      return PdfClipPathCommand(path, rule);
    case _tDrawText:
      return PdfDrawTextCommand(_readTextRun(r));
    case _tDrawImage:
      final transform = _readMatrix(r);
      final alpha = r.f64();
      final isStencil = r.boolean();
      final isLuminosityMask = r.boolean();
      final stencilColor = _readColor(r);
      final hasSourceReference = r.boolean();
      final sourceReference =
          hasSourceReference ? CosReference(r.u32(), r.u32()) : null;
      final stream = hasSourceReference
          ? _imagePlaceholderStream
          : _readCos(r) as CosStream;
      PdfDecodedPixels? decoded;
      if (r.boolean()) {
        final width = r.u32();
        final height = r.u32();
        decoded =
            PdfDecodedPixels(r.bytes(allowLargeView: true), width, height);
      }
      // An inlined stream is reconstructed fresh on every record, so it keeps
      // value/content keying. A source reference is stable document identity
      // and resolves to the main document's cached stream before decode.
      return PdfDrawImageCommand(PdfImageRequest(
        stream: stream,
        transform: transform,
        alpha: alpha,
        isStencil: isStencil,
        isLuminosityMask: isLuminosityMask,
        stencilColor: stencilColor,
        isInline: !hasSourceReference,
        decoded: decoded,
        sourceReference: sourceReference,
      ));
    case _tSetBlendMode:
      return PdfSetBlendModeCommand(PdfBlendMode.values[r.u8()]);
    case _tSetOverprint:
      final fill = r.boolean();
      final stroke = r.boolean();
      final mode = r.u8();
      return PdfSetOverprintCommand(fill: fill, stroke: stroke, mode: mode);
    case _tBeginGroup:
      final alpha = r.f64();
      final knockout = r.boolean();
      final isolated = r.boolean();
      final bounds = r.boolean() ? _readRect(r) : null;
      final backdropColor = r.boolean() ? _readColor(r) : null;
      return PdfBeginGroupCommand(alpha,
          knockout: knockout,
          isolated: isolated,
          bounds: bounds,
          backdropColor: backdropColor);
    case _tEndGroup:
      return const PdfEndGroupCommand();
    case _tBeginSoftMasked:
      return const PdfBeginSoftMaskedCommand();
    case _tEndSoftMasked:
      final luminosity = r.boolean();
      final backdrop = _readRect(r);
      final backdropLuminance = r.f64();
      final transferScale = r.f64();
      final transferOffset = r.f64();
      final maskCommands = _readCommands(r);
      return PdfEndSoftMaskedCommand(
        luminosity: luminosity,
        backdrop: backdrop,
        maskCommands: maskCommands,
        backdropLuminance: backdropLuminance,
        transferScale: transferScale,
        transferOffset: transferOffset,
      );
    case _tDrawTiledCell:
      final originsX = r.f64Array();
      final originsY = r.f64Array();
      final cellCommands = _readTiledCell(r);
      return PdfDrawTiledCellCommand(cellCommands, originsX, originsY);
    default:
      throw StateError('unknown render command tag $tag');
  }
}

// --- value types ---

// Path coordinates are written as float32, not float64. A graphics-rich (CAD)
// page is overwhelmingly path geometry - hundreds of thousands of segments -
// so halving each coordinate halves the serialized buffer and the time to
// write and read it. The precision is not lost in practice: the render engine
// truncates every coordinate to float32 anyway (Skia/Impeller are 32-bit), and
// that truncation is idempotent, so shipping the float32 image renders
// pixel-identically to shipping the original double (verified against the Ghent
// baselines). Everything that needs full precision - transforms, colours,
// stroke widths, text placement - stays float64.
/// Writes one glyph placement's outline, by reference when its geometry has
/// already been written to this record.
///
/// Text dominates a record's bytes, and the outline rides on every *placement*
/// (`PdfGlyphPlacement.outline`), so a letter set 500 times used to serialize
/// its geometry 500 times. Measured over a 62-page book at ratio 2.0, glyph
/// outlines were 151.7 MB of 394 MB of records and 85% of that was literal
/// repetition - more than the entire decoded-RGBA payload (83 MB). Records are
/// held in a byte-budgeted LRU, so this is cache capacity, and capacity is what
/// decides how often a page has to be re-recorded (#451).
///
/// Tag byte: 0 = no outline, 1 = geometry follows (and takes the next id),
/// 2 = a u32 id of an outline already defined in this record.
void _writeGlyphOutline(_Writer w, PdfPath? outline) {
  if (outline == null) {
    w.u8(0);
    return;
  }
  final existing = w._outlineIds[outline];
  if (existing != null) {
    w.u8(2);
    w.u32(existing);
    return;
  }
  w._outlineIds[outline] = w._outlineIds.length;
  w.u8(1);
  _writePath(w, outline);
}

PdfPath? _readGlyphOutline(_Reader r) {
  switch (r.u8()) {
    case 0:
      return null;
    case 1:
      final path = _readPath(r);
      r._outlines.add(path);
      return path;
    case 2:
      final id = r.u32();
      if (id >= r._outlines.length) {
        throw FormatException('glyph outline id $id out of range');
      }
      return r._outlines[id];
    default:
      throw const FormatException('unknown glyph outline tag');
  }
}

/// Writes [path] as one block: u32 verb count, the verb bytes (0=move,
/// 1=line, 2=cubic, 3=close), zero padding to a 4-byte boundary counted from
/// the start of the buffer, then every coordinate as a contiguous float32 run
/// in host byte order (producer and consumer share a machine, and nothing
/// persists a buffer).
///
/// Paths are most of a vector page's bytes. Interleaving each tag with its
/// scalars (format 9) cost a capacity check and a big-endian [ByteData] call
/// per value on both sides, and a second pass on read to size the coordinate
/// list; the block is copied in bulk instead ([writePdfPathBlock] on this
/// side, one whole-buffer [Float32List] view on the reader's).
void _writePath(_Writer w, PdfPath path) {
  final n = path.segmentCount;
  // Tight upper bound on coordinate bytes (for packed polylines this is 3x
  // smaller than the worst-case all-cubics `n * 24` reservation).
  w._ensure(4 + n + 3 + pdfPathMaxCoordinateCount(path) * 4);
  final at = w._len;
  w._view.setUint32(at, n);
  final verbAt = at + 4;
  final coordinatesAt = (verbAt + n + 3) & ~3;
  final buf = w._buf;
  for (var p = verbAt + n; p < coordinatesAt; p++) {
    buf[p] = 0;
  }
  final count =
      writePdfPathBlock(path, buf, verbAt, w._floats, coordinatesAt >> 2);
  w._len = coordinatesAt + count * 4;
}

PdfPath _readPath(_Reader r) {
  final n = r.u32();
  final bytes = r._bytes;
  final verbAt = r._o;
  if (n > bytes.length - verbAt) {
    throw const FormatException('path verbs run past the buffer');
  }
  // Copy the verbs, validating each tag and totalling the coordinates it
  // takes, so the coordinate list is exact-sized and a corrupt block fails
  // here rather than at replay.
  final verbs = Uint8List(n);
  var count = 0;
  for (var i = 0; i < n; i++) {
    final tag = verbs[i] = bytes[verbAt + i];
    switch (tag) {
      case 0 || 1:
        count += 2;
      case 2:
        count += 6;
      case 3:
        break;
      default:
        throw FormatException('unknown path segment tag $tag');
    }
  }
  final coordinatesAt = (verbAt + n + 3) & ~3;
  if (count * 4 > bytes.length - coordinatesAt) {
    throw const FormatException('path coordinates run past the buffer');
  }
  final coordinates = Float32List(count);
  final floats = r._floats;
  if (floats != null) {
    final base = coordinatesAt >> 2;
    if (count >= 64) {
      // One memmove on the VM (one subarray + set on dart2js).
      coordinates.setRange(0, count, floats, base);
    } else {
      // Most CAD strokes and glyphs are a few points: element-wise beats the
      // typed-array view dart2js allocates for a ranged setRange.
      for (var i = 0; i < count; i++) {
        coordinates[i] = floats[base + i];
      }
    }
  } else {
    final data = r._data;
    for (var i = 0; i < count; i++) {
      coordinates[i] = data.getFloat32(coordinatesAt + i * 4, Endian.host);
    }
  }
  r._o = coordinatesAt + count * 4;
  return PdfPath.packedFloat32(verbs, coordinates, n);
}

// Paint (format 10). A fill or stroke leads its paint with one flags byte and
// carries only what changed since the previous fill or stroke in the buffer:
// a CAD sheet strokes hundreds of thousands of paths with a handful of pens,
// and resending the colour (3 x f64), stroke (width, cap, join, miter, dash)
// and alpha was 62 of a solid 2-point stroke's 85 bytes. The state runs in
// write order, which the reader follows exactly - nested soft-mask and
// tiled-cell lists included, since both sides walk them depth-first inline -
// and each buffer starts from nothing. The reader hands the previous instance
// back; [PdfColor] and [PdfStroke] are immutable, so sharing them is
// invisible.
const int _paintNewColor = 0x01;
const int _paintNewStroke = 0x02;
const int _paintNewAlpha = 0x04;

/// Fill commands keep their [PdfFillRule] index in bits 4-5.
const int _paintRuleShift = 4;
const int _fillPaintFlags = _paintNewColor | _paintNewAlpha | 0x30;
const int _strokePaintFlags = _paintNewColor | _paintNewStroke | _paintNewAlpha;

void _writeFillPaint(
    _Writer w, PdfColor color, PdfFillRule rule, double alpha) {
  final newColor = !_sameColor(w._paintColor, color);
  final newAlpha = !_sameDouble(w._paintAlpha, alpha);
  w.u8((rule.index << _paintRuleShift) |
      (newColor ? _paintNewColor : 0) |
      (newAlpha ? _paintNewAlpha : 0));
  if (newColor) {
    _writeColor(w, color);
    w._paintColor = color;
  }
  if (newAlpha) {
    w.f64(alpha);
    w._paintAlpha = alpha;
  }
}

void _writeStrokePaint(
    _Writer w, PdfColor color, PdfStroke stroke, double alpha) {
  final newColor = !_sameColor(w._paintColor, color);
  final newStroke = !_sameStroke(w._paintStroke, stroke);
  final newAlpha = !_sameDouble(w._paintAlpha, alpha);
  w.u8((newColor ? _paintNewColor : 0) |
      (newStroke ? _paintNewStroke : 0) |
      (newAlpha ? _paintNewAlpha : 0));
  if (newColor) {
    _writeColor(w, color);
    w._paintColor = color;
  }
  if (newStroke) {
    _writeStroke(w, stroke);
    w._paintStroke = stroke;
  }
  if (newAlpha) {
    w.f64(alpha);
    w._paintAlpha = alpha;
  }
}

int _readPaintFlags(_Reader r, int allowed) {
  final flags = r.u8();
  if (flags & ~allowed != 0) {
    throw FormatException('unknown paint flags 0x${flags.toRadixString(16)}');
  }
  return flags;
}

PdfColor _readPaintColor(_Reader r, int flags) {
  if (flags & _paintNewColor != 0) return r._paintColor = _readColor(r);
  return r._paintColor ??
      (throw const FormatException('colour reused before one was sent'));
}

double _readPaintAlpha(_Reader r, int flags) {
  if (flags & _paintNewAlpha != 0) return r._paintAlpha = r.f64();
  final alpha = r._paintAlpha;
  // The writer starts from NaN, which never compares equal, so it always
  // sends the first alpha (and any NaN one): a reuse while NaN is corrupt.
  if (alpha.isNaN) {
    throw const FormatException('alpha reused before one was sent');
  }
  return alpha;
}

/// Bit-exact double equality: `==` except that 0.0 and -0.0 differ, so
/// deduplicated paint round-trips exactly like the values it replaced. NaN
/// never matches and is simply resent.
bool _sameDouble(double a, double b) =>
    a == b && (a != 0 || a.isNegative == b.isNegative);

bool _sameColor(PdfColor? last, PdfColor color) =>
    last != null &&
    (identical(last, color) ||
        (_sameDouble(last.red, color.red) &&
            _sameDouble(last.green, color.green) &&
            _sameDouble(last.blue, color.blue)));

bool _sameStroke(PdfStroke? last, PdfStroke stroke) {
  if (last == null) return false;
  if (identical(last, stroke)) return true;
  if (!_sameDouble(last.width, stroke.width) ||
      last.cap != stroke.cap ||
      last.join != stroke.join ||
      !_sameDouble(last.miterLimit, stroke.miterLimit) ||
      !_sameDouble(last.dashPhase, stroke.dashPhase)) {
    return false;
  }
  final a = last.dashArray, b = stroke.dashArray;
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (!_sameDouble(a[i], b[i])) return false;
  }
  return true;
}

void _writeColor(_Writer w, PdfColor c) {
  w.f64(c.red);
  w.f64(c.green);
  w.f64(c.blue);
}

PdfColor _readColor(_Reader r) => PdfColor(r.f64(), r.f64(), r.f64());

void _writeStroke(_Writer w, PdfStroke s) {
  w.f64(s.width);
  w.u8(s.cap);
  w.u8(s.join);
  w.f64(s.miterLimit);
  w.f64List(s.dashArray);
  w.f64(s.dashPhase);
}

PdfStroke _readStroke(_Reader r) => PdfStroke(
      width: r.f64(),
      cap: r.u8(),
      join: r.u8(),
      miterLimit: r.f64(),
      dashArray: r.f64List(),
      dashPhase: r.f64(),
    );

void _writeMatrix(_Writer w, PdfMatrix m) {
  w.f64(m.a);
  w.f64(m.b);
  w.f64(m.c);
  w.f64(m.d);
  w.f64(m.e);
  w.f64(m.f);
}

PdfMatrix _readMatrix(_Reader r) =>
    PdfMatrix(r.f64(), r.f64(), r.f64(), r.f64(), r.f64(), r.f64());

void _writeRect(_Writer w, PdfRect rect) {
  w.f64(rect.left);
  w.f64(rect.bottom);
  w.f64(rect.right);
  w.f64(rect.top);
}

PdfRect _readRect(_Reader r) => PdfRect(r.f64(), r.f64(), r.f64(), r.f64());

void _writeGradient(_Writer w, PdfGradient g) {
  w.boolean(g.isRadial);
  w.f64List(g.coords);
  w.u32(g.colors.length);
  for (final c in g.colors) {
    _writeColor(w, c);
  }
  w.f64List(g.stops);
  _writeMatrix(w, g.transform);
  w.boolean(g.extendStart);
  w.boolean(g.extendEnd);
}

PdfGradient _readGradient(_Reader r) {
  final isRadial = r.boolean();
  final coords = r.f64List();
  final n = r.u32();
  final colors = <PdfColor>[for (var i = 0; i < n; i++) _readColor(r)];
  final stops = r.f64List();
  final transform = _readMatrix(r);
  final extendStart = r.boolean();
  final extendEnd = r.boolean();
  return PdfGradient(
    isRadial: isRadial,
    coords: coords,
    colors: colors,
    stops: stops,
    transform: transform,
    extendStart: extendStart,
    extendEnd: extendEnd,
  );
}

void _writeMesh(_Writer w, PdfMesh mesh) {
  w.u32(mesh.vertices.length);
  for (final v in mesh.vertices) {
    w.f64(v.x);
    w.f64(v.y);
    _writeColor(w, v.color);
  }
  w.i32List(mesh.triangles);
}

PdfMesh _readMesh(_Reader r) {
  final n = r.u32();
  final vertices = <PdfMeshVertex>[
    for (var i = 0; i < n; i++) PdfMeshVertex(r.f64(), r.f64(), _readColor(r)),
  ];
  final triangles = r.i32List();
  return PdfMesh(vertices, triangles);
}

void _writeTextRun(_Writer w, PdfTextRun run) {
  w.str(run.text);
  _writeMatrix(w, run.transform);
  _writeColor(w, run.color);
  w.f64(run.width);
  // gradient?
  if (run.gradient == null) {
    w.boolean(false);
  } else {
    w.boolean(true);
    _writeGradient(w, run.gradient!);
  }
  w.strOpt(run.fontName);
  w.boolean(run.serif);
  w.f64(run.fontSize);
  // glyphs?
  final glyphs = run.glyphs;
  if (glyphs == null) {
    w.boolean(false);
  } else {
    w.boolean(true);
    w.u32(glyphs.length);
    for (final g in glyphs) {
      w.f64(g.offset);
      w.f64(g.offsetY);
      w.strOpt(g.text);
      _writeGlyphOutline(w, g.outline);
    }
  }
  w.boolean(run.invisible);
  w.boolean(run.overlaysDrawnText);
  w.boolean(run.fill);
  if (run.strokeColor == null) {
    w.boolean(false);
  } else {
    w.boolean(true);
    _writeColor(w, run.strokeColor!);
  }
  w.f64(run.strokeWidth);
  w.f64(run.fillAlpha);
  w.f64(run.strokeAlpha);
  // Substitute-font spacing geometry (Tc/Tw and the visible-glyph advance): a
  // painting consumer needs these to reproduce word/char spacing and to keep
  // edge whitespace from stretching the visible glyphs.
  w.f64(run.letterSpacing);
  w.f64(run.wordSpacing);
  w.f64(run.leadingSpace);
  if (run.visibleWidth == null) {
    w.boolean(false);
  } else {
    w.boolean(true);
    w.f64(run.visibleWidth!);
  }
  // Per-character pen offsets (issue #649). Only a substituted run needs them -
  // an embedded run's glyph list above already carries the same positions - so
  // they never inflate the transcript of an embedded-font page.
  final offsets = glyphs == null ? run.charOffsets : null;
  if (offsets == null) {
    w.u32(0);
  } else {
    w.f64List(offsets);
  }
}

PdfTextRun _readTextRun(_Reader r) {
  final text = r.str();
  final transform = _readMatrix(r);
  final color = _readColor(r);
  final width = r.f64();
  final gradient = r.boolean() ? _readGradient(r) : null;
  final fontName = r.strOpt();
  final serif = r.boolean();
  final fontSize = r.f64();
  List<PdfGlyphPlacement>? glyphs;
  if (r.boolean()) {
    final n = r.u32();
    glyphs = List<PdfGlyphPlacement>.filled(
      n,
      const PdfGlyphPlacement(offset: 0),
      growable: true,
    );
    for (var i = 0; i < n; i++) {
      final offset = r.f64();
      final offsetY = r.f64();
      final text = r.glyphText();
      final outline = _readGlyphOutline(r);
      glyphs[i] = PdfGlyphPlacement(
          offset: offset, offsetY: offsetY, outline: outline, text: text);
    }
  }
  final invisible = r.boolean();
  final overlaysDrawnText = r.boolean();
  final fill = r.boolean();
  final strokeColor = r.boolean() ? _readColor(r) : null;
  final strokeWidth = r.f64();
  final fillAlpha = r.f64();
  final strokeAlpha = r.f64();
  final letterSpacing = r.f64();
  final wordSpacing = r.f64();
  final leadingSpace = r.f64();
  final visibleWidth = r.boolean() ? r.f64() : null;
  final offsetCount = r.u32();
  final offsets = offsetCount == 0 ? null : r.f64s(offsetCount);
  return PdfTextRun(
    text: text,
    transform: transform,
    color: color,
    width: width,
    gradient: gradient,
    fontName: fontName,
    serif: serif,
    fontSize: fontSize,
    glyphs: glyphs,
    invisible: invisible,
    overlaysDrawnText: overlaysDrawnText,
    fill: fill,
    strokeColor: strokeColor,
    strokeWidth: strokeWidth,
    fillAlpha: fillAlpha,
    strokeAlpha: strokeAlpha,
    letterSpacing: letterSpacing,
    wordSpacing: wordSpacing,
    leadingSpace: leadingSpace,
    visibleWidth: visibleWidth,
    // A table of the wrong length would mis-place glyphs; drop it and let the
    // device fall back to whole-run shaping, like a run that never carried one.
    charOffsets:
        offsets != null && offsets.length == text.length + 1 ? offsets : null,
  );
}

// --- image COS subgraph ---

// COS value tags for the self-contained image stream tree.
const int _cNull = 0;
const int _cBool = 1;
const int _cInt = 2;
const int _cReal = 3;
const int _cString = 4;
const int _cName = 5;
const int _cArray = 6;
const int _cDict = 7;
const int _cStream = 8;

/// Returns a detached deep copy of [object] (resolved against [cos]) with every
/// [CosReference] replaced by a copy of its target, so the result stands alone -
/// the consumer can decode it with no access to the source document. Stream
/// bytes are taken decrypted-but-still-filtered (encryption removed, filters
/// left for the consumer to undo); on an unencrypted document that is the raw
/// bytes unchanged. [depth] guards against pathological reference cycles.
CosObject _inlineCos(CosDocument cos, CosObject? object, int depth) {
  if (depth > 64) return CosNull.instance;
  final r = cos.resolve(object);
  if (r is CosStream) {
    final dict = <String, CosObject>{};
    r.dictionary.entries.forEach((k, v) {
      dict[k] = _inlineCos(cos, v, depth + 1);
    });
    final raw = cos.decodeStreamData(r,
        stopBeforeFilter: _firstFilterName(cos, r.dictionary));
    dict['Length'] = CosInteger(raw.length);
    return CosStream(CosDictionary(dict), raw);
  }
  if (r is CosDictionary) {
    final dict = <String, CosObject>{};
    r.entries.forEach((k, v) {
      dict[k] = _inlineCos(cos, v, depth + 1);
    });
    return CosDictionary(dict);
  }
  if (r is CosArray) {
    return CosArray([for (final it in r.items) _inlineCos(cos, it, depth + 1)]);
  }
  return r; // scalar (null/bool/int/real/string/name)
}

/// The first filter name on [dict] (`/Filter` as a name or array), or null when
/// the stream is unfiltered - what [_inlineCos] stops before so the shipped
/// bytes stay filtered (decryption alone is undone).
String? _firstFilterName(CosDocument cos, CosDictionary dict) {
  final filter = cos.resolve(dict['Filter']);
  if (filter is CosName) return filter.value;
  if (filter is CosArray) {
    for (final f in filter.items) {
      final name = cos.resolve(f);
      if (name is CosName) return name.value;
    }
  }
  return null;
}

void _writeCos(_Writer w, CosObject object) {
  switch (object) {
    case CosNull():
      w.u8(_cNull);
    case CosBoolean(:final value):
      w.u8(_cBool);
      w.boolean(value);
    case CosInteger(:final value):
      w.u8(_cInt);
      w.i64(value);
    case CosReal(:final value):
      w.u8(_cReal);
      w.f64(value);
    case CosString(:final bytes, :final isHex):
      w.u8(_cString);
      w.bytes(bytes);
      w.boolean(isHex);
    case CosName(:final value):
      w.u8(_cName);
      w.str(value);
    case CosArray(:final items):
      w.u8(_cArray);
      w.u32(items.length);
      for (final it in items) {
        _writeCos(w, it);
      }
    case CosStream(:final dictionary, :final rawBytes):
      w.u8(_cStream);
      _writeCos(w, dictionary);
      w.bytes(rawBytes);
    case CosDictionary(:final entries):
      w.u8(_cDict);
      w.u32(entries.length);
      entries.forEach((k, v) {
        w.str(k);
        _writeCos(w, v);
      });
    case CosReference():
      // _inlineCos resolves every reference away; a stray one decodes to null.
      w.u8(_cNull);
  }
}

CosObject _readCos(_Reader r) {
  switch (r.u8()) {
    case _cNull:
      return CosNull.instance;
    case _cBool:
      return CosBoolean(r.boolean());
    case _cInt:
      return CosInteger(r.i64());
    case _cReal:
      return CosReal(r.f64());
    case _cString:
      final bytes = r.bytes();
      return CosString(bytes, isHex: r.boolean());
    case _cName:
      return CosName(r.str());
    case _cArray:
      final n = r.u32();
      return CosArray([for (var i = 0; i < n; i++) _readCos(r)]);
    case _cStream:
      final dict = _readCos(r) as CosDictionary;
      return CosStream(dict, r.bytes(allowLargeView: true));
    case _cDict:
      final n = r.u32();
      final entries = <String, CosObject>{};
      for (var i = 0; i < n; i++) {
        final key = r.str();
        entries[key] = _readCos(r);
      }
      return CosDictionary(entries);
    default:
      throw StateError('unknown COS tag');
  }
}

// --- low-level reader/writer ---

/// A [PdfDevice] that writes each command into one wire buffer the moment the
/// interpreter emits it, instead of building the page as [PdfRenderCommand]
/// objects only to serialize them afterwards.
///
/// Its buffer is byte-identical to `serializeCommands(compactStateScopes:
/// true, imagePlaceholders: true)` over what a [RecordingPdfDevice] would
/// have recorded from the same walk: it shares [_Writer] and [_writeCommand]
/// (so the paint dedup, glyph-outline ids and tiled-cell ids advance in the
/// same order) and the online [_ScopeCompactor]. Images are written in their
/// non-decoding form; a caller that wants decoded pixels re-serializes from
/// the transcript (see the render worker), since an image's decoded size
/// depends on every image of the page.
///
/// - [snapshot] is the buffer so far, its top-level count patched in - a
///   progressive partial is a prefix copy, never a re-serialize. Paths are
///   padded to 4 bytes from the start of the buffer, so a prefix keeps every
///   block aligned.
/// - [imageRequests] lists every image in [RecordingPdfDevice.imageRequests]
///   order (depth-first per tiled cell, once per occurrence).
/// - [takeTextCommands] hands back the top-level text and tiled-cell commands
///   - all `PdfRecordedText.capture` reads - recorded until it is called.
class PdfStreamingCommandWriter
    implements PdfDevice, PdfTiledCellSink, PdfTransparencyGroupDevice {
  /// [cos] resolves image references, exactly as [serializeCommands]'s `cos`.
  PdfStreamingCommandWriter({CosDocument? cos}) : _cos = cos {
    _w.u8(_formatVersion);
    _frames.add(_StreamFrame(_w._len));
    _w.u32(0);
  }

  final CosDocument? _cos;
  final _Writer _w = _Writer();

  /// The open command lists: the page, then any soft mask being drawn.
  final List<_StreamFrame> _frames = [];

  /// Every image drawn so far, in [RecordingPdfDevice.imageRequests] order.
  final List<PdfImageRequest> imageRequests = [];
  final ListedCells _listedCells = newListedCells();

  List<PdfRenderCommand>? _text = [];

  /// Top-level commands written so far.
  int get commandCount => _frames.first.count;

  /// Bytes written so far.
  int get length => _w._len;

  /// The top-level text and tiled-cell commands recorded so far; recording
  /// them stops here (the worker captures page text before annotations).
  List<PdfRenderCommand> takeTextCommands() {
    final text = _text ?? const <PdfRenderCommand>[];
    _text = null;
    return text;
  }

  /// A tight copy of the buffer so far with its top-level count patched: a
  /// complete, replayable command buffer. Scopes still pending are simply not
  /// in it yet. Only valid between operations: inside a soft mask the nested
  /// list's header is half-written, so that throws rather than return a
  /// corrupt buffer.
  Uint8List snapshot() {
    if (_frames.length != 1) {
      throw StateError('snapshot inside a soft mask');
    }
    final out = _w._buf.sublist(0, _w._len);
    // Big-endian, as [_Writer.u32].
    ByteData.sublistView(out).setUint32(_frames.first.countAt, commandCount);
    return out;
  }

  /// The last [snapshot]: the finished record. The writer is spent afterwards
  /// - its buffer is handed to the next record's writer, so nothing more may
  /// be drawn into it and [length] reads 0. [imageRequests] and
  /// [commandCount] stay valid. Use this, not [snapshot], for the buffer a
  /// record ends with; [snapshot] is for the partials before it.
  Uint8List finish() {
    final out = snapshot();
    _w._release();
    return out;
  }

  void _emit(PdfRenderCommand command) {
    _writeCommand(_w, command, _cos, imagePlaceholders: true, compact: true);
    _frames.last.count++;
  }

  void _flushScopes() {
    final frame = _frames.last;
    for (var n = frame.scopes.flush(); n > 0; n--) {
      _w.u8(_tSave);
      frame.count++;
    }
  }

  @override
  void save() => _frames.last.scopes.save();

  @override
  void restore() {
    final frame = _frames.last;
    if (!frame.scopes.restore()) return;
    _w.u8(_tRestore);
    frame.count++;
  }

  @override
  void fillPath(PdfPath path, PdfColor color, PdfFillRule rule, double alpha) {
    _w.u8(_tFillPath);
    _writePath(_w, path);
    _writeFillPaint(_w, color, rule, alpha);
    _frames.last.count++;
  }

  @override
  void fillPathGradient(
      PdfPath path, PdfFillRule rule, PdfGradient gradient, double alpha) {
    _w.u8(_tFillPathGradient);
    _writePath(_w, path);
    _w.u8(rule.index);
    _writeGradient(_w, gradient);
    _w.f64(alpha);
    _frames.last.count++;
  }

  @override
  void fillMesh(PdfMesh mesh, double alpha) {
    _w.u8(_tFillMesh);
    _writeMesh(_w, mesh);
    _w.f64(alpha);
    _frames.last.count++;
  }

  @override
  void strokePath(
      PdfPath path, PdfColor color, PdfStroke stroke, double alpha) {
    _w.u8(_tStrokePath);
    _writePath(_w, path);
    _writeStrokePaint(_w, color, stroke, alpha);
    _frames.last.count++;
  }

  @override
  void clipPath(PdfPath path, PdfFillRule rule) {
    _flushScopes();
    _w.u8(_tClipPath);
    _writePath(_w, path);
    _w.u8(rule.index);
    _frames.last.count++;
  }

  @override
  void drawText(PdfTextRun run) {
    _w.u8(_tDrawText);
    _writeTextRun(_w, run);
    _frames.last.count++;
    final text = _text;
    if (text != null && _frames.length == 1) text.add(PdfDrawTextCommand(run));
  }

  @override
  void drawImage(PdfImageRequest request) {
    imageRequests.add(request);
    _emit(PdfDrawImageCommand(request));
  }

  @override
  void setBlendMode(PdfBlendMode mode) {
    _w.u8(_tSetBlendMode);
    _w.u8(mode.index);
    _frames.last.count++;
  }

  @override
  void setOverprint(
      {required bool fill, required bool stroke, required int mode}) {
    _w.u8(_tSetOverprint);
    _w.boolean(fill);
    _w.boolean(stroke);
    _w.u8(mode);
    _frames.last.count++;
  }

  @override
  void beginGroup(double alpha, {bool knockout = false}) {
    _flushScopes();
    _w.u8(_tBeginGroup);
    _w.f64(alpha);
    _w.boolean(knockout);
    _w.boolean(false);
    _w.boolean(false);
    _w.boolean(false);
    _frames.last.count++;
  }

  @override
  void beginTransparencyGroup(
    double alpha, {
    required bool knockout,
    required bool isolated,
    PdfRect? bounds,
    PdfColor? backdropColor,
  }) {
    _flushScopes();
    _w.u8(_tBeginGroup);
    _w.f64(alpha);
    _w.boolean(knockout);
    _w.boolean(isolated);
    _w.boolean(bounds != null);
    if (bounds != null) _writeRect(_w, bounds);
    _w.boolean(backdropColor != null);
    if (backdropColor != null) _writeColor(_w, backdropColor);
    _frames.last.count++;
  }

  @override
  void endGroup() {
    _w.u8(_tEndGroup);
    _frames.last.count++;
  }

  @override
  void beginSoftMasked() {
    _flushScopes();
    _w.u8(_tBeginSoftMasked);
    _frames.last.count++;
  }

  @override
  void endSoftMasked({
    required bool luminosity,
    required PdfRect backdrop,
    required void Function() drawMask,
    double backdropLuminance = 0,
    double transferScale = 1,
    double transferOffset = 0,
  }) {
    // The record [_writeCommand] writes for a PdfEndSoftMaskedCommand, with
    // its nested list streamed by the mask's own walk into a fresh frame and
    // the count patched once it returns.
    _writeEndSoftMaskedHeader(_w, luminosity, backdrop, backdropLuminance,
        transferScale, transferOffset);
    final frame = _StreamFrame(_w._len);
    _w.u32(0);
    _frames.add(frame);
    try {
      drawMask();
    } finally {
      _frames.removeLast();
      _w._view.setUint32(frame.countAt, frame.count);
      _frames.last.count++;
    }
  }

  @override
  void drawTiledCell(PdfDrawTiledCellCommand command) {
    _flushScopes();
    // As [RecordingPdfDevice.drawTiledCell]: the cell's images, depth-first,
    // the first time the cell is stamped.
    addStampedCellImageRequests(command, imageRequests, _listedCells);
    _emit(command);
    if (_frames.length == 1) _text?.add(command);
  }
}

/// One command list [PdfStreamingCommandWriter] is writing: where its count
/// goes, how many commands it has, and its own scope compaction.
final class _StreamFrame {
  _StreamFrame(this.countAt);
  final int countAt;
  int count = 0;
  final _ScopeCompactor scopes = _ScopeCompactor();
}

class _Writer {
  // A graphics-rich (CAD) page serializes to many MB of mostly path geometry -
  // millions of scalar writes. The old BytesBuilder approach allocated a fresh
  // ByteData and a Uint8List view per scalar (and a `_b.add` per call), which
  // dominated the serialize cost. Instead grow one backing buffer and write
  // scalars straight into a [ByteData] view of it at a running offset - no
  // per-value allocation. Integers are big-endian (ByteData's default) and
  // float64 values little-endian - the host order everywhere this runs, so
  // they skip ByteData's byte swap; path coordinates go through [_floats]
  // instead (see [_writePath]).
  // Each writer used to start a fresh 64 KB buffer and double it as the record
  // grew - for a drawing, megabytes allocated, zeroed and copied per page, and
  // all of it garbage the moment the record was copied out. A finished writer
  // now leaves its buffer for the next one ([_release]), which is how every
  // record after the first is written without growing anything: a third off
  // encoding a CAD page.
  Uint8List _buf = _takeSpare();

  /// The buffer the last finished writer left behind, if any. One per
  /// isolate; a writer that starts while another is open (a streaming record
  /// held across awaits) simply allocates its own.
  static Uint8List? _spare;

  /// The largest buffer worth keeping between records. A page that needs
  /// more than this is rare enough to pay for its own growth, and a spare
  /// this size is small beside the caches it sits next to.
  static const _maxSpareBytes = 4 << 20;

  /// Nothing is kept under dart2js: a browser allocates a typed array's
  /// storage lazily, so there was little to save, and it measured as a wash
  /// (CAD pages a few percent faster, a Type3 page a few slower). The web
  /// build therefore allocates exactly as it always has.
  static const bool _keepsSpare = !identical(0, 0.0);

  static Uint8List _takeSpare() {
    final spare = _spare;
    if (spare == null) return Uint8List(1 << 16);
    _spare = null;
    return spare;
  }

  /// Hands the buffer on to the next writer and leaves this one empty, so a
  /// stray write after the record was taken can never land in bytes another
  /// writer now owns. Nothing reads a reused buffer's old contents: every
  /// byte below `_len` is written before it is copied out, path padding
  /// included ([_writePath]).
  void _release() {
    final buf = _buf;
    if (_keepsSpare &&
        buf.length <= _maxSpareBytes &&
        buf.length >= (_spare?.length ?? 0)) {
      _spare = buf;
    }
    _buf = Uint8List(0);
    _view = ByteData.view(_buf.buffer);
    _floats = _buf.buffer.asFloat32List();
    _len = 0;
  }

  late ByteData _view = ByteData.view(_buf.buffer);

  /// The same backing buffer as float32 words, for path coordinate blocks.
  /// [_buf] starts its own buffer and only ever grows by doubling from 64 KB,
  /// so the view always covers it exactly.
  late Float32List _floats = _buf.buffer.asFloat32List();
  int _len = 0;

  /// The paint the last fill or stroke wrote ([_writeFillPaint]). The alpha
  /// starts as NaN, which matches nothing, so the first one is always sent.
  PdfColor? _paintColor;
  PdfStroke? _paintStroke;
  double _paintAlpha = double.nan;

  /// Glyph outlines already written, so a repeated glyph costs an index
  /// instead of its geometry ([_writeGlyphOutline]). Keyed by object
  /// identity - [PdfPath] does not override `==`, and the font engine hands
  /// the same instance back for every placement of a glyph, so identity
  /// catches essentially all of the repetition with no hashing of geometry.
  final Map<PdfPath, int> _outlineIds = {};

  /// Tiled-cell command lists already written, by identity
  /// ([_writeTiledCellReference]).
  final Map<List<PdfRenderCommand>, int> _cellIds =
      Map<List<PdfRenderCommand>, int>.identity();

  void _ensure(int extra) {
    final need = _len + extra;
    if (need <= _buf.length) return;
    // A released writer's buffer is empty; start it over at the usual size.
    var cap = _buf.isEmpty ? 1 << 16 : _buf.length * 2;
    while (cap < need) {
      cap *= 2;
    }
    final grown = Uint8List(cap)..setRange(0, _len, _buf);
    _buf = grown;
    _view = ByteData.view(grown.buffer);
    _floats = grown.buffer.asFloat32List();
  }

  void u8(int v) {
    _ensure(1);
    _buf[_len++] = v & 0xff;
  }

  void u32(int v) {
    _ensure(4);
    _view.setUint32(_len, v);
    _len += 4;
  }

  // ByteData's 64-bit int accessors throw on the web (JS has no 64-bit int),
  // and this codec crosses the isolate/Web-Worker boundary, so encode the value
  // as a float64 instead - exact for |v| <= 2^53, which covers every PDF
  // integer we serialize (on the web a Dart int is already capped at 2^53).
  void i64(int v) {
    _ensure(8);
    _view.setFloat64(_len, v.toDouble(), Endian.little);
    _len += 8;
  }

  /// A length-prefixed raw byte run (image stream bytes, COS string bytes).
  void bytes(Uint8List xs) {
    u32(xs.length);
    _ensure(xs.length);
    _buf.setRange(_len, _len + xs.length, xs);
    _len += xs.length;
  }

  void f64(double v) {
    _ensure(8);
    _view.setFloat64(_len, v, Endian.little);
    _len += 8;
  }

  void boolean(bool v) => u8(v ? 1 : 0);

  void str(String s) {
    // ASCII - a glyph's own text, a font name, most of a Latin run - is its
    // own UTF-8: copy the code units straight in. A text run writes one of
    // these per glyph, and going through the encoder allocated two lists for
    // each. The first unit that needs encoding abandons the attempt.
    final n = s.length;
    _ensure(4 + n);
    final start = _len + 4;
    var i = 0;
    for (; i < n; i++) {
      final unit = s.codeUnitAt(i);
      if (unit >= 0x80) break;
      _buf[start + i] = unit;
    }
    if (i == n) {
      _view.setUint32(_len, n);
      _len = start + n;
      return;
    }
    final encoded = utf8.encode(s);
    u32(encoded.length);
    _ensure(encoded.length);
    _buf.setRange(_len, _len + encoded.length, encoded);
    _len += encoded.length;
  }

  void strOpt(String? s) {
    if (s == null) {
      boolean(false);
    } else {
      boolean(true);
      str(s);
    }
  }

  static final bool _isLittleEndian = Endian.host == Endian.little;

  void f64List(List<double> xs) {
    final n = xs.length;
    u32(n);
    if (n == 0) return;
    final byteLen = n * 8;
    _ensure(byteLen);
    if (xs is Float64List) {
      if (_isLittleEndian && n >= 4) {
        _buf.setRange(
          _len,
          _len + byteLen,
          xs.buffer.asUint8List(xs.offsetInBytes, byteLen),
        );
        _len += byteLen;
        return;
      }
      // Indexed: a for-in over a typed list boxes every element it yields on
      // the VM - and per-character offsets and tiled-cell origins arrive as
      // Float64List.
      for (var i = 0; i < n; i++) {
        _view.setFloat64(_len, xs[i], Endian.little);
        _len += 8;
      }
      return;
    }
    for (var i = 0; i < n; i++) {
      _view.setFloat64(_len, xs[i], Endian.little);
      _len += 8;
    }
  }

  void i32List(List<int> xs) {
    u32(xs.length);
    _ensure(xs.length * 4);
    for (final x in xs) {
      _view.setInt32(_len, x);
      _len += 4;
    }
  }

  /// The written bytes as a tight copy (the backing buffer is over-allocated by
  /// up to 2x and would otherwise pin that slack across the isolate transfer).
  /// The writer is spent afterwards: its buffer goes to the next one.
  Uint8List takeBytes() {
    final out = _buf.sublist(0, _len);
    _release();
    return out;
  }
}

class _Reader {
  _Reader(this._bytes)
      : _data = ByteData.sublistView(_bytes),
        _floats = _bytes.offsetInBytes & 3 == 0
            ? _bytes.buffer
                .asFloat32List(_bytes.offsetInBytes, _bytes.lengthInBytes >> 2)
            : null;

  final Uint8List _bytes;
  final ByteData _data;

  /// The whole buffer as float32 words - one view per buffer, never one per
  /// path - that path coordinate blocks copy out of ([_readPath]). Null when
  /// the buffer does not start 4-byte aligned in its backing store (a view
  /// into a larger buffer); coordinates then read through [_data].
  final Float32List? _floats;
  int _o = 0;

  /// The paint the last fill or stroke carried ([_readPaintColor]).
  PdfColor? _paintColor;
  PdfStroke? _paintStroke;
  double _paintAlpha = double.nan;

  /// Glyph outlines seen so far, indexed as the writer numbered them
  /// ([_readGlyphOutline]). Repeated glyphs share one [PdfPath] instance -
  /// which is also how they arrive from the font engine before serialization,
  /// so the replayed commands hold no more copies than a local render.
  final List<PdfPath> _outlines = [];

  /// Tiled-cell command lists seen so far, indexed as the writer numbered
  /// them ([_readTiledCell]). Every stamp of a cell shares the one list, as it
  /// did in the recording.
  final List<List<PdfRenderCommand>> _cells = [];

  int u8() => _bytes[_o++];

  int u32() {
    final v = _data.getUint32(_o);
    _o += 4;
    return v;
  }

  int i32() {
    final v = _data.getInt32(_o);
    _o += 4;
    return v;
  }

  int i64() {
    final v = _data.getFloat64(_o, Endian.little); // see [_Writer.i64]
    _o += 8;
    return v.toInt();
  }

  /// Reads a length-prefixed raw byte run. Small values are copied so a tiny
  /// COS string cannot pin a multi-megabyte transferred command buffer. Large
  /// image streams/pixel planes may instead keep a zero-copy view: those bytes
  /// dominate the buffer and are retained by the command list anyway, so
  /// copying them only adds UI-thread latency and a second large allocation.
  Uint8List bytes({bool allowLargeView = false}) {
    final n = u32();
    final start = _o;
    final end = start + n;
    _o = end;
    return allowLargeView && n >= (1 << 20)
        ? Uint8List.sublistView(_bytes, start, end)
        : _bytes.sublist(start, end);
  }

  double f64() {
    final v = _data.getFloat64(_o, Endian.little);
    _o += 8;
    return v;
  }

  bool boolean() => u8() == 1;

  String str() {
    final n = u32();
    if (n == 0) return '';
    final start = _o;
    final end = start + n;
    _o = end;
    final bytes = _bytes;
    var ascii = true;
    for (var i = start; i < end; i++) {
      if (bytes[i] >= 0x80) {
        ascii = false;
        break;
      }
    }
    if (ascii) return String.fromCharCodes(bytes, start, end);
    return utf8.decode(Uint8List.sublistView(bytes, start, end));
  }

  /// [strOpt] for a glyph's own text ([PdfGlyphPlacement.text]), which is
  /// nearly always one ASCII byte and is read once per glyph: that case needs
  /// no decoder, no view to hand it, and on the VM no string allocated.
  /// Anything else is [str]'s.
  String? glyphText() {
    if (!boolean()) return null;
    if (_data.getUint32(_o) == 1) {
      final byte = _bytes[_o + 4];
      if (byte < 0x80) {
        _o += 5;
        return String.fromCharCode(byte);
      }
    }
    return str();
  }

  String? strOpt() => boolean() ? str() : null;

  List<double> f64List() {
    final n = u32();
    return <double>[for (var i = 0; i < n; i++) f64()];
  }

  /// [_Writer.f64List]'s layout read into an unboxed list.
  Float64List f64Array() => f64s(u32());

  static final bool _isLittleEndian = Endian.host == Endian.little;

  /// [n] float64 values, unboxed - [f64List] boxes each one on the VM.
  Float64List f64s(int n) {
    final out = Float64List(n);
    if (n == 0) return out;
    final byteLen = n * 8;
    if (_isLittleEndian && n >= 4) {
      out.buffer.asUint8List(0, byteLen).setRange(0, byteLen, _bytes, _o);
      _o += byteLen;
      return out;
    }
    for (var i = 0; i < n; i++) {
      out[i] = _data.getFloat64(_o, Endian.little);
      _o += 8;
    }
    return out;
  }

  List<int> i32List() {
    final n = u32();
    return <int>[for (var i = 0; i < n; i++) i32()];
  }
}
