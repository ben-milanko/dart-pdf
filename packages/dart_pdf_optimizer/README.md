# dart_pdf_optimizer

Make PDFs smaller from a Flutter app. This is the **Reduce file size** tool
from the DartPDF app as a package: a ready-made dialog, a cancellable
background runner, and the pure-Dart optimiser underneath. It runs on Android,
iOS, macOS, Windows, Linux and the web, with no native code.

- **`showPdfOptimizerDialog`**: presets (Lossless, Screen, eBook, Print), an
  *Advanced* section with each pass as a switch, a progress state, a report
  of bytes saved per step, and a "Save copy…" action that calls your save
  flow. Closing or cancelling stops the work. The open document is never
  replaced; the result is always a copy.
- **`optimizePdfInBackground`** / **`PdfCompressionTask`**: the same
  optimiser without UI, on a dedicated isolate (native) or Web Worker (web).
  `PdfCompressionTask.cancel()` ends a job at once.
- **`PdfCompressor.optimize`**: the synchronous engine from
  `package:pdf_document`, for servers, CLIs and tests.

## What it does

The lossless defaults give the same pixels as the original:

- drop unreachable objects and incremental-save history
- pack objects into compressed object and xref streams
- re-deflate unfiltered and Flate streams
- remove unused page resources
- share identical images, fonts and ICC profiles
- subset embedded TrueType and CFF fonts

The opt-in passes trade exact pixels for size:

- **Image downsampling and JPEG re-encoding** (`targetDpi`, `jpegQuality`).
- **Scanned line art** (`convertScannedLineArt`). Some raster-to-vector scan
  products write a scanned drawing as one hairline stroke per run of black
  pixels, which can be hundreds of thousands of `m l S` strokes on one page.
  This pass finds those strokes on their pixel grid and redraws them as one
  1-bit image mask. A 1.7 MB single-page A3 drawing became 160 KB and draws
  about 2.5x faster. At the scan's own resolution the output matches the
  original exactly. Curves, strokes off the grid, and ordinary vector art
  stay vectors.

The Screen, eBook and Print presets turn both passes on. When a lossless run
finds a scanned drawing, the dialog says so and offers a one-tap **Convert
line art** re-run. Through the API, check
`PdfCompressionResult.unconvertedLineArtStrokes`.

Encrypted and partly loaded documents are refused. A signed document needs
`hasSignatures: true`, and the user must agree to invalidate its signatures.

## Use

```dart
import 'package:dart_pdf_optimizer/dart_pdf_optimizer.dart';

await showPdfOptimizerDialog(
  context,
  bytes: pdfBytes,
  title: 'Drawing.pdf',
  hasSignatures: false,
  saveCopy: (context, bytes, suggestedName) async {
    final saved = await mySaveFlow(bytes, suggestedName); // picker/download
    return saved
        ? const PdfOptimizerSaveOutcome.saved()
        : const PdfOptimizerSaveOutcome.cancelled();
  },
);
```

Without UI:

```dart
final result = await optimizePdfInBackground(
  pdfBytes,
  PdfCompressionPreset.ebook.options,
);
print('${result.bytesBefore} -> ${result.bytesAfter} bytes');
```

### Web

On the web, jobs run in a dedicated copy of the DartPDF render-worker script.
Bundle it the same way as for the viewer. Use `dart_pdf_editor_assets`
(`registerBundledEditorAssets`), or build it with
`dart run dart_pdf_editor:build_web_worker` and set
`pdfRenderWorkerScriptUrl`. If the worker cannot load, the error comes back
through the result. The work never falls back to the UI thread.

## Localization

The dialog's strings are translated into Arabic, Chinese (Simplified and
Traditional), Dutch, English (US, UK and Australian spelling), French, German,
Hindi, Indonesian, Italian, Japanese, Korean, Polish, Portuguese, Russian,
Spanish, Thai, Turkish, Ukrainian and Vietnamese. Add the delegate to use
them:

```dart
MaterialApp(
  localizationsDelegates: [
    DartPdfOptimizerLocalizations.delegate,
    // ...your other delegates
  ],
);
```

Without the delegate, the dialog uses English.
