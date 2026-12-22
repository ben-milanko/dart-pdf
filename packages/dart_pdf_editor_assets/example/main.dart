import 'dart:typed_data';

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:dart_pdf_editor_assets/dart_pdf_editor_assets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf_document/pdf_document.dart';

void main() {
  // One call, before the first viewer: the font menu gains the bundled faces,
  // and the web build renders on a worker. Pass `fonts: false` or
  // `webWorker: false` to register only the other half.
  registerBundledEditorAssets();
  runApp(const AssetsExample());
}

class AssetsExample extends StatelessWidget {
  const AssetsExample({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        localizationsDelegates:
            DartPdfEditorLocalizations.localizationsDelegates,
        supportedLocales: DartPdfEditorLocalizations.supportedLocales,
        // This page names Helvetica without embedding it, so it is drawn with
        // the bundled TeX Gyre Heros, which has the same letter widths.
        home:
            Scaffold(body: SafeArea(child: PdfEditorView(bytes: samplePdf()))),
      );
}

/// A one-page PDF to work on; a real app would open a file.
Uint8List samplePdf() {
  final editor = PdfEditor(PdfDocument.open(PdfBlankDocument.create()));
  editor.stampPage(0, (page) {
    page.text('Bundled fonts', x: 72, y: 720, size: 24);
    page.text('Add a text box, then open its font menu.',
        x: 72, y: 688, size: 12);
  });
  return editor.save();
}
