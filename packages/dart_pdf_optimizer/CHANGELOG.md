## Unreleased

- Add an example and shorten the package description.

## 0.1.1

- Allow hosts to enable scanned line art conversion when opening the optimizer dialog.

## 0.1.0

- Initial release, extracted from the DartPDF app's **Reduce file size** tool:
  `showPdfOptimizerDialog` (presets, advanced passes, per-step savings report,
  save-a-copy through a host callback, signature consent),
  `optimizePdfInBackground`, `optimizedPdfFileName`, and re-exports of
  `PdfCompressor`/`PdfCompressionOptions`/`PdfCompressionPreset`/
  `PdfCompressionResult` and the cancellable `PdfCompressionTask` worker.
- Localized into 21 languages via `DartPdfOptimizerLocalizations` (English
  fallback without the delegate).
- New **scanned line art** option (`convertScannedLineArt`, on in the Screen,
  eBook and Print presets): scanned drawings stored as one hairline vector
  stroke per pixel run are rebuilt as 1-bit image masks. When a lossless run
  finds one, the report offers a one-tap conversion.
