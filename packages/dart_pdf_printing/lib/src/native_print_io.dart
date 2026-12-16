import 'dart:async';
import 'dart:developer' show TimelineTask;

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:flutter/services.dart';
import 'package:pdf_document/pdf_document.dart' show PdfPage;

import 'print_job.dart';
import 'print_printer.dart';
import 'print_result.dart';

/// The channel automatically registered by this package on native platforms.
const MethodChannel _channel = MethodChannel('dev.milanko.dart_pdf_printing');

// Each native channel owns one accumulated job. Reject overlapping calls so
// a second beginJob cannot silently replace the first document's pages.
final _activeChannels = <String>{};

/// Prints the PDF [pdfBytes] through the running platform's own print system,
/// without any bundled PDF engine.
///
/// Strategies, tried in order:
///
///  1. **Vector** (`printPdf`): hand the whole PDF to the OS print system,
///     which renders its vector content directly - CoreGraphics on Apple, the
///     print framework on Android, the browser on web. No rasterising here, so
///     text stays selectable and the output is crisp and small. This is the
///     path on iOS, macOS, Android, and web.
///  2. **Vector page** (`beginJob` reporting `vector: true`, then
///     `printPageVector` per page): Windows and Linux have no native PDF-print
///     API - that is exactly why the old `printing` plugin bundled PDFium,
///     which crashed on our broken-but-renderable inputs. Instead of handing
///     the OS a whole PDF it can't print, we lower each page with our own
///     engine to a compact vector op stream ([encodePageForVectorPrinting])
///     that the runner replays onto its printer DC (GDI) / Cairo context.
///     Text stays selectable (substituted fonts) or crisply outlined (embedded
///     fonts) and graphics stay vector - no full-page bitmaps.
///  3. **Raster** (`beginJob`/`printPage`/`endJob`): the fallback for a runner
///     that has no vector support (an older build that omits `vector: true`).
///     Each page is rendered by our engine and streamed as a JPEG.
///
/// The Windows/Linux path chooses vector vs raster from what `beginJob`
/// reports, so one print-dialog / job covers both and an old runner that never
/// sets `vector` keeps rasterising unchanged.
///
/// [onProgress] is called `(rendered, total)` after each page on both the
/// vector-page and raster desktop paths (the whole-PDF `printPdf` path has
/// nothing to render, so it never reports progress). [channel] is a test seam.
/// [useDocumentPageSize] marks sheets already composed by the print-options
/// dialog, so native runners preserve their physical size and placement.
/// [destination] submits directly to that Windows queue with no system print
/// dialog. A missing queue or spool failure propagates to the caller.
///
/// [onSending] reports the hand-off once every sheet has been prepared, which
/// is where a long job spends its last stretch: the runner replays every
/// sheet onto the printer (#1377). It fires once as `endJob` starts and, on a
/// runner that spools off its UI thread and says so in `beginJob`
/// (`spoolProgress: true`, Windows), again every [spoolPollInterval] with the
/// sheets sent so far, flagged `stalled` once nothing has moved for
/// [stallAfter].
///
/// [cancellation] stops waiting for a sheet to encode or transfer, or stops
/// the job after submission by asking the runner to abandon the spool.
/// When the runner has not settled
/// [cancelGrace] after that request (a printer driver stuck in a call), this
/// stops waiting and throws a [PlatformException] coded
/// [printNotRespondingCode]: the job may still be in the print queue.
///
/// Returns [PrintDialogResult.cancelled] when the runner reports that the user
/// dismissed its print dialog (`printPdf` or `endJob` answering `false`), or
/// after [cancellation] stopped the job.
Future<PrintDialogResult> printDocumentPages(
  Uint8List pdfBytes, {
  required String name,
  MethodChannel channel = _channel,
  void Function(int rendered, int total)? onProgress,
  void Function(PrintSpoolProgress progress)? onSending,
  PrintJobCancellation? cancellation,
  bool useDocumentPageSize = false,
  PrintDestination? destination,
  Duration spoolPollInterval = const Duration(milliseconds: 250),
  Duration stallAfter = const Duration(seconds: 45),
  Duration cancelGrace = const Duration(seconds: 5),
}) async {
  if (!_activeChannels.add(channel.name)) {
    throw PlatformException(
        code: 'print_in_progress',
        message: 'A print job is already active on this channel.');
  }
  try {
    return await _printDocumentPages(pdfBytes,
        name: name,
        channel: channel,
        onProgress: onProgress,
        onSending: onSending,
        cancellation: cancellation,
        useDocumentPageSize: useDocumentPageSize,
        destination: destination,
        spoolPollInterval: spoolPollInterval,
        stallAfter: stallAfter,
        cancelGrace: cancelGrace);
  } finally {
    _activeChannels.remove(channel.name);
  }
}

Future<PrintDialogResult> _printDocumentPages(
  Uint8List pdfBytes, {
  required String name,
  required MethodChannel channel,
  void Function(int rendered, int total)? onProgress,
  void Function(PrintSpoolProgress progress)? onSending,
  PrintJobCancellation? cancellation,
  required bool useDocumentPageSize,
  PrintDestination? destination,
  required Duration spoolPollInterval,
  required Duration stallAfter,
  required Duration cancelGrace,
}) async {
  // Prepared jobs are ordinary PDFs. Tell PDF-native runners the first sheet's
  // dimensions without making Android parse or rasterise another copy. Desktop
  // vector streams carry each sheet's dimensions, including mixed-size jobs.
  PdfDocument? preparedDocument;
  final sheetOptions = <String, dynamic>{};
  if (useDocumentPageSize) {
    preparedDocument = PdfDocument.open(pdfBytes);
    sheetOptions['useDocumentPageSize'] = true;
    if (preparedDocument.pageCount > 0) {
      final page = preparedDocument.page(0);
      final sideways = page.rotation == 90 || page.rotation == 270;
      sheetOptions['pageWidth'] =
          sideways ? page.cropBox.height : page.cropBox.width;
      sheetOptions['pageHeight'] =
          sideways ? page.cropBox.width : page.cropBox.height;
    }
  }
  // An explicit Windows destination goes straight to the desktop job API.
  // Otherwise try native PDF printing; Windows/Linux fall through below.
  if (destination == null) {
    try {
      final printed =
          await channel.invokeMethod<bool>('printPdf', <String, dynamic>{
        'name': name,
        'pdf': pdfBytes,
        ...sheetOptions,
      });
      // Printed as vector, or the user dismissed the system dialog. Failures
      // arrive as PlatformExceptions; a runner that answers null predates
      // the cancel report and is taken at its word.
      return _resultOf(printed);
    } on MissingPluginException {
      // no native PDF printing here; drive the OS print system per page below
    }
  }

  // 2/3. Desktop path. A MissingPluginException from beginJob means there is
  //      no native printer at all, and propagates to the caller. The runner
  //      reports whether it can replay our vector op stream; when it can we
  //      print vector, otherwise we rasterise. One job either way.
  final document = preparedDocument ?? PdfDocument.open(pdfBytes);
  // One cancellation per job. The reply itself may never arrive, so it
  // cannot gate the spool grace period or an error leaving the dialog.
  Future<void>? discard;
  Future<void> cancelJob() => discard ??= channel
      .invokeMethod<void>('cancelJob')
      .timeout(cancelGrace)
      .catchError((Object _) {});

  // Use a single listener on the long-lived token. Racing every encode
  // against whenCancelled directly would retain the winning Future (and
  // its page bytes) for the life of the job, bypassing the cache limit.
  Completer<Never>? pending;
  unawaited(cancellation?.whenCancelled.then((_) {
    pending?.completeError(const _Cancelled());
  }));

  // Only race the individual operation. Future.any consumes late results
  // and errors, so no abandoned work can send a sheet or call endJob.
  Future<T> prepare<T>(
      String stage, int sheet, Future<T> Function() work) async {
    if (cancellation?.isCancelled ?? false) throw const _Cancelled();
    final trace = TimelineTask()..start(stage, arguments: {'sheet': sheet});
    try {
      if (cancellation == null) return await work();
      final cancelled = pending = Completer<Never>();
      return await Future.any([work(), cancelled.future]);
    } finally {
      pending = null;
      trace.finish();
    }
  }

  if (cancellation?.isCancelled ?? false) return PrintDialogResult.cancelled;
  final Map<String, dynamic>? info;
  try {
    info = await prepare(
        'Print.beginJob',
        0,
        () => channel
                .invokeMapMethod<String, dynamic>('beginJob', <String, dynamic>{
              'name': name,
              ...sheetOptions,
              ...?destination?.toMap(),
            }));
  } on _Cancelled {
    await cancelJob();
    return PrintDialogResult.cancelled;
  }
  final vector = info?['vector'] == true;
  final preserveGdiTextPositions = info?['positionedGdiText'] == true;
  final reportsSpool = info?['spoolProgress'] == true;
  final dpi = _resolveDpi(info);
  // Copies are laid out by the print options as repeated page dictionaries
  // that share one content stream, so 10 copies of a 2-page file arrive as
  // 20 pages but only 2 distinct sheets. Lower each distinct sheet once, keep
  // its bytes while a later copy still needs them, and count progress in
  // distinct sheets - the user sees "2 of 2", not "20 of 20".
  final keys = [
    for (var i = 0; i < document.pageCount; i++) _sheetKey(document.page(i))
  ];
  final remaining = <String, int>{};
  for (final key in keys) {
    remaining[key] = (remaining[key] ?? 0) + 1;
  }
  final total = remaining.length;
  final encoded = <String, Uint8List>{};
  final seen = <String>{};
  var cachedBytes = 0;
  try {
    for (var i = 0; i < document.pageCount; i++) {
      if (cancellation?.isCancelled ?? false) throw const _Cancelled();
      final key = keys[i];
      final left = remaining[key] = remaining[key]! - 1;
      var bytes = left == 0 ? encoded.remove(key) : encoded[key];
      var fresh = false;
      if (bytes != null) {
        if (left == 0) cachedBytes -= bytes.length;
      } else {
        // Lowering (or JPEG-encoding) a page is heavy CPU on the UI isolate.
        // Yield first so the engine can service input and paint a frame
        // between pages - otherwise a large document's print holds the
        // isolate long enough to make the app unresponsive.
        await Future<void>.delayed(Duration.zero);
        bytes = await prepare<Uint8List>(
            'Print.encodeSheet',
            i + 1,
            () => vector
                ? encodePageForVectorPrinting(document.page(i),
                    preserveGdiTextPositions: preserveGdiTextPositions)
                : PdfPageExport.exportPage(
                    document.page(i),
                    format: PdfRasterFormat.jpeg,
                    // The runner fits each image to the printable area, so a
                    // large-format sheet prints at whatever resolution fits.
                    dpi: PdfPageExport.fitDpi(document.page(i), dpi.toDouble()),
                    jpegQuality: 85,
                  ));
        if (left > 0 && cachedBytes + bytes.length <= _maxCachedSheetBytes) {
          encoded[key] = bytes;
          cachedBytes += bytes.length;
        }
        // A copy that did not fit the cache is re-encoded, but was counted.
        fresh = seen.add(key);
      }
      final ok = await prepare(
          'Print.transferSheet',
          i + 1,
          () => channel.invokeMethod<bool>(
                vector ? 'printPageVector' : 'printPage',
                <String, dynamic>{(vector ? 'page' : 'image'): bytes},
              ));
      if (ok == false) {
        throw StateError('the printer rejected page ${i + 1}');
      }
      // Hold the final tick until the last copy is spooled, so the progress
      // dialog does not close while copies are still being sent.
      final last = i == document.pageCount - 1;
      if (last || (fresh && seen.length < total)) {
        onProgress?.call(seen.length, total);
      }
    }
    if (cancellation?.isCancelled ?? false) throw const _Cancelled();
    // endJob returns false when the user cancels the print dialog; spool
    // failures arrive as PlatformExceptions.
    final trace = TimelineTask()..start('Print.endJob');
    try {
      return _resultOf(await _spool(
        channel,
        cancelJob: cancelJob,
        sheets: document.pageCount,
        reportsProgress: reportsSpool,
        onSending: onSending,
        cancellation: cancellation,
        pollInterval: spoolPollInterval,
        stallAfter: stallAfter,
        cancelGrace: cancelGrace,
      ));
    } finally {
      trace.finish();
    }
  } on _Cancelled {
    // Stopped before submission: discard the sheets the runner holds.
    await cancelJob();
    return PrintDialogResult.cancelled;
  } catch (error) {
    // Tear down the half-accumulated job so the next print starts clean.
    await cancelJob();
    if (error is MissingPluginException || error is PlatformException) rethrow;
    throw PlatformException(
      code: 'native_print_failed',
      message: 'native printing failed: $error',
    );
  }
}

/// Thrown inside the sheet loop when the caller cancels before submission.
class _Cancelled implements Exception {
  const _Cancelled();
}

/// Runs `endJob` and reports its progress until it settles.
///
/// A runner that announced `spoolProgress` answers `jobProgress` with
/// `{sent, sheets}` while its spool runs off the UI thread; others are only
/// reported once, with an unknown count. On cancellation this asks the runner
/// to abandon the job (`cancelJob`) and gives it [cancelGrace] to settle.
Future<bool?> _spool(
  MethodChannel channel, {
  required Future<void> Function() cancelJob,
  required int sheets,
  required bool reportsProgress,
  required void Function(PrintSpoolProgress progress)? onSending,
  required PrintJobCancellation? cancellation,
  required Duration pollInterval,
  required Duration stallAfter,
  required Duration cancelGrace,
}) async {
  onSending?.call(
      PrintSpoolProgress(total: sheets, sent: reportsProgress ? 0 : null));
  final job = channel.invokeMethod<bool>('endJob');
  var settled = false;
  final done = job.then<void>((_) => settled = true,
      onError: (Object _) => settled = true);
  final stop = cancellation == null
      ? done
      : Future.any([done, cancellation.whenCancelled]);
  var polling = reportsProgress && onSending != null;
  var last = PrintSpoolProgress(total: sheets, sent: polling ? 0 : null);
  final idle = Stopwatch()..start();
  String? lastStage;
  bool stopped() => settled || (cancellation?.isCancelled ?? false);
  while (!stopped()) {
    await _firstOf([stop], polling ? pollInterval : null);
    if (stopped() || !polling) break;
    // A status request is optional. Even a runner that never answers it
    // must let both endJob and Cancel through. Keep at most one in flight.
    Object? reply;
    final poll = channel
        .invokeMethod<Object?>('jobProgress')
        .then<void>((value) => reply = value, onError: (Object _) {});
    await _firstOf([stop, poll], stallAfter);
    if (stopped()) break;
    if (reply is! Map) {
      polling = false;
      if (idle.elapsed >= stallAfter && !last.stalled) {
        onSending?.call(PrintSpoolProgress(
            total: last.total, sent: last.sent, stalled: true));
      }
      continue;
    }
    final status = (reply as Map).cast<String, dynamic>();
    final sent = (status['sent'] as num?)?.toInt() ?? last.sent ?? 0;
    final stage = status['stage'] as String?;
    if (sent != last.sent || stage != lastStage) idle.reset();
    lastStage = stage;
    final next = PrintSpoolProgress(
      total: (status['sheets'] as num?)?.toInt() ?? sheets,
      sent: sent,
      stalled: idle.elapsed >= stallAfter,
    );
    if (next != last) onSending?.call(next);
    last = next;
  }
  if (!settled && (cancellation?.isCancelled ?? false)) {
    unawaited(cancelJob());
    await _firstOf([done], cancelGrace);
    if (!settled) {
      throw PlatformException(
        code: printNotRespondingCode,
        message: 'the printer driver did not stop after the job was '
            'cancelled; it may still be in the print queue',
      );
    }
  }
  return job;
}

/// Completes when the first of [futures] does, or after [timeout] when
/// given, without leaving a timer behind.
Future<void> _firstOf(List<Future<void>> futures, Duration? timeout) {
  final timedOut = Completer<void>();
  final timer = timeout == null ? null : Timer(timeout, timedOut.complete);
  return Future.any<void>([...futures, timedOut.future])
      .whenComplete(() => timer?.cancel());
}

PrintDialogResult _resultOf(bool? printed) => printed == false
    ? PrintDialogResult.cancelled
    : PrintDialogResult.handedToSystem;

/// Encoded sheets kept for later copies. A collated job of a long document
/// re-encodes rather than holding every sheet until its next copy.
const _maxCachedSheetBytes = 64 << 20;

/// Identifies a composed sheet by what it draws. Copies are distinct page
/// objects (each has its own /Parent entry) that share their other entries,
/// including the indirect /Contents reference.
String _sheetKey(PdfPage page) => [
      for (final entry in page.dict.entries.entries)
        if (entry.key != 'Parent') '/${entry.key} ${entry.value}'
    ].join(' ');

/// Target raster resolution from the runner's [info], clamped so an exotic
/// printer can't blow up memory. Defaults to 200 dpi when unspecified.
int _resolveDpi(Map<String, dynamic>? info) {
  final raw = (info?['dpi'] as num?)?.toInt() ?? 200;
  if (raw < 72) return 72;
  if (raw > 300) return 300;
  return raw;
}
