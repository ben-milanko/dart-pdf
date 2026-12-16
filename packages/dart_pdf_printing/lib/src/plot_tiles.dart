part of 'print_composer.dart';

/// Settings for exporting a long plot onto standard sheets.
///
/// [scale] is a uniform source scale (1 is actual size, or 100%). [margin]
/// and [overlap] are physical PDF points measured on each output sheet.
class PlotTileSettings {
  const PlotTileSettings({
    this.paperSize = PrintPaperSize.a3,
    this.landscape = true,
    this.scale = 1,
    this.margin = 0,
    this.overlap = 0,
  });

  final PrintPaperSize paperSize;
  final bool landscape;
  final double scale;
  final double margin;
  final double overlap;
}

/// Metadata-only layout of the tiled copy, ordered left to right, then down.
class PlotTilePlan {
  const PlotTilePlan._({
    required this.columns,
    required this.rows,
    required this.paperWidth,
    required this.paperHeight,
    required this.printableWidth,
    required this.printableHeight,
    required double sourceHeight,
    required PlotTileSettings settings,
  })  : _sourceHeight = sourceHeight,
        _settings = settings;

  final int columns;
  final int rows;
  final double paperWidth;
  final double paperHeight;
  final double printableWidth;
  final double printableHeight;
  final double _sourceHeight;
  final PlotTileSettings _settings;

  int get pageCount => columns * rows;

  PdfMatrix _placement(int row, int column) {
    final margin = _settings.margin;
    final yTop = paperHeight - margin;
    final x = margin - column * (printableWidth - _settings.overlap);
    final y = yTop -
        _sourceHeight * _settings.scale +
        row * (printableHeight - _settings.overlap);
    return PdfMatrix(_settings.scale, 0, 0, _settings.scale, x, y);
  }
}

/// Maximum output sheet count, checked before a plot's artwork is read.
const maxPlotTilePages = 999;

/// Plans output sheets without decoding the source plot's content streams.
///
/// Scroll/assembly order starts at the top left. The final row/column keep
/// the same spacing as the preceding sheets and may contain blank paper.
PlotTilePlan planPlotTiles(
  PdfDocument document,
  int pageIndex,
  PlotTileSettings settings,
) {
  RangeError.checkValidIndex(pageIndex, null, 'pageIndex', document.pageCount);
  final dimensions = settings.paperSize.dimensions;
  if (dimensions == null) {
    throw ArgumentError('Choose a fixed paper size for plot tiles.');
  }
  if (!settings.scale.isFinite || settings.scale < 1e-6) {
    throw ArgumentError('Plot scale must be at least 0.0001%.');
  }
  if (!settings.margin.isFinite || settings.margin < 0) {
    throw ArgumentError('Plot margin must be finite and nonnegative.');
  }
  final (paperWidth, paperHeight) =
      settings.landscape ? (dimensions.$2, dimensions.$1) : dimensions;
  final width = paperWidth - 2 * settings.margin;
  final height = paperHeight - 2 * settings.margin;
  if (width <= 0 || height <= 0) {
    throw ArgumentError('Margins leave no usable area for plot tiles.');
  }
  final overlap = settings.overlap;
  if (!overlap.isFinite || overlap < 0 || overlap >= math.min(width, height)) {
    throw ArgumentError('Overlap must be smaller than the usable sheet size.');
  }

  final geometry = _sourceGeometry(document.page(pageIndex), null);
  int count(double source, double usable) {
    final extent = source * settings.scale;
    if (!extent.isFinite || extent <= 0) {
      throw ArgumentError('The scaled plot has invalid dimensions.');
    }
    if (extent <= usable) return 1;
    final extra = (extent - usable) / (usable - overlap);
    if (!extra.isFinite || extra > maxPlotTilePages - 1) {
      throw ArgumentError(
          'A tiled plot may use at most $maxPlotTilePages sheets.');
    }
    return 1 + extra.ceil();
  }

  final columns = count(geometry.width, width);
  final rows = count(geometry.height, height);
  if (columns * rows > maxPlotTilePages) {
    throw ArgumentError(
        'A tiled plot may use at most $maxPlotTilePages sheets.');
  }
  return PlotTilePlan._(
    columns: columns,
    rows: rows,
    paperWidth: paperWidth,
    paperHeight: paperHeight,
    printableWidth: width,
    printableHeight: height,
    sourceHeight: geometry.height,
    settings: settings,
  );
}

/// Generates a separate, print-ready vector PDF of one tiled plot.
///
/// On-screen markups are flattened into the shared vector artwork. Each
/// sheet draws a clipped portion of the same Form XObject (not a raster or a
/// duplicate of all the source resources). The source PDF and its editable
/// annotations are not modified. Print the result at actual size.
Uint8List prepareTiledPlotPdf(
  PdfDocument document,
  int pageIndex,
  PlotTileSettings settings,
) {
  if (document.cos.isEncrypted || document.cos.populatedRanges != null) {
    throw ArgumentError('Tiling requires a complete, unencrypted PDF.');
  }
  final plan = planPlotTiles(document, pageIndex, settings);
  final composer = _PrintComposer(
    document,
    PrintSettings(pages: [pageIndex]),
    viewAnnotations: true,
  );
  final art = composer._pageArt(pageIndex);
  final margin = _tileNumber(settings.margin);
  final width = _tileNumber(plan.printableWidth);
  final height = _tileNumber(plan.printableHeight);
  final paper = _rect(PdfRect(0, 0, plan.paperWidth, plan.paperHeight));
  final resources = composer.builder.add(CosDictionary({
    'XObject': CosDictionary({'Plot': art.reference}),
  }));
  CosDictionary sheet(int row, int column) {
    final writer = ContentWriter()
      ..save()
      ..raw('$margin $margin $width $height re')
      ..clip();
    _tileConcat(writer, plan._placement(row, column));
    writer
      ..drawXObject('Plot')
      ..restore();
    return CosDictionary({
      'Type': const CosName('Page'),
      'MediaBox': paper,
      'Resources': resources,
      'Contents': composer.builder.add(_stream(writer.takeBytes())),
    });
  }

  return composer.finish([
    for (var row = 0; row < plan.rows; row++)
      for (var column = 0; column < plan.columns; column++) sheet(row, column),
  ]);
}

// ContentWriter's ordinary three decimals can visibly shift artwork across
// long plots; match precision at the source normalization and tile seams.
void _tileConcat(ContentWriter writer, PdfMatrix matrix) {
  writer.raw(
    '${[
      matrix.a,
      matrix.b,
      matrix.c,
      matrix.d,
      matrix.e,
      matrix.f
    ].map(_tileNumber).join(' ')} cm',
  );
}

String _tileNumber(double n) => n == n.truncateToDouble() && n.abs() < 1e15
    ? n.toInt().toString()
    : CosSerializer.formatRealExact(n);
