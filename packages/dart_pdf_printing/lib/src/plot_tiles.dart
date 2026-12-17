part of 'print_composer.dart';

/// Settings for exporting a long plot onto standard sheets.
///
/// [scale] is a uniform source scale (1 is actual size, or 100%). [margin]
/// and [overlap] are physical PDF points measured on each output sheet.
///
/// Set [sheets] to size the plot by paper instead: it is then drawn as large
/// as fits on at most that many sheets, and [scale] is ignored ("split this
/// across four A3 sheets"). A null [landscape] picks the orientation for the
/// user - the one that prints the plot larger with [sheets], otherwise the
/// one that needs fewer sheets (landscape on a tie).
class PlotTileSettings {
  const PlotTileSettings({
    this.paperSize = PrintPaperSize.a3,
    this.landscape = true,
    this.scale = 1,
    this.margin = 0,
    this.overlap = 0,
    this.sheets,
  });

  final PrintPaperSize paperSize;
  final bool? landscape;
  final double scale;
  final double margin;
  final double overlap;
  final int? sheets;
}

/// Metadata-only layout of the tiled copy, ordered left to right, then down.
///
/// [scale] and [landscape] are the resolved values: what [PlotTileSettings]
/// asked for, or what was chosen to honour its [PlotTileSettings.sheets] and
/// automatic orientation.
class PlotTilePlan {
  const PlotTilePlan._({
    required this.columns,
    required this.rows,
    required this.paperWidth,
    required this.paperHeight,
    required this.printableWidth,
    required this.printableHeight,
    required this.scale,
    required this.landscape,
    required double sourceWidth,
    required double sourceHeight,
    required PlotTileSettings settings,
  })  : _sourceWidth = sourceWidth,
        _sourceHeight = sourceHeight,
        _settings = settings;

  final int columns;
  final int rows;
  final double paperWidth;
  final double paperHeight;
  final double printableWidth;
  final double printableHeight;
  final double scale;
  final bool landscape;
  final double _sourceWidth;
  final double _sourceHeight;
  final PlotTileSettings _settings;

  int get pageCount => columns * rows;

  /// The plot's printed width, in points: its displayed width at [scale].
  double get plotWidth => _sourceWidth * scale;

  /// The plot's printed height, in points.
  double get plotHeight => _sourceHeight * scale;

  /// How far neighbouring sheets repeat each other's edge, in points.
  double get overlap => _settings.overlap;

  /// Where sheet ([row], [column])'s printable area sits once the sheets are
  /// assembled: its top-left corner in points from the plot's top-left, y
  /// down. Each area is [printableWidth] x [printableHeight]; neighbours
  /// share an [overlap]-wide band. For previews - [_placement] is the same
  /// arithmetic in sheet coordinates.
  ({double left, double top}) sheetOffset(int row, int column) {
    RangeError.checkValidIndex(row, null, 'row', rows);
    RangeError.checkValidIndex(column, null, 'column', columns);
    return (
      left: column * (printableWidth - overlap),
      top: row * (printableHeight - overlap),
    );
  }

  PdfMatrix _placement(int row, int column) {
    final margin = _settings.margin;
    final yTop = paperHeight - margin;
    final x = margin - column * (printableWidth - _settings.overlap);
    final y = yTop -
        _sourceHeight * scale +
        row * (printableHeight - _settings.overlap);
    return PdfMatrix(scale, 0, 0, scale, x, y);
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
  final sheets = settings.sheets;
  if (sheets == null) {
    if (!settings.scale.isFinite || settings.scale < 1e-6) {
      throw ArgumentError('Plot scale must be at least 0.0001%.');
    }
  } else if (sheets < 1 || sheets > maxPlotTilePages) {
    throw ArgumentError(
        'A tiled plot uses between 1 and $maxPlotTilePages sheets.');
  }
  if (!settings.margin.isFinite || settings.margin < 0) {
    throw ArgumentError('Plot margin must be finite and nonnegative.');
  }
  final overlap = settings.overlap;
  if (!overlap.isFinite || overlap < 0) {
    throw ArgumentError('Overlap must be smaller than the usable sheet size.');
  }
  final source = _sourceGeometry(document.page(pageIndex), null);
  final (shortSide, longSide) = dimensions;
  final orientations = switch (settings.landscape) {
    null => const [true, false],
    final landscape => [landscape],
  };

  final candidates = <PlotTilePlan>[];
  ArgumentError? refusal;
  for (final landscape in orientations) {
    final (paperWidth, paperHeight) =
        landscape ? (longSide, shortSide) : (shortSide, longSide);
    final width = paperWidth - 2 * settings.margin;
    final height = paperHeight - 2 * settings.margin;
    if (width <= 0 || height <= 0) {
      throw ArgumentError('Margins leave no usable area for plot tiles.');
    }
    if (overlap >= math.min(width, height)) {
      throw ArgumentError(
          'Overlap must be smaller than the usable sheet size.');
    }
    final scale = sheets == null
        ? settings.scale
        : _fitScale(source, sheets, width, height, overlap);
    final int columns;
    final int rows;
    try {
      columns = _tileCount(source.width * scale, width, overlap);
      rows = _tileCount(source.height * scale, height, overlap);
      if (columns * rows > maxPlotTilePages) {
        throw ArgumentError(
            'A tiled plot may use at most $maxPlotTilePages sheets.');
      }
    } on ArgumentError catch (error) {
      // With the orientation left open, the other one may still fit.
      if (orientations.length == 1) rethrow;
      refusal = error;
      continue;
    }
    candidates.add(PlotTilePlan._(
      columns: columns,
      rows: rows,
      paperWidth: paperWidth,
      paperHeight: paperHeight,
      printableWidth: width,
      printableHeight: height,
      scale: scale,
      landscape: landscape,
      sourceWidth: source.width,
      sourceHeight: source.height,
      settings: settings,
    ));
  }
  if (candidates.isEmpty) throw refusal!;
  // Larger print first (only a fit can differ), then fewer sheets, then the
  // listed orientation - landscape when the choice was left open.
  PlotTilePlan? best;
  for (final plan in candidates) {
    if (best == null ||
        plan.scale > best.scale * (1 + 1e-9) ||
        (plan.scale >= best.scale * (1 - 1e-9) &&
            plan.pageCount < best.pageCount)) {
      best = plan;
    }
  }
  return best!;
}

/// Sheets along one axis for an [extent] of scaled artwork.
int _tileCount(double extent, double usable, double overlap) {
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

/// The largest scale that lays [source] on at most [sheets] sheets.
///
/// Tries every columns x rows grid the budget allows; [_tileCount] then
/// recovers the grid from the scale, dropping any row or column it left
/// empty.
double _fitScale(
  _SourceGeometry source,
  int sheets,
  double usableWidth,
  double usableHeight,
  double overlap,
) {
  if (!(source.width > 0) || !(source.height > 0)) {
    throw ArgumentError('The plot has invalid dimensions.');
  }
  double covered(int count, double usable) =>
      count * usable - (count - 1) * overlap;
  var best = 0.0;
  for (var columns = 1; columns <= sheets; columns++) {
    final rows = sheets ~/ columns;
    final scale = math.min(
      covered(columns, usableWidth) / source.width,
      covered(rows, usableHeight) / source.height,
    );
    if (scale > best) best = scale;
  }
  // A hair under the exact fit, so rounding can't spill onto one more sheet.
  return best * (1 - 1e-9);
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
