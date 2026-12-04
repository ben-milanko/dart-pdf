/// Reduce PDF file size in a Flutter app.
///
/// * [showPdfOptimizerDialog] - the ready-made **Reduce file size** dialog:
///   presets, advanced options, a per-step savings report, save-a-copy.
/// * [optimizePdfInBackground] / [PdfCompressionTask] - the same optimiser
///   without UI, on a background isolate (native) or Web Worker (web),
///   cancellable.
/// * [PdfCompressor.optimize] - the synchronous pure-Dart engine (re-exported
///   from `package:pdf_document`), for servers, CLIs and tests.
///
/// Register [DartPdfOptimizerLocalizations.delegate] for translated strings.
library;

export 'package:dart_pdf_editor/compression_worker.dart'
    show PdfCompressionCancelledException, PdfCompressionTask;
export 'package:pdf_document/pdf_document.dart'
    show
        PdfCompressionKind,
        PdfCompressionOptions,
        PdfCompressionPreset,
        PdfCompressionResult,
        PdfCompressionStep,
        PdfCompressor;

export 'l10n/dart_pdf_optimizer_localizations.dart';
export 'src/optimizer_dialog.dart'
    show
        PdfOptimizerRunner,
        PdfOptimizerSaveCopy,
        PdfOptimizerSaveOutcome,
        optimizePdfInBackground,
        optimizedPdfFileName,
        showPdfOptimizerDialog;
