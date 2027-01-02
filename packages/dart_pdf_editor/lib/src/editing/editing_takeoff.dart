import 'package:material_ui/material_ui.dart';
import 'package:pdf_document/pdf_document.dart';

import '../design/pdf_icon.dart';
import '../l10n/pdf_l10n.dart';
import 'annotation_presentation.dart';
import 'editing_controller.dart';

/// A compact takeoff register: the per-tool running totals over the live
/// document, one row per measurement group (bucketed by /Takeoff label),
/// with its kind, item count, and accumulated real-world total.
///
/// Pure read-side: it listens to the [controller] and rebuilds
/// [PdfTakeoffSummary] on every revision (cheap - one annotation walk), so
/// it always mirrors the current document, including after undo/redo. Drop
/// it beside the viewer or in a bottom sheet:
///
/// ```dart
/// PdfTakeoffPanel(controller: editing)
/// ```
class PdfTakeoffPanel extends StatelessWidget {
  const PdfTakeoffPanel({super.key, required this.controller, this.title});

  final PdfEditingController controller;

  /// Optional header text; defaults to "Takeoff".
  final String? title;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final summary = controller.takeoffSummary;
        final groups = summary.groups;
        // Each group already carries the unit of its measurements.
        final lengths = <String, double>{};
        final areas = <String, double>{};
        for (final g in groups) {
          final totals = switch (g.kind) {
            PdfMeasurementKind.distance ||
            PdfMeasurementKind.arc ||
            PdfMeasurementKind.perimeter =>
              lengths,
            PdfMeasurementKind.area || PdfMeasurementKind.areaCutout => areas,
            _ => null,
          };
          if (totals != null) totals[g.unit] = (totals[g.unit] ?? 0) + g.total;
        }
        final theme = Theme.of(context);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Row(
                children: [
                  Text(title ?? pdfL10n(context).takeoffTitle,
                      style: theme.textTheme.titleMedium),
                  const Spacer(),
                  if (groups.isNotEmpty)
                    Text(pdfL10n(context).takeoffGroupCount(groups.length),
                        style: theme.textTheme.bodySmall),
                ],
              ),
            ),
            if (groups.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                child: Text(pdfL10n(context).takeoffEmpty),
              )
            else
              ListView.separated(
                key: const ValueKey('pdf-takeoff-list'),
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: groups.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, i) {
                  final g = groups[i];
                  return ListTile(
                    dense: true,
                    leading: PdfIcon(pdfMeasurementKindIcon(g.kind), size: 20),
                    title: Text(g.label),
                    subtitle: Text(pdfMeasurementKindLabel(context, g.kind)),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(g.formattedTotal(g.measure),
                            style: theme.textTheme.titleSmall),
                        Text(pdfL10n(context).takeoffItemCount(g.count),
                            style: theme.textTheme.bodySmall),
                      ],
                    ),
                  );
                },
              ),
            if (groups.isNotEmpty) const Divider(height: 1),
            if (groups.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Wrap(
                  spacing: 16,
                  runSpacing: 4,
                  children: [
                    if (summary.totalCount > 0)
                      _Chip(
                          label: pdfL10n(context).takeoffCount,
                          value: '${summary.totalCount}'),
                    for (final total in lengths.entries)
                      if (total.value > 0)
                        _Chip(
                            label: pdfL10n(context).takeoffLength,
                            value:
                                '${total.value.toStringAsFixed(1)} ${total.key}'
                                    .trim()),
                    for (final total in areas.entries)
                      if (total.value > 0)
                        _Chip(
                            label: pdfL10n(context).takeoffArea,
                            value:
                                '${total.value.toStringAsFixed(1)} ${total.key}'
                                    .trim()),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.textTheme.bodySmall),
        Text(value, style: theme.textTheme.titleMedium),
      ],
    );
  }
}
