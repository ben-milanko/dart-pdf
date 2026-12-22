import 'dart:typed_data';

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:dart_pdf_editor_flutter_gpu/dart_pdf_editor_flutter_gpu.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf_document/pdf_document.dart';

/// Run with Flutter GPU switched on, for example:
///
///     flutter run -d macos --enable-impeller --enable-flutter-gpu
///
/// Without it (and on the web) every page uses the Canvas renderer instead.
void main() {
  // Labels each page with the route it took: green for GPU, amber for Canvas.
  pdfDebugShowGpuRasterRoutes.value = true;
  runApp(const GpuExample());
}

class GpuExample extends StatefulWidget {
  const GpuExample({super.key});

  @override
  State<GpuExample> createState() => _GpuExampleState();
}

class _GpuExampleState extends State<GpuExample> {
  // Keep one backend for the whole app: its textures are reused across pages
  // and zoom levels.
  final _backend = FlutterGpuTileRasterBackend();
  final Uint8List _pdf = samplePdf();

  @override
  Widget build(BuildContext context) => MaterialApp(
        localizationsDelegates:
            DartPdfEditorLocalizations.localizationsDelegates,
        supportedLocales: DartPdfEditorLocalizations.supportedLocales,
        // Zoom in: the detail tiles are what the GPU draws.
        home: Scaffold(
            body: SafeArea(
                child: PdfReader(bytes: _pdf, tileRasterBackend: _backend))),
      );
}

/// A one-page PDF to work on; a real app would open a file.
Uint8List samplePdf() {
  final editor = PdfEditor(PdfDocument.open(PdfBlankDocument.create()));
  editor.stampPage(0, (page) {
    page.text('GPU tiles', x: 72, y: 640, size: 24);
    page.text('Zoom in to see the detail tiles.', x: 72, y: 608, size: 12);
  });
  return editor.save();
}
