import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/print_l10n.dart';
import 'print_job.dart';

/// Modal dialog shown while a desktop print job prepares its pages and sends
/// them to the printer, tracking "page X of Y".
///
/// The print path renders every page up front, then the native backend
/// replays every sheet onto the printer; both are slow for large documents,
/// so the editor surfaces this rather than appearing frozen.
/// [progress] carries `(rendered, total)`, or null before the first page.
/// [spool] carries the hand-off once it starts; while it is non-null the
/// dialog shows the sending stage instead of the rendering one.
/// [onCancel] adds a Cancel button; once pressed the dialog says it is
/// cancelling until the caller closes it.
class PrintProgressDialog extends StatefulWidget {
  const PrintProgressDialog({
    super.key,
    required this.progress,
    this.spool,
    this.onCancel,
  });

  /// The current `(rendered, total)` page counts, or null before rendering.
  final ValueListenable<(int, int)?> progress;

  /// The native hand-off, or null while pages are still being prepared.
  final ValueListenable<PrintSpoolProgress?>? spool;

  /// Stops the job. Null hides the Cancel button.
  final VoidCallback? onCancel;

  @override
  State<PrintProgressDialog> createState() => _PrintProgressDialogState();
}

class _PrintProgressDialogState extends State<PrintProgressDialog> {
  bool _cancelling = false;

  @override
  Widget build(BuildContext context) {
    final l10n = printL10n(context);
    final onCancel = widget.onCancel;
    return AlertDialog(
      title: Text(l10n.printDlgTitle),
      content: ListenableBuilder(
        listenable: Listenable.merge([widget.progress, widget.spool]),
        builder: (context, _) {
          final spool = widget.spool?.value;
          final String line;
          final double? fraction;
          if (_cancelling) {
            line = l10n.printDlgCancelling;
            fraction = null;
          } else if (spool != null) {
            final sent = spool.sent;
            if (sent == null || spool.total <= 0) {
              line = l10n.printDlgSendingUnknown;
              fraction = null;
            } else {
              final current = sent < spool.total ? sent + 1 : spool.total;
              line = l10n.printDlgSending(current, spool.total);
              fraction = sent / spool.total;
            }
          } else {
            final value = widget.progress.value;
            final rendered = value?.$1 ?? 0;
            final total = value?.$2 ?? 0;
            // The callback counts completed sheets. Name the one in flight
            // while the bar continues to measure completed work.
            final current = rendered < total ? rendered + 1 : total;
            line = total > 0
                ? l10n.printDlgRendering(current, total)
                : l10n.printDlgPreparing;
            fraction = total > 0 ? rendered / total : null;
          }
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(line),
              const SizedBox(height: 16),
              LinearProgressIndicator(
                  key: const ValueKey('print-progress-bar'), value: fraction),
              if (spool != null && spool.stalled && !_cancelling) ...[
                const SizedBox(height: 16),
                Text(
                  l10n.printDlgNotResponding,
                  key: const ValueKey('print-progress-not-responding'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          );
        },
      ),
      actions: [
        if (onCancel != null)
          TextButton(
            key: const ValueKey('print-progress-cancel'),
            onPressed: _cancelling
                ? null
                : () {
                    setState(() => _cancelling = true);
                    onCancel();
                  },
            child: Text(l10n.cancel),
          ),
      ],
    );
  }
}
