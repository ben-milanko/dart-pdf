// ignore_for_file: invalid_use_of_visible_for_testing_member

// Reusable real-world web-performance harness for the dart-pdf viewer/editor.
//
// A standalone Flutter web entrypoint (NOT the shipping app) that fetches a PDF
// over HTTP, mounts the real [PdfViewer]/editing stack, runs one named
// *scenario* workload, and records perf data - so an off-browser driver
// (tool/perf/driver.mjs) can run it headless in real Chrome and get a
// repeatable number. This is the manual `flutter run -d chrome` perf check,
// generalized: one bundle, many workloads, driven entirely from the URL query
// so the prebuilt bundle never needs a rebuild to switch scenario.
//
// Build:  app/tool/perf/build.sh \
//           --dart-define=PDF_PERF_LOG=true
// (tool/perf/build.sh does this for you.)
//
// SCENARIOS (?scenario=<kind>, default `scroll`):
//   scroll  - scroll every page (+ optional zoom-settle + fast-fling pass);
//             frame smoothness and interpret/decode offload. The original
//             workload; its behaviour is byte-for-byte unchanged.
//   open    - cold-open profile: bytes -> PdfDocument.open -> pageCount ->
//             first painted content on a target page (time-to-first-content).
//   search  - full-document text search latency + match count (best-of-N).
//   edit    - apply a batch of annotations (highlight/rectangle/ink) through
//             the real PdfEditingController; incremental-save + appearance-gen
//             cost, revision count, and session-buffer growth.
//   read    - the everyday reading journey: arrive on each page in turn and
//             wait for its SHARP raster, then read back through the pages
//             already visited. Reports the arrival latency itself (p50/p95),
//             split forward (first visit - scheduling) vs back (revisit -
//             retention), which is what "the page takes a moment to appear"
//             actually means.
//   hover   - mouse-move over the page with an editing tool armed: synthetic
//             PointerHoverEvents at frame cadence, measuring the build-phase
//             cost each one provokes (the cursor-overlay work of #403).
//   wheel   - a continuous wheel scroll, the way a reader actually moves
//             through a document: pointer scroll signals at frame cadence,
//             sampling every frame which pages are VISIBLE and which of those
//             are SHARP. Reports the share of visible-page frames that were
//             sharp, how long a page stays soft after coming into view, and
//             the wait after the stream stops - the "scroll two pages, wait
//             half a second" complaint, measured.
//   external - load the real viewer, then expose a deliberately tiny control
//             surface for the Puppeteer PDFium-parity runner. The browser
//             driver performs identical page-jump and zoom journeys against
//             dart-pdf and Chromium's built-in PDF viewer and decides when the
//             run is complete.
//
// Adding a scenario going forward = add one `_drive<Kind>()` method + a `case`
// in `_drive()`, and emit numbers with `_metric(name, value)`. The driver reads
// `window.__perfMetrics()` generically, so NO driver change is needed for a new
// scenario's headline numbers to appear in the summary and the A/B diff.
//
// Tunables (?query, each falling back to a --dart-define default):
//   scenario   scroll|open|search|edit          (default scroll)
//   url        PDF to fetch                      (default /perf.pdf)
//   dwell      scroll: pause on each page, ms    (default 220)
//   maxPages   scroll: cap pages visited, 0=all  (default 0)
//   passes     scroll: full step passes          (default 1)
//   fast       scroll: add a fast-fling pass     (default true)
//   zoom       scroll: zoom-settle cycles/page   (default 0)
//   zoomDwell  scroll: ms between zoom legs      (default 600)
//   targetPage open/scroll: page to profile      (default 0 for open)
//   query      search: text to search for        (default "the")
//   repeat     search: best-of-N internal runs   (default 3)
//   ops        edit: annotations to apply        (default 24)
//   events     hover: pointer-hover events        (default 240)
//   tool       hover: armed tool                  (default ink)
//   imageCacheMb  decoded-image cache budget, MB (default 0 = platform default)
//   workerCacheMb retained worker-record budget, MB (default 0 = package default)
//   rasterCacheMb exact full-page raster budget, MB (default 32; 0 disables)
//   previewWindow pages each side eligible for idle preview warming (default 6)
//   domSurface    present page rasters in a DOM canvas (default false)
//   workerRaster  paint rasters and tiles on the web worker (default false)
//   reuseTiles    show cached tiles when a zoom returns to them (default true)
//   directPicture present bounded retained pictures without toImage (default true)
//   finalFirst    skip bounded intermediate vector raster (default true)
//   outlineBatch  batch adjacent embedded-outline text fills (default true)
//   warmRadius    nearby pages to command/image-warm after ready (default 3)
//   heavyWarm     encoded-content heavy-tail candidate count (default 4)
//   warmImages    include decoded images in command warming (default true)
//   warmHandles   upload warmed images to the platform cache (default false)
//   warmScenes    retain complete warmed scenes/pictures (default true)
//   source        full|range; range uses the public sparse-first HTTP loader
//
// The driver reads these JS globals this installs:
//   window.__perfDone     -> bool, true when the scenario finishes
//   window.__perfError    -> a fatal error string, if the harness threw
//   window.__perfDump()   -> all captured debugPrint/[perf] lines, '\n'-joined
//   window.__perfFrames() -> JSON [{s,b,r,t}] per FrameTiming
//                             (vsync start/build/raster/total milliseconds)
//   window.__perfMetrics() -> JSON {name: number} of this scenario's headline
//                             metrics (the generic surface new scenarios use)
// External mode additionally installs:
//   window.__perfExternalReady / __perfExternalDone
//   window.__perfExternalReadyAt / __perfPageReadyAt(index)
//   window.__perfPageCount() / __perfCurrentPage() / __perfZoom()
//   window.__perfScrollPosition() / __perfScrollToNormalized(fraction)
//   window.__perfBusy() / __perfPageReady(index) / __perfPageVisible(index)
//   window.__perfGoToPage(index) / __perfCenterPage(index)
//   window.__perfSetZoom(scale)
//   window.__perfSetZoomTracked(scale, page) / __perfZoomReadyAt()
//   window.__perfViewSync() / __perfApplyViewSync(json)
//   window.__perfSearch(query) / __perfSearchBusy() / __perfSearchQuery()
//   window.__perfSearchCount()
//   window.__perfFinish()
import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math' as math;
import 'dart:ui' show FramePhase;

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
// This workspace-only benchmark targets the actual interaction layer.
// ignore: implementation_imports
import 'package:dart_pdf_editor/src/editing/editing_overlay.dart';
// PdfRect isn't in the dart_pdf_editor barrel's `show` list; pull it directly
// (app depends on pdf_document). The edit scenarios' annotation coords, and
// editlat's content move.
import 'package:pdf_document/pdf_document.dart'
    show
        PdfAnnotationEditing,
        PdfContentEditing,
        PdfDocument,
        PdfEditor,
        PdfElementKind,
        PdfPageElements,
        PdfRect;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';

// ---------------------------------------------------------------------------
// Tunables - read from the URL query string at runtime (so the driver can vary
// them per run without a rebuild), each falling back to a --dart-define default.
// ---------------------------------------------------------------------------
final Map<String, String> _q = Uri.base.queryParameters;

int _qInt(String key, int fallback) => int.tryParse(_q[key] ?? '') ?? fallback;
bool _qBool(String key, bool fallback) {
  final v = _q[key];
  if (v == null) return fallback;
  return v == '1' || v.toLowerCase() == 'true';
}

final String _scenario = (_q['scenario'] ??
        const String.fromEnvironment('PERF_SCENARIO', defaultValue: 'scroll'))
    .toLowerCase();
final String _pdfUrl = _q['url'] ??
    const String.fromEnvironment('PERF_PDF_URL', defaultValue: '/perf.pdf');
final int _dwellMs = _qInt(
    'dwell', const int.fromEnvironment('PERF_DWELL_MS', defaultValue: 220));
final int _maxPages = _qInt(
    'maxPages', const int.fromEnvironment('PERF_MAX_PAGES', defaultValue: 0));
final int _passes =
    _qInt('passes', const int.fromEnvironment('PERF_PASSES', defaultValue: 1));
final bool _fastPass = _qBool(
    'fast', const bool.fromEnvironment('PERF_FAST_PASS', defaultValue: true));
final int _previewIdleMs = _qInt('previewIdleMs', -1);
final int _previewWindow = _qInt('previewWindow', 6);

/// `?targetPage=N`: the page whose first-content paint the `open` scenario
/// times (and, for `scroll`, an alternate single-page target mode). -1 uses a
/// scenario default (0 for `open`).
final int _targetPage = _qInt('targetPage', -1);

/// `?zoom=N`: after each scroll page dwell, run N zoom-in/out settle cycles
/// (1x -> 3x -> 1x via the controller's setZoom, waiting out the viewer's
/// settle debounce between legs) - the pan/zoom-settle workload. 0 = off.
final int _zoomCycles = _qInt('zoom', 0);

/// `?zoomDwell=MS`: how long each zoom leg is looked at. The default ends a leg
/// before a dense page has its tiles; a reader stays longer.
final int _zoomDwellMs = _qInt('zoomDwell', 600);

/// `?query=` / `?repeat=`: the `search` scenario's needle and best-of-N count.
final String _searchQuery = _q['query'] ??
    const String.fromEnvironment('PERF_QUERY', defaultValue: 'the');
final int _searchRepeat =
    _qInt('repeat', const int.fromEnvironment('PERF_REPEAT', defaultValue: 3));

/// `?ops=`: how many annotations the `edit` scenario applies.
final int _editOps =
    _qInt('ops', const int.fromEnvironment('PERF_OPS', defaultValue: 24));

/// `?events=` / `?tool=`: how many pointer-hover events the `hover` scenario
/// dispatches, and which editing tool is armed while they land (the tools with
/// a painted cursor - ink, eraser, count, stamp - are the interesting ones;
/// `none` arms nothing, for the plain-viewer baseline).
final int _hoverEvents = _qInt(
    'events', const int.fromEnvironment('PERF_EVENTS', defaultValue: 240));

/// `?markups=`: how many mixed markups (rectangles, ink, lines, polygons,
/// text boxes) an editing scenario adds to each of the first two pages before
/// the viewer mounts. The `hover` scenario then reports how long they took to
/// appear.
final int _markups =
    _qInt('markups', const int.fromEnvironment('PERF_MARKUPS'));
final String _hoverToolName = (_q['tool'] ??
        const String.fromEnvironment('PERF_TOOL', defaultValue: 'ink'))
    .toLowerCase();

/// `?warm=`/`?warmBudgetMb=`/`?warmTarget=`: the `warm` scenario's levers.
/// `warm` is the idle full-raster warm mode - `off` (the control arm),
/// `document`, or `nearby` - `warmBudgetMb` is the exact-raster cache budget
/// the warm gets to fill, and `warmTarget` is the page the run navigates to
/// after idling. The two arms differ only in `warm`, so the A/B is the
/// feature itself (#614).
final String _warmMode = (_q['warm'] ?? 'off').toLowerCase();
final int _warmBudgetMb = _qInt('warmBudgetMb', 1024);
final int _warmWindow = _qInt('warmWindow', 3);
final int _warmIdleMs = _qInt('warmIdleMs', 6000);
final int _warmTarget = _qInt('warmTarget', -1);

/// `?wheelPages=` / `?wheelStepPx=` / `?wheelIntervalMs=`: the `wheel`
/// scenario's stream - how many pages' worth of travel, how far each signal
/// scrolls, and how often they are dispatched. The defaults are a brisk
/// two-handed trackpad scroll: 120 px every frame.
final int _wheelPages = _qInt('wheelPages', 8);
final int _wheelStepPx = _qInt('wheelStepPx', 120);
final int _wheelIntervalMs = _qInt('wheelIntervalMs', 16);

/// `?readDwell=`: how long the `read` scenario pauses on a page once it is
/// sharp, imitating a reader. Kept short by default - the measurement is the
/// arrival latency, not the dwell - but non-zero so idle-time work (preview
/// prerender, speculative warm) gets the same chance it gets in the app.
final int _readDwellMs = _qInt('readDwell', 250);

/// `?readSharpTimeoutMs=`: how long the `read` scenario waits for a page's
/// sharp raster before recording a timeout and moving on.
final int _readSharpTimeoutMs = _qInt('readSharpTimeoutMs', 5000);

/// `?rasterCacheMb=`: exact full-page raster budget. Defaults to the package's
/// 32 MiB policy - what a real viewer has - and zero disables retention. The
/// `warm` scenarios override it with `?warmBudgetMb=`, since filling that
/// cache is what they measure.
final int _rasterCacheMb = _qInt('rasterCacheMb', 32);

/// The warm policy the harness mounts its viewer with.
PdfPageRasterWarmPolicy get _warmPolicy => switch (_warmMode) {
      'document' => const PdfPageRasterWarmPolicy.document(),
      'nearby' => PdfPageRasterWarmPolicy.nearby(window: _warmWindow),
      _ => const PdfPageRasterWarmPolicy.disabled(),
    };

/// Decoded-image cache budget, MB. 0 leaves the platform default in place; the
/// driver sweeps it to measure what each budget costs a real tab (issue #281).
final int _imageCacheMb = _qInt('imageCacheMb', 0);

/// Retained worker command-buffer budget, MB. Zero keeps the package default.
/// This isolates CPU transcript retention from the decoded engine-image cache:
/// the real-world memory journey can reduce one without accidentally making
/// every navigation re-upload image pixels.
final int _workerCacheMb = _qInt('workerCacheMb', 0);

/// `?worker=N`: render-worker pool size; `?worker=0` disables the web render
/// worker entirely (`pdfRenderWorkerScriptUrl = null`), forcing every page -
/// interpret AND image decode - onto the main thread. That is the only way to
/// A/B the main-thread `_decodeOne` DCT path on desktop (#458's browser-JPEG
/// fallback): with the worker on, DCT images decode off-thread and the main
/// path never runs. Defaults to the production web policy so the parity
/// harness measures the configuration users actually get; `?worker=N` remains
/// the explicit fixed-pool experiment seam.
final int _workerPool = _qInt('worker', 1);

/// `?perGlyph=1` turns on per-glyph substituted-text composition (#454) so the
/// same build can A/B it: `?perGlyph=0` turns it OFF (whole-run shaping) - watch
/// the interpret line's `replay=`/`shape=` on `scroll-cad-labels`. Default on,
/// matching the app.
final bool _perGlyph = _qBool('perGlyph', true);

// ---------------------------------------------------------------------------
// Capture: every debugPrint line + every frame's timing + scenario metrics.
// ---------------------------------------------------------------------------
final List<String> _lines = <String>[];
final List<FrameTiming> _frames = <FrameTiming>[];
final Map<String, num> _metrics = <String, num>{};

void _record(String line) {
  _lines.add(line);
  // Mirror to the real console too, so a headful run / page.on('console') can
  // watch live. Guarded - console must exist in a browser.
  _consoleLog(line.toJS);
}

/// Publish one scenario metric. It lands in `window.__perfMetrics()` (the
/// generic surface the driver parses) AND as a trace line (so a headful run and
/// the raw dump show it too). New scenarios only need to call this.
void _metric(String name, num value) {
  _metrics[name] = value;
  _record('[perf.metric] $name=$value');
}

@JS('console.log')
external void _consoleLog(JSAny? msg);

// editlat: the web render worker's lifecycle, read from the `webworker` lines
// render_worker_web.dart logs on this thread. A generation is a worker that
// opened the document (a fresh start); an update is an edit it took in place.
int _workerGenerations = 0;
int _workerUpdatesInPlace = 0;
int _workerUpdatesReopened = 0;
int _workerUpdateFailures = 0;

void _countWorkerLifecycle(String line) {
  if (line.contains('webworker ready worker=')) {
    _workerGenerations++;
  } else if (line.contains('webworker update applied')) {
    if (line.contains(' in place ')) {
      _workerUpdatesInPlace++;
    } else {
      _workerUpdatesReopened++;
    }
  } else if (line.contains('webworker update FAILED') ||
      line.contains('webworker update watchdog')) {
    _workerUpdateFailures++;
  }
}

@JS('performance.now')
external double _browserPerformanceNow();

@JS('performance.timeOrigin')
external double get _browserPerformanceTimeOrigin;

double _browserEpochNow() =>
    _browserPerformanceTimeOrigin + _browserPerformanceNow();

@JS('fetch')
external JSPromise<_FetchResponse> _fetch(String url);

extension type _FetchResponse(JSObject _) implements JSObject {
  external int get status;
  external JSPromise<JSArrayBuffer> arrayBuffer();
}

Future<Uint8List> _loadPdf(String url) async {
  final prefetched = globalContext.getProperty('__perfPdfBytesPromise'.toJS);
  if (prefetched != null) {
    try {
      final buffer = await (prefetched as JSPromise<JSArrayBuffer>).toDart;
      return buffer.toDart.asUint8List();
    } catch (_) {
      // The pre-Flutter surface is strictly opportunistic. Its fetch or worker
      // may fail while the ordinary harness fetch still succeeds.
    }
  }
  final resp = await _fetch(url).toDart;
  if (resp.status != 200) {
    throw StateError('GET $url -> HTTP ${resp.status}');
  }
  final buffer = await resp.arrayBuffer().toDart;
  return buffer.toDart.asUint8List();
}

String _framesJson() {
  final out = _frames
      .map((t) => {
            's': t.timestampInMicroseconds(FramePhase.vsyncStart) / 1000.0,
            'b': t.buildDuration.inMicroseconds / 1000.0,
            'r': t.rasterDuration.inMicroseconds / 1000.0,
            't': t.totalSpan.inMicroseconds / 1000.0,
          })
      .toList();
  return jsonEncode(out);
}

void _setGlobal(String name, JSAny? value) =>
    globalContext.setProperty(name.toJS, value);

void main() {
  // The binding must exist before we touch SchedulerBinding.instance.
  WidgetsFlutterBinding.ensureInitialized();

  // Turn on the engine's perf trace and redirect ALL of it into our buffer.
  // Reassigning debugPrint (a mutable foundation global) captures every
  // PdfPerfLog line without the console throttle dropping any under load.
  PdfPerfLog.enabled = true;
  if (_workerCacheMb > 0) {
    pdfRenderWorkerCacheBudgetBytes = _workerCacheMb * 1024 * 1024;
  }
  if (_workerPool <= 0) {
    // Worker off: everything renders on the main thread. #458's A/B lever.
    pdfRenderWorkerScriptUrl = null;
  } else {
    pdfRenderWorkerScriptUrl = 'pdf_render_worker.dart.js';
    pdfRenderWorkerPoolSize = _workerPool;
  }
  _record('[perf] HARNESS workerPool=$_workerPool');
  _record('[perf] HARNESS workerCacheBudget='
      '${pdfRenderWorkerCacheBudgetBytes ~/ (1024 * 1024)}MB');
  CanvasPdfDevice.perGlyphSubstitutedText = _perGlyph;
  _record('[perf] HARNESS perGlyph=$_perGlyph');
  CanvasPdfDevice.batchEmbeddedTextOutlines = _qBool(
    'outlineBatch',
    CanvasPdfDevice.batchEmbeddedTextOutlines,
  );
  _record('[perf] HARNESS outlineBatch='
      '${CanvasPdfDevice.batchEmbeddedTextOutlines}');
  // `?progressive=1`: light up the #564 progressive top-down reveal (the
  // vector-first record streams growing linework prefixes into the preview),
  // so an `open` A/B can measure its first-content win vs the bounded prefix.
  PdfPageView.progressiveStreamingPaint = _qBool(
    'progressive',
    PdfPageView.progressiveStreamingPaint,
  );
  _record(
      '[perf] HARNESS progressive=${PdfPageView.progressiveStreamingPaint}');
  // `?fused=0`: restore the two-record vector-then-image path for an A/B.
  // Production defaults to one decoding record serving both paints.
  PdfPageView.fusedProgressiveRecord = _qBool('fused', true);
  _record('[perf] HARNESS fused=${PdfPageView.fusedProgressiveRecord}');
  // `?earlyPrefixMin=<bytes>`: lower the density gate that both the #527 bounded
  // early prefix and the #564 reveal share, so a portable-corpus page that sits
  // just under the 512 KB production default still engages both - letting the
  // A/B compare them on the same page. 0 leaves the default.
  final earlyMin = _qInt('earlyPrefixMin', 0);
  if (earlyMin > 0) PdfPageView.earlyPrefixMinContentBytes = earlyMin;
  _record('[perf] HARNESS earlyPrefixMin='
      '${PdfPageView.earlyPrefixMinContentBytes}');
  final localFirstMax = _qInt('localFirstMax', -1);
  if (localFirstMax >= 0) {
    PdfPageView.webLocalFirstPaintMaxRawContentBytes = localFirstMax;
  }
  _record('[perf] HARNESS localFirstMax='
      '${PdfPageView.webLocalFirstPaintMaxRawContentBytes}');
  PdfPageView.webDomRasterPresentation = _qBool('domSurface', false);
  PdfPageView.webWorkerRaster = _qBool('workerRaster', false);
  PdfPageView.reuseTilesAfterZoom = _qBool('reuseTiles', true);
  _record('[perf] HARNESS domSurface='
      '${PdfPageView.webDomRasterPresentation}');
  PdfPageView.directPicturePresentation = _qBool(
    'directPicture',
    PdfPageView.directPicturePresentation,
  );
  _record('[perf] HARNESS directPicture='
      '${PdfPageView.directPicturePresentation}');
  // Dense-page strip replay is cross-platform (web plus supported Impeller
  // backends) and materially changes both CAD settle time and retained command
  // memory. Keep a harness-only A/B seam so real-document runs can prove the
  // tradeoff before production defaults move.
  PdfPageView.stripZoomReplay = _qBool(
    'stripZoom',
    PdfPageView.stripZoomReplay,
  );
  _record('[perf] HARNESS stripZoom=${PdfPageView.stripZoomReplay}');
  PdfPageView.retainedZoomReplay = _qBool(
    'retainedReplay',
    PdfPageView.retainedZoomReplay,
  );
  _record('[perf] HARNESS retainedReplay=${PdfPageView.retainedZoomReplay}');
  PdfPageView.retainDenseScenesOffFocus = _qBool(
    'denseScenesOffFocus',
    PdfPageView.retainDenseScenesOffFocus,
  );
  _record('[perf] HARNESS denseScenesOffFocus='
      '${PdfPageView.retainDenseScenesOffFocus}');
  PdfPageView.prioritizeBoundedFinalPicture = _qBool(
    'finalFirst',
    PdfPageView.prioritizeBoundedFinalPicture,
  );
  _record('[perf] HARNESS finalFirst='
      '${PdfPageView.prioritizeBoundedFinalPicture}');
  PdfViewer.speculativePageWarmRadius = _qInt(
    'warmRadius',
    PdfViewer.speculativePageWarmRadius,
  );
  _record('[perf] HARNESS warmRadius='
      '${PdfViewer.speculativePageWarmRadius}');
  PdfViewer.speculativeSerialWarmMaxPages = _qInt(
    'serialWarmMaxPages',
    PdfViewer.speculativeSerialWarmMaxPages,
  );
  _record('[perf] HARNESS serialWarmMaxPages='
      '${PdfViewer.speculativeSerialWarmMaxPages}');
  PdfViewer.speculativeHeavyPageWarmCount = _qInt(
    'heavyWarm',
    PdfViewer.speculativeHeavyPageWarmCount,
  );
  _record('[perf] HARNESS heavyWarm='
      '${PdfViewer.speculativeHeavyPageWarmCount}');
  PdfViewer.speculativePageWarmImages = _qBool(
    'warmImages',
    PdfViewer.speculativePageWarmImages,
  );
  _record('[perf] HARNESS warmImages='
      '${PdfViewer.speculativePageWarmImages}');
  PdfViewer.speculativePageWarmPlatformImages = _qBool(
    'warmHandles',
    PdfViewer.speculativePageWarmPlatformImages,
  );
  _record('[perf] HARNESS warmHandles='
      '${PdfViewer.speculativePageWarmPlatformImages}');
  PdfViewer.speculativePageWarmRetainedScenes = _qBool(
    'warmScenes',
    PdfViewer.speculativePageWarmRetainedScenes,
  );
  _record('[perf] HARNESS warmScenes='
      '${PdfViewer.speculativePageWarmRetainedScenes}');
  debugPrint = (String? message, {int? wrapWidth}) {
    if (message != null) _record(message);
  };
  // editlat counts the viewer's render-worker generations and revision
  // updates from its own PdfPerfLog lines, from the very first worker on.
  if (_scenario == 'editlat') PdfPerfLog.sink = _countWorkerLifecycle;
  final isolated =
      (globalContext['crossOriginIsolated'] as JSBoolean?)?.toDart ?? false;
  _record('[perf] HARNESS scenario=$_scenario crossOriginIsolated=$isolated');
  if (_imageCacheMb > 0) {
    PdfImageCache.instance.maxBytes = _imageCacheMb * 1024 * 1024;
  }
  _record('[perf] HARNESS imageCacheBudget='
      '${PdfImageCache.instance.maxBytes ~/ (1024 * 1024)}MB');
  // The driver samples this alongside the tab's memory, so a run can show the
  // cache's own occupancy against the agent total it drives.
  _setGlobal(
      '__perfImageCacheBytes', (() => PdfImageCache.instance.bytes).toJS);

  // Expose the driver's read surface up front (so a poll never races startup).
  _setGlobal('__perfDone', false.toJS);
  _setGlobal('__perfError', null);
  _setGlobal('__perfScenario', _scenario.toJS);
  _setGlobal('__perfDump', (() => _lines.join('\n').toJS).toJS);
  _setGlobal('__perfFrames', (() => _framesJson().toJS).toJS);
  _setGlobal('__perfMetrics', (() => jsonEncode(_metrics).toJS).toJS);

  // Record every frame's timing (not just jank) so the driver can compute
  // p50/p95/max build times over the whole run.
  SchedulerBinding.instance.addTimingsCallback(_frames.addAll);

  runApp(const _PerfHarnessApp());
}

class _PerfHarnessApp extends StatefulWidget {
  const _PerfHarnessApp();

  @override
  State<_PerfHarnessApp> createState() => _PerfHarnessAppState();
}

class _PerfHarnessAppState extends State<_PerfHarnessApp> {
  final PdfViewerController _viewer = PdfViewerController();
  PdfDocument? _document;
  PdfRenderWorker? _worker;
  PdfHttpByteSource? _source;
  PdfEditingController? _editing;
  String? _error;
  bool _externalDone = false;
  bool _fullyLoaded = false;
  double _fullyLoadedAt = -1;
  int _sourceBytesReceived = 0;
  int _sourceSparseBytes = 0;
  bool _showingSparseSource = false;

  /// The view under test in the `compare` scenario.
  Widget? _comparison;

  /// The scenarios that touch the editor mount the editing stack.
  bool get _isEdit =>
      _scenario == 'edit' ||
      _scenario == 'resize' ||
      _scenario == 'hover' ||
      _scenario == 'editlat' ||
      _scenario == 'toolbar';

  @override
  void initState() {
    super.initState();
    _setGlobal('__perfFullyLoaded', (() => _fullyLoaded.toJS).toJS);
    _setGlobal('__perfFullyLoadedAt', (() => _fullyLoadedAt.toJS).toJS);
    _setGlobal(
        '__perfSourceBytesReceived', (() => _sourceBytesReceived.toJS).toJS);
    _setGlobal('__perfSourceSparseBytes', (() => _sourceSparseBytes.toJS).toJS);
    if (_qBool('deferStart', false)) {
      // Competitive document-open runs start from a live viewer application,
      // not from Flutter/SkWasm process bootstrap. The driver first captures
      // the loading shell (an actual compositor boundary), then calls this
      // one-shot trigger. Navigation remains a separate cold-app diagnostic;
      // the first request is the comparable document-open boundary.
      var started = false;
      _setGlobal(
          '__perfStartDocument',
          (() {
            if (started) return;
            started = true;
            unawaited(_start());
          }).toJS);
    } else {
      unawaited(_start());
    }
  }

  Future<void> _start() async {
    // #450 A/B: warm the render worker up front (web: fetch + compile + boot the
    // worker script) so that cost overlaps the PDF load + parse instead of
    // blocking the first render. Gated on ?prewarm so one bundle measures both
    // arms - default on (matches the app), `?prewarm=0` for the baseline.
    if (_q['prewarm'] != '0') {
      PdfRenderWorker.prewarm();
    }
    // Cold-open stopwatch: covers fetch + parse + worker start + first paint,
    // exactly what a user waits through. Legal here - the harness is tool code,
    // not lib/ (the no-Stopwatch-in-lib rule is about shipping paths).
    final coldOpen = Stopwatch()..start();
    try {
      // First-content timing for `open` is computed driver-side from the
      // PdfPerfLog `[perf <ms>]` timestamps: the target page's first paint is
      // logged in the render-WORKER isolate, which never reaches this isolate's
      // captured lines - only the browser console the driver reads. Emit the
      // same start marker the driver's target machinery keys on, as early as
      // possible so the measured span is a true cold open.
      if (_scenario == 'open') {
        PdfPerfLog.log(
            'HARNESS TARGET start page=${_targetPage < 0 ? 0 : _targetPage}');
      }
      _record('[perf] HARNESS load url=$_pdfUrl');
      if (_q['source'] == 'range' && !_isEdit) {
        await _startRanged(coldOpen);
        return;
      }
      var bytes = await _loadPdf(_pdfUrl);
      if (_isEdit && _markups > 0) bytes = _withMarkups(bytes, _markups);
      _metric('openBytesMs', coldOpen.elapsedMicroseconds / 1000.0);
      _record('[perf] HARNESS loaded bytes=${bytes.length}');
      if (_scenario == 'compare') {
        _fullyLoaded = true;
        _fullyLoadedAt = _browserEpochNow();
        unawaited(_driveCompare(bytes));
        return;
      }
      if (_isEdit) {
        // The edit scenarios mount the editing stack: PdfViewer(editing:) owns
        // the revision buffer and re-renders as annotations land. The harness
        // starts no worker of its own; the viewer's default one follows each
        // revision.
        final editing = PdfEditingController(bytes);
        setState(() => _editing = editing);
      } else {
        final document = PdfDocument.open(bytes);
        _metric('openDocMs', coldOpen.elapsedMicroseconds / 1000.0);
        final worker = PdfRenderWorker.start(bytes);
        setState(() {
          _document = document;
          _worker = worker;
        });
      }
      _fullyLoaded = true;
      _fullyLoadedAt = _browserEpochNow();
      unawaited(_drive(coldOpen));
    } catch (e, st) {
      _record('[perf] HARNESS ERROR $e');
      _setGlobal('__perfError', '$e\n$st'.toJS);
      _setGlobal('__perfDone', true.toJS);
      setState(() => _error = '$e');
    }
  }

  /// Opens page one from the public HTTP Range path, then completes the file
  /// in the background exactly as [PdfReader.source] does. External mode is
  /// exposed as soon as the sparse document can render; the Puppeteer driver
  /// observes that first visual, then waits on [__perfFullyLoaded] before it
  /// starts actions that may touch pages outside the sparse closure.
  Future<void> _startRanged(Stopwatch coldOpen) async {
    final source = PdfHttpByteSource(
      Uri.base.resolve(_pdfUrl),
      onProgress: (received, _) => _sourceBytesReceived = received,
    );
    _source = source;
    var sparseFetched = 0;
    final first = await PdfDocument.openSource(
      source,
      options: PdfSourceLoadOptions(
        firstPaintPages: 1,
        completeFirstPaintPageTree: false,
        onProgress: (fetched, _) => sparseFetched = fetched,
      ),
    );
    _sourceSparseBytes = sparseFetched;
    _metric('openSourceSparseBytes', sparseFetched);
    _metric('openDocMs', coldOpen.elapsedMicroseconds / 1000.0);
    _record('[perf] HARNESS ranged first-paint sparse=$sparseFetched '
        'buffer=${first.cos.bytes.length}');
    setState(() {
      _document = first;
      _worker = null;
      _showingSparseSource = true;
    });
    unawaited(_drive(coldOpen));
    unawaited(_completeRanged(source, coldOpen));
  }

  Future<void> _completeRanged(
      PdfHttpByteSource source, Stopwatch coldOpen) async {
    try {
      final bytes = await readSourceFully(source);
      if (!mounted || !identical(_source, source)) return;
      // Do not let an immediately available full body steal the first frame
      // from the sparse document. Its first page is intentionally rendered
      // locally (small closure, no worker hand-off); once that real raster is
      // visible, start the pooled worker over the complete immutable bytes.
      final deadline = DateTime.now().add(const Duration(seconds: 30));
      while (mounted &&
          !_viewer.isPageRasterReady(0) &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 8));
      }
      if (!mounted || !identical(_source, source)) return;
      // Raster-ready means the image exists, not that the browser compositor
      // has presented it. Keep the sparse page alive for several frame
      // boundaries before the full worker's SharedArrayBuffer copy occupies
      // the UI isolate. This mirrors PdfProgressiveSourceBuilder's production
      // handoff and lets the benchmark observe the same first paint a user sees.
      for (var frame = 0; frame < 4; frame++) {
        await SchedulerBinding.instance.endOfFrame;
        if (!mounted || !identical(_source, source)) return;
      }
      final document = PdfDocument.open(bytes);
      final worker = PdfRenderWorker.start(bytes);
      final oldWorker = _worker;
      setState(() {
        _document = document;
        _worker = worker;
        _showingSparseSource = false;
      });
      _fullyLoaded = true;
      _fullyLoadedAt = _browserEpochNow();
      _metric('openBytesMs', coldOpen.elapsedMicroseconds / 1000.0);
      _metric('openSourceTotalBytes', _sourceBytesReceived);
      _record('[perf] HARNESS ranged full bytes=${bytes.length} '
          'received=$_sourceBytesReceived');
      // Let the viewer bind to the replacement before retiring the sparse
      // worker; an in-flight first-page paint may still own it this frame.
      WidgetsBinding.instance.addPostFrameCallback((_) => oldWorker?.dispose());
    } catch (error, stack) {
      if (!mounted || !identical(_source, source)) return;
      _record('[perf] HARNESS ranged completion ERROR $error');
      _setGlobal('__perfError', '$error\n$stack'.toJS);
    }
  }

  static Uint8List _withMarkups(Uint8List source, int count) {
    final document = PdfDocument.open(source);
    final editor = PdfEditor(document);
    for (var page = 0; page < math.min(2, document.pageCount); page++) {
      final box = document.page(page).cropBox;
      for (var i = 0; i < count; i++) {
        final x = box.left + 20 + (i * 137) % (box.width - 80);
        final y = box.bottom + 20 + (i * 89) % (box.height - 60);
        switch (i % 5) {
          case 0:
            editor.addSquare(page, PdfRect(x, y, x + 30, y + 20));
          case 1:
            editor.addInk(page, [
              [for (var k = 0; k < 40; k++) (x + k * 0.8, y + k * 7 % 11)],
            ]);
          case 2:
            editor.addLine(page, (x, y), (x + 40, y + 15));
          case 3:
            editor
                .addPolygon(page, [(x, y), (x + 20, y + 18), (x + 30, y + 4)]);
          default:
            editor.addFreeText(page, PdfRect(x, y, x + 60, y + 14), 'Check $i');
        }
      }
    }
    return editor.save();
  }

  /// Wait for the page tree to resolve so pageCount is real.
  Future<int> _awaitPageCount(Stopwatch coldOpen) async {
    final deadline = DateTime.now().add(const Duration(seconds: 30));
    while (_viewer.pageCount <= 0 && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    final count = _viewer.pageCount;
    _metric('openPageCountMs', coldOpen.elapsedMicroseconds / 1000.0);
    _record('[perf] HARNESS pageCount=$count');
    return count;
  }

  Future<void> _drive(Stopwatch coldOpen) async {
    try {
      switch (_scenario) {
        case 'external':
          await _driveExternal(coldOpen);
        case 'open':
          await _driveOpen(coldOpen);
        case 'search':
          await _driveSearch(coldOpen);
        case 'edit':
          await _driveEdit(coldOpen);
        case 'resize':
          await _driveResize(coldOpen);
        case 'editlat':
          await _driveEditLatency(coldOpen);
        case 'hover':
          await _driveHover(coldOpen);
        case 'toolbar':
          await _driveToolbar(coldOpen);
        case 'warm':
          await _driveWarm(coldOpen);
        case 'read':
          await _driveRead(coldOpen);
        case 'wheel':
          await _driveWheel(coldOpen);
        case 'scroll':
        default:
          await _driveScroll(coldOpen);
      }
    } catch (e, st) {
      _record('[perf] HARNESS DRIVE ERROR $e');
      _setGlobal('__perfError', '$e\n$st'.toJS);
    } finally {
      // Settle so trailing prerenders/decodes land in the trace.
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      _metric('frames', _frames.length);
      _metric(
          'textLayoutCacheEntries', CanvasPdfDevice.debugTextLayoutCacheLength);
      _metric('glyphLayoutCacheEntries',
          CanvasPdfDevice.debugGlyphLayoutCacheLength);
      _metric('pieceLayoutCacheEntries',
          CanvasPdfDevice.debugPieceLayoutCacheLength);
      _metric('textPainterBuilds', CanvasPdfDevice.debugTextPainterBuilds);
      _metric('textLayoutMisses', CanvasPdfDevice.debugTextShapeMiss);
      _record('[perf] HARNESS DONE scenario=$_scenario '
          'frames=${_frames.length} lines=${_lines.length}');
      _setGlobal('__perfDone', true.toJS);
    }
  }

  // ----- external: common Puppeteer journey for PDFium parity --------------
  //
  // Keep this surface intentionally small. It exposes user-level viewer
  // operations, not renderer internals, so the competitive runner can drive
  // the same actions in both engines and judge the same visible result. The
  // callback argument/return types stay JS-native because dart2js callbacks
  // exported with `toJS` cannot rely on implicit number conversion.
  Future<void> _driveExternal(Stopwatch coldOpen) async {
    final count = await _awaitPageCount(coldOpen);
    if (count <= 0) throw StateError('pageCount never became positive');

    _setGlobal('__perfPageCount', (() => _viewer.pageCount.toJS).toJS);
    _setGlobal('__perfCurrentPage', (() => _viewer.currentPage.toJS).toJS);
    _setGlobal('__perfZoom', (() => _viewer.zoom.toJS).toJS);
    _setGlobal('__perfScrollPosition',
        (() => (_viewer.scrollMetrics?.position ?? -1.0).toJS).toJS);
    _setGlobal('__perfBusy', (() => _viewer.isPageRenderBusy.toJS).toJS);
    _setGlobal(
        '__perfPageVisible',
        ((JSNumber rawPage) =>
            (_viewer.visiblePageRegion(rawPage.toDartInt) != null).toJS).toJS);
    _setGlobal(
        '__perfPageReady',
        ((JSNumber rawPage) =>
            _viewer.isPageRasterReady(rawPage.toDartInt).toJS).toJS);
    // Keep the instant of each false -> true readiness transition in the
    // page's own monotonic clock. Full compositor screenshots can occupy CDP
    // long enough to delay the driver's evaluate() poll by hundreds of
    // milliseconds; returning the historical timestamp prevents that
    // instrumentation delay from becoming fake renderer latency.
    final pageReadyAt = <int, double>{};
    final wasPageReady = <int, bool>{};
    void recordPageReadiness() {
      final now = _browserEpochNow();
      for (var page = 0; page < _viewer.pageCount; page++) {
        final ready = _viewer.isPageRasterReady(page);
        if (ready && wasPageReady[page] != true) pageReadyAt[page] = now;
        wasPageReady[page] = ready;
      }
    }

    _viewer.pageRenderActivity.addListener(recordPageReadiness);
    recordPageReadiness();
    _setGlobal(
        '__perfPageReadyAt',
        ((JSNumber rawPage) => (pageReadyAt[rawPage.toDartInt] ?? -1.0).toJS)
            .toJS);
    _setGlobal('__perfSearchBusy', (() => _viewer.isSearching.toJS).toJS);
    _setGlobal('__perfSearchQuery', (() => _viewer.query.toJS).toJS);
    _setGlobal('__perfSearchCount', (() => _viewer.matchCount.toJS).toJS);
    _setGlobal(
        '__perfGoToPage',
        ((JSNumber rawPage) {
          final page = rawPage.toDartInt.clamp(0, _viewer.pageCount - 1);
          // Chromium's viewport.goToPage() snaps. Use the public zero-duration
          // path here so the common metric compares render/presentation work,
          // not DartPDF's optional 250ms near-page animation against an
          // instantaneous PDFium command.
          unawaited(_viewer.animateToPage(page, duration: Duration.zero));
        }).toJS);
    _setGlobal(
        '__perfCenterPage',
        ((JSNumber rawPage) {
          final page = rawPage.toDartInt.clamp(0, _viewer.pageCount - 1);
          // Correctness captures need both independent tabs looking at the
          // same page region. A full-crop showRect keeps the current zoom (the
          // API never zooms out) while centering the destination.
          unawaited(_viewer.showRect(page, _document!.page(page).cropBox));
        }).toJS);
    _setGlobal(
        '__perfSetZoom',
        ((JSNumber rawZoom) {
          _viewer.setZoom(rawZoom.toDartDouble);
        }).toJS);
    // Zoom readiness as a historical timestamp (#999). The driver used to poll
    // "zoom applied, page visible, not busy" about every 20 ms, which put up
    // to a poll interval of noise on every sample - enough to hide a one-frame
    // win. A tracked zoom records the first instant that holds instead: on a
    // render-activity change (a render finishing is exactly when it can turn
    // true) or at the end of a frame. Never before the first frame after the
    // zoom, because that frame's build is what asks the pages for the new
    // geometry - until then the scheduler is idle only because nothing has
    // asked yet.
    double? zoomTarget;
    var zoomPage = -1;
    var zoomReadyAt = -1.0;
    var zoomFramed = false;
    void checkZoomReady() {
      final target = zoomTarget;
      if (target == null || !zoomFramed || zoomReadyAt >= 0) return;
      if ((_viewer.zoom - target).abs() < 0.02 &&
          !_viewer.isPageRenderBusy &&
          _viewer.visiblePageRegion(zoomPage) != null) {
        zoomReadyAt = _browserEpochNow();
      }
    }

    void checkZoomReadyEachFrame(Duration _) {
      if (zoomTarget == null || zoomReadyAt >= 0) return;
      zoomFramed = true;
      checkZoomReady();
      if (zoomReadyAt < 0) {
        SchedulerBinding.instance.addPostFrameCallback(checkZoomReadyEachFrame);
      }
    }

    _viewer.pageRenderActivity.addListener(checkZoomReady);
    _setGlobal(
        '__perfSetZoomTracked',
        ((JSNumber rawZoom, JSNumber rawPage) {
          zoomTarget = rawZoom.toDartDouble;
          zoomPage = rawPage.toDartInt;
          zoomReadyAt = -1;
          zoomFramed = false;
          _viewer.setZoom(rawZoom.toDartDouble);
          SchedulerBinding.instance
            ..addPostFrameCallback(checkZoomReadyEachFrame)
            ..ensureVisualUpdate();
        }).toJS);
    _setGlobal('__perfZoomReadyAt', (() => zoomReadyAt.toJS).toJS);
    _setGlobal(
        '__perfScrollToNormalized',
        ((JSNumber rawPosition) {
          _viewer.jumpToNormalized(rawPosition.toDartDouble);
        }).toJS);
    _setGlobal(
        '__perfViewSync',
        (() {
          final sync = _viewer.viewSync;
          if (sync == null) return ''.toJS;
          return jsonEncode(<String, Object>{
            'scrollPixels': sync.scrollPixels,
            'layoutZoom': sync.layoutZoom,
            'transform': sync.transform.storage.toList(growable: false),
          }).toJS;
        }).toJS);
    _setGlobal(
        '__perfApplyViewSync',
        ((JSString rawSync) {
          final value = jsonDecode(rawSync.toDart) as Map<String, dynamic>;
          final transform = (value['transform'] as List<dynamic>)
              .map((entry) => (entry as num).toDouble())
              .toList(growable: false);
          if (transform.length != 16) {
            throw FormatException(
                'view-sync transform needs 16 entries, got ${transform.length}');
          }
          _viewer.applyViewSync(PdfViewSync(
            scrollPixels: (value['scrollPixels'] as num).toDouble(),
            layoutZoom: (value['layoutZoom'] as num).toDouble(),
            transform: Matrix4.fromList(transform),
          ));
        }).toJS);
    _setGlobal(
        '__perfSearch',
        ((JSString rawQuery) {
          unawaited(_viewer.search(rawQuery.toDart));
        }).toJS);
    _setGlobal(
        '__perfFinish',
        (() {
          _externalDone = true;
          _setGlobal('__perfExternalDone', true.toJS);
        }).toJS);
    _setGlobal('__perfExternalDone', false.toJS);
    _setGlobal('__perfExternalReadyAt', _browserEpochNow().toJS);
    _setGlobal('__perfExternalReady', true.toJS);
    _record('[perf] HARNESS EXTERNAL ready pages=$count');

    try {
      final deadline = DateTime.now().add(const Duration(minutes: 10));
      while (!_externalDone && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      if (!_externalDone) {
        throw StateError('external driver did not call __perfFinish()');
      }
      _metric('externalPages', count);
    } finally {
      _viewer.pageRenderActivity.removeListener(recordPageReadiness);
    }
  }

  // ----- scroll: the original workload, behaviour unchanged ------------------
  Future<void> _driveScroll(Stopwatch coldOpen) async {
    final count = await _awaitPageCount(coldOpen);
    if (count <= 0) {
      throw StateError('pageCount never became positive');
    }
    // Let the first visible page interpret before we start moving.
    await Future<void>.delayed(const Duration(milliseconds: 1500));

    final last = _maxPages > 0 ? (_maxPages.clamp(1, count)) : count;

    for (var pass = 0; pass < _passes; pass++) {
      _record('[perf] HARNESS PASS step $pass/$_passes pages=$last '
          'zoomCycles=$_zoomCycles');
      for (var i = 0; i < last; i++) {
        await _viewer.jumpToPage(i); // animates ~250ms
        await Future<void>.delayed(Duration(milliseconds: _dwellMs));
        for (var z = 0; z < _zoomCycles; z++) {
          _record('[perf] HARNESS ZOOM page=$i cycle=$z in');
          _viewer.setZoom(3);
          // Outwait the viewer's 200ms settle debounce plus refine headroom,
          // so the sharp re-raster (the settle cost being measured) lands
          // inside this window's frame timings.
          await Future<void>.delayed(Duration(milliseconds: _zoomDwellMs));
          _record('[perf] HARNESS ZOOM page=$i cycle=$z out');
          _viewer.setZoom(1);
          await Future<void>.delayed(Duration(milliseconds: _zoomDwellMs));
        }
      }
    }

    if (_fastPass && last > 8) {
      // A coarse, fast sweep to stress the velocity hold / preview path:
      // big strides, almost no dwell, forward then back.
      _record('[perf] HARNESS PASS fast pages=$last');
      final stride = (last / 12).ceil().clamp(1, last);
      for (var i = 0; i < last; i += stride) {
        await _viewer.jumpToPage(i);
        await Future<void>.delayed(const Duration(milliseconds: 40));
      }
      for (var i = last - 1; i >= 0; i -= stride) {
        await _viewer.jumpToPage(i);
        await Future<void>.delayed(const Duration(milliseconds: 40));
      }
    }
    _metric('pagesVisited', last);
  }

  // ----- wheel: a continuous scroll, sampled every frame --------------------
  //
  // `read` measures arrivals; a reader scrolling does not arrive anywhere, it
  // drags the document past the viewport and expects to be able to read it as
  // it goes. That is the workload PDFium wins on, so it needs its own numbers:
  // not "how long did the page take" but "what fraction of the time was what I
  // was looking at actually readable".
  Future<void> _driveWheel(Stopwatch coldOpen) async {
    final count = await _awaitPageCount(coldOpen);
    if (count <= 0) throw StateError('pageCount never became positive');
    await _awaitPageSharp(0);
    await Future<void>.delayed(const Duration(milliseconds: 400));

    final pages = _wheelPages.clamp(1, count - 1);
    final view = WidgetsBinding.instance.platformDispatcher.implicitView!;
    final size = view.physicalSize / view.devicePixelRatio;
    final center = Offset(size.width / 2, size.height / 2);
    const device = 78;
    GestureBinding.instance.handlePointerEvent(PointerAddedEvent(
        position: center, kind: PointerDeviceKind.mouse, device: device));
    _record('[perf] HARNESS WHEEL pages=$pages step=${_wheelStepPx}px '
        'every=${_wheelIntervalMs}ms');

    // A page is "visible" when the viewer reports any part of it on screen,
    // and "sharp" when its full-resolution raster has landed. Sampling both
    // every frame is the whole measurement.
    var visibleFrames = 0;
    var sharpFrames = 0;
    final becameVisibleAt = <int, int>{};
    final softMs = <double>[];
    final seenSharp = <int>{};
    final clock = Stopwatch()..start();

    void sample() {
      for (var i = 0; i < count; i++) {
        if (_viewer.visiblePageRegion(i) == null) continue;
        visibleFrames++;
        final sharp = _viewer.isPageRasterReady(i);
        if (sharp) sharpFrames++;
        final since = becameVisibleAt[i];
        if (since == null) {
          becameVisibleAt[i] = clock.elapsedMicroseconds;
          // A page already sharp when it comes into view waited zero - the
          // state this whole exercise is chasing.
          if (sharp && seenSharp.add(i)) softMs.add(0);
        } else if (sharp && seenSharp.add(i)) {
          softMs.add((clock.elapsedMicroseconds - since) / 1000.0);
        }
      }
    }

    final steps = (pages * size.height / _wheelStepPx).round().clamp(1, 4000);
    for (var i = 0; i < steps; i++) {
      GestureBinding.instance.handlePointerEvent(PointerScrollEvent(
        position: center,
        scrollDelta: Offset(0, _wheelStepPx.toDouble()),
        kind: PointerDeviceKind.mouse,
        device: device,
        timeStamp: Duration(microseconds: clock.elapsedMicroseconds),
      ));
      await Future<void>.delayed(Duration(milliseconds: _wheelIntervalMs));
      sample();
    }
    final scrollingVisible = visibleFrames;
    final scrollingSharp = sharpFrames;

    // The wait after the stream stops: what the reader sits through before the
    // page they landed on is readable.
    final settle = Stopwatch()..start();
    for (var i = 0; i < 400; i++) {
      sample();
      final visible = [
        for (var p = 0; p < count; p++)
          if (_viewer.visiblePageRegion(p) != null) p,
      ];
      if (visible.isNotEmpty && visible.every(_viewer.isPageRasterReady)) break;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    settle.stop();

    _metric('wheelSteps', steps);
    _metric('wheelSettleMs', settle.elapsedMicroseconds / 1000.0);
    if (scrollingVisible > 0) {
      // The headline: while the document was moving, how much of what was on
      // screen was actually readable.
      _metric('wheelSharpWhileScrollingPct',
          scrollingSharp * 100.0 / scrollingVisible);
    }
    if (visibleFrames > 0) {
      _metric('wheelSharpPct', sharpFrames * 100.0 / visibleFrames);
    }
    _metric('wheelPagesSeen', becameVisibleAt.length);
    _metric('wheelPagesNeverSharp', becameVisibleAt.length - seenSharp.length);
    _publishReadLatency('wheelSoft', softMs, 0);
    await Future<void>.delayed(const Duration(milliseconds: 600));
  }

  // ----- read: per-page arrival latency, forward then back ------------------
  //
  // The `scroll` scenario answers "did the frames stay smooth"; this one
  // answers "how long did I stare at a soft preview before the page was
  // readable" - the complaint a reader actually has on a long text document,
  // where every page is cheap and the wait is scheduling, not interpret cost.
  //
  // Two sweeps, deliberately reported apart:
  //   forward - each page's FIRST visit. Its latency is queueing: the render
  //             hold, the one-grant-per-frame pacing, the worker round trip.
  //   back    - pages visited moments ago. Their latency is retention: a page
  //             whose scene/raster is still cached is sharp on arrival, one
  //             whose cache dropped it pays the whole first-visit cost again.
  Future<void> _driveRead(Stopwatch coldOpen) async {
    final count = await _awaitPageCount(coldOpen);
    if (count <= 0) throw StateError('pageCount never became positive');
    final last = _maxPages > 0 ? _maxPages.clamp(1, count) : count;
    _record('[perf] HARNESS READ pages=$last dwell=${_readDwellMs}ms');
    // Page 0 renders on its own; wait it out so the first measured arrival is
    // a navigation, not the cold open.
    await _awaitPageSharp(0);
    await Future<void>.delayed(const Duration(milliseconds: 400));

    final forward = <double>[];
    final forwardSettle = <double>[];
    var forwardInstant = 0;
    var timeouts = 0;
    for (var i = 1; i < last; i++) {
      final visit = await _visitPageForRead(i);
      forward.add(visit.totalMs);
      forwardSettle.add(visit.settleMs);
      if (visit.instant) forwardInstant++;
      if (visit.timedOut) timeouts++;
      await Future<void>.delayed(Duration(milliseconds: _readDwellMs));
    }

    final back = <double>[];
    final backSettle = <double>[];
    var backInstant = 0;
    for (var i = last - 2; i >= 0; i--) {
      final visit = await _visitPageForRead(i);
      back.add(visit.totalMs);
      backSettle.add(visit.settleMs);
      if (visit.instant) backInstant++;
      if (visit.timedOut) timeouts++;
      await Future<void>.delayed(Duration(milliseconds: _readDwellMs));
    }

    _metric('readPages', last);
    _metric('readTimeouts', timeouts);
    _publishReadLatency('readFirst', forward, forwardInstant);
    _publishReadLatency('readBack', back, backInstant);
    final all = <double>[...forward, ...back];
    _publishReadLatency('readAll', all, forwardInstant + backInstant);
    // The same journey minus the navigation animation every arrival pays:
    // what the reader waits for AFTER the page has stopped moving. This is
    // the number a render that runs during the scroll drives to zero.
    _publishReadLatency('readFirstSettle', forwardSettle, forwardInstant);
    _publishReadLatency('readBackSettle', backSettle, backInstant);
    _publishReadLatency('readAllSettle', [...forwardSettle, ...backSettle], 0);
  }

  /// Navigates to [index] and waits for its sharp raster.
  ///
  /// Reports the wall time from asking for the page to it being readable, the
  /// part of that spent waiting AFTER the navigation animation finished,
  /// whether it was ALREADY sharp when the navigation landed (a cache hit -
  /// the state this measurement exists to chase), and whether the wait timed
  /// out.
  Future<_ReadVisit> _visitPageForRead(int index) async {
    final clock = Stopwatch()..start();
    await _viewer.jumpToPage(index);
    final arrived = clock.elapsedMicroseconds / 1000.0;
    final instant = _viewer.isPageRasterReady(index);
    final timedOut = !await _awaitPageSharp(index);
    clock.stop();
    final total = clock.elapsedMicroseconds / 1000.0;
    final visit = _ReadVisit(
      totalMs: total,
      settleMs: total - arrived,
      instant: instant,
      timedOut: timedOut,
    );
    _record('[perf] HARNESS READ page=$index ms=${total.toStringAsFixed(1)} '
        'settle=${visit.settleMs.toStringAsFixed(1)} instant=$instant '
        'timeout=$timedOut');
    return visit;
  }

  /// Polls until [index] has its full-resolution raster. False on timeout.
  Future<bool> _awaitPageSharp(int index) async {
    final deadline =
        DateTime.now().add(Duration(milliseconds: _readSharpTimeoutMs));
    while (!_viewer.isPageRasterReady(index)) {
      if (DateTime.now().isAfter(deadline)) return false;
      await Future<void>.delayed(const Duration(milliseconds: 8));
    }
    return true;
  }

  void _publishReadLatency(String prefix, List<double> samples, int instant) {
    if (samples.isEmpty) return;
    final sorted = List<double>.of(samples)..sort();
    double at(double q) =>
        sorted[((sorted.length - 1) * q).round().clamp(0, sorted.length - 1)];
    _metric('${prefix}P50Ms', at(0.5));
    _metric('${prefix}P95Ms', at(0.95));
    _metric('${prefix}MaxMs', sorted.last);
    _metric('${prefix}MeanMs', sorted.reduce((a, b) => a + b) / sorted.length);
    // The headline for "greedier retention": the share of arrivals that were
    // already sharp, needing no render at all.
    _metric('${prefix}InstantPct', instant * 100.0 / samples.length);
  }

  // ----- warm: idle full-raster warm, then arrive on a far page (#614) ------
  //
  // Both arms run the identical script; only `?warm=` differs. The number that
  // matters is `warmArriveMs` - wall time from asking for a far page to that
  // page's sharp raster being on screen - and it is only meaningful next to the
  // control arm's, so run this through `tool/perf.sh webdiff` or compare the
  // `warm-*-off` / `warm-*-document` scenarios.
  Future<void> _driveWarm(Stopwatch coldOpen) async {
    final count = await _awaitPageCount(coldOpen);
    if (count <= 0) throw StateError('pageCount never became positive');
    final target =
        (_warmTarget < 0 ? count - 1 : _warmTarget).clamp(0, count - 1);
    _record('[perf] HARNESS WARM mode=$_warmMode budgetMb=$_warmBudgetMb '
        'idleMs=$_warmIdleMs target=$target');
    // Idle. This is the whole point: the viewer is doing nothing a user asked
    // for, and the warm either uses that time or does not.
    await Future<void>.delayed(Duration(milliseconds: _warmIdleMs));
    final warmed = _viewer.pageRasterWarmStats;
    if (warmed != null) {
      _metric('warmAttempts', warmed.attempts);
      _metric('warmCompletions', warmed.completions);
      _metric('warmRejected', warmed.rejected);
      _metric('warmPreempted', warmed.preempted);
      _metric('warmRetainedMb', warmed.retainedBytes / (1 << 20));
      _metric('warmEvictions', warmed.evictions);
    }

    // Arrive. A warmed page restores its raster synchronously; an unwarmed one
    // interprets and reads back first, which is the difference being measured.
    final arrive = Stopwatch()..start();
    await _viewer.jumpToPage(target);
    // Poll for the sharp raster rather than sleeping a fixed time: the control
    // arm's cost is exactly what we must not average away.
    for (var i = 0; i < 200; i++) {
      final stats = _viewer.pageRasterWarmStats;
      if (stats != null && stats.hits > (warmed?.hits ?? 0)) break;
      if (!_viewer.isPageRenderBusy && i > 2) break;
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    arrive.stop();
    _metric('warmArriveMs', arrive.elapsedMicroseconds / 1000.0);
    final after = _viewer.pageRasterWarmStats;
    if (after != null) {
      _metric('warmHits', after.hits);
      _metric('warmMisses', after.misses);
    }
    await Future<void>.delayed(const Duration(milliseconds: 800));
  }

  // ----- open: cold-open profile; first-content is computed driver-side ------
  Future<void> _driveOpen(Stopwatch coldOpen) async {
    final count = await _awaitPageCount(coldOpen);
    if (count <= 0) throw StateError('pageCount never became positive');
    final target = (_targetPage < 0 ? 0 : _targetPage).clamp(0, count - 1);
    _record('[perf] HARNESS OPEN target=$target');
    // The `HARNESS TARGET start` marker was emitted in _start(); page 0 renders
    // on its own, deeper targets need a jump. The driver reads the first-paint
    // timestamp off the trace and reports openFirstContentMs.
    if (target != 0) unawaited(_viewer.jumpToPage(target));
    // Let first content + refinement land in the trace before we finish.
    await Future<void>.delayed(const Duration(milliseconds: 2500));
  }

  // ----- search: full-document text search latency + match count ------------
  Future<void> _driveSearch(Stopwatch coldOpen) async {
    final count = await _awaitPageCount(coldOpen);
    if (count <= 0) throw StateError('pageCount never became positive');
    // Let the first page settle so search doesn't race initial layout.
    await Future<void>.delayed(const Duration(milliseconds: 800));
    _record(
        '[perf] HARNESS SEARCH query="$_searchQuery" repeat=$_searchRepeat');
    var bestMs = double.infinity;
    var matches = 0;
    for (var r = 0; r < _searchRepeat.clamp(1, 20); r++) {
      _viewer.clearSearch();
      await Future<void>.delayed(const Duration(milliseconds: 60));
      final sw = Stopwatch()..start();
      await _viewer.search(_searchQuery);
      sw.stop();
      final ms = sw.elapsedMicroseconds / 1000.0;
      matches = _viewer.matchCount;
      _record('[perf] HARNESS SEARCH run=$r ${ms.toStringAsFixed(1)}ms '
          'matches=$matches');
      if (ms < bestMs) bestMs = ms;
    }
    // Best-of-N within the run, matching the suite's timing convention.
    _metric('searchMs', bestMs.isFinite ? bestMs : 0);
    _metric('searchMatches', matches);
  }

  // ----- edit: apply a batch of annotations through the real controller -----
  Future<void> _driveEdit(Stopwatch coldOpen) async {
    final count = await _awaitPageCount(coldOpen);
    if (count <= 0) throw StateError('pageCount never became positive');
    final editing = _editing!;
    // Let the first page paint before we start mutating.
    await Future<void>.delayed(const Duration(milliseconds: 800));
    final ops = _editOps.clamp(1, 500);
    _record('[perf] HARNESS EDIT ops=$ops pages=$count');
    final bufferBefore = editing.sessionBufferBytes;
    final revBefore = editing.revisionCount;

    final apply = Stopwatch()..start();
    var applied = 0;
    for (var i = 0; i < ops; i++) {
      final page = i % count;
      switch (i % 3) {
        case 0:
          // Highlight: one synthetic quad. Appearance-stream generation cost is
          // coordinate-independent, so fixed low coords are fine for any page.
          editing.addMarkup(
            PdfMarkupKind.highlight,
            {
              page: [PdfRect(72, 100 + (i % 5) * 22, 320, 118 + (i % 5) * 22)],
            },
          );
        case 1:
          editing.addRectangle(page, const PdfRect(72, 200, 320, 260));
        case 2:
          editing.addInkStroke(page, const [
            (72, 300),
            (120, 340),
            (180, 300),
            (240, 350),
            (320, 300),
          ]);
          editing.finishInk();
      }
      applied++;
      // Yield so the viewer can re-render the new revision between ops (the
      // real interactive cadence, and it lets FrameTiming capture the repaint).
      await Future<void>.delayed(const Duration(milliseconds: 16));
    }
    apply.stop();

    final applyMs = apply.elapsedMicroseconds / 1000.0;
    _metric('editApplyMs', applyMs);
    _metric('editApplyMsPerOp', applyMs / applied);
    _metric('editRevisions', editing.revisionCount - revBefore);
    _metric('editBufferGrowthKb',
        (editing.sessionBufferBytes - bufferBefore) / 1024.0);
    _record('[perf] HARNESS EDIT applied=$applied '
        'buffer=${editing.sessionBufferBytes}B revisions=${editing.revisionCount}');
    // Let the last repaint settle.
    await Future<void>.delayed(const Duration(milliseconds: 500));
  }

  // ----- editlat: per-edit latency with the viewer's default worker --------
  //
  // What one edit costs the user: `ops` edits on one page, `gap` ms apart,
  // through PdfViewer(editing:) and its default render worker (the same
  // PdfRenderWorkerHost the app's shell drives). mode=content moves the page's
  // first image (or first element) by 20pt, mode=annot adds a rectangle,
  // mode=mixed alternates (annot first), mode=annotjump adds a rectangle and
  // then jumps to another page. Per edit: syncMs is the synchronous edit call
  // (the incremental save plus the worker hand-off), readyMs is until the
  // watched page's raster is ready again. The worker counters say whether each
  // edit restarted the worker or updated it in place.
  Future<bool> _awaitRaster(int page, Stopwatch sw, int budgetMs) async {
    while (!_viewer.isPageRasterReady(page)) {
      if (sw.elapsedMilliseconds > budgetMs) return false;
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
    return true;
  }

  Future<void> _driveEditLatency(Stopwatch coldOpen) async {
    final count = await _awaitPageCount(coldOpen);
    if (count <= 0) throw StateError('pageCount never became positive');
    final editing = _editing!;
    final page = _qInt('page', 0).clamp(0, count - 1);
    final ops = _qInt('ops', 8).clamp(1, 200);
    final gap = _qInt('gap', 1500);
    final mode = _q['mode'] ?? 'mixed';
    await _awaitRaster(page, Stopwatch()..start(), 30000);
    await Future<void>.delayed(Duration(milliseconds: gap));
    if (mode == 'grab') return _driveGrab(page, ops, gap);
    final sync = <String, List<double>>{'content': [], 'annot': []};
    final ready = <String, List<double>>{'content': [], 'annot': []};
    for (var i = 0; i < ops; i++) {
      final content = mode == 'content' || (mode == 'mixed' && i.isOdd);
      final kind = content ? 'content' : 'annot';
      final sw = Stopwatch()..start();
      if (content) {
        final elements = editing.elementsOn(page);
        final target = elements.elements.firstWhere(
            (e) => e.kind == PdfElementKind.image,
            orElse: () => elements.elements.first);
        editing
            .apply((e) => e.moveElements(elements, [target.id], dx: 20, dy: 0));
      } else {
        editing.addRectangle(
            page, PdfRect(72, 200.0 + (i % 7) * 3, 320, 260.0 + (i % 7) * 3));
      }
      final syncMs = sw.elapsedMicroseconds / 1000.0;
      var jumpTo = -1;
      if (mode == 'annotjump' && count > 1) {
        jumpTo = (page + 1 + i) % count;
        if (jumpTo == page) jumpTo = (jumpTo + 1) % count;
        unawaited(_viewer.jumpToPage(jumpTo));
      }
      await SchedulerBinding.instance.endOfFrame;
      await SchedulerBinding.instance.endOfFrame;
      final watch = jumpTo >= 0 ? jumpTo : page;
      final ok = await _awaitRaster(watch, sw, 30000);
      final readyMs = sw.elapsedMicroseconds / 1000.0;
      sync[kind]!.add(syncMs);
      if (ok) ready[kind]!.add(readyMs);
      _record('[perf] HARNESS EDITLAT i=$i kind=$kind watch=$watch '
          'syncMs=${syncMs.toStringAsFixed(1)} '
          'readyMs=${readyMs.toStringAsFixed(1)} ok=$ok');
      if (jumpTo >= 0) {
        await Future<void>.delayed(Duration(milliseconds: gap ~/ 2));
        await _viewer.jumpToPage(page);
        await _awaitRaster(page, Stopwatch()..start(), 30000);
      }
      await Future<void>.delayed(Duration(milliseconds: gap));
    }
    double median(List<double> values) {
      if (values.isEmpty) return -1;
      final sorted = [...values]..sort();
      return sorted[sorted.length ~/ 2];
    }

    _metric('editlatSyncMsMedian',
        median([...sync['content']!, ...sync['annot']!]));
    _metric('editlatReadyMsMedian',
        median([...ready['content']!, ...ready['annot']!]));
    for (final kind in const ['content', 'annot']) {
      if (sync[kind]!.isEmpty) continue;
      final label = kind == 'content' ? 'Content' : 'Annot';
      _metric('editlat${label}SyncMsMedian', median(sync[kind]!));
      _metric('editlat${label}ReadyMsMedian', median(ready[kind]!));
    }
    _metric('editlatWorkerGenerations', _workerGenerations);
    _metric('editlatUpdatesInPlace', _workerUpdatesInPlace);
    _metric('editlatUpdatesReopened', _workerUpdatesReopened);
    _metric('editlatUpdateFailures', _workerUpdateFailures);
    final memory = await _jsMemoryByScope();
    if (memory != null) {
      _metric('editlatWorkerMemMb', memory.worker / (1 << 20));
      _metric('editlatWindowMemMb', memory.window / (1 << 20));
    }
    _record('[perf] HARNESS EDITLAT done '
        'sync=${[
      ...sync['annot']!,
      ...sync['content']!
    ].map((v) => v.toStringAsFixed(1)).join(',')} '
        'ready=${[
      ...ready['annot']!,
      ...ready['content']!
    ].map((v) => v.toStringAsFixed(1)).join(',')}');
    await Future<void>.delayed(const Duration(milliseconds: 500));
  }

  // ----- compare: two versions of one drawing set in PdfComparisonView -----
  //
  // The second version is this file with one page element moved on each of the
  // first pages. `mode=overlay` waits for the visible page's difference
  // picture; the default side-by-side mode waits for the change list.
  Future<void> _driveCompare(Uint8List bytes) async {
    final editor = PdfEditor(PdfDocument.open(bytes));
    for (var page = 0; page < math.min(2, editor.document.pageCount); page++) {
      final elements = PdfPageElements.of(editor.document, page);
      final text = elements.elements.firstWhere(
          (e) => e.kind == PdfElementKind.text,
          orElse: () => elements.elements.first);
      editor.moveElements(elements, [text.id], dx: 24, dy: 0);
    }
    // moving a label leaves the text the same, so take one out as well
    final last = PdfPageElements.of(editor.document, 0);
    editor.deleteElements(last, [
      last.elements
          .lastWhere((e) => e.kind == PdfElementKind.text,
              orElse: () => last.elements.last)
          .id
    ]);
    final after = editor.save();
    // let the preparation above leave the measurement
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final overlay = _q['mode'] == 'overlay';
    var worst = 0.0, blocked = 0.0;
    var running = true;
    final gapClock = Stopwatch()..start();
    void tick() {
      final ms = gapClock.elapsedMicroseconds / 1000.0;
      gapClock.reset();
      worst = math.max(worst, ms);
      if (ms > 50) blocked += ms;
      if (running) Timer(const Duration(milliseconds: 1), tick);
    }

    final clock = Stopwatch()..start();
    setState(() => _comparison = PdfComparisonView(
          before: bytes,
          after: after,
          initialMode: overlay
              ? PdfComparisonMode.overlay
              : PdfComparisonMode.sideBySide,
        ));
    tick();
    bool found(bool Function(Widget) test) {
      var hit = false;
      void visit(Element e) {
        if (hit) return;
        if (test(e.widget)) {
          hit = true;
          return;
        }
        e.visitChildren(visit);
      }

      context.visitChildElements(visit);
      return hit;
    }

    final deadline = DateTime.now().add(const Duration(seconds: 90));
    double? listMs, overlayMs;
    while (DateTime.now().isBefore(deadline) &&
        (listMs == null || (overlay && overlayMs == null))) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      if (listMs == null &&
          found((w) => w.key == const ValueKey('pdf-diff-list'))) {
        listMs = clock.elapsedMicroseconds / 1000.0;
      }
      if (overlay &&
          overlayMs == null &&
          found((w) =>
              w is RawImage &&
              w.image != null &&
              w.fit == BoxFit.fill &&
              w.filterQuality == FilterQuality.low)) {
        overlayMs = clock.elapsedMicroseconds / 1000.0;
      }
    }
    await Future<void>.delayed(Duration(milliseconds: _qInt('gap', 6000)));
    running = false;
    _metric('compareListMs', listMs ?? -1);
    if (overlay) _metric('compareOverlayMs', overlayMs ?? -1);
    _metric('compareLongestStopMs', worst);
    _metric('compareBlockedMs', blocked);
    _setGlobal('__perfDone', true.toJS);
  }

  /// `mode=grab`: select [ops] different page elements with the content tool,
  /// which prepares the pictures a drag floats. Nothing is moved. What the
  /// reader feels is how long the page stops responding after the click.
  Future<void> _driveGrab(int page, int ops, int gap) async {
    final editing = _editing!..tool = PdfEditTool.content;
    await SchedulerBinding.instance.endOfFrame;
    final longest = <double>[];
    final blocked = <double>[];
    for (var i = 0; i < ops; i++) {
      var worst = 0.0, total = 0.0;
      var running = true;
      final gapClock = Stopwatch()..start();
      void tick() {
        final ms = gapClock.elapsedMicroseconds / 1000.0;
        gapClock.reset();
        worst = math.max(worst, ms);
        if (ms > 50) total += ms;
        if (running) Timer(const Duration(milliseconds: 1), tick);
      }

      tick();
      final all = editing.elementsOn(page).elements;
      final at = all
          .skip((all.length * (i + 1)) ~/ (ops + 1))
          .firstWhere((e) => e.bounds != null)
          .bounds!;
      final hit = editing.selectElementAt(
          page, (at.left + at.right) / 2, (at.bottom + at.top) / 2);
      await Future<void>.delayed(Duration(milliseconds: gap));
      running = false;
      longest.add(worst);
      blocked.add(total);
      _record('[perf] HARNESS GRAB i=$i hit=$hit elements=${all.length} '
          'longest=${worst.toStringAsFixed(1)} '
          'blocked=${total.toStringAsFixed(1)}');
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    // The first click also indexes the page; the rest only prepare the drag.
    _metric('grabFirstLongestMs', longest.first);
    _metric('grabFirstBlockedMs', blocked.first);
    final rest = longest.skip(1).toList()..sort();
    final restBlocked = blocked.skip(1).toList()..sort();
    if (rest.isNotEmpty) {
      _metric('grabLongestMsMedian', rest[rest.length ~/ 2]);
      _metric('grabBlockedMsMedian', restBlocked[restBlocked.length ~/ 2]);
    }
  }

  /// Bytes `performance.measureUserAgentSpecificMemory()` attributes to
  /// dedicated workers and to the window (cross-origin isolated pages only),
  /// or null when unavailable or slow to answer.
  Future<({int worker, int window})?> _jsMemoryByScope() async {
    try {
      final performance = globalContext['performance'] as JSObject;
      if (!performance.has('measureUserAgentSpecificMemory')) return null;
      final result = await performance
          .callMethod<JSPromise<JSObject>>(
              'measureUserAgentSpecificMemory'.toJS)
          .toDart
          .timeout(const Duration(seconds: 30));
      var worker = 0, window = 0;
      for (final entry in (result['breakdown'] as JSArray<JSObject>).toDart) {
        final bytes = (entry['bytes'] as JSNumber).toDartInt;
        final scopes = [
          for (final a in (entry['attribution'] as JSArray<JSObject>).toDart)
            (a['scope'] as JSString?)?.toDart,
        ];
        if (scopes.contains('DedicatedWorkerGlobalScope')) {
          worker += bytes;
        } else if (scopes.contains('Window')) {
          window += bytes;
        }
      }
      return (worker: worker, window: window);
    } catch (e) {
      _record('[perf] HARNESS memory unavailable: $e');
      return null;
    }
  }

  // ----- hover: what a mouse-move costs with an editing tool armed ---------
  //
  // The workload behind #403: with ink/eraser/count/stamp armed the overlay
  // paints its own cursor, and every pointer-hover event has to move it. The
  // question this answers is whether that move costs a *rebuild* of the
  // overlay subtree or a repaint of one small layer, and the frame timings
  // captured across the hover window answer it directly - build-phase ms is
  // the rebuild, raster ms is the repaint.
  Future<void> _driveHover(Stopwatch coldOpen) async {
    final count = await _awaitPageCount(coldOpen);
    if (count <= 0) throw StateError('pageCount never became positive');
    final editing = _editing!;
    // Let the first page paint before the pointer starts moving over it.
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    if (_markups > 0) {
      final deadline = DateTime.now().add(const Duration(seconds: 90));
      while (_viewer.isAnnotationAppearanceBusy &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 16));
      }
      _metric('markupsReadyMs', coldOpen.elapsedMicroseconds / 1000.0);
      _metric('markupsReadyFrames', _frames.length);
    }
    // A typo'd ?tool= must not quietly arm nothing and then report numbers for
    // a workload that never happened - only the explicit 'none' disarms.
    editing.tool = switch (_hoverToolName) {
      'ink' => PdfEditTool.ink,
      'eraser' => PdfEditTool.eraser,
      'count' => PdfEditTool.count,
      'stamp' => PdfEditTool.stamp,
      'select' => PdfEditTool.select,
      'none' => null,
      _ => throw StateError('unknown ?tool=$_hoverToolName '
          '(ink|eraser|count|stamp|select|none)'),
    };
    await Future<void>.delayed(const Duration(milliseconds: 300));

    final view = WidgetsBinding.instance.platformDispatcher.implicitView!;
    final size = view.physicalSize / view.devicePixelRatio;
    final center = Offset(size.width / 2, size.height / 2);
    // a circle well inside the page, so every event lands on the overlay
    final radius = math.min(size.width, size.height) * 0.22;
    final events = _hoverEvents.clamp(1, 4000);
    _record('[perf] HARNESS HOVER tool=$_hoverToolName events=$events '
        'view=${size.width.toStringAsFixed(0)}x${size.height.toStringAsFixed(0)}');

    const device = 77; // any id the engine won't also be using
    GestureBinding.instance.handlePointerEvent(PointerAddedEvent(
        position: center, kind: PointerDeviceKind.mouse, device: device));
    await Future<void>.delayed(const Duration(milliseconds: 100));

    final framesBefore = _frames.length;
    final sw = Stopwatch()..start();
    for (var i = 0; i < events; i++) {
      // an irrational-ish step so no two consecutive events repeat a position
      // (the overlay short-circuits an unchanged one, which would flatter us)
      final angle = i * 0.37;
      GestureBinding.instance.handlePointerEvent(PointerHoverEvent(
        position: center + Offset(math.cos(angle), math.sin(angle)) * radius,
        kind: PointerDeviceKind.mouse,
        device: device,
        timeStamp: Duration(microseconds: sw.elapsedMicroseconds),
      ));
      // one event per frame: a real mouse at 60Hz, the cadence the cost is
      // paid at
      await Future<void>.delayed(const Duration(milliseconds: 16));
    }
    sw.stop();
    // let the trailing frames land in the timing callback
    await Future<void>.delayed(const Duration(milliseconds: 400));

    final builds = <double>[
      for (final f in _frames.skip(framesBefore))
        f.buildDuration.inMicroseconds / 1000.0,
    ];
    final total = builds.fold<double>(0, (a, b) => a + b);
    builds.sort();
    _metric('hoverEvents', events);
    _metric('hoverFrames', builds.length);
    _metric('hoverBuildMsTotal', total);
    _metric('hoverBuildMsPerEvent', total / events);
    final rasters = <double>[
      for (final f in _frames.skip(framesBefore))
        f.rasterDuration.inMicroseconds / 1000.0,
    ]..sort();
    if (builds.isNotEmpty) {
      _metric('hoverRasterMsP50', rasters[rasters.length ~/ 2]);
      _metric('hoverBuildMsP50', builds[builds.length ~/ 2]);
      _metric('hoverBuildMsP95', builds[((builds.length - 1) * 0.95).round()]);
      _metric('hoverBuildMsMax', builds.last);
    }
  }

  // Pointer dispatch includes synchronous drag-start work, but excludes the
  // deferred clean render and PDF commit. Each completed resize is undone.
  Future<void> _driveResize(Stopwatch coldOpen) async {
    if (await _awaitPageCount(coldOpen) <= 0) {
      throw StateError('pageCount never became positive');
    }
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    final editing = _editing!;
    editing.tool = PdfEditTool.select;
    // Arming the tool mounts EditingPageOverlay on the next frame.
    await WidgetsBinding.instance.endOfFrame;
    Element? overlayElement;
    void findOverlay(Element element) {
      if (overlayElement != null) return;
      if (element.widget case EditingPageOverlay(pageIndex: 0)) {
        overlayElement = element;
        return;
      }
      element.visitChildren(findOverlay);
    }

    void locate() {
      overlayElement = null;
      WidgetsBinding.instance.rootElement?.visitChildren(findOverlay);
      if (overlayElement == null) throw StateError('page 0 overlay is missing');
    }

    locate();
    final geometry = (overlayElement!.widget as EditingPageOverlay).geometry;
    editing.addFreeText(
        0,
        geometry.toPageRect(const Rect.fromLTWH(80, 80, 240, 80)),
        'Resize this wrapped text box');
    final slot = editing.document.page(0).annotations.length - 1;
    editing.selectAnnotation(0, slot);
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    final dispatch = <double>[];
    var missedCommits = 0;
    const device = 79;
    const delta = Offset(48, 24);
    for (var round = 0; round < 6; round++) {
      locate();
      final overlay = overlayElement!.widget as EditingPageOverlay;
      final box = overlayElement!.findRenderObject()! as RenderBox;
      final local = overlay.geometry
          .toViewRect(editing.selectedAnnotation!.rect)
          .bottomRight;
      final at = box.localToGlobal(local);
      if (round == 0) {
        GestureBinding.instance.handlePointerEvent(PointerAddedEvent(
            position: at, kind: PointerDeviceKind.mouse, device: device));
      }
      final revisionBefore = editing.revisionId;
      final pointer = 500 + round;
      GestureBinding.instance.handlePointerEvent(PointerDownEvent(
          pointer: pointer,
          position: at,
          kind: PointerDeviceKind.mouse,
          device: device,
          buttons: kPrimaryMouseButton));
      final timer = Stopwatch()..start();
      GestureBinding.instance.handlePointerEvent(PointerMoveEvent(
          pointer: pointer,
          position: at + delta,
          delta: delta,
          kind: PointerDeviceKind.mouse,
          device: device,
          buttons: kPrimaryMouseButton));
      dispatch.add(timer.elapsedMicroseconds / 1000);
      await WidgetsBinding.instance.endOfFrame;
      // The real drag must have started and produced a resize preview.
      final preview = _elementByKey(const ValueKey('pdf-text-resize-preview'));
      if (preview == null) throw StateError('resize preview did not appear');
      GestureBinding.instance.handlePointerEvent(PointerUpEvent(
          pointer: pointer,
          position: at + delta,
          kind: PointerDeviceKind.mouse,
          device: device));
      if (editing.revisionId == revisionBefore) missedCommits++;
      editing.undo();
      editing.selectAnnotation(0, slot);
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    dispatch.sort();
    _metric('resizeStartDispatchMsP50', dispatch[dispatch.length ~/ 2]);
    _metric('resizeStartDispatchMsP95', dispatch.last);
    _metric('resizeRounds', dispatch.length);
    _metric('resizeMissedCommits', missedCommits);
  }

  // ----- toolbar: arming tools through the stock editor chrome ------------
  //
  // Every other edit scenario drives PdfEditingController directly, so none
  // of them touches the toolbar - its group chips, contextual strips, the
  // PdfEditorCommands it runs through, and the rebuilds an armed tool
  // triggers across the editor. This one mounts the full PdfEditorView and
  // taps the real chips and strip buttons with synthesized mouse clicks,
  // timing each click to the end of the frame it produced.
  //
  // Docked toolbars have no group chips: every group's tools are always
  // out. A chip step then clicks the tool the chip would have armed (the
  // third field), and a chip that only opened a group is skipped.
  static const _toolbarSteps = <(String, PdfEditTool?, String?)>[
    ('pdf-group-shapes', PdfEditTool.rectangle, 'pdf-tool-rectangle'),
    ('pdf-tool-ellipse', PdfEditTool.ellipse, null),
    ('pdf-tool-line', PdfEditTool.line, null),
    ('pdf-group-draw', PdfEditTool.ink, 'pdf-tool-ink'),
    ('pdf-tool-highlight', PdfEditTool.highlight, null),
    ('pdf-group-insert', PdfEditTool.freeText, 'pdf-tool-freeText'),
    ('pdf-tool-note', PdfEditTool.note, null),
    ('pdf-group-edit', null, null),
    ('pdf-tool-form', PdfEditTool.form, null),
    ('pdf-group-markup', null, null),
    ('pdf-markup-underline', null, null),
  ];

  Element? _elementByKey(Key key) {
    Element? found;
    void visit(Element element) {
      if (found != null) return;
      if (element.widget.key == key) {
        found = element;
        return;
      }
      element.visitChildren(visit);
    }

    WidgetsBinding.instance.rootElement?.visitChildren(visit);
    return found;
  }

  Future<void> _driveToolbar(Stopwatch coldOpen) async {
    final count = await _awaitPageCount(coldOpen);
    if (count <= 0) throw StateError('pageCount never became positive');
    final editing = _editing!;
    // Let the first page paint before the clicking starts.
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    final rounds = _qInt('rounds', 4).clamp(1, 50);
    const device = 78;
    var pointer = 1000;
    var added = false;
    final latencies = <double>[];
    var misses = 0;
    final framesBefore = _frames.length;
    for (var round = 0; round < rounds; round++) {
      for (final (chip, expected, dockedKey) in _toolbarSteps) {
        var key = chip;
        var element = _elementByKey(ValueKey(key));
        if (element == null && chip.startsWith('pdf-group-')) {
          if (dockedKey == null) continue;
          key = dockedKey;
          element = _elementByKey(ValueKey(key));
        }
        final box = element?.findRenderObject();
        if (box is! RenderBox || !box.attached) {
          misses++;
          _record('[perf] HARNESS TOOLBAR missing $key');
          continue;
        }
        final at = box.localToGlobal(box.size.center(Offset.zero));
        if (!added) {
          GestureBinding.instance.handlePointerEvent(PointerAddedEvent(
              position: at, kind: PointerDeviceKind.mouse, device: device));
          added = true;
        }
        final sw = Stopwatch()..start();
        pointer++;
        GestureBinding.instance.handlePointerEvent(PointerDownEvent(
          pointer: pointer,
          position: at,
          kind: PointerDeviceKind.mouse,
          device: device,
          buttons: kPrimaryMouseButton,
        ));
        GestureBinding.instance.handlePointerEvent(PointerUpEvent(
          pointer: pointer,
          position: at,
          kind: PointerDeviceKind.mouse,
          device: device,
        ));
        await WidgetsBinding.instance.endOfFrame;
        sw.stop();
        latencies.add(sw.elapsedMicroseconds / 1000.0);
        final armed = editing.tool;
        final markupStep = key.startsWith('pdf-markup-');
        if (markupStep
            ? editing.markupTool == null
            : expected != null && armed != expected) {
          misses++;
          _record('[perf] HARNESS TOOLBAR $key armed=$armed '
              'expected=$expected');
        }
        // a beat between clicks, as a person would leave
        await Future<void>.delayed(const Duration(milliseconds: 120));
      }
    }
    await Future<void>.delayed(const Duration(milliseconds: 400));
    final builds = <double>[
      for (final f in _frames.skip(framesBefore))
        f.buildDuration.inMicroseconds / 1000.0,
    ];
    final total = builds.fold<double>(0, (a, b) => a + b);
    latencies.sort();
    double at(double q) => latencies[((latencies.length - 1) * q).round()];
    _metric('toolbarArms', latencies.length);
    _metric('toolbarMisses', misses);
    if (latencies.isNotEmpty) {
      _metric('toolbarArmMsP50', at(0.5));
      _metric('toolbarArmMsP95', at(0.95));
      _metric('toolbarArmMsMax', latencies.last);
    }
    _metric('toolbarFrames', builds.length);
    _metric('toolbarBuildMsTotal', total);
    if (latencies.isNotEmpty) {
      _metric('toolbarBuildMsPerArm', total / latencies.length);
    }
  }

  @override
  void dispose() {
    _worker?.dispose();
    final source = _source;
    if (source != null) unawaited(source.close());
    _editing?.dispose();
    _viewer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Widget body;
    if (_error != null) {
      body = Center(child: Text('harness error: $_error'));
    } else if (_scenario == 'compare') {
      body = _comparison ?? const Center(child: Text('loading…'));
    } else if (_scenario == 'toolbar') {
      body = _editing == null
          ? const Center(child: Text('loading…'))
          : PdfEditorView(
              controller: _editing,
              viewerController: _viewer,
              initialFit: PdfViewerFit.width,
            );
    } else if (_isEdit) {
      body = _editing == null
          ? const Center(child: Text('loading…'))
          : PdfViewer(
              editing: _editing,
              controller: _viewer,
              initialFit: PdfViewerFit.width,
            );
    } else {
      body = _document == null
          ? const Center(child: Text('loading…'))
          : PdfViewer(
              document: _document!,
              controller: _viewer,
              // The competitive journey matches Chrome/PDFium's clean-profile
              // whole-page opening view. Existing diagnostic scenarios retain
              // their historical fit-width workload and numbers.
              initialFit: _scenario == 'external'
                  ? PdfViewerFit.page
                  : PdfViewerFit.width,
              renderWorker: _worker,
              autoRenderWorker: !_showingSparseSource,
              pagePreviews: _qBool('previews', true),
              previewWindow: _previewWindow,
              previewIdleDelay: _previewIdleMs < 0
                  ? null
                  : Duration(milliseconds: _previewIdleMs),
              // The `warm` scenarios exist to fill this cache, so they get the
              // budget they ask for. Everything else measures the budget a
              // real viewer has: the 1 GB warm budget used to apply to every
              // scenario, which quietly turned every page ever rendered into a
              // retained ~8 MB raster - flattering revisit latency and
              // inflating `agentMemoryBytes` past anything an app would show.
              pageRasterCachePolicy: _scenario == 'warm'
                  ? PdfPageRasterCachePolicy(
                      maxBytes: _warmBudgetMb * 1024 * 1024,
                      maxEntryBytes: 256 * 1024 * 1024,
                    )
                  : (_rasterCacheMb <= 0
                      ? const PdfPageRasterCachePolicy.disabled()
                      : PdfPageRasterCachePolicy(
                          maxBytes: _rasterCacheMb * 1024 * 1024,
                          maxEntryBytes: math.min(
                            16 * 1024 * 1024,
                            _rasterCacheMb * 1024 * 1024,
                          ),
                        )),
              pageRasterWarmPolicy: _warmPolicy,
            );
    }
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'dart-pdf perf harness',
      home: Scaffold(body: body),
    );
  }
}

/// One page arrival in the `read` scenario.
class _ReadVisit {
  const _ReadVisit({
    required this.totalMs,
    required this.settleMs,
    required this.instant,
    required this.timedOut,
  });

  /// Wall time from asking for the page to it being readable.
  final double totalMs;

  /// The part of [totalMs] spent after the navigation animation landed.
  final double settleMs;

  /// The page was already sharp when the navigation landed.
  final bool instant;

  /// The wait gave up before the page became sharp.
  final bool timedOut;
}
