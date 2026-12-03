import 'package:material_ui/material_ui.dart';
import 'package:pdf_document/pdf_document.dart';

import 'design/editor_presenter.dart';
import 'dialog.dart';
import 'l10n/pdf_l10n.dart';

/// What [showPdfPageArrangeDialog] resolves to: the arrangement picked and
/// the zero-based pages (ascending) it applies to. Feed it to
/// [PdfEditingController.arrangePages].
typedef PdfPageArrangeRequest = ({
  PdfPageArrangement arrangement,
  List<int> pages,
});

/// Asks how to reorder pages - reverse them, interleave their two halves
/// (optionally with the second half reversed, for a double-sided scan) or
/// separate odd from even - previewing the resulting page numbers as the
/// choice changes. Resolves to null when cancelled.
///
/// With two or more [selectedPages] the dialog offers to arrange just those
/// (the default) or the whole [pageCount]-page document; otherwise it
/// arranges every page.
Future<PdfPageArrangeRequest?> showPdfPageArrangeDialog(
  BuildContext context, {
  required int pageCount,
  List<int> selectedPages = const [],
}) =>
    pdfPresentDialog<PdfPageArrangeRequest>(
      context,
      builder: (context) => _PdfPageArrangeDialog(
        pageCount: pageCount,
        selectedPages: ({...selectedPages}.toList()..sort())
            .where((i) => i >= 0 && i < pageCount)
            .toList(),
      ),
    );

/// How many page numbers the preview spells out before eliding the rest.
const _previewLimit = 16;

class _PdfPageArrangeDialog extends StatefulWidget {
  const _PdfPageArrangeDialog({
    required this.pageCount,
    required this.selectedPages,
  });

  final int pageCount;
  final List<int> selectedPages;

  @override
  State<_PdfPageArrangeDialog> createState() => _PdfPageArrangeDialogState();
}

class _PdfPageArrangeDialogState extends State<_PdfPageArrangeDialog> {
  late final bool _canScopeSelection = widget.selectedPages.length >= 2;
  late bool _selectionOnly = _canScopeSelection;
  var _arrangement = PdfPageArrangement.reverse;

  List<int> get _pages => _selectionOnly
      ? widget.selectedPages
      : [for (var i = 0; i < widget.pageCount; i++) i];

  bool get _changes => _arrangement.changes(_pages.length);

  void _submit() {
    if (!_changes) return;
    Navigator.of(context).pop((arrangement: _arrangement, pages: _pages));
  }

  /// The one-based page numbers in their new order, elided past
  /// [_previewLimit] - the arranged slots only, which is the whole story for
  /// a scattered selection as much as for the whole document.
  String _preview() {
    final numbers = [
      for (final i in _arrangement.sequence(_pages)) '${i + 1}',
    ];
    if (numbers.length <= _previewLimit) return numbers.join(', ');
    return '${numbers.take(_previewLimit - 2).join(', ')}, … , '
        '${numbers.last}';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = pdfL10n(context);
    final theme = Theme.of(context);
    (String, String) describe(PdfPageArrangement a) => switch (a) {
          PdfPageArrangement.reverse => (
              l10n.pageArrangeReverse,
              l10n.pageArrangeReverseHint
            ),
          PdfPageArrangement.interleave => (
              l10n.pageArrangeInterleave,
              l10n.pageArrangeInterleaveHint
            ),
          PdfPageArrangement.interleaveReversed => (
              l10n.pageArrangeInterleaveReversed,
              l10n.pageArrangeInterleaveReversedHint
            ),
          PdfPageArrangement.separate => (
              l10n.pageArrangeSeparate,
              l10n.pageArrangeSeparateHint
            ),
        };

    return AlertDialog(
      key: const ValueKey('pdf-page-arrange-dialog'),
      title: Text(l10n.pageArrangeTitle),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_canScopeSelection) ...[
                SegmentedButton<bool>(
                  key: const ValueKey('pdf-page-arrange-scope'),
                  segments: [
                    ButtonSegment(
                      value: true,
                      label: Text(l10n
                          .pageArrangeSelected(widget.selectedPages.length)),
                    ),
                    ButtonSegment(
                      value: false,
                      label: Text(l10n.pageArrangeAll),
                    ),
                  ],
                  selected: {_selectionOnly},
                  onSelectionChanged: (value) =>
                      setState(() => _selectionOnly = value.single),
                ),
                const SizedBox(height: 8),
              ],
              RadioGroup<PdfPageArrangement>(
                groupValue: _arrangement,
                onChanged: (a) {
                  if (a != null) setState(() => _arrangement = a);
                },
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final a in PdfPageArrangement.values)
                      RadioListTile<PdfPageArrangement>(
                        key: ValueKey('pdf-page-arrange-${a.name}'),
                        value: a,
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(describe(a).$1),
                        subtitle: Text(describe(a).$2),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Text(
                _changes
                    ? l10n.pageArrangePreview(_preview())
                    : l10n.pageArrangeUnchanged,
                key: const ValueKey('pdf-page-arrange-preview'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: _changes ? null : theme.colorScheme.error,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('pdf-page-arrange-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        PdfDialogSubmit.action(
          onSubmit: _submit,
          child: FilledButton(
            key: const ValueKey('pdf-page-arrange-confirm'),
            onPressed: _changes ? _submit : null,
            child: Text(l10n.pageArrangeConfirm),
          ),
        ),
      ],
    );
  }
}
