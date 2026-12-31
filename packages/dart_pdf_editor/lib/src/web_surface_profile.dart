import 'dart:typed_data';

import 'package:pdf_cos/pdf_cos.dart' show CosInteger;
import 'package:pdf_graphics/pdf_graphics.dart';

import 'font_substitution.dart';
import 'tiled_cell_merge.dart';

/// One substring painted by the worker-owned Canvas2D text surface.
///
/// [x] is measured in the same device-font units as
/// [PdfCanvas2dTextLayout.unitsPerEm]. Scaling both by the reciprocal places
/// the substring at its PDF advance in em space - centred in the slot the PDF
/// gives it when the substitute draws it narrower ([pdfFitSubstitutedPiece]).
class PdfCanvas2dTextPart {
  const PdfCanvas2dTextPart(this.text, this.x, {this.scaleX = 1});

  final String text;
  final double x;

  /// The horizontal squeeze to paint [text] under, about [x]: below 1 when the
  /// substitute draws it wider than the PDF's slot for it, 1 otherwise.
  final double scaleX;
}

/// Exact-placement plan for a substituted Canvas2D text run.
class PdfCanvas2dTextLayout {
  const PdfCanvas2dTextLayout(this.unitsPerEm, this.parts);

  final double unitsPerEm;
  final List<PdfCanvas2dTextPart> parts;
}

/// How far a character shaped inside one part may sit from the offset the PDF
/// gives it before the part is cut there and the next one starts on its own
/// offset.
const double _canvas2dPlacementToleranceEm = 0.02;

/// Plans substituted text at the PDF's own per-character advances.
///
/// Matching only [PdfTextRun.width] pins a run's endpoints but lets a fallback
/// font distribute every interior glyph by its own metrics. That is visibly
/// wrong when (for example) unembedded Century Gothic is painted with
/// Helvetica. [measureText] measures one character in the active Canvas2D font;
/// the returned plan applies one uniform horizontal glyph scale while placing
/// each mismatched character at its PDF offset. That scale weighs the
/// substitute's glyphs against the widths the PDF gives the same glyphs -
/// [PdfTextRun.glyphWidthAt], the pen step less the spacing that follows it -
/// so a run set with a large Tc opens its gaps instead of stretching its
/// glyphs across them. A word is painted in the longest pieces that stay
/// within 0.02 em of the PDF's own offsets, so one the substitute agrees with
/// is painted whole and keeps its shaping and kerning.
/// Font-family substitution is responsible for compatible glyph proportions.
/// Where it cannot supply them, each piece is fitted to the slot the PDF gives
/// it ([pdfFitSubstitutedPiece]): centred when narrower, so the difference is
/// shared out either side of it rather than left as a gap inside the word, and
/// squeezed when wider, so it does not run into its neighbour.
///
/// Returns null for missing/malformed offsets, all-whitespace text, or scripts
/// that need joining, reordering, combining, or multi-code-unit shaping. Those
/// keep the established whole-run Canvas2D path.
PdfCanvas2dTextLayout? pdfCanvas2dTextLayout(
  PdfTextRun run,
  double Function(String text) measureText,
) {
  final text = run.text;
  final offsets = run.charOffsets;
  if (text.isEmpty ||
      !run.width.isFinite ||
      run.width <= 0 ||
      offsets == null ||
      offsets.length != text.length + 1 ||
      !_canvas2dPlaceableRun(text)) {
    return null;
  }
  var previous = double.negativeInfinity;
  for (final offset in offsets) {
    if (!offset.isFinite || offset < previous) return null;
    previous = offset;
  }

  final widths = <int, double>{};
  double widthOf(int codeUnit) => widths.putIfAbsent(codeUnit, () {
        final width = measureText(String.fromCharCode(codeUnit));
        return width.isFinite && width >= 0 ? width : double.nan;
      });

  var natural = 0.0;
  var advance = 0.0;
  for (var i = 0; i < text.length; i++) {
    final codeUnit = text.codeUnitAt(i);
    if (_canvas2dTrimWhitespace(codeUnit)) continue;
    final width = widthOf(codeUnit);
    if (!width.isFinite) return null;
    // The glyph's own width, not the pen's step across it: the step carries
    // the run's Tc, and scaling shapes by it stretches a spaced digit to fill
    // the gap instead of leaving the gap open.
    final glyphWidth = run.glyphWidthAt(i, 1);
    if (glyphWidth == null) return null;
    natural += width;
    advance += glyphWidth;
  }
  if (natural <= 0 || advance <= 0) return null;

  final unitsPerEm = natural / advance;
  if (!unitsPerEm.isFinite || unitsPerEm <= 0) return null;
  final parts = <PdfCanvas2dTextPart>[];
  var start = 0;
  while (start < text.length) {
    if (_canvas2dTrimWhitespace(text.codeUnitAt(start))) {
      start++;
      continue;
    }
    var end = start + 1;
    while (
        end < text.length && !_canvas2dTrimWhitespace(text.codeUnitAt(end))) {
      end++;
    }
    // Cut the word into the longest pieces the browser can shape tight without
    // a character landing more than 0.02 em from its own PDF offset, each
    // painted at the offset of its first character. A word the substitute
    // already agrees with stays whole; a disagreement - the substitute's own
    // drift, or a Tc the shaped text does not carry - is spent at a cut
    // instead of accumulating across the word.
    var piece = start;
    var shaped = 0.0;
    void addPart(int to) {
      // The PDF's width for the piece: to the end of its last glyph, not to
      // the next pen position, so the spacing after it stays a gap.
      final slot =
          offsets[to - 1] - offsets[piece] + run.glyphWidthAt(to - 1, 1)!;
      final fit =
          pdfFitSubstitutedPiece(slot: slot, drawn: shaped / unitsPerEm);
      parts.add(PdfCanvas2dTextPart(
        text.substring(piece, to),
        (offsets[piece] + fit.shift) * unitsPerEm,
        scaleX: fit.scaleX,
      ));
    }

    for (var i = start; i < end; i++) {
      if (i > piece &&
          (shaped / unitsPerEm - (offsets[i] - offsets[piece])).abs() >
              _canvas2dPlacementToleranceEm) {
        addPart(i);
        piece = i;
        shaped = 0;
      }
      shaped += widthOf(text.codeUnitAt(i));
    }
    addPart(end);
    start = end;
  }
  return parts.isEmpty ? null : PdfCanvas2dTextLayout(unitsPerEm, parts);
}

bool _canvas2dPlaceableRun(String text) {
  for (final codeUnit in text.codeUnits) {
    if (!_canvas2dPlaceableChar(codeUnit)) return false;
  }
  return true;
}

bool _canvas2dPlaceableChar(int codeUnit) =>
    (codeUnit >= 0x20 && codeUnit <= 0x2FF && codeUnit != 0x7F) ||
    (codeUnit >= 0x370 && codeUnit <= 0x482) ||
    (codeUnit >= 0x48A && codeUnit <= 0x52F) ||
    (codeUnit >= 0x2010 && codeUnit <= 0x2027) ||
    (codeUnit >= 0x2030 && codeUnit <= 0x205E) ||
    (codeUnit >= 0x20A0 && codeUnit <= 0x20BF) ||
    (codeUnit >= 0x2100 && codeUnit <= 0x23FF) ||
    (codeUnit >= 0x2460 && codeUnit <= 0x27BF) ||
    (codeUnit >= 0x3000 && codeUnit <= 0x3098) ||
    (codeUnit >= 0x309B && codeUnit <= 0x30FF) ||
    (codeUnit >= 0x3400 && codeUnit <= 0x4DBF) ||
    (codeUnit >= 0x4E00 && codeUnit <= 0x9FFF) ||
    (codeUnit >= 0xAC00 && codeUnit <= 0xD7A3) ||
    (codeUnit >= 0xF900 && codeUnit <= 0xFAFF) ||
    (codeUnit >= 0xFF01 && codeUnit <= 0xFFEE);

bool _canvas2dTrimWhitespace(int codeUnit) =>
    (codeUnit >= 0x09 && codeUnit <= 0x0D) ||
    codeUnit == 0x20 ||
    codeUnit == 0x85 ||
    codeUnit == 0xA0 ||
    codeUnit == 0x1680 ||
    (codeUnit >= 0x2000 && codeUnit <= 0x200A) ||
    codeUnit == 0x2028 ||
    codeUnit == 0x2029 ||
    codeUnit == 0x202F ||
    codeUnit == 0x205F ||
    codeUnit == 0x3000 ||
    codeUnit == 0xFEFF;

/// Canvas2D equivalent of Skia's zero-width hairline policy.
///
/// [hairlineWidth] is one device pixel expressed in PDF page units. A stroke
/// narrower than that is widened to it - left literal, Canvas2D attenuates it
/// to a pale sub-pixel line - and anything wider keeps its width, so a
/// 0.72 pt line grows with the zoom like it does in [CanvasPdfDevice].
double pdfCanvas2dStrokeWidth(double width, double hairlineWidth) =>
    width < hairlineWidth ? hairlineWidth : width;

/// Highest full-page backing ratio used by the worker-owned DOM surface.
///
/// Past this point a visible-region overlay is cheaper than resizing and
/// committing the whole page. An A3 scan at 3x is roughly nine million canvas
/// pixels even though the viewport exposes only about one megapixel.
const double pdfWebSurfaceBaseMaxPixelRatio = 2;

/// Caps the retained full-page surface; deep zoom is supplied by a region.
double pdfWebSurfaceBasePixelRatio(double desired) =>
    desired.clamp(0.0, pdfWebSurfaceBaseMaxPixelRatio).toDouble();

/// Chooses a backing size for a live worker-owned page canvas.
///
/// A focused page tracks the requested size in both directions. CSS
/// downsampling a denser Canvas2D backing attenuates one-device-pixel PDF
/// hairlines; on real CAD pages that made a zoom-out visibly lighter than the
/// same scale rendered directly. A cache-window neighbour still keeps its
/// existing size until it becomes focused, so its off-screen update cannot
/// become the action's final visual change.
(int, int) pdfRetainedWebSurfaceDimensions(
  (int, int)? current,
  (int, int) desired, {
  required bool focused,
}) {
  if (current == null) return desired;
  return focused ? desired : current;
}

/// Converts the renderer's premultiplied image pixels to Canvas ImageData's
/// straight-alpha RGBA representation.
///
/// Opaque scans take the cheap copy-only path. Partially transparent pixels
/// are unpremultiplied with nearest-integer rounding; fully transparent RGB is
/// canonicalized to zero because its hidden colour cannot affect rendering.
Uint8ClampedList pdfCanvas2dStraightRgba(PdfDecodedPixels pixels) {
  final expected = pixels.width * pixels.height * 4;
  if (pixels.width <= 0 ||
      pixels.height <= 0 ||
      pixels.rgba.length != expected) {
    throw RangeError('decoded RGBA length does not match image dimensions');
  }
  final result = Uint8ClampedList.fromList(pixels.rgba);
  for (var offset = 0; offset < result.length; offset += 4) {
    final alpha = result[offset + 3];
    if (alpha == 255) continue;
    if (alpha == 0) {
      result[offset] = 0;
      result[offset + 1] = 0;
      result[offset + 2] = 0;
      continue;
    }
    for (var channel = 0; channel < 3; channel++) {
      final straight = (result[offset + channel] * 255 + alpha ~/ 2) ~/ alpha;
      result[offset + channel] = straight > 255 ? 255 : straight;
    }
  }
  return result;
}

/// Whether [pixels] can be handed to Canvas ImageData without
/// unpremultiplication.
bool pdfCanvas2dPixelsAreOpaque(PdfDecodedPixels pixels) {
  final expected = pixels.width * pixels.height * 4;
  if (pixels.width <= 0 ||
      pixels.height <= 0 ||
      pixels.rgba.length != expected) {
    return false;
  }
  for (var offset = 3; offset < pixels.rgba.length; offset += 4) {
    if (pixels.rgba[offset] != 255) return false;
  }
  return true;
}

/// Describes a command transcript accepted by the deliberately narrow
/// worker-owned Canvas2D renderer, or null when the established renderer must
/// stay visible.
///
/// [allowUndecodedImages] is only for the worker's preflight pass. The worker
/// then decodes every admitted image and reruns the strict check before it
/// resizes or paints the destination surface.
({bool hasImages, bool needsImageDecode})? pdfBrowserPageSurfaceProfile(
  List<PdfRenderCommand> commands, {
  bool allowUndecodedImages = false,
}) {
  var hasImages = false;
  var needsImageDecode = false;
  // Whether each open scope, and the one being read, has a clip this painter
  // can only antialias.
  final softClips = <bool>[];
  var softClip = false;
  for (final command in commands) {
    switch (command) {
      case PdfSaveCommand():
        softClips.add(softClip);
      case PdfRestoreCommand():
        if (softClips.isNotEmpty) softClip = softClips.removeLast();
      case PdfDrawTiledCellCommand(:final cellCommands):
        if (pdfCanvas2dMergedCell(command) != null) continue;
        final cell = pdfBrowserPageSurfaceProfile(cellCommands,
            allowUndecodedImages: allowUndecodedImages);
        // An image inside a cell is not reached by the worker's decode pass,
        // and a repeated antialiased clip shows its outline at every repeat.
        if (cell == null || cell.hasImages || _hasSoftClip(cellCommands)) {
          return null;
        }
      case PdfFillPathCommand() || PdfStrokePathCommand():
        continue;
      case PdfClipPathCommand(:final path, :final rule):
        if (pdfCanvas2dClipRects(path, rule) == null) softClip = true;
      // A region replay restates the ordinary blend mode for every scope, and
      // producers switch overprint off as often as on. Neither changes a pixel.
      case PdfSetBlendModeCommand(mode: PdfBlendMode.normal):
      case PdfSetOverprintCommand(fill: false, stroke: false):
        continue;
      case PdfDrawTextCommand(:final run):
        if (run.invisible) continue;
        if (run.gradient != null || run.strokeColor != null || !run.fill) {
          return null;
        }
      case PdfDrawImageCommand(:final request):
        hasImages = true;
        // Pictures cut into pieces by clips would show a seam at every cut.
        if (softClip) return null;
        if (request.isStencil || !request.alpha.isFinite) return null;
        final decoded = request.decoded;
        if (decoded == null) {
          if (!allowUndecodedImages) return null;
          needsImageDecode = true;
          continue;
        }
        final pixels = decoded.width * decoded.height;
        if (decoded.width <= 0 ||
            decoded.height <= 0 ||
            decoded.width > 16384 ||
            decoded.height > 16384 ||
            pixels > 64 * 1024 * 1024 ||
            decoded.rgba.length != pixels * 4) {
          return null;
        }
      default:
        return null;
    }
  }
  return (hasImages: hasImages, needsImageDecode: needsImageDecode);
}

/// Source pixels a page's images may hold in total before
/// [pdfWorkerRasterProfile] leaves the page to the engine.
///
/// A logo or a stamp costs the worker a millisecond per tile. A scanned
/// underlay would be decoded whole for every tile that touches it.
const int pdfWorkerRasterMaxImagePixels = 1 << 20;

/// [pdfBrowserPageSurfaceProfile] for a raster the worker paints and hands
/// back, null when the engine must paint it. The page view asks before it
/// waits for the worker and the worker asks before it paints.
({bool hasImages, bool needsImageDecode})? pdfWorkerRasterProfile(
    List<PdfRenderCommand> commands) {
  final profile =
      pdfBrowserPageSurfaceProfile(commands, allowUndecodedImages: true);
  if (profile == null || !profile.hasImages) return profile;
  var pixels = 0;
  for (final command in commands) {
    if (command is! PdfDrawImageCommand) continue;
    final request = command.request;
    final width =
        _declaredExtent(request, 'Width', 'W') ?? request.decodedWidth;
    final height =
        _declaredExtent(request, 'Height', 'H') ?? request.decodedHeight;
    if (width == null || height == null) return null;
    pixels += width * height;
    if (pixels > pdfWorkerRasterMaxImagePixels) return null;
  }
  return profile;
}

int? _declaredExtent(PdfImageRequest request, String key, String shortKey) {
  final dict = request.stream.dictionary;
  final value = dict[key] ?? dict[shortKey];
  return value is CosInteger ? value.value : null;
}

bool _hasSoftClip(List<PdfRenderCommand> commands) => commands.any((command) =>
    command is PdfClipPathCommand &&
    pdfCanvas2dClipRects(command.path, command.rule) == null);

/// [mergeTiledCell] under this painter's rules, null when the cell has to be
/// painted repeat by repeat.
PdfMergedCell? pdfCanvas2dMergedCell(
  PdfDrawTiledCellCommand command, {
  double hairlineWidth = 1,
}) =>
    mergeTiledCell(
      command,
      paintedWidth: (width) => width < hairlineWidth ? 0 : width,
      needsFloor: (fill) =>
          fill.alpha >= 1 &&
          pdfThinRectFill(
                  fill.path, pdfThinRectFillMaxThickness * hairlineWidth) !=
              null,
    );

/// The clip [path] as `left, bottom, right, top` rectangles in page space, or
/// null when it is not made of rectangles.
///
/// Canvas2D always antialiases a clip and the engine painter never does
/// ([CanvasPdfDevice.clipPath]). A rectangle's edges can be moved to whole
/// device pixels, which makes the two agree; any other clip has softer edges
/// here, and [pdfBrowserPageSurfaceProfile] limits what may be drawn in one.
/// Under the even-odd rule overlapping
/// rectangles leave holes, which a union would fill.
List<double>? pdfCanvas2dClipRects(PdfPath path, PdfFillRule rule) {
  final rects = pdfPathAxisAlignedRects(path);
  if (rects == null || rects.isEmpty) return null;
  if (rule == PdfFillRule.evenOdd && rects.length != 4) return null;
  return rects;
}

/// Whether [commands] fit the deliberately narrow worker-owned Canvas2D
/// prototype.
///
/// Keep this check pure and run it over the complete transcript before the web
/// device resizes or paints its canvas. Returning false is the correctness
/// boundary: [PdfPageView] exposes the established Flutter renderer instead.
bool supportsPdfTextPageSurface(
  List<PdfRenderCommand> commands, {
  bool allowUndecodedImages = false,
}) =>
    pdfBrowserPageSurfaceProfile(
      commands,
      allowUndecodedImages: allowUndecodedImages,
    ) !=
    null;
