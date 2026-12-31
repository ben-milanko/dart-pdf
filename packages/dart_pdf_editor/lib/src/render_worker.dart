import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdf_cos/pdf_cos.dart' show cosSparseBufferRanges;
import 'package:pdf_document/pdf_document.dart';
import 'package:pdf_graphics/pdf_graphics.dart';
import 'package:pdf_graphics/raster.dart' show StripPlan;

import 'annotation_display_filter.dart';
import 'budgeted_cache.dart';
import 'perf_log.dart';
import 'region_replay_index.dart';
import 'render_trace.dart';
import 'render_worker_ranges.dart';
import 'render_worker_stub.dart'
    if (dart.library.io) 'render_worker_isolate.dart'
    if (dart.library.js_interop) 'render_worker_web.dart';

/// The package-asset URL of the Web Worker script shipped in the optional
/// `dart_pdf_editor_assets` package.
///
/// Flutter serves package assets under `assets/packages/<package>/...`. This
/// URL only resolves when an app depends on `dart_pdf_editor_assets` (whose
/// `registerBundledEditorAssets()` assigns it to [pdfRenderWorkerScriptUrl]);
/// `dart_pdf_editor` itself no longer bundles the worker, so viewer-only apps
/// don't pay its ~0.48 MB.
const String defaultPdfRenderWorkerScriptUrl =
    'assets/packages/dart_pdf_editor_assets/assets/web/pdf_render_worker.dart.js';

/// On web, the URL of the compiled Web Worker script that backs the render
/// worker (its `main()` calls `runPdfRenderWorker`; see the web-only library
/// `package:dart_pdf_editor/render_worker_web.dart` and
/// `doc/render_worker_web.md` for the build wiring).
///
/// Null by default: the worker is an optional asset that ships in
/// `dart_pdf_editor_assets`, so web rendering runs on the main thread until an
/// app opts in. `registerBundledEditorAssets()` sets this to
/// [defaultPdfRenderWorkerScriptUrl] (the bundled package asset); set it to
/// another URL before opening a viewer to self-host/cache-bust a custom worker.
/// Ignored on native, where the isolate backend needs no script.
String? pdfRenderWorkerScriptUrl;

/// Default number of platform workers [PdfRenderWorker.start] fans page
/// records across.
const int defaultPdfRenderWorkerPoolSize = 3;

/// How many platform workers [PdfRenderWorker.start] fans page records across.
///
/// One worker decodes pages strictly serially: a raster-heavy CAD document
/// whose every sheet is a multi-second image decode fills in one page at a
/// time, so the tail of a scrolled-through document takes a long time to finish
/// warming even though each page is already off the UI thread. A pool of N
/// workers decodes up to N pages at once. The pool routes new pages to the
/// least-loaded active worker and remembers the route while the request is
/// outstanding, so [PdfRenderWorker.cancel] still reaches the right queue.
///
/// The cost is memory: each worker opens its own copy of the document, so the
/// pool holds N copies of the bytes plus N decode working sets. Default 3 gives
/// long documents enough parallelism for viewport-ordered thumbnails without
/// flooding the machine. The host can set this once before opening a viewer,
/// sized to the platform - fewer on a memory-constrained device. Values below 1
/// mean 1.
int pdfRenderWorkerPoolSize = defaultPdfRenderWorkerPoolSize;

/// Default decoded-image command-buffer cache budget for one render worker.
// The viewer has separate raster, preview, and worker-side decode caches. A
// 96 MiB record cache made the combined steady-state working set exceed
// Chromium/PDFium on the real-world plan journey without improving its warm
// navigation window; 72 MiB still retains several image-heavy page records
// while leaving room for those other cross-platform caches.
const int defaultPdfRenderWorkerCacheBudgetBytes = 72 << 20;

/// Decoded-image command-buffer cache budget for each render worker.
///
/// Completed worker records keep decoded image pixels so recycled page widgets
/// and thumbnails can revisit recently-rendered pages without paying another
/// decode. The bytes are bounded by this LRU budget. Hosts running on memory-
/// constrained devices can lower it once at startup before opening viewers.
int pdfRenderWorkerCacheBudgetBytes = defaultPdfRenderWorkerCacheBudgetBytes;

/// Default maximum number of records the caching worker retains.
const int defaultPdfRenderWorkerCacheMaxEntries = 64;

/// Maximum number of records the caching worker retains, regardless of weight.
///
/// The byte budget ([pdfRenderWorkerCacheBudgetBytes]) only bounds decoded image
/// pixels, so image-free and vector-first records weigh zero and never trip it.
/// Without a second bound they accumulate one (or more) per page for the whole
/// life of the worker - unbounded in the page count, which is exactly the tab
/// growth issue #283 measured on a long scroll. This caps the retained record
/// count so a thousand-page scroll cannot pin a thousand transcripts; the window
/// stays well above the on-screen plus preview-warm working set, so ordinary
/// revisits still hit. Lower it once at startup on memory-constrained devices.
int pdfRenderWorkerCacheMaxEntries = defaultPdfRenderWorkerCacheMaxEntries;

/// Default maximum number of command slots retained by the main-side render
/// record cache.
const int defaultPdfRenderWorkerCacheMaxRetainedCommands = 250000;

/// Maximum number of command slots retained by the main-side render cache.
///
/// Decoded pixels have a reliable byte size and are bounded separately by
/// [pdfRenderWorkerCacheBudgetBytes]. Command objects do not: a dense CAD page
/// can carry hundreds of thousands of small path/state objects while weighing
/// zero under the decoded-pixel budget. This second LRU bound uses the same
/// stable recursive command-slot measure as the platform-worker transcript
/// cache. The newest record is protected even when it alone exceeds the bound,
/// so one difficult visible page remains reusable without letting several such
/// pages accumulate.
int pdfRenderWorkerCacheMaxRetainedCommands =
    defaultPdfRenderWorkerCacheMaxRetainedCommands;

/// Whether newly-created web render workers reuse one image-free page
/// transcript across progressive record, image, detail, and strip phases.
///
/// Enabled by default. The value is captured when a worker starts; changing it
/// does not affect existing workers. Public primarily so the release benchmark
/// can run the pre-change and optimized policies in one browser build. Native
/// workers already retain their strip transcript and ignore this switch.
bool pdfRenderWorkerReuseTranscripts = true;

/// How long the caching worker waits for one backend record before giving up on
/// that worker snapshot.
///
/// The page view falls back to local rendering when a worker returns null. A
/// wedged native isolate used to leave the worker future pending forever, which
/// also pinned the cache's in-flight entry and kept progressive vector-first
/// rasters on screen indefinitely. Web has its own backend watchdog; this common
/// guard covers native and pooled workers.
Duration pdfRenderWorkerRecordTimeout = const Duration(seconds: 90);

/// Sink for progressive partial recordings (#564).
///
/// While the worker records a heavy page it can deliver spatially-growing
/// *linework* prefixes of that page - each a superset of the last, image draws
/// left as placeholders - before [PdfRenderWorker.record]'s future resolves with
/// the final decoded buffer. The caller replays each partial with
/// `PdfPageRenderer.pictureFromCommands(includeImages: false)` for a top-down
/// progressive reveal, then swaps in the final buffer when it arrives. A page
/// small enough to record in one chunk emits no intermediate prefix; an
/// image-bearing decoding record still emits its complete image-free snapshot
/// immediately before image decode so first and final paint can share one
/// content walk.
typedef PdfPartialRecordSink = void Function(List<PdfRenderCommand> partial);

/// Admission for decoding a record reply on the calling isolate (#998).
///
/// A worker records off-thread, but its reply is still decoded
/// (`deserializeCommands`) on the isolate that asked - a 70k-op plan sheet is
/// tens of milliseconds of it. A record given a gate calls it with the reply's
/// top-level command count (see `serializedCommandCount`) once the reply has
/// arrived and before decoding, and decodes only once the future completes. A
/// page view uses this to hold a reply too large to replay during a scroll in
/// its motion-gated UI turn *before* the decode, rather than decode it inside
/// the gesture only to then wait for the settle.
///
/// Completing false drops the reply: the record returns null without decoding.
/// A [PdfCachingRenderWorker] shares one reply among every caller of a key, so
/// a caller's gate should complete true - it delays, it does not veto - and
/// only the cache itself drops a reply it would discard anyway. The backend's
/// queue is free while a reply waits; only the decode is held.
typedef PdfRecordDecodeGate = Future<bool> Function(int commandCount);

/// A browser-owned page canvas bound to one render worker.
///
/// This deliberately carries no `dart:ui`, Flutter, or web types: native
/// backends decline [PdfRenderWorker.createPageSurface], while the web backend
/// accepts an `OffscreenCanvas` behind the opaque [Object] seam. Keeping the
/// session bound to one worker is essential because a transferred canvas
/// cannot move back to the main isolate or hop among a worker pool.
abstract class PdfPageSurfaceSession {
  const PdfPageSurfaceSession();

  /// Interprets and paints [pageIndex] directly into the browser canvas.
  ///
  /// Returns false without painting when the page uses a command the browser
  /// device cannot reproduce. The caller can then expose the normal Flutter
  /// raster underneath; unsupported PDFs therefore keep the established,
  /// fully-correct renderer.
  Future<bool> render(
    int pageIndex, {
    required bool annotations,
    Set<String> hiddenAnnotationSubtypes = const {},
    required int width,
    required int height,
    required int pageColor,
    PdfPageSurfaceRegion? region,
    int? rotation,
    int priority = 0,
  });

  /// Releases worker-side bookkeeping for the transferred canvas.
  void dispose();
}

/// A y-down page-space slice painted into a worker-owned browser surface.
///
/// [left], [top], [right], and [bottom] use the same post-rotation page-point
/// coordinates as `PdfPageRenderer.rasterizeRegion`. [pixelRatio] is the
/// backing pixels per page point. Keeping the slice explicit lets deep zoom
/// update only the visible viewport instead of resizing a multi-megapixel
/// full-page DOM canvas.
class PdfPageSurfaceRegion {
  const PdfPageSurfaceRegion({
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
    required this.pixelRatio,
  });

  final double left;
  final double top;
  final double right;
  final double bottom;
  final double pixelRatio;

  double get width => right - left;
  double get height => bottom - top;

  @override
  bool operator ==(Object other) =>
      other is PdfPageSurfaceRegion &&
      other.left == left &&
      other.top == top &&
      other.right == right &&
      other.bottom == bottom &&
      other.pixelRatio == pixelRatio;

  @override
  int get hashCode => Object.hash(left, top, right, bottom, pixelRatio);
}

/// One combined deep-zoom worker result.
///
/// [commands] carry images decoded for the requested visible region and
/// [plan] was binned from those exact commands and device geometry. The pair
/// must be consumed together; using the plan with another command recording
/// may trip the strip device's stale-plan guard.
class PdfStripDetail {
  const PdfStripDetail(this.commands, this.plan);

  final List<PdfRenderCommand> commands;
  final StripPlan plan;
}

/// Documents with at least this many pages use a [PdfPooledRenderWorker] via
/// [startPdfRenderWorker]; shorter ones use a single worker because extra
/// startup and memory usually cost more than the parallelism saves.
const int pdfRenderWorkerPoolMinPages = 12;

/// Starts the right cached worker for a [pageCount]-page document: a pooled
/// backend when the document is long enough and [workerCount] (or the global
/// [pdfRenderWorkerPoolSize] fallback) asks for parallelism, otherwise a single
/// platform worker.
/// [copySource] is forwarded to [PdfPooledRenderWorker]; it defaults to false
/// here because every caller of this entry point starts the worker over a
/// document image whose bytes don't change under it (the read-only reader, or
/// a view of the edit session's current revision, whose bytes hold until the
/// next revision is fed in - see [PdfRenderWorker.updateRevisionTo]).
/// Skipping the pool's defensive snapshot saves a full-document allocation per
/// worker generation - the single-worker branch never copied either.
/// [populatedRanges] follows [PdfDocument.open]'s sparse-buffer contract.
/// [imageCacheBytes] is each worker's decoded-image cache budget; null takes
/// the platform default (`pdfDefaultWorkerImageCacheBytes`).
PdfRenderWorker startPdfRenderWorker(
  Uint8List bytes, {
  required int pageCount,
  int? workerCount,
  bool copySource = false,
  List<int>? populatedRanges,
  int? imageCacheBytes,
}) {
  final count = math.max(1, workerCount ?? pdfRenderWorkerPoolSize);
  final backend = count > 1 && pageCount >= pdfRenderWorkerPoolMinPages
      ? PdfPooledRenderWorker(bytes, count,
          copySource: copySource,
          populatedRanges: populatedRanges,
          imageCacheBytes: imageCacheBytes)
      : startRenderWorker(bytes,
          populatedRanges: populatedRanges, imageCacheBytes: imageCacheBytes);
  return PdfCachingRenderWorker(backend);
}

/// Records a PDF page's interpreter callbacks into a portable command buffer
/// OFF the UI thread, so the dominant render cost - the content-stream parse
/// and interpreter walk - stops blocking frames while scrolling.
///
/// A worker owns a private copy of the document, opened from the same bytes on
/// its own isolate (native), and answers [record] with the page's replayable
/// [PdfRenderCommand] list, already deserialized from the wire format. The
/// caller turns that into a `ui.Picture` with
/// `PdfPageRenderer.pictureFromCommands` - a cheap replay. Image XObjects are
/// serialized into the buffer, and the worker decodes them off-thread too
/// (the premultiplied pixels ride on each command), so the main thread runs
/// only the engine codec, never the pure-Dart inflate/colour-convert. Images
/// that need the platform JPEG codec ship un-decoded and decode locally.
///
/// The worker's document is a fixed snapshot of the bytes it was started with.
/// It is therefore only correct for a document whose pages don't change under
/// it: the read-only reader, or an editor between edits. Callers driving an
/// editing session must dispose and restart the worker when the document's
/// bytes change (or simply not use one).
abstract class PdfRenderWorker {
  const PdfRenderWorker();

  /// Maximum number of page records this backend can execute concurrently.
  ///
  /// Callers use this to avoid starting non-preemptible speculative image
  /// work on a serial backend. A pool reports its lane count; wrappers forward
  /// the capacity of the backend they own. The conservative default keeps
  /// custom and platform workers source-compatible.
  int get concurrentRecordCapacity => 1;

  /// Starts the platform's worker over [bytes] (the document image the page
  /// indices passed to [record] refer to). Native: a long-lived background
  /// isolate that opens its own [PdfDocument]. Web: a Web Worker over the
  /// script at [pdfRenderWorkerScriptUrl] when one is configured (by default
  /// the bundled package asset, else a null worker). Platforms without either:
  /// a null worker whose [record] always defers to local rendering.
  ///
  /// With [pdfRenderWorkerPoolSize] > 1 the backend is a [PdfPooledRenderWorker]
  /// that fans page records across that many platform workers, so a raster-heavy
  /// document warms ~N× faster (see that class). Default 3 enables a small
  /// pool; set it to 1 for the historical single-worker path.
  ///
  /// The backend is wrapped in a [PdfCachingRenderWorker] so a page the lazy
  /// list recycles and rebuilds is served from cache instead of being re-decoded
  /// from scratch (see that class), and concurrent requests for one page share a
  /// single decode. The cache wraps the whole pool, so it is shared across every
  /// worker and is fresh for each document.
  ///
  /// [populatedRanges] follows [PdfDocument.open]'s sparse-buffer contract;
  /// omitted ranges are inherited from the source buffer before it is copied.
  /// [imageCacheBytes] is each worker's decoded-image cache budget; null takes
  /// the platform default (`pdfDefaultWorkerImageCacheBytes`).
  static PdfRenderWorker start(Uint8List bytes,
          {List<int>? populatedRanges, int? imageCacheBytes}) =>
      PdfCachingRenderWorker(_backend(bytes, populatedRanges, imageCacheBytes));

  /// Builds the uncached backend: a single platform worker, or - when
  /// [pdfRenderWorkerPoolSize] asks for more than one - a pool of them.
  ///
  /// Seeds without the pool's defensive copy ([copySource] false): [start]'s
  /// document image is read-only by contract (the reader, or a progressive
  /// first paint's sparse buffer - both immutable under the worker), so a
  /// full-document snapshot here is pure waste on the big files #359 makes
  /// common.
  static PdfRenderWorker _backend(
          Uint8List bytes, List<int>? populatedRanges, int? imageCacheBytes) =>
      pdfRenderWorkerPoolSize > 1
          ? PdfPooledRenderWorker(bytes, pdfRenderWorkerPoolSize,
              copySource: false,
              populatedRanges: populatedRanges,
              imageCacheBytes: imageCacheBytes)
          : startRenderWorker(bytes,
              populatedRanges: populatedRanges,
              imageCacheBytes: imageCacheBytes);

  /// The raw platform worker, NOT wrapped in [PdfCachingRenderWorker]. Test-
  /// only: for exercising the inner queue/cancel/priority contract, which the
  /// cache is designed to short-circuit (a cached page never re-enters the
  /// queue). Production code uses [start]. (No `@visibleForTesting` annotation
  /// because this library stays Flutter-free so the web worker can compile via
  /// `dart compile js` without pulling in Flutter.)
  static PdfRenderWorker startUncached(Uint8List bytes,
          {List<int>? populatedRanges, int? imageCacheBytes}) =>
      startRenderWorker(bytes,
          populatedRanges: populatedRanges, imageCacheBytes: imageCacheBytes);

  /// Warms the platform render worker ahead of a document, so its startup cost
  /// overlaps whatever the user is doing (choosing or loading a file) instead of
  /// blocking the first render. On the web this fetches, compiles, and boots the
  /// ~1 MB worker script now (~1.45 s on a phone, #450); a later [start] adopts
  /// the pre-booted worker and only hands off the document (a few tens of ms).
  /// No-op on native (isolate spawn is cheap) and where no worker is configured.
  ///
  /// [count] defaults to [pdfRenderWorkerPoolSize]. Safe to call more than once
  /// (tops the pool up rather than doubling it) and safe even when a worker is
  /// never used - drop the unadopted workers with [disposePrewarm].
  static void prewarm({int? count}) =>
      prewarmRenderWorkers(count ?? pdfRenderWorkerPoolSize);

  /// Terminates any prewarmed-but-unadopted workers ([prewarm]).
  static void disposePrewarm() => disposePrewarmedRenderWorkers();

  /// Records page [pageIndex] off-thread and returns its replayable command
  /// buffer (image XObjects decoded off-thread and attached), or null when the
  /// page can't be offloaded - it draws an inline image (`BI .. ID .. EI`,
  /// which can name a page-resource colour space the stream can't reach), the
  /// worker failed or was disposed, or this platform has no worker - and the
  /// caller must render the page locally.
  ///
  /// [annotations] mirrors `PdfPageRenderer.renderPicture`'s flag: when false
  /// the page's annotations are left out of the recording.
  ///
  /// [priority] orders the worker's single queue - lower is served first, so
  /// the on-screen page (0) preempts background prefetch (1) even though the
  /// isolate processes one page at a time.
  ///
  /// [imagePixelRatio] (screen pixels per page point, device pixel ratio
  /// included) caps each decoded image to display resolution before it is
  /// serialized - see `serializeCommands`'s `maxImagePixelRatio`. Pass the
  /// resolution the page will be shown at; a raster-heavy CAD sheet then ships
  /// a display-sized underlay instead of its native 100+ megapixels. Null
  /// leaves images at native resolution.
  ///
  /// [decodeImages] false records the page's vector/text but ships its images
  /// un-decoded (just their streams), or as placeholders when an image is not
  /// self-contained enough to serialize. The buffer comes back fast even on a
  /// page whose raster underlay takes seconds to decode - the fast first pass
  /// of progressive rendering. The caller replays it with
  /// `PdfPageRenderer.pictureFromCommands(includeImages: false)` to paint the
  /// linework immediately, then records again with [decodeImages] true for the
  /// images. Default true (decode in the worker, the normal full render).
  ///
  /// [imageDecodeRegion] is a PDF page-space rectangle for a transient
  /// deep-zoom/detail render. When set with [decodeImages] true, the worker
  /// may decode only the intersecting source pixels of each image draw
  /// (rotated and skewed placements included) and retarget their transforms
  /// to that crop. Full-page cached renders must leave this null; a
  /// region-specific buffer is only correct for rasterizing that same visible
  /// slice.
  ///
  /// [onPartial], when supplied on a full-page decoding record ([decodeImages]
  /// true), receives progressive linework prefixes as the worker walks the page
  /// (#564) - see [PdfPartialRecordSink]. Backends that do not stream partials
  /// (the null fallback, the web worker until its twin lands, and - until the
  /// caching wrapper's shared-stream dedup is in - a [PdfCachingRenderWorker])
  /// simply never call it; the final result is unaffected either way.
  ///
  /// [decodeGate], when supplied, is consulted with the reply's command count
  /// after it arrives and before it is decoded on this isolate - see
  /// [PdfRecordDecodeGate]. Backends with nothing to decode (the null
  /// fallback) ignore it.
  Future<List<PdfRenderCommand>?> record(
    int pageIndex, {
    bool annotations = true,
    Set<String> hiddenAnnotationSubtypes = const {},
    int priority = 0,
    double? imagePixelRatio,
    bool decodeImages = true,
    int? commandLimit,
    PdfRect? imageDecodeRegion,
    PdfPartialRecordSink? onPartial,
    PdfRecordDecodeGate? decodeGate,
  });

  /// Drops any QUEUED (not yet started) [record] request for [pageIndex] at
  /// [priority], completing its future with null - as if the page had declined
  /// to a local render. A cheap no-op when nothing matches.
  ///
  /// In-flight preemption is handled separately: when a higher-priority
  /// [record] arrives while a lower-priority one is executing, the worker
  /// cancels the in-flight job cooperatively (via [PdfCancellationToken]) and
  /// serves the urgent request next. This method only clears the queue.
  ///
  /// The point is to cancel prefetch the user has scrolled past: a page that
  /// left the viewport before its turn came no longer needs decoding, and
  /// leaving its request queued would make the worker spend its next slot - and
  /// ship a multi-megabyte decoded buffer - for a page nobody is looking at,
  /// delaying the page that is. The caller that abandons a cancelled result
  /// must not fall back to a local interpret (the work would be wasted);
  /// [PdfPageView] does this by abandoning when it is unmounted or superseded.
  void cancel(int pageIndex, {int priority = 0});

  /// Releases completed reusable command records for [pageIndex].
  ///
  /// Most callers should keep the cache warm. A caller that has promoted the
  /// same command graph into a longer-lived retained scene can drop the
  /// duplicate cache ownership explicitly; backends without a main-side
  /// record cache inherit this no-op.
  void releaseCachedPage(int pageIndex) {}

  /// Bins page [pageIndex]'s sparse strips off-thread for the exact device
  /// geometry a strip-routed zoom settle is about to rasterize, returning a
  /// [StripPlan] the caller feeds to `StripPdfDevice(precomputed:)` (via
  /// `PdfRetainedScene.rasterizeStrips(stripPlan:)`), or null when the page
  /// can't be binned off-thread - the platform has no worker, the worker
  /// failed/was disposed/was cancelled, or the page declines - and the
  /// caller bins locally.
  ///
  /// [pageToDevice] is the six coefficients (a, b, c, d, e, f) of the
  /// page-space -> device-pixel [PdfMatrix] the consuming device will be
  /// constructed with (the scene's own zoom/region transform); they round-
  /// trip bit-exactly, so the device's stale-plan guard can compare them
  /// with `==`. [deviceWidth]/[deviceHeight] are the strip viewport in
  /// pixels and [pixelRatio] the ratio baked into the matrix.
  ///
  /// [annotations] must match the recording the caller's retained scene was
  /// built from - the worker re-records the page in its own isolate
  /// (interpretation is deterministic, so the command list matches the
  /// scene's) and replays it through a headless strip binner.
  /// [slugGlyphs] additionally routes eligible embedded-outline text into
  /// worker-transferable curve-atlas batches for a transform-time picture.
  ///
  /// [priority] shares [record]'s queue ordering; the default 0 is the
  /// on-screen page - a zoom settle IS the visible page, so it preempts
  /// background prefetch exactly like a visible record.
  ///
  /// The base implementation declines (null) for platforms and wrappers that
  /// do not offload strip binning. Native isolates and Web Workers override
  /// it; the unsupported-platform stub inherits the fallback.
  Future<StripPlan?> binStrips(
    int pageIndex, {
    required bool annotations,
    Set<String> hiddenAnnotationSubtypes = const {},
    required List<double> pageToDevice,
    required int deviceWidth,
    required int deviceHeight,
    required double pixelRatio,
    bool slugGlyphs = false,
    int priority = 0,
  }) async =>
      null;

  /// Records a region-detail command buffer and bins that exact buffer for a
  /// strip-routed deep-zoom patch in one worker job.
  ///
  /// A separate [record] followed by [binStrips] pays two queue/transfer
  /// round trips and, because one platform worker serves jobs serially, the
  /// two waits stack. This combined request decodes images for
  /// [imageDecodeRegion] at [pixelRatio], bins the resulting commands for the
  /// supplied device geometry, and returns both together. Replaying
  /// [PdfStripDetail.commands] with [PdfStripDetail.plan] therefore preserves
  /// painter order while giving the detail patch region-resolution images.
  ///
  /// The base implementation declines. Native isolates and Web Workers
  /// override it; unsupported platforms keep the base-scene strip fallback.
  Future<PdfStripDetail?> recordStripDetail(
    int pageIndex, {
    required bool annotations,
    Set<String> hiddenAnnotationSubtypes = const {},
    required List<double> pageToDevice,
    required int deviceWidth,
    required int deviceHeight,
    required double pixelRatio,
    required PdfRect imageDecodeRegion,
    int priority = 0,
  }) async =>
      null;

  /// Builds page [pageIndex]'s region-replay spatial index off-thread and ships
  /// it back reconstructed, or null when the page can't be offloaded (this
  /// platform has no worker, the worker failed/declined, or the page's content
  /// can't round-trip through the command codec).
  ///
  /// The worker re-records the page in its own isolate through the same
  /// deterministic transcript the retained scene was built from (like
  /// [binStrips]), builds [PdfRegionReplayIndex.build] against it with the
  /// caller-supplied [maxCommands]/[buildGrid] (the caller's escalation policy),
  /// and serializes the result across the seam. Because the transcript matches
  /// byte-for-byte, the index's unit indices line up with the caller's scene.
  /// The point (issue #384): that grid build is ~O(commands) of pure command-
  /// bounds arithmetic — no `dart:ui` — so it belongs off the UI isolate, which
  /// is where the last ~210 ms first-deep-zoom freeze on a dense CAD page lived.
  ///
  /// [annotations] must match the recording the scene was built from.
  /// [priority] shares the queue ordering with [record]/[binStrips].
  ///
  /// The base implementation declines. Native isolates and Web Workers override
  /// it; unsupported platforms keep the caller's in-isolate build.
  Future<PdfRegionReplayIndex?> buildRegionIndex(
    int pageIndex, {
    required bool annotations,
    Set<String> hiddenAnnotationSubtypes = const {},
    required int maxCommands,
    required bool buildGrid,
    int priority = 0,
  }) async =>
      null;

  /// Extracts [pageIndex]'s text off the UI isolate for search and hover (#396).
  /// [PdfTextExtractor.extract] is pure Dart, so a heavy page's extraction (a
  /// full content walk) freezes a frame when it runs on the UI thread; a worker
  /// moves it off. [priority] shares the queue ordering with [record].
  ///
  /// The base implementation declines. The native isolate backend overrides it;
  /// unsupported platforms (and the web worker until its twin lands) keep the
  /// caller's in-isolate extraction.
  Future<PdfPageText?> extractText(int pageIndex, {int priority = 0}) async =>
      null;

  /// Raises the priority of an existing text extraction without submitting
  /// another walk. A foreground search uses this when it joins speculative
  /// text preparation. Lower numbers are more urgent; this never demotes work
  /// or starts an extraction when none is pending. Custom backends may ignore
  /// the hint. Both built-in worker backends update queued/in-flight requests.
  void promoteTextExtraction(int pageIndex, {int priority = 0}) {}

  /// Whether this backend can bind a browser-owned zero-copy page surface.
  ///
  /// True only for a live Web Worker (and wrappers/pools containing one).
  bool get supportsPageSurfaces => false;

  /// Transfers an opaque browser canvas to this worker and binds it for the
  /// lifetime of the returned session. Native and unsupported backends return
  /// null. [pageIndex] lets a pool bind a base canvas and its deep-zoom region
  /// to the same worker, reusing that worker's transcript and image samples.
  /// See [PdfPageSurfaceSession] for the correctness-gated fallback.
  PdfPageSurfaceSession? createPageSurface(
    Object surface, {
    int? pageIndex,
  }) =>
      null;

  /// Whether [rasterizeRegion] can answer: a live Web Worker, or a wrapper or
  /// pool holding one.
  bool get supportsRegionRaster => false;

  /// Paints one page slice on the worker and returns the finished pixels as a
  /// browser `ImageBitmap`, behind the opaque [Object] seam.
  ///
  /// Null when the backend has no browser canvas or the page uses a command
  /// its Canvas2D painter does not cover; the caller then rasterizes the slice
  /// itself. The caller owns the returned bitmap.
  Future<Object?> rasterizeRegion(
    int pageIndex, {
    required bool annotations,
    Set<String> hiddenAnnotationSubtypes = const {},
    required PdfPageSurfaceRegion region,
    required int pageColor,
    int? rotation,
    int priority = 0,
  }) =>
      Future.value();

  /// Drops any QUEUED (not yet started) [binStrips] request for [pageIndex]
  /// at [priority], completing its future with null - and, on the native
  /// isolate backend, also preempts a matching IN-FLIGHT bin cooperatively
  /// so the worker abandons the stale geometry mid-walk (its future resolves
  /// null too). Superseded settles and overtaken speculative bins call this
  /// so the worker bins the geometry the user is actually looking at instead
  /// of a stale one; the abandoning caller must not fall back to a local bin
  /// for the superseded settle (PdfPageView's generation guard takes care of
  /// that). Unlike [cancel], the in-flight preemption is safe here because
  /// strip plans are never shared between callers (the caching wrapper
  /// passes bins straight through).
  void cancelBinStrips(int pageIndex, {int priority = 0}) {}

  /// Whether this backend can absorb an [updateRevision] in place instead of
  /// being torn down and restarted on every edit. The native isolate backend
  /// does; so does the web backend once its worker has opened the document and
  /// advertised the 'update' message (an older worker bundle does not); the
  /// wrappers forward it. The null fallback does not, so its host restarts the
  /// worker on a revision change as before.
  bool get supportsRevisionUpdate => false;

  /// Feeds one append-only editor revision into the worker's already-open
  /// document instead of disposing and restarting it, then invalidates the
  /// worker's cached renders for the [changedPages] only.
  ///
  /// Revisions are byte prefixes of one growing buffer, so a page the edit did
  /// not touch is byte-identical across the boundary: keeping the worker (and
  /// its decoded-image, transcript, and record caches) alive turns "every
  /// visible page re-warms from cold on every pen stroke" into "only the edited
  /// page re-renders".
  ///
  /// The worker holds the bytes of the revision it currently reflects. To reach
  /// the new revision it keeps that buffer's first [baseLength] bytes (the
  /// shared prefix) and appends [appendedBytes], giving a buffer [newLength]
  /// bytes long ([newLength] == [baseLength] + `appendedBytes.length`). A pure
  /// undo therefore passes empty [appendedBytes] with [baseLength] ==
  /// [newLength] (the worker just re-reads a shorter prefix it already holds).
  ///
  /// [changedPages] are the pages whose rendering the transition changed; null
  /// means every page may have changed (the worker clears its per-page caches).
  ///
  /// The base implementation is a no-op (see [supportsRevisionUpdate]).
  void updateRevision(
    int baseLength,
    Uint8List appendedBytes,
    int newLength,
    Set<int>? changedPages,
  ) {}

  /// [updateRevision] given the whole new revision rather than only its tail:
  /// [revisionBytes] is the complete revision (its length is the new length),
  /// and its first [baseLength] bytes are the prefix the worker already holds.
  /// [PdfRenderWorkerHost] feeds edits through this.
  ///
  /// [revisionBytes] is typically a view into the edit session's grow-only
  /// buffer, and that buffer is written in place: the session always writes
  /// just past its current revision, so after an undo the next edit
  /// overwrites the undone revisions' bytes. The bytes *inside* the view still
  /// stay unchanged until the next revision is fed in. Only an undo followed
  /// by a new edit reaches bytes an earlier view covered, and the controller
  /// notifies (and the host syncs) the undo before that edit lands. An
  /// override may keep [revisionBytes] until the next revision arrives (the
  /// pool's lazy urgent lane opens it rather than rebuilding a private
  /// full-document copy per edit), and must copy anything it needs longer.
  ///
  /// The default copies out the tail and forwards to [updateRevision], so a
  /// backend that implements only [updateRevision] keeps working unchanged.
  void updateRevisionTo(
    Uint8List revisionBytes,
    int baseLength,
    Set<int>? changedPages,
  ) {
    updateRevision(baseLength, _revisionTail(revisionBytes, baseLength),
        revisionBytes.length, changedPages);
  }

  /// Whether this worker actually offloads. False for the null fallback, so
  /// callers can skip the round-trip and render locally without asking.
  bool get isActive;

  /// The unified [PdfRenderTrace] for the most recently completed job, or null
  /// when no job has finished or this backend does not collect timings.
  ///
  /// This is the "one call on the worker" that surfaces the end-to-end per-phase
  /// breakdown - the worker's half (parse/interpret/serialize/decode/bin) plus
  /// the main-isolate transfer and deserialize this backend completed. Only the
  /// web backend populates it, and only while [PdfPerfLog] is enabled, so it
  /// stays free in ordinary rendering. Prefer [PdfRenderTrace.captureOffThread]
  /// for a deterministic, backend-independent measurement.
  PdfRenderTrace? get lastRenderTrace => null;

  /// Asks the worker to release the memory it keeps for reuse - its
  /// decoded-image cache and its document's decoded-stream cache - without
  /// disturbing anything in flight: later records just decode again, to the
  /// same bytes. [PdfCachingRenderWorker] calls it on memory pressure (see
  /// [PdfCacheRegistry.addPressureListener]). The default does nothing.
  void trimMemory() {}

  /// Tears the worker down (kills the isolate, fails pending requests with
  /// null). Idempotent.
  void dispose();
}

/// A private copy of [revision]'s bytes past [baseLength] - the append an
/// [PdfRenderWorker.updateRevision] carries. Copied because the queued update
/// may ship after the session has overwritten that range (see
/// [PdfRenderWorker.updateRevisionTo]). Empty for an undo.
Uint8List _revisionTail(Uint8List revision, int baseLength) =>
    revision.length > baseLength
        ? Uint8List.fromList(Uint8List.sublistView(revision, baseLength))
        : Uint8List(0);

/// Fans [record] calls across a fixed set of platform workers so up to N pages
/// decode at once instead of one at a time. A single worker serializes every
/// page; on a document whose sheets are each a multi-second image decode that
/// makes the tail crawl. Spreading the work across a pool drains it ~N× faster -
/// the visible burst on load and the background prefetch alike.
///
/// New records are dispatched to the least-loaded active worker, where load is
/// the number of queued or in-flight records this pool has handed that worker.
/// A static `page % N` mapping is used only as the tie-break/fallback, so a
/// cluster of heavy pages that would all hash to one worker can spill onto idle
/// siblings. While a `(page, priority)` record is outstanding, later records for
/// the same pair reuse its worker; [cancel] routes through that lease table so
/// it still reaches the worker holding the queued request.
///
/// Speculative work (priority greater than zero) may occupy at most N−1 active
/// workers. The final idle lane is left available for a visible request: pure
/// Dart image decoding is synchronous, so a worker inside a large JPEG cannot
/// observe a cooperative cancellation message until the expensive decode
/// returns. This dynamic reservation adds no worker or document copy, and it
/// disappears for a one-worker pool. Priority zero and negative priorities are
/// foreground and may use the whole pool.
///
/// Each worker opens its own copy of the document, but the pool does NOT hand
/// each one a private snapshot: it makes ONE read-only copy of the source bytes
/// and seeds every worker (and the lazy urgent one-off lane) from that single
/// instance. Both platform backends copy the buffer internally before handing
/// it to their isolate/worker - native `TransferableTypedData.fromList` copies into
/// external memory, web copies into a `SharedArrayBuffer` or a transferred
/// `ArrayBuffer` - and neither detaches the view it was given, so one shared
/// snapshot is safe. That drops the pool's own source-byte footprint from N+1
/// copies (a private per-worker copy plus the urgent copy) to exactly one; each
/// worker's materialized copy inside its own isolate is unavoidable and
/// unchanged. A caller whose buffer contents never change under the worker can
/// drop even that one copy with `copySource: false` (see the factory), which
/// [startPdfRenderWorker] does - so the pool then adds zero source-byte copies
/// of its own beyond what each isolate must materialize. Size the pool to the
/// platform via [pdfRenderWorkerPoolSize].
///
/// Normally wrapped in a [PdfCachingRenderWorker] (see [PdfRenderWorker.start]),
/// which dedups concurrent requests for one page - so the cache, not the pool,
/// prevents the same page being decoded by its worker twice at once.
///
/// Ultra-urgent records (currently the long-jump preview, priority -2000)
/// bypass the ordinary pool through a lazily-created one-off worker. A page
/// jump should not wait behind several already-started background records that
/// cannot receive cancellation until their synchronous parse step yields.
class PdfPooledRenderWorker extends PdfRenderWorker {
  /// Starts [size] platform workers, all seeded from ONE read-only snapshot of
  /// [bytes] (see the class doc - the backends copy internally, so the pool
  /// keeps just this single source-byte copy instead of one per worker). [size]
  /// is clamped to at least 1; a pool of 1 is just a single worker with this
  /// routing wrapper.
  ///
  /// [copySource] defaults to true: the pool takes its own `Uint8List.fromList`
  /// snapshot so it is decoupled from a caller that may mutate its buffer. Pass
  /// false when the caller guarantees the *contents* of [bytes] don't change
  /// until it feeds the pool its next revision (a view of the edit session's
  /// current revision qualifies - see [PdfRenderWorker.updateRevisionTo]); the
  /// pool then seeds directly from [bytes], saving a full-document-sized
  /// allocation on every (re)start - worth ~one document copy per worker
  /// generation on the big files #359 makes common.
  /// [populatedRanges] is copied with the shared snapshot; if omitted, the map
  /// attached to [bytes] is inherited. [imageCacheBytes] is each worker's
  /// decoded-image cache budget (null: the platform default).
  factory PdfPooledRenderWorker(Uint8List bytes, int size,
          {bool copySource = true,
          List<int>? populatedRanges,
          int? imageCacheBytes}) =>
      PdfPooledRenderWorker._shared(
        _prepareSource(bytes, copySource, populatedRanges),
        size,
        imageCacheBytes == null
            ? startRenderWorker
            : (bytes) =>
                startRenderWorker(bytes, imageCacheBytes: imageCacheBytes),
      );

  /// Test seam: a pool that spawns its workers through [spawn] instead of the
  /// platform [startRenderWorker], so the byte-sharing contract - every worker
  /// (and the urgent lane) seeded from the SAME snapshot instance, no private
  /// per-worker copy - can be asserted with fakes that capture the bytes they
  /// are handed.
  factory PdfPooledRenderWorker.withSpawner(
    Uint8List bytes,
    int size,
    PdfRenderWorker Function(Uint8List) spawn, {
    bool copySource = true,
    List<int>? populatedRanges,
  }) =>
      PdfPooledRenderWorker._shared(
          _prepareSource(bytes, copySource, populatedRanges), size, spawn);

  static Uint8List _prepareSource(
      Uint8List bytes, bool copySource, List<int>? populatedRanges) {
    final ranges = renderWorkerPopulatedRanges(bytes, populatedRanges);
    final shared = copySource ? Uint8List.fromList(bytes) : bytes;
    // Every lane (including the lazy urgent lane) inherits this one snapshot's
    // map when startRenderWorker constructs its platform init payload.
    if (ranges != null) cosSparseBufferRanges[shared] = ranges;
    return shared;
  }

  /// Seeds every worker and the urgent lane from the already-owned [shared]
  /// snapshot (the factories above copy the caller's bytes once into it).
  PdfPooledRenderWorker._shared(
    Uint8List shared,
    int size,
    PdfRenderWorker Function(Uint8List) spawn,
  )   : _spawnWorker = spawn,
        _urgentBytes = shared,
        _workers = List.generate(
          size < 1 ? 1 : size,
          (_) => spawn(shared),
          growable: false,
        ) {
    _loads = List.filled(_workers.length, 0);
  }

  /// Test seam: a pool over already-constructed [workers], so the routing and
  /// teardown can be exercised with fakes instead of real platform workers.
  PdfPooledRenderWorker.fromWorkers(List<PdfRenderWorker> workers)
      : assert(workers.isNotEmpty),
        _spawnWorker = startRenderWorker,
        _urgentBytes = null,
        _workers = List.of(workers, growable: false) {
    _loads = List.filled(_workers.length, 0);
  }

  static const int _urgentPriority = -2000;

  // Spawns one platform worker over a byte view. The real [startRenderWorker]
  // in production; a fake in [PdfPooledRenderWorker.withSpawner] tests. Used for
  // the lazy urgent lane too, so it also shares the pool's one snapshot.
  final PdfRenderWorker Function(Uint8List) _spawnWorker;

  // The bytes a lazily-created one-off urgent worker opens - the same snapshot
  // instance the pool workers were seeded from. Kept at the current revision by
  // [updateRevisionTo] (which adopts the host's view of it) or [updateRevision]
  // (which has to rebuild it) so a long-jump preview after an edit opens the
  // edited document, not the stale spawn snapshot. Null in the test seam.
  Uint8List? _urgentBytes;
  final List<PdfRenderWorker> _workers;

  @override
  int get concurrentRecordCapacity => _workers.length;
  late final List<int> _loads;
  late final List<int> _surfaceLoads = List.filled(_workers.length, 0);
  final _routes = <(int, int), _PoolRoute>{};
  final _pageWorkers = <int, int>{};
  PdfRenderWorker? _urgentWorker;

  /// The static mapping used for a tie/fallback. Negative indices (none are
  /// expected) map through [int.abs] so routing never throws.
  int _staticWorkerIndex(int pageIndex) => pageIndex.abs() % _workers.length;

  int _leastLoadedWorker(int pageIndex, {int priority = 0}) {
    if (_workers.length == 1) return 0;
    final anyActive = _workers.any((worker) => worker.isActive);
    final fallback = _staticWorkerIndex(pageIndex);

    var eligible = <int>[
      for (var i = 0; i < _workers.length; i++)
        if (!anyActive || _workers[i].isActive) i,
    ];
    if (priority > 0 && eligible.length > 1) {
      final busy = [
        for (final i in eligible)
          if (_loads[i] > 0) i
      ];
      // Once speculative work occupies N-1 lanes, queue more of it on those
      // lanes instead of consuming the last idle worker. The next foreground
      // record sees that zero load and spills there immediately.
      if (busy.length >= eligible.length - 1 && busy.isNotEmpty) {
        eligible = busy;
      }
    }

    var best = -1;
    int? bestLoad;
    for (final i in eligible) {
      final load = _loads[i];
      if (bestLoad == null || load < bestLoad) {
        best = i;
        bestLoad = load;
      }
    }
    if (best < 0) return fallback;

    // When the preferred static worker is tied for least-loaded, keep using it.
    // That preserves the old distribution in balanced cases while still spilling
    // away from a hot modulo class.
    if (eligible.contains(fallback) && _loads[fallback] == bestLoad) {
      return fallback;
    }
    return best;
  }

  int _lease(int pageIndex, int priority) {
    final key = (pageIndex, priority);
    final existing = _routes[key];
    final worker =
        existing?.worker ?? _workerForPage(pageIndex, priority: priority);
    _loads[worker]++;
    if (existing != null) {
      existing.count++;
    } else {
      _routes[key] = _PoolRoute(worker);
    }
    return worker;
  }

  void _release(int pageIndex, int priority, int worker) {
    if (_loads[worker] > 0) _loads[worker]--;
    final key = (pageIndex, priority);
    final route = _routes[key];
    if (route == null || route.worker != worker) return;
    route.count--;
    if (route.count <= 0) _routes.remove(key);
  }

  PdfRenderWorker _cancelWorkerFor(int pageIndex, int priority) {
    final route = _routes[(pageIndex, priority)];
    if (route != null) return _workers[route.worker];
    return _workers[_workerForPage(pageIndex, priority: priority)];
  }

  int _workerForPage(int pageIndex, {int priority = 0}) {
    if (priority == 0) {
      // A visible request for a page already being speculatively recorded must
      // reach that same worker. Its priority-0 enqueue preempts the lower-
      // priority walk, which the transcript cache suspends and resumes; moving
      // to the reserved idle lane would throw away that partial and cold-parse
      // the page from byte zero. Foreground work for a DIFFERENT page still
      // spills to the idle lane below.
      for (final entry in _routes.entries) {
        if (entry.key.$1 == pageIndex &&
            entry.key.$2 > 0 &&
            entry.value.count > 0 &&
            _workers[entry.value.worker].isActive) {
          _pageWorkers[pageIndex] = entry.value.worker;
          return entry.value.worker;
        }
      }
    }
    final existing = _pageWorkers[pageIndex];
    if (existing != null && _workers[existing].isActive) {
      if (_wouldConsumeReservedIdle(existing, priority)) {
        final worker = _leastLoadedWorker(pageIndex, priority: priority);
        _pageWorkers[pageIndex] = worker;
        return worker;
      }
      // Stickiness buys a transcript hit: the sticky worker holds this page's
      // warm caches, so a repeat record on it is near-free, while a cold
      // worker re-records the page. Abandon that only when the page would
      // otherwise queue behind unrelated work - i.e. another active worker
      // has strictly lower load. Equal load keeps the sticky worker: a
      // transcript miss is never worth paying to break a tie.
      var alternative = -1;
      for (var i = 0; i < _workers.length; i++) {
        if (i == existing || !_workers[i].isActive) continue;
        final load = _loads[i];
        if (alternative < 0 || load < _loads[alternative]) {
          alternative = i;
        }
      }
      if (alternative >= 0 && _loads[alternative] < _loads[existing]) {
        _pageWorkers[pageIndex] = alternative;
        return alternative;
      }
      return existing;
    }
    final worker = _leastLoadedWorker(pageIndex, priority: priority);
    _pageWorkers[pageIndex] = worker;
    return worker;
  }

  bool _wouldConsumeReservedIdle(int worker, int priority) {
    if (priority <= 0 || _loads[worker] != 0 || _workers.length <= 1) {
      return false;
    }
    final active = <int>[
      for (var i = 0; i < _workers.length; i++)
        if (_workers[i].isActive) i,
    ];
    if (active.length <= 1 || !active.contains(worker)) return false;
    final busy = active.where((i) => _loads[i] > 0).length;
    return busy >= active.length - 1;
  }

  /// The pool can offload while any worker is still alive; a worker that dies
  /// (e.g. its watchdog gave up) only takes its own share of pages down to local
  /// rendering, the rest keep offloading.
  @override
  bool get isActive =>
      _workers.any((w) => w.isActive) || (_urgentWorker?.isActive ?? false);

  @override
  bool get supportsPageSurfaces =>
      _workers.any((worker) => worker.supportsPageSurfaces);

  @override
  PdfPageSurfaceSession? createPageSurface(
    Object surface, {
    int? pageIndex,
  }) {
    // Bind the canvas to one capable ordinary worker for life. Surface sessions
    // are long-lived, so include their count beside transient record load when
    // balancing; otherwise every canvas created while the pool is idle would
    // stick to worker zero. The returned session never migrates because a
    // transferred OffscreenCanvas cannot hop between workers.
    var worker = pageIndex == null ? -1 : (_pageWorkers[pageIndex] ?? -1);
    if (worker >= 0 &&
        (!_workers[worker].isActive ||
            !_workers[worker].supportsPageSurfaces)) {
      worker = -1;
    }
    int? bestLoad;
    if (worker < 0) {
      for (var i = 0; i < _workers.length; i++) {
        final candidate = _workers[i];
        if (!candidate.isActive || !candidate.supportsPageSurfaces) continue;
        final load = _loads[i] + _surfaceLoads[i];
        if (bestLoad == null || load < bestLoad) {
          worker = i;
          bestLoad = load;
        }
      }
    }
    if (worker < 0) return null;

    if (pageIndex != null) _pageWorkers[pageIndex] = worker;
    final session = _workers[worker].createPageSurface(
      surface,
      pageIndex: pageIndex,
    );
    if (session == null) return null;
    _surfaceLoads[worker]++;
    return _PooledPageSurfaceSession(session, () {
      if (_surfaceLoads[worker] > 0) _surfaceLoads[worker]--;
    });
  }

  @override
  bool get supportsRegionRaster =>
      _workers.any((worker) => worker.supportsRegionRaster);

  /// Follows the page's stable affinity like [binStrips]: the worker that
  /// recorded the page holds its transcript and decoded images.
  @override
  Future<Object?> rasterizeRegion(
    int pageIndex, {
    required bool annotations,
    Set<String> hiddenAnnotationSubtypes = const {},
    required PdfPageSurfaceRegion region,
    required int pageColor,
    int? rotation,
    int priority = 0,
  }) =>
      _workers[_workerForPage(pageIndex, priority: priority)].rasterizeRegion(
        pageIndex,
        annotations: annotations,
        hiddenAnnotationSubtypes: hiddenAnnotationSubtypes,
        region: region,
        pageColor: pageColor,
        rotation: rotation,
        priority: priority,
      );

  /// The most recent trace across the pool's workers. Best-effort: a pool
  /// serves pages on several workers at once, so this is whichever worker most
  /// recently reported one, useful for a spot check rather than attribution.
  @override
  PdfRenderTrace? get lastRenderTrace {
    for (final worker in _workers) {
      final trace = worker.lastRenderTrace;
      if (trace != null) return trace;
    }
    return _urgentWorker?.lastRenderTrace;
  }

  @override
  Future<List<PdfRenderCommand>?> record(
    int pageIndex, {
    bool annotations = true,
    Set<String> hiddenAnnotationSubtypes = const {},
    int priority = 0,
    double? imagePixelRatio,
    bool decodeImages = true,
    int? commandLimit,
    PdfRect? imageDecodeRegion,
    PdfPartialRecordSink? onPartial,
    PdfRecordDecodeGate? decodeGate,
  }) async {
    final urgent = _urgentWorkerFor(priority);
    if (urgent != null) {
      return urgent.record(
        pageIndex,
        annotations: annotations,
        hiddenAnnotationSubtypes: hiddenAnnotationSubtypes,
        priority: priority,
        imagePixelRatio: imagePixelRatio,
        decodeImages: decodeImages,
        commandLimit: commandLimit,
        imageDecodeRegion: imageDecodeRegion,
        onPartial: onPartial,
        decodeGate: decodeGate,
      );
    }
    final worker = _lease(pageIndex, priority);
    var leased = true;
    void release() {
      if (!leased) return;
      leased = false;
      _release(pageIndex, priority, worker);
    }

    try {
      return await _workers[worker].record(
        pageIndex,
        annotations: annotations,
        hiddenAnnotationSubtypes: hiddenAnnotationSubtypes,
        priority: priority,
        imagePixelRatio: imagePixelRatio,
        decodeImages: decodeImages,
        commandLimit: commandLimit,
        imageDecodeRegion: imageDecodeRegion,
        onPartial: onPartial,
        // A reply waiting at its gate no longer occupies the worker: hand the
        // lease back so routing does not count a parked decode as load.
        decodeGate: decodeGate == null
            ? null
            : (count) {
                release();
                return decodeGate(count);
              },
      );
    } finally {
      release();
    }
  }

  @override
  void cancel(int pageIndex, {int priority = 0}) {
    final urgent = _urgentWorkerFor(priority, start: false);
    if (urgent != null) {
      urgent.cancel(pageIndex, priority: priority);
      return;
    }
    _cancelWorkerFor(pageIndex, priority).cancel(pageIndex, priority: priority);
  }

  /// Strip binning follows the page's stable worker affinity, not the current
  /// least-loaded worker: each worker keeps a small command cache (plus the
  /// process-global glyph/shape strip caches) warm for the pages it has
  /// binned, and a zoom session hammers ONE page with a fresh geometry per
  /// settle - stable affinity turns every settle after the first into a
  /// command-cache hit, while least-loaded routing would scatter the
  /// settles across workers and re-record the page on each of them.
  @override
  Future<StripPlan?> binStrips(
    int pageIndex, {
    required bool annotations,
    Set<String> hiddenAnnotationSubtypes = const {},
    required List<double> pageToDevice,
    required int deviceWidth,
    required int deviceHeight,
    required double pixelRatio,
    bool slugGlyphs = false,
    int priority = 0,
  }) =>
      _workers[_workerForPage(pageIndex, priority: priority)].binStrips(
        pageIndex,
        annotations: annotations,
        hiddenAnnotationSubtypes: hiddenAnnotationSubtypes,
        pageToDevice: pageToDevice,
        deviceWidth: deviceWidth,
        deviceHeight: deviceHeight,
        pixelRatio: pixelRatio,
        slugGlyphs: slugGlyphs,
        priority: priority,
      );

  @override
  Future<PdfStripDetail?> recordStripDetail(
    int pageIndex, {
    required bool annotations,
    Set<String> hiddenAnnotationSubtypes = const {},
    required List<double> pageToDevice,
    required int deviceWidth,
    required int deviceHeight,
    required double pixelRatio,
    required PdfRect imageDecodeRegion,
    int priority = 0,
  }) =>
      _workers[_workerForPage(pageIndex, priority: priority)].recordStripDetail(
        pageIndex,
        annotations: annotations,
        hiddenAnnotationSubtypes: hiddenAnnotationSubtypes,
        pageToDevice: pageToDevice,
        deviceWidth: deviceWidth,
        deviceHeight: deviceHeight,
        pixelRatio: pixelRatio,
        imageDecodeRegion: imageDecodeRegion,
        priority: priority,
      );

  @override
  void cancelBinStrips(int pageIndex, {int priority = 0}) =>
      _workers[_workerForPage(pageIndex, priority: priority)].cancelBinStrips(
        pageIndex,
        priority: priority,
      );

  /// Region-index builds follow the page's stable worker affinity like
  /// [binStrips]: both re-record the page, so the second request hits the same
  /// worker's warm command cache instead of re-recording on a different one.
  @override
  Future<PdfRegionReplayIndex?> buildRegionIndex(
    int pageIndex, {
    required bool annotations,
    Set<String> hiddenAnnotationSubtypes = const {},
    required int maxCommands,
    required bool buildGrid,
    int priority = 0,
  }) =>
      _workers[_workerForPage(pageIndex, priority: priority)].buildRegionIndex(
        pageIndex,
        annotations: annotations,
        hiddenAnnotationSubtypes: hiddenAnnotationSubtypes,
        maxCommands: maxCommands,
        buildGrid: buildGrid,
        priority: priority,
      );

  @override
  Future<PdfPageText?> extractText(int pageIndex, {int priority = 0}) =>
      _workers[_workerForPage(pageIndex, priority: priority)]
          .extractText(pageIndex, priority: priority);

  @override
  void promoteTextExtraction(int pageIndex, {int priority = 0}) {
    // Text preparation can have background affinity. Do not route again at
    // foreground priority: find the existing request without moving it.
    for (final worker in _workers) {
      worker.promoteTextExtraction(pageIndex, priority: priority);
    }
  }

  @override
  bool get supportsRevisionUpdate =>
      _workers.every((worker) => worker.supportsRevisionUpdate);

  @override
  void updateRevision(
    int baseLength,
    Uint8List appendedBytes,
    int newLength,
    Set<int>? changedPages,
  ) {
    for (final worker in _workers) {
      worker.updateRevision(baseLength, appendedBytes, newLength, changedPages);
    }
    // Roll the urgent-worker seed bytes forward to the new revision and drop
    // any live one-off worker so the next long-jump preview reopens the edited
    // document instead of the snapshot it was spawned on. Only the tail is to
    // hand here, so the seed is rebuilt as a full copy on the calling (UI)
    // isolate - [updateRevisionTo] skips that.
    final urgentBytes = _urgentBytes;
    if (urgentBytes != null &&
        baseLength <= urgentBytes.length &&
        newLength == baseLength + appendedBytes.length) {
      final next = Uint8List(newLength);
      next.setRange(0, baseLength, urgentBytes);
      next.setRange(baseLength, newLength, appendedBytes);
      _rollUrgentBytes(next, baseLength);
    }
    _urgentWorker?.dispose();
    _urgentWorker = null;
  }

  @override
  void updateRevisionTo(
    Uint8List revisionBytes,
    int baseLength,
    Set<int>? changedPages,
  ) {
    final newLength = revisionBytes.length;
    // One tail copy, shared by every platform worker (each ships it to its
    // isolate at dispatch).
    final appended = _revisionTail(revisionBytes, baseLength);
    for (final worker in _workers) {
      worker.updateRevision(baseLength, appended, newLength, changedPages);
    }
    // The urgent lane seeds from the caller's view of the revision itself:
    // its bytes hold until the next revision arrives here, and a spawn copies
    // them synchronously. Rebuilding a private copy instead cost a
    // full-document allocation + copy on the UI isolate per edit/undo/redo
    // (10+ ms on a 60 MB file), and kept one extra document resident.
    if (_urgentBytes != null && baseLength <= newLength) {
      _rollUrgentBytes(revisionBytes, baseLength);
    }
    _urgentWorker?.dispose();
    _urgentWorker = null;
  }

  // Makes [next] - the revision reached from the current urgent seed by keeping
  // its first [baseLength] bytes - the new seed, carrying the seed's
  // sparse-buffer holes over (the map is keyed by buffer identity).
  void _rollUrgentBytes(Uint8List next, int baseLength) {
    final ranges = renderWorkerRevisionRanges(
        cosSparseBufferRanges[_urgentBytes!], baseLength, next.length);
    if (ranges != null) cosSparseBufferRanges[next] = ranges;
    _urgentBytes = next;
  }

  /// Every lane trims, the lazy urgent lane included.
  @override
  void trimMemory() {
    for (final worker in _workers) {
      worker.trimMemory();
    }
    _urgentWorker?.trimMemory();
  }

  @override
  void dispose() {
    _routes.clear();
    _pageWorkers.clear();
    for (var i = 0; i < _loads.length; i++) {
      _loads[i] = 0;
      _surfaceLoads[i] = 0;
    }
    for (final worker in _workers) {
      worker.dispose();
    }
    _urgentWorker?.dispose();
    _urgentWorker = null;
  }

  PdfRenderWorker? _urgentWorkerFor(int priority, {bool start = true}) {
    if (priority > _urgentPriority) return null;
    final existing = _urgentWorker;
    if (existing != null) {
      if (existing.isActive) return existing;
      existing.dispose();
      _urgentWorker = null;
    }
    final bytes = _urgentBytes;
    if (!start || bytes == null) return null;
    // No defensive copy: the backend copies synchronously as it spawns, and
    // _urgentBytes' contents hold until the next revision replaces it (see
    // updateRevisionTo), so the urgent worker can share the pool's snapshot
    // like the ordinary workers do.
    return _urgentWorker = _spawnWorker(bytes);
  }
}

class _PoolRoute {
  _PoolRoute(this.worker);

  final int worker;
  int count = 1;
}

class _PooledPageSurfaceSession extends PdfPageSurfaceSession {
  _PooledPageSurfaceSession(this._inner, this._onDispose);

  final PdfPageSurfaceSession _inner;
  final void Function() _onDispose;
  bool _disposed = false;

  @override
  Future<bool> render(
    int pageIndex, {
    required bool annotations,
    Set<String> hiddenAnnotationSubtypes = const {},
    required int width,
    required int height,
    required int pageColor,
    PdfPageSurfaceRegion? region,
    int? rotation,
    int priority = 0,
  }) =>
      _inner.render(
        pageIndex,
        annotations: annotations,
        hiddenAnnotationSubtypes: hiddenAnnotationSubtypes,
        width: width,
        height: height,
        pageColor: pageColor,
        region: region,
        rotation: rotation,
        priority: priority,
      );

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _inner.dispose();
    _onDispose();
  }
}

// The second slot is the annotation selection: whether annotations are drawn,
// and the hidden-subtype set as a stable string (see
// [hiddenAnnotationSubtypesKey]) so a toggle never reuses a stale buffer.
typedef _RecordCacheKey = (
  int,
  (bool, String),
  bool,
  int,
  int?,
  _RegionBucket?
);

/// Wraps a [PdfRenderWorker] with an LRU cache of completed [record] results,
/// keyed by (page, annotations + hidden subtypes, decodeImages, image-ratio
/// bucket,
/// command-limit, image-decode-region when decoded image bytes are present).
/// The lazy
/// page list recycles a [PdfPageView]'s State when it scrolls out of view and
/// re-creates it on the way back, dropping the State's cached picture - so
/// without this every scroll-back re-asks the worker to decode the page from
/// scratch (a multi-second inflate + colour-convert on a raster-heavy CAD
/// sheet, observed re-running ~7× for one page during a single scroll). A
/// page's bytes don't change under the worker (it holds a fixed snapshot), so
/// a completed buffer stays valid for the worker's whole life - caching it
/// makes a revisit a map lookup instead of a re-decode. The cache lives on the
/// worker, so it is shared across every recycled page widget and dies with the
/// worker (a new document opens a new worker, hence a fresh cache).
///
/// Bounded by total decoded image bytes ([budgetBytes]); the least-recently
/// used entries evict first. A single buffer larger than the whole budget (a
/// huge large-format sheet) is not cached at all rather than evicting
/// everything else for one page.
///
/// In-flight requests are also deduplicated: a second record for a key whose
/// decode is still running shares that pending future instead of starting a
/// new decode. This is the dominant win on a fast scroll - the render
/// scheduler re-grants the same window of pages every ~2s while the worker is
/// still chewing through the first batch (each heavy page is a multi-second
/// decode), so a completion-only cache never gets the chance to intercept; the
/// requests pile up before any finishes. Sharing the in-flight future collapses
/// those repeats into one decode per page. A scrolled-away page is cancelled
/// for every sharer at once, which is correct - none of them want it any more.
class PdfCachingRenderWorker extends PdfRenderWorker
    implements PdfMemoryPressureListener {
  PdfCachingRenderWorker(
    this._inner, {
    int? budgetBytes,
    int? maxEntries,
    int? maxRetainedCommands,
  })  : _budgetBytes = budgetBytes ?? pdfRenderWorkerCacheBudgetBytes,
        _maxEntries = math.max(1, maxEntries ?? pdfRenderWorkerCacheMaxEntries),
        _maxRetainedCommands = math.max(
          1,
          maxRetainedCommands ?? pdfRenderWorkerCacheMaxRetainedCommands,
        ) {
    // The workers' own decode caches live in other isolates, where the
    // registry's cache clear cannot reach: a pressure signal forwards to them
    // through [trimMemory].
    PdfCacheRegistry.instance.addPressureListener(this);
  }

  final PdfRenderWorker _inner;

  @override
  int get concurrentRecordCapacity => _inner.concurrentRecordCapacity;

  final int _budgetBytes;

  /// Hard cap on retained records, bounding the weight-0 (image-free /
  /// vector-first) records the byte budget cannot see. See
  /// [pdfRenderWorkerCacheMaxEntries].
  final int _maxEntries;

  /// Command-slot cap for records retained on the UI/main isolate. See
  /// [pdfRenderWorkerCacheMaxRetainedCommands].
  final int _maxRetainedCommands;

  // The shared budgeted LRU: bounded by decoded image bytes ([_budgetBytes])
  // and, so the weight-0 vector-first records the byte budget can't see stay
  // bounded on a long scroll (#283), by entry count ([_maxEntries]). Byte
  // eviction skips weight-0 records, a single record bigger than the whole
  // budget is rejected outright (rejectOversize) rather than starving every
  // reusable buffer - all handled once in PdfBudgetedCache. Registered with
  // PdfCacheRegistry so a memory-pressure signal reaches the record cache too
  // (it used to be deaf to pressure).
  int _retainedCommandCount = 0;
  bool _disposed = false;

  late final PdfBudgetedCache<_RecordCacheKey, _CachedRecord> _cache =
      PdfBudgetedCache<_RecordCacheKey, _CachedRecord>(
    weigher: (record) => record.weight,
    disposer: (record) => _retainedCommandCount -= record.commandWeight,
    maxWeight: _budgetBytes,
    maxEntries: _maxEntries,
    rejectOversize: true,
    clearsUnderMemoryPressure: true,
    debugLabel: 'render-record',
  );
  // Keys whose decode is running now, so concurrent requests share one decode
  // (and, when the dispatcher opted in, one progressive partial stream - #564).
  final _inflight = <_RecordCacheKey, _InflightRecord>{};

  // Revision-invalidation epochs. A decode dispatched before an edit that
  // touched its page must not store its now-stale result: the worker's document
  // has moved on under it. Each [updateRevision] bumps [_epoch] and stamps the
  // pages it invalidated (or [_globalInvalidatedAt] for an all-pages revision);
  // a decode captures the epoch at dispatch and stores only if its page was not
  // invalidated since.
  int _epoch = 0;
  int _globalInvalidatedAt = 0;
  final Map<int, int> _pageInvalidatedAt = {};

  int _invalidationEpochFor(int page) =>
      math.max(_globalInvalidatedAt, _pageInvalidatedAt[page] ?? 0);

  @override
  bool get supportsRevisionUpdate => _inner.supportsRevisionUpdate;

  @override
  void updateRevision(
    int baseLength,
    Uint8List appendedBytes,
    int newLength,
    Set<int>? changedPages,
  ) {
    _invalidateRevision(changedPages);
    _inner.updateRevision(baseLength, appendedBytes, newLength, changedPages);
  }

  @override
  void updateRevisionTo(
    Uint8List revisionBytes,
    int baseLength,
    Set<int>? changedPages,
  ) {
    _invalidateRevision(changedPages);
    _inner.updateRevisionTo(revisionBytes, baseLength, changedPages);
  }

  void _invalidateRevision(Set<int>? changedPages) {
    _epoch++;
    if (changedPages == null) {
      _globalInvalidatedAt = _epoch;
      _pageInvalidatedAt.clear();
      _cache.clear();
      _inflight.clear();
    } else {
      for (final page in changedPages) {
        _pageInvalidatedAt[page] = _epoch;
      }
      _cache.evictWhere((key) => changedPages.contains(key.$1));
      _inflight.removeWhere((key, _) => changedPages.contains(key.$1));
    }
  }

  @override
  bool get isActive => _inner.isActive;

  @override
  bool get supportsPageSurfaces => _inner.supportsPageSurfaces;

  @override
  PdfPageSurfaceSession? createPageSurface(
    Object surface, {
    int? pageIndex,
  }) =>
      _inner.createPageSurface(surface, pageIndex: pageIndex);

  @override
  bool get supportsRegionRaster => _inner.supportsRegionRaster;

  @override
  Future<Object?> rasterizeRegion(
    int pageIndex, {
    required bool annotations,
    Set<String> hiddenAnnotationSubtypes = const {},
    required PdfPageSurfaceRegion region,
    required int pageColor,
    int? rotation,
    int priority = 0,
  }) =>
      _inner.rasterizeRegion(
        pageIndex,
        annotations: annotations,
        hiddenAnnotationSubtypes: hiddenAnnotationSubtypes,
        region: region,
        pageColor: pageColor,
        rotation: rotation,
        priority: priority,
      );

  @override
  PdfRenderTrace? get lastRenderTrace => _inner.lastRenderTrace;

  /// Decoded image bytes currently retained by completed cached records.
  ///
  /// This is intentionally the same weight used for eviction, not a full heap
  /// estimate. It gives callers a cheap signal for whether speculative warming
  /// is likely to evict useful full-image records before they are reused.
  int get cachedBytes => _cache.weight;

  /// Maximum decoded image bytes this cache tries to retain.
  int get cacheBudgetBytes => _budgetBytes;

  /// Records currently retained (both weight-bearing and weight-0).
  int get cachedEntryCount => _cache.length;

  /// Maximum records this cache retains regardless of weight.
  int get cacheMaxEntries => _maxEntries;

  /// Command slots currently retained by completed cached records.
  int get cachedRetainedCommandCount => _retainedCommandCount;

  /// Maximum command slots this cache retains, except that one oversize
  /// most-recent record is protected.
  int get cacheMaxRetainedCommands => _maxRetainedCommands;

  /// Fraction of [cacheBudgetBytes] currently occupied by decoded image data.
  double get cachePressure {
    if (_budgetBytes <= 0) return 1;
    return (_cache.weight / _budgetBytes).clamp(0.0, 1.0).toDouble();
  }

  /// [onPartial] streams the backend's progressive linework prefixes (#564)
  /// through the dedup: the caller that *dispatches* a key's decode wires the
  /// backend's partials into a shared [_InflightRecord], and every concurrent
  /// caller for that key that also passed a sink is fanned the same stream. A
  /// late joiner (one that arrives after some partials have already landed)
  /// replays the buffered prefixes on subscribe, so it is never behind, then
  /// receives the rest live. Streaming is enabled only when the *dispatching*
  /// caller opts in: if the caller that starts the decode passes no sink, the
  /// backend is never asked for partials (so an all-null production workload
  /// stays byte-identical - the common visible-page record is the dispatcher and
  /// carries the sink), and a later joiner then only awaits the shared final.
  @override
  Future<List<PdfRenderCommand>?> record(
    int pageIndex, {
    bool annotations = true,
    Set<String> hiddenAnnotationSubtypes = const {},
    int priority = 0,
    double? imagePixelRatio,
    bool decodeImages = true,
    int? commandLimit,
    PdfRect? imageDecodeRegion,
    PdfPartialRecordSink? onPartial,
    PdfRecordDecodeGate? decodeGate,
  }) {
    if (!_inner.isActive) {
      return _inner.record(
        pageIndex,
        annotations: annotations,
        hiddenAnnotationSubtypes: hiddenAnnotationSubtypes,
        priority: priority,
        imagePixelRatio: imagePixelRatio,
        decodeImages: decodeImages,
        commandLimit: commandLimit,
        imageDecodeRegion: imageDecodeRegion,
        decodeGate: decodeGate,
      );
    }
    final effectiveCommandLimit = decodeImages ? null : commandLimit;
    final effectiveRegion = decodeImages ? imageDecodeRegion : null;
    final key = (
      pageIndex,
      (
        annotations,
        annotations
            ? hiddenAnnotationSubtypesKey(hiddenAnnotationSubtypes)
            : '',
      ),
      decodeImages,
      _ratioBucket(imagePixelRatio),
      effectiveCommandLimit,
      _regionBucket(effectiveRegion),
    );
    final hit = _takeCached(key);
    if (hit != null) {
      return Future.value(hit.commands);
    }
    if (key.$6 != null) {
      final reusable = _takeCachedWeightless(_withoutRegion(key));
      if (reusable != null) return Future.value(reusable.commands);
    }
    final pending = _inflight[key];
    if (pending != null) {
      // A decode for this key is already running: share its final future, and -
      // if this caller wants partials and the dispatcher enabled streaming -
      // subscribe (replaying any already-emitted prefixes first).
      if (onPartial != null) pending.subscribe(onPartial);
      if (priority < pending.priority) {
        // In-flight dedup must not turn a speculative record into a priority
        // inversion. Re-dispatch the SAME key at the foreground priority: the
        // pooled backend keeps it on the page's current worker, whose queue
        // then preempts/suspends the low-priority walk. Every waiter remains
        // attached to [pending], so both the warmer and visible page complete
        // from the promoted result rather than starting independent UI work.
        final oldPriority = pending.priority;
        _inner.cancel(pageIndex, priority: oldPriority);
        _dispatchInflight(
          pending,
          key,
          pageIndex,
          annotations: annotations,
          hiddenAnnotationSubtypes: hiddenAnnotationSubtypes,
          priority: priority,
          imagePixelRatio: imagePixelRatio,
          decodeImages: decodeImages,
          imageDecodeRegion: effectiveRegion,
          dispatchEpoch: _epoch,
          streamPartials: onPartial != null,
          decodeGate: decodeGate,
        );
      }
      return pending.future;
    }
    // Fresh dispatch. Register the record BEFORE starting the decode so a partial
    // the backend emits synchronously (a fake, or a fast page) has a live sink
    // target, and so a concurrent joiner on a later turn finds it.
    final record = _InflightRecord(priority);
    _inflight[key] = record;
    if (onPartial != null) record.subscribe(onPartial);
    _dispatchInflight(
      record,
      key,
      pageIndex,
      annotations: annotations,
      hiddenAnnotationSubtypes: hiddenAnnotationSubtypes,
      priority: priority,
      imagePixelRatio: imagePixelRatio,
      decodeImages: decodeImages,
      imageDecodeRegion: effectiveRegion,
      dispatchEpoch: _epoch,
      streamPartials: onPartial != null,
      decodeGate: decodeGate,
    );
    // Clear the slot only if it still holds THIS record. An updateRevision may
    // have dropped the entry mid-decode and a newer request re-populated it; a
    // stale decode's completion must not evict the fresh in-flight record, or
    // the dedup breaks and the page is decoded redundantly.
    record.future.whenComplete(() {
      if (identical(_inflight[key], record)) _inflight.remove(key);
    });
    return record.future;
  }

  void _dispatchInflight(
    _InflightRecord record,
    _RecordCacheKey key,
    int pageIndex, {
    required bool annotations,
    Set<String> hiddenAnnotationSubtypes = const {},
    required int priority,
    required double? imagePixelRatio,
    required bool decodeImages,
    required PdfRect? imageDecodeRegion,
    required int dispatchEpoch,
    required bool streamPartials,
    PdfRecordDecodeGate? decodeGate,
  }) {
    final dispatch = record.beginDispatch(priority);
    _recordAndStore(
      key,
      pageIndex,
      annotations: annotations,
      hiddenAnnotationSubtypes: hiddenAnnotationSubtypes,
      priority: priority,
      imagePixelRatio: imagePixelRatio,
      decodeImages: decodeImages,
      imageDecodeRegion: imageDecodeRegion,
      dispatchEpoch: dispatchEpoch,
      isCurrent: () =>
          identical(_inflight[key], record) && record.isCurrent(dispatch),
      // Ask the backend for partials only when the dispatching caller opted
      // in. Promotion preserves all existing subscribers on [record].
      onPartial: streamPartials ? record.emit : null,
      decodeGate: decodeGate,
    ).then(
      (commands) {
        if (record.isCurrent(dispatch)) record.complete(commands);
      },
      onError: (Object error, StackTrace stackTrace) {
        if (record.isCurrent(dispatch)) {
          record.completeError(error, stackTrace);
        }
      },
    );
  }

  Future<List<PdfRenderCommand>?> _recordAndStore(
    _RecordCacheKey key,
    int pageIndex, {
    required bool annotations,
    Set<String> hiddenAnnotationSubtypes = const {},
    required int priority,
    required double? imagePixelRatio,
    required bool decodeImages,
    required PdfRect? imageDecodeRegion,
    required int dispatchEpoch,
    required bool Function() isCurrent,
    PdfPartialRecordSink? onPartial,
    PdfRecordDecodeGate? decodeGate,
  }) async {
    final timeout = pdfRenderWorkerRecordTimeout;
    // Set once the backend's reply has arrived and is waiting at the gate:
    // the worker answered, so the watchdog below has nothing to catch.
    var replied = false;
    final pending = _inner.record(
      pageIndex,
      annotations: annotations,
      hiddenAnnotationSubtypes: hiddenAnnotationSubtypes,
      priority: priority,
      imagePixelRatio: imagePixelRatio,
      decodeImages: decodeImages,
      commandLimit: key.$5,
      imageDecodeRegion: imageDecodeRegion,
      onPartial: onPartial,
      // Every caller of this key shares the one reply, so the dispatcher's gate
      // only ever delays its decode. The cache adds the one veto it is sure
      // of: a dispatch superseded while it waited is discarded below anyway,
      // so it is not decoded at all.
      decodeGate: decodeGate == null
          ? null
          : (count) async {
              replied = true;
              return await decodeGate(count) && isCurrent();
            },
    );
    final commands = await pending.timeout(
      timeout,
      onTimeout: () {
        // A reply parked at its decode gate (a long scroll) is not a wedge.
        if (replied) return pending;
        // A promoted low-priority dispatch can outlive the foreground result.
        // Its watchdog must not tear down the healthy worker generation.
        if (!isCurrent()) return null;
        _inner.cancel(pageIndex, priority: priority);
        _inner.dispose();
        return null;
      },
    );
    // Skip storing a result whose page was invalidated by a revision update
    // after this decode was dispatched: the worker's document has moved on,
    // so the buffer is stale and must not be cached (a later request would
    // hit it and paint pre-edit content).
    if (commands != null &&
        isCurrent() &&
        _invalidationEpochFor(pageIndex) <= dispatchEpoch) {
      final (:bytes, :commandWeight) = _measureRecord(commands);
      final storeKey = key.$6 != null && bytes == 0 ? _withoutRegion(key) : key;
      _store(storeKey, commands, bytes, commandWeight);
    }
    return commands;
  }

  @override
  void cancel(int pageIndex, {int priority = 0}) =>
      _inner.cancel(pageIndex, priority: priority);

  @override
  void releaseCachedPage(int pageIndex) {
    _cache.evictWhere((key) => key.$1 == pageIndex);
    _inner.releaseCachedPage(pageIndex);
  }

  /// Pure passthrough - strip plans are never cached. A plan is only valid
  /// for the exact zoom/region matrix it was binned for, and every settle
  /// carries a fresh one, so a cache entry could never be re-used (and a
  /// CAD-sheet plan is tens of MB the LRU would evict real records for).
  @override
  Future<StripPlan?> binStrips(
    int pageIndex, {
    required bool annotations,
    Set<String> hiddenAnnotationSubtypes = const {},
    required List<double> pageToDevice,
    required int deviceWidth,
    required int deviceHeight,
    required double pixelRatio,
    bool slugGlyphs = false,
    int priority = 0,
  }) =>
      _inner.binStrips(
        pageIndex,
        annotations: annotations,
        hiddenAnnotationSubtypes: hiddenAnnotationSubtypes,
        pageToDevice: pageToDevice,
        deviceWidth: deviceWidth,
        deviceHeight: deviceHeight,
        pixelRatio: pixelRatio,
        slugGlyphs: slugGlyphs,
        priority: priority,
      );

  /// Pure passthrough: region details are transient and geometry-specific,
  /// like strip plans, so retaining them in the full-page record LRU would
  /// evict reusable page buffers for data that cannot be reused.
  @override
  Future<PdfStripDetail?> recordStripDetail(
    int pageIndex, {
    required bool annotations,
    Set<String> hiddenAnnotationSubtypes = const {},
    required List<double> pageToDevice,
    required int deviceWidth,
    required int deviceHeight,
    required double pixelRatio,
    required PdfRect imageDecodeRegion,
    int priority = 0,
  }) =>
      _inner.recordStripDetail(
        pageIndex,
        annotations: annotations,
        hiddenAnnotationSubtypes: hiddenAnnotationSubtypes,
        pageToDevice: pageToDevice,
        deviceWidth: deviceWidth,
        deviceHeight: deviceHeight,
        pixelRatio: pixelRatio,
        imageDecodeRegion: imageDecodeRegion,
        priority: priority,
      );

  @override
  void cancelBinStrips(int pageIndex, {int priority = 0}) =>
      _inner.cancelBinStrips(pageIndex, priority: priority);

  /// Pure passthrough. The retained scene memoizes the index it receives for
  /// its whole life, so a second identical build never reaches the worker;
  /// caching the (multi-MB on a dense page) index in the record LRU would only
  /// evict reusable page buffers for data the scene already holds.
  @override
  Future<PdfRegionReplayIndex?> buildRegionIndex(
    int pageIndex, {
    required bool annotations,
    Set<String> hiddenAnnotationSubtypes = const {},
    required int maxCommands,
    required bool buildGrid,
    int priority = 0,
  }) =>
      _inner.buildRegionIndex(
        pageIndex,
        annotations: annotations,
        hiddenAnnotationSubtypes: hiddenAnnotationSubtypes,
        maxCommands: maxCommands,
        buildGrid: buildGrid,
        priority: priority,
      );

  @override
  Future<PdfPageText?> extractText(int pageIndex, {int priority = 0}) =>
      _inner.extractText(pageIndex, priority: priority);

  @override
  void promoteTextExtraction(int pageIndex, {int priority = 0}) =>
      _inner.promoteTextExtraction(pageIndex, priority: priority);

  /// Forwards to the backend (every pool lane). The record cache here is a
  /// registered [PdfBudgetedCache], which memory pressure clears on its own.
  @override
  void trimMemory() => _inner.trimMemory();

  @override
  void dispose() {
    _disposed = true;
    PdfCacheRegistry.instance.removePressureListener(this);
    _cache.dispose();
    _inflight.clear();
    _inner.dispose();
  }

  _CachedRecord? _takeCached(_RecordCacheKey key) => _cache.take(key);

  /// Reuses a full-page (region-less) record for a region request only when it
  /// carries no decoded bytes: a weight-0 vector-first buffer covers any region
  /// unchanged, while a weight-bearing full-page buffer decoded at a different
  /// resolution must not stand in for a region decode.
  _CachedRecord? _takeCachedWeightless(_RecordCacheKey key) =>
      _cache.weightOf(key) == 0 ? _cache.take(key) : null;

  void _store(
    _RecordCacheKey key,
    List<PdfRenderCommand> commands,
    int weight,
    int commandWeight,
  ) {
    if (_disposed || weight > _budgetBytes) return;
    // PdfBudgetedCache applies every bound: it rejects a single record bigger
    // than the whole budget outright (rejectOversize - one page must not starve
    // every reusable buffer), evicts the least-recently-used weight-bearing
    // buffers under the byte budget (skipping the costless weight-0 vector-first
    // buffers), and caps total record count so those weight-0 buffers still stay
    // bounded on a long scroll (#283) - never evicting the record just inserted.
    _retainedCommandCount += commandWeight;
    _cache.put(key, _CachedRecord(commands, weight, commandWeight));
    // The decoded-byte and entry-count trims above cannot see a dense
    // image-free command graph. Apply a third LRU bound over recursive command
    // slots, protecting the record just inserted even when it alone is larger
    // than the budget. This mirrors PdfWorkerTranscriptCache and prevents a
    // CAD navigation run from pinning several 300k-700k-command pages here.
    while (_cache.length > 1 && _retainedCommandCount > _maxRetainedCommands) {
      _cache.evict(_cache.keys.first);
    }
    if (PdfPerfLog.enabled) {
      PdfPerfLog.log(
        'record-cache store page=${key.$1} bytes=${_cache.weight}/$_budgetBytes '
        'commands=$_retainedCommandCount/$_maxRetainedCommands '
        'entries=${_cache.length}/$_maxEntries',
      );
    }
  }

  /// Quantises the image-pixel ratio so tiny per-frame jitter (a 1px layout
  /// wobble) still hits the cache, while a real zoom step lands in a new
  /// bucket. Null (vector-first pass, no decode) gets its own bucket.
  static int _ratioBucket(double? ratio) =>
      ratio == null ? -1 : (ratio * 8).round();

  static _RegionBucket? _regionBucket(PdfRect? region) =>
      region == null ? null : _RegionBucket(region);

  static _RecordCacheKey _withoutRegion(_RecordCacheKey key) =>
      (key.$1, key.$2, key.$3, key.$4, key.$5, null);

  /// Measures a buffer's decoded image bytes and recursive command-slot weight
  /// in a single traversal. Recurses soft-mask groups and tiled cells, matching
  /// what the worker actually decoded and retained.
  static ({int bytes, int commandWeight}) _measureRecord(
      List<PdfRenderCommand> commands) {
    var bytes = 0;
    var commandWeight = 0;
    void walk(List<PdfRenderCommand> cmds) {
      commandWeight += cmds.length;
      for (final c in cmds) {
        if (c is PdfDrawImageCommand) {
          final d = c.request.decoded;
          if (d != null) bytes += d.width * d.height * 4;
        } else if (c is PdfEndSoftMaskedCommand) {
          walk(c.maskCommands);
        } else if (c is PdfDrawTiledCellCommand) {
          // The cell's decoded images and commands are retained once, not per tile.
          walk(c.cellCommands);
        }
      }
    }

    walk(commands);
    return (bytes: bytes, commandWeight: commandWeight);
  }
}

class _CachedRecord {
  _CachedRecord(this.commands, this.weight, this.commandWeight);
  final List<PdfRenderCommand> commands;
  final int weight;
  final int commandWeight;
}

/// One key's in-flight decode in [PdfCachingRenderWorker]: a single shared final
/// future plus a fan-out of the backend's progressive partial prefixes (#564).
///
/// Concurrent callers for the same page share this: each that passed an
/// `onPartial` sink [subscribe]s, and every partial the backend [emit]s reaches
/// them all. A caller that joins after some partials landed replays the most
/// recent prefix on subscribe, so it is caught up before the live ones resume.
/// When the dispatcher opted out of streaming, no partials are ever emitted and
/// there is nothing to replay - joiners then simply await [future].
class _InflightRecord {
  _InflightRecord(this.priority);

  final _completer = Completer<List<PdfRenderCommand>?>();
  int priority;
  int _dispatch = 0;

  /// The most recent partial, kept so a late [subscribe] can catch a joiner up.
  /// Only the latest is retained, not the whole history: every partial is a
  /// cumulative superset of its predecessors (#564), so the newest one alone
  /// brings a joiner fully current - O(1) memory instead of O(chunks). Present
  /// subscribers still receive every partial live through [emit]. Cleared when
  /// the decode completes (this record is then dropped from the map).
  List<PdfRenderCommand>? _latest;
  final _sinks = <PdfPartialRecordSink>[];
  var _done = false;

  Future<List<PdfRenderCommand>?> get future => _completer.future;

  int beginDispatch(int priority) {
    this.priority = priority;
    return ++_dispatch;
  }

  bool isCurrent(int dispatch) => !_done && dispatch == _dispatch;

  /// Delivers a partial to every current subscriber and retains it as the latest
  /// for late joiners. A no-op once the record has completed (a stray late
  /// partial from a backend that raced its own final must not reach a caller
  /// after its future).
  void emit(List<PdfRenderCommand> partial) {
    if (_done) return;
    _latest = partial;
    // Iterate a copy: a sink that itself calls record() (subscribing another) on
    // this key would otherwise mutate _sinks mid-iteration.
    for (final sink in _sinks.toList(growable: false)) {
      sink(partial);
    }
  }

  /// Adds [sink], first replaying the latest partial (if any) so the joiner is
  /// caught up. Replays synchronously - the caller passed the sink into
  /// record(), so it may fire before that call returns its future.
  void subscribe(PdfPartialRecordSink sink) {
    if (_done) return;
    final latest = _latest;
    if (latest != null) sink(latest);
    _sinks.add(sink);
  }

  void complete(List<PdfRenderCommand>? commands) {
    _done = true;
    _sinks.clear();
    _latest = null;
    if (!_completer.isCompleted) _completer.complete(commands);
  }

  void completeError(Object error, StackTrace stackTrace) {
    _done = true;
    _sinks.clear();
    _latest = null;
    if (!_completer.isCompleted) _completer.completeError(error, stackTrace);
  }
}

class _RegionBucket {
  _RegionBucket(PdfRect region)
      : left = _bucket(region.left),
        bottom = _bucket(region.bottom),
        right = _bucket(region.right),
        top = _bucket(region.top);

  final int left;
  final int bottom;
  final int right;
  final int top;

  static int _bucket(double value) => (value * 4).round();

  @override
  bool operator ==(Object other) =>
      other is _RegionBucket &&
      other.left == left &&
      other.bottom == bottom &&
      other.right == right &&
      other.top == top;

  @override
  int get hashCode => Object.hash(left, bottom, right, top);
}
