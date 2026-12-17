import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:dart_pdf_printing/dart_pdf_printing.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' show NumberFormat;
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
            const SizedBox(height: 16),
            TiledPdfPreview(
              key: const ValueKey('tiled-pdf-preview'),
              document: widget.document,
              pageIndex: widget.pageIndex,
              plan: plan,
            ),
            const SizedBox(height: 8),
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

/// The assembled sheets drawn over the page: each sheet's printable area
/// outlined and numbered in print order, the overlap bands shaded, and any
/// paper the plot leaves blank shown as such. [plan] null (invalid settings)
/// keeps the page with no grid.
///
/// The page is rendered once, sized for this box rather than for the plot's
/// printed size, and recorded on a render worker off the web (as print
/// preview does) so a heavy drawing never interprets on the UI thread. A
/// settings change only repaints the overlay.
class TiledPdfPreview extends StatefulWidget {
  const TiledPdfPreview({
    super.key,
    required this.document,
    required this.pageIndex,
    required this.plan,
    this.height = 220,
  });

  final PdfDocument document;
  final int pageIndex;
  final PlotTilePlan? plan;
  final double height;

  /// Widget tests turn this off: a real isolate never completes under the
  /// test binding's fake clock.
  static bool debugRenderWorkerEnabled = true;

  @override
  State<TiledPdfPreview> createState() => _TiledPdfPreviewState();
}

class _TiledPdfPreviewState extends State<TiledPdfPreview> {
  /// The longest side of the rendered page, in pixels: sharp at the box's
  /// size on a 2x screen with room to spare, and cheap for a huge plot.
  static const _maxSide = 1200.0;
  ui.Image? _image;
  PdfRenderWorker? _worker;
  int _token = 0;

  @override
  void initState() {
    super.initState();
    _render();
  }

  @override
  void didUpdateWidget(TiledPdfPreview old) {
    super.didUpdateWidget(old);
    if (!identical(old.document, widget.document) ||
        old.pageIndex != widget.pageIndex) {
      _render();
    }
  }

  @override
  void dispose() {
    _token++;
    _worker?.dispose();
    _image?.dispose();
    super.dispose();
  }

  Future<void> _render() async {
    final token = ++_token;
    final document = widget.document;
    final pageIndex = widget.pageIndex;
    final page = document.page(pageIndex);
    final size = PdfPageRenderer.pageSize(page);
    final pixelRatio = math.min(
      4.0,
      math.min(
        _maxSide / math.max(1, math.max(size.width, size.height)),
        math.sqrt(4000000 / math.max(1, size.width * size.height)),
      ),
    );
    try {
      ui.Image? image;
      if (TiledPdfPreview.debugRenderWorkerEnabled && !kIsWeb) {
        _worker?.dispose();
        final worker = _worker = PdfRenderWorker.startUncached(
            document.cos.bytes,
            populatedRanges: document.cos.populatedRanges);
        final commands =
            await worker.record(pageIndex, imagePixelRatio: pixelRatio);
        if (!mounted || token != _token) return;
        if (commands != null) {
          final picture = await PdfPageRenderer.pictureFromCommands(
              page, commands,
              maxImagePixelRatio: pixelRatio);
          try {
            image = await PdfPageRenderer.rasterize(picture, size, pixelRatio);
          } finally {
            picture.dispose();
          }
        }
      }
      image ??= await PdfPageRenderer.renderImage(page, pixelRatio: pixelRatio);
      if (!mounted || token != _token) {
        image.dispose();
        return;
      }
      setState(() {
        _image?.dispose();
        _image = image;
      });
    } catch (_) {
      // The grid still previews the layout without the artwork.
    } finally {
      if (token == _token) {
        _worker?.dispose();
        _worker = null;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final page = widget.document.page(widget.pageIndex);
    final size = PdfPageRenderer.pageSize(page);
    final geometry =
        _PreviewGeometry(widget.plan, size.width / math.max(1e-9, size.height));
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final label = (theme.textTheme.labelSmall ?? const TextStyle()).copyWith(
        color: colors.onPrimary, fontWeight: FontWeight.w600, height: 1);
    return ExcludeSemantics(
      // As tall as the layout's proportions need, up to [height]: a long
      // strip gets a short box, not a band of empty space under it.
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: widget.height),
        child: AspectRatio(
          aspectRatio: geometry.aspect,
          child: CustomPaint(
            painter: _TilePreviewPainter(
              image: _image,
              geometry: geometry,
              paper: colors.surfaceContainerHighest,
              plot: Colors.white,
              sheet: colors.primary,
              overlap: colors.primary.withValues(alpha: 0.18),
              label: label,
              textDirection: Directionality.of(context),
            ),
          ),
        ),
      ),
    );
  }
}

/// The assembled layout in poster points, the plot's top-left at 0,0.
class _PreviewGeometry {
  _PreviewGeometry(this.plan, double pageAspect)
      : plotSize = plan == null
            ? Size(pageAspect, 1)
            : Size(plan.plotWidth, plan.plotHeight),
        gridSize = plan == null
            ? Size(pageAspect, 1)
            : Size(
                (plan.columns - 1) * (plan.printableWidth - plan.overlap) +
                    plan.printableWidth,
                (plan.rows - 1) * (plan.printableHeight - plan.overlap) +
                    plan.printableHeight,
              );

  final PlotTilePlan? plan;
  final Size plotSize;
  final Size gridSize;

  Size get bounds => Size(math.max(gridSize.width, plotSize.width),
      math.max(gridSize.height, plotSize.height));

  double get aspect => bounds.width / math.max(1e-9, bounds.height);
}

class _TilePreviewPainter extends CustomPainter {
  _TilePreviewPainter({
    required this.image,
    required this.geometry,
    required this.paper,
    required this.plot,
    required this.sheet,
    required this.overlap,
    required this.label,
    required this.textDirection,
  });

  final ui.Image? image;
  final _PreviewGeometry geometry;
  final Color paper;
  final Color plot;
  final Color sheet;
  final Color overlap;
  final TextStyle label;
  final TextDirection textDirection;

  @override
  void paint(Canvas canvas, Size size) {
    final plan = geometry.plan;
    final plotSize = geometry.plotSize;
    final gridSize = geometry.gridSize;
    final bounds = geometry.bounds;
    final fit = applyBoxFit(BoxFit.contain, bounds, size).destination;
    final k = fit.width / bounds.width;
    final origin =
        Offset((size.width - fit.width) / 2, (size.height - fit.height) / 2);
    Rect toBox(double left, double top, double width, double height) =>
        Rect.fromLTWH(
            origin.dx + left * k, origin.dy + top * k, width * k, height * k);

    // Blank paper first, then the plot over it.
    canvas.drawRect(
        toBox(0, 0, gridSize.width, gridSize.height), Paint()..color = paper);
    final plotRect = toBox(0, 0, plotSize.width, plotSize.height);
    canvas.drawRect(plotRect, Paint()..color = plot);
    final image = this.image;
    if (image != null) {
      paintImage(
        canvas: canvas,
        rect: plotRect,
        image: image,
        fit: BoxFit.fill,
        filterQuality: FilterQuality.medium,
      );
    }
    if (plan == null) return;

    // Overlap bands, where neighbouring sheets print the same strip.
    final band = Paint()..color = overlap;
    if (plan.overlap > 0) {
      for (var column = 1; column < plan.columns; column++) {
        canvas.drawRect(
            toBox(plan.sheetOffset(0, column).left, 0, plan.overlap,
                gridSize.height),
            band);
      }
      for (var row = 1; row < plan.rows; row++) {
        canvas.drawRect(
            toBox(
                0, plan.sheetOffset(row, 0).top, gridSize.width, plan.overlap),
            band);
      }
    }

    // Each sheet outlined and numbered in print order. Past a few dozen
    // sheets the numbers would only be noise, so they're dropped.
    final outline = Paint()
      ..color = sheet
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final numbered = plan.pageCount <= 60;
    for (var row = 0; row < plan.rows; row++) {
      for (var column = 0; column < plan.columns; column++) {
        final offset = plan.sheetOffset(row, column);
        final rect = toBox(
            offset.left, offset.top, plan.printableWidth, plan.printableHeight);
        canvas.drawRect(rect.deflate(0.75), outline);
        if (!numbered) continue;
        final text = TextPainter(
          text: TextSpan(
            text: '${row * plan.columns + column + 1}',
            style: label,
          ),
          textDirection: textDirection,
        )..layout();
        final badge = Rect.fromCenter(
          center: rect.center,
          width: math.max(18, text.width + 8),
          height: 18,
        );
        if (badge.width > rect.width || badge.height > rect.height) {
          text.dispose();
          continue;
        }
        canvas.drawRRect(
            RRect.fromRectAndRadius(badge, const Radius.circular(9)),
            Paint()..color = sheet);
        text.paint(
            canvas, badge.center - Offset(text.width / 2, text.height / 2));
        text.dispose();
      }
    }
  }

  @override
  bool shouldRepaint(_TilePreviewPainter old) =>
      old.image != image ||
      old.geometry.plan != geometry.plan ||
      old.geometry.plotSize != geometry.plotSize ||
      old.paper != paper ||
      old.sheet != sheet ||
      old.label != label;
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
