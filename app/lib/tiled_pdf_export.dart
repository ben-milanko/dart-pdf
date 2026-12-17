import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:dart_pdf_printing/dart_pdf_printing.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'l10n/app_l10n.dart';

/// Plans the current plot without reading or rendering its content.
Future<PlotTileSettings?> showTiledPdfExportDialog(
  BuildContext context, {
  required PdfDocument document,
  required int pageIndex,
}) =>
    showPdfDialog<PlotTileSettings>(
      context: context,
      builder: (context) => _TiledPdfExportDialog(
        document: document,
        pageIndex: pageIndex,
      ),
    );

enum _Orientation { auto, portrait, landscape }

class _TiledPdfExportDialog extends StatefulWidget {
  const _TiledPdfExportDialog({
    required this.document,
    required this.pageIndex,
  });

  final PdfDocument document;
  final int pageIndex;

  @override
  State<_TiledPdfExportDialog> createState() => _TiledPdfExportDialogState();
}

class _TiledPdfExportDialogState extends State<_TiledPdfExportDialog> {
  static const _pointsPerMm = 72 / 25.4;
  PrintPaperSize _paper = PrintPaperSize.a3;
  _Orientation _orientation = _Orientation.auto;
  bool _fitSheets = false;
  String _scale = '100';
  String _sheets = '4';
  String _margin = '10';
  String _overlap = '10';

  double? _number(String value) =>
      double.tryParse(value.replaceAll(',', '.').trim());

  @override
  Widget build(BuildContext context) {
    final l = appL10n(context);
    final print = DartPdfPrintingLocalizations.of(context) ??
        lookupDartPdfPrintingLocalizations(const Locale('en'));
    final percent = NumberFormat.decimalPattern(
      Localizations.localeOf(context).toString(),
    )..maximumFractionDigits = 1;
    // A sheet budget overrides the scale, so only the active field counts.
    final scale = _fitSheets ? 100.0 : _number(_scale);
    final sheets = _fitSheets ? int.tryParse(_sheets.trim()) : null;
    final margin = _number(_margin);
    final overlap = _number(_overlap);
    final options = scale == null ||
            margin == null ||
            overlap == null ||
            (_fitSheets && sheets == null)
        ? null
        : PlotTileSettings(
            paperSize: _paper,
            landscape: switch (_orientation) {
              // The plan picks whichever orientation suits the plot.
              _Orientation.auto => null,
              _Orientation.portrait => false,
              _Orientation.landscape => true,
            },
            scale: scale / 100,
            sheets: sheets,
            margin: margin * _pointsPerMm,
            overlap: overlap * _pointsPerMm,
          );
    PlotTilePlan? plan;
    if (options != null) {
      try {
        plan = planPlotTiles(widget.document, widget.pageIndex, options);
      } on ArgumentError {
        // Invalid values cannot be exported; the user can correct the fields.
      }
    }
    void accept() => Navigator.of(context).pop(options);
    final submit = plan == null ? null : accept;
    Widget numberField(
      String key,
      String label,
      String value,
      ValueChanged<String> update, {
      bool decimal = true,
    }) =>
        TextFormField(
          key: ValueKey(key),
          initialValue: value,
          keyboardType: TextInputType.numberWithOptions(decimal: decimal),
          inputFormatters: [
            FilteringTextInputFormatter.allow(
                decimal ? RegExp(r'[0-9.,]') : RegExp('[0-9]')),
          ],
          contextMenuBuilder: pdfTextContextMenu,
          decoration: InputDecoration(labelText: label, isDense: true),
          onChanged: (value) => setState(() => update(value)),
        );

    return AlertDialog(
      key: const ValueKey('tiled-pdf-dialog'),
      title: Text(l.tiledPdfTitle),
      scrollable: true,
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l.editorPageNumber(widget.pageIndex + 1)),
            const SizedBox(height: 12),
            PdfDropdown<bool>(
              key: const ValueKey('tiled-pdf-size-mode'),
              value: _fitSheets,
              isExpanded: true,
              decoration: InputDecoration(labelText: l.tiledPdfSizeBy),
              items: [
                PdfDropdownItem(value: false, label: l.tiledPdfSizeByScale),
                PdfDropdownItem(value: true, label: l.tiledPdfSizeBySheets),
              ],
              onChanged: (value) => setState(() => _fitSheets = value),
            ),
            const SizedBox(height: 12),
            if (_fitSheets)
              numberField('tiled-pdf-sheets', l.tiledPdfSheetCount, _sheets,
                  (value) => _sheets = value, decimal: false)
            else
              numberField('tiled-pdf-scale', print.printOptionsScalePercent,
                  _scale, (value) => _scale = value),
            const SizedBox(height: 12),
            PdfDropdown<PrintPaperSize>(
              key: const ValueKey('tiled-pdf-paper'),
              value: _paper,
              isExpanded: true,
              decoration:
                  InputDecoration(labelText: print.printOptionsPaperSize),
              items: const [
                PdfDropdownItem(value: PrintPaperSize.a3, label: 'A3'),
                PdfDropdownItem(value: PrintPaperSize.a4, label: 'A4'),
              ],
              onChanged: (value) => setState(() => _paper = value),
            ),
            const SizedBox(height: 12),
            PdfDropdown<_Orientation>(
              key: const ValueKey('tiled-pdf-orientation'),
              value: _orientation,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: print.printOptionsOrientation,
              ),
              items: [
                PdfDropdownItem(
                    value: _Orientation.auto, label: l.tiledPdfOrientationAuto),
                PdfDropdownItem(
                    value: _Orientation.portrait,
                    label: print.printOptionsPortrait),
                PdfDropdownItem(
                    value: _Orientation.landscape,
                    label: print.printOptionsLandscape),
              ],
              onChanged: (value) => setState(() => _orientation = value),
            ),
            const SizedBox(height: 12),
            numberField('tiled-pdf-margin', l.tiledPdfMargin, _margin,
                (value) => _margin = value),
            const SizedBox(height: 12),
            numberField('tiled-pdf-overlap', l.tiledPdfOverlap, _overlap,
                (value) => _overlap = value),
            const SizedBox(height: 12),
            Semantics(
              liveRegion: true,
              child: Text(
                plan == null
                    ? l.tiledPdfInvalid
                    : l.tiledPdfLayout(
                        plan.pageCount,
                        plan.columns,
                        plan.rows,
                        percent.format(plan.scale * 100),
                      ),
                key: const ValueKey('tiled-pdf-sheet-count'),
              ),
            ),
            const SizedBox(height: 8),
            Text(l.tiledPdfFlattened),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.cancel),
        ),
        PdfDialogSubmit.action(
          onSubmit: submit,
          child: FilledButton(
            key: const ValueKey('tiled-pdf-export-confirm'),
            onPressed: submit,
            child: Text(l.imgExportExport),
          ),
        ),
      ],
    );
  }
}

/// Snapshot bytes cross the isolate boundary rather than any live editor state.
Future<Uint8List> buildTiledPdfExport(
  Uint8List bytes,
  int page,
  PlotTileSettings settings,
) =>
    compute(_tileSnapshot, (bytes, page, settings));

Uint8List _tileSnapshot((Uint8List, int, PlotTileSettings) request) =>
    prepareTiledPlotPdf(PdfDocument.open(request.$1), request.$2, request.$3);

/// A suggested name that cannot replace the source document by default.
String tiledPdfExportName(String title, int pageNumber) {
  var stem = title.trim();
  if (stem.toLowerCase().endsWith('.pdf')) {
    stem = stem.substring(0, stem.length - 4).trim();
  }
  if (stem.isEmpty) stem = 'plot';
  return '$stem-p$pageNumber-tiled.pdf';
}
