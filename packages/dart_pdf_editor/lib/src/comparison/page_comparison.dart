import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show immutable, visibleForTesting;
import 'package:flutter/painting.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:pdf_graphics/pdf_graphics.dart'
    show PdfCancellationToken, PdfCancelledException;

import '../design/viewer_tokens.dart';
import '../page_geometry.dart';
import '../renderer.dart';
import '../ui_pause.dart';
import 'page_alignment.dart';

/// How a diff map colors its pixels.
enum PdfDiffStyle {
  /// Differing pixels solid red, matching pixels keep the first image.
  /// Used by the Ghent baseline-failure dump (red marks over the render).
  redOverImage,

  /// Differing pixels red on an otherwise white field - the changes alone,
  /// easy to spot. Used by the PDF.js comparison gallery.
  redOnWhite,

  /// Before/after semantics for document comparison: content only in the
  /// "before" page is red (removed), content only in the "after" page is
  /// blue (added), content that changed in place is amber, and unchanged
  /// content is dimmed toward white so the changes stand out.
  beforeAfter,

  /// Not colours but one channel per kind of change, for painting through
  /// [PdfDiffLayers.colorFilter]: which kinds show, and in which colours, can
  /// then change without comparing the pages again.
  layers,
}

/// What became of a pixel, as [PdfPixelDiff.kindAt] reports it.
enum PdfPixelChange {
  /// The same on both pages.
  none,

  /// Drawn only on the after page.
  inserted,

  /// Drawn only on the before page.
  deleted,

  /// Drawn on both, in different colours.
  replaced,
}

/// Which kinds of work a [PdfDiffStyle.layers] picture shows, and how.
@immutable
class PdfDiffLayers {
  const PdfDiffLayers({
    required this.inserted,
    required this.deleted,
    required this.replaced,
    this.showInserted = true,
    this.showDeleted = true,
    this.showReplaced = true,
    this.showUnchanged = true,
  });

  final Color inserted;
  final Color deleted;
  final Color replaced;
  final bool showInserted;
  final bool showDeleted;
  final bool showReplaced;

  /// Unchanged work shows in light grey. Off, only the changes are left.
  final bool showUnchanged;

  /// How dark unchanged black work is drawn, 0 (black) to 255 (paper).
  static const int unchangedGrey = 176;

  /// Paints a [PdfDiffStyle.layers] picture on white paper.
  ColorFilter get colorFilter {
    List<double> row(double Function(Color) channel) {
      double toward(bool show, Color color) => show ? channel(color) - 1 : 0;
      // paper is opaque, unchanged work is stored as down to half see-through
      final fade = showUnchanged ? 2 * (255 - unchangedGrey) / 255 : 0.0;
      return [
        toward(showInserted, inserted),
        toward(showDeleted, deleted),
        toward(showReplaced, replaced),
        fade,
        255 - fade * 255,
      ];
    }

    return ColorFilter.matrix([
      ...row((c) => c.r),
      ...row((c) => c.g),
      ...row((c) => c.b),
      0, 0, 0, 0, 255, //
    ]);
  }

  @override
  bool operator ==(Object other) =>
      other is PdfDiffLayers &&
      other.inserted == inserted &&
      other.deleted == deleted &&
      other.replaced == replaced &&
      other.showInserted == showInserted &&
      other.showDeleted == showDeleted &&
      other.showReplaced == showReplaced &&
      other.showUnchanged == showUnchanged;

  @override
  int get hashCode => Object.hash(inserted, deleted, replaced, showInserted,
      showDeleted, showReplaced, showUnchanged);
}

/// Default per-channel difference treated as identical, matching the
/// Ghent/PDF.js harnesses.
const int kPdfDiffChannelTolerance = 8;

/// The pixel-level result of comparing two equal-size RGBA rasters.
class PdfPixelDiff {
  PdfPixelDiff({
    required this.width,
    required this.height,
    required this.differingPixels,
    required this.totalPixels,
    required Uint8List diffMap,
    required Uint8List changedMask,
    this.style = PdfDiffStyle.beforeAfter,
  })  : _diffMap = diffMap,
        _changedMask = changedMask;

  final int width;
  final int height;
  final int differingPixels;
  final int totalPixels;

  /// RGBA pixels of the colored diff (see [PdfDiffStyle]); 4 bytes/pixel.
  final Uint8List _diffMap;

  /// One [PdfPixelChange] index per pixel: 0 where nothing differs.
  final Uint8List _changedMask;

  /// The [PdfPixelChange] index of every pixel, row by row.
  Uint8List get changes => _changedMask;

  PdfPixelChange kindAt(int x, int y) =>
      PdfPixelChange.values[_changedMask[y * width + x]];

  double get differenceFraction =>
      totalPixels == 0 ? 0 : differingPixels / totalPixels;

  bool get hasChanges => differingPixels > 0;

  /// The raw RGBA bytes of the colored diff, for tests that assert the
  /// palette without a Flutter image binding.
  @visibleForTesting
  Uint8List get debugDiffMap => _diffMap;

  /// How the diff map is coloured.
  final PdfDiffStyle style;

  /// Decodes the colored diff into an image. The caller disposes it. A
  /// [PdfDiffStyle.layers] diff comes out in the [PdfDiffStyle.beforeAfter]
  /// colours; [toLayerImage] is the picture to paint with a colour filter.
  Future<ui.Image> toImage() {
    if (style != PdfDiffStyle.layers) {
      return _imageFromRgba(_diffMap, width, height);
    }
    final colors = Uint32List(width * height);
    for (var p = 0; p < colors.length; p++) {
      final kind = _changedMask[p];
      if (kind != 0) {
        colors[p] = _PixelComparer._colors[kind];
      } else {
        final v = 204 + ((2 * _diffMap[p * 4 + 3] - 255).clamp(0, 255) ~/ 5);
        colors[p] = _PixelComparer._word(v, v, v);
      }
    }
    return _imageFromRgba(Uint8List.sublistView(colors), width, height);
  }

  /// The [PdfDiffStyle.layers] picture, to be painted through
  /// [PdfDiffLayers.colorFilter]. The caller disposes it.
  Future<ui.Image> toLayerImage() {
    assert(style == PdfDiffStyle.layers);
    return _imageFromRgba(_diffMap, width, height);
  }

  /// Bounding boxes (raster-pixel coordinates) of clusters of changed
  /// pixels, top-to-bottom - the navigation stops a diff viewer steps
  /// through. Coarse-grid clustered, so a handful of boxes cover a page.
  List<Rect> changeRegions({int cellSize = 24}) =>
      _clusterRegions(_changedMask, width, height, cellSize);
}

/// Compares rendered PDF pages and builds diff images.
///
/// Factors the pixel comparison the Ghent and PDF.js render tests use
/// (per-channel tolerance + differing-pixel fraction + a colored diff map)
/// into one place so the comparison feature and those suites share it.
class PdfPageComparison {
  PdfPageComparison._();

  /// Compares two equal-size RGBA buffers (4 bytes/pixel, straight alpha).
  ///
  /// A pixel differs when the largest absolute per-channel difference over
  /// R, G, B exceeds [channelTolerance].
  ///
  /// With an [edgeTolerance] of one, a pixel also counts as unchanged when the
  /// other page draws the same thing up to a pixel away. A line that landed a
  /// fraction of a pixel over is smoothed differently, and without this both
  /// of its edges read as changes. A flat fill is still compared exactly.
  static PdfPixelDiff comparePixels(
    Uint8List before,
    Uint8List after, {
    required int width,
    required int height,
    int channelTolerance = kPdfDiffChannelTolerance,
    PdfDiffStyle style = PdfDiffStyle.beforeAfter,
    int edgeTolerance = 0,
  }) {
    assert(before.length == after.length);
    final comparer =
        _PixelComparer(width, height, channelTolerance, style, edgeTolerance)
          ..add(before, after, height);
    return comparer.finish();
  }

  /// Compares two already-rendered page images. They need not be the same
  /// size - each is padded (top-left) onto a shared canvas the size of the
  /// larger, with the extra area treated as page background, so inserted or
  /// removed content near an edge still registers.
  static Future<PdfPixelDiff> compareImages(
    ui.Image before,
    ui.Image after, {
    int channelTolerance = kPdfDiffChannelTolerance,
    PdfDiffStyle style = PdfDiffStyle.beforeAfter,
    Color background = const Color(0xFFFFFFFF),
  }) async {
    final width = math.max(before.width, after.width);
    final height = math.max(before.height, after.height);
    final a = await _paddedPixels(before, width, height, background);
    final b = await _paddedPixels(after, width, height, background);
    return comparePixels(a, b,
        width: width,
        height: height,
        channelTolerance: channelTolerance,
        style: style);
  }

  /// Most pixels one band of [comparePages] holds.
  static const int _bandPixels = 1 << 20;

  /// Renders both pages at [pixelRatio] (matched scale) and compares them.
  ///
  /// The pages are rasterized and compared a band at a time, with pauses for
  /// frames and input: a drawing sheet at the default ratio is 9 million
  /// pixels a side. Throws [PdfCancelledException] once [cancellation] fires.
  ///
  /// The before page is laid over the after page by [alignment], or, with
  /// [autoAlign], by what [PdfAlignmentEstimator] makes of the two drawings.
  /// [edgeTolerance] is described at [comparePixels]. A page that would come
  /// to more than [maxPixels] is compared at a lower ratio, which the result
  /// carries.
  static Future<PdfPageDiff> comparePages(
    PdfPage? before,
    PdfPage? after, {
    double pixelRatio = 1.5,
    int channelTolerance = kPdfDiffChannelTolerance,
    PdfDiffStyle style = PdfDiffStyle.beforeAfter,
    Color pageColor = const Color(0xFFFFFFFF),
    PdfCancellationToken? cancellation,
    PdfPageAlignment alignment = PdfPageAlignment.identity,
    bool autoAlign = false,
    int edgeTolerance = 0,
    int maxPixels = 24 << 20,
  }) async {
    assert(edgeTolerance == 0 || edgeTolerance == 1);
    final token = cancellation ?? PdfCancellationToken();
    final pause = PdfUiPause();
    _PageSide? a, b;
    try {
      var widest = 1.0, tallest = 1.0;
      for (final page in [before, after]) {
        if (page == null) continue;
        final size = PdfPageRenderer.pageSize(page);
        widest = math.max(widest, size.width);
        tallest = math.max(tallest, size.height);
      }
      pixelRatio =
          math.min(pixelRatio, math.sqrt(maxPixels / (widest * tallest)));
      // An inserted or removed page compares against a blank of the other's
      // size, so the whole page reads as added/removed.
      a = await _PageSide.of(before, pixelRatio, pageColor, token);
      b = await _PageSide.of(after, pixelRatio, pageColor, token);
      var match = double.nan;
      if (before != null && after != null) {
        if (autoAlign) {
          final ratio = math.min(pixelRatio,
              PdfAlignmentEstimator.mapSide / math.max(widest, tallest));
          final estimate = await PdfAlignmentEstimator(
                  await a.inkMap(ratio), await b.inkMap(ratio),
                  cancellation: token)
              .estimate();
          alignment = estimate.alignment;
          match = estimate.match;
        }
        // the sheet laid over may reach further than either page
        final box =
            alignment.applyRect(Offset.zero & PdfPageRenderer.pageSize(before));
        final reach =
            math.max(widest, box.right) * math.max(tallest, box.bottom);
        pixelRatio = math.min(pixelRatio, math.sqrt(maxPixels / reach));
        a.rescale(pixelRatio);
        b.rescale(pixelRatio);
        a.place(alignment);
      } else {
        alignment = PdfPageAlignment.identity;
      }
      final width = math.max(math.max(a.width, b.width), 1);
      final height = math.max(math.max(a.height, b.height), 1);
      final comparer =
          _PixelComparer(width, height, channelTolerance, style, edgeTolerance);
      final bandHeight = math.max(1, _bandPixels ~/ width);
      for (var top = 0; top < height; top += bandHeight) {
        final rows = math.min(bandHeight, height - top);
        await pause();
        // the pixels around a row take part in its comparison
        final from = top - edgeTolerance, across = rows + 2 * edgeTolerance;
        final beforeBand = await a.band(from, width, across);
        await pause();
        final afterBand = await b.band(from, width, across);
        if (token.cancelled) throw const PdfCancelledException();
        await pause();
        comparer.add(beforeBand, afterBand, rows, margin: edgeTolerance);
      }
      final pixels = comparer.finish();
      await pause();
      final regionsPixels = pixels.changeRegions();
      return PdfPageDiff(
        pixels: pixels,
        pixelRatio: pixelRatio,
        alignment: alignment,
        match: match,
        regionsBefore: before == null
            ? const []
            : _toPageRects(
                alignment.isIdentity
                    ? regionsPixels
                    : _moveBack(regionsPixels, alignment, pixelRatio),
                before,
                pixelRatio),
        regionsAfter: after == null
            ? const []
            : _toPageRects(regionsPixels, after, pixelRatio),
      );
    } finally {
      a?.picture?.dispose();
      b?.picture?.dispose();
    }
  }
}

/// Works out how [before] lies on [after] from the two drawings, or, given
/// [from], fine-tunes an alignment picked by hand.
Future<PdfPageAlignment> estimatePageAlignment(PdfPage before, PdfPage after,
    {PdfPageAlignment? from, PdfCancellationToken? cancellation}) async {
  final token = cancellation ?? PdfCancellationToken();
  final sizes = [
    PdfPageRenderer.pageSize(before),
    PdfPageRenderer.pageSize(after)
  ];
  final longest = sizes.map((s) => s.longestSide).fold<double>(1, math.max);
  final ratio = math.min(1.5, PdfAlignmentEstimator.mapSide / longest);
  _PageSide? a, b;
  try {
    a = await _PageSide.of(before, ratio, const Color(0xFFFFFFFF), token);
    b = await _PageSide.of(after, ratio, const Color(0xFFFFFFFF), token);
    final estimate = await PdfAlignmentEstimator(
            await a.inkMap(ratio), await b.inkMap(ratio),
            cancellation: token)
        .estimate(from: from);
    return estimate.alignment;
  } finally {
    a?.picture?.dispose();
    b?.picture?.dispose();
  }
}

/// One side of [PdfPageComparison.comparePages]: a page picture that reads
/// back in bands, or blank paper for a page the other document lacks.
class _PageSide {
  _PageSide(this.picture, this.width, this.height, this.ratio, this.color);

  static Future<_PageSide> of(PdfPage? page, double ratio, Color color,
      PdfCancellationToken token) async {
    if (page == null) return _PageSide(null, 0, 0, ratio, color);
    final picture = await PdfPageRenderer.renderPictureWithPlan(
      page,
      PdfPageRenderPlan(pageColor: color),
      maxImagePixelRatio: ratio,
      devicePixelRatio: ratio,
      pacedUntil: token,
    );
    final size = PdfPageRenderer.pageSize(page);
    return _PageSide(
      picture,
      _pixels(size.width * ratio),
      _pixels(size.height * ratio),
      ratio,
      color,
    );
  }

  static int _pixels(double length) => length.ceil().clamp(1, 1 << 14);

  final ui.Picture? picture;

  /// How far the page reaches on the shared canvas, in pixels.
  int width;
  int height;
  PdfPageAlignment _alignment = PdfPageAlignment.identity;
  double ratio;
  final Color color;

  /// Changes the pixels per point, before [place].
  void rescale(double to) {
    if (to == ratio) return;
    width = _pixels(width / ratio * to);
    height = _pixels(height / ratio * to);
    ratio = to;
  }

  /// Lays the page on the shared canvas by [alignment].
  void place(PdfPageAlignment alignment) {
    if (alignment.isIdentity) return;
    _alignment = alignment;
    final box =
        alignment.applyRect(Offset.zero & Size(width / ratio, height / ratio));
    width = _pixels(box.right * ratio);
    height = _pixels(box.bottom * ratio);
  }

  /// How dark the page is, at [at] pixels per point.
  Future<PdfInkMap> inkMap(double at) async {
    final w = math.max(1, (width / ratio * at).round());
    final h = math.max(1, (height / ratio * at).round());
    final small = _PageSide(picture, w, h, at, color);
    return PdfInkMap.fromRgba(await small.band(0, w, h), w, h, at);
  }

  /// RGBA pixels of [rows] rows from [top], [across] pixels wide. What the
  /// page does not reach is [color].
  Future<Uint8List> band(int top, int across, int rows) async {
    final picture = this.picture;
    if (picture == null || top >= height) {
      return _blank(across, rows, color);
    }
    final recorder = ui.PictureRecorder();
    Canvas(recorder)
      ..drawColor(color, BlendMode.src)
      ..clipRect(Rect.fromLTWH(0, 0, width.toDouble(), (height - top) * 1.0))
      ..translate(0, -top.toDouble())
      ..scale(ratio)
      ..transform(_alignment.toMatrix())
      ..drawPicture(picture);
    final recorded = recorder.endRecording();
    final ui.Image image;
    try {
      image = await recorded.toImage(across, rows);
    } finally {
      recorded.dispose();
    }
    try {
      // On opaque paper the two formats hold the same bytes, and this one
      // skips the engine's per-pixel conversion.
      final data = await image.toByteData(
          format: color.a >= 1
              ? ui.ImageByteFormat.rawRgba
              : ui.ImageByteFormat.rawStraightRgba);
      return data == null
          ? _blank(across, rows, color)
          : Uint8List.sublistView(data);
    } finally {
      image.dispose();
    }
  }
}

/// Builds a [PdfPixelDiff] from consecutive bands of two rasters.
class _PixelComparer {
  _PixelComparer(this.width, this.height, this.tolerance, this.style,
      [this.edge = 0])
      : _diffMap = Uint8List(width * height * 4),
        _changed = Uint8List(width * height);

  final int width;
  final int height;
  final int tolerance;
  final PdfDiffStyle style;

  /// Pixels a line may sit over and still be the same line, 0 or 1.
  final int edge;
  final Uint8List _diffMap;
  final Uint8List _changed;
  int _next = 0;
  int _differing = 0;

  // Diff colours as RGBA words in memory order.
  static final int _removed = _ofColor(PdfViewerDefaults.diffDeleted);
  static final int _added = _ofColor(PdfViewerDefaults.diffInserted);
  static final int _edited = _ofColor(PdfViewerDefaults.diffReplaced);
  static final int _red = _word(255, 0, 0);
  static final int _white = _word(255, 255, 255);

  static int _ofColor(Color c) =>
      _word((c.r * 255).round(), (c.g * 255).round(), (c.b * 255).round());

  static int _word(int r, int g, int b) =>
      Uint32List.sublistView(Uint8List.fromList([r, g, b, 255]))[0];

  /// Ghosts unchanged content: ~80% toward white.
  static final Uint8List _dim =
      Uint8List.fromList([for (var v = 0; v < 256; v++) 204 + (v * 51 ~/ 255)]);

  static Uint32List _words(Uint8List bytes) => Uint32List.sublistView(
      bytes.offsetInBytes & 3 == 0 ? bytes : Uint8List.fromList(bytes));

  // Layer words: one channel per kind of change (see [PdfDiffStyle.layers]).
  static final List<int> _layers = [
    _white,
    _word(255, 0, 0),
    _word(0, 255, 0),
    _word(0, 0, 255),
  ];
  static final int _layerPaper = _word(0, 0, 0);
  static final List<int> _colors = [_white, _added, _removed, _edited];

  static const int _inserted = 1, _deleted = 2, _replaced = 3;

  /// Darkness below which a pixel is as good as paper.
  static const int _faint = 24;

  /// Compares the next [rows] rows. The buffers carry [margin] more rows on
  /// either side, for the pixels around the first and last.
  void add(Uint8List before, Uint8List after, int rows, {int margin = 0}) {
    final a = _words(before), b = _words(after);
    final out = Uint32List.sublistView(_diffMap);
    final skip = margin * width;
    final count = math.min(rows * width, out.length - _next);
    final layered = style == PdfDiffStyle.layers;
    final white = _white, paper = layered ? _layerPaper : white;
    for (var k = skip, p = _next; k < skip + count; k++, p++) {
      final wa = a[k], wb = b[k];
      // most of a drawing is paper on both sides
      if (wa == white && wb == white) {
        out[p] = paper;
        continue;
      }
      final i = k * 4;
      if (edge > 0) {
        final kind = wa == wb ? 0 : _kindNear(before, after, k);
        if (kind != 0) {
          _differing++;
          _changed[p] = kind;
          out[p] = layered
              ? _layers[kind]
              : style == PdfDiffStyle.beforeAfter
                  ? _colors[kind]
                  : _red;
          continue;
        }
      } else if (wa != wb &&
          (_far(before[i], after[i]) ||
              _far(before[i + 1], after[i + 1]) ||
              _far(before[i + 2], after[i + 2]))) {
        _differing++;
        final beforeInk = _isInk(before, i);
        final afterInk = _isInk(after, i);
        final kind = beforeInk == afterInk
            ? _replaced
            : beforeInk
                ? _deleted
                : _inserted;
        _changed[p] = kind;
        out[p] = layered
            ? _layers[kind]
            : style == PdfDiffStyle.beforeAfter
                ? _colors[kind]
                : _red;
        continue;
      }
      final o = p * 4;
      switch (style) {
        case PdfDiffStyle.redOverImage:
          _diffMap[o] = before[i];
          _diffMap[o + 1] = before[i + 1];
          _diffMap[o + 2] = before[i + 2];
          _diffMap[o + 3] = 255;
        case PdfDiffStyle.redOnWhite:
          out[p] = white;
        case PdfDiffStyle.beforeAfter:
          _diffMap[o] = _dim[after[i]];
          _diffMap[o + 1] = _dim[after[i + 1]];
          _diffMap[o + 2] = _dim[after[i + 2]];
          _diffMap[o + 3] = 255;
        case PdfDiffStyle.layers:
          final dark = 255 -
              (after[i] * 54 + after[i + 1] * 183 + after[i + 2] * 19 >> 8);
          _diffMap[o + 3] = 255 - (dark >> 1);
      }
    }
    _next += count;
  }

  /// What became of pixel [k], judged against the three by three pixels
  /// around it on the other page.
  int _kindNear(Uint8List a, Uint8List b, int k) {
    final x = k % width;
    final left = x > 0 ? -4 : 0, right = x + 1 < width ? 4 : 0;
    final stride = width * 4;
    final i = k * 4;
    var gone = false, came = false;
    var flat = true;
    var apart = 0;
    // darkest anything gets on each side, and here
    var beforeAny = 0, afterAny = 0, beforeHere = 0, afterHere = 0;
    for (var c = 0; c < 3; c++) {
      var beforeLow = 255, beforeHigh = 0, afterLow = 255, afterHigh = 0;
      for (var row = i + c - stride; row <= i + c + stride; row += stride) {
        if (row < 0 || row >= a.length) continue;
        for (var q = row + left; q <= row + right; q += 4) {
          final va = a[q], vb = b[q];
          if (va < beforeLow) beforeLow = va;
          if (va > beforeHigh) beforeHigh = va;
          if (vb < afterLow) afterLow = vb;
          if (vb > afterHigh) afterHigh = vb;
        }
      }
      final here = 255 - a[i + c], there = 255 - b[i + c];
      final beforeInk = 255 - beforeLow, afterInk = 255 - afterLow;
      if (here > beforeHere) beforeHere = here;
      if (there > afterHere) afterHere = there;
      if (beforeInk > beforeAny) beforeAny = beforeInk;
      if (afterInk > afterAny) afterAny = afterInk;
      if (here > _faint && !_shows(afterInk, here)) gone = true;
      if (there > _faint && !_shows(beforeInk, there)) came = true;
      if (beforeHigh - beforeLow > 16 || afterHigh - afterLow > 16) {
        flat = false;
      }
      final d = here > there ? here - there : there - here;
      if (d > apart) apart = d;
    }
    if (gone && came) return _replaced;
    if (gone) return _shows(afterAny, beforeHere) ? _replaced : _deleted;
    if (came) return _shows(beforeAny, afterHere) ? _replaced : _inserted;
    if (flat && apart > math.max(tolerance, 16)) {
      return beforeHere < 8
          ? _inserted
          : afterHere < 8
              ? _deleted
              : _replaced;
    }
    return 0;
  }

  /// Whether [nearby] ink can be the same line as [ink]: a thin line split
  /// over two pixels is half as dark in each.
  static bool _shows(int nearby, int ink) => nearby * 20 >= ink * 7 - 80;

  bool _far(int a, int b) => a - b > tolerance || b - a > tolerance;

  PdfPixelDiff finish() => PdfPixelDiff(
        width: width,
        height: height,
        differingPixels: _differing,
        totalPixels: width * height,
        diffMap: _diffMap,
        changedMask: _changed,
        style: style,
      );
}

/// A page-pair comparison: the pixel diff plus the changed regions in each
/// page's own PDF coordinate space, ready for `showRect` navigation.
class PdfPageDiff {
  const PdfPageDiff({
    required this.pixels,
    required this.pixelRatio,
    required this.regionsBefore,
    required this.regionsAfter,
    this.alignment = PdfPageAlignment.identity,
    this.match = double.nan,
  });

  final PdfPixelDiff pixels;
  final double pixelRatio;

  /// How the before page was laid over the after page.
  final PdfPageAlignment alignment;

  /// How well the drawings coincide under [alignment], 0 to 1. NaN when they
  /// were not measured.
  final double match;

  /// Changed regions on the before page, PDF page space.
  final List<PdfRect> regionsBefore;

  /// Changed regions on the after page, PDF page space.
  final List<PdfRect> regionsAfter;

  double get differenceFraction => pixels.differenceFraction;
  bool get hasChanges => pixels.hasChanges;
}

bool _isInk(Uint8List px, int i) =>
    px[i] < 250 || px[i + 1] < 250 || px[i + 2] < 250;

/// Reads [image] into an RGBA buffer of [width]×[height], background-filled
/// and the image copied into the top-left. When the image already matches
/// the size this is a straight read.
Future<Uint8List> _paddedPixels(
    ui.Image image, int width, int height, Color background) async {
  final out = _blank(width, height, background);
  final data =
      await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
  if (data == null) return out;
  final src = data.buffer.asUint8List();
  if (image.width == width && image.height == height) return src;
  for (var y = 0; y < image.height && y < height; y++) {
    final srcRow = y * image.width * 4;
    final dstRow = y * width * 4;
    final rowBytes = math.min(image.width, width) * 4;
    out.setRange(dstRow, dstRow + rowBytes, src, srcRow);
  }
  return out;
}

Uint8List _blank(int width, int height, Color color) {
  final pixel = Uint8List.fromList([
    (color.r * 255).round(),
    (color.g * 255).round(),
    (color.b * 255).round(),
    255,
  ]);
  return Uint8List.sublistView(Uint32List(width * height)
    ..fillRange(0, width * height, Uint32List.sublistView(pixel)[0]));
}

Future<ui.Image> _imageFromRgba(Uint8List rgba, int width, int height) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(rgba);
  final descriptor = ui.ImageDescriptor.raw(buffer,
      width: width, height: height, pixelFormat: ui.PixelFormat.rgba8888);
  final codec = await descriptor.instantiateCodec();
  return (await codec.getNextFrame()).image;
}

/// [rects] on the shared canvas, as pixels of the before page.
List<Rect> _moveBack(
    List<Rect> rects, PdfPageAlignment alignment, double ratio) {
  final back = alignment.inverse;
  Rect scaled(Rect r, double by) =>
      Rect.fromPoints(r.topLeft * by, r.bottomRight * by);
  return [
    for (final r in rects) scaled(back.applyRect(scaled(r, 1 / ratio)), ratio)
  ];
}

List<PdfRect> _toPageRects(List<Rect> pixelRects, PdfPage page, double ratio) {
  final size = PdfPageRenderer.pageSize(page);
  final geometry = PdfPageGeometry(
      cropBox: page.cropBox, rotation: page.rotation, viewSize: size);
  final maxX = size.width * ratio;
  final maxY = size.height * ratio;
  final out = <PdfRect>[];
  for (final r in pixelRects) {
    final clamped = Rect.fromLTRB(
      r.left.clamp(0.0, maxX),
      r.top.clamp(0.0, maxY),
      r.right.clamp(0.0, maxX),
      r.bottom.clamp(0.0, maxY),
    );
    if (clamped.width <= 0 || clamped.height <= 0) continue;
    // raster pixels → raster points (the geometry's view space at scale 1)
    final viewRect = Rect.fromLTRB(clamped.left / ratio, clamped.top / ratio,
        clamped.right / ratio, clamped.bottom / ratio);
    out.add(geometry.toPageRect(viewRect));
  }
  return out;
}

/// Coarse connected-component clustering of the changed-pixel mask: bins
/// pixels into [cellSize] cells, unions 4-connected occupied cells, and
/// returns each component's bounding box in raster pixels.
List<Rect> _clusterRegions(
    Uint8List changed, int width, int height, int cellSize) {
  if (width == 0 || height == 0) return const [];
  final gw = (width + cellSize - 1) ~/ cellSize;
  final gh = (height + cellSize - 1) ~/ cellSize;
  final occ = List<bool>.filled(gw * gh, false);
  for (var y = 0; y < height; y++) {
    final row = y * width;
    final cy = (y ~/ cellSize) * gw;
    for (var x = 0; x < width; x++) {
      if (changed[row + x] != 0) occ[cy + x ~/ cellSize] = true;
    }
  }
  final parent = List<int>.generate(gw * gh, (i) => i);
  int find(int a) {
    while (parent[a] != a) {
      parent[a] = parent[parent[a]];
      a = parent[a];
    }
    return a;
  }

  void union(int a, int b) {
    final ra = find(a), rb = find(b);
    if (ra != rb) parent[ra] = rb;
  }

  for (var gy = 0; gy < gh; gy++) {
    for (var gx = 0; gx < gw; gx++) {
      final c = gy * gw + gx;
      if (!occ[c]) continue;
      if (gx + 1 < gw && occ[c + 1]) union(c, c + 1);
      if (gy + 1 < gh && occ[c + gw]) union(c, c + gw);
    }
  }
  final boxes = <int, List<int>>{}; // root -> [minGx, minGy, maxGx, maxGy]
  for (var gy = 0; gy < gh; gy++) {
    for (var gx = 0; gx < gw; gx++) {
      final c = gy * gw + gx;
      if (!occ[c]) continue;
      final r = find(c);
      final b = boxes[r];
      if (b == null) {
        boxes[r] = [gx, gy, gx, gy];
      } else {
        b[0] = math.min(b[0], gx);
        b[1] = math.min(b[1], gy);
        b[2] = math.max(b[2], gx);
        b[3] = math.max(b[3], gy);
      }
    }
  }
  final rects = <Rect>[
    for (final b in boxes.values)
      Rect.fromLTRB(
        (b[0] * cellSize).toDouble(),
        (b[1] * cellSize).toDouble(),
        math.min(width, (b[2] + 1) * cellSize).toDouble(),
        math.min(height, (b[3] + 1) * cellSize).toDouble(),
      )
  ];
  rects.sort((a, b) {
    final c = a.top.compareTo(b.top);
    return c != 0 ? c : a.left.compareTo(b.left);
  });
  return rects;
}
