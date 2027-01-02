import 'dart:async';
import 'dart:developer' as developer;
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show TargetPlatform, debugPrint, defaultTargetPlatform, visibleForTesting;
import 'package:pdf_cos/pdf_cos.dart'
    show
        CosArray,
        CosObject,
        CosDictionary,
        CosDocument,
        CosName,
        CosStream,
        cosSparseBufferRanges;
import 'package:pdf_cos/perf.dart';
import 'package:pdf_document/pdf_document.dart';

import 'annotation_display_filter.dart';
import 'perf_log.dart';
import 'package:pdf_graphics/pdf_graphics.dart';
import 'package:pdf_graphics/raster.dart'
    show StripPlan, StripPlanBinner, decodeStripPlan, encodeStripPlan;

import 'region_replay_index.dart';
import 'jpeg_accelerator.dart';
import 'performance_policy.dart' show pdfDefaultWorkerImageCacheBytes;
import 'render_worker.dart';
import 'render_worker_ranges.dart';
import 'render_worker_text_cache.dart';
import 'render_worker_transcript_cache.dart'
    show compactTranscriptSourceCommands, retainedCommandGraphsWeight;

/// Test hook: inside the worker isolate, hold a cancel that targets the
/// currently-active request and replay it only once the *next* request has
/// gone active. That deterministically recreates the late-signal race
/// request-scoped cancellation must reject (issue #220) - all ordering happens
/// on the worker's single event loop, so there is no wall-clock guess.
///
/// Read once, at spawn, into [_WorkerInit.deferStaleCancel] - so a test must
/// set this true BEFORE constructing the worker (the spawn reads globals
/// synchronously). Setting it has no effect on an already-spawned worker.
bool debugDeferPdfRenderWorkerCancelUntilNextRequest = false;

/// Number of stale request-scoped cancel messages ignored by native workers.
/// Test/diagnostic counter; reset it before a focused probe.
int debugPdfRenderWorkerIgnoredStaleCancels = 0;

/// Test hook: native workers spawned while this is true report how they
/// applied each revision update into [debugPdfRenderWorkerRevisionReports].
/// Read once, at spawn, like [debugDeferPdfRenderWorkerCancelUntilNextRequest].
bool debugReportPdfRenderWorkerRevisions = false;

/// How native workers applied revision updates, in arrival order, while
/// [debugReportPdfRenderWorkerRevisions] was set at their spawn. `path` is
/// 'append' (folded in place), 'rollback' (an undo rolled back in place, then
/// any appended tail folded), 'unchanged' or 'reopen'; `imageDecodes` is the
/// worker's decoded-image cache misses so far (it restarts at 0 with a
/// re-open, which starts a new cache). Test/diagnostic list; clear it before a
/// focused probe.
final debugPdfRenderWorkerRevisionReports =
    <({String path, int imageDecodes})>[];

/// Native backend: a long-lived background isolate that opens its own
/// [PdfDocument] from the bytes once and records pages on request, sending the
/// serialized command buffer back over a port. The heavy content-stream parse
/// and interpreter walk happen entirely off the UI thread.
///
/// Requests are served one at a time through a main-side priority queue: the
/// on-screen page (priority 0) jumps ahead of background prefetch (priority 1),
/// so the visible page never waits behind a storm of prerenders even though
/// the single isolate processes serially. Keeping just one request in flight
/// is what makes that reordering possible - and when a higher-priority request
/// arrives while a lower-priority one is in flight, the worker cancels the
/// in-flight job mid-walk (cooperative preemption via [PdfCancellationToken])
/// and serves the urgent request next.
///
/// The same queue also serves [PdfRenderWorker.binStrips]: strip-binning
/// requests ride the identical priority/cancel/preemption machinery, they
/// just carry a different payload (device geometry in, an encoded [StripPlan]
/// out) and are cancelled through [PdfRenderWorker.cancelBinStrips] so a
/// record and a bin for the same page never cancel each other.
///
/// The command buffer crosses the seam as a serialized [Uint8List] wrapped in
/// [TransferableTypedData] (zero-copy transfer), and is rebuilt with
/// [deserializeCommands] on the main isolate. Passing the live
/// `List<PdfRenderCommand>` graph over the port instead (issue #309's
/// "transfer half") was measured and rejected: the VM's general object-graph
/// copy is ~3–4x slower than the compact byte codec on a dense page and lands
/// on the receiving UI isolate, and `Isolate.exit`'s zero-copy hand-off would
/// kill this long-lived pooled worker. See
/// `packages/pdf_graphics/tool/bench_render_seam.dart` and
/// `doc/dev-log/2026-07-17-seam-transfer-measurement.md`.
///
/// [imageCacheBytes] budgets the worker's decoded-image cache; null takes
/// [pdfDefaultWorkerImageCacheBytes], read here on the spawning isolate.
PdfRenderWorker startRenderWorker(Uint8List bytes,
        {List<int>? populatedRanges, int? imageCacheBytes}) =>
    _IsolateRenderWorker(
        bytes,
        renderWorkerPopulatedRanges(bytes, populatedRanges),
        imageCacheBytes ?? pdfDefaultWorkerImageCacheBytes());

/// No-op on native: spawning a background isolate carries no fetch/compile cost
/// (the ~1.45 s #450 warm-up is dart2js-on-the-web specific), so there is
/// nothing worth prewarming ahead of the document.
void prewarmRenderWorkers(int count) {}

/// No-op counterpart to [prewarmRenderWorkers].
void disposePrewarmedRenderWorkers() {}

class _IsolateRenderWorker extends PdfRenderWorker {
  _IsolateRenderWorker(
      Uint8List bytes, List<int>? populatedRanges, this._imageCacheBytes) {
    unawaited(_spawn(bytes, populatedRanges));
  }

  final int _imageCacheBytes;

  Isolate? _isolate;
  SendPort? _toWorker;
  SendPort? _toCancelPort;
  final _fromWorker = ReceivePort();

  final _queue = <_PendingRequest>[];
  _PendingRequest? _inFlight;
  int _nextId = 0;
  int _seq = 0;
  bool _disposed = false;
  bool _spawnFailed = false;

  @override
  bool get isActive => !_disposed && !_spawnFailed;

  @override
  bool get supportsRevisionUpdate => true;

  static const int _updatePriority = -1000;

  @override
  void updateRevision(
    int baseLength,
    Uint8List appendedBytes,
    int newLength,
    Set<int>? changedPages,
  ) {
    if (_disposed || _spawnFailed) return;
    // Route the update through the ordinary priority queue so it runs only when
    // the worker is idle: it mutates the worker's document in place, so it must
    // not overlap an in-flight record/bin walk. Its high priority preempts a
    // running record (which requeues and then re-runs against the new revision)
    // and jumps ahead of queued prefetch.
    final request = _PendingRequest.update(
      _updatePriority,
      _seq++,
      baseLength,
      appendedBytes,
      newLength,
      changedPages,
    );
    _queue.add(request);
    _pump();
  }

  Future<void> _spawn(Uint8List bytes, List<int>? populatedRanges) async {
    try {
      await _spawnInner(bytes, populatedRanges);
    } catch (error, stack) {
      // isolates unsupported / spawn threw: behave like the null worker -
      // every queued and future record() resolves to null (local render).
      _spawnFailed = true;
      _failPending();
      // ...but say so. This is the single most consequential thing that can
      // silently go wrong with rendering: every page's content-stream walk
      // moves onto the UI thread, scrolling stops being able to keep up, and
      // nothing in a trace names the cause - `path=recorded` looks the same
      // as a worker declining one page. Once per worker, so this cannot spam.
      PdfPerfLog.log('render-worker spawn FAILED - every page will interpret '
          'on the UI thread: $error');
      assert(() {
        debugPrint('dart_pdf: the render worker isolate could not start, so '
            'page rendering falls back to the UI thread and scrolling will '
            'be slower. Cause: $error\n$stack');
        return true;
      }());
    }
  }

  Future<void> _spawnInner(Uint8List bytes, List<int>? populatedRanges) async {
    final handshake = Completer<List<SendPort>>();
    _fromWorker.listen((message) {
      if (message is List<SendPort>) {
        handshake.complete(message);
        return;
      }
      if (message is List<Object?> &&
          message.isNotEmpty &&
          message.first == 'revisionApplied') {
        debugPdfRenderWorkerRevisionReports
            .add((path: message[1] as String, imageDecodes: message[2] as int));
        return;
      }
      if (message is List<Object?> &&
          message.isNotEmpty &&
          message.first == 'cancelIgnored') {
        debugPdfRenderWorkerIgnoredStaleCancels++;
        developer.log(
          'ignored stale cancel target=${message[1]} active=${message[2]}',
          name: 'dart_pdf_editor.render_worker',
        );
        return;
      }
      // ['partial', int id, TransferableTypedData data] - a progressive linework
      // prefix of a record still in flight (#564). Forward it to the request's
      // sink WITHOUT clearing _inFlight or completing the completer: the final
      // decoded buffer still arrives on the ordinary response path. A partial for
      // a request that is no longer the one in flight (disposed, or requeued
      // under a new id after preemption) is dropped.
      if (message is List<Object?> &&
          message.isNotEmpty &&
          message.first == 'partial') {
        final id = message[1] as int;
        final request = _inFlight;
        if (request == null || request.id != id) return;
        final data = (message[2] as TransferableTypedData);
        request.onPartialBytes?.call(data.materialize().asUint8List());
        return;
      }
      // [int id, TransferableTypedData? data, ...] - null means "render
      // locally". Combined strip-detail responses carry command and plan
      // buffers as two separately transferable payloads.
      final response = message as List<Object?>;
      final id = response[0] as int;
      final request = _inFlight;
      if (request == null || request.id != id) return; // stale (disposed)
      _inFlight = null;
      final first = response[1] as TransferableTypedData?;
      if (first == null && request.requeueAfterPreemption && !_disposed) {
        // A higher-priority page cut in while this RECORD was interpreting.
        // Keep its original future alive and put the work back behind the
        // urgent request. PdfCachingRenderWorker may have several callers
        // sharing that future; completing null here would make every waiter
        // lose the record even though only its worker time slice was
        // preempted. Explicit cancel() never sets this flag and still drops a
        // stale queued record immediately.
        request
          ..requeueAfterPreemption = false
          ..id = -1;
        _queue.add(request);
        _pump();
        return;
      }
      request.completer.complete(first == null
          ? null
          : [
              first.materialize().asUint8List(),
              for (final data in response.skip(2).cast<TransferableTypedData>())
                data.materialize().asUint8List(),
            ]);
      _pump();
    });
    final isolate = await Isolate.spawn(
      _workerMain,
      _WorkerInit(_fromWorker.sendPort, TransferableTypedData.fromList([bytes]),
          populatedRanges: populatedRanges,
          imageCacheBytes: _imageCacheBytes,
          perfEnabled: PdfPerfLog.enabled,
          deferStaleCancel: debugDeferPdfRenderWorkerCancelUntilNextRequest,
          reportRevisions: debugReportPdfRenderWorkerRevisions),
      debugName: 'pdf-render-worker',
      errorsAreFatal: false,
    );
    // Disposed while the spawn was in flight (a widget test tearing down, a
    // fast document swap): kill the freshly-spawned isolate now - dispose
    // couldn't, _isolate was still null then.
    if (_disposed) {
      isolate.kill(priority: Isolate.immediate);
      return;
    }
    _isolate = isolate;
    final ports = await handshake.future;
    _toWorker = ports[0];
    _toCancelPort = ports[1];
    _pump(); // drain anything queued before the handshake landed
  }

  @override
  Future<List<PdfRenderCommand>?> record(int pageIndex,
      {bool annotations = true,
      Set<String> hiddenAnnotationSubtypes = const {},
      int priority = 0,
      double? imagePixelRatio,
      bool decodeImages = true,
      int? commandLimit,
      PdfRect? imageDecodeRegion,
      PdfPartialRecordSink? onPartial,
      PdfRecordDecodeGate? decodeGate}) async {
    if (_disposed || _spawnFailed) return null;
    final request = _PendingRequest.record(
        priority,
        _seq++,
        pageIndex,
        PdfAnnotationLayerSpec(annotations, hiddenAnnotationSubtypes),
        imagePixelRatio,
        decodeImages,
        commandLimit,
        imageDecodeRegion,
        // Deserialize each interim linework buffer on arrival and hand the caller
        // real commands. A corrupt partial is dropped silently - the final buffer
        // still arrives through the completer.
        onPartial == null
            ? null
            : (bytes) {
                final List<PdfRenderCommand> commands;
                try {
                  commands = deserializeCommands(bytes);
                } catch (_) {
                  return;
                }
                onPartial(commands);
              });
    _queue.add(request);
    _pump();
    final buffers = await request.completer.future;
    if (buffers == null) return null;
    if (decodeGate != null) {
      final count = serializedCommandCount(buffers.single);
      if (count != null && !await decodeGate(count)) return null;
    }
    try {
      return deserializeCommands(buffers.single);
    } catch (_) {
      return null; // corrupt buffer → render locally rather than crash
    }
  }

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
  }) async {
    if (_disposed || _spawnFailed) return null;
    final request = _PendingRequest.bin(
        priority,
        _seq++,
        pageIndex,
        PdfAnnotationLayerSpec(annotations, hiddenAnnotationSubtypes),
        List.of(pageToDevice),
        deviceWidth,
        deviceHeight,
        pixelRatio,
        slugGlyphs);
    _queue.add(request);
    _pump();
    final buffers = await request.completer.future;
    if (buffers == null) return null;
    try {
      return decodeStripPlan(buffers.single);
    } catch (_) {
      return null; // corrupt plan → bin locally rather than crash
    }
  }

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
  }) async {
    if (_disposed || _spawnFailed) return null;
    final request = _PendingRequest.detail(
      priority,
      _seq++,
      pageIndex,
      PdfAnnotationLayerSpec(annotations, hiddenAnnotationSubtypes),
      List.of(pageToDevice),
      deviceWidth,
      deviceHeight,
      pixelRatio,
      imageDecodeRegion,
    );
    _queue.add(request);
    _pump();
    final buffers = await request.completer.future;
    if (buffers == null || buffers.length != 2) return null;
    try {
      return PdfStripDetail(
        deserializeCommands(buffers[0]),
        decodeStripPlan(buffers[1]),
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<PdfRegionReplayIndex?> buildRegionIndex(
    int pageIndex, {
    required bool annotations,
    Set<String> hiddenAnnotationSubtypes = const {},
    required int maxCommands,
    required bool buildGrid,
    int priority = 0,
  }) async {
    if (_disposed || _spawnFailed) return null;
    final request = _PendingRequest.regionIndex(
        priority,
        _seq++,
        pageIndex,
        PdfAnnotationLayerSpec(annotations, hiddenAnnotationSubtypes),
        maxCommands,
        buildGrid);
    _queue.add(request);
    _pump();
    final buffers = await request.completer.future;
    if (buffers == null) return null;
    try {
      return deserializeRegionReplayIndex(buffers.single);
    } catch (_) {
      return null; // corrupt buffer → build in-isolate rather than crash
    }
  }

  @override
  void promoteTextExtraction(int pageIndex, {int priority = 0}) {
    var changed = false;
    for (final request in [if (_inFlight != null) _inFlight!, ..._queue]) {
      if (request.kind == _RequestKind.extractText &&
          request.pageIndex == pageIndex &&
          priority < request.priority) {
        request.priority = priority;
        changed = true;
      }
    }
    if (changed) _pump();
  }

  @override
  Future<PdfPageText?> extractText(int pageIndex, {int priority = 0}) async {
    if (_disposed || _spawnFailed) return null;
    final request = _PendingRequest.extractText(priority, _seq++, pageIndex);
    _queue.add(request);
    _pump();
    final buffers = await request.completer.future;
    if (buffers == null) return null;
    try {
      return deserializePageText(buffers.single);
    } catch (_) {
      return null; // corrupt buffer → extract in-isolate rather than crash
    }
  }

  /// Sends the highest-priority queued request to the worker when it is idle
  /// and spawned. Lower [priority] wins; ties break by submission order, so a
  /// freshly-requested visible page (priority 0) preempts pending prefetch.
  ///
  /// When a higher-priority request is queued while a lower-priority one is
  /// in flight, the in-flight job is cancelled via the cancel port so the
  /// worker abandons it mid-walk and serves the urgent request next.
  void _pump() {
    if (_disposed || _queue.isEmpty) return;
    final port = _toWorker;
    if (port == null) return; // not spawned yet; _spawn calls _pump when ready

    // If there's an in-flight request, check whether a queued request has
    // strictly higher priority (lower number). If so, cancel the in-flight
    // one so the worker yields and we can dispatch the urgent request.
    if (_inFlight != null) {
      var bestQueued = 0;
      for (var i = 1; i < _queue.length; i++) {
        final a = _queue[i], b = _queue[bestQueued];
        if (a.priority < b.priority ||
            (a.priority == b.priority && a.seq < b.seq)) {
          bestQueued = i;
        }
      }
      if (_queue[bestQueued].priority < _inFlight!.priority) {
        if (_inFlight!.kind == _RequestKind.record) {
          _inFlight!.requeueAfterPreemption = true;
        }
        _cancelRequest(_inFlight!);
      }
      return;
    }

    var best = 0;
    for (var i = 1; i < _queue.length; i++) {
      final a = _queue[i], b = _queue[best];
      if (a.priority < b.priority ||
          (a.priority == b.priority && a.seq < b.seq)) {
        best = i;
      }
    }
    final request = _queue.removeAt(best)..id = _nextId++;
    _inFlight = request;
    if (request.kind == _RequestKind.update) {
      port.send([
        'update',
        request.id,
        request.baseLength,
        TransferableTypedData.fromList([request.appendedBytes!]),
        request.newLength,
        request.changedPages?.toList(),
      ]);
    } else if (request.kind == _RequestKind.record) {
      port.send([
        'record',
        request.id,
        request.pageIndex,
        request.annotations.toWire(),
        request.imagePixelRatio,
        request.decodeImages,
        request.commandLimit,
        request.imageDecodeRegion?.left,
        request.imageDecodeRegion?.bottom,
        request.imageDecodeRegion?.right,
        request.imageDecodeRegion?.top,
        request.onPartialBytes != null, // wantsPartials (#564)
      ]);
    } else if (request.kind == _RequestKind.bin) {
      port.send([
        'bin',
        request.id,
        request.pageIndex,
        request.annotations.toWire(),
        request.pageToDevice,
        request.deviceWidth,
        request.deviceHeight,
        request.binPixelRatio,
        request.slugGlyphs,
      ]);
    } else if (request.kind == _RequestKind.regionIndex) {
      port.send([
        'regionIndex',
        request.id,
        request.pageIndex,
        request.annotations.toWire(),
        request.regionMaxCommands,
        request.regionBuildGrid,
      ]);
    } else if (request.kind == _RequestKind.extractText) {
      // The 4th slot (annotations) is unused by text extraction but keeps the
      // worker's shared pageIndex/annotations decode uniform across kinds.
      port.send(['extractText', request.id, request.pageIndex, false]);
    } else {
      port.send([
        'detail',
        request.id,
        request.pageIndex,
        request.annotations.toWire(),
        request.pageToDevice,
        request.deviceWidth,
        request.deviceHeight,
        request.binPixelRatio,
        request.imageDecodeRegion!.left,
        request.imageDecodeRegion!.bottom,
        request.imageDecodeRegion!.right,
        request.imageDecodeRegion!.top,
      ]);
    }
  }

  @override
  void cancel(int pageIndex, {int priority = 0}) =>
      _cancelKind(_RequestKind.record, pageIndex, priority);

  @override
  void cancelBinStrips(int pageIndex, {int priority = 0}) {
    _cancelKind(_RequestKind.bin, pageIndex, priority);
    _cancelKind(_RequestKind.detail, pageIndex, priority);
  }

  /// Drops matching QUEUED requests of one [kind]. Completing with null makes
  /// their futures resolve to a local render/bin - the abandoning caller
  /// ignores that. Kinds cancel independently so a superseded zoom settle
  /// can't drop the page's pending record (or vice versa).
  ///
  /// For BIN and combined DETAIL kinds, a matching IN-FLIGHT job is also
  /// preempted (the cancel-port signal makes the worker abandon the stale
  /// walk and reply null; the abandoning caller ignores it), so a superseded
  /// settle or translated region speculation frees the worker immediately.
  /// Record cancels stay queued-only: [PdfCachingRenderWorker] dedups
  /// in-flight records across callers, so preempting one would null a waiter
  /// shared with a caller that still wants it.
  ///
  /// The cancel message carries the target request id. A signal that arrives
  /// after that job replied is ignored by the worker instead of cancelling the
  /// next request occupying the slot (issue #220).
  void _cancelKind(_RequestKind kind, int pageIndex, int priority) {
    if (_disposed) return;
    _queue.removeWhere((request) {
      if (request.kind != kind ||
          request.pageIndex != pageIndex ||
          request.priority != priority) {
        return false;
      }
      if (!request.completer.isCompleted) request.completer.complete(null);
      return true;
    });
    final inFlight = _inFlight;
    if ((kind == _RequestKind.bin || kind == _RequestKind.detail) &&
        inFlight != null &&
        inFlight.kind == kind &&
        inFlight.pageIndex == pageIndex &&
        inFlight.priority == priority) {
      _cancelRequest(inFlight);
    }
  }

  void _cancelRequest(_PendingRequest request) {
    _toCancelPort?.send(request.id);
  }

  /// Rides the cancel port, never the request port: that one carries the
  /// per-id slot accounting, and a trim must land between the yields of an
  /// in-flight walk rather than queue behind it. Before the handshake there is
  /// nothing cached worth trimming, so it is dropped.
  @override
  void trimMemory() {
    if (_disposed) return;
    _toCancelPort?.send(_trimWorkerMemory);
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
    _toWorker = null;
    _toCancelPort = null;
    _fromWorker.close();
    _failPending();
  }

  /// Resolves every in-flight and queued request to null (local render) -
  /// on dispose, or when the spawn fails.
  void _failPending() {
    final orphaned = [if (_inFlight != null) _inFlight!, ..._queue];
    _inFlight = null;
    _queue.clear();
    for (final request in orphaned) {
      if (!request.completer.isCompleted) request.completer.complete(null);
    }
  }
}

enum _RequestKind { record, bin, detail, update, regionIndex, extractText }

/// One queued request (a page record or a strip bin) and its pending result.
class _PendingRequest {
  _PendingRequest.record(
      this.priority,
      this.seq,
      this.pageIndex,
      this.annotations,
      this.imagePixelRatio,
      this.decodeImages,
      this.commandLimit,
      this.imageDecodeRegion,
      [this.onPartialBytes])
      : kind = _RequestKind.record,
        pageToDevice = null,
        deviceWidth = 0,
        deviceHeight = 0,
        binPixelRatio = 0,
        slugGlyphs = false,
        baseLength = 0,
        appendedBytes = null,
        newLength = 0,
        changedPages = null,
        regionMaxCommands = 0,
        regionBuildGrid = false;

  _PendingRequest.bin(
      this.priority,
      this.seq,
      this.pageIndex,
      this.annotations,
      this.pageToDevice,
      this.deviceWidth,
      this.deviceHeight,
      this.binPixelRatio,
      this.slugGlyphs)
      : kind = _RequestKind.bin,
        imagePixelRatio = null,
        decodeImages = false,
        commandLimit = null,
        imageDecodeRegion = null,
        baseLength = 0,
        appendedBytes = null,
        newLength = 0,
        changedPages = null,
        regionMaxCommands = 0,
        regionBuildGrid = false,
        onPartialBytes = null;

  _PendingRequest.detail(
      this.priority,
      this.seq,
      this.pageIndex,
      this.annotations,
      this.pageToDevice,
      this.deviceWidth,
      this.deviceHeight,
      this.binPixelRatio,
      this.imageDecodeRegion)
      : kind = _RequestKind.detail,
        imagePixelRatio = null,
        decodeImages = true,
        commandLimit = null,
        slugGlyphs = false,
        baseLength = 0,
        appendedBytes = null,
        newLength = 0,
        changedPages = null,
        regionMaxCommands = 0,
        regionBuildGrid = false,
        onPartialBytes = null;

  _PendingRequest.regionIndex(this.priority, this.seq, this.pageIndex,
      this.annotations, this.regionMaxCommands, this.regionBuildGrid)
      : kind = _RequestKind.regionIndex,
        imagePixelRatio = null,
        decodeImages = false,
        commandLimit = null,
        imageDecodeRegion = null,
        pageToDevice = null,
        deviceWidth = 0,
        deviceHeight = 0,
        binPixelRatio = 0,
        slugGlyphs = false,
        baseLength = 0,
        appendedBytes = null,
        newLength = 0,
        changedPages = null,
        onPartialBytes = null;

  _PendingRequest.extractText(this.priority, this.seq, this.pageIndex)
      : kind = _RequestKind.extractText,
        annotations = PdfAnnotationLayerSpec.none,
        imagePixelRatio = null,
        decodeImages = false,
        commandLimit = null,
        imageDecodeRegion = null,
        pageToDevice = null,
        deviceWidth = 0,
        deviceHeight = 0,
        binPixelRatio = 0,
        slugGlyphs = false,
        baseLength = 0,
        appendedBytes = null,
        newLength = 0,
        changedPages = null,
        regionMaxCommands = 0,
        regionBuildGrid = false,
        onPartialBytes = null;

  _PendingRequest.update(this.priority, this.seq, this.baseLength,
      this.appendedBytes, this.newLength, this.changedPages)
      : kind = _RequestKind.update,
        pageIndex = -1,
        annotations = PdfAnnotationLayerSpec.none,
        imagePixelRatio = null,
        decodeImages = false,
        commandLimit = null,
        imageDecodeRegion = null,
        pageToDevice = null,
        deviceWidth = 0,
        deviceHeight = 0,
        binPixelRatio = 0,
        slugGlyphs = false,
        regionMaxCommands = 0,
        regionBuildGrid = false,
        onPartialBytes = null;

  final _RequestKind kind;
  int priority;
  final int seq;
  final int pageIndex;
  final PdfAnnotationLayerSpec annotations;

  // record-only
  final double? imagePixelRatio;
  final bool decodeImages;
  final int? commandLimit;
  final PdfRect? imageDecodeRegion;

  // bin-only
  final List<double>? pageToDevice; // a, b, c, d, e, f
  final int deviceWidth;
  final int deviceHeight;
  final double binPixelRatio;
  final bool slugGlyphs;

  // update-only
  final int baseLength;
  final Uint8List? appendedBytes;
  final int newLength;
  final Set<int>? changedPages;

  // regionIndex-only
  final int regionMaxCommands;
  final bool regionBuildGrid;

  // record-only: forwards each interim linework buffer (#564) to the caller's
  // sink. Null on every other kind and on records that opted out of partials.
  final void Function(Uint8List)? onPartialBytes;

  final completer = Completer<List<Uint8List>?>();
  bool requeueAfterPreemption = false;
  int id = -1;
}

/// The cancel-port message that asks a worker to trim (see
/// [PdfRenderWorker.trimMemory]); every other message on that port is an int
/// request id.
const String _trimWorkerMemory = 'trim';

class _WorkerInit {
  _WorkerInit(this.reply, this.bytes,
      {this.populatedRanges,
      this.imageCacheBytes = 64 << 20,
      this.perfEnabled = false,
      this.deferStaleCancel = false,
      this.reportRevisions = false});

  /// Populated byte pairs; unlike the buffer's Expando, these cross isolates.
  final List<int>? populatedRanges;

  /// The decoded-image cache budget, sized by the spawner's platform
  /// ([pdfDefaultWorkerImageCacheBytes]).
  final int imageCacheBytes;

  /// The port the worker sends its own command port (and every response) on.
  final SendPort reply;

  /// The whole document, transferred (zero-copy) at spawn.
  final TransferableTypedData bytes;

  /// Switch on the worker isolate's own (isolate-local) PdfPerf facade.
  final bool perfEnabled;

  /// Test hook (see [debugDeferPdfRenderWorkerCancelUntilNextRequest]): hold a
  /// cancel that targets the active request and replay it once the next request
  /// goes active, recreating issue #220's late-arrival ordering deterministically.
  final bool deferStaleCancel;

  /// Test hook (see [debugReportPdfRenderWorkerRevisions]): report how each
  /// 'update' was applied.
  final bool reportRevisions;
}

/// Isolate entrypoint: open the document once, then serve record and bin
/// requests until the worker is killed. Uses the async walks so the event
/// loop can receive cancel messages mid-job.
void _workerMain(_WorkerInit init) {
  installPdfJpegAccelerator();
  // Statics are isolate-local: the worker's PdfPerf must be switched on here
  // (mirroring the spawner's PdfPerfLog state). Rare structural events route
  // to developer.log; accumulated stats stay in-isolate for future protocol
  // messages to fetch.
  if (init.perfEnabled) {
    PdfPerf.enabled = true;
    PdfPerf.sink =
        (line) => developer.log(line, name: 'dart_pdf_editor.render_worker');
  }
  final requests = ReceivePort();
  final cancelPort = ReceivePort();
  init.reply.send([requests.sendPort, cancelPort.sendPort]);

  // The worker's own copy of the document image. [workerBytes] is capacity:
  // its first [workerLength] bytes are the revision the worker reflects. It
  // grows in place as append-only revisions arrive ('update' messages), so the
  // buffer the open document parses from stays valid across edits.
  var workerBytes = init.bytes.materialize().asUint8List();
  var workerLength = workerBytes.length;
  var populatedRanges = init.populatedRanges;
  PdfDocument? document;
  // One decoded-image cache per open document, mirroring the web backend: a
  // page recorded several times in a scroll reuses its image decodes instead of
  // paying for them again (#451). Exact-match on (stream, target size), so it
  // cannot change what a record renders.
  var imageCache = PdfImageDecodeCache(maxBytes: init.imageCacheBytes);
  try {
    document = PdfDocument.open(workerBytes, populatedRanges: populatedRanges);
  } catch (_) {
    document = null; // a broken document fails every page → all local renders
  }

  final textCache = PdfWorkerTextCache();
  final binCommands = _BinCommandCache(textCache);
  final suspendedRecord = _SuspendedRecordCache();
  final appliedPages = _AppliedRevisionPages();

  PdfCancellationToken? activeToken;
  int? activeRequestId;

  // Act on a cancel id: abort it if it targets the request currently holding
  // the slot, otherwise report it ignored (issue #220 - a signal that arrived
  // after its target replied must not abort the next, often urgent, page).
  void handleCancel(int id) {
    if (id == activeRequestId) {
      activeToken?.cancelled = true;
    } else {
      init.reply.send(['cancelIgnored', id, activeRequestId]);
    }
  }

  // Test hook (see [debugDeferPdfRenderWorkerCancelUntilNextRequest]): when set,
  // a cancel that targets the *active* request is stashed rather than acted on,
  // then replayed the instant the next request goes active (below). That stages
  // a stale cancel landing while a different request owns the slot, with all
  // ordering on this one event loop - no cross-isolate wall-clock race.
  final deferStaleCancel = init.deferStaleCancel;
  int? deferredStaleCancelId;

  cancelPort.listen((message) {
    if (message == _trimWorkerMemory) {
      // Memory pressure on the host: let go of what this worker keeps only
      // for reuse. Safe between the yields of a running walk - the isolate is
      // single-threaded, a serialize in progress holds its own references, and
      // everything cleared here decodes again to the same bytes. Cleared in
      // place, so the cache's hit/miss counters carry on across a trim.
      imageCache.clear();
      binCommands.clearSeeded();
      document?.cos.trimDecodedStreamCache();
      return;
    }
    if (message is! int) return;
    if (deferStaleCancel &&
        deferredStaleCancelId == null &&
        message == activeRequestId) {
      deferredStaleCancelId = message;
      return;
    }
    handleCancel(message);
  });

  requests.listen((message) async {
    final request = message as List<Object?>;
    final kind = request[0] as String;
    final id = request[1] as int;

    if (kind == 'update') {
      // The main side only dispatches an update when the worker is idle, so it
      // never overlaps an in-flight record/bin walk that would see the document
      // mutate mid-interpret. The whole body is guarded so a malformed update
      // (an inconsistent length triple) can never throw past the ack below and
      // leave the main side's slot pinned - that would wedge the worker.
      try {
        final baseLength = request[2] as int;
        final appended =
            (request[3] as TransferableTypedData).materialize().asUint8List();
        final newLength = request[4] as int;
        if (newLength != baseLength + appended.length) {
          throw ArgumentError('inconsistent revision length');
        }
        if (baseLength > workerLength) {
          throw ArgumentError('revision base past the held prefix');
        }
        final changed = (request[5] as List?)?.cast<int>().toSet();
        final nextRanges =
            renderWorkerRevisionRanges(populatedRanges, baseLength, newLength);
        // Everything above is validation; nothing is written until here.
        //
        // Append the tail in place: the shared prefix below [baseLength] is
        // already in the buffer, so only the tail is copied and an undo is just
        // a shorter view. Rebuilding an exact-size buffer per revision cost a
        // whole-document allocation + copy per worker per edit/undo/redo, and
        // the cached streams' views into each superseded buffer kept every one
        // of them alive (~one document per worker per edit).
        //
        // The write lands at or past [baseLength]. For a forward append that is
        // past everything the open document views. When the base is below the
        // live revision (an undo, or a coalesced undo+edit) the document is
        // rolled back to the base first, which evicts every object the undone
        // revisions defined - the only ones that read the overwritten bytes -
        // before anything reads them again; failing that, it re-opens below.
        //
        // Grow with ~6% slack, not doubling: every worker isolate owns its
        // buffer, so doubling would park up to a document of dead capacity in
        // each one. The slack absorbs thousands of annotation-sized tails.
        var buffer = workerBytes;
        if (newLength > buffer.length) {
          buffer = Uint8List(newLength + (newLength >> 4) + (1 << 20))
            ..setRange(0, baseLength, workerBytes);
        }
        buffer.setRange(baseLength, newLength, appended);
        final live = Uint8List.sublistView(buffer, 0, newLength);
        // The pages whose cached records and text the revision leaves stale
        // (null: all of them), and how it was applied - null until the
        // document reflects [live].
        Set<int>? stale;
        String? how;
        final doc = document;
        if (doc != null && baseLength <= doc.cos.bytes.length) {
          try {
            // Undo in place: back to the base through the COS journal. The
            // image cache and every object the undone revisions did not touch
            // stay warm, where a re-open started all of them cold.
            var undone = 0;
            Set<int>? undonePages = const {};
            if (baseLength < doc.cos.bytes.length) {
              final rolled = doc.rollbackTo(baseLength);
              if (rolled == null) throw StateError('not a journaled revision');
              undone = rolled.steps;
              undonePages = appliedPages.popTo(baseLength, undone);
            }
            if (newLength > baseLength) {
              doc.applyIncrementalUpdate(live);
              appliedPages.push(baseLength, changed);
            }
            // [changed] is the last host transition's pages. When several
            // transitions reach the worker as one update (undos, or an undo
            // then an edit), the undone revisions' pages come from the worker's
            // own record of what it applied.
            stale = undonePages == null || changed == null
                ? null
                : {...undonePages, ...changed};
            how = undone > 0
                ? 'rollback'
                : newLength > baseLength
                    ? 'append'
                    : 'unchanged';
          } catch (_) {
            // Not a revision this document can roll back to, or an appended
            // chain it can't fold in place (malformed, or reaching below a
            // recovered document's bytes): re-open from the target instead.
          }
        }
        if (how == null) {
          // A fresh document, so every cached command and decoded image (which
          // referenced the old one) must go. The current document's handler
          // opens the revision when it can, so an encrypted file does not
          // derive its keys again in every worker.
          how = 'reopen';
          stale = null;
          imageCache = PdfImageDecodeCache(maxBytes: init.imageCacheBytes);
          appliedPages.clear();
          final ranges = nextRanges;
          if (ranges != null) cosSparseBufferRanges[live] = ranges;
          PdfDocument? reopened;
          try {
            reopened = doc?.openAppended(live);
          } catch (_) {}
          try {
            reopened ??= PdfDocument.open(live, populatedRanges: nextRanges);
          } catch (_) {}
          document = reopened;
        }
        workerBytes = buffer;
        workerLength = newLength;
        populatedRanges = nextRanges;
        // A suspended record walks the document too, so it follows the same
        // eviction as the cached commands and text.
        binCommands.evictPages(stale);
        suspendedRecord.evict(stale);
        textCache.evictPages(stale);
        if (init.reportRevisions) {
          init.reply.send(['revisionApplied', how, imageCache.misses]);
        }
      } catch (_) {
        // Malformed update (rejected before anything was written): leave the
        // document and buffer as they were and just free the worker slot below
        // so it keeps serving other pages.
      }
      init.reply.send([id, null]);
      return;
    }

    final pageIndex = request[2] as int;
    final annotations = PdfAnnotationLayerSpec.fromWire(request[3]);

    final token = PdfCancellationToken();
    activeToken = token;
    activeRequestId = id;
    // A different request now owns the slot: replay any cancel the defer test
    // hook withheld. It targets the previous id, so handleCancel reports it
    // ignored - the #220 path, reached deterministically.
    final staleId = deferredStaleCancelId;
    if (staleId != null) {
      deferredStaleCancelId = null;
      handleCancel(staleId);
    }
    Uint8List? buffer;
    Uint8List? detailPlanBuffer;
    // Snapshot the (reassignable) document so an 'update' arriving between
    // yields of this walk can't null it out mid-flight - and so the compiler
    // can type-promote it.
    final doc = document;
    try {
      if (doc != null) {
        if (kind == 'bin') {
          buffer = await _binStripsAsync(
              doc,
              binCommands,
              pageIndex,
              annotations,
              (request[4] as List<Object?>).cast<double>(),
              request[5] as int,
              request[6] as int,
              request[7] as double,
              request[8] as bool,
              token);
        } else if (kind == 'detail') {
          final result = await _recordStripDetailAsync(
            doc,
            imageCache,
            binCommands,
            pageIndex,
            annotations,
            (request[4] as List<Object?>).cast<double>(),
            request[5] as int,
            request[6] as int,
            request[7] as double,
            PdfRect(request[8] as double, request[9] as double,
                request[10] as double, request[11] as double),
            token,
          );
          buffer = result?.$1;
          detailPlanBuffer = result?.$2;
        } else if (kind == 'regionIndex') {
          buffer = await _buildRegionIndexAsync(doc, binCommands, pageIndex,
              annotations, request[4] as int, request[5] as bool, token);
        } else if (kind == 'extractText') {
          buffer = _extractTextForWorker(doc, textCache, pageIndex);
        } else {
          final imagePixelRatio = request[4] as double?;
          final decodeImages = request[5] as bool;
          final commandLimit = request[6] as int?;
          final imageDecodeRegion = request[7] != null &&
                  request[8] != null &&
                  request[9] != null &&
                  request[10] != null
              ? PdfRect(request[7] as double, request[8] as double,
                  request[9] as double, request[10] as double)
              : null;
          // Progressive partials (#564): the main side sets this when the caller
          // passed an onPartial sink. Send each interim linework buffer only
          // while this request still owns the slot and has not been cancelled, so
          // a preempted/superseded record stops streaming immediately (the main
          // side drops any partial whose id no longer matches _inFlight anyway).
          final wantsPartials = request.length > 11 && request[11] == true;
          void emitPartial(Uint8List bytes) {
            if (activeRequestId == id && !token.cancelled) {
              init.reply.send([
                'partial',
                id,
                TransferableTypedData.fromList([bytes])
              ]);
            }
          }

          buffer = await _recordPageAsync(
              doc,
              imageCache,
              suspendedRecord,
              textCache,
              binCommands,
              pageIndex,
              annotations,
              imagePixelRatio,
              decodeImages,
              commandLimit,
              imageDecodeRegion,
              token,
              onPartial: wantsPartials ? emitPartial : null);
        }
      }
    } on PdfCancelledException {
      buffer = null;
    } catch (_) {
      buffer = null; // any failure → caller renders this page locally
    }
    if (activeRequestId == id) {
      activeToken = null;
      activeRequestId = null;
    }
    if (buffer == null) {
      init.reply.send([id, null]);
    } else if (detailPlanBuffer != null) {
      init.reply.send([
        id,
        TransferableTypedData.fromList([buffer]),
        TransferableTypedData.fromList([detailPlanBuffer]),
      ]);
    } else {
      init.reply.send([
        id,
        TransferableTypedData.fromList([buffer])
      ]);
    }
  });
}

/// Extracts one page's text off the UI isolate and serializes it for the wire
/// (#396). A complete render supplies exact text metadata, avoiding another
/// content walk. Cache misses still extract synchronously off the UI isolate.
/// Null (a bad index) declines to a local extraction.
Uint8List? _extractTextForWorker(
    PdfDocument document, PdfWorkerTextCache textCache, int pageIndex) {
  if (pageIndex < 0 || pageIndex >= document.pageCount) return null;
  return serializePageText(textCache.extract(pageIndex) ??
      PdfTextExtractor.extract(document, pageIndex));
}

/// Records one page into a serialized command buffer, yielding periodically
/// so the cancel port's listener can fire and set [token.cancelled].
///
/// The full-page record (the heavy case a scroll preempts and then requeues)
/// runs through [_recordResumablePage], which keeps a cancelled walk in
/// [suspended] so the requeued render continues from where it stopped instead
/// of re-interpreting the prefix (#530). Bounded preview/prefix records
/// (`decodeImages` false) stay on the simple discard-on-cancel path - they are
/// already cheap and their operation cap makes resume pointless.
Future<Uint8List?> _recordPageAsync(
    PdfDocument document,
    PdfImageDecodeCache imageCache,
    _SuspendedRecordCache suspended,
    PdfWorkerTextCache textCache,
    _BinCommandCache binCommands,
    int pageIndex,
    PdfAnnotationLayerSpec annotations,
    double? imagePixelRatio,
    bool decodeImages,
    int? commandLimit,
    PdfRect? imageDecodeRegion,
    PdfCancellationToken token,
    {void Function(Uint8List)? onPartial}) async {
  if (pageIndex < 0 || pageIndex >= document.pageCount) return null;

  // The resumable path (chunked walk + partial emission + preempt resume) serves
  // the decoding full record as before, and now also a NON-decoding full record
  // that wants partials - the progressive linework reveal streams while that
  // record builds (#564 pt4). A bounded prefix (commandLimit set) stays on the
  // simple one-shot path; it is already cheap and does not stream.
  if (decodeImages || (onPartial != null && commandLimit == null)) {
    return _recordResumablePage(
        document,
        imageCache,
        suspended,
        textCache,
        binCommands,
        pageIndex,
        annotations,
        imagePixelRatio,
        commandLimit,
        imageDecodeRegion,
        token,
        decodeImages: decodeImages,
        onPartial: onPartial);
  }

  final page = document.page(pageIndex);
  if (commandLimit == null) {
    // The whole page, image placeholders and all: stream it straight into the
    // wire buffer - the same bytes the recorder + serialize below would write,
    // without the command graph in between.
    final writer = PdfStreamingCommandWriter(cos: document.cos);
    final interpreter = PdfInterpreter(
      cos: document.cos,
      device: ClipCompactingPdfDevice.wrap(writer, cropBox: page.cropBox),
      cancellation: token,
      collectCharOffsets: true,
    );
    await interpreter.drawPageContentAsync(page, page.contentBytes());
    if (token.cancelled) throw const PdfCancelledException();
    textCache.record(pageIndex, writer.takeTextCommands());
    annotations.drawOn(interpreter, page);
    final streamed = writer.finish();
    binCommands.seedWireBuffer(
      pageIndex,
      annotations,
      streamed,
      writer.imageRequests,
    );
    return streamed;
  }
  // A bounded prefix: its command limit counts recorded commands before scope
  // compaction, so it keeps the recorder.
  final recorder = RecordingPdfDevice();
  final interpreter = PdfInterpreter(
    cos: document.cos,
    device: recorder,
    cancellation: token,
    collectCharOffsets: false,
  );
  await interpreter.drawPageContentAsync(page, page.contentBytes(),
      operationLimit: commandLimit);
  if (token.cancelled) throw const PdfCancelledException();
  annotations.drawOn(interpreter, page);
  return serializeCommands(recorder.commands,
      cos: document.cos,
      decodeImages: false,
      maxImagePixelRatio: imagePixelRatio,
      pageRasterPixels: pdfPageRasterPixels(page.cropBox, imagePixelRatio),
      imageDecodeRegion: imageDecodeRegion,
      imagePlaceholders: true,
      commandLimit: commandLimit,
      compactStateScopes: true);
}

/// Operations recorded per [PdfPageContentWalk.advance] chunk on the resumable
/// record path. Bounds how much extra interpretation runs after a cancel before
/// the walk suspends (the walk carries no cancellation token, so it cannot abort
/// mid-chunk - see [_recordResumablePage]); small enough that the post-cancel
/// overshoot is a sliver of a heavy page, large enough that the per-chunk cost
/// stays noise. The walk yields at each chunk boundary so the isolate keeps
/// servicing the cancel port between bounded pieces of work.
// Match PdfWorkerTranscriptCache: dense vector pages need task-level
// cancellation points, but 4k operators over-yields and dominates web worker
// wall time. 64k kept the measured worst chunk near 50ms on the CAD corpus.
const int _resumeRecordChunkOperations = 65536;

// A progressive visible-page record needs one genuinely early prefix. Using
// the 64k throughput chunk from byte zero lets medium-dense pages finish before
// they expose any boundary at all. Pay one 4k chunk only when a sink is present,
// then return to 64k chunks; main-side latest-only pacing ensures that early
// prefix cannot grow into a replay backlog.
const int _initialProgressiveRecordChunkOperations = 4096;

/// The full-page record that survives preemption. Resumes a walk [suspended] by
/// an earlier cancel of this same page, or starts a fresh one, then advances in
/// bounded chunks. On cancel it stashes the partial walk and rethrows (the
/// caller replies null and the main side requeues the record); on completion it
/// draws annotations and serializes exactly as the one-shot path did.
///
/// The interpreter deliberately carries no cancellation token: a token makes
/// [PdfPageContentWalk.advance] throw mid-chunk, which finishes the walk and
/// restores the device - discarding the partial. Driving bounded chunks and
/// checking the token between them is what keeps the recording resumable.
Future<Uint8List?> _recordResumablePage(
    PdfDocument document,
    PdfImageDecodeCache imageCache,
    _SuspendedRecordCache suspended,
    PdfWorkerTextCache textCache,
    _BinCommandCache binCommands,
    int pageIndex,
    PdfAnnotationLayerSpec annotations,
    double? imagePixelRatio,
    int? commandLimit,
    PdfRect? imageDecodeRegion,
    PdfCancellationToken token,
    {bool decodeImages = true,
    void Function(Uint8List)? onPartial}) async {
  var entry = suspended.take(pageIndex, annotations);
  // Defensive: a finished walk cannot be resumed - its advance is a no-op that
  // reports incomplete, which would spin the completion loop below forever and
  // hang the worker. The cache only ever stashes a live walk (evict/displace
  // finish a walk as they remove it), so this is unreachable today; keep it so
  // a future change can't turn that invariant into a hang.
  if (entry != null && entry.walk.isFinished) entry = null;
  // A streamed walk cannot honour a command limit (the limit counts commands
  // before scope compaction); in the rare limited record that finds one
  // suspended, start over on the recorder.
  if (entry != null && commandLimit != null && entry.writer != null) {
    entry.walk.abandon();
    entry = null;
  }
  if (entry == null) {
    final page = document.page(pageIndex);
    final content = page.contentBytes();
    // Stream straight into the wire buffer unless the record is
    // command-limited, or decodes a light page that declares an image (see
    // [pdfWorkerRecordStreams]).
    final writer = pdfWorkerRecordStreams(page, content,
            decodeImages: decodeImages,
            annotations: annotations.draw,
            commandLimit: commandLimit)
        ? PdfStreamingCommandWriter(cos: document.cos)
        : null;
    final recorder = writer == null ? RecordingPdfDevice() : null;
    final interpreter = PdfInterpreter(
      cos: document.cos,
      device: commandLimit == null
          ? ClipCompactingPdfDevice.wrap(writer ?? recorder!,
              cropBox: page.cropBox)
          : (writer ?? recorder!),
      collectCharOffsets: true,
    );
    final walk = interpreter.beginPageContent(page, content);
    entry = _SuspendedRecord(
        pageIndex, annotations, page, recorder, writer, interpreter, walk);
  }

  final walk = entry.walk;
  // Emit partials on a DOUBLING chunk schedule (after chunks 1, 2, 4, 8, ...)
  // rather than every chunk. Each partial re-serializes the whole accumulated
  // prefix, so emitting every chunk is O(commands^2) across a page; a doubling
  // schedule is O(log n) emits whose serialize work is a geometric series
  // dominated by the last (full-page) prefix - i.e. O(commands) total, ~2x one
  // full serialize. It also fronts the reveals: dense early (1,2,4...), when a
  // top-down reveal matters most, sparse late. `entry.emittedChunks` persists
  // across a preempt/resume so the schedule doesn't restart on requeue.
  while (true) {
    final chunkOperations = onPartial != null && entry.chunksAdvanced == 0
        ? _initialProgressiveRecordChunkOperations
        : _resumeRecordChunkOperations;
    final complete = await walk.advance(
      operations: chunkOperations,
      yieldInterval: chunkOperations,
    );
    if (complete) break;
    if (token.cancelled) {
      // Keep the partial recording so the requeued render resumes here rather
      // than re-walking the prefix.
      suspended.keep(entry);
      throw const PdfCancelledException();
    }
    entry.chunksAdvanced++;
    if (onPartial == null || entry.chunksAdvanced < entry.nextEmitAtChunk) {
      continue;
    }
    entry.nextEmitAtChunk *= 2;
    // A chunk boundary is always at page-level graphics state, so the commands
    // recorded so far serialize to a valid, replayable buffer. Images are left
    // as placeholders (decodeImages false) - the prefix is the fast top-down
    // reveal; the final decoded buffer follows when the walk completes. Each
    // partial is a superset of the last.
    // A streamed record's partial is a prefix copy of its live buffer.
    final partial = entry.writer?.snapshot() ??
        serializeCommands(entry.recorder!.commands,
            cos: document.cos,
            decodeImages: false,
            maxImagePixelRatio: imagePixelRatio,
            pageRasterPixels:
                pdfPageRasterPixels(entry.page.cropBox, imagePixelRatio),
            imageDecodeRegion: imageDecodeRegion,
            imagePlaceholders: true,
            compactStateScopes: true);
    // Null only on an unserializable image, which placeholders preclude here;
    // if it ever happens, skip this partial - the final buffer still arrives.
    if (partial != null) onPartial(partial);
  }

  if (token.cancelled) throw const PdfCancelledException();
  final writer = entry.writer;
  if (writer != null) {
    return _finishStreamedRecord(document, imageCache, textCache, binCommands,
        entry, writer, annotations, imagePixelRatio, imageDecodeRegion,
        decodeImages: decodeImages, onPartial: onPartial);
  }
  final recorder = entry.recorder!;
  textCache.record(pageIndex, recorder.commands);
  annotations.drawOn(entry.interpreter, entry.page);
  // A fused progressive full record uses the same content walk for first ink
  // and final pixels. Ship the complete image-free transcript before the
  // potentially expensive image decode so the UI can paint the exact vector
  // layer without issuing a second `decodeImages: false` record. Intermediate
  // prefixes above remain useful on dense pages; this final prefix closes the
  // painter-order gap between the last doubling boundary and end-of-page.
  Uint8List? seededVector;
  if (decodeImages && onPartial != null && recorder.imageRequests.isNotEmpty) {
    final vector = serializeCommands(recorder.commands,
        cos: document.cos,
        decodeImages: false,
        maxImagePixelRatio: imagePixelRatio,
        pageRasterPixels:
            pdfPageRasterPixels(entry.page.cropBox, imagePixelRatio),
        imageDecodeRegion: imageDecodeRegion,
        imagePlaceholders: true,
        compactStateScopes: true);
    if (vector != null) {
      seededVector = vector;
      onPartial(vector);
    }
  }
  // The final serialize honours the record's own decodeImages: a decoding record
  // decodes and embeds pixels; a non-decoding (vector-first) record ships image
  // placeholders. This matches the one-shot path's output byte-for-byte, so
  // routing a streaming vector-first record through here does not change what a
  // non-streaming one produced.
  final finalBuffer = serializeCommands(recorder.commands,
      cos: document.cos,
      decodeImages: decodeImages,
      maxImagePixelRatio: imagePixelRatio,
      pageRasterPixels:
          pdfPageRasterPixels(entry.page.cropBox, imagePixelRatio),
      imageDecodeRegion: imageDecodeRegion,
      imagePlaceholders: !decodeImages,
      imageCache: imageCache,
      imageDecodeFilter: decodeImages ? _decodeImageInBackgroundIsolate : null,
      commandLimit: commandLimit,
      compactStateScopes: true);
  if (commandLimit == null) {
    final wireSeed = seededVector ??
        (!decodeImages || recorder.imageRequests.isEmpty ? finalBuffer : null);
    if (wireSeed != null) {
      binCommands.seedWireBuffer(
        pageIndex,
        annotations,
        wireSeed,
        recorder.imageRequests,
      );
    }
  }
  return finalBuffer;
}

/// Decoded content size at and above which a decoding record of a page that
/// declares an image still streams.
///
/// Below it the recorder is cheaper: a streamed decoding record with images
/// has to deserialize its buffer and serialize it again with decoding on (see
/// [_finishStreamedRecord]), and that second pass costs more than the
/// command graph the stream saved. AOT, decoding record at ratio 2: a 40-page
/// letterhead report (5 KB of content and one logo per page) streamed 1.22x
/// slower than recorded; real image-bearing CAD sheets streamed 1.06-1.12x
/// slower at 1-9 MB of content, broke even at 11 MB (0.99x) and only won on
/// a 25 MB sheet (0.92x process CPU).
@visibleForTesting
const int pdfWorkerStreamedImagePageMinContentBytes = 16 << 20;

/// Whether a native worker record of [page] streams into the wire buffer
/// ([PdfStreamingCommandWriter]) rather than recording a command graph.
///
/// A command-limited record keeps the recorder: its limit counts commands
/// before scope compaction. A decoding record of a page that draws an image
/// keeps it too unless its decoded [content] is at least [minContentBytes].
/// Everything else streams: non-decoding records, image-free pages and heavy
/// image pages.
///
/// "Draws an image" is read up front from what the page could reach: an image
/// XObject in its resources, or in a form's or tiling pattern's resources
/// below them (depth- and count-bounded); an inline image (a `BI` token in
/// [content], scanned up to 256 KB); and, when the record draws [annotations], an image in any
/// annotation appearance (the editor's own image stamps and signatures). A
/// false positive only costs the stream's win on that page; a miss streams and
/// takes the re-serialize in [_finishStreamedRecord] - correct, just slower.
@visibleForTesting
bool pdfWorkerRecordStreams(PdfPage page, Uint8List content,
    {required bool decodeImages,
    bool annotations = true,
    int? commandLimit,
    int minContentBytes = pdfWorkerStreamedImagePageMinContentBytes}) {
  if (commandLimit != null) return false;
  if (!decodeImages || content.length >= minContentBytes) return true;
  final scan = _ImageReachScan(page.document.cos);
  if (scan.resources(page.resources, 0)) return false;
  if (_hasInlineImage(content)) return false;
  if (annotations && scan.annotations(page.dict['Annots'])) return false;
  return true;
}

/// Whether [content] holds a `BI` operator token (an inline image). A byte
/// scan, not a parse: `BI` inside a string or a name reads as a hit, which
/// only keeps the recorder for that page.
bool _hasInlineImage(Uint8List content) {
  if (content.length > _inlineImageScanMaxBytes) return false;
  bool delimiter(int b) =>
      b == 0x20 || b == 0x0A || b == 0x0D || b == 0x09 || b == 0x0C || b == 0;
  final length = content.length;
  for (var i = 1; i < length; i++) {
    if (content[i] != 0x49 || content[i - 1] != 0x42) continue; // 'BI'
    if (i > 1 && !delimiter(content[i - 2])) continue;
    if (i + 1 < length && !delimiter(content[i + 1])) continue;
    return true;
  }
  return false;
}

/// The largest content scanned for an inline image. The scan is linear in the
/// content, like the walk it decides (~0.8 ms per MB, about 2% of a CAD
/// page's walk), and the recorder's lead is largest on light pages (1.21x on
/// a 5 KB letterhead page, 1.06-1.12x past 1 MB), so a heavy page with an
/// inline image just streams.
const int _inlineImageScanMaxBytes = 256 << 10;

/// One record's walk over what a page's resources and annotations reach,
/// looking for an image XObject.
///
/// Each resource dictionary and form is visited once (by identity), at most
/// [_maxDepth] forms deep and [_maxVisits] objects in all: past either bound
/// it answers "draws an image", the conservative side. Answers are memoised
/// per dictionary or form ([_drawsImage]), so documents sharing one big
/// resource dictionary across pages resolve its XObjects once, not on every
/// decoding record. `CosDocument` memoises loaded objects, so identity is
/// stable within a revision, and an edited object is a new one.
class _ImageReachScan {
  _ImageReachScan(this.cos);

  final CosDocument cos;
  final _visited = Set<Object>.identity();
  var _visits = 0;

  static const _maxDepth = 8;
  static const _maxVisits = 512;
  static final _drawsImage = Expando<bool>('pdfWorkerDrawsImage');

  bool resources(CosObject? value, int depth) {
    final dict = cos.resolve(value);
    if (dict is! CosDictionary) return false;
    final known = _drawsImage[dict];
    if (known != null) return known;
    if (!_visited.add(dict)) return false;
    if (depth > _maxDepth || ++_visits > _maxVisits) return true;
    var found = false;
    final xObjects = cos.resolve(dict['XObject']);
    if (xObjects is CosDictionary) {
      for (final entry in xObjects.entries.values) {
        if (_stream(cos.resolve(entry), depth)) {
          found = true;
          break;
        }
      }
    }
    if (!found) {
      final patterns = cos.resolve(dict['Pattern']);
      if (patterns is CosDictionary) {
        for (final entry in patterns.entries.values) {
          final pattern = cos.resolve(entry);
          if (pattern is CosStream &&
              resources(pattern.dictionary['Resources'], depth + 1)) {
            found = true;
            break;
          }
        }
      }
    }
    return _drawsImage[dict] = found;
  }

  /// An image XObject, or a form (an appearance stream is one) whose
  /// resources reach one.
  bool _stream(Object? value, int depth) {
    if (value is! CosStream) return false;
    final subtype = cos.resolve(value.dictionary['Subtype']);
    if (subtype is CosName && subtype.value == 'Image') return true;
    final known = _drawsImage[value];
    if (known != null) return known;
    if (!_visited.add(value)) return false;
    if (depth > _maxDepth || ++_visits > _maxVisits) return true;
    return _drawsImage[value] =
        resources(value.dictionary['Resources'], depth + 1);
  }

  bool annotations(CosObject? value) {
    final annots = cos.resolve(value);
    if (annots is! CosArray) return false;
    for (final item in annots.items) {
      final annot = cos.resolve(item);
      if (annot is! CosDictionary) continue;
      final ap = cos.resolve(annot['AP']);
      if (ap is! CosDictionary) continue;
      // The normal appearance: one stream, or one per appearance state.
      final normal = cos.resolve(ap['N']);
      if (normal is CosStream) {
        if (_stream(normal, 0)) return true;
      } else if (normal is CosDictionary) {
        for (final state in normal.entries.values) {
          if (_stream(cos.resolve(state), 0)) return true;
        }
      }
    }
    return false;
  }
}

/// Completes a streamed [_recordResumablePage]: the same buffers the recorder
/// path produces, byte for byte.
///
/// The streamed buffer is the non-decoding record. It is the final buffer
/// when the record does not decode or the page drew no images (the decode
/// flags only change image records). A decoding record with images ships it
/// first as the vector snapshot (when streaming partials) and then
/// re-serializes its transcript with decoding on: an image's decoded size
/// depends on the page-wide budget over every image, and images write
/// different lengths decoded, so they cannot be patched into the stream (path
/// blocks are aligned from the buffer start).
Uint8List? _finishStreamedRecord(
    PdfDocument document,
    PdfImageDecodeCache imageCache,
    PdfWorkerTextCache textCache,
    _BinCommandCache binCommands,
    _SuspendedRecord entry,
    PdfStreamingCommandWriter writer,
    PdfAnnotationLayerSpec annotations,
    double? imagePixelRatio,
    PdfRect? imageDecodeRegion,
    {required bool decodeImages,
    void Function(Uint8List)? onPartial}) {
  textCache.record(entry.pageIndex, writer.takeTextCommands());
  annotations.drawOn(entry.interpreter, entry.page);
  final streamed = writer.finish();
  if (!decodeImages || writer.imageRequests.isEmpty) {
    binCommands.seedWireBuffer(
      entry.pageIndex,
      annotations,
      streamed,
      writer.imageRequests,
    );
    return streamed;
  }
  onPartial?.call(streamed);
  // The wire transcript with the worker document's own image streams back
  // in; scope compaction is idempotent over it.
  final wireCommands =
      List<PdfRenderCommand>.unmodifiable(deserializeCommands(streamed));
  final source =
      compactTranscriptSourceCommands(wireCommands, writer.imageRequests);
  if (source == null) return null;
  binCommands.seedMaterialized(
    entry.pageIndex,
    annotations,
    source,
    wireCommands,
  );
  return serializeCommands(source,
      cos: document.cos,
      decodeImages: true,
      maxImagePixelRatio: imagePixelRatio,
      pageRasterPixels:
          pdfPageRasterPixels(entry.page.cropBox, imagePixelRatio),
      imageDecodeRegion: imageDecodeRegion,
      imageCache: imageCache,
      imageDecodeFilter: _decodeImageInBackgroundIsolate,
      compactStateScopes: true);
}

/// Keeps a DCT soft mask on the consumer when its base is otherwise portable.
///
/// `dart:ui` is unavailable in the background isolate. Decoding this shape
/// there therefore runs the pure-Dart JPEG entropy/IDCT path and bakes a full
/// RGBA composite before transfer. On every Flutter platform the consumer has
/// a native JPEG codec and can retain the base and mask as GPU images instead;
/// page 27 of the real-world benchmark spent ~330 ms in the portable worker
/// serialization for exactly this shape. Standalone DCT bases already decline
/// naturally, and a DCT base with a DCT mask stays in the worker because the
/// consumer would otherwise have to decode that base portably on its UI
/// isolate too.
bool _decodeImageInBackgroundIsolate(
  CosDocument document,
  PdfImageRequest request,
) {
  // Apple's asynchronous ImageIO-backed codec is dramatically faster for the
  // plain JPX layers emitted by MRC scanners. Leave that narrow shape encoded
  // in the command buffer so the consumer can use the platform codec and keep
  // an explicit JBIG2 stencil as a GPU mask. Other platforms and uncommon PDF
  // colour/mask semantics retain the portable worker decode.
  if (_preferAppleJpxCodec(document, request)) return false;
  if (pdfImageDctSoftMaskBytes(document, request.stream.dictionary) == null) {
    return true;
  }
  final filters = pdfImageFilters(document, request.stream.dictionary);
  return filters.contains('DCTDecode') || filters.contains('DCT');
}

bool _preferAppleJpxCodec(
  CosDocument document,
  PdfImageRequest request,
) {
  if (defaultTargetPlatform != TargetPlatform.macOS &&
      defaultTargetPlatform != TargetPlatform.iOS) {
    return false;
  }
  return pdfCanUsePlatformJpxCodec(
    document,
    request.stream.dictionary,
    luminosityMask: request.isLuminosityMask,
  );
}

/// A full-page record cancelled mid-walk, held so the next record of the same
/// page resumes it (#530). Bundles everything the resumed walk needs: the walk
/// cursor, the interpreter holding the graphics state, the streaming writer (or
/// recorder) holding what was drawn so far, and the page for the closing
/// annotation pass.
class _SuspendedRecord {
  _SuspendedRecord(this.pageIndex, this.annotations, this.page, this.recorder,
      this.writer, this.interpreter, this.walk)
      : assert((recorder == null) != (writer == null));
  final int pageIndex;
  final PdfAnnotationLayerSpec annotations;
  final PdfPage page;

  /// Exactly one of these holds what was drawn so far: the streaming writer
  /// for an unlimited record, the recorder for a command-limited one.
  final RecordingPdfDevice? recorder;
  final PdfStreamingCommandWriter? writer;
  final PdfInterpreter interpreter;
  final PdfPageContentWalk walk;

  // Progressive-partial schedule (#564), carried across a preempt/resume so the
  // doubling cadence continues rather than restarting: total chunks advanced so
  // far, and the chunk count at which the next partial is emitted (1, 2, 4, ...).
  int chunksAdvanced = 0;
  int nextEmitAtChunk = 1;
}

/// A one-slot cache of the most recently suspended full-page record.
///
/// One slot is enough for the workload this targets: a page is preempted by an
/// urgent neighbour, that neighbour records fresh (which leaves this page's
/// suspended walk untouched in the slot - [take] only removes it on a matching
/// page), then the page requeues and resumes. Nested preemption of a second
/// page evicts the first ([keep] abandons the previous), degrading it to
/// today's restart-from-scratch - a bounded-memory trade, not a correctness
/// issue, since the abandoned walk's partial recording is simply discarded.
class _SuspendedRecordCache {
  _SuspendedRecord? _entry;

  /// Removes and returns the suspended record for ([pageIndex], [annotations]),
  /// or null when the slot holds a different page (which is left in place, so a
  /// fresh record of an urgent neighbour does not evict the page waiting to
  /// resume).
  _SuspendedRecord? take(int pageIndex, PdfAnnotationLayerSpec annotations) {
    final entry = _entry;
    if (entry != null &&
        entry.pageIndex == pageIndex &&
        entry.annotations == annotations) {
      _entry = null;
      return entry;
    }
    return null;
  }

  /// Stashes [entry] to resume on the next record of its page, abandoning any
  /// previously stashed walk so the balancing device restore runs.
  void keep(_SuspendedRecord entry) {
    final previous = _entry;
    if (previous != null && !identical(previous, entry)) {
      previous.walk.abandon();
    }
    _entry = entry;
  }

  /// Drops the stashed walk after a revision update (or shutdown). [pages]
  /// limits eviction to the changed pages, matching [_BinCommandCache.evictPages];
  /// null clears the slot unconditionally (a re-open replaced the document).
  void evict(Set<int>? pages) {
    final entry = _entry;
    if (entry == null) return;
    if (pages == null || pages.contains(entry.pageIndex)) {
      entry.walk.abandon();
      _entry = null;
    }
  }
}

/// Bins one page's strips for the requested device geometry and returns the
/// encoded [StripPlan], or null when the page can't be binned (bad index,
/// unserializable content, cancellation).
Future<Uint8List?> _binStripsAsync(
    PdfDocument document,
    _BinCommandCache cache,
    int pageIndex,
    PdfAnnotationLayerSpec annotations,
    List<double> matrix,
    int deviceWidth,
    int deviceHeight,
    double pixelRatio,
    bool slugGlyphs,
    PdfCancellationToken token) async {
  final commands =
      await cache.commandsFor(document, pageIndex, annotations, token);
  if (commands == null) return null;
  final binner = StripPlanBinner(
    pageToDevice: PdfMatrix(
        matrix[0], matrix[1], matrix[2], matrix[3], matrix[4], matrix[5]),
    deviceWidth: deviceWidth,
    deviceHeight: deviceHeight,
    pixelRatio: pixelRatio,
    slugGlyphs: slugGlyphs,
  );
  await binner.bin(commands, cancellation: token);
  return encodeStripPlan(binner.finish());
}

/// Produces the two halves of a deep-zoom detail patch in one queued worker
/// job. The cached weightless recording avoids another content-stream parse
/// after the page's first strip settle; only the region image decode and the
/// cancellable bin replay repeat as the viewport moves.
Future<(Uint8List, Uint8List)?> _recordStripDetailAsync(
  PdfDocument document,
  PdfImageDecodeCache imageCache,
  _BinCommandCache cache,
  int pageIndex,
  PdfAnnotationLayerSpec annotations,
  List<double> matrix,
  int deviceWidth,
  int deviceHeight,
  double pixelRatio,
  PdfRect imageDecodeRegion,
  PdfCancellationToken token,
) async {
  final sourceCommands = await cache.detailCommandsFor(
      document, pageIndex, annotations, imageDecodeRegion, token);
  if (sourceCommands == null) return null;
  if (token.cancelled) throw const PdfCancelledException();

  final commandBuffer = serializeCommands(
    sourceCommands,
    cos: document.cos,
    decodeImages: true,
    maxImagePixelRatio: pixelRatio,
    imageDecodeRegion: imageDecodeRegion,
    imageCache: imageCache,
    compactStateScopes: true,
  );
  if (commandBuffer == null) return null;
  if (token.cancelled) throw const PdfCancelledException();

  // Bin the exact round-tripped commands the UI receives. Region image
  // cropping can retarget image transforms, so planning from baseCommands
  // would make the pair structurally inconsistent.
  final commands = deserializeCommands(commandBuffer);
  final binner = StripPlanBinner(
    pageToDevice: PdfMatrix(
        matrix[0], matrix[1], matrix[2], matrix[3], matrix[4], matrix[5]),
    deviceWidth: deviceWidth,
    deviceHeight: deviceHeight,
    pixelRatio: pixelRatio,
  );
  await binner.bin(commands, cancellation: token);
  return (commandBuffer, encodeStripPlan(binner.finish()));
}

/// Builds the region-replay spatial index from the page's cached wire
/// transcript and serializes it, or null when the page can't be offloaded
/// (unserializable content declines in [_BinCommandCache], as [binStrips]).
///
/// The transcript is the SAME round-tripped command list the strip bins replay
/// (compacted, float32 path coordinates), which is byte-for-byte what a
/// worker-recorded retained scene holds - so the index's unit indices line up
/// with that scene's transcript on the UI isolate. The grid build itself is a
/// synchronous pass over the commands; the cancellable work is the re-record
/// inside [_BinCommandCache.commandsFor], already checked below.
Future<Uint8List?> _buildRegionIndexAsync(
    PdfDocument document,
    _BinCommandCache cache,
    int pageIndex,
    PdfAnnotationLayerSpec annotations,
    int maxCommands,
    bool buildGrid,
    PdfCancellationToken token) async {
  final index = await cache.regionIndexFor(
      document, pageIndex, annotations, maxCommands, buildGrid, token);
  if (index == null) return null;
  if (token.cancelled) throw const PdfCancelledException();
  return serializeRegionReplayIndex(index);
}

/// The pages each revision a worker's document folded in place changed,
/// newest last, parallel to its COS rollback journal: what undoing those
/// revisions leaves stale. An update names only the pages of the host's last
/// transition, which is the undone revision only when no transitions were
/// coalesced into it.
class _AppliedRevisionPages {
  // (the byte length the revision was applied at, the pages it changed or
  // null for all of them)
  final _revisions = <(int, Set<int>?)>[];

  /// Records a revision folded in at [baseLength] that changed [pages].
  void push(int baseLength, Set<int>? pages) {
    _revisions.add((baseLength, pages));
    // The COS journal keeps 256; a longer rollback is refused there anyway.
    if (_revisions.length > 256) _revisions.removeAt(0);
  }

  /// Forgets the revisions a rollback to [length] undid and returns the pages
  /// they changed - null (all pages) when one changed every page, or when
  /// the count does not match the [steps] the COS journal undid.
  Set<int>? popTo(int length, int steps) {
    Set<int>? pages = <int>{};
    var popped = 0;
    while (_revisions.isNotEmpty && _revisions.last.$1 >= length) {
      final revisionPages = _revisions.removeLast().$2;
      popped++;
      if (revisionPages == null) {
        pages = null;
      } else {
        pages?.addAll(revisionPages);
      }
    }
    return popped == steps ? pages : null;
  }

  void clear() => _revisions.clear();
}

/// Tiny per-worker LRU of the command lists strip bins replay, keyed
/// (pageIndex, annotations). A zoom session hammers one page with a fresh
/// geometry per settle, so 2 entries is plenty - and keeping the SAME list
/// across settles preserves the object identity of glyph outlines and paths,
/// which is what makes the process-global GlyphStripCache/ShapeStripCache
/// hits (the −42% steady-state effect) carry over to repeat settles.
///
/// The recorded commands are round-tripped through the wire codec before
/// caching so path/glyph geometry carries the same float32 truncation as the
/// buffer the UI's scene was built from ([serializeCommands] stores path
/// coordinates as float32): strips binned here are then bit-identical to a
/// local re-bin of that scene. Pages whose content can't round-trip (an
/// inline image with page-resource dependencies) decline - the same pages
/// [PdfRenderWorker.record] declines, so their scenes were locally recorded
/// and never ask for worker plans anyway. A command-slot budget supplements
/// the two-entry cap while always retaining the most recently used page.
class _BinCommandCache {
  _BinCommandCache(this.textCache);

  final PdfWorkerTextCache textCache;
  final _entries = <(int, PdfAnnotationLayerSpec), _BinCommandEntry>{};
  final _seeded = <(int, PdfAnnotationLayerSpec), _SeededBinRecord>{};
  static const int _capacity = 2;
  static const int _maxRetainedCommands = 250000;
  static const int _maxSeededBytes = 16 << 20;

  int get _retainedCommandWeight => _entries.values.fold(
        0,
        (total, entry) => total + entry.retainedCommandWeight,
      );

  /// Records a completed full-page wire buffer (`decodeImages: false` / image
  /// placeholders) for lazy materialization if a zoom/detail/region-index
  /// request arrives for this page, avoiding a second PDF interpretation.
  void seedWireBuffer(
    int pageIndex,
    PdfAnnotationLayerSpec annotations,
    Uint8List wireBuffer,
    List<PdfImageRequest> imageRequests,
  ) {
    if (wireBuffer.length > _maxSeededBytes) return;
    final key = (pageIndex, annotations);
    if (_entries.containsKey(key)) return;
    _seeded.remove(key);
    _seeded[key] = _SeededBinRecord(
      wireBuffer,
      imageRequests.isEmpty
          ? const []
          : List<PdfImageRequest>.unmodifiable(imageRequests),
    );
    while (_seeded.length > _capacity) {
      _seeded.remove(_seeded.keys.first);
    }
  }

  /// Stores an already-materialized (source, wire) pair without re-deserializing.
  void seedMaterialized(
    int pageIndex,
    PdfAnnotationLayerSpec annotations,
    List<PdfRenderCommand> sourceCommands,
    List<PdfRenderCommand> wireCommands,
  ) {
    final key = (pageIndex, annotations);
    _seeded.remove(key);
    _entries.remove(key);
    _entries[key] = _BinCommandEntry(sourceCommands, wireCommands);
    _trimEntries();
  }

  void clearSeeded() => _seeded.clear();

  /// Drops the cached commands for [pages] (or every page when null) after a
  /// revision update, so a later bin re-records them from the new document.
  void evictPages(Set<int>? pages) {
    if (pages == null) {
      _entries.clear();
      _seeded.clear();
    } else {
      _entries.removeWhere((key, _) => pages.contains(key.$1));
      _seeded.removeWhere((key, _) => pages.contains(key.$1));
    }
  }

  void _trimEntries() {
    while (_entries.length > 1 &&
        (_entries.length > _capacity ||
            _retainedCommandWeight > _maxRetainedCommands)) {
      _entries.remove(_entries.keys.first);
    }
  }

  Future<List<PdfRenderCommand>?> commandsFor(
          PdfDocument document,
          int pageIndex,
          PdfAnnotationLayerSpec annotations,
          PdfCancellationToken token) async =>
      (await _entryFor(document, pageIndex, annotations, token))?.wireCommands;

  Future<List<PdfRenderCommand>?> detailCommandsFor(
      PdfDocument document,
      int pageIndex,
      PdfAnnotationLayerSpec annotations,
      PdfRect region,
      PdfCancellationToken token) async {
    final entry = await _entryFor(document, pageIndex, annotations, token);
    return entry?.commandsForDetail(region);
  }

  Future<PdfRegionReplayIndex?> regionIndexFor(
      PdfDocument document,
      int pageIndex,
      PdfAnnotationLayerSpec annotations,
      int maxCommands,
      bool buildGrid,
      PdfCancellationToken token) async {
    final entry = await _entryFor(document, pageIndex, annotations, token);
    return entry?.regionIndex(
      maxCommands: maxCommands,
      buildGrid: buildGrid,
    );
  }

  Future<_BinCommandEntry?> _entryFor(PdfDocument document, int pageIndex,
      PdfAnnotationLayerSpec annotations, PdfCancellationToken token) async {
    final key = (pageIndex, annotations);
    final hit = _entries.remove(key);
    if (hit != null) {
      _entries[key] = hit; // re-insert: most-recently used
      return hit;
    }
    final seeded = _seeded.remove(key);
    if (seeded != null) {
      final wireCommands = List<PdfRenderCommand>.unmodifiable(
        deserializeCommands(seeded.wireBuffer),
      );
      final sourceCommands = compactTranscriptSourceCommands(
        wireCommands,
        seeded.imageRequests,
      );
      if (sourceCommands != null) {
        final entry = _BinCommandEntry(sourceCommands, wireCommands);
        _entries[key] = entry;
        _trimEntries();
        return entry;
      }
    }
    if (pageIndex < 0 || pageIndex >= document.pageCount) return null;
    final page = document.page(pageIndex);
    final recorder = RecordingPdfDevice();
    final interpreter = PdfInterpreter(
      cos: document.cos,
      device: ClipCompactingPdfDevice.wrap(recorder, cropBox: page.cropBox),
      cancellation: token,
      collectCharOffsets: true,
    );
    await interpreter.drawPageContentAsync(page, page.contentBytes());
    if (token.cancelled) throw const PdfCancelledException();
    textCache.record(pageIndex, recorder.commands);
    annotations.drawOn(interpreter, page);
    final buffer = serializeCommands(recorder.commands,
        cos: document.cos,
        decodeImages: false,
        imagePlaceholders: true,
        compactStateScopes: true);
    if (buffer == null) return null;
    recorder.commands.clear();
    final wireCommands =
        List<PdfRenderCommand>.unmodifiable(deserializeCommands(buffer));
    final sourceCommands = compactTranscriptSourceCommands(
      wireCommands,
      recorder.imageRequests,
    );
    if (sourceCommands == null) return null;
    final entry = _BinCommandEntry(
      sourceCommands,
      wireCommands,
    );
    _entries[key] = entry;
    _trimEntries();
    return entry;
  }
}

class _SeededBinRecord {
  const _SeededBinRecord(this.wireBuffer, this.imageRequests);
  final Uint8List wireBuffer;
  final List<PdfImageRequest> imageRequests;
}

class _BinCommandEntry {
  _BinCommandEntry(this.sourceCommands, this.wireCommands)
      : retainedCommandWeight =
            retainedCommandGraphsWeight(sourceCommands, wireCommands);

  final List<PdfRenderCommand> sourceCommands;
  final List<PdfRenderCommand> wireCommands;
  final int retainedCommandWeight;

  PdfRegionReplayIndex? _regionIndex;
  (int, bool)? _regionIndexKey;

  PdfRegionReplayIndex regionIndex({
    required int maxCommands,
    required bool buildGrid,
  }) {
    final key = (maxCommands, buildGrid);
    if (_regionIndexKey != key) {
      _regionIndex = PdfRegionReplayIndex.build(
        wireCommands,
        maxCommands: maxCommands,
        buildGrid: buildGrid,
      );
      _regionIndexKey = key;
    }
    return _regionIndex!;
  }

  List<PdfRenderCommand> commandsForDetail(PdfRect region) {
    final buildGrid = wireCommands.length >= pdfDetailRegionGridMinCommands;
    final index = regionIndex(
      maxCommands: buildGrid
          ? pdfDetailRegionGridMaxCommands
          : pdfDetailRegionLinearMaxCommands,
      buildGrid: buildGrid,
    );
    return index.commandsForRegion(region, sourceCommands);
  }
}
