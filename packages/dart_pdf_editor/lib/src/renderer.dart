import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show internal;
import 'package:flutter/painting.dart';
import 'package:pdf_cos/pdf_cos.dart' show CosInteger;
import 'package:pdf_document/pdf_document.dart';
import 'package:pdf_graphics/pdf_graphics.dart';

import 'annotation_display_filter.dart';
import 'canvas_device.dart';
import 'image_decoder.dart';
import 'page_geometry.dart';
import 'render_worker.dart';
import 'strips/strip_device.dart';
import 'ui_pause.dart';

/// Which device family [PdfPageRenderer.renderImageWithPlan] paints with.
enum PdfRenderDeviceMode {
  /// The stock [CanvasPdfDevice] pipeline (default).
  canvas,

  /// Experimental sparse-strip shader device ([StripPdfDevice]): solid
  /// fills/strokes/outline text batch into drawVertices+FragmentShader
  /// draws, everything else falls back to the canvas device. Only the
  /// pixelRatio-aware bitmap path honors this; picture paths stay canvas.
  strips,
}

/// The resolution and physical pixel size a page raster is baked at.
///
/// A page displayed [layoutWidth] logical pixels wide on a display of
/// [devicePixelRatio] needs `layoutWidth / pageWidth * devicePixelRatio`
/// device pixels per PDF point, times the live zoom [scale]. Two caps bound
/// what that can ask for; past them the deep-zoom detail patch takes over for
/// the visible region rather than the base raster growing without limit.
///
/// This lives here - rather than inside the page widget that reads it every
/// render - because the idle full-raster warm ([PdfPagePreviewCache
/// .warmFullRaster]) has to bake a raster at *exactly* the geometry the page
/// widget will later ask the cache for. Two copies of this arithmetic that
/// disagree by one pixel turn every warmed page into a cache miss, so both
/// sides compute it here.
class PdfPageRasterGeometry {
  PdfPageRasterGeometry._();

  /// Pixel ceiling for one whole-page raster (~4.2M px, 16 MiB RGBA).
  ///
  /// This matches [PdfPageRasterCachePolicy]'s default per-entry budget. Once
  /// a view asks for more resolution, the whole-page image remains a bounded
  /// backing layer and [PdfPageView]'s visible-region detail path supplies the
  /// sharp pixels. A larger base would be expensive to raster, rejected by the
  /// default cache, and mostly outside the viewport.
  static const maxPixels = 1 << 22;

  /// Pixel ceiling for one visible-region detail raster (~16.7M px).
  ///
  /// Detail is already cropped to the viewport and its panning guard band, so
  /// this larger transient allowance preserves sharpness without paying for a
  /// whole page at the same density.
  static const maxDetailPixels = 1 << 24;

  /// Per-side pixel ceiling for one page raster.
  static const maxDimension = 8192.0;

  /// The uncapped resolution, in device pixels per PDF point.
  static double desiredRatio({
    required Size pageSize,
    required double layoutWidth,
    required double devicePixelRatio,
    double scale = 1.0,
  }) {
    final width = math.max(1.0, pageSize.width);
    // pages display fit-width, so the raster must match the on-screen width -
    // a 612pt page across a wide window needs far more pixels than its
    // nominal point size
    final fitWidth = (layoutWidth <= 0 ? width : layoutWidth) / width;
    return math.max(fitWidth * devicePixelRatio * scale, 0.05);
  }

  /// [desiredRatio] bounded by [maxPixels] and [maxDimension].
  static double effectiveRatio({
    required Size pageSize,
    required double layoutWidth,
    required double devicePixelRatio,
    double scale = 1.0,
  }) {
    final width = math.max(1.0, pageSize.width);
    final height = math.max(1.0, pageSize.height);
    var ratio = desiredRatio(
      pageSize: pageSize,
      layoutWidth: layoutWidth,
      devicePixelRatio: devicePixelRatio,
      scale: scale,
    );
    ratio = math.min(ratio, math.sqrt(maxPixels / (width * height)));
    ratio = math.min(ratio, maxDimension / math.max(width, height));
    return math.max(ratio, 0.05);
  }

  /// The physical raster size [PdfPageRenderer.rasterize] produces for a page
  /// of [pageSize] at [pixelRatio] - the same rounding and clamp, so a cache
  /// lookup keyed on these dimensions matches the image that lands.
  static (int width, int height) dimensions(Size pageSize, double pixelRatio) =>
      (
        (pageSize.width * pixelRatio).ceil().clamp(1, 1 << 14),
        (pageSize.height * pixelRatio).ceil().clamp(1, 1 << 14),
      );
}

/// Immutable display inputs for rendering a page.
///
/// The same trio travels through the viewer, thumbnails, color sampler,
/// previews, and export paths. Grouping it keeps those paths from growing
/// parallel parameter lists as rendering options expand.
class PdfPageRenderPlan {
  const PdfPageRenderPlan({
    this.pageColor = const Color(0xFFFFFFFF),
    this.annotations = true,
    this.hiddenAnnotationSubtypes = const {},
    this.rotation,
    this.paper = true,
  });

  /// The paper color painted behind page contents.
  final Color pageColor;

  /// Whether the paper is painted at all. False leaves the picture
  /// transparent wherever the content does not draw, so it can be composited
  /// over something else - a page fragment floating above the live page.
  /// [pageColor] is then unused.
  final bool paper;

  /// Whether page annotations are included in the render.
  final bool annotations;

  /// Annotation /Subtype names left out of the render even while
  /// [annotations] is true (e.g. `{'Link'}`). Display-only, like
  /// [annotations]; the document is untouched.
  final Set<String> hiddenAnnotationSubtypes;

  /// Display rotation override. Null uses the page's own /Rotate.
  final int? rotation;

  Size pageSize(PdfPage page) =>
      PdfPageRenderer.pageSize(page, rotation: rotation);

  @override
  bool operator ==(Object other) =>
      other is PdfPageRenderPlan &&
      pageColor == other.pageColor &&
      annotations == other.annotations &&
      sameHiddenAnnotationSubtypes(
          hiddenAnnotationSubtypes, other.hiddenAnnotationSubtypes) &&
      rotation == other.rotation &&
      paper == other.paper;

  @override
  int get hashCode => Object.hash(pageColor.toARGB32(), annotations,
      hiddenAnnotationSubtypesHash(hiddenAnnotationSubtypes), rotation, paper);
}

/// Rasterizes PDF pages.
///
/// Two passes: first an [ImageCollector] walk finds image XObjects so they
/// can be decoded asynchronously, then the page is painted synchronously
/// onto a recorded canvas.
class PdfPageRenderer {
  PdfPageRenderer._();

  /// Renders [page] into a picture at 1 unit = 1 PDF point, cropped to the
  /// page's crop box and rotated per /Rotate.
  ///
  /// [pageColor] is the paper: the fill painted under the page content.
  /// PDF pages have no background of their own - white is only the
  /// convention - so any opaque color works (a viewer-level setting; the
  /// document is untouched).
  ///
  /// [annotations] false leaves the page's annotations (highlights, ink,
  /// stamps, form fields...) out of the render - the clean underlying
  /// page. Display-only, like [pageColor]; the document is untouched.
  ///
  /// [hiddenAnnotationSubtypes] leaves out every annotation of those
  /// /Subtypes (the viewer's display filter, e.g. `{'Link'}`).
  ///
  /// [skipAnnotation] omits the annotations it matches while keeping the
  /// rest - the "lift" model behind a live drag/resize preview, so the
  /// page reads as the artwork minus the one being edited. It combines with
  /// [hiddenAnnotationSubtypes]: an annotation either one matches is left
  /// out.
  static Future<ui.Picture> renderPicture(PdfPage page,
      {Color pageColor = const Color(0xFFFFFFFF),
      bool annotations = true,
      Set<String> hiddenAnnotationSubtypes = const {},
      bool Function(PdfAnnotation)? skipAnnotation,
      int? rotation,
      double? devicePixelRatio}) async {
    return renderPictureWithPlan(
      page,
      PdfPageRenderPlan(
        pageColor: pageColor,
        annotations: annotations,
        hiddenAnnotationSubtypes: hiddenAnnotationSubtypes,
        rotation: rotation,
      ),
      skipAnnotation: skipAnnotation,
      devicePixelRatio: devicePixelRatio,
    );
  }

  /// Operators between checks of the clock in a paced render.
  static const int _pacedCheckInterval = 32;

  /// Renders [page] using a pre-computed display [plan].
  ///
  /// [maxImagePixelRatio] (screen px per page point) caps each image decode to
  /// display resolution; see [decodeImages]. Callers that know the final raster
  /// scale (e.g. [renderImageWithPlan]) pass it so a giant raster underlay is
  /// not decoded at full native resolution.
  /// [operations] renders those operations in place of the page's own
  /// content stream - the page still supplies resources, boxes and
  /// annotations. Callers pass a filtered list to paint a subset of the page
  /// (see `PdfPageElements.operationsRetaining`); null parses the page.
  ///
  /// With [pacedUntil] the walk pauses for frames and input instead of holding
  /// the UI thread for a dense page's whole interpretation, and throws
  /// [PdfCancelledException] once the token is cancelled.
  static Future<ui.Picture> renderPictureWithPlan(
      PdfPage page, PdfPageRenderPlan plan,
      {bool Function(PdfAnnotation)? skipAnnotation,
      double? maxImagePixelRatio,
      double? devicePixelRatio,
      List<ContentOperation>? operations,
      PdfCancellationToken? pacedUntil}) async {
    final cos = page.document.cos;
    final pause = pacedUntil == null ? null : PdfUiPause().call;

    // Parsing the content stream (and decompressing it) dominates rendering on
    // graphics-rich pages, and the page is interpreted twice here - once to
    // discover images to decode, once to paint. Parse it once and feed both.
    final pageOps =
        operations ?? ContentStreamParser.parse(page.contentBytes());

    // Discover the images to decode with a scan-only interpretation: it walks
    // the same content (so it sees every image - including those drawn by
    // Type3 glyphs and tiling patterns) but skips the path/text/colour/shading
    // build work, so the collect walk is a fraction of the paint walk.
    final collector = ImageCollector();
    final collecting = PdfInterpreter(
        cos: cos,
        device: collector,
        scanImagesOnly: true,
        cancellation: pacedUntil);
    if (pause == null) {
      collecting.drawPageOperations(page, pageOps);
    } else {
      await collecting.drawPageOperationsAsync(page, pageOps,
          yieldInterval: _pacedCheckInterval, pause: pause);
    }
    if (plan.annotations) {
      collecting.drawAnnotations(page,
          skip: skipAnnotation, skipSubtypes: plan.hiddenAnnotationSubtypes);
    }
    final images = await decodeImages(cos, collector.streams,
        cache: PdfImageCache.instance, maxImagePixelRatio: maxImagePixelRatio);

    final box = page.cropBox;
    final size = plan.pageSize(page);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);

    if (plan.paper) _paintBackground(canvas, size, plan.pageColor);
    _applyPageTransform(canvas, page, size, box, rotation: plan.rotation);

    final painting = PdfInterpreter(
        cos: cos,
        cancellation: pacedUntil,
        device: ClipCompactingPdfDevice.wrap(
            CanvasPdfDevice(
              canvas,
              images: images,
              pixelRatio: devicePixelRatio ?? 1,
              fixedScale: devicePixelRatio != null,
            ),
            cropBox: box));
    try {
      if (pause == null) {
        painting.drawPageOperations(page, pageOps);
      } else {
        await painting.drawPageOperationsAsync(page, pageOps,
            yieldInterval: _pacedCheckInterval, pause: pause);
      }
      if (plan.annotations) {
        painting.drawAnnotations(page,
            skip: skipAnnotation, skipSubtypes: plan.hiddenAnnotationSubtypes);
      }
    } on PdfCancelledException {
      recorder.endRecording().dispose();
      for (final image in images.values) {
        disposePdfDecodedImage(image);
      }
      rethrow;
    }
    final picture = recorder.endRecording();
    // The picture retains its own reference to every drawn image, so the
    // decode handles (clones from the cache, or fresh decodes) can be freed
    // now - the cache keeps the masters for the next render.
    for (final image in images.values) {
      disposePdfDecodedImage(image);
    }
    return picture;
  }

  /// Renders [page] like [renderPicture] but by first recording the page's
  /// interpreter callbacks into a portable [PdfRenderCommand] buffer (a
  /// [RecordingPdfDevice]) and then replaying that buffer onto the canvas via
  /// the unchanged [CanvasPdfDevice].
  ///
  /// The result is pixel-identical to [renderPicture] - the same canvas calls
  /// happen in the same order - but the interpretation (the dominant cost: the
  /// content-stream parse and walk) is now decoupled from the painting. This
  /// is the seam the background-isolate work splits across: the recording half
  /// is pure Dart and `dart:ui`-free, so it can move to a worker isolate, with
  /// only this replay (cheap) and image decoding staying on the UI thread.
  ///
  /// For now both halves run on the calling isolate; this method exists so the
  /// record/replay split can be exercised and proven equivalent before any
  /// isolate machinery is introduced.
  static Future<ui.Picture> renderPictureRecorded(PdfPage page,
      {Color pageColor = const Color(0xFFFFFFFF),
      bool annotations = true,
      Set<String> hiddenAnnotationSubtypes = const {},
      bool Function(PdfAnnotation)? skipAnnotation,
      int? rotation,
      double? devicePixelRatio}) async {
    return renderPictureRecordedWithPlan(
      page,
      PdfPageRenderPlan(
        pageColor: pageColor,
        annotations: annotations,
        hiddenAnnotationSubtypes: hiddenAnnotationSubtypes,
        rotation: rotation,
      ),
      skipAnnotation: skipAnnotation,
      devicePixelRatio: devicePixelRatio,
    );
  }

  /// Renders [page] through the record/replay path using [plan].
  ///
  /// [maxImagePixelRatio] caps each image decode to display resolution, as in
  /// [renderPictureWithPlan].
  static Future<ui.Picture> renderPictureRecordedWithPlan(
      PdfPage page, PdfPageRenderPlan plan,
      {bool Function(PdfAnnotation)? skipAnnotation,
      double? maxImagePixelRatio,
      double? devicePixelRatio,
      double imageDecodeHeadroom = 2}) async {
    final cos = page.document.cos;

    // Record the page into a flat command buffer. This single walk also
    // discovers every image (the recording device's drawImage calls), so the
    // separate scan-only collect pass [renderPicture] runs is unnecessary here.
    final recorder = RecordingPdfDevice();
    final recording = PdfInterpreter(
        cos: cos,
        device: ClipCompactingPdfDevice.wrap(recorder, cropBox: page.cropBox))
      ..drawPageContent(page, page.contentBytes());
    if (plan.annotations) {
      recording.drawAnnotations(page,
          skip: skipAnnotation, skipSubtypes: plan.hiddenAnnotationSubtypes);
    }

    final images = await decodeImages(cos, recorder.imageRequests,
        cache: PdfImageCache.instance,
        maxImagePixelRatio: maxImagePixelRatio,
        imageDecodeHeadroom: imageDecodeHeadroom);

    final box = page.cropBox;
    final size = plan.pageSize(page);
    final uiRecorder = ui.PictureRecorder();
    final canvas = Canvas(uiRecorder);

    _paintBackground(canvas, size, plan.pageColor);
    _applyPageTransform(canvas, page, size, box, rotation: plan.rotation);

    replayCommands(
      recorder.commands,
      CanvasPdfDevice(
        canvas,
        images: images,
        pixelRatio: devicePixelRatio ?? 1,
        fixedScale: devicePixelRatio != null,
      ),
    );
    final picture = uiRecorder.endRecording();
    for (final image in images.values) {
      disposePdfDecodedImage(image);
    }
    return picture;
  }

  /// Builds a page picture from an already-recorded [commands] buffer -
  /// the replay half of an off-thread render. The interpreter walk that
  /// produced [commands] happened elsewhere (a [PdfRenderWorker]'s isolate),
  /// so this is just the cheap canvas replay plus the paper/transform setup,
  /// pixel-identical to [renderPictureRecorded].
  ///
  /// The only UI-thread work besides the replay is decoding any images the
  /// buffer carries (image XObjects serialize as self-contained streams; see
  /// [serializeCommands]). Those decodes are shared through [PdfImageCache] like
  /// every other render path - the reconstructed streams key by content, so a
  /// page redrawn while scrolling reuses its decoded pixels instead of re-
  /// running the codec. An image-free buffer decodes nothing.
  ///
  /// [includeImages] false skips image decoding entirely and replays with an
  /// empty image map, so the device draws the page's vector/text and skips
  /// every image. This is the fast first pass of progressive rendering: a heavy
  /// raster underlay can take many seconds to decode, so the page paints its
  /// linework immediately and the images drop in on a later full pass.
  ///
  /// [maxImagePixelRatio] caps those decodes to the resolution the picture is
  /// about to be rasterized at, exactly as in [pictureFromCommandsWithPlan].
  /// Pass it whenever the buffer may carry un-decoded images (the worker's
  /// codec declined them) and the target is smaller than the page: without it
  /// a 256px thumbnail decodes a declined image at its native size, on the
  /// platform thread (#603).
  static Future<ui.Picture> pictureFromCommands(
      PdfPage page, List<PdfRenderCommand> commands,
      {Color pageColor = const Color(0xFFFFFFFF),
      int? rotation,
      bool includeImages = true,
      double? maxImagePixelRatio,
      double? devicePixelRatio}) async {
    return pictureFromCommandsWithPlan(
      page,
      commands,
      PdfPageRenderPlan(pageColor: pageColor, rotation: rotation),
      includeImages: includeImages,
      maxImagePixelRatio: maxImagePixelRatio,
      devicePixelRatio: devicePixelRatio,
    );
  }

  /// Replays recorded [commands] for [page] using [plan].
  ///
  /// [maxImagePixelRatio] caps any images the buffer carries un-decoded to
  /// display resolution ([decodeImages]) - the JPEGs a render worker shipped
  /// without decoding, which would otherwise decode at native size here.
  static Future<ui.Picture> pictureFromCommandsWithPlan(
      PdfPage page, List<PdfRenderCommand> commands, PdfPageRenderPlan plan,
      {bool includeImages = true,
      double? maxImagePixelRatio,
      double? devicePixelRatio}) async {
    final requests = <PdfImageRequest>[];
    if (includeImages) {
      collectImageRequests(commands, requests, distinctCells: true);
    }
    final Map<Object, ui.Image> images = requests.isEmpty
        ? const <Object, ui.Image>{}
        : await decodeImages(page.document.cos, requests,
            cache: PdfImageCache.instance,
            maxImagePixelRatio: maxImagePixelRatio,
            imageDecodeHeadroom: 1);

    final box = page.cropBox;
    final size = plan.pageSize(page);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    _paintBackground(canvas, size, plan.pageColor);
    _applyPageTransform(canvas, page, size, box, rotation: plan.rotation);
    replayCommands(
      commands,
      CanvasPdfDevice(
        canvas,
        images: images,
        pixelRatio: devicePixelRatio ?? 1,
        fixedScale: devicePixelRatio != null,
      ),
    );
    final picture = recorder.endRecording();
    for (final image in images.values) {
      disposePdfDecodedImage(image);
    }
    return picture;
  }

  /// Counts the decoded images a worker [commands] buffer carries and their
  /// total pixels (recursing soft-mask groups). The deciding diagnostic for why
  /// a raster-heavy page is slow: one oversized image escaping the resolution
  /// cap looks very different from many tiles each capped but summing large.
  /// Images shipped un-decoded (the platform-codec path) don't count.
  static (int count, int pixels) decodedImageStats(
      List<PdfRenderCommand> commands) {
    final requests = <PdfImageRequest>[];
    collectImageRequests(commands, requests);
    var count = 0;
    var pixels = 0;
    for (final request in requests) {
      final decoded = request.decoded;
      if (decoded != null) {
        count++;
        pixels += decoded.width * decoded.height;
      }
    }
    return (count, pixels);
  }

  /// Whether [commands] draws any image at all (decoded or not, including
  /// inside soft-mask groups) - the cue the progressive vector-first pass uses
  /// to decide whether a slower full (image-decoding) pass needs to follow it.
  static bool hasImageDraws(List<PdfRenderCommand> commands) {
    final requests = <PdfImageRequest>[];
    collectImageRequests(commands, requests);
    return requests.isNotEmpty;
  }

  /// Total pixels the image draws in [commands] will decode and upload -
  /// the honest cost of replaying this buffer, as opposed to merely whether
  /// it contains an image at all ([hasImageDraws]).
  ///
  /// Prefers the pixels the worker already decoded; falls back to the source
  /// image's declared /Width x /Height for a draw that will decode locally.
  /// Returns -1 when any image declines to say how big it is, so a caller
  /// weighing a budget cannot mistake "unknown" for "small".
  static int imageDrawPixels(List<PdfRenderCommand> commands) {
    final requests = <PdfImageRequest>[];
    collectImageRequests(commands, requests);
    var pixels = 0;
    for (final request in requests) {
      final decoded = request.decoded;
      if (decoded != null) {
        pixels += decoded.width * decoded.height;
        continue;
      }
      final width =
          request.decodedWidth ?? _declaredExtent(request, 'Width', 'W');
      final height =
          request.decodedHeight ?? _declaredExtent(request, 'Height', 'H');
      if (width == null || height == null) return -1;
      pixels += width * height;
    }
    return pixels;
  }

  /// An image's declared extent, by its full key or the abbreviation an
  /// inline image (BI ... ID) uses for the same entry.
  static int? _declaredExtent(
      PdfImageRequest request, String key, String abbreviation) {
    final dict = request.stream.dictionary;
    final value = dict[key] ?? dict[abbreviation];
    return value is CosInteger ? value.value : null;
  }

  /// Decodes the image payloads in a retained command buffer into the shared
  /// image cache without replaying or rasterizing the page.
  ///
  /// This is the cheap UI-side half of speculative nearby-page warming: the
  /// worker can parse and decode off-thread, then the platform image handles
  /// are admitted while the current page is already stable. A later visible
  /// render receives cache clones and only pays command replay. Every temporary
  /// handle is released here; [PdfImageCache] retains its bounded masters.
  static Future<void> predecodeCommandImages(
    PdfPage page,
    List<PdfRenderCommand> commands, {
    double? maxImagePixelRatio,
  }) async {
    final requests = <PdfImageRequest>[];
    collectImageRequests(commands, requests, distinctCells: true);
    if (requests.isEmpty) return;
    final images = await decodeImages(
      page.document.cos,
      requests,
      cache: PdfImageCache.instance,
      maxImagePixelRatio: maxImagePixelRatio,
      imageDecodeHeadroom: 1,
    );
    for (final image in images.values) {
      disposePdfDecodedImage(image);
    }
  }

  /// Gathers every image draw request in [commands], descending into soft-mask
  /// groups and retained tiling cells, in replay order.
  ///
  /// By default a cell's images are listed once per stamp, which is what the
  /// callers that price a buffer's image draws count. [distinctCells] lists
  /// each cell list's images once instead: a Type3 bitmap-font page stamps a
  /// shared glyph cell per letter, tens of thousands of times, and a caller
  /// that only decodes the requests (decode dedups by key anyway) has no use
  /// for the repeats.
  static void collectImageRequests(
      List<PdfRenderCommand> commands, List<PdfImageRequest> out,
      {bool distinctCells = false}) {
    _collectImageRequests(commands, out,
        distinctCells ? Set<List<PdfRenderCommand>>.identity() : null);
  }

  static void _collectImageRequests(List<PdfRenderCommand> commands,
      List<PdfImageRequest> out, Set<List<PdfRenderCommand>>? visitedCells) {
    for (final command in commands) {
      switch (command) {
        case PdfDrawImageCommand(:final request):
          out.add(request);
        case PdfEndSoftMaskedCommand(:final maskCommands):
          _collectImageRequests(maskCommands, out, visitedCells);
        case PdfDrawTiledCellCommand(:final cellCommands):
          if (visitedCells == null || visitedCells.add(cellCommands)) {
            _collectImageRequests(cellCommands, out, visitedCells);
          }
        default:
          break;
      }
    }
  }

  /// Paints the page paper under the content: an opaque white backing when
  /// [pageColor] is translucent (so a tint washes over white rather than the
  /// viewer canvas behind the page), then [pageColor]. A fully opaque colour
  /// makes the white backing a no-op, so it is free in the common case.
  static void _paintBackground(Canvas canvas, Size size, Color pageColor) {
    if (pageColor.a < 1.0) {
      canvas.drawRect(
        Offset.zero & size,
        Paint()..color = const Color(0xFFFFFFFF),
      );
    }
    canvas.drawRect(Offset.zero & size, Paint()..color = pageColor);
  }

  /// Sets the canvas up in PDF user space: /Rotate, then the y-flip and crop
  /// box origin, so interpreter output (page space, y-up) lands correctly.
  static void _applyPageTransform(
      Canvas canvas, PdfPage page, Size size, PdfRect box,
      {int? rotation}) {
    switch (rotation ?? page.rotation) {
      case 90:
        canvas.translate(size.width, 0);
        canvas.rotate(math.pi / 2);
      case 180:
        canvas.translate(size.width, size.height);
        canvas.rotate(math.pi);
      case 270:
        canvas.translate(0, size.height);
        canvas.rotate(-math.pi / 2);
    }
    // PDF user space is y-up with the crop box's own origin
    canvas.translate(0, box.height);
    canvas.scale(1, -1);
    canvas.translate(-box.left, -box.bottom);
  }

  /// Renders one annotation's appearance into a picture in the same page
  /// raster space as [renderPicture] (post-rotation, y down, 1 unit =
  /// 1 point) but with a transparent background - for live drag/resize
  /// previews and the viewer's annotation layer. Null when the annotation has
  /// no appearance stream.
  ///
  /// The picture is scale-independent: callers replay it at any page-to-view
  /// scale, so stroke widths stay in page space (no device-pixel floor - see
  /// [CanvasPdfDevice.pixelRatio]).
  static Future<ui.Picture?> renderAnnotationPicture(
      PdfPage page, PdfAnnotation annotation,
      {int? rotation}) async {
    final pictures = await _renderAnnotationPictures(
      page,
      annotation,
      rotation: rotation,
      splitWrappedHighlight: false,
    );
    return pictures.isEmpty ? null : pictures.single;
  }

  /// Renders an annotation for the viewer's resting appearance layer.
  ///
  /// A Highlight with a small set of pairwise-disjoint, axis-aligned
  /// `/QuadPoints` is recorded as one tightly clipped picture per quad.
  /// Keeping the advanced Multiply blend out of the annotation's much larger
  /// union `/Rect` avoids an intermediate Windows compositor surface covering
  /// several text lines. Overlapping or long quad lists retain the
  /// single-picture behavior of [renderAnnotationPicture]: overlap must not
  /// composite the full appearance repeatedly, and split replay must stay
  /// bounded rather than becoming quadratic in the quad count.
  static Future<List<ui.Picture>> renderAnnotationPictures(
          PdfPage page, PdfAnnotation annotation,
          {int? rotation}) async =>
      renderAnnotationPicturesEager(page, annotation, rotation: rotation);

  /// [renderAnnotationPictures] for a caller that batches many annotations
  /// against a time budget.
  ///
  /// Returns the list itself, not a future, when the appearance draws no
  /// images - which is nearly every markup. Such a caller must not `await`
  /// that case: on the web an `await` lets the engine raster the pending frame
  /// before the continuation runs, so the frame's cost lands in the budget.
  ///
  /// [onReadsBackdrop] is called, before this returns, when the appearance
  /// blends or overprints with what is under it.
  @internal
  static FutureOr<List<ui.Picture>> renderAnnotationPicturesEager(
          PdfPage page, PdfAnnotation annotation,
          {int? rotation, void Function()? onReadsBackdrop}) =>
      _renderAnnotationPictures(
        page,
        annotation,
        rotation: rotation,
        splitWrappedHighlight: true,
        onReadsBackdrop: onReadsBackdrop,
      );

  static FutureOr<List<ui.Picture>> _renderAnnotationPictures(
    PdfPage page,
    PdfAnnotation annotation, {
    required bool splitWrappedHighlight,
    int? rotation,
    void Function()? onReadsBackdrop,
  }) {
    if (annotation.normalAppearance == null) return const [];
    final cos = page.document.cos;

    final collector = ImageCollector();
    PdfInterpreter(cos: cos, device: collector, scanImagesOnly: true)
        .drawAnnotation(page, annotation);
    if (collector.readsBackdrop) onReadsBackdrop?.call();
    List<ui.Picture> record(Map<Object, ui.Image> images) =>
        _recordAnnotationPictures(
          page,
          annotation,
          images,
          splitWrappedHighlight: splitWrappedHighlight,
          rotation: rotation,
        );
    if (collector.streams.isEmpty) return record(const {});
    return decodeImages(cos, collector.streams, cache: PdfImageCache.instance)
        .then(record);
  }

  /// Records [annotation] with its [images] already decoded, and disposes them.
  static List<ui.Picture> _recordAnnotationPictures(
    PdfPage page,
    PdfAnnotation annotation,
    Map<Object, ui.Image> images, {
    required bool splitWrappedHighlight,
    int? rotation,
  }) {
    final cos = page.document.cos;
    final box = page.cropBox;
    final effectiveRotation = rotation ?? page.rotation;
    final size = pageSize(page, rotation: effectiveRotation);
    final quads = annotation.behavior.markupQuads;
    final splitQuads = splitWrappedHighlight &&
            annotation.subtype == 'Highlight' &&
            quads != null &&
            quads.length > 1 &&
            quads.length <= _maxSplitHighlightQuads &&
            quads.every((quad) =>
                quad.left.isFinite &&
                quad.bottom.isFinite &&
                quad.right.isFinite &&
                quad.top.isFinite &&
                quad.width > 0 &&
                quad.height > 0) &&
            _arePairwiseDisjoint(quads)
        ? quads
        : null;
    final clips = splitQuads ?? const <PdfRect?>[null];
    final geometry = PdfPageGeometry(
      cropBox: box,
      rotation: effectiveRotation,
      viewSize: size,
    );
    final pictures = <ui.Picture>[];
    try {
      for (final clip in clips) {
        final recorder = ui.PictureRecorder();
        final rasterClip = clip == null ? null : geometry.toViewRect(clip);
        final canvas = Canvas(recorder, rasterClip);
        _applyPageTransform(canvas, page, size, box,
            rotation: effectiveRotation);
        if (clip != null) {
          canvas.clipRect(
            Rect.fromLTRB(clip.left, clip.bottom, clip.right, clip.top),
          );
        }

        // pixelRatio 0 turns the one-device-pixel stroke floor off (#660).
        // The pictures are scale-independent; flooring here would bake a
        // scale-dependent choice into every later replay.
        PdfInterpreter(
          cos: cos,
          device: CanvasPdfDevice(canvas, images: images, pixelRatio: 0),
        ).drawAnnotation(page, annotation);
        pictures.add(recorder.endRecording());
      }
      return List.unmodifiable(pictures);
    } catch (_) {
      for (final picture in pictures) {
        picture.dispose();
      }
      rethrow;
    } finally {
      for (final image in images.values) {
        disposePdfDecodedImage(image);
      }
    }
  }

  /// Bounds interpreter replay for the split path. Each clipped picture still
  /// replays the complete appearance, so an unbounded list would do O(q²)
  /// command work. Longer highlights take the legacy one-picture path.
  static const int _maxSplitHighlightQuads = 8;

  static bool _arePairwiseDisjoint(List<PdfRect> quads) {
    for (var i = 0; i < quads.length; i++) {
      final a = quads[i];
      for (var j = i + 1; j < quads.length; j++) {
        final b = quads[j];
        final overlaps = a.left < b.right &&
            a.right > b.left &&
            a.bottom < b.top &&
            a.top > b.bottom;
        if (overlaps) return false;
      }
    }
    return true;
  }

  /// Renders [page] to a bitmap. [pixelRatio] of 2 doubles the resolution.
  static Future<ui.Image> renderImage(PdfPage page,
      {double pixelRatio = 1,
      Color pageColor = const Color(0xFFFFFFFF),
      bool annotations = true,
      Set<String> hiddenAnnotationSubtypes = const {},
      bool recorded = true,
      int? rotation}) async {
    return renderImageWithPlan(
      page,
      plan: PdfPageRenderPlan(
        pageColor: pageColor,
        annotations: annotations,
        hiddenAnnotationSubtypes: hiddenAnnotationSubtypes,
        rotation: rotation,
      ),
      pixelRatio: pixelRatio,
      recorded: recorded,
    );
  }

  /// Experimental device selector for [renderImageWithPlan]. Static so the
  /// benchmark/parity harnesses (and a future viewer flag) can flip every
  /// render path at once; strip pictures bake the pixel ratio in, so only
  /// the bitmap path (which knows the ratio) participates.
  static PdfRenderDeviceMode deviceMode = PdfRenderDeviceMode.canvas;

  /// Renders [page] to a bitmap using a pre-computed display [plan].
  ///
  /// Set [cacheImages] to false for a one-off pass over a separate document
  /// snapshot. Its image textures then live only as long as the render and
  /// do not displace images from the viewer's shared cache.
  static Future<ui.Image> renderImageWithPlan(PdfPage page,
      {required PdfPageRenderPlan plan,
      double pixelRatio = 1,
      bool recorded = true,
      bool cacheImages = true,
      double imageDecodeHeadroom = 2}) async {
    final cache = cacheImages ? PdfImageCache.instance : null;
    // Strips is its own device axis (opt-in via [deviceMode], only the
    // benchmark/parity harnesses set it) - independent of the recorded/two-walk
    // choice, so it engages whenever selected regardless of [recorded].
    if (deviceMode == PdfRenderDeviceMode.strips) {
      return _renderImageStrips(page, plan, pixelRatio, cache);
    }
    // Record a single flat picture with [pixelRatio] baked in rather than
    // nesting a 1:1 picture inside a second scaled PictureRecorder (nested
    // drawPicture re-records the display list on Skia/Impeller).
    final cos = page.document.cos;
    final box = page.cropBox;
    final size = plan.pageSize(page);
    final width = (size.width * pixelRatio).ceil().clamp(1, 1 << 14);
    final height = (size.height * pixelRatio).ceil().clamp(1, 1 << 14);

    if (recorded) {
      final recorder = RecordingPdfDevice();
      final recording = PdfInterpreter(
          cos: cos,
          device: ClipCompactingPdfDevice.wrap(recorder, cropBox: box))
        ..drawPageContent(page, page.contentBytes());
      if (plan.annotations) {
        recording.drawAnnotations(page,
            skipSubtypes: plan.hiddenAnnotationSubtypes);
      }
      final images = await decodeImages(cos, recorder.imageRequests,
          cache: cache,
          maxImagePixelRatio: pixelRatio,
          imageDecodeHeadroom: imageDecodeHeadroom);
      final uiRecorder = ui.PictureRecorder();
      final canvas = Canvas(uiRecorder)..scale(pixelRatio);
      if (plan.paper) _paintBackground(canvas, size, plan.pageColor);
      _applyPageTransform(canvas, page, size, box, rotation: plan.rotation);
      replayCommands(
        recorder.commands,
        CanvasPdfDevice(canvas, images: images, pixelRatio: pixelRatio),
      );
      final picture = uiRecorder.endRecording();
      for (final image in images.values) {
        disposePdfDecodedImage(image);
      }
      try {
        return await picture.toImage(width, height);
      } finally {
        picture.dispose();
      }
    }

    final pageOps = ContentStreamParser.parse(page.contentBytes());
    final collector = ImageCollector();
    final collecting =
        PdfInterpreter(cos: cos, device: collector, scanImagesOnly: true)
          ..drawPageOperations(page, pageOps);
    if (plan.annotations) {
      collecting.drawAnnotations(page,
          skipSubtypes: plan.hiddenAnnotationSubtypes);
    }
    final images = await decodeImages(cos, collector.streams,
        cache: cache,
        maxImagePixelRatio: pixelRatio,
        imageDecodeHeadroom: imageDecodeHeadroom);
    final uiRecorder = ui.PictureRecorder();
    final canvas = Canvas(uiRecorder)..scale(pixelRatio);
    if (plan.paper) _paintBackground(canvas, size, plan.pageColor);
    _applyPageTransform(canvas, page, size, box, rotation: plan.rotation);
    final painting = PdfInterpreter(
      cos: cos,
      device: ClipCompactingPdfDevice.wrap(
          CanvasPdfDevice(canvas, images: images, pixelRatio: pixelRatio),
          cropBox: box),
    )..drawPageOperations(page, pageOps);
    if (plan.annotations) {
      painting.drawAnnotations(page,
          skipSubtypes: plan.hiddenAnnotationSubtypes);
    }
    final picture = uiRecorder.endRecording();
    for (final image in images.values) {
      disposePdfDecodedImage(image);
    }
    try {
      return await picture.toImage(width, height);
    } finally {
      picture.dispose();
    }
  }

  /// Phase timing (microseconds) for the strips path, aggregated across
  /// renders for the benchmark: interpret+strip-generation (the walk into
  /// [StripPdfDevice]) and the final picture rasterization. Atlas-decode
  /// and tape-replay phases live on [StripPdfDevice].
  static int stripInterpretMicros = 0;
  static int stripRasterMicros = 0;

  /// Strip-device bitmap render: interpret once through [StripPdfDevice]
  /// (recording strips + fallback ops in painter's order), then paint and
  /// rasterize. The picture is recorded with [pixelRatio] baked in so the
  /// strip quads are device-pixel-aligned - matching [rasterize]'s output
  /// geometry for the same ratio.
  static Future<ui.Image> _renderImageStrips(PdfPage page,
      PdfPageRenderPlan plan, double pixelRatio, PdfImageCache? cache) async {
    final cos = page.document.cos;
    final pageOps = ContentStreamParser.parse(page.contentBytes());

    final collector = ImageCollector();
    final collecting =
        PdfInterpreter(cos: cos, device: collector, scanImagesOnly: true)
          ..drawPageOperations(page, pageOps);
    if (plan.annotations) {
      collecting.drawAnnotations(page,
          skipSubtypes: plan.hiddenAnnotationSubtypes);
    }
    // Cap image decodes to display resolution just like the canvas bitmap path
    // ([renderImageWithPlan]), so the two devices stay pixel-parity on scaled
    // images instead of one decoding sharper than the other.
    final images = await decodeImages(cos, collector.streams,
        cache: cache, maxImagePixelRatio: pixelRatio);

    final box = page.cropBox;
    final size = plan.pageSize(page);
    final width = (size.width * pixelRatio).ceil().clamp(1, 1 << 14);
    final height = (size.height * pixelRatio).ceil().clamp(1, 1 << 14);

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.scale(pixelRatio);
    _paintBackground(canvas, size, plan.pageColor);
    _applyPageTransform(canvas, page, size, box, rotation: plan.rotation);

    final device = StripPdfDevice(
      canvas,
      pageToDevice: pageToDeviceMatrix(page, size, box,
          rotation: plan.rotation, pixelRatio: pixelRatio),
      deviceWidth: width,
      deviceHeight: height,
      pixelRatio: pixelRatio,
      images: images,
    );
    final sw = Stopwatch()..start();
    final painting = PdfInterpreter(
        cos: cos, device: ClipCompactingPdfDevice.wrap(device, cropBox: box))
      ..drawPageOperations(page, pageOps);
    if (plan.annotations) {
      painting.drawAnnotations(page,
          skipSubtypes: plan.hiddenAnnotationSubtypes);
    }
    stripInterpretMicros += sw.elapsedMicroseconds;
    await device.finish();

    final picture = recorder.endRecording();
    sw.reset();
    try {
      final image = await picture.toImage(width, height);
      stripRasterMicros += sw.elapsedMicroseconds;
      return image;
    } finally {
      picture.dispose();
      device.dispose();
      for (final image in images.values) {
        disposePdfDecodedImage(image);
      }
    }
  }

  /// The page->device-pixel matrix matching [_applyPageTransform] followed
  /// by a [pixelRatio] canvas scale (geometric application order: crop-box
  /// shift, y-flip, /Rotate, ratio). Public so [PdfRetainedScene] can feed
  /// a [StripPdfDevice] the exact transform its canvas preamble implies.
  static PdfMatrix pageToDeviceMatrix(PdfPage page, Size size, PdfRect box,
      {int? rotation, required double pixelRatio}) {
    var m = PdfMatrix.translation(-box.left, -box.bottom)
        .concat(const PdfMatrix(1, 0, 0, -1, 0, 0))
        .concat(PdfMatrix.translation(0, box.height));
    switch (rotation ?? page.rotation) {
      case 90:
        m = m
            .concat(const PdfMatrix(0, 1, -1, 0, 0, 0))
            .concat(PdfMatrix.translation(size.width, 0));
      case 180:
        m = m
            .concat(const PdfMatrix(-1, 0, 0, -1, 0, 0))
            .concat(PdfMatrix.translation(size.width, size.height));
      case 270:
        m = m
            .concat(const PdfMatrix(0, -1, 1, 0, 0, 0))
            .concat(PdfMatrix.translation(0, size.height));
    }
    return m.concat(PdfMatrix.scaled(pixelRatio, pixelRatio));
  }

  /// Rasterizes an already-recorded page [picture] (sized [size] points) -
  /// re-rasterizing a cached picture at a new zoom skips re-interpreting
  /// the page entirely.
  static Future<ui.Image> rasterize(
      ui.Picture picture, Size size, double pixelRatio) async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder)
      ..scale(pixelRatio)
      ..drawPicture(picture);
    final scaled = recorder.endRecording();
    try {
      return await scaled.toImage(
        (size.width * pixelRatio).ceil().clamp(1, 1 << 14),
        (size.height * pixelRatio).ceil().clamp(1, 1 << 14),
      );
    } finally {
      scaled.dispose();
    }
  }

  /// [rasterize] through a layer transform: the same pixels, but [picture]
  /// is scaled by the compositor instead of being recorded into a new
  /// picture.
  ///
  /// [rasterize]'s `drawPicture` re-records the whole display list on the
  /// calling thread, and that cost grows with how much the picture overlaps
  /// itself - dense linework is the expensive case. A one-layer scene hands
  /// the engine [picture] as it is. [PdfPageView] uses this for a retained
  /// page's first base raster, where [picture] is the scene's own 1:1 replay
  /// and the alternative is a second full replay of the transcript
  /// ([PdfRetainedScene.rasterize]); retained_scene_test pins the two
  /// byte-identical.
  static Future<ui.Image> rasterizeViaLayer(
      ui.Picture picture, Size size, double pixelRatio) async {
    // Flutter 3.50's SceneBuilder.addPicture silently skips a disposed
    // picture (and would rasterize a blank page) instead of throwing, which
    // would hide a lease-lifecycle bug. Keep it loud in debug builds (#1273).
    assert(!picture.debugDisposed, 'rasterizeViaLayer on a disposed picture');
    final builder = ui.SceneBuilder()
      ..pushTransform(Float64List.fromList(<double>[
        pixelRatio, 0, 0, 0, //
        0, pixelRatio, 0, 0, //
        0, 0, 1, 0, //
        0, 0, 0, 1, //
      ]))
      ..addPicture(Offset.zero, picture)
      ..pop();
    final scene = builder.build();
    try {
      return await scene.toImage(
        (size.width * pixelRatio).ceil().clamp(1, 1 << 14),
        (size.height * pixelRatio).ceil().clamp(1, 1 << 14),
      );
    } finally {
      scene.dispose();
    }
  }

  /// Paints the paper background and sets [canvas] up in PDF user space for
  /// [page] under [plan] - the shared preamble every replay target runs
  /// before feeding interpreter output (or a recorded command buffer) to a
  /// painting device. Public so alternative replay paths ([PdfRetainedScene])
  /// reuse the exact transform stack instead of duplicating it.
  static void preparePageCanvas(
      Canvas canvas, PdfPage page, PdfPageRenderPlan plan) {
    final size = plan.pageSize(page);
    _paintBackground(canvas, size, plan.pageColor);
    _applyPageTransform(canvas, page, size, page.cropBox,
        rotation: plan.rotation);
  }

  /// Rasterizes only [region] (in page points, y-down raster space) of a
  /// recorded page [picture] at [pixelRatio] - the deep-zoom detail patch.
  static Future<ui.Image> rasterizeRegion(
      ui.Picture picture, Rect region, double pixelRatio) async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder)
      ..scale(pixelRatio)
      ..translate(-region.left, -region.top)
      ..drawPicture(picture);
    final scaled = recorder.endRecording();
    try {
      return await scaled.toImage(
        (region.width * pixelRatio).ceil().clamp(1, 1 << 14),
        (region.height * pixelRatio).ceil().clamp(1, 1 << 14),
      );
    } finally {
      scaled.dispose();
    }
  }

  /// Samples the rendered color of [page] at [point] - page raster space,
  /// i.e. post-rotation points with y down (view coordinates divided by
  /// the view scale). One-shot; for repeated samples (an eyedropper's
  /// live preview) build a [PdfPageColorSampler] once instead.
  static Future<ui.Color?> sampleColor(PdfPage page, ui.Offset point,
          {Color pageColor = const Color(0xFFFFFFFF),
          bool annotations = true,
          int? rotation}) async =>
      (await PdfPageColorSampler.of(page,
              plan: PdfPageRenderPlan(
                  pageColor: pageColor,
                  annotations: annotations,
                  rotation: rotation)))
          .colorAt(point);

  /// Page size in points after applying rotation.
  ///
  /// [rotation] overrides the page's own /Rotate when set - the view
  /// rotation feature uses this to display a page at a different
  /// orientation without modifying the document.
  static Size pageSize(PdfPage page, {int? rotation}) {
    final box = page.cropBox;
    final r = rotation ?? page.rotation;
    final swap = r == 90 || r == 270;
    return swap ? Size(box.height, box.width) : Size(box.width, box.height);
  }
}

/// Pixel access to a page rendered once, for repeated color sampling -
/// the eyedropper's live preview follows the pointer, and re-rendering
/// per event would be far too slow.
///
/// Points are page raster space: post-rotation points with y down, the
/// view position divided by the view scale. The backing raster may be
/// smaller than that (see [maxPixels]); [colorAt] maps into it, so callers
/// never deal in the raster's own pixels.
class PdfPageColorSampler {
  PdfPageColorSampler._(this._pixels, this._width, this._height, this._scale);

  final ByteData _pixels;
  final int _width;
  final int _height;

  /// Raster pixels per page point. 1 unless the page was too large for
  /// [maxPixels] and the raster was scaled down to fit.
  final double _scale;

  /// The pixel ceiling a sampler's raster is built under. A page is
  /// rasterized at 1 px per point until that would exceed this, and scaled
  /// down to fit beyond it: an ISO A0 sheet (3370x2384 pt) would otherwise
  /// allocate 32 MB of RGBA on the UI thread for what is only ever read a
  /// few pixels at a time, and a large-format CAD plan is worse again.
  /// 4 MP keeps every ordinary page (a letter page is 0.5 MP) at 1:1.
  static const maxPixels = 4 * 1000 * 1000;

  /// Renders and rasterizes [page] for sampling. [pageColor] and
  /// [annotations] must match how the page is displayed, so samples
  /// read the color the user actually sees.
  ///
  /// [worker] (with [pageIndex]) moves the interpreter walk - the dominant
  /// cost, and the reason a UI-thread render of a busy page reads as a
  /// freeze - onto the render worker's isolate, exactly as page rendering
  /// does. The worker's cache usually already holds the buffer for a page
  /// on screen, so an eyedropper armed over a rendered page pays only the
  /// replay and the raster. A worker that declines (an inline image, no
  /// worker on this platform) falls back to the local render.
  static Future<PdfPageColorSampler> of(PdfPage page,
      {Color pageColor = const Color(0xFFFFFFFF),
      bool annotations = true,
      int? rotation,
      PdfPageRenderPlan? plan,
      PdfRenderWorker? worker,
      int? pageIndex}) async {
    final renderPlan = plan ??
        PdfPageRenderPlan(
          pageColor: pageColor,
          annotations: annotations,
          rotation: rotation,
        );
    final size = renderPlan.pageSize(page);
    // 1 px per point, scaled down only when the page is big enough that a
    // full-resolution raster would be a memory event of its own.
    final area = size.width * size.height;
    final scale = area > maxPixels ? math.sqrt(maxPixels / area) : 1.0;
    final commands = worker == null || pageIndex == null
        ? null
        : await worker.record(pageIndex,
            annotations: renderPlan.annotations,
            hiddenAnnotationSubtypes: renderPlan.hiddenAnnotationSubtypes,
            imagePixelRatio: scale);
    final picture = commands != null
        ? await PdfPageRenderer.pictureFromCommandsWithPlan(
            page, commands, renderPlan,
            maxImagePixelRatio: scale, devicePixelRatio: scale)
        : await PdfPageRenderer.renderPictureRecordedWithPlan(page, renderPlan,
            maxImagePixelRatio: scale,
            devicePixelRatio: scale,
            imageDecodeHeadroom: 1);
    try {
      final image = await PdfPageRenderer.rasterize(picture, size, scale);
      try {
        final data = await image.toByteData();
        if (data == null) {
          throw StateError('page raster yielded no pixels');
        }
        return PdfPageColorSampler._(
            data, image.width, image.height, image.width / size.width);
      } finally {
        image.dispose();
      }
    } finally {
      picture.dispose();
    }
  }

  /// The color at [point] (page raster space - see the class docs),
  /// averaged over the (2*[radius]+1)-square patch of raster pixels around
  /// it so anti-aliased strokes still read as their color. Null off the
  /// page.
  ///
  /// [radius] is in raster pixels, so a caller showing the page zoomed in
  /// can narrow the patch to what the pointer actually covers on screen -
  /// see [patchRadiusForZoom]. The default 1 (a 3x3 patch) is the
  /// unzoomed reading.
  ui.Color? colorAt(ui.Offset point, {int radius = 1}) {
    final cx = (point.dx * _scale).round(), cy = (point.dy * _scale).round();
    final r = radius < 0 ? 0 : radius;
    var red = 0, green = 0, blue = 0, n = 0;
    for (var y = cy - r; y <= cy + r; y++) {
      for (var x = cx - r; x <= cx + r; x++) {
        if (x < 0 || y < 0 || x >= _width || y >= _height) continue;
        final i = (y * _width + x) * 4;
        if (_pixels.getUint8(i + 3) == 0) continue; // past the page edge
        red += _pixels.getUint8(i);
        green += _pixels.getUint8(i + 1);
        blue += _pixels.getUint8(i + 2);
        n++;
      }
    }
    return n == 0
        ? null
        : ui.Color.fromARGB(255, red ~/ n, green ~/ n, blue ~/ n);
  }

  /// The [colorAt] patch radius that covers about the same *screen* area at
  /// [zoom] as the default 3x3 patch does unzoomed - so the sample tracks
  /// what the pointer is over rather than blurring a 3pt disc of the page
  /// at 8x, where 3pt is most of a glyph stem. Zoomed in past 2x it
  /// collapses to the single pixel under the pointer.
  int patchRadiusForZoom(double zoom) {
    if (!zoom.isFinite || zoom <= 0) return 1;
    // (2r+1) raster px should span ~3 screen px; screen px per raster px
    // is zoom / _scale.
    return ((3 * _scale / zoom - 1) / 2).floor().clamp(0, 8);
  }
}
