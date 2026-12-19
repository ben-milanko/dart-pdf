import 'package:material_ui/material_ui.dart';
import 'package:pdf_document/pdf_document.dart';

import 'design/editor_presenter.dart';
import 'l10n/pdf_l10n.dart';
import 'page_content_bounds.dart';

/// Previews whether visible content can be cropped and requires confirmation
/// before returning any PDF-space boxes to modify.
Future<Map<int, PdfRect>?> showPdfCropToContentDialog(
  BuildContext context, {
  required PdfDocument document,
  required List<int> indices,
}) =>
    pdfPresentDialog<Map<int, PdfRect>>(
      context,
      builder: (_) => _CropToContentDialog(document, indices),
    );

class _CropToContentDialog extends StatefulWidget {
  const _CropToContentDialog(this.document, this.indices);

  final PdfDocument document;
  final List<int> indices;

  @override
  State<_CropToContentDialog> createState() => _CropToContentDialogState();
}

class _CropToContentDialogState extends State<_CropToContentDialog> {
  Map<int, PdfRect>? _bounds;
  var _scanned = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scan();
    });
  }

  Future<void> _scan() async {
    final bounds = <int, PdfRect>{};
    for (final index in widget.indices) {
      PdfRect? result;
      try {
        result = await detectPdfPageContentBounds(widget.document.page(index));
      } catch (_) {
        // A page that fails to render or read back is left uncropped, rather
        // than leaving the dialog scanning forever.
        result = null;
      }
      if (!mounted) return;
      if (result != null) bounds[index] = result;
      setState(() => _scanned++);
    }
    if (mounted) setState(() => _bounds = bounds);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = pdfL10n(context);
    final bounds = _bounds;
    return AlertDialog(
      key: const ValueKey('pdf-page-crop-dialog'),
      title: Text(l10n.pageCropToContent),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (bounds == null) ...[
            Text(l10n.pageCropScanning),
            const SizedBox(height: 12),
            LinearProgressIndicator(
              value: widget.indices.isEmpty
                  ? null
                  : _scanned / widget.indices.length,
            ),
          ] else if (bounds.isEmpty)
            Text(l10n.pageCropNothing)
          else ...[
            Text(l10n.pageCropExplanation),
            const SizedBox(height: 8),
            Text('${bounds.length} / ${widget.indices.length}'),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('pdf-page-crop-confirm'),
          onPressed: bounds == null || bounds.isEmpty
              ? null
              : () => Navigator.of(context)
                  .pop(Map<int, PdfRect>.unmodifiable(bounds)),
          child: Text(l10n.tbCropApply),
        ),
      ],
    );
  }
}
