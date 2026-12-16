import 'dart:async';

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:pdf_ocr_ondevice/pdf_ocr_ondevice.dart';

import 'devtools.dart';
import 'l10n/app_l10n.dart';
import 'l10n/app_localizations.dart';
import 'ocr_jobs.dart';
import 'ocr_job_store.dart';
import 'ocr_job_runner.dart';
import 'ocr_lifecycle.dart';
import 'ocr_status.dart';

export 'ocr_status.dart';

// Only these fixed names can reach the diagnostic log. A marker is local
// to the saved job and goes away with its other files on acknowledgement.
enum _OcrStage { processing, openingResult, applyingText }

/// Drives the app's on-device OCR flow: download the model (once, behind a
/// quick confirm), then run it over every page of a document - in the
/// open app, so the user keeps interacting with the PDF while a long
/// (hundreds of pages) job runs. Completed pages are saved for resuming after
/// the app closes or pauses. Progress is published on [status] for an
/// app-bar indicator; [cancel] stops it.
///
/// All of the heavy work lives in [pdf_ocr_ondevice]; this is just the app's
/// orchestration - model gating, the download prompt, progress reporting, and
/// turning failures into a toast.
class OnDeviceOcr {
  OnDeviceOcr({OcrJobs? jobs, NativeOcrJobRunner? runJob})
      : _jobs = jobs ?? OcrJobs(openOcrJobStorage()),
        _runJob = runJob ?? executeNativeOcrJob;

  final PdfOcrModelManager _manager = PdfOcrModelManager();
  final PdfOcrModel _model = PdfOcrModels.ppOcrV5Mobile;

  /// The current job's progress, or null when nothing is running. The app bar
  /// listens to this to show a progress chip with a cancel button.
  final ValueNotifier<OcrJobStatus?> status = ValueNotifier(null);

  /// The running (or about-to-run) job's stop signal; see [cancel].
  OcrCancellation? _cancellation;
  bool _disposed = false;
  String? _jobId;
  bool _recovering = false;
  final OcrJobs _jobs;
  final NativeOcrJobRunner _runJob;
  late final OcrResultDelivery _delivery = OcrResultDelivery(_jobs);

  void _status(OcrJobStatus? value) {
    if (!_disposed) status.value = value;
  }

  Future<void> acknowledgeResult(Uint8List result) async {
    await _delivery.acknowledge(result);
  }

  Future<void> recover(
    BuildContext context, {
    required void Function(String) onToast,
    required void Function(Uint8List, String) onComplete,
    bool Function()? automaticEnabled,
  }) async {
    if (isBusy || _disposed || _recovering || ocrShouldPause) return;
    _recovering = true;
    try {
      for (final job in await _jobs.list()) {
        if (_disposed || !context.mounted) return;
        if (job.state == OcrJobState.cancelled ||
            await _jobs.isCancelled(job.id)) {
          await _jobs.delete(job.id);
          continue;
        }
        if (job.state == OcrJobState.failed) continue;
        // Turning automatic OCR off also pauses its saved jobs. Keep their
        // checkpoints so re-enabling it can resume without repeating pages.
        // Completed results and explicitly requested OCR remain recoverable.
        if (job.automatic &&
            job.state != OcrJobState.complete &&
            !(automaticEnabled?.call() ?? true)) {
          continue;
        }
        if (_disposed || !context.mounted) return;
        await _runSaved(job,
            cancellation: _cancellation = OcrCancellation(),
            onToast: onToast,
            onComplete: (bytes) => onComplete(bytes, job.title),
            l10n: appL10n(context));
      }
    } on MissingPluginException {
      // Hosts without the app storage plugin have no persisted jobs.
    } catch (e) {
      if (!_disposed && context.mounted) {
        onToast(appL10n(context).ocrFailed(e.toString()));
      }
    } finally {
      _jobId = null;
      _status(null);
      _recovering = false;
    }
  }

  // Record the boundary between processing and showing results before
  // entering either path (#1369). Read only under the relevant job or
  // delivery lease, so a second window cannot mistake live work for a retry.
  // No extra writes per page: the existing manifest carries phase and cursor.
  Future<void> _markStage(OcrSavedJob job, _OcrStage? stage) async {
    if (defaultTargetPlatform != TargetPlatform.windows) return;
    final key = '${job.id}_stage';
    try {
      if (stage == null) {
        await _jobs.storage.remove(key);
        return;
      }
      final previous = await _jobs.storage.read(key);
      if (previous != null) {
        final name = String.fromCharCodes(previous);
        final interrupted =
            _OcrStage.values.where((value) => value.name == name).firstOrNull;
        if (interrupted != null) {
          AppDevTools.instance.addLog('Resuming interrupted Windows OCR at '
              '${interrupted.name} (${job.workPhase.name}, '
              '${job.nextPage}/${job.pageCount} pages saved)');
        }
      }
      await _jobs.storage.write(key, Uint8List.fromList(stage.name.codeUnits));
    } catch (_) {
      // Diagnostics are best effort. Job and result storage errors still
      // propagate through the normal recovery path.
    }
  }

  Future<void> _runSaved(
    OcrSavedJob job, {
    required OcrCancellation cancellation,
    required void Function(String) onToast,
    required AppLocalizations l10n,
    void Function(Uint8List)? onComplete,
    void Function(Map<int, List<PdfOcrSpan>>)? onRecognized,
  }) async {
    _jobId = job.id;
    void progress(OcrSavedJob j) {
      if (cancellation.isCancelled) return;
      _status(OcrJobStatus(
        phase: j.workPhase,
        title: j.title,
        page: (j.nextPage + 1).clamp(1, j.pageCount),
        pageCount: j.pageCount,
      ));
    }

    _status(OcrJobStatus(phase: OcrPhase.preparing, title: job.title));
    if (job.state != OcrJobState.complete) {
      final lease = await _jobs.storage.claim(job.id);
      if (lease == null) return;
      try {
        // Re-read only after ownership: another window may have finished or
        // adopted the job since this observer listed it.
        final current = await _jobs.read(job.id);
        if (current == null) return;
        job = current;
        if (job.state != OcrJobState.complete &&
            job.state != OcrJobState.cancelled) {
          await _markStage(job, _OcrStage.processing);
          try {
            await _runJob(_jobs, job,
                onProgress: progress,
                shouldPause: () => _disposed || ocrShouldPause,
                cancellation: cancellation);
          } finally {
            // A normal pause, failure or cancellation is not an interruption.
            await _markStage(job, null);
          }
        }
      } finally {
        await lease.release();
      }
    }
    if (_disposed) return;
    if (job.state == OcrJobState.complete) {
      if (onRecognized != null) {
        // Use the same delivery lease as a recovered copy. Opening the
        // result in another window must not race a live apply.
        final lease = await _jobs.storage.claim('${job.id}_delivery');
        if (lease == null) return;
        try {
          if ((await _jobs.read(job.id))?.state != OcrJobState.complete) return;
          final recognized = await _jobs.recognized(job);
          await _markStage(job, _OcrStage.applyingText);
          if (_disposed) return;
          onRecognized(recognized);
          // An interrupted live apply still recovers as a copy.
          await _jobs.delete(job.id);
        } finally {
          await lease.release();
        }
      } else {
        final result = await _delivery.take(job);
        if (result == null) return;
        final spans = (await _jobs.recognized(job))
            .values
            .fold<int>(0, (n, s) => n + s.length);
        // Keep this marker until the host acknowledges the replacement
        // snapshot. The callback starts opening the result asynchronously.
        await _markStage(job, _OcrStage.openingResult);
        if (_disposed) return;
        onComplete?.call(result);
        onToast(l10n.ocrResult(spans));
      }
    } else if (job.state == OcrJobState.cancelled) {
      await _jobs.delete(job.id);
      onToast(l10n.ocrCancelled);
    } else if (job.state == OcrJobState.failed) {
      onToast(l10n.ocrFailed(job.error ?? 'OCR worker stopped'));
    }
    _jobId = null;
    _status(null);
  }

  /// Set when the user turns down the model download for an automatic run:
  /// later scans this session don't ask again (the Settings switch or the
  /// OCR menu item still can).
  bool _autoDeclined = false;

  /// Whether on-device OCR can run on this platform at all.
  static bool get isSupported => PdfOcrModelManager.isSupported;

  /// Whether a job is in flight (only one runs at a time).
  bool get isBusy => status.value != null || _recovering;

  void dispose() {
    _disposed = true;
    _delivery.dispose();
    _manager.close();
    status.dispose();
  }

  /// Stops the running job now: the model download, the page in flight and
  /// the worker's inference all stop, and no result is produced. Pages already
  /// recognized are discarded with the job.
  void cancel() {
    if (!isBusy) return;
    final cancellation = _cancellation;
    final id = _jobId;
    if (id == null) {
      cancellation?.cancel();
      return;
    }
    // Durable first, so a cancelled job the app is killed in the middle of
    // discarding never resumes - and so the marker can't land after the job's
    // files are deleted and be left behind.
    unawaited(_jobs
        .cancel(id)
        .catchError((Object _) {})
        .whenComplete(() => cancellation?.cancel()));
  }

  /// Starts a resumable OCR job over [bytes] in the open app and returns once it
  /// finishes (so the caller can `unawaited` it). On success [onComplete] is
  /// handed the OCR'd PDF - or, when [onRecognized] is given instead, the
  /// recognized spans by page index, for the caller to lay onto its live
  /// session (and toast about) itself. Cancellation and failures are reported
  /// through [onToast] and leave both uncalled. A one-time confirm-download
  /// dialog may show first (hence [context]); after that nothing blocks the UI.
  ///
  /// An [automatic] job (a scan was just opened) stays quiet where a user's
  /// request would explain itself: it doesn't toast when another job is
  /// running, only recognizes pages that look scanned, and once its download
  /// prompt is declined it doesn't ask again this session.
  Future<void> start(
    BuildContext context, {
    required Uint8List bytes,
    required String title,
    required void Function(String message) onToast,
    void Function(Uint8List result)? onComplete,
    void Function(Map<int, List<PdfOcrSpan>> spans)? onRecognized,
    bool automatic = false,
  }) async {
    final l10n = appL10n(context);
    if (isBusy) {
      if (!automatic) onToast(l10n.ocrAlreadyRunning);
      return;
    }
    if (!isSupported) {
      if (!automatic) onToast(l10n.ocrNotAvailable);
      return;
    }
    final cancellation = _cancellation = OcrCancellation();
    _status(OcrJobStatus(phase: OcrPhase.preparing, title: title));

    // Make sure the model is present (download it on first use).
    try {
      if (!await _manager.isDownloaded(_model)) {
        if (automatic && _autoDeclined) {
          _status(null);
          return;
        }
        if (!context.mounted) {
          _status(null);
          return;
        }
        final approved = await _confirmDownload(context);
        if (approved != true) {
          if (automatic) _autoDeclined = true;
          _status(null);
          return;
        }
      }
    } catch (e) {
      _status(null);
      onToast(l10n.ocrDownloadFailed(e.toString()));
      return;
    }
    if (cancellation.isCancelled) {
      _status(null);
      onToast(l10n.ocrCancelled);
      return;
    }

    try {
      final job = await _jobs.create(bytes, title, automatic: automatic);
      await _runSaved(job,
          cancellation: cancellation,
          l10n: l10n,
          onToast: onToast,
          onComplete: onComplete,
          onRecognized: onRecognized);
    } catch (e) {
      if (!_disposed) onToast(l10n.ocrFailed(e.toString()));
    } finally {
      _jobId = null;
      _status(null);
    }
  }

  Future<bool?> _confirmDownload(BuildContext context) {
    final size = _model.approxSizeBytes;
    final sizeText = size == null
        ? ''
        : ' ${appL10n(context).ocrModelApproxSize((size / 1024 / 1024).round())}';
    return showPdfDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        key: const ValueKey('ocr-download-confirm'),
        title: Text(appL10n(context).ocrDownloadPromptTitle),
        content: Text(
          appL10n(context).ocrDownloadPromptBody(sizeText, _model.displayName),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(appL10n(context).cancel),
          ),
          PdfDialogSubmit.action(
              onSubmit: () => Navigator.of(context).pop(true),
              child: FilledButton(
                key: const ValueKey('ocr-download-confirm-ok'),
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(appL10n(context).ocrDownload),
              )),
        ],
      ),
    );
  }
}
