import 'dart:async';
import 'dart:typed_data';

import 'package:dart_pdf_editor/dart_pdf_editor.dart' show showPdfDialog;
import 'package:flutter/widgets.dart';
import 'package:pdf_document/pdf_document.dart';

import 'print_composer.dart';
import 'print_job.dart';
import 'print_preview_dialog.dart';
import 'print_progress_dialog.dart';
import 'print_printer.dart';
import 'print_result.dart';
import 'printing.dart';

/// Opens layout options and a preview, composes the confirmed sheets, then
/// prints to the selected Windows queue or opens the system print dialog. Dismissing the preview submits nothing.
///
/// [currentPage] and [selectedPages] are zero-based source page indices.
/// Two or more [selectedPages] (the thumbnail strip's selection) open the
/// preview on the Selected range.
/// [addFiles] optionally lets the host supply extra PDFs for this job; file
/// selection and password prompting remain under the host's control.
///
/// Commit pending inline text and ink before passing an editing session's
/// document. The preview captures a detached snapshot and never edits it.
/// Errors propagate so the host can show its own error UI.
///
/// Returns [PrintDialogResult.cancelled] when either the preview or the system
/// print dialog is dismissed; see [printPdfBytes].
Future<PrintDialogResult> printPdfWithPreview(
  BuildContext context, {
  required PdfDocument document,
  required String title,
  int currentPage = 0,
  List<int> selectedPages = const [],
  Future<List<PdfDocument>> Function()? addFiles,
}) async {
  final job = await showPrintPreviewDialog(
    context,
    document: document,
    title: title,
    currentPage: currentPage,
    selectedPages: selectedPages,
    addFiles: addFiles,
  );
  if (job == null || !context.mounted) return PrintDialogResult.cancelled;
  final bytes = preparePrintDocument(job.document, job.settings,
      twoSided: job.destination != null &&
          job.destination!.duplex != PrintDuplex.simplex);
  return printPdfWithProgress(context,
      bytes: bytes,
      title: title,
      useDocumentPageSize: true,
      destination: job.destination);
}

/// Prints a PDF with a progress dialog while desktop pages are prepared.
/// Whole-PDF backends skip this extra dialog. Short direct jobs show it
/// only if they take long enough that the user may want to cancel.
/// Set [useDocumentPageSize] for sheets produced by [preparePrintDocument].
/// Returns how the system print dialog ended; see [printPdfBytes].
///
/// The dialog's Cancel button stops the job and returns
/// [PrintDialogResult.cancelled]. A direct job ([destination] set) keeps the
/// dialog up until the backend has sent every sheet to the queue, with a
/// "Sending page n of N" stage and a not-responding notice when the driver
/// stops making progress, so a slow or stuck spool is visible and can be
/// abandoned (#1377). A job that goes through the system print dialog closes
/// it before that dialog opens.
Future<PrintDialogResult> printPdfWithProgress(
  BuildContext context, {
  required Uint8List bytes,
  required String title,
  bool useDocumentPageSize = false,
  PrintDestination? destination,
}) async {
  final progress = ValueNotifier<(int, int)?>(null);
  final spool = ValueNotifier<PrintSpoolProgress?>(null);
  final cancellation = PrintJobCancellation();
  final navigator = Navigator.of(context, rootNavigator: true);
  _ProgressRoute? progressRoute;
  Future<void>? dialogGone;
  var closed = false;
  void show() {
    if (closed || progressRoute != null) return;
    if (!context.mounted || !navigator.mounted) return;
    final route = _ProgressRoute();
    progressRoute = route;
    // showPdfDialog keeps the dialog in this view (no native-window
    // promotion) and carries the host's themes and editor scope.
    dialogGone = showPdfDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        route.attach(navigator, ModalRoute.of(dialogContext));
        return PopScope(
          canPop: false,
          child: PrintProgressDialog(
            progress: progress,
            spool: spool,
            onCancel: cancellation.cancel,
          ),
        );
      },
    );
  }

  void dismiss() {
    closed = true;
    final route = progressRoute;
    progressRoute = null;
    route?.close(navigator);
  }

  // A single slow sheet (even the first) must be cancellable too.
  final slowJob =
      destination == null ? null : Timer(const Duration(seconds: 2), show);
  try {
    return await printPdfBytes(
      bytes: bytes,
      title: title,
      useDocumentPageSize: useDocumentPageSize,
      destination: destination,
      cancellation: cancellation,
      onProgress: (rendered, total) {
        progress.value = (rendered, total);
        if (total > 2 && rendered < total) show();
      },
      onSending: (sending) {
        // The system print dialog opens next; don't sit behind it.
        if (destination == null) return dismiss();
        spool.value = sending;
        if (sending.total > 2) show();
      },
    );
  } finally {
    slowJob?.cancel();
    dismiss();
    void release() {
      progress.dispose();
      spool.dispose();
    }

    // A dialog shown just before the job ended may not have built yet; its
    // route is removed after that first frame, so release the notifiers it
    // listens to only once the route is gone.
    final gone = dialogGone;
    if (gone == null) {
      release();
    } else {
      unawaited(gone.whenComplete(release));
    }
  }
}

/// The progress dialog's route, learnt from inside its builder (showPdfDialog
/// does not hand the route back). Closing removes this exact route, even if
/// the host opened another route above it while native page preparation was
/// in flight; closing before the route first builds removes it as it does.
class _ProgressRoute {
  ModalRoute<Object?>? _route;
  bool _closed = false;

  void attach(NavigatorState navigator, ModalRoute<Object?>? route) {
    if (route == null || identical(route, _route)) return;
    _route = route;
    if (_closed) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _remove(navigator));
    }
  }

  void close(NavigatorState navigator) {
    _closed = true;
    _remove(navigator);
  }

  void _remove(NavigatorState navigator) {
    final route = _route;
    _route = null;
    if (route != null && navigator.mounted && route.isActive) {
      navigator.removeRoute(route);
    }
  }
}
