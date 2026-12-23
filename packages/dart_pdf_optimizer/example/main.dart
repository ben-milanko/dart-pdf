import 'dart:typed_data';

import 'package:dart_pdf_optimizer/dart_pdf_optimizer.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf_document/pdf_document.dart';

void main() => runApp(const OptimizerExample());

class OptimizerExample extends StatelessWidget {
  const OptimizerExample({super.key});

  @override
  Widget build(BuildContext context) => const MaterialApp(
        localizationsDelegates:
            DartPdfOptimizerLocalizations.localizationsDelegates,
        supportedLocales: DartPdfOptimizerLocalizations.supportedLocales,
        home: _HomeScreen(),
      );
}

class _HomeScreen extends StatefulWidget {
  const _HomeScreen();

  @override
  State<_HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<_HomeScreen> {
  final Uint8List _pdf = samplePdf();
  String _status = 'No copy saved yet.';

  /// The ready-made dialog. It hands the smaller copy to [saveCopy]; the
  /// original bytes are never changed.
  Future<void> _reduceFileSize() => showPdfOptimizerDialog(
        context,
        bytes: _pdf,
        title: 'Report.pdf',
        initialPreset: PdfCompressionPreset.ebook,
        saveCopy: (context, bytes, suggestedName) async {
          // Write the file here: a save picker, a download, a share sheet.
          setState(() => _status = '$suggestedName: ${bytes.length} bytes');
          return const PdfOptimizerSaveOutcome.saved();
        },
      );

  /// The same optimiser without any UI. On the web it needs the render-worker
  /// script; see "Web" in the README.
  Future<void> _optimizeInBackground() async {
    String status;
    try {
      final result = await optimizePdfInBackground(
          _pdf, PdfCompressionPreset.lossless.options);
      status = '${result.bytesBefore} -> ${result.bytesAfter} bytes';
    } on Object catch (error) {
      status = 'Could not optimize: $error';
    }
    if (mounted) setState(() => _status = status);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Reduce file size')),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              Text(_status),
              FilledButton(
                onPressed: _reduceFileSize,
                child: const Text('Reduce file size…'),
              ),
              TextButton(
                onPressed: _optimizeInBackground,
                child: const Text('Optimize without the dialog'),
              ),
            ],
          ),
        ),
      );
}

/// A one-page PDF to work on; a real app would open a file.
Uint8List samplePdf() {
  final editor = PdfEditor(PdfDocument.open(PdfBlankDocument.create()));
  editor.stampPage(0, (page) {
    page.text('Quarterly report', x: 72, y: 720, size: 24);
    page.text('Choose Reduce file size to save a smaller copy.',
        x: 72, y: 688, size: 12);
  });
  return editor.save();
}
