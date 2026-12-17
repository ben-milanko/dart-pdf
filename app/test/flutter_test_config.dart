import 'dart:async';

import 'package:dart_pdf_editor_app/tiled_pdf_export.dart';
import 'package:dart_pdf_printing/dart_pdf_printing.dart';

/// Keeps the print and tiled-export previews' page renders on the test
/// isolate: a background render worker never completes under the
/// widget-test binding's fake clock, so a preview's progress would keep
/// `pumpAndSettle` from settling.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  PrintPreviewDialog.debugRenderWorkerEnabled = false;
  TiledPdfPreview.debugRenderWorkerEnabled = false;
  await testMain();
}
