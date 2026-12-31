import 'dart:async';
import 'dart:convert';
import 'dart:collection';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdf_cos/pdf_cos.dart';
import 'package:pdf_cos/perf.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:pdf_graphics/pdf_graphics.dart';
import 'package:pdf_graphics/raster.dart';
import 'package:web/web.dart' as web;

import 'annotation_display_filter.dart';
import 'compression_worker_protocol.dart';
import 'font_substitution.dart';
import 'region_replay_index.dart';
import 'jpeg_accelerator.dart';
import 'render_worker_ranges.dart';
import 'render_worker_transcript_cache.dart';
import 'web_canvas_device.dart';
import 'web_surface_profile.dart';

const _workerPerfLogEnabled = bool.fromEnvironment('PDF_PERF_LOG');

// One worker task handoff per chunk keeps cancellation responsive. Dense CAD
// pages made the old 4096-op interval spend a material fraction of record time
// in ~165 browser task turns; 64k reduces that to about 11 while keeping the
// measured worst chunk near 50ms on the corpus.
const _webRecordYieldOperations = 65536;

void _workerPerfLog(String message) {
  if (_workerPerfLogEnabled) _workerConsoleLog('[perf] $message'.toJS);
}

@JS('console.log')
external void _workerConsoleLog(JSAny? message);

// Cached smaller backings per live surface. Eight megapixels in total bounds
// each surface to 32 MiB RGBA; A1 2x canvases (~16 MP / 64 MiB) deliberately
// repaint instead. The LRU targets repeated zoom legs, where a direct-size
// render is needed for Canvas2D hairline correctness but replaying 270k
// diagram commands or decoding a scanned page again would miss the PDFium
// tail-latency budget.
const _pageSurfaceBitmapMaxPixels = 8 * 1024 * 1024;

class _PageSurfaceBitmapKey {
  const _PageSurfaceBitmapKey(
    this.pageIndex,
    this.annotations,
    this.width,
    this.height,
    this.pageColor,
    this.rotation,
  );

  final int pageIndex;
  final PdfAnnotationLayerSpec annotations;
  final int width;
  final int height;
  final int pageColor;
  final int? rotation;

  @override
  bool operator ==(Object other) =>
      other is _PageSurfaceBitmapKey &&
      other.pageIndex == pageIndex &&
      other.annotations == annotations &&
      other.width == width &&
      other.height == height &&
      other.pageColor == pageColor &&
      other.rotation == rotation;

  @override
  int get hashCode => Object.hash(
        pageIndex,
        annotations,
        width,
        height,
        pageColor,
        rotation,
      );
}

class _PageSurfaceBitmapCache {
  final _entries = <_PageSurfaceBitmapKey, web.ImageBitmap>{};
  var _pixels = 0;

  web.ImageBitmap? lookup(_PageSurfaceBitmapKey key) {
    final bitmap = _entries.remove(key);
    if (bitmap == null) return null;
    // Reinsert so the map's iteration order remains least-recently-used first.
    _entries[key] = bitmap;
    return bitmap;
  }

  void store(_PageSurfaceBitmapKey key, web.ImageBitmap bitmap) {
    final replaced = _entries.remove(key);
    if (replaced != null) {
      _pixels -= key.width * key.height;
      replaced.close();
    }
    _entries[key] = bitmap;
    _pixels += key.width * key.height;
    while (_pixels > _pageSurfaceBitmapMaxPixels && _entries.length > 1) {
      final oldestKey = _entries.keys.first;
      final oldest = _entries.remove(oldestKey)!;
      _pixels -= oldestKey.width * oldestKey.height;
      oldest.close();
    }
  }

  /// Closes and drops the bitmaps of [pages], or every bitmap when [pages]
  /// is null: a revision update changed what those pages paint.
  void evictPages(Set<int>? pages) {
    if (pages == null) {
      dispose();
      return;
    }
    _entries.removeWhere((key, bitmap) {
      if (!pages.contains(key.pageIndex)) return false;
      _pixels -= key.width * key.height;
      bitmap.close();
      return true;
    });
  }

  void dispose() {
    for (final bitmap in _entries.values) {
      bitmap.close();
    }
    _entries.clear();
    _pixels = 0;
  }
}

/// The worker's cancellable walks (record, surface, bin, detail, region index)
/// that are still running. Normally at most one - the main side sends one
/// request at a time - but its record watchdog can free that slot while a slow
/// walk is still going here, so a revision update waits for all of them.
class _WorkerWalks {
  final _running = <PdfCancellationToken, Future<void>>{};
  final _idle = <void Function()>[];

  bool get isEmpty => _running.isEmpty;

  /// Starts [walk] (fire-and-forget, as before) and tracks it until it ends.
  void run(PdfCancellationToken token, Future<void> Function() walk) {
    final future = walk();
    _running[token] = future;
    future.whenComplete(() {
      _running.remove(token);
      if (_running.isEmpty && _idle.isNotEmpty) {
        final actions = List.of(_idle);
        _idle.clear();
        for (final action in actions) {
          action();
        }
      }
    });
  }

  /// Runs [action] now when no walk is running, otherwise once the last one
  /// ends.
  void whenIdle(void Function() action) {
    if (_running.isEmpty) {
      action();
    } else {
      _idle.add(action);
    }
  }

  /// Cancels every running walk; completes once they have all unwound.
  Future<void> cancelAll() {
    for (final token in _running.keys) {
      token.cancelled = true;
    }
    return Future.wait(_running.values);
  }
}

bool _presentPageSurfaceBitmap(
  web.OffscreenCanvas surface,
  web.ImageBitmap bitmap,
  int width,
  int height,
) {
  surface
    ..width = width
    ..height = height;
  final context =
      surface.getContext('2d') as web.OffscreenCanvasRenderingContext2D?;
  if (context == null) return false;
  context
    ..resetTransform()
    ..globalAlpha = 1
    ..globalCompositeOperation = 'copy'
    ..drawImage(bitmap, 0, 0)
    ..globalCompositeOperation = 'source-over';
  return true;
}

/// Runs the render worker inside a dedicated Web Worker.
///
/// dart_pdf_editor ships a prebuilt worker as a Flutter package asset, so most
/// consuming apps do not call this directly. Apps that want to self-host a
/// custom worker can still compile a tiny worker script that calls this:
///
/// ```dart
/// // web/pdf_render_worker.dart
/// import 'package:dart_pdf_editor/render_worker_web.dart';
/// void main() => runPdfRenderWorker();
/// ```
///
/// compiled with `dart compile js web/pdf_render_worker.dart -o
/// web/pdf_render_worker.dart.js` and served alongside the app; set
/// `pdfRenderWorkerScriptUrl = 'pdf_render_worker.dart.js'` before opening a
/// viewer to use that custom script. See `doc/render_worker_web.md` for the
/// full wiring.
///
/// Protocol (mirrors the native isolate backend):
/// - `{kind:'compressionHello'}` → `{kind:'compressionReady', version:1}`.
/// - `{kind:'compress', bytes:ArrayBuffer, options:String}` →
///   `{kind:'compressionStarted'}` followed by
///   `{kind:'compressionResult', bytes:ArrayBuffer, report:String}` or
///   `{kind:'compressionError', error:String}`. These standalone requests need
///   no `init`; clients use a dedicated worker and terminate it to cancel.
/// - `{kind:'init', bytes:ArrayBuffer|SharedArrayBuffer, shared, populatedRanges?,
///   imageCacheBytes?}` → opens the document, replies `{kind:'ready', shared,
///   revisionUpdate:1, ...}`. `imageCacheBytes` budgets the decoded-image
///   cache (absent: 64 MB, what every worker had before the host sized it).
/// - `{kind:'update', id, baseLength, newLength, bytes:Uint8Array, changed?}`
///   → moves the open document to the revision made of its first
///   `baseLength` bytes plus `bytes` (see `PdfRenderWorker.updateRevision`),
///   in place when that is an append, else by re-opening. Always replies
///   `{kind:'result', id, incremental}`, with `error` set when the worker could
///   not reach the revision. `ready`'s `revisionUpdate` advertises this.
/// - `{kind:'record', id, page, annotations}` → replies `{kind:'result', id,
///   buffer:ArrayBuffer|null}` (null = the page can't be offloaded; the main
///   thread renders it locally).
/// - `{kind:'cancel', id}` → cancels only the matching active request, so a
///   late message cannot abort its successor; a match abandons the interpreter
///   walk early and replies with `buffer:null`.
/// - `{kind:'trim'}` → drops the memory kept only for reuse (decoded images,
///   flate samples, page-surface bitmaps, the document's decoded streams); no
///   reply. Later requests decode again, to the same bytes.
/// - `{kind:'bin', id, page, annotations, m0..m5, deviceWidth, deviceHeight,
///   pixelRatio, slugGlyphs}` → replies with an encoded `StripPlan` in the same result
///   shape (null = bin locally).
/// - `{kind:'detail', id, page, annotations, m0..m5, deviceWidth, deviceHeight,
///   pixelRatio, regionLeft..regionTop}` → replies with transferable command
///   and plan buffers produced by one cancellable worker job.
///
/// Every page request may also carry `hiddenAnnotationSubtypes` (an array of
/// /Subtype names) next to `annotations`: those annotations are left out of
/// the recording (the viewer's display-only subtype filter).
void runPdfRenderWorker() {
  installPdfJpegAccelerator();
  final scope = globalContext as web.DedicatedWorkerGlobalScope;
  PdfDocument? document;
  // The worker's copy of the document image, as in the isolate backend:
  // [workerBytes] is capacity and its first [workerLength] bytes are the
  // revision the worker reflects. It starts as the init buffer. That is the
  // pool's SharedArrayBuffer when the page is cross-origin isolated - shared
  // by every lane and the main thread, so never written - and otherwise an
  // exact-size transferred copy; the first update that appends bytes moves to
  // a private buffer with headroom.
  Uint8List? workerBytes;
  var workerLength = 0;
  var workerBytesShared = false;
  List<int>? populatedRanges;
  final walks = _WorkerWalks();
  // One decoded-image cache per open document. A worker records the same page
  // several times in a scroll (vector-first, full, prerender warm, thumbnail)
  // and each record re-decoded every image; #451's device trace showed one page
  // paying ~900ms of pure-Dart CMYK decode three times. Reuse is exact-match on
  // (stream, target size), so it cannot change what a record renders.
  var imageCacheBytes = 64 << 20;
  var imageCache = PdfImageDecodeCache(maxBytes: imageCacheBytes);
  var flateSampleCache = _BrowserFlateSampleCache();
  var flatePredecoder = _BrowserFlatePredecoder(flateSampleCache);
  var reuseTranscripts = true;
  var collectTimings = false;
  final substituteFontsReady = <String, Future<void>>{};
  PdfCancellationToken? activeToken;
  int? activeRequestId;
  final transcriptCache = PdfWorkerTranscriptCache();
  final pageSurfaces = <int, web.OffscreenCanvas>{};
  final pageSurfaceBitmaps = <int, _PageSurfaceBitmapCache>{};

  // A newly opened document has new streams and may have other pages: drop
  // every cache keyed by the previous document's objects or pages.
  void resetDocumentCaches() {
    imageCache = PdfImageDecodeCache(maxBytes: imageCacheBytes);
    flateSampleCache = _BrowserFlateSampleCache();
    flatePredecoder = _BrowserFlatePredecoder(flateSampleCache);
    for (final cached in pageSurfaceBitmaps.values) {
      cached.dispose();
    }
    pageSurfaceBitmaps.clear();
    transcriptCache.evictPages(null);
  }

  // A host 'trim': let go of what is kept only for reuse, on the same
  // document. The image cache is cleared in place (the timing snapshots hold
  // it); the retained command graphs go, the text cache stays (see
  // PdfWorkerTranscriptCache.trimRetained); the flate samples start over with a fresh predecoder, whose
  // prepared-page set would otherwise skip re-seeding them. It runs only
  // between walks ([trimQueued]): a walk in flight has prepared the decoded
  // stream seeds it is about to read, and trimming under it would send those
  // streams back through the pure-Dart inflate.
  var trimQueued = false;
  void trimDocumentCaches() {
    imageCache.clear();
    transcriptCache.trimRetained();
    flateSampleCache = _BrowserFlateSampleCache();
    flatePredecoder = _BrowserFlatePredecoder(flateSampleCache);
    for (final cached in pageSurfaceBitmaps.values) {
      cached.dispose();
    }
    document?.cos.trimDecodedStreamCache();
  }

  // Moves the open document to the revision an 'update' message describes and
  // returns whether that happened in place. Mirrors the isolate backend: the
  // tail is appended into the worker's own buffer, an append is folded into
  // the open document, and anything else (an undo, or an undo coalesced with
  // the next edit) re-opens the prefix. Throws when the message is malformed
  // (before anything is written) or the revision does not open.
  bool applyRevision(JSObject data) {
    final baseLength =
        (data.getProperty('baseLength'.toJS) as JSNumber).toDartInt;
    final newLength =
        (data.getProperty('newLength'.toJS) as JSNumber).toDartInt;
    final appended = (data.getProperty('bytes'.toJS) as JSUint8Array).toDart;
    final changed = (data.getProperty('changed'.toJS) as JSArray<JSNumber>?)
        ?.toDart
        .map((page) => page.toDartInt)
        .toSet();
    final held = workerBytes;
    if (held == null) throw StateError('no document to update');
    if (newLength != baseLength + appended.length) {
      throw ArgumentError('inconsistent revision length');
    }
    if (baseLength > workerLength) {
      throw ArgumentError('revision base past the held prefix');
    }
    final nextRanges =
        renderWorkerRevisionRanges(populatedRanges, baseLength, newLength);
    // Everything above is validation; nothing is written until here.
    //
    // The tail lands at or past [baseLength]. For an append that is past
    // everything the open document views. Otherwise [baseLength] is not the
    // document's length, so it re-opens below and every cache that saw the old
    // document is dropped before anything reads the overwritten bytes (no walk
    // is running: the caller waited for them).
    //
    // A shared seed is never written: the other lanes and the main thread
    // read it. The first append copies the prefix out instead, which is the
    // one-time cost of keeping the worker across edits. Growth is ~6% plus
    // 1 MB, not doubling, as in the isolate backend: every worker owns its
    // buffer, and the slack absorbs thousands of annotation-sized tails.
    var buffer = held;
    var shared = workerBytesShared;
    if (appended.isNotEmpty) {
      if (shared || newLength > buffer.length) {
        buffer = Uint8List(newLength + (newLength >> 4) + (1 << 20))
          ..setRange(0, baseLength, held);
        shared = false;
      }
      buffer.setRange(baseLength, newLength, appended);
    }
    final live = Uint8List.sublistView(buffer, 0, newLength);
    var incremental = false;
    final doc = document;
    if (doc != null && baseLength == doc.cos.bytes.length) {
      try {
        doc.applyIncrementalUpdate(live);
        incremental = true;
      } catch (_) {
        // Not an append the open document can take (a recovered xref, a
        // malformed section): re-open from the prefix instead.
      }
    }
    if (!incremental) {
      try {
        document = PdfDocument.open(live, populatedRanges: nextRanges);
      } catch (_) {
        document = null;
      }
    }
    workerBytes = buffer;
    workerLength = newLength;
    workerBytesShared = shared;
    populatedRanges = nextRanges;
    if (incremental) {
      // Only the changed pages' renders are stale. The decoded-image and
      // flate-sample caches are keyed by stream object, and an update gives
      // every object it redefines a fresh one, so they stay.
      transcriptCache.evictPages(changed);
      for (final cached in pageSurfaceBitmaps.values) {
        cached.evictPages(changed);
      }
      flatePredecoder.evictPages(changed);
    } else {
      resetDocumentCaches();
    }
    if (document == null) throw StateError('the revision did not open');
    return incremental;
  }

  // The handler MUST stay synchronous (return void): `.toJS` cannot convert a
  // Future-returning function, so an `async` handler fails `dart compile js`
  // ("invalid types in its function signature: Future<Null> Function(...)").
  // The cancellable record below therefore runs in a fire-and-forget inner
  // async closure instead of making the handler itself async.
  scope.onmessage = ((web.MessageEvent event) {
    final data = event.data as JSObject?;
    if (data == null) return;
    final kind = (data.getProperty('kind'.toJS) as JSString?)?.toDart;

    if (kind == 'compressionHello') {
      scope.postMessage(JSObject()
        ..setProperty('kind'.toJS, 'compressionReady'.toJS)
        ..setProperty('version'.toJS, compressionWorkerProtocolVersion.toJS));
      return;
    }

    if (kind == 'compress') {
      try {
        final buffer = data.getProperty('bytes'.toJS) as JSArrayBuffer?;
        final options = data.getProperty('options'.toJS) as JSString?;
        if (buffer == null || options == null) {
          throw const FormatException('Missing compression bytes or options.');
        }
        final bytes = buffer.toDart.asUint8List();
        final compressionOptions = compressionOptionsFromJson(options.toDart);
        scope.postMessage(
          JSObject()..setProperty('kind'.toJS, 'compressionStarted'.toJS),
        );
        final result = PdfCompressor.optimize(
          PdfDocument.open(bytes),
          options: compressionOptions,
        );
        final report = compressionReportToJson(result);
        final out = _tightTransferBuffer(result.bytes);
        scope.postMessage(
          JSObject()
            ..setProperty('kind'.toJS, 'compressionResult'.toJS)
            ..setProperty('bytes'.toJS, out)
            ..setProperty('report'.toJS, report.toJS),
          <JSAny>[out].toJS,
        );
      } catch (error) {
        scope.postMessage(JSObject()
          ..setProperty('kind'.toJS, 'compressionError'.toJS)
          ..setProperty('error'.toJS, error.toString().toJS));
      }
      return;
    }

    if (kind == 'lineArtSurvey') {
      try {
        final buffer = data.getProperty('bytes'.toJS) as JSArrayBuffer?;
        if (buffer == null) {
          throw const FormatException('Missing line-art survey bytes.');
        }
        final strokes = PdfCompressor.countScannedLineArtStrokes(
            PdfDocument.open(buffer.toDart.asUint8List()));
        scope.postMessage(JSObject()
          ..setProperty('kind'.toJS, 'lineArtSurveyResult'.toJS)
          ..setProperty('report'.toJS, lineArtSurveyToJson(strokes).toJS));
      } catch (error) {
        scope.postMessage(JSObject()
          ..setProperty('kind'.toJS, 'compressionError'.toJS)
          ..setProperty('error'.toJS, error.toString().toJS));
      }
      return;
    }

    if (kind == 'init') {
      // Extract AND open inside the try: a malformed transfer (the cast or the
      // ArrayBuffer view can throw on some hosts) must NOT skip the 'ready'
      // reply below, or the main thread waits on it forever. A null document
      // simply declines every page to a local render.
      var shared = false;
      Stopwatch? openClock;
      try {
        shared =
            (data.getProperty('shared'.toJS) as JSBoolean?)?.toDart ?? false;
        reuseTranscripts =
            (data.getProperty('reuseTranscripts'.toJS) as JSBoolean?)?.toDart ??
                true;
        collectTimings =
            (data.getProperty('timings'.toJS) as JSBoolean?)?.toDart ?? false;
        imageCacheBytes =
            (data.getProperty('imageCacheBytes'.toJS) as JSNumber?)
                    ?.toDartInt ??
                imageCacheBytes;
        // Light up the COS-layer facade alongside the trace timings; each
        // result attaches (and resets) its per-job snapshot.
        PdfPerf.enabled = collectTimings;
        if (collectTimings) openClock = Stopwatch()..start();
        final buffer = data.getProperty('bytes'.toJS) as JSObject;
        final bytes = shared
            ? _jsUint8View(buffer).toDart
            : (buffer as JSArrayBuffer).toDart.asUint8List();
        final ranges =
            (data.getProperty('populatedRanges'.toJS) as JSArray<JSNumber>?)
                ?.toDart
                .map((value) => value.toDartInt)
                .toList();
        workerBytes = bytes;
        workerLength = bytes.length;
        workerBytesShared = shared;
        populatedRanges = ranges;
        document = PdfDocument.open(bytes, populatedRanges: ranges);
        resetDocumentCaches(); // new document, new streams
      } catch (_) {
        document = null; // bad transfer / broken document → local renders
      }
      // ALWAYS reply ready, even on failure, so the client never hangs.
      openClock?.stop();
      final ready = JSObject()
        ..setProperty('kind'.toJS, 'ready'.toJS)
        ..setProperty('shared'.toJS, shared.toJS);
      // A bootstrap client can paint page zero before Flutter starts only if
      // it can size the DOM canvas without opening the PDF a second time on
      // the main thread. Keep this optional metadata on the existing ready
      // envelope; established clients ignore unknown fields.
      final readyDocument = document;
      if (readyDocument != null) {
        try {
          final pageCount = readyDocument.pageCount;
          ready.setProperty('pageCount'.toJS, pageCount.toJS);
          if (pageCount > 0) {
            final page = readyDocument.page(0);
            ready
              ..setProperty('pageWidth'.toJS, page.cropBox.width.toJS)
              ..setProperty('pageHeight'.toJS, page.cropBox.height.toJS)
              ..setProperty('pageRotation'.toJS, page.rotation.toJS);
          }
        } catch (_) {
          // Metadata is an optimization only. A malformed page tree still
          // reaches the normal ready/fallback path rather than wedging init.
        }
      }
      // Report the browser-codec capability so a worker that will decline every
      // image (no OffscreenCanvas, etc.) is visible up front rather than
      // discovered as an unexplained main-thread decode cost. See #458.
      final missing = _browserImageDecodeMissing();
      ready.setProperty('browserImageDecode'.toJS, missing.isEmpty.toJS);
      // The worker ships as its own `dart compile js` bundle, separate from
      // the app's main.dart.js, so the app being current is no evidence that
      // the worker is. Report the decode-reuse capability (#451): a worker
      // built before it simply omits the field, which is the only way a trace
      // can distinguish "reuse found nothing" from "this worker cannot reuse".
      ready.setProperty('imageDecodeCache'.toJS, true.toJS);
      // Likewise the 'update' message (protocol version 1): a main bundle
      // only sends one to a worker that says it understands it, so a stale
      // cached worker keeps the restart-per-edit path rather than dropping
      // the update and serving the old revision.
      ready.setProperty('revisionUpdate'.toJS, 1.toJS);
      if (missing.isNotEmpty) {
        ready.setProperty(
          'browserImageDecodeMissing'.toJS,
          missing.join('+').toJS,
        );
      }
      if (openClock != null) {
        ready.setProperty('openUs'.toJS, openClock.elapsedMicroseconds.toJS);
      }
      scope.postMessage(ready);
      return;
    }

    if (kind == 'cancel') {
      final id = (data.getProperty('id'.toJS) as JSNumber?)?.toDartInt;
      if (id != null && id == activeRequestId) {
        activeToken?.cancelled = true;
      } else if (id != null) {
        final ignored = JSObject()
          ..setProperty('kind'.toJS, 'cancelIgnored'.toJS)
          ..setProperty('targetId'.toJS, id.toJS);
        final active = activeRequestId;
        if (active != null) {
          ignored.setProperty('activeId'.toJS, active.toJS);
        }
        scope.postMessage(ignored);
      }
      return;
    }

    if (kind == 'trim') {
      if (!trimQueued) {
        trimQueued = true;
        walks.whenIdle(() {
          trimQueued = false;
          trimDocumentCaches();
        });
      }
      return;
    }

    if (kind == 'releaseSurface') {
      final surfaceId =
          (data.getProperty('surfaceId'.toJS) as JSNumber?)?.toDartInt;
      if (surfaceId != null) {
        pageSurfaces.remove(surfaceId);
        pageSurfaceBitmaps.remove(surfaceId)?.dispose();
      }
      return;
    }

    if (kind == 'surface') {
      final id = (data.getProperty('id'.toJS) as JSNumber).toDartInt;
      final pageIndex = (data.getProperty('page'.toJS) as JSNumber).toDartInt;
      final annotations = _annotationLayerSpec(data);
      final surfaceId =
          (data.getProperty('surfaceId'.toJS) as JSNumber).toDartInt;
      final width =
          (data.getProperty('deviceWidth'.toJS) as JSNumber).toDartInt;
      final height =
          (data.getProperty('deviceHeight'.toJS) as JSNumber).toDartInt;
      final pageColor =
          (data.getProperty('pageColor'.toJS) as JSNumber).toDartInt;
      final regionLeft =
          (data.getProperty('regionLeft'.toJS) as JSNumber?)?.toDartDouble;
      final regionTop =
          (data.getProperty('regionTop'.toJS) as JSNumber?)?.toDartDouble;
      final regionRight =
          (data.getProperty('regionRight'.toJS) as JSNumber?)?.toDartDouble;
      final regionBottom =
          (data.getProperty('regionBottom'.toJS) as JSNumber?)?.toDartDouble;
      final surfacePixelRatio =
          (data.getProperty('pixelRatio'.toJS) as JSNumber?)?.toDartDouble;
      final surfaceRegion = regionLeft != null &&
              regionTop != null &&
              regionRight != null &&
              regionBottom != null &&
              surfacePixelRatio != null
          ? (
              left: regionLeft,
              top: regionTop,
              right: regionRight,
              bottom: regionBottom,
              pixelRatio: surfacePixelRatio,
            )
          : null;
      final rotation =
          (data.getProperty('rotation'.toJS) as JSNumber?)?.toDartInt;
      final supplied = data.getProperty('surface'.toJS);
      if (supplied != null) {
        pageSurfaces[surfaceId] = supplied as web.OffscreenCanvas;
      }
      final wantsBitmap =
          (data.getProperty('bitmap'.toJS) as JSBoolean?)?.toDart ?? false;

      final token = PdfCancellationToken();
      activeToken = token;
      activeRequestId = id;
      walks.run(token, () async {
        final timings = collectTimings ? PdfWorkerPhaseTimings() : null;
        final workerClock = collectTimings ? (Stopwatch()..start()) : null;
        var painted = false;
        web.ImageBitmap? bitmap;
        String? error;
        try {
          final doc = document;
          final surface = wantsBitmap
              ? web.OffscreenCanvas(width, height)
              : pageSurfaces[surfaceId];
          if (doc != null &&
              surface != null &&
              pageIndex >= 0 &&
              pageIndex < doc.pageCount) {
            final cacheKey = _PageSurfaceBitmapKey(
              pageIndex,
              annotations,
              width,
              height,
              pageColor,
              rotation,
            );
            final cached = surfaceRegion == null
                ? pageSurfaceBitmaps[surfaceId]?.lookup(cacheKey)
                : null;
            if (cached != null) {
              painted = _presentPageSurfaceBitmap(
                surface,
                cached,
                width,
                height,
              );
            }
            if (!painted) {
              await flatePredecoder.prepare(
                doc,
                pageIndex,
                token,
                timings: timings,
              );
              final transcript = await transcriptCache.transcriptFor(
                doc,
                pageIndex,
                annotations,
                token,
                yieldInterval: _webRecordYieldOperations,
                timings: timings,
              );
              if (transcript != null && !token.cancelled) {
                var commands = transcript.sourceCommands;
                final profile = wantsBitmap
                    ? pdfWorkerRasterProfile(commands)
                    : pdfBrowserPageSurfaceProfile(
                        commands,
                        allowUndecodedImages: true,
                      );
                if (profile != null) {
                  if (wantsBitmap && surfaceRegion != null) {
                    // Only what reaches this tile, not the whole drawing.
                    final visible = pdfBrowserSurfacePageRect(
                        doc.page(pageIndex), surfaceRegion, rotation);
                    if (visible != null) {
                      commands = transcript.commandsForDetail(visible);
                    }
                  }
                  final substituteFaces = _workerSubstituteFaces(commands);
                  if (substituteFaces.isNotEmpty) {
                    await Future.wait([
                      for (final entry in substituteFaces.entries)
                        substituteFontsReady.putIfAbsent(
                          entry.key,
                          () => _loadWorkerSubstituteFont(scope, entry.value),
                        ),
                    ]);
                    if (token.cancelled) throw PdfCancelledException();
                  }
                  Map<Object, web.CanvasImageSource> browserImages = const {};
                  var browserFrames = const <web.VideoFrame>[];
                  if (profile.needsImageDecode) {
                    final decodeClock =
                        timings == null ? null : (Stopwatch()..start());
                    final tally =
                        timings == null ? null : _BrowserDecodeTally();
                    final page = doc.page(pageIndex);
                    final swap = (rotation ?? page.rotation) == 90 ||
                        (rotation ?? page.rotation) == 270;
                    final pageWidth =
                        swap ? page.cropBox.height : page.cropBox.width;
                    final pageHeight =
                        swap ? page.cropBox.width : page.cropBox.height;
                    final ratio = surfaceRegion?.pixelRatio ??
                        (pageWidth > 0 && pageHeight > 0
                            ? (width / pageWidth + height / pageHeight) / 2
                            : null);
                    final imageCacheBefore = timings == null
                        ? null
                        : _snapshotImageCache(imageCache);
                    final grayFrames = wantsBitmap
                        ? null
                        : await _browserGrayFlateFrames(
                            doc.cos,
                            commands,
                            token,
                            flateSampleCache,
                            tally,
                            // Full-page VideoFrame presentation past ~2x caused a
                            // deferred compositor tail because the destination
                            // canvas itself was enormous. A region surface is
                            // viewport-sized, so it keeps the zero-copy browser
                            // frame at deep zoom.
                            maxPixelRatio: surfaceRegion == null ? ratio : 2,
                          );
                    if (grayFrames == null) {
                      final budgetScale = ratio == null
                          ? 1.0
                          : pdfCommandImageBudgetScale(
                              commands,
                              doc.cos,
                              ratio,
                              pageRasterPixels: width * height,
                            );
                      commands = await _withBrowserDecodedImages(
                        doc.cos,
                        imageCache,
                        commands,
                        token,
                        tally,
                        maxImagePixelRatio: ratio,
                        imageBudgetScale: budgetScale,
                        flateSampleCache: flateSampleCache,
                        decodePlainJpegs: wantsBitmap,
                      );
                      if (wantsBitmap) {
                        commands = _withPortablyDecodedImages(
                          doc.cos,
                          imageCache,
                          commands,
                          maxImagePixelRatio: ratio,
                          imageBudgetScale: budgetScale,
                        );
                      }
                    } else {
                      browserImages = grayFrames.images;
                      browserFrames = grayFrames.frames;
                    }
                    if (decodeClock != null) {
                      decodeClock.stop();
                      timings!.decodeUs += decodeClock.elapsedMicroseconds;
                      timings.imageDecodeSummary = grayFrames == null
                          ? _formatImageDecodeSummary(
                              tally!,
                              imageCache,
                              imageCacheBefore!,
                              flateSampleBytes: flateSampleCache.bytes,
                            )
                          : 'videoGray=${grayFrames.frames.length}';
                    }
                  }
                  final cacheable = !wantsBitmap &&
                      surfaceRegion == null &&
                      width * height <= _pageSurfaceBitmapMaxPixels;
                  final paintCanvas =
                      cacheable ? web.OffscreenCanvas(width, height) : surface;
                  try {
                    painted = paintPdfBrowserPageSurface(
                      canvas: paintCanvas,
                      page: doc.page(pageIndex),
                      commands: commands,
                      width: width,
                      height: height,
                      pageColor: pageColor,
                      rotation: rotation,
                      region: surfaceRegion,
                      commandsAreValidated:
                          browserImages.isNotEmpty || !profile.needsImageDecode,
                      browserImages: browserImages,
                    );
                    if (painted && wantsBitmap) {
                      bitmap = surface.transferToImageBitmap();
                    } else if (painted && cacheable) {
                      final bitmap = paintCanvas.transferToImageBitmap();
                      pageSurfaceBitmaps
                          .putIfAbsent(
                            surfaceId,
                            _PageSurfaceBitmapCache.new,
                          )
                          .store(cacheKey, bitmap);
                      painted = _presentPageSurfaceBitmap(
                        surface,
                        bitmap,
                        width,
                        height,
                      );
                    }
                  } finally {
                    for (final frame in browserFrames) {
                      frame.close();
                    }
                  }
                }
              }
            }
          }
        } on PdfCancelledException {
          painted = false;
        } catch (e, st) {
          painted = false;
          error = '$e\n$st';
        }
        if (identical(activeToken, token)) {
          activeToken = null;
          activeRequestId = null;
        }
        workerClock?.stop();
        _postResult(
          scope,
          id,
          token.cancelled ? null : Uint8List.fromList([painted ? 1 : 0]),
          error,
          timings,
          workerClock?.elapsedMicroseconds,
          bitmap: bitmap,
        );
      });
      return;
    }

    if (kind == 'bin' || kind == 'detail') {
      final id = (data.getProperty('id'.toJS) as JSNumber).toDartInt;
      final page = (data.getProperty('page'.toJS) as JSNumber).toDartInt;
      final annotations = _annotationLayerSpec(data);
      final matrix = <double>[
        for (var i = 0; i < 6; i++)
          (data.getProperty('m$i'.toJS) as JSNumber).toDartDouble,
      ];
      final deviceWidth =
          (data.getProperty('deviceWidth'.toJS) as JSNumber).toDartInt;
      final deviceHeight =
          (data.getProperty('deviceHeight'.toJS) as JSNumber).toDartInt;
      final pixelRatio =
          (data.getProperty('pixelRatio'.toJS) as JSNumber).toDartDouble;
      final slugGlyphs =
          (data.getProperty('slugGlyphs'.toJS) as JSBoolean?)?.toDart ?? false;
      final token = PdfCancellationToken();
      activeToken = token;
      activeRequestId = id;
      walks.run(token, () async {
        final timings = collectTimings ? PdfWorkerPhaseTimings() : null;
        final workerClock = collectTimings ? (Stopwatch()..start()) : null;
        Uint8List? out;
        Uint8List? detailPlan;
        String? error;
        final doc = document;
        try {
          if (doc != null) {
            await flatePredecoder.prepare(
              doc,
              page,
              token,
              timings: timings,
            );
            if (kind == 'detail') {
              final region = PdfRect(
                (data.getProperty('regionLeft'.toJS) as JSNumber).toDartDouble,
                (data.getProperty('regionBottom'.toJS) as JSNumber)
                    .toDartDouble,
                (data.getProperty('regionRight'.toJS) as JSNumber).toDartDouble,
                (data.getProperty('regionTop'.toJS) as JSNumber).toDartDouble,
              );
              final detail = await _recordStripDetailAsync(
                doc,
                imageCache,
                flateSampleCache,
                transcriptCache,
                page,
                annotations,
                matrix,
                deviceWidth,
                deviceHeight,
                pixelRatio,
                region,
                token,
                timings: timings,
              );
              out = detail?.$1;
              detailPlan = detail?.$2;
            } else {
              out = await _binStripsAsync(
                doc,
                transcriptCache,
                page,
                annotations,
                matrix,
                deviceWidth,
                deviceHeight,
                pixelRatio,
                slugGlyphs,
                token,
                timings: timings,
              );
            }
          }
        } on PdfCancelledException {
          out = null;
        } catch (e, st) {
          out = null;
          error = '$e\n$st';
        }
        if (identical(activeToken, token)) {
          activeToken = null;
          activeRequestId = null;
        }
        workerClock?.stop();
        if (detailPlan == null) {
          _postResult(
            scope,
            id,
            out,
            error,
            timings,
            workerClock?.elapsedMicroseconds,
          );
        } else {
          _postDetailResult(
            scope,
            id,
            out!,
            detailPlan,
            timings,
            workerClock?.elapsedMicroseconds,
          );
        }
      });
      return;
    }

    if (kind == 'regionIndex') {
      final id = (data.getProperty('id'.toJS) as JSNumber).toDartInt;
      final page = (data.getProperty('page'.toJS) as JSNumber).toDartInt;
      final annotations = _annotationLayerSpec(data);
      final maxCommands =
          (data.getProperty('maxCommands'.toJS) as JSNumber).toDartInt;
      final buildGrid =
          (data.getProperty('buildGrid'.toJS) as JSBoolean?)?.toDart ?? false;
      final token = PdfCancellationToken();
      activeToken = token;
      activeRequestId = id;
      walks.run(token, () async {
        final timings = collectTimings ? PdfWorkerPhaseTimings() : null;
        final workerClock = collectTimings ? (Stopwatch()..start()) : null;
        Uint8List? out;
        String? error;
        final doc = document;
        try {
          if (doc != null) {
            await flatePredecoder.prepare(
              doc,
              page,
              token,
              timings: timings,
            );
            out = await _buildRegionIndexAsync(
              doc,
              transcriptCache,
              page,
              annotations,
              maxCommands,
              buildGrid,
              token,
              timings: timings,
            );
          }
        } on PdfCancelledException {
          out = null;
        } catch (e, st) {
          out = null;
          error = '$e\n$st';
        }
        if (identical(activeToken, token)) {
          activeToken = null;
          activeRequestId = null;
        }
        workerClock?.stop();
        _postResult(
          scope,
          id,
          out,
          error,
          timings,
          workerClock?.elapsedMicroseconds,
        );
      });
      return;
    }

    if (kind == 'extractText') {
      final id = (data.getProperty('id'.toJS) as JSNumber).toDartInt;
      final page = (data.getProperty('page'.toJS) as JSNumber).toDartInt;
      // Reuse exact metadata captured during a complete page recording. A miss
      // still extracts synchronously off the UI thread (#396).
      activeToken = null;
      activeRequestId = id;
      () async {
        final timings = collectTimings ? PdfWorkerPhaseTimings() : null;
        final workerClock = collectTimings ? (Stopwatch()..start()) : null;
        Uint8List? out;
        String? error;
        final doc = document;
        try {
          if (doc != null && page >= 0 && page < doc.pageCount) {
            out = serializePageText(transcriptCache.textCache.extract(page) ??
                PdfTextExtractor.extract(doc, page));
          }
        } catch (e, st) {
          out = null;
          error = '$e\n$st';
        }
        if (activeRequestId == id) {
          activeToken = null;
          activeRequestId = null;
        }
        workerClock?.stop();
        _postResult(
          scope,
          id,
          out,
          error,
          timings,
          workerClock?.elapsedMicroseconds,
        );
      }();
      return;
    }

    if (kind == 'update') {
      final id = (data.getProperty('id'.toJS) as JSNumber).toDartInt;
      () async {
        var incremental = false;
        String? error;
        try {
          // The main side sends an update only when its slot is free, but
          // its record watchdog can free the slot while a walk is still
          // running here, and the update rewrites the document that walk
          // reads. Cancel the walks and apply once they have unwound.
          while (!walks.isEmpty) {
            await walks.cancelAll();
          }
          incremental = applyRevision(data);
        } catch (e) {
          error = '$e';
        } finally {
          // Always answer: the main side's slot waits on this reply.
          final ack = JSObject()
            ..setProperty('kind'.toJS, 'result'.toJS)
            ..setProperty('id'.toJS, id.toJS)
            ..setProperty('incremental'.toJS, incremental.toJS);
          if (error != null) ack.setProperty('error'.toJS, error.toJS);
          scope.postMessage(ack);
        }
      }();
      return;
    }

    if (kind != 'record') return;
    final id = (data.getProperty('id'.toJS) as JSNumber).toDartInt;
    final page = (data.getProperty('page'.toJS) as JSNumber).toDartInt;
    final annotations = _annotationLayerSpec(data);
    final imagePixelRatio =
        (data.getProperty('imageRatio'.toJS) as JSNumber?)?.toDartDouble;
    // Default true so an older client that doesn't send the flag still decodes.
    final decodeImages =
        (data.getProperty('decodeImages'.toJS) as JSBoolean?)?.toDart ?? true;
    final commandLimit =
        (data.getProperty('commandLimit'.toJS) as JSNumber?)?.toDartInt;
    final regionLeft =
        (data.getProperty('regionLeft'.toJS) as JSNumber?)?.toDartDouble;
    final regionBottom =
        (data.getProperty('regionBottom'.toJS) as JSNumber?)?.toDartDouble;
    final regionRight =
        (data.getProperty('regionRight'.toJS) as JSNumber?)?.toDartDouble;
    final regionTop =
        (data.getProperty('regionTop'.toJS) as JSNumber?)?.toDartDouble;
    final imageDecodeRegion = regionLeft != null &&
            regionBottom != null &&
            regionRight != null &&
            regionTop != null
        ? PdfRect(regionLeft, regionBottom, regionRight, regionTop)
        : null;
    final wantsPartials =
        (data.getProperty('wantsPartials'.toJS) as JSBoolean?)?.toDart ?? false;

    final token = PdfCancellationToken();
    activeToken = token;
    activeRequestId = id;
    // Progressive partials (#564): stream each interim linework prefix only while
    // this record still owns the slot and has not been cancelled, so a preempted
    // record stops immediately (the main thread drops any partial whose id no
    // longer matches its in-flight request anyway).
    void emitPartial(Uint8List bytes) {
      if (activeRequestId == id && !token.cancelled) {
        _postPartial(scope, id, bytes);
      }
    }

    // Fire-and-forget: launch the cancellable walk without awaiting it here, so
    // the message handler returns void (see the note above) while a subsequent
    // 'cancel' message can still flip token.cancelled mid-walk.
    walks.run(token, () async {
      final timings = collectTimings ? PdfWorkerPhaseTimings() : null;
      final workerClock = collectTimings ? (Stopwatch()..start()) : null;
      Uint8List? out;
      String? error;
      final doc = document;
      try {
        if (doc != null) {
          await flatePredecoder.prepare(
            doc,
            page,
            token,
            timings: timings,
          );
          out = await _recordPageAsync(
            doc,
            imageCache,
            flateSampleCache,
            transcriptCache,
            reuseTranscripts,
            page,
            annotations,
            imagePixelRatio,
            decodeImages,
            commandLimit,
            imageDecodeRegion,
            token,
            timings: timings,
            onPartial: wantsPartials ? emitPartial : null,
          );
        }
      } on PdfCancelledException {
        out = null;
      } catch (e, st) {
        out = null; // any failure → the main thread renders this page locally
        error = '$e\n$st';
      }
      // Only clear the active token if it is still ours - a newer record may
      // have replaced it while this one was running.
      if (identical(activeToken, token)) {
        activeToken = null;
        activeRequestId = null;
      }

      workerClock?.stop();
      _postResult(
        scope,
        id,
        out,
        error,
        timings,
        workerClock?.elapsedMicroseconds,
      );
    });
  }).toJS;
}

void _postResult(
  web.DedicatedWorkerGlobalScope scope,
  int id,
  Uint8List? out,
  String? error,
  PdfWorkerPhaseTimings? timings,
  int? workerUs, {
  web.ImageBitmap? bitmap,
}) {
  final result = JSObject()
    ..setProperty('kind'.toJS, 'result'.toJS)
    ..setProperty('id'.toJS, id.toJS);
  _attachTimings(result, timings, workerUs);
  if (out == null) {
    bitmap?.close();
    result.setProperty('buffer'.toJS, null);
    if (error != null) result.setProperty('error'.toJS, error.toJS);
    scope.postMessage(result);
    return;
  }
  // Command-codec results are already tight buffers (`_Writer.takeBytes`).
  // Transfer that storage directly instead of copying the whole transcript a
  // second time on the worker immediately before detaching it. Keep the
  // defensive slice for any future caller that hands this helper a view.
  final jsBuffer = _tightTransferBuffer(out);
  result.setProperty('buffer'.toJS, jsBuffer);
  if (bitmap != null) result.setProperty('bitmap'.toJS, bitmap);
  scope.postMessage(result, <JSAny>[jsBuffer, if (bitmap != null) bitmap].toJS);
}

/// Posts one interim progressive linework prefix (#564) for record [id], without
/// the timings/`result` envelope: the main thread forwards it to the record's
/// onPartial sink and keeps waiting for the `result`. The buffer is transferred
/// zero-copy like a result.
void _postPartial(
  web.DedicatedWorkerGlobalScope scope,
  int id,
  Uint8List partial,
) {
  final jsBuffer = _tightTransferBuffer(partial);
  final message = JSObject()
    ..setProperty('kind'.toJS, 'partial'.toJS)
    ..setProperty('id'.toJS, id.toJS)
    ..setProperty('buffer'.toJS, jsBuffer);
  scope.postMessage(message, <JSAny>[jsBuffer].toJS);
}

void _postDetailResult(
  web.DedicatedWorkerGlobalScope scope,
  int id,
  Uint8List commands,
  Uint8List plan,
  PdfWorkerPhaseTimings? timings,
  int? workerUs,
) {
  final commandBuffer = _tightTransferBuffer(commands);
  final planBuffer = _tightTransferBuffer(plan);
  final result = JSObject()
    ..setProperty('kind'.toJS, 'result'.toJS)
    ..setProperty('id'.toJS, id.toJS)
    ..setProperty('buffer'.toJS, commandBuffer)
    ..setProperty('planBuffer'.toJS, planBuffer);
  _attachTimings(result, timings, workerUs);
  scope.postMessage(result, <JSAny>[commandBuffer, planBuffer].toJS);
}

JSArrayBuffer _tightTransferBuffer(Uint8List bytes) {
  final tight = bytes.offsetInBytes == 0 &&
          bytes.lengthInBytes == bytes.buffer.lengthInBytes
      ? bytes
      : Uint8List.fromList(bytes);
  return tight.buffer.toJS;
}

void _attachTimings(
  JSObject result,
  PdfWorkerPhaseTimings? timings,
  int? workerUs,
) {
  if (timings == null || workerUs == null) return;
  if (PdfPerf.enabled) {
    // Per-job COS-layer delta (reset after attach). The very first job also
    // carries the document-open phases - fine for a diagnostics surface.
    result.setProperty(
        'cosStats'.toJS, jsonEncode(PdfPerf.snapshot().toJson()).toJS);
    PdfPerf.reset();
  }
  result
    ..setProperty('workerUs'.toJS, workerUs.toJS)
    ..setProperty('parseUs'.toJS, timings.parseUs.toJS)
    ..setProperty('interpretUs'.toJS, timings.interpretUs.toJS)
    ..setProperty('streamUs'.toJS, timings.streamUs.toJS)
    ..setProperty('serializeUs'.toJS, timings.serializeUs.toJS)
    ..setProperty('decodeUs'.toJS, timings.decodeUs.toJS)
    ..setProperty('binUs'.toJS, timings.binUs.toJS)
    ..setProperty('transcriptHit'.toJS, timings.transcriptHit.toJS);
  final imageDecode = timings.imageDecodeSummary;
  if (imageDecode != null) {
    result.setProperty('imageDecode'.toJS, imageDecode.toJS);
  }
}

JSUint8Array _jsUint8View(JSObject buffer) {
  final constructor = globalContext['Uint8Array'] as JSFunction?;
  if (constructor == null) throw StateError('Uint8Array is not available');
  return constructor.callAsConstructor<JSUint8Array>(buffer);
}

/// Records one page into a serialized command buffer, yielding periodically
/// so the cancel message handler can fire and set [token.cancelled].
///
/// Duplicated from the isolate backend deliberately: that file imports
/// `dart:isolate`, which does not exist on web, so this entry can't share it.
Future<Uint8List?> _recordPageAsync(
  PdfDocument document,
  PdfImageDecodeCache imageCache,
  _BrowserFlateSampleCache flateSampleCache,
  PdfWorkerTranscriptCache cache,
  bool reuseTranscripts,
  int pageIndex,
  PdfAnnotationLayerSpec annotations,
  double? imagePixelRatio,
  bool decodeImages,
  int? commandLimit,
  PdfRect? imageDecodeRegion,
  PdfCancellationToken token, {
  PdfWorkerPhaseTimings? timings,
  void Function(Uint8List)? onPartial,
}) async {
  if (pageIndex < 0 || pageIndex >= document.pageCount) return null;
  final page = document.page(pageIndex);
  List<PdfRenderCommand> commands;
  Uint8List? coldPlaceholderBuffer;
  if (!reuseTranscripts || (!decodeImages && commandLimit != null)) {
    // Long-jump previews intentionally stop early; building a full transcript
    // here would defeat their latency bound. Ordinary progressive records have
    // no limit and populate the shared transcript below.
    final previewOperationLimit = decodeImages ? null : commandLimit;
    final recorder = RecordingPdfDevice();
    final interpreter = PdfInterpreter(
      cos: document.cos,
      device: previewOperationLimit == null
          ? ClipCompactingPdfDevice.wrap(recorder, cropBox: page.cropBox)
          : recorder,
      cancellation: token,
      collectCharOffsets: previewOperationLimit == null,
    );
    final streamClock = timings == null ? null : (Stopwatch()..start());
    await interpreter.drawPageContentAsync(
      page,
      page.contentBytes(),
      operationLimit: previewOperationLimit,
      yieldInterval: _webRecordYieldOperations,
    );
    if (streamClock != null) {
      streamClock.stop();
      timings!.streamUs += streamClock.elapsedMicroseconds;
    }
    if (token.cancelled) throw const PdfCancelledException();
    final interpretClock = timings == null ? null : (Stopwatch()..start());
    if (previewOperationLimit == null) {
      cache.textCache.record(pageIndex, recorder.commands);
    }
    annotations.drawOn(interpreter, page);
    if (interpretClock != null) {
      interpretClock.stop();
      timings!.interpretUs += interpretClock.elapsedMicroseconds;
    }
    commands = recorder.commands;
  } else {
    final transcript = await cache.transcriptFor(
      document,
      pageIndex,
      annotations,
      token,
      yieldInterval: _webRecordYieldOperations,
      timings: timings,
      onPartial: onPartial,
    );
    if (transcript == null) return null;
    commands = transcript.sourceCommands;
    coldPlaceholderBuffer = transcript.takeInitialPlaceholderWireBuffer();
  }
  final hasImages = commands.any((command) => command is PdfDrawImageCommand);
  // Complete the progressive linework reveal before image decoding. This is
  // the web twin of the isolate backend's fused-record prefix: one decoding
  // record supplies both the image-free first paint and the final buffer. It
  // runs on transcript hits too, where rebuilding the placeholder wire buffer
  // is still cheaper than the old second worker request and serialization.
  if (decodeImages && onPartial != null && hasImages) {
    final vector = (commandLimit == null && imageDecodeRegion == null
            ? coldPlaceholderBuffer
            : null) ??
        serializeCommands(
          commands,
          cos: document.cos,
          decodeImages: false,
          maxImagePixelRatio: imagePixelRatio,
          pageRasterPixels: pdfPageRasterPixels(page.cropBox, imagePixelRatio),
          imageDecodeRegion: imageDecodeRegion,
          imagePlaceholders: true,
          compactStateScopes: true,
        );
    coldPlaceholderBuffer = null;
    if (vector != null) onPartial(vector);
  }
  _BrowserDecodeTally? imageDecodeTally;
  _ImageCacheSnapshot? imageCacheBefore;
  final decodedImages = HashMap<PdfImageRequest, PdfCommandImage>.identity();
  if (decodeImages) {
    final decodeClock = timings == null ? null : (Stopwatch()..start());
    final tally = timings == null ? null : _BrowserDecodeTally();
    imageDecodeTally = tally;
    imageCacheBefore = timings == null ? null : _snapshotImageCache(imageCache);
    final pageRasterPixels = pdfPageRasterPixels(page.cropBox, imagePixelRatio);
    final imageBudgetScale = imagePixelRatio == null
        ? 1.0
        : pdfCommandImageBudgetScale(
            commands,
            document.cos,
            imagePixelRatio,
            imageDecodeRegion: imageDecodeRegion,
            pageRasterPixels: pageRasterPixels,
          );
    commands = await _withBrowserDecodedImages(
      document.cos,
      imageCache,
      commands,
      token,
      tally,
      maxImagePixelRatio: imagePixelRatio,
      imageBudgetScale: imageBudgetScale,
      imageDecodeRegion: imageDecodeRegion,
      flateSampleCache: flateSampleCache,
      decodedImages: decodedImages,
    );
    if (decodeClock != null) {
      decodeClock.stop();
      timings!.decodeUs += decodeClock.elapsedMicroseconds;
    }
  }
  // Decode the page's images in the worker too: the buffer carries
  // premultiplied RGBA so the main thread only runs the engine codec. On web
  // this matters more than on native - there is no separate raster thread, so
  // the pure-Dart inflate/colour-convert would otherwise block frames. #73.
  // imagePixelRatio caps each image to display resolution before it crosses the
  // postMessage boundary, so a sheet-sized raster underlay ships at a few MB
  // instead of hundreds. decodeImages false skips the decode entirely for the
  // fast vector-first pass of progressive rendering.
  final serializeClock = timings == null ? null : (Stopwatch()..start());
  final canReuseColdBuffer = coldPlaceholderBuffer != null &&
      commandLimit == null &&
      imageDecodeRegion == null &&
      (!decodeImages || !hasImages);
  final result = canReuseColdBuffer
      ? coldPlaceholderBuffer
      : serializeCommands(
          commands,
          cos: document.cos,
          decodeImages: decodeImages,
          imageDecodeFilter: _webWorkerImageDecodeFilter,
          decodedImages: decodedImages,
          maxImagePixelRatio: imagePixelRatio,
          pageRasterPixels: pdfPageRasterPixels(page.cropBox, imagePixelRatio),
          imageDecodeRegion: imageDecodeRegion,
          imagePlaceholders: !decodeImages,
          commandLimit: commandLimit,
          imageCache: imageCache,
          compactStateScopes: true,
        );
  if (serializeClock != null) {
    serializeClock.stop();
    timings!.serializeUs += serializeClock.elapsedMicroseconds;
  }
  // Read the cache after serialization. The pure-Dart decoder runs inside
  // serializeCommands, so the old pre-serialize snapshot hid precisely the
  // region/native lookups this diagnostic is meant to distinguish. Report a
  // per-request delta beside the lifetime total: zero lookups on a detail job
  // means the format used its direct region decoder, not that a populated key
  // failed to match.
  if (imageDecodeTally != null) {
    timings!.imageDecodeSummary = _formatImageDecodeSummary(
      imageDecodeTally,
      imageCache,
      imageCacheBefore!,
      flateSampleBytes: flateSampleCache.bytes,
    );
  }
  return result;
}

Future<Uint8List?> _binStripsAsync(
  PdfDocument document,
  PdfWorkerTranscriptCache cache,
  int pageIndex,
  PdfAnnotationLayerSpec annotations,
  List<double> matrix,
  int deviceWidth,
  int deviceHeight,
  double pixelRatio,
  bool slugGlyphs,
  PdfCancellationToken token, {
  PdfWorkerPhaseTimings? timings,
}) async {
  final transcript = await cache.transcriptFor(
    document,
    pageIndex,
    annotations,
    token,
    yieldInterval: _webRecordYieldOperations,
    timings: timings,
  );
  if (transcript == null) return null;
  final binner = StripPlanBinner(
    pageToDevice: PdfMatrix(
      matrix[0],
      matrix[1],
      matrix[2],
      matrix[3],
      matrix[4],
      matrix[5],
    ),
    deviceWidth: deviceWidth,
    deviceHeight: deviceHeight,
    pixelRatio: pixelRatio,
    slugGlyphs: slugGlyphs,
  );
  final binClock = timings == null ? null : (Stopwatch()..start());
  await binner.bin(transcript.wireCommands, cancellation: token);
  if (binClock != null) {
    binClock.stop();
    timings!.binUs += binClock.elapsedMicroseconds;
  }
  return encodeStripPlan(binner.finish());
}

/// Produces the image-bearing command buffer and the plan binned from that
/// exact round trip in one web-worker job. Keeping the pair together prevents
/// a region-cropped image transform from drifting away from the plan that
/// replays it.
Future<(Uint8List, Uint8List)?> _recordStripDetailAsync(
  PdfDocument document,
  PdfImageDecodeCache imageCache,
  _BrowserFlateSampleCache flateSampleCache,
  PdfWorkerTranscriptCache cache,
  int pageIndex,
  PdfAnnotationLayerSpec annotations,
  List<double> matrix,
  int deviceWidth,
  int deviceHeight,
  double pixelRatio,
  PdfRect imageDecodeRegion,
  PdfCancellationToken token, {
  PdfWorkerPhaseTimings? timings,
}) async {
  final transcript = await cache.transcriptFor(
    document,
    pageIndex,
    annotations,
    token,
    yieldInterval: _webRecordYieldOperations,
    timings: timings,
  );
  if (transcript == null) return null;
  // The transcript index carries the same conservative paint bounds used by
  // retained-scene region replay. Select before decoding or serializing so a
  // narrow CAD viewport does not repeatedly ship and strip-bin the other
  // tens/hundreds of thousands of offscreen operations.
  var sourceCommands = transcript.commandsForDetail(imageDecodeRegion);
  final detailCommandCount = sourceCommands.length;
  final transcriptCommandCount = transcript.sourceCommands.length;
  if (token.cancelled) throw const PdfCancelledException();

  // DCT images use the browser codec on web. Other image formats continue
  // through serializeCommands' pure-Dart, region-aware decoder.
  final decodeClock = timings == null ? null : (Stopwatch()..start());
  final tally = timings == null ? null : _BrowserDecodeTally();
  final imageCacheBefore =
      timings == null ? null : _snapshotImageCache(imageCache);
  sourceCommands = await _withBrowserDecodedImages(
    document.cos,
    imageCache,
    sourceCommands,
    token,
    tally,
    imageDecodeRegion: imageDecodeRegion,
    flateSampleCache: flateSampleCache,
  );
  if (decodeClock != null) {
    decodeClock.stop();
    timings!.decodeUs += decodeClock.elapsedMicroseconds;
  }
  if (token.cancelled) throw const PdfCancelledException();
  final serializeClock = timings == null ? null : (Stopwatch()..start());
  final commandBuffer = serializeCommands(
    sourceCommands,
    cos: document.cos,
    decodeImages: true,
    imageDecodeFilter: _webWorkerImageDecodeFilter,
    maxImagePixelRatio: pixelRatio,
    imageDecodeRegion: imageDecodeRegion,
    imageCache: imageCache,
    compactStateScopes: true,
  );
  if (serializeClock != null) {
    serializeClock.stop();
    timings!.serializeUs += serializeClock.elapsedMicroseconds;
  }
  if (tally != null) {
    timings!.imageDecodeSummary = '${_formatImageDecodeSummary(
      tally,
      imageCache,
      imageCacheBefore!,
      flateSampleBytes: flateSampleCache.bytes,
    )} regionCommands=$detailCommandCount/$transcriptCommandCount';
  }
  if (commandBuffer == null) return null;
  if (token.cancelled) throw const PdfCancelledException();

  final commands = deserializeCommands(commandBuffer);
  final binner = StripPlanBinner(
    pageToDevice: PdfMatrix(
      matrix[0],
      matrix[1],
      matrix[2],
      matrix[3],
      matrix[4],
      matrix[5],
    ),
    deviceWidth: deviceWidth,
    deviceHeight: deviceHeight,
    pixelRatio: pixelRatio,
  );
  final binClock = timings == null ? null : (Stopwatch()..start());
  await binner.bin(commands, cancellation: token);
  if (binClock != null) {
    binClock.stop();
    timings!.binUs += binClock.elapsedMicroseconds;
  }
  return (commandBuffer, encodeStripPlan(binner.finish()));
}

/// Keeps browser-friendly DCT images compressed until the consuming isolate
/// on web.
///
/// `createImageBitmap` can hand an ordinary RGB/gray JPEG directly to Flutter
/// without a worker-canvas readback or a multi-megabyte RGBA transfer. A CMYK
/// JPEG is different: the browser codec cannot preserve its four PDF ink
/// components, while the portable worker decoder is both colour-correct and
/// cached across page records. Deferring those made a warm worker-cache hit a
/// several-hundred-millisecond main-isolate decode on image-heavy pages.
///
/// A DCT soft mask over a portable non-DCT base stays in this worker: the
/// installed libjpeg-turbo module supplies the grayscale plane without a
/// platform readback, while browser-native Flate preparation has already
/// seeded the base stream. That produces one composited surface instead of a
/// base+mask pair and removes the consumer's saveLayer cost. When the base is
/// itself DCT, keep both streams compressed for the consumer; otherwise the
/// worker would also have to materialize the colour JPEG before transfer.
/// Non-DCT images keep the existing worker decode, including native
/// CompressionStream inflation for simple Flate.
bool _webWorkerImageDecodeFilter(
  CosDocument cos,
  PdfImageRequest request,
) {
  if (request.decoded != null) return true;
  final dict = request.stream.dictionary;
  // The mask decides the path for the whole composite. Check it before the
  // base: a CMYK JPEG under a DCT /SMask is not the standalone-CMYK case below
  // and would otherwise return early after doing expensive pure JPEG work.
  final softMask = cos.resolve(dict['SMask']);
  if (softMask is CosStream) {
    final maskFilters = pdfImageFilters(cos, softMask.dictionary);
    if (maskFilters.contains('DCTDecode') || maskFilters.contains('DCT')) {
      final baseFilters = pdfImageFilters(cos, dict);
      return !baseFilters.contains('DCTDecode') && !baseFilters.contains('DCT');
    }
  }
  final filters = pdfImageFilters(cos, dict);
  if (filters.contains('DCTDecode') || filters.contains('DCT')) {
    // DeviceCMYK is precisely the DCT flavour the pure decoder supports. Keep
    // it in the worker so repeated pages/preview records reuse converted RGBA.
    return pdfImageColorFamily(cos, dict) == 'DeviceCMYK';
  }
  return true;
}

/// Builds the region-replay spatial index from the page's cached wire
/// transcript and serializes it, or null when the page can't be offloaded.
/// Mirrors the isolate backend's `_buildRegionIndexAsync`; duplicated because
/// this entry can't import `dart:isolate`.
Future<Uint8List?> _buildRegionIndexAsync(
  PdfDocument document,
  PdfWorkerTranscriptCache cache,
  int pageIndex,
  PdfAnnotationLayerSpec annotations,
  int maxCommands,
  bool buildGrid,
  PdfCancellationToken token, {
  PdfWorkerPhaseTimings? timings,
}) async {
  final transcript = await cache.transcriptFor(
    document,
    pageIndex,
    annotations,
    token,
    yieldInterval: _webRecordYieldOperations,
    timings: timings,
  );
  if (transcript == null) return null;
  if (token.cancelled) throw const PdfCancelledException();
  final index = transcript.regionIndex(
    maxCommands: maxCommands,
    buildGrid: buildGrid,
  );
  return serializeRegionReplayIndex(index);
}

Future<List<PdfRenderCommand>> _withBrowserDecodedImages(
  CosDocument cos,
  PdfImageDecodeCache imageCache,
  List<PdfRenderCommand> commands,
  PdfCancellationToken token,
  _BrowserDecodeTally? tally, {
  double? maxImagePixelRatio,
  double imageBudgetScale = 1.0,
  PdfRect? imageDecodeRegion,
  _BrowserFlateSampleCache? flateSampleCache,
  Map<PdfImageRequest, PdfCommandImage>? decodedImages,
  bool decodePlainJpegs = false,
}) async {
  var changed = false;
  final out = <PdfRenderCommand>[];
  final regionSampleStreams = imageDecodeRegion != null &&
          maxImagePixelRatio == null &&
          flateSampleCache != null
      ? HashSet<CosStream>.identity()
      : null;
  for (final command in commands) {
    if (token.cancelled) throw PdfCancelledException();
    switch (command) {
      case PdfDrawImageCommand(:final request):
        if (request.isInline || request.decoded != null) {
          out.add(command);
          continue;
        }
        // Region records eventually pass through serializeCommands, whose
        // imageDecodeRegion path replaces an off-region draw with
        // one transparent pixel. Do not predecode that draw first. The native
        // Flate acceleration used to inflate and colour-convert every image on
        // the page here, only for the serializer to throw almost all of those
        // pixels away. A tiled CAD sheet with 52 requests consequently spent
        // ~8.5 s per small pan and queued newer viewport regions behind stale
        // work.
        if (imageDecodeRegion != null &&
            _imageOutsideRegion(request, imageDecodeRegion)) {
          tally?.regionSkip();
          out.add(command);
          continue;
        }
        final filters = pdfImageFilters(cos, request.stream.dictionary);
        if (regionSampleStreams != null) {
          // A detail record deliberately leaves Flate/CCITT pixels to
          // serializeCommands' region-aware decoder. On web, however, that
          // used to make the serializer reinflate each intersecting Flate
          // plane with package:archive even when the browser-native full-page
          // pass had already retained those samples. Re-seed the COS decoded
          // stream LRU from the worker's bounded sample cache (or populate it
          // natively on the first region) so the unchanged region decoder can
          // crop/scale the same bytes without another inflate.
          //
          // Include a direct mask stream: Indexed CAD tiles sometimes carry a
          // separate packed stencil that the region decoder consumes while
          // decoding the base image.
          final streams = <CosStream>[request.stream];
          for (final key in const ['Mask', 'SMask']) {
            try {
              final object = cos.resolve(request.stream.dictionary[key]);
              if (object is CosStream) streams.add(object);
            } catch (_) {
              // A broken optional mask remains the image decoder's problem;
              // sample warming must never make a previously lenient detail
              // record fail as a whole.
            }
          }
          for (final stream in streams) {
            if (!regionSampleStreams.add(stream)) continue;
            final reused = await _seedBrowserFlateRegionSamples(
              cos,
              stream,
              flateSampleCache!,
            );
            if (reused == true) {
              tally?.regionFlateReuse++;
            } else if (reused == false) {
              tally?.regionFlate++;
            }
          }
        }
        PdfDecodedPixels? decoded;
        final hasDctBase =
            filters.contains('DCTDecode') || filters.contains('DCT');
        // A standalone JPEG is cheaper on the consumer: createImageBitmap can
        // hand its ImageBitmap straight to Flutter without an OffscreenCanvas
        // readback or a multi-megabyte RGBA transfer. Keep the worker codec for
        // composites whose DCT soft mask requires CPU alpha bytes. CMYK bases
        // also remain compressed here and take serializeCommands' portable,
        // colour-correct decoder below.
        if (hasDctBase &&
            !decodePlainJpegs &&
            pdfImageDctSoftMaskBytes(cos, request.stream.dictionary) == null) {
          if (maxImagePixelRatio != null &&
              pdfImageColorFamily(cos, request.stream.dictionary) ==
                  'DeviceCMYK') {
            final target = _browserImageTarget(
              cos,
              request,
              maxImagePixelRatio,
              imageBudgetScale,
            );
            if (target != null) {
              decoded = imageCache.get(
                request.stream,
                target.$1,
                target.$2,
              );
              if (decoded == null) {
                decoded = await _decodeBrowserFlateSoftMaskComposite(
                  cos,
                  request.stream,
                  target.$1,
                  target.$2,
                  flateSampleCache,
                );
                if (decoded != null) {
                  // One exact target size (see PdfImageDecodeCache's
                  // maxTransientEntryBytes).
                  imageCache.put(
                    request.stream,
                    target.$1,
                    target.$2,
                    decoded,
                    reusable: false,
                  );
                  tally?.flate++;
                }
              } else {
                tally?.reused();
              }
            }
          }
          if (decoded == null) {
            tally?.decline('consumerDct');
            out.add(command);
            continue;
          }
        }
        if (decoded == null) {
          final isFlate = filters.length == 1 &&
              (filters.single == 'FlateDecode' || filters.single == 'Fl');
          if (isFlate && maxImagePixelRatio != null) {
            // dart2js's package:archive inflate dominated scanned pages even
            // after their RGBA payload was capped to the fit raster. Let
            // Chrome's native Compression Streams implementation inflate
            // simple Flate RGB/gray samples, then use the same target-sized
            // pure-Dart colour conversion as every other decoder. Unsupported
            // image semantics fall through untouched to serializeCommands'
            // general path.
            final target = _browserFlateTarget(
              cos,
              request,
              maxImagePixelRatio,
              budgetScale: imageBudgetScale,
            );
            // A DecompressionStream costs milliseconds to set up and drain,
            // however little it inflates, and a page tiled from hundreds of
            // small images pays that once per image. Small images (and their
            // /Mask, which _decodeBrowserFlate inflates alongside) take the
            // general path's synchronous inflate instead.
            if (target != null &&
                !_smallBrowserFlateImage(cos, request.stream)) {
              decoded = imageCache.get(
                request.stream,
                target.$1,
                target.$2,
              );
              if (decoded == null) {
                decoded = await _decodeBrowserFlate(
                  cos,
                  request.stream,
                  filters.single,
                  target.$1,
                  target.$2,
                  flateSampleCache,
                );
                if (decoded != null) {
                  imageCache.put(
                    request.stream,
                    target.$1,
                    target.$2,
                    decoded,
                    reusable: false,
                  );
                  tally?.flate++;
                } else {
                  tally?.decline('flateNative');
                }
              } else {
                tally?.reused();
              }
            } else if (target == null) {
              // Everything else with Flate samples - a scan under its soft
              // mask, an ICC or CMYK picture, a colour tile under a stencil -
              // keeps the portable decoder and only has its planes inflated
              // natively.
              final image = await _decodeWithBrowserInflatedPlanes(
                cos,
                request,
                imageCache,
                flateSampleCache,
                maxImagePixelRatio: maxImagePixelRatio,
                budgetScale: imageBudgetScale,
                imageDecodeRegion: imageDecodeRegion,
              );
              if (token.cancelled) throw const PdfCancelledException();
              if (image != null) {
                tally?.planes++;
                if (imageDecodeRegion == null) {
                  decoded = image.decoded;
                } else {
                  // Already cropped: a decoded request would be planned
                  // against the region a second time.
                  decodedImages?[request] = image;
                }
              }
            }
          } else {
            // The browser JPEG codec decodes at native resolution with no
            // target, so one entry per stream serves every record of the page.
            // Uncached, a page recorded three times in a scroll ran the codec
            // three times - ~330-630ms each in the device trace (#451).
            decoded = imageCache.get(
              request.stream,
              null,
              null,
            );
            if (decoded == null) {
              decoded =
                  await _decodeWithBrowserCodec(cos, request.stream, tally);
              if (decoded != null) {
                imageCache.put(request.stream, null, null, decoded,
                    reusable: true);
              }
            } else {
              tally?.reused();
            }
          }
        }
        if (decoded == null) {
          out.add(command);
        } else {
          changed = true;
          out.add(PdfDrawImageCommand(_withDecodedPixels(request, decoded)));
        }
      case PdfEndSoftMaskedCommand(
          :final luminosity,
          :final backdrop,
          :final maskCommands,
          :final backdropLuminance,
          :final transferScale,
          :final transferOffset,
        ):
        final decodedMaskCommands = await _withBrowserDecodedImages(
          cos,
          imageCache,
          maskCommands,
          token,
          tally,
          maxImagePixelRatio: maxImagePixelRatio,
          imageBudgetScale: imageBudgetScale,
          imageDecodeRegion: imageDecodeRegion,
          flateSampleCache: flateSampleCache,
          decodedImages: decodedImages,
        );
        if (!identical(decodedMaskCommands, maskCommands)) changed = true;
        out.add(
          PdfEndSoftMaskedCommand(
            luminosity: luminosity,
            backdrop: backdrop,
            maskCommands: decodedMaskCommands,
            backdropLuminance: backdropLuminance,
            transferScale: transferScale,
            transferOffset: transferOffset,
          ),
        );
      default:
        out.add(command);
    }
  }
  return changed ? out : commands;
}

/// [commands] with every image [_withBrowserDecodedImages] left compressed
/// decoded by the portable decoder, as serializeCommands does when it ships
/// them. An image that decoder cannot read either stays as it is.
List<PdfRenderCommand> _withPortablyDecodedImages(
  CosDocument cos,
  PdfImageDecodeCache imageCache,
  List<PdfRenderCommand> commands, {
  double? maxImagePixelRatio,
  double imageBudgetScale = 1.0,
}) =>
    [
      for (final command in commands)
        if (command case PdfDrawImageCommand(:final request)
            when request.decoded == null)
          if (decodeCommandImage(cos, request,
                  maxImagePixelRatio: maxImagePixelRatio,
                  budgetScale: imageBudgetScale,
                  imageCache: imageCache)
              case final image?)
            PdfDrawImageCommand(
                _withDecodedPixels(image.request, image.decoded))
          else
            command
        else
          command,
    ];

/// Whether the page-space bounds of [request]'s image miss [region] - the same
/// test serializeCommands' region plan uses to ship a transparent pixel
/// instead (any invertible placement, rotated or skewed included).
bool _imageOutsideRegion(
  PdfImageRequest request,
  PdfRect region,
) {
  final t = request.transform;
  const epsilon = 1e-9;
  final det = t.a * t.d - t.b * t.c;
  if (!(det.abs() > epsilon) || !det.isFinite) return false;
  final xs = [t.e, t.e + t.a, t.e + t.c, t.e + t.a + t.c];
  final ys = [t.f, t.f + t.b, t.f + t.d, t.f + t.b + t.d];
  return xs.reduce(math.max) <= region.left ||
      xs.reduce(math.min) >= region.right ||
      ys.reduce(math.max) <= region.bottom ||
      ys.reduce(math.min) >= region.top;
}

(int, int)? _browserFlateTarget(
  CosDocument cos,
  PdfImageRequest request,
  double ratio, {
  double budgetScale = 1.0,
}) {
  if (!globalContext.has('DecompressionStream')) return null;
  final dict = request.stream.dictionary;
  if (dict.containsKey('SMask')) return null;
  final bits = cos.resolve(dict['BitsPerComponent']);
  if (bits is! CosInteger) return null;
  final isMask = cos.resolve(dict['ImageMask']) == const CosBoolean(true);
  final mask = cos.resolve(dict['Mask']);
  final family = pdfImageColorFamily(cos, dict);
  final supportedMask =
      mask is CosNull || mask is CosArray || mask is CosStream;

  // The shared scaled decoder handles packed Indexed samples directly,
  // without ever expanding the native image to RGBA. Large-format CAD exports
  // commonly pair an 8-bit Indexed underlay with a separate 1-bit stencil
  // /Mask (ly9 page 22 is one). Keeping that pair on dart2js's zlib path made
  // a fit-width page spend more than a second inflating a few megabytes of
  // samples, even though the final raster needed under one megapixel.
  // Browser-native inflate changes only how the Flate filters are evaluated;
  // the established shared decoder still owns /Decode polarity, palette
  // lookup, masking, and target-sized scaling. If the mask itself is not a
  // simple Flate stream, _decodeBrowserFlate declines and the serializer's
  // fully general portable path remains the fallback.
  if (family == 'Indexed' &&
      supportedMask &&
      (bits.value == 1 ||
          bits.value == 2 ||
          bits.value == 4 ||
          bits.value == 8)) {
    return _browserImageTarget(cos, request, ratio, budgetScale);
  }

  // One-bit gray/stencil images use the same direct packed-sample path.
  if (bits.value == 1) {
    if (isMask) {
      return _browserImageTarget(cos, request, ratio, budgetScale);
    }
    final colorSpace = cos.resolve(dict['ColorSpace']);
    final directGray = family == 'DeviceGray' &&
        colorSpace is CosName &&
        (colorSpace.value == 'DeviceGray' || colorSpace.value == 'G') &&
        supportedMask;
    return directGray
        ? _browserImageTarget(cos, request, ratio, budgetScale)
        : null;
  }
  if (bits.value != 8 || dict.containsKey('Mask')) return null;
  final components = switch (family) {
    'DeviceGray' => 1,
    'DeviceRGB' => 3,
    _ => 0,
  };
  if (components == 0 || pdfImageDecodeRanges(cos, dict, components) != null) {
    return null;
  }
  final colorSpace = cos.resolve(dict['ColorSpace']);
  if (colorSpace is! CosName ||
      (family == 'DeviceGray' &&
          colorSpace.value != 'DeviceGray' &&
          colorSpace.value != 'G') ||
      (family == 'DeviceRGB' &&
          colorSpace.value != 'DeviceRGB' &&
          colorSpace.value != 'RGB')) {
    return null;
  }
  return _browserImageTarget(cos, request, ratio, budgetScale);
}

(int, int)? _browserImageTarget(
    CosDocument cos, PdfImageRequest request, double ratio,
    [double budgetScale = 1.0]) {
  final dict = request.stream.dictionary;
  final width = cos.resolve(dict['Width']);
  final height = cos.resolve(dict['Height']);
  if (width is! CosInteger ||
      height is! CosInteger ||
      width.value <= 0 ||
      height.value <= 0) {
    return null;
  }
  final transform = request.transform;
  final widthPts =
      math.sqrt(transform.a * transform.a + transform.b * transform.b);
  final heightPts =
      math.sqrt(transform.c * transform.c + transform.d * transform.d);
  final capped = cappedImagePixelSize(
    width.value,
    height.value,
    widthPts,
    heightPts,
    ratio,
    headroom: 1,
  );
  if (budgetScale >= 1) return capped;
  return (
    (capped.$1 * budgetScale).ceil().clamp(1, width.value),
    (capped.$2 * budgetScale).ceil().clamp(1, height.value),
  );
}

Future<PdfDecodedPixels?> _decodeBrowserFlateSoftMaskComposite(
  CosDocument cos,
  CosStream stream,
  int targetWidth,
  int targetHeight,
  _BrowserFlateSampleCache? sampleCache,
) async {
  final dict = stream.dictionary;
  final softMask = cos.resolve(dict['SMask']);
  if (softMask is! CosStream) return null;
  final filters = pdfImageFilters(cos, softMask.dictionary);
  if (filters.length != 1 ||
      (filters.single != 'FlateDecode' && filters.single != 'Fl')) {
    return null;
  }
  try {
    final clock = _workerPerfLogEnabled ? (Stopwatch()..start()) : null;
    final samples = await _inflateBrowserFlateSamples(
      cos,
      softMask,
      filters.single,
      sampleCache,
    );
    final inflateMs = clock?.elapsedMicroseconds ?? 0;
    final maskEntries = Map<String, CosObject>.from(
      softMask.dictionary.entries,
    )
      ..remove('Filter')
      ..remove('DecodeParms')
      ..remove('DP');
    final parentEntries = Map<String, CosObject>.from(dict.entries)
      ..['SMask'] = CosStream(CosDictionary(maskEntries), samples);
    final base = decodePdfImageBase(
      cos,
      stream,
      targetWidth: targetWidth,
      targetHeight: targetHeight,
    );
    if (base == null) return null;
    final baseMs = (clock?.elapsedMicroseconds ?? 0) - inflateMs;
    final mask = pdfImageSoftMask(
      cos,
      CosDictionary(parentEntries),
      targetWidth: base.width,
      targetHeight: base.height,
    );
    if (mask == null) return null;
    final maskMs =
        (clock?.elapsedMicroseconds ?? inflateMs + baseMs) - inflateMs - baseMs;
    final applied = pdfApplyImageAlpha(
      base.rgba,
      base.width,
      base.height,
      mask,
      premultiply: true,
    );
    if (clock != null) {
      final totalUs = clock.elapsedMicroseconds;
      final alphaUs = totalUs - inflateMs - baseMs - maskMs;
      _workerPerfLog(
        'flate-smask ${base.width}x${base.height} '
        'baseFilters=${pdfImageFilters(cos, dict).join('+')} '
        'baseEncoded=${stream.rawBytes.length} '
        'colorSpace=${cos.resolve(dict['ColorSpace'])} '
        'decode=${cos.resolve(dict['Decode'])} '
        'colorKey=${cos.resolve(dict['Mask'])} '
        'samples=${samples.length} '
        'inflate=${(inflateMs / 1000).toStringAsFixed(1)}ms '
        'base=${(baseMs / 1000).toStringAsFixed(1)}ms '
        'mask=${(maskMs / 1000).toStringAsFixed(1)}ms '
        'alpha=${(alphaUs / 1000).toStringAsFixed(1)}ms '
        'total=${(totalUs / 1000).toStringAsFixed(1)}ms',
      );
    }
    return PdfDecodedPixels(applied.$1, applied.$2, applied.$3);
  } catch (_) {
    return null;
  }
}

Future<PdfDecodedPixels?> _decodeBrowserFlate(
  CosDocument cos,
  CosStream stream,
  String filter,
  int targetWidth,
  int targetHeight,
  _BrowserFlateSampleCache? sampleCache,
) async {
  try {
    final samples = await _inflateBrowserFlateSamples(
      cos,
      stream,
      filter,
      sampleCache,
    );

    // Re-enter the shared image decoder as an unfiltered sample stream. Its
    // direct target-size path expands only targetWidth×targetHeight RGBA,
    // rather than constructing native-resolution RGBA and shrinking it later.
    final entries = Map<String, CosObject>.from(stream.dictionary.entries)
      ..remove('Filter')
      ..remove('DecodeParms')
      ..remove('DP');
    final mask = cos.resolve(entries['Mask']);
    if (mask is CosStream) {
      final maskFilters = pdfImageFilters(cos, mask.dictionary);
      if (maskFilters.length != 1 ||
          (maskFilters.single != 'FlateDecode' && maskFilters.single != 'Fl')) {
        return null;
      }
      final maskSamples = await _inflateBrowserFlateSamples(
        cos,
        mask,
        maskFilters.single,
        sampleCache,
      );
      final maskEntries = Map<String, CosObject>.from(mask.dictionary.entries)
        ..remove('Filter')
        ..remove('DecodeParms')
        ..remove('DP');
      entries['Mask'] = CosStream(CosDictionary(maskEntries), maskSamples);
    }
    return decodePdfImage(
      cos,
      CosStream(CosDictionary(entries), samples),
      targetWidth: targetWidth,
      targetHeight: targetHeight,
      samplesAreDecoded: true,
    );
  } catch (_) {
    return null;
  }
}

/// Whether inflating [stream] in the browser clearly beats the portable
/// decoder, which takes about 3.5 ms per MiB of samples plus 60 ms per MiB of
/// compressed data (node, dart2js -O3). This asks for 20 ms: a browser stream
/// costs ~10 ms to set up and drain however little it holds, and a sheet cut
/// into 145 masked 1.2 MiB tiles recorded 50% slower when each opened one.
bool _worthLendingPlane(CosDocument cos, CosStream stream) {
  final samples = _declaredImageSampleBytes(cos, stream.dictionary);
  return samples != null && samples + 17 * stream.rawBytes.length >= 6 << 20;
}

/// Decodes [request] with the serializer's own portable decoder, reading
/// planes the browser inflated.
///
/// Only the inflate moves: dart2js needs several times as long for it, and a
/// scanned sheet under a soft mask spends most of its decode there. The planes
/// are lent for this one decode and dropped, so a page holds one image's worth
/// at a time. Null when nothing is worth inflating natively or the browser
/// declines; the serializer then decodes the image as before.
Future<PdfCommandImage?> _decodeWithBrowserInflatedPlanes(
  CosDocument cos,
  PdfImageRequest request,
  PdfImageDecodeCache imageCache,
  _BrowserFlateSampleCache? sampleCache, {
  required double maxImagePixelRatio,
  required double budgetScale,
  PdfRect? imageDecodeRegion,
}) async {
  if (request.isLuminosityMask ||
      !globalContext.has('DecompressionStream') ||
      !_webWorkerImageDecodeFilter(cos, request)) {
    return null;
  }
  try {
    if (!commandImageReadsSamples(
      cos,
      request,
      maxImagePixelRatio: maxImagePixelRatio,
      budgetScale: budgetScale,
      imageDecodeRegion: imageDecodeRegion,
      imageCache: imageCache,
    )) {
      return null;
    }
    final planes = HashMap<CosStream, Uint8List>.identity();
    final dict = request.stream.dictionary;
    for (final stream in [
      request.stream,
      cos.resolve(dict['SMask']),
      cos.resolve(dict['Mask']),
    ]) {
      if (stream is! CosStream || !_worthLendingPlane(cos, stream)) continue;
      final filter = _singleFlateFilter(cos, stream.dictionary);
      if (filter == null) continue;
      planes[stream] =
          await _inflateBrowserFlateSamples(cos, stream, filter, sampleCache);
    }
    if (planes.isEmpty) return null;
    return cos.withDecodedStreams<PdfCommandImage?>(
      planes,
      () => decodeCommandImage(
        cos,
        request,
        maxImagePixelRatio: maxImagePixelRatio,
        budgetScale: budgetScale,
        imageDecodeRegion: imageDecodeRegion,
        imageCache: imageCache,
      ),
    );
  } catch (_) {
    return null;
  }
}

Future<Uint8List> _inflateBrowserFlateSamples(
  CosDocument cos,
  CosStream stream,
  String filter,
  _BrowserFlateSampleCache? sampleCache,
) async {
  final cached = sampleCache?[stream];
  if (cached != null) return cached;

  final clock = _workerPerfLogEnabled ? (Stopwatch()..start()) : null;

  // stopBeforeFilter still performs object-key decryption, when needed, but
  // leaves the zlib payload for the browser's native inflater.
  final encoded = cos.decodeStreamData(stream, stopBeforeFilter: filter);
  // The document may live in a SharedArrayBuffer so all pooled workers can
  // open one byte snapshot. Blob deliberately rejects shared views; copying
  // this still-compressed payload (tens of KB for a multi-megapixel scan) is
  // cheap and keeps the multi-megabyte inflated plane native.
  final owned = Uint8List.fromList(encoded);
  final prepareUs = clock?.elapsedMicroseconds ?? 0;
  final decompressor = web.DecompressionStream('deflate');
  // Start the reader before writing so stream backpressure cannot deadlock a
  // large inflated image waiting for a consumer.
  final output = web.Response(decompressor.readable).arrayBuffer().toDart;
  // When the browser rejects the payload (trailing bytes after the zlib
  // stream, say) the write below throws and this future is never awaited.
  // Its rejection must not surface as an uncaught error: that fires the
  // Worker's onerror, and the host then gives up on the whole worker.
  output.ignore();
  final writer = decompressor.writable.getWriter();
  await writer.write(owned.toJS).toDart;
  await writer.close().toDart;
  final buffer = await output;
  var samples = buffer.toDart.asUint8List();
  final inflateUs = (clock?.elapsedMicroseconds ?? prepareUs) - prepareUs;

  final paramsObject = cos.resolve(
    stream.dictionary['DecodeParms'] ?? stream.dictionary['DP'],
  );
  CosDictionary? params;
  if (paramsObject is CosDictionary) {
    params = paramsObject;
  } else if (paramsObject is CosArray && paramsObject.items.isNotEmpty) {
    final first = cos.resolve(paramsObject.items.first);
    if (first is CosDictionary) params = first;
  }
  samples = applyPredictor(samples, params);
  if (clock != null) {
    final totalUs = clock.elapsedMicroseconds;
    _workerPerfLog(
      'flate-native encoded=${encoded.length} decoded=${samples.length} '
      'prepare=${(prepareUs / 1000).toStringAsFixed(1)}ms '
      'stream=${(inflateUs / 1000).toStringAsFixed(1)}ms '
      'predictor=${((totalUs - prepareUs - inflateUs) / 1000).toStringAsFixed(1)}ms',
    );
  }
  sampleCache?.put(stream, samples);
  return samples;
}

Future<
    ({
      Map<Object, web.CanvasImageSource> images,
      List<web.VideoFrame> frames,
    })?> _browserGrayFlateFrames(
  CosDocument cos,
  List<PdfRenderCommand> commands,
  PdfCancellationToken token,
  _BrowserFlateSampleCache sampleCache,
  _BrowserDecodeTally? tally, {
  double? maxPixelRatio,
}) async {
  if (!globalContext.has('VideoFrame')) {
    tally?.decline('videoFrameUnavailable');
    return null;
  }
  // At very deep zoom Chrome may defer a large VideoFrame colour conversion
  // until the transferred canvas composites, moving work past the worker's
  // ready reply. The RGBA path is faster and more predictable there; the
  // native luma frame targets fit/ordinary zoom where avoiding Dart's
  // resample is the material win.
  if (maxPixelRatio == null || maxPixelRatio > 2.1) {
    tally?.decline('videoFrameDeepZoom');
    return null;
  }
  final images = Map<Object, web.CanvasImageSource>.identity();
  final frames = <web.VideoFrame>[];
  var completed = false;
  try {
    for (final command in commands) {
      switch (command) {
        case PdfSaveCommand() || PdfRestoreCommand():
          continue;
        case PdfDrawImageCommand(:final request):
          if (request.isStencil || request.decoded != null) {
            tally?.decline('videoFrameImageState');
            return null;
          }
          final dict = request.stream.dictionary;
          final filters = pdfImageFilters(cos, dict);
          if (filters.length != 1 ||
              (filters.single != 'FlateDecode' && filters.single != 'Fl') ||
              dict.containsKey('SMask') ||
              dict.containsKey('Mask')) {
            tally?.decline('videoFrameFilter');
            return null;
          }
          final bits = cos.resolve(dict['BitsPerComponent']);
          final colorSpace = cos.resolve(dict['ColorSpace']);
          final width = cos.resolve(dict['Width']);
          final height = cos.resolve(dict['Height']);
          if (bits is! CosInteger ||
              bits.value != 8 ||
              colorSpace is! CosName ||
              (colorSpace.value != 'DeviceGray' && colorSpace.value != 'G') ||
              width is! CosInteger ||
              height is! CosInteger ||
              width.value <= 0 ||
              height.value <= 0 ||
              pdfImageDecodeRanges(cos, dict, 1) != null) {
            tally?.decline('videoFrameFormat');
            return null;
          }
          final samples = await _inflateBrowserFlateSamples(
            cos,
            request.stream,
            filters.single,
            sampleCache,
          );
          if (token.cancelled) throw const PdfCancelledException();
          final lumaBytes = width.value * height.value;
          if (samples.length < lumaBytes) {
            tally?.decline('videoFrameLength');
            return null;
          }
          final chromaBytes =
              ((width.value + 1) ~/ 2) * ((height.value + 1) ~/ 2);
          final yuv = Uint8List(lumaBytes + chromaBytes * 2)
            ..setRange(0, lumaBytes, samples)
            ..fillRange(lumaBytes, lumaBytes + chromaBytes * 2, 128);
          final frame = web.VideoFrame(
            yuv.toJS,
            web.VideoFrameBufferInit(
              format: 'I420',
              codedWidth: width.value,
              codedHeight: height.value,
              timestamp: 0,
              colorSpace: web.VideoColorSpaceInit(
                primaries: 'bt709',
                transfer: 'bt709',
                matrix: 'bt709',
                fullRange: true,
              ),
            ),
          );
          frames.add(frame);
          images[request.stream] = frame;
        default:
          tally?.decline('videoFrameCommand');
          return null;
      }
    }
    if (images.isEmpty) return null;
    completed = true;
    return (images: images, frames: frames);
  } catch (error) {
    tally?.decline('videoFrame:${error.runtimeType}');
    return null;
  } finally {
    if (!completed) {
      for (final frame in frames) {
        frame.close();
      }
    }
  }
}

class _BrowserFlateSampleCache {
  static const maxBytes = 32 * 1024 * 1024;

  final LinkedHashMap<CosStream, Uint8List> _entries =
      LinkedHashMap<CosStream, Uint8List>.identity();
  int _bytes = 0;

  int get bytes => _bytes;

  Uint8List? operator [](CosStream stream) {
    final samples = _entries.remove(stream);
    if (samples != null) _entries[stream] = samples;
    return samples;
  }

  void put(CosStream stream, Uint8List samples) {
    if (samples.length > maxBytes) return;
    final old = _entries.remove(stream);
    if (old != null) _bytes -= old.length;
    while (_entries.isNotEmpty && _bytes + samples.length > maxBytes) {
      _bytes -= _entries.remove(_entries.keys.first)!.length;
    }
    _entries[stream] = samples;
    _bytes += samples.length;
  }
}

/// Makes one browser-inflated image plane available to synchronous PDF image
/// decoding. Returns true for a sample-cache hit, false for a native inflate,
/// and null when the stream is not a single Flate stream or native inflate is
/// unavailable/declines.
Future<bool?> _seedBrowserFlateRegionSamples(
  CosDocument cos,
  CosStream stream,
  _BrowserFlateSampleCache sampleCache,
) async {
  final filter = _singleFlateFilter(cos, stream.dictionary);
  if (filter == null || !globalContext.has('DecompressionStream')) return null;
  var isStencil = false;
  try {
    isStencil =
        cos.resolve(stream.dictionary['ImageMask']) == const CosBoolean(true);
  } catch (_) {
    // The decoder remains responsible for malformed optional image metadata.
  }
  // A small plane the full-page pass left to the portable path is not in the
  // sample cache; inflating it natively here would pay the per-stream setup
  // _smallBrowserFlateImage avoids, once per small tile a detail record
  // crosses. The portable decode puts it in the COS cache instead.
  if (sampleCache[stream] == null && _smallBrowserFlateStream(cos, stream)) {
    return null;
  }
  final stencilBytes =
      isStencil ? _declaredStencilSampleBytes(cos, stream.dictionary) : null;
  if (stencilBytes != null &&
      stencilBytes <= CosDocument.decodedStreamCacheItemCapBytes) {
    // Small planes already enter the ordinary COS cache on first use. In
    // particular, a 2048x1754 ImageMask is only ~439 KiB; warming and seeding
    // it buys almost no inflate time and needlessly changes its established
    // path. Colour planes remain eligible below the cap: an 8-bit Indexed CAD
    // tile is only 768 KiB but still paid 79 ms to inflate on its first detail
    // request in the hosted trace.
    return null;
  }
  try {
    final retained = sampleCache[stream];
    final samples = retained ??
        await _inflateBrowserFlateSamples(
          cos,
          stream,
          filter,
          sampleCache,
        );
    // This is the exact decrypt + Flate + predictor result decodeStreamData
    // would produce. The COS cache stores the same Uint8List reference, not a
    // second sample-plane copy. allowOversize is safe here because its total
    // LRU remains bounded; the worker sample cache has its own 32 MiB bound.
    cos.seedDecodedStreamData(stream, samples, allowOversize: true);
    return retained != null;
  } catch (_) {
    // The existing portable, lenient filter path remains the fallback.
    return null;
  }
}

/// Below either size a stream skips the browser's DecompressionStream.
///
/// Setting one up and draining it costs ~10 ms per image in Chrome (800
/// tiles took 8.3 s, #1428). Measured under node (V8, dart2js -O2), the
/// portable inflate takes ~0.3 ms for 64 KiB of samples and ~1 ms for
/// 256 KiB of flat ones, but ~19 ms for 4 MiB of flat samples, which
/// compress to only ~7 KB. So the compressed size alone cannot say an image
/// is cheap: both bounds must hold.
const _smallFlateCompressedBytes = 4096;
const _smallFlateSampleBytes = 256 * 1024;

/// Whether [stream] and its /Mask stream, if any, are small enough to
/// inflate synchronously (see [_smallFlateCompressedBytes]).
bool _smallBrowserFlateImage(CosDocument cos, CosStream stream) {
  if (!_smallBrowserFlateStream(cos, stream)) return false;
  try {
    final mask = cos.resolve(stream.dictionary['Mask']);
    return mask is! CosStream || _smallBrowserFlateStream(cos, mask);
  } catch (_) {
    return false; // Malformed: keep the established native path.
  }
}

bool _smallBrowserFlateStream(CosDocument cos, CosStream stream) {
  if (stream.rawBytes.length >= _smallFlateCompressedBytes) return false;
  final samples = _declaredImageSampleBytes(cos, stream.dictionary);
  return samples != null && samples <= _smallFlateSampleBytes;
}

/// An upper bound on an image stream's inflated size, from /Width, /Height,
/// /BitsPerComponent and the colour space (four components when unknown).
/// Null when the dimensions are missing or invalid.
int? _declaredImageSampleBytes(CosDocument cos, CosDictionary dictionary) {
  try {
    final width = cos.resolve(dictionary['Width']);
    final height = cos.resolve(dictionary['Height']);
    final bitsObject = cos.resolve(dictionary['BitsPerComponent']);
    final stencil =
        cos.resolve(dictionary['ImageMask']) == const CosBoolean(true);
    final bits =
        bitsObject is CosInteger ? bitsObject.value : (stencil ? 1 : 0);
    if (width is! CosInteger ||
        height is! CosInteger ||
        width.value <= 0 ||
        height.value <= 0 ||
        bits <= 0) {
      return null;
    }
    final components = stencil || dictionary['ColorSpace'] == null
        ? 1
        : switch (pdfImageColorFamily(cos, dictionary)) {
            'DeviceGray' || 'Indexed' || 'Separation' => 1,
            'DeviceRGB' || 'Lab' => 3,
            _ => 4,
          };
    // One PNG predictor tag byte per row on top of the packed samples.
    final rowBytes = ((width.value * bits * components + 7) >> 3) + 1;
    return rowBytes * height.value;
  } catch (_) {
    return null;
  }
}

int? _declaredStencilSampleBytes(
  CosDocument cos,
  CosDictionary dictionary,
) {
  try {
    final width = cos.resolve(dictionary['Width']);
    final height = cos.resolve(dictionary['Height']);
    final bits = cos.resolve(dictionary['BitsPerComponent']);
    if (width is! CosInteger ||
        height is! CosInteger ||
        bits is! CosInteger ||
        width.value <= 0 ||
        height.value <= 0 ||
        bits.value <= 0) {
      return null;
    }
    final rowBytes = (width.value * bits.value + 7) >> 3;
    return rowBytes * height.value;
  } catch (_) {
    return null;
  }
}

/// Warms the COS decoded-stream cache with the browser's native inflater.
///
/// Dart2JS's portable zlib decoder is a material part of first-stable-paint on
/// dense real-world pages. The interpreter itself is synchronous, so waiting
/// until it asks [PdfPage.contentBytes] for a compressed page stream is too
/// late to hand that stream to an async browser API. Warm `/Contents`, the
/// compressed object streams needed to resolve the page's resource graph, and
/// only non-image resource streams large enough to benefit. Tiny resource
/// streams remain demand-driven because starting a browser stream costs more
/// than their portable decode. Every consumer afterwards still uses
/// [CosDocument.decodeStreamData], preserving the cross-platform code path and
/// its portable fallback.
class _BrowserFlatePredecoder {
  _BrowserFlatePredecoder(this._sampleCache);

  static const _resourceStreamThreshold = 4096;

  final _BrowserFlateSampleCache _sampleCache;

  final Set<int> _preparedPages = <int>{};
  final Map<CosStream, Future<int>> _attempts =
      HashMap<CosStream, Future<int>>.identity();

  /// Forgets that [pages] (every page when null) were prepared, so the next
  /// walk of one warms its revised streams. Streams already inflated keep
  /// their seeded results; they are keyed by object.
  void evictPages(Set<int>? pages) {
    if (pages == null) {
      _preparedPages.clear();
    } else {
      _preparedPages.removeAll(pages);
    }
  }

  Future<void> prepare(
    PdfDocument document,
    int pageIndex,
    PdfCancellationToken token, {
    PdfWorkerPhaseTimings? timings,
  }) async {
    if (_preparedPages.contains(pageIndex) ||
        !globalContext.has('DecompressionStream') ||
        pageIndex < 0 ||
        pageIndex >= document.pageCount) {
      return;
    }
    if (token.cancelled) throw const PdfCancelledException();

    final clock = timings == null && !_workerPerfLogEnabled
        ? null
        : (Stopwatch()..start());
    final visited = HashSet<CosObject>.identity();
    final counted = HashSet<CosStream>.identity();
    final resourceStreams = HashMap<CosStream, String>.identity();
    final overprintImages = <(CosStream, String)>[];
    final cos = document.cos;
    var declaresOverprint = false;
    var decodedBytes = 0;
    var decodedStreams = 0;

    Future<int> inflate(CosStream stream, String filter) async {
      final attempt =
          _attempts[stream] ??= _inflateAndSeed(cos, stream, filter);
      final bytes = await attempt;
      if (bytes > 0 && counted.add(stream)) {
        decodedStreams++;
        decodedBytes += bytes;
      }
      return bytes;
    }

    Future<void> prepareContainingObjectStream(CosReference reference) async {
      try {
        final entry = cos.xrefEntry(reference.objectNumber);
        if (entry == null || entry.type != CosXrefEntryType.compressed) return;
        final object = cos.getObject(entry.streamObjectNumber, 0);
        if (object is! CosStream) return;
        final filter = _singleFlateFilter(cos, object.dictionary);
        if (filter != null) await inflate(object, filter);
      } catch (_) {
        // Resource discovery is opportunistic; the parser remains the fallback.
      }
    }

    Future<void> visit(CosObject? source, {bool forceStream = false}) async {
      if (token.cancelled) throw const PdfCancelledException();
      if (source is CosReference) {
        await prepareContainingObjectStream(source);
        if (token.cancelled) throw const PdfCancelledException();
      }
      final CosObject object;
      try {
        object = cos.resolve(source);
      } catch (_) {
        return;
      }
      if (!visited.add(object)) return;

      switch (object) {
        case CosStream(:final dictionary):
          // Image planes have their own size-aware browser path and pixel LRU.
          // Only overprint analysis needs their native-resolution samples
          // before the final, size-aware decode.
          final subtype = cos.resolve(dictionary['Subtype']);
          final filter = _singleFlateFilter(cos, dictionary);
          if (subtype is CosName && subtype.value == 'Image') {
            if (filter != null &&
                object.rawBytes.length >= _resourceStreamThreshold) {
              overprintImages.add((object, filter));
            }
            return;
          }
          if (filter != null &&
              (forceStream ||
                  object.rawBytes.length >= _resourceStreamThreshold)) {
            resourceStreams[object] = filter;
          }
          for (final value in dictionary.entries.values) {
            await visit(value);
          }
        case CosDictionary(:final entries):
          if (_resolvesTrue(cos, entries['OP']) ||
              _resolvesTrue(cos, entries['op'])) {
            declaresOverprint = true;
          }
          for (final value in entries.values) {
            await visit(value);
          }
        case CosArray(:final items):
          for (final value in items) {
            await visit(value, forceStream: forceStream);
          }
        default:
          break;
      }
    }

    final page = document.page(pageIndex);
    await visit(page.dict['Contents'], forceStream: true);
    await visit(page.dict['Resources'] ?? page.resources);
    final planned = HashMap<CosStream, String>.identity()
      ..addAll(resourceStreams);
    if (declaresOverprint) {
      for (final (stream, filter) in overprintImages) {
        planned[stream] = filter;
      }
    }
    // Independent streams have no ordering dependency. Four concurrent native
    // inflaters hide browser setup/backpressure latency without allowing a page
    // of image tiles to materialize every full-resolution plane at once.
    const concurrency = 4;
    final entries = planned.entries.toList(growable: false);
    for (var start = 0; start < entries.length; start += concurrency) {
      if (token.cancelled) throw const PdfCancelledException();
      final end = math.min(start + concurrency, entries.length);
      await Future.wait([
        for (var i = start; i < end; i++)
          inflate(entries[i].key, entries[i].value),
      ]);
    }
    if (token.cancelled) throw const PdfCancelledException();
    _preparedPages.add(pageIndex);

    if (clock != null) {
      clock.stop();
      timings?.streamUs += clock.elapsedMicroseconds;
      _workerPerfLog(
        'flate-predecode page=$pageIndex streams=$decodedStreams '
        'bytes=$decodedBytes total='
        '${(clock.elapsedMicroseconds / 1000).toStringAsFixed(1)}ms',
      );
    }
  }

  Future<int> _inflateAndSeed(
    CosDocument cos,
    CosStream stream,
    String filter,
  ) async {
    try {
      final decoded = await _inflateBrowserFlateSamples(
        cos,
        stream,
        filter,
        _sampleCache,
      );
      cos.seedDecodedStreamData(stream, decoded, allowOversize: true);
      return decoded.length;
    } catch (_) {
      // Unsupported/corrupt streams retain the normal lenient portable path.
      return 0;
    }
  }
}

String? _singleFlateFilter(CosDocument cos, CosDictionary dictionary) {
  try {
    final filter = cos.resolve(dictionary['Filter']);
    if (filter is CosName) {
      return filter.value == 'FlateDecode' || filter.value == 'Fl'
          ? filter.value
          : null;
    }
    if (filter is CosArray && filter.items.length == 1) {
      final only = cos.resolve(filter.items.single);
      if (only is CosName &&
          (only.value == 'FlateDecode' || only.value == 'Fl')) {
        return only.value;
      }
    }
  } catch (_) {
    // A malformed resource keeps the ordinary parser/decoder fallback.
  }
  return null;
}

bool _resolvesTrue(CosDocument cos, CosObject? value) {
  try {
    return cos.resolve(value) == const CosBoolean(true);
  } catch (_) {
    return false;
  }
}

PdfImageRequest _withDecodedPixels(
  PdfImageRequest request,
  PdfDecodedPixels decoded,
) =>
    PdfImageRequest(
      stream: request.stream,
      transform: request.transform,
      alpha: request.alpha,
      isStencil: request.isStencil,
      stencilColor: request.stencilColor,
      isInline: request.isInline,
      isLuminosityMask: request.isLuminosityMask,
      decoded: decoded,
      sourceReference: request.sourceReference,
    );

Future<PdfDecodedPixels?> _decodeWithBrowserCodec(
  CosDocument cos,
  CosStream stream,
  _BrowserDecodeTally? tally,
) async {
  if (!_browserImageDecodeAvailable) {
    tally?.decline('noCapability');
    return null;
  }
  final dict = stream.dictionary;
  if (cos.resolve(dict['ImageMask']) == const CosBoolean(true)) {
    tally?.decline('imageMask');
    return null;
  }

  final filters = pdfImageFilters(cos, dict);
  final dctName = filters.contains('DCTDecode')
      ? 'DCTDecode'
      : filters.contains('DCT')
          ? 'DCT'
          : null;
  final dctMaskBytes = pdfImageDctSoftMaskBytes(cos, dict);
  if (dctName == null && dctMaskBytes == null) {
    tally?.decline('notDct');
    return null;
  }

  final PdfImageBase? base;
  String? browserDecline;
  if (dctName != null) {
    final family = pdfImageColorFamily(cos, dict);
    if (family == 'DeviceCMYK') {
      // CMYK JPEG bases already decode in pure Dart. Only intervene when the
      // soft mask is DCT-encoded and therefore needs the browser codec.
      if (dctMaskBytes == null) {
        tally?.decline('cmyk');
        return null;
      }
      base = decodePdfImageBase(cos, stream);
    } else {
      final jpeg = cos.decodeStreamData(stream, stopBeforeFilter: dctName);
      base = await _decodeBrowserJpegBase(
        cos,
        dict,
        jpeg,
        onDecline: (reason) => browserDecline = reason,
      );
    }
  } else {
    // Pure base + DCT /SMask: reuse the pure base decoder and only lift the
    // mask through the browser codec.
    base = decodePdfImageBase(cos, stream);
  }
  if (base == null) {
    tally?.decline(browserDecline ?? 'decodeNull');
    return null;
  }
  tally?.codec++;

  PdfImageSoftMask? mask;
  if (dctMaskBytes != null) {
    final dctMask = await _decodeBrowserJpegMask(dctMaskBytes);
    if (dctMask != null) mask = pdfApplySoftMaskDecode(cos, dict, dctMask);
  }
  mask ??= pdfImageSoftMask(cos, dict) ?? pdfImageStencilMask(cos, dict);
  if (mask == null) {
    return _finishBrowserDecoded(
      base.rgba,
      base.width,
      base.height,
      hasAlpha: !base.opaque,
    );
  }
  final masked = pdfApplyImageAlpha(
    base.rgba,
    base.width,
    base.height,
    mask,
    premultiply: true,
  );
  return PdfDecodedPixels(masked.$1, masked.$2, masked.$3);
}

Future<PdfImageBase?> _decodeBrowserJpegBase(
  CosDocument cos,
  CosDictionary dict,
  Uint8List jpeg, {
  void Function(String reason)? onDecline,
}) async {
  final decoded = await _decodeBrowserJpegRgba(jpeg, onDecline: onDecline);
  if (decoded == null) return null;
  final components = switch (pdfImageColorFamily(cos, dict)) {
    'DeviceGray' => 1,
    'DeviceRGB' => 3,
    _ => 0,
  };
  final ranges =
      components > 0 ? pdfImageDecodeRanges(cos, dict, components) : null;
  final colorKey =
      components > 0 ? pdfImageColorKeyRanges(cos, dict, components) : null;
  if (ranges != null || colorKey != null) {
    pdfApplyImageDecodeAndColorKey(decoded.rgba, components, ranges, colorKey);
  }
  return PdfImageBase(
    decoded.rgba,
    decoded.width,
    decoded.height,
    opaque: colorKey == null,
  );
}

Future<PdfImageSoftMask?> _decodeBrowserJpegMask(Uint8List jpeg) async {
  final decoded = await _decodeBrowserJpegRgba(jpeg);
  if (decoded == null) return null;
  return PdfImageSoftMask(
    decoded.rgba,
    decoded.width,
    decoded.height,
    sampleStride: 4,
  );
}

PdfDecodedPixels _finishBrowserDecoded(
  Uint8List rgba,
  int width,
  int height, {
  required bool hasAlpha,
}) {
  if (hasAlpha) pdfPremultiplyRgba(rgba);
  return PdfDecodedPixels(rgba, width, height);
}

Future<_BrowserDecodedImage?> _decodeBrowserJpegRgba(
  Uint8List jpeg, {
  void Function(String reason)? onDecline,
}) async {
  if (!_browserImageDecodeAvailable) return null;
  web.ImageBitmap? bitmap;
  var stage = 'blob';
  try {
    // The worker opens its document directly over the pool's SharedArrayBuffer.
    // Blob's constructor rejects typed-array views backed by shared memory,
    // even though createImageBitmap accepts the resulting Blob. Copy only the
    // compressed JPEG payload into an ordinary ArrayBuffer first; this is
    // hundreds of kilobytes instead of the multi-megabyte RGBA result and lets
    // the browser codec stay off the consuming isolate.
    final ownedJpeg = Uint8List.fromList(jpeg);
    final blob = web.Blob(
      <JSAny>[ownedJpeg.toJS].toJS,
      web.BlobPropertyBag(type: 'image/jpeg'),
    );
    stage = 'bitmap';
    final promise = globalContext.callMethod<JSPromise<web.ImageBitmap>>(
      'createImageBitmap'.toJS,
      blob,
    );
    bitmap = await promise.toDart;
    final width = bitmap.width;
    final height = bitmap.height;
    if (width <= 0 || height <= 0) {
      onDecline?.call('emptyBitmap');
      return null;
    }
    stage = 'canvas';
    final canvas = web.OffscreenCanvas(width, height);
    stage = 'context';
    final context =
        canvas.getContext('2d') as web.OffscreenCanvasRenderingContext2D?;
    if (context == null) {
      onDecline?.call('no2d');
      return null;
    }
    stage = 'draw';
    context.drawImage(bitmap, 0, 0);
    stage = 'readback';
    final imageData = context.getImageData(0, 0, width, height);
    stage = 'typedData';
    final clamped = imageData.data.toDart;
    return _BrowserDecodedImage(
      Uint8List.view(
        clamped.buffer,
        clamped.offsetInBytes,
        clamped.lengthInBytes,
      ),
      width,
      height,
    );
  } catch (_) {
    onDecline?.call('codec-$stage');
    return null;
  } finally {
    bitmap?.close();
  }
}

bool get _browserImageDecodeAvailable => _browserImageDecodeMissing().isEmpty;

/// The browser-codec prerequisites absent from this worker scope, or empty when
/// all are present. Reported on the `ready` line (#458): a worker that silently
/// declines every image because, say, its scope has no `OffscreenCanvas` is
/// otherwise indistinguishable in a trace from one whose codec ran.
List<String> _browserImageDecodeMissing() => <String>[
      if (!globalContext.has('Blob')) 'Blob',
      if (!globalContext.has('createImageBitmap')) 'createImageBitmap',
      if (!globalContext.has('OffscreenCanvas')) 'OffscreenCanvas',
    ];

/// One bundled substitute face this worker has to register before it can paint
/// the text that names it.
typedef _WorkerSubstituteFace = ({
  String family,
  String format,
  PdfSubstituteFace face
});

/// The bundled faces the substituted text in [commands] will be drawn with,
/// keyed so each file is fetched once per worker session.
///
/// Only the weights and slants the page actually shows are collected - a page
/// of upright Helvetica pulls one file, not a whole family - and an invisible
/// OCR layer, which lays no ink down, pulls none.
Map<String, _WorkerSubstituteFace> _workerSubstituteFaces(
    List<PdfRenderCommand> commands) {
  final faces = <String, _WorkerSubstituteFace>{};
  for (final command in commands) {
    if (command is! PdfDrawTextCommand) continue;
    final run = command.run;
    if (run.invisible || run.text.isEmpty) continue;
    if (pdfSymbolFamily(run.fontName) != null) {
      faces['DejaVu Sans'] = (
        family: 'DejaVu Sans',
        format: 'truetype',
        face: (file: 'DejaVuSans.ttf', weight: 400, italic: false),
      );
      continue;
    }
    final substitute = pdfBundledSubstituteFor(run.fontName, serif: run.serif);
    final bold = pdfSubstituteIsBold(run.fontName);
    final italic = pdfSubstituteIsItalic(run.fontName);
    final face = (
      file: substitute.assetFile(bold: bold, italic: italic),
      weight: bold ? 700 : 400,
      italic: italic && substitute.hasItalicFaces,
    );
    faces['${substitute.family}\u0000${face.file}'] = (
      family: substitute.family,
      format: substitute.fontFaceFormat,
      face: face,
    );
  }
  return faces;
}

/// Loads one of the optional asset package's metric-compatible faces into this
/// worker's own FontFaceSet.
///
/// Flutter's main-document FontManifest does not cross the worker boundary.
/// The prebuilt worker and these fonts are siblings under the optional
/// `dart_pdf_editor_assets/assets` tree, so resolving from the worker script
/// keeps the URL correct under Flutter's package-asset prefix. A self-hosted
/// worker without the faces safely falls through to the host faces named in
/// [pdfCanvas2dSubstituteFamily] - which is a metric mismatch, not a blank
/// page, and exactly what bundling these files avoids.
Future<void> _loadWorkerSubstituteFont(
  web.DedicatedWorkerGlobalScope scope,
  _WorkerSubstituteFace entry,
) async {
  final base = Uri.parse(scope.location.href).resolve('../fonts/');
  try {
    final font = web.FontFace(
      entry.family,
      'url("${base.resolve(entry.face.file)}") format("${entry.format}")'.toJS,
      web.FontFaceDescriptors(
        weight: '${entry.face.weight}',
        style: entry.face.italic ? 'italic' : 'normal',
      ),
    );
    scope.fonts.add(await font.load().toDart);
  } catch (_) {
    // Optional enhancement only: a custom worker may not ship these files.
  }
}

/// Lifetime cache counters captured at one worker-request boundary.
typedef _ImageCacheSnapshot = ({
  int hits,
  int misses,
  int entries,
  int bytes,
});

_ImageCacheSnapshot _snapshotImageCache(PdfImageDecodeCache cache) => (
      hits: cache.hits,
      misses: cache.misses,
      entries: cache.length,
      bytes: cache.bytes,
    );

String _formatImageDecodeSummary(
  _BrowserDecodeTally tally,
  PdfImageDecodeCache cache,
  _ImageCacheSnapshot before, {
  int? flateSampleBytes,
}) {
  final deltaHits = cache.hits - before.hits;
  final deltaMisses = cache.misses - before.misses;
  final deltaEntries = cache.length - before.entries;
  final deltaBytes = cache.bytes - before.bytes;
  return '${tally.format()} '
      'cache=${cache.hits}h/${cache.misses}m/'
      '${cache.length}e/${cache.bytes}B '
      'cacheDelta=${deltaHits}h/${deltaMisses}m/'
      '${deltaEntries}e/${deltaBytes}B'
      '${flateSampleBytes == null ? '' : ' flateSamples=${flateSampleBytes}B'}';
}

/// Per-job tally of how the browser image codec fared, folded into
/// [PdfWorkerPhaseTimings.imageDecodeSummary] for the phase log (#458). Only
/// allocated when the job collects timings, so production pays nothing.
///
/// Reasons: `noCapability` (the scope lacks the codec — the #458 case),
/// `imageMask`/`cmyk`/`notDct` (expected declines the pure-Dart decoder
/// handles), and `decodeNull` (`createImageBitmap` threw or returned empty).
/// The reason strings avoid the words "fail"/"error" on purpose: they ride the
/// phase log, which the perf harness scans for fatal-error markers.
class _BrowserDecodeTally {
  int codec = 0;
  int flate = 0;
  int regionFlate = 0;
  int regionFlateReuse = 0;
  int regionSkipped = 0;

  /// Images the portable decoder read from natively inflated planes.
  int planes = 0;

  /// Images served from a previous record's decode instead of re-running the
  /// codec (#451). Reported separately so a trace shows the reuse directly
  /// rather than as an unexplained drop in `codec=`.
  int reusedCount = 0;
  final Map<String, int> _declined = <String, int>{};

  void decline(String reason) =>
      _declined[reason] = (_declined[reason] ?? 0) + 1;

  void reused() => reusedCount++;

  void regionSkip() => regionSkipped++;

  String format() {
    final declined = _declined.values.fold(0, (a, b) => a + b);
    if (codec == 0 &&
        flate == 0 &&
        planes == 0 &&
        regionFlate == 0 &&
        regionFlateReuse == 0 &&
        declined == 0 &&
        reusedCount == 0 &&
        regionSkipped == 0) {
      return 'none';
    }
    final nativeFlate = flate == 0 ? '' : ' flate=$flate';
    final nativePlanes = planes == 0 ? '' : ' planes=$planes';
    final nativeRegionFlate =
        regionFlate == 0 ? '' : ' regionFlate=$regionFlate';
    final regionFlateHit =
        regionFlateReuse == 0 ? '' : ' regionFlateReuse=$regionFlateReuse';
    final reuse = reusedCount == 0 ? '' : ' reused=$reusedCount';
    final region = regionSkipped == 0 ? '' : ' regionSkip=$regionSkipped';
    if (declined == 0) {
      return 'codec=$codec$nativeFlate$nativePlanes$nativeRegionFlate'
          '$regionFlateHit$reuse$region';
    }
    final reasons =
        _declined.entries.map((e) => '${e.key}:${e.value}').join(',');
    return 'codec=$codec$nativeFlate$nativePlanes$nativeRegionFlate'
        '$regionFlateHit$reuse$region '
        'declined=$declined($reasons)';
  }
}

class _BrowserDecodedImage {
  const _BrowserDecodedImage(this.rgba, this.width, this.height);

  final Uint8List rgba;
  final int width;
  final int height;
}

/// Reads a request's annotation selection: the `annotations` flag plus the
/// optional `hiddenAnnotationSubtypes` name array.
PdfAnnotationLayerSpec _annotationLayerSpec(JSObject data) {
  final draw = (data.getProperty('annotations'.toJS) as JSBoolean).toDart;
  if (!draw) return PdfAnnotationLayerSpec.none;
  final hidden = data.getProperty('hiddenAnnotationSubtypes'.toJS);
  if (hidden == null || hidden.isUndefinedOrNull) {
    return PdfAnnotationLayerSpec.all;
  }
  return PdfAnnotationLayerSpec(true, {
    for (final name in (hidden as JSArray<JSString>).toDart) name.toDart,
  });
}
