import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter/painting.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:pdf_graphics/pdf_graphics.dart';

import 'budgeted_cache.dart';
import 'canvas_path_cache.dart';
import 'dash_path.dart';
import 'font_substitution.dart';
import 'image_decoder.dart';
import 'perf_log.dart';
import 'region_replay_index.dart' show pdfRenderPathBounds;
import 'tiled_cell_merge.dart';
import 'vertex_indices.dart';

const _redToAlpha = <double>[
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  1,
  0,
  0,
  0,
  0,
];

/// Paints interpreter callbacks onto a Flutter [Canvas].
///
/// Expects the canvas to be set up in page space (PDF user space, y-up); the
/// renderer applies the global y-flip. Text is drawn with substituted system
/// fonts, horizontally scaled to the PDF's own metrics, until the font
/// engine produces real glyph outlines. Images must be pre-decoded into
/// [images] (painting is synchronous).
class CanvasPdfDevice
    implements
        PdfDevice,
        PdfTiledCellSink,
        PdfTextBatchSink,
        PdfTransparencyGroupDevice {
  CanvasPdfDevice(
    this.canvas, {
    this.images = const {},
    this.pixelRatio = 1,
    this.fixedScale = true,
    this.pathCache,
    this.cullBounds,
  });

  /// Reuses native path geometry when replaying an immutable retained scene.
  /// Direct interpretation leaves this null because its paths are one-shot.
  final PdfCanvasPathCache? pathCache;

  /// Optional page-space (y-up) culling rectangle for region replay.
  ///
  /// When set, large disjoint hairline runs (`PdfInterpreter.coalesceHairlineStrokes`)
  /// filter out segments completely outside [cullBounds] before drawing, so a
  /// tile on an ultra-wide sheet only submits the segments that overlap it.
  final PdfRect? cullBounds;

  final Canvas canvas;

  /// Device pixels per page unit at the scale this device is painting for.
  ///
  /// Only used to floor stroke widths at one device pixel (see
  /// [strokeWidthFor]). 1 is the identity assumption for a picture recorded
  /// without a known target scale.
  ///
  /// 0 (or any non-positive value) turns the floor off, which is what a
  /// picture that is deliberately replayed at *several* scales wants when its
  /// widths are meaningful page-space measurements rather than "as thin as the
  /// device can draw" - the annotation appearance picture (#660).
  final double pixelRatio;

  /// Whether this recording is destined for one known output scale
  /// ([pixelRatio]).
  ///
  /// When true (default), [strokeWidthFor] decides once per stroke whether to
  /// emit a zero-width hairline (`width * pixelRatio < 1`) or the true page
  /// width — one single draw call, zero overhead.
  ///
  /// When false (a scale-free `ui.Picture` recorded without a target scale and
  /// replayed at arbitrary zoom ratios), an opaque idempotent stroke in the
  /// `[thinStrokeTrueWidthMin, 1)` recorded-pixel band keeps its true width and
  /// gains a hairline overlay so it both stays >= 1 device pixel zoomed out and
  /// grows with zoom when magnified.
  final bool fixedScale;

  /// Narrowest sub-pixel stroke, in recorded device pixels (page units at
  /// [pixelRatio] 1), that keeps its true width under a hairline overlay when
  /// [fixedScale] is false. Anything thinner stays a plain hairline.
  static double thinStrokeTrueWidthMin = 0.25;

  /// Stroke width to paint, never thinner than one device pixel.
  ///
  /// Skia paints a stroke narrower than a pixel as a one-pixel line with its
  /// **alpha scaled down** by the sub-pixel width, rather than as a true
  /// sub-pixel band. Faithful to Skia, but not to the page: CAD and schematic
  /// producers emit 0.06 pt / 0.12 pt lines meaning "hairline", and those came
  /// out at ~6% and ~12% opacity - the pale, washed-out linework this floor
  /// fixes. Reference viewers paint them as solid one-pixel lines.
  ///
  /// A width of 0 arrives here unchanged from the interpreter and is floored
  /// the same way, which is PDF 32000-1 8.4.3.2's "thinnest line that can be
  /// rendered at device resolution: 1 device pixel" - and, unlike the old
  /// user-space resolution, it stays one pixel at every zoom.
  ///
  /// Every stroke goes through this, text included: an outlined glyph
  /// (rendering modes 1/2/5/6) is linework, and a `0 w` stroked run used to
  /// read as blank paper for exactly the reason above (#912).
  @visibleForTesting
  double strokeWidthFor(double width) {
    if (pixelRatio <= 0) return width;
    // 0 is Skia's hairline: exactly one device pixel at *any* canvas
    // transform, at full alpha. That matters because a recorded picture is
    // replayed at several ratios (base raster, deep-zoom detail patch,
    // retained scene), so a page-space floor baked at record time would be
    // right for one of them and too thick for the rest. A hairline is correct
    // for all of them.
    return width * pixelRatio < 1 ? 0 : width;
  }

  /// The engine cap for PDF line cap [cap] (§8.4.3.3) on a stroke painted
  /// [paintedWidth] wide - the width after [strokeWidthFor].
  ///
  /// A round cap on a hairline (painted width 0) becomes a square cap.
  /// Impeller paints **nothing** for a zero-width round-capped stroke once the
  /// canvas scale passes about 5x (butt and square are unaffected at every
  /// scale), and [strokeWidthFor] turns every sub-pixel stroke into exactly
  /// that hairline. So a CAD table ruled in 0.36 pt `1 J` lines lost every
  /// line in its deep-zoom tiles while the closed rectangles around it, which
  /// have no caps, still drew. On a one-pixel hairline the two caps reach the
  /// same half pixel past each end, so this changes nothing visible elsewhere.
  @visibleForTesting
  static StrokeCap strokeCapFor(int cap, double paintedWidth) => switch (cap) {
        1 => paintedWidth <= 0 ? StrokeCap.square : StrokeCap.round,
        2 => StrokeCap.square,
        _ => StrokeCap.butt,
      };

  /// Darkens small glyph fills so their stems read as ink rather than haze
  /// (#912). **Off by default** - a deliberate deviation from exact coverage.
  ///
  /// A text stem at ordinary reading sizes is thinner than a device pixel: at
  /// 1 px/pt, a 12 pt face draws stems around 0.7 px wide. Exact analytic
  /// coverage therefore *correctly* paints them as ~40% grey spread over two
  /// columns, which is why a page of body text measures a mean ink luminance
  /// of ~154 against the ~80 a hinted rasterizer produces. We match pdf.js to
  /// within 1% on that measure, and both look washed out next to Okular.
  ///
  /// Okular is not more accurate - it is deliberately *less* so. FreeType
  /// grid-fits (hints) each outline, snapping stems onto whole pixel columns.
  /// Nothing in Flutter will do that for us: Skia's glyph atlas does not hint
  /// either (measured - its 12 pt coverage is *lighter* than our path fills),
  /// so switching text APIs cannot buy it back. Grid-fitting would have to be
  /// implemented over our own outlines, which is its own project.
  ///
  /// What this does instead is raise the coverage curve, by compositing the
  /// same shape a second time: source-over of coverage c over itself at alpha
  /// a yields `1 - (1 - c)(1 - a*c)`, so a 0.35 stem reaches 0.58 while a
  /// fully covered pixel stays at 1. That is a gamma on coverage, the same
  /// correction Skia applies through its text contrast LUT for glyphs it
  /// rasterizes itself - and, unlike widening the outline, it does not move
  /// the glyph's edges.
  ///
  /// Dilating instead (stroking the fill to widen stems, FreeType's CFF
  /// approach) was measured first and rejected: it spread ink into 47% more
  /// pixels while mean ink luminance moved only 153.8 -> 152.4, i.e. it made
  /// text fatter and hazier rather than darker.
  static bool glyphStemDarkening = false;

  /// Alpha of the second composite, at or below [glyphStemDarkeningMinEm].
  static double glyphStemDarkeningAlpha = 1;

  /// Em size, in device pixels, at and below which the full
  /// [glyphStemDarkeningAlpha] applies.
  static double glyphStemDarkeningMinEm = 12;

  /// Em size, in device pixels, at and above which no darkening applies -
  /// display sizes resolve their own stems and must stay exact.
  static double glyphStemDarkeningMaxEm = 28;

  /// Whether any global text-painting flag makes output depend on [pixelRatio]
  /// beyond stroke widths and thin-rect fills.
  static bool get hasScaleDependentTextOptions =>
      glyphStemDarkening || batchEmbeddedTextOutlines;

  /// The second composite's alpha for a glyph run whose em measures
  /// [emPageUnits] in page units, or 0 when the run must stay exact.
  ///
  /// Like [strokeWidthFor] this is a *device*-space rule, and [pixelRatio] 0 -
  /// the scale-independent annotation picture (#660) - disables it, because a
  /// size threshold cannot be evaluated for a picture with no fixed output
  /// scale.
  @visibleForTesting
  double glyphDarkeningFor(double emPageUnits) {
    if (!glyphStemDarkening || pixelRatio <= 0) return 0;
    final emDevice = emPageUnits * pixelRatio;
    if (emDevice >= glyphStemDarkeningMaxEm || emDevice <= 0) return 0;
    if (emDevice <= glyphStemDarkeningMinEm) return glyphStemDarkeningAlpha;
    // linear taper between the two thresholds
    return glyphStemDarkeningAlpha *
        (glyphStemDarkeningMaxEm - emDevice) /
        (glyphStemDarkeningMaxEm - glyphStemDarkeningMinEm);
  }

  /// Whether [run]'s fill may be composited twice without changing what an
  /// already-opaque pixel resolves to.
  ///
  /// A translucent fill would darken its whole body, not just its edges; a
  /// blend mode or knockout would apply itself twice; and a gradient would be
  /// re-evaluated. All three keep exact coverage.
  bool _canDarkenGlyphFill(PdfTextRun run) =>
      run.gradient == null &&
      run.fillAlpha >= 1 &&
      _fillElementBlend == BlendMode.srcOver;

  /// Decoded images keyed by [pdfImageKey] — stream identity for XObjects,
  /// value identity for inline images.
  final Map<Object, ui.Image> images;

  /// Process-wide cache of laid-out substituted-text painters. Shaping is the
  /// dominant paint-pass cost and the same runs recur across pages and
  /// re-renders, so this is shared by every render (like the decoded-image
  /// cache). Keyed by [_RunLayoutKey] - (text, font, colour, spacing, and the
  /// pen offsets of an exactly placed run); bounded by entry count, evicting
  /// the least-recently-used layout and disposing its painter. Registered with
  /// [PdfCacheRegistry] so a memory-pressure signal reaches it too (it used to
  /// be deaf to pressure); [clearTextLayoutCache] drops it on demand.
  static final PdfBudgetedCache<_RunLayoutKey, _TextLayout> _textCache =
      PdfBudgetedCache<_RunLayoutKey, _TextLayout>(
    maxEntries: 2048,
    disposer: (layout) => layout.dispose(),
    clearsUnderMemoryPressure: true,
    debugLabel: 'text-layout',
  );

  /// Per-character layout cache backing [perGlyphSubstitutedText] (#454): a
  /// single laid-out [TextPainter] per (character, font, colour). A run of
  /// unique labels shares the same handful of digits/letters, so this hits
  /// near-100% where the run cache misses every time. Small (an alphabet, not a
  /// corpus of runs), so its bound is generous and it rarely evicts - which also
  /// keeps the transient composed runs that reference it safe.
  static final PdfBudgetedCache<String, _TextLayout> _glyphCache =
      PdfBudgetedCache<String, _TextLayout>(
    maxEntries: 4096,
    disposer: (layout) => layout.dispose(),
    clearsUnderMemoryPressure: true,
    debugLabel: 'glyph-layout',
  );

  /// Word pieces [_buildPlacedLayout] shapes whole, shared across runs. A piece
  /// is laid out without Tc/Tw, so it depends only on its text and what
  /// [_glyphLayout]'s key covers - and prose set one line per run repeats its
  /// words line after line, where the run cache (keyed on the whole line and
  /// its offsets) misses every new line.
  ///
  /// Bounded by entry count alone, and small: a laid-out word holds ~10-15 KB
  /// of native paragraph memory, and at this size the pieces it keeps are
  /// mostly ones live run layouts hold anyway. Sharing them is a net saving -
  /// the text caches of 40 pages of real prose held 169 MB native instead of
  /// 313 MB. No weigher, deliberately: a weighted insert asks
  /// [PdfCacheRegistry] to enforce the process budget, whose hard trim may drop
  /// the entry just inserted before the caller has retained it.
  static final PdfBudgetedCache<String, _TextLayout> _pieceCache =
      PdfBudgetedCache<String, _TextLayout>(
    maxEntries: 1024,
    disposer: (layout) => layout.dispose(),
    clearsUnderMemoryPressure: true,
    debugLabel: 'piece-layout',
  );

  /// Compose substituted-font runs from cached per-character layouts instead of
  /// shaping the whole run (#454). Unique labels (which miss the run cache and
  /// re-shape every time - the replay-bound CAD pathology) then reuse
  /// per-character shaping and drop toward the warm-cache floor. Restricted to
  /// pure-fill runs whose text has no kernable adjacency (see [_composableRun]);
  /// everything else keeps whole-run shaping. On by default: a real-Chrome probe
  /// across Helvetica/Arial/Courier put the composed-vs-whole-run pixel diff at
  /// 0% for every run this gate admits (kerning-pair uppercase words, the only
  /// divergent case, are excluded), so the speed-up carries no fidelity cost.
  static bool perGlyphSubstitutedText = true;

  /// Whether a label the substitute agrees with is drawn as one paragraph
  /// ([_wholeLabel]) rather than one per word - off only for the reference
  /// side of a pixel comparison.
  @visibleForTesting
  static bool debugWholeLabels = true;

  /// Place substituted glyphs at the PDF's own per-character pen offsets
  /// ([PdfTextRun.charOffsets]) instead of letting the substitute distribute
  /// them (#649).
  ///
  /// The uniform horizontal scale that makes a substituted run's total advance
  /// match the PDF pins the run's two endpoints and nothing in between, so
  /// interior glyphs land wherever the substitute's own advances put them -
  /// measured at up to 4.4pt of drift on a 77-character 12pt Helvetica line,
  /// zero at both ends and worst mid-run. Everything geometric (selection
  /// bands, search highlights, markup placed over a selection, content-element
  /// hit boxes) derives from the PDF's advances, so all of it reads as offset
  /// against the drawn glyphs by that much.
  ///
  /// Placing each character at its own offset makes the interior correct by
  /// construction. It drops the substitute's cross-character kerning, which is
  /// the point: a PDF expresses its kerning as TJ adjustments, those are
  /// already in the offsets, and the substitute's own kerning is error.
  static bool exactSubstitutedGlyphPlacement = true;

  /// Coalesces adjacent embedded-outline text fills into one canvas path.
  ///
  /// A PDF frequently emits one text-show operator per short label. On the web
  /// that otherwise becomes hundreds of Dart-to-CanvasKit `drawPath` calls;
  /// same-colour opaque srcOver fills are order-independent and can share one
  /// path without changing their page-space geometry. This remains opt-in:
  /// Skia can rasterize a large combined path a few edge pixels differently
  /// from separate paths even when their bounds do not overlap. The retained
  /// replay layer must remain pixel-identical to direct interpretation by
  /// default; benchmarks can enable this while evaluating a stricter gate.
  @visibleForTesting
  static bool batchEmbeddedTextOutlines = false;

  /// Em-space [ui.Path] per embedded-glyph outline, keyed by outline identity.
  /// An [Expando] ties each entry to its [PdfPath]'s lifetime (the font's own
  /// outline cache), so it needs no bound and frees with the font.
  static final _glyphPaths = Expando<ui.Path>('glyphUiPaths');

  /// A hairline run's segments as `PointMode.lines` pairs, keyed by its path
  /// ([_hairlineSegments]); an empty list marks a path that is not one.
  static final _hairlinePairs = Expando<Float32List>('hairlinePairs');

  /// Per-256-segment AABBs (`minX, minY, maxX, maxY`) for large hairline
  /// `Float32List`s, keyed by the points buffer so zoomed tile replays skip
  /// off-tile chunks in O(chunks) instead of scanning every segment.
  static final _hairlineChunks = Expando<Float32List>('hairlineChunks');
  static const _hairlineChunkFloats = 1024; // 256 segments * 4 floats

  /// Cached axis-aligned rectangle check for [clipPath] ([_rectOf]), keyed by
  /// [PdfPath] identity. [_notARect] caches negative results.
  static final _pathRects = Expando<Object>('pathRects');
  static const _notARect = Object();

  /// Cached [pdfThinRectFill] lookup keyed by [PdfPath] identity and threshold.
  static final _thinRectCache = Expando<_ThinRectCacheEntry>('thinRectCache');

  /// Cached [mergeTiledCell] reduction keyed by [PdfDrawTiledCellCommand]
  /// identity and [pixelRatio].
  static final _mergedCellCache =
      Expando<_MergedCellCacheEntry>('mergedCellCache');

  /// Cached [repeatHairlines] pairs for a [PdfMergedCellLayer], so zoomed tile
  /// replays do not rebuild the full grid's hatch lines on every tile.
  static final _repeatedHairlinesCache =
      Expando<Float32List>('repeatedHairlinesCache');

  /// Drops every cached text layout (memory pressure / tests). The
  /// decoded-image cache ([PdfImageCache]) is separate.
  static void clearTextLayoutCache() {
    _textCache.clear();
    _glyphCache.clear();
    _pieceCache.clear();
  }

  /// Number of cached text layouts — test hook.
  @visibleForTesting
  static int get debugTextLayoutCacheLength => _textCache.length;

  /// Number of cached per-character glyph layouts — test hook (#454).
  @visibleForTesting
  static int get debugGlyphLayoutCacheLength => _glyphCache.length;

  /// Number of cached word-piece layouts — test hook.
  @visibleForTesting
  static int get debugPieceLayoutCacheLength => _pieceCache.length;

  /// Within-replay substituted-text shaping split (#454). [debugTextShapeUs] is
  /// the time spent in cache-miss `TextPainter` layout — the "shaping" the
  /// replay-bound CAD pages are made of — and [debugTextShapeMiss]/
  /// [debugTextShapeHit] are the run-cache miss/hit counts (unique labels miss,
  /// which is the whole problem). Only written while [PdfPerfLog.enabled]; the
  /// replay caller resets before a replay and reads after. Static because the
  /// device is constructed fresh per replay.
  static int debugTextShapeUs = 0;
  static int debugTextShapeMiss = 0;
  static int debugTextShapeHit = 0;
  static int debugTextPainterBuilds = 0;

  /// Zeroes the shaping accumulators before a measured replay.
  static void debugResetTextShape() {
    debugTextShapeUs = 0;
    debugTextShapeMiss = 0;
    debugTextShapeHit = 0;
    debugTextPainterBuilds = 0;
  }

  /// Ordered fallbacks used for normal substituted text — test hook.
  @visibleForTesting
  static List<String> get debugDefaultFontFallbacks => _defaultFontFallbacks;

  @visibleForTesting
  static List<String> get debugSymbolFontFallbacks => _symbolFontFallbacks;

  /// Diagnostic kill switches for the command replay benchmark.
  @visibleForTesting
  static bool debugReuseSolidPaints = true;
  @visibleForTesting
  static bool debugDrawSimpleLines = true;

  /// Overprint fallback-compositing kill switch (the A/B baseline is "off").
  /// Off, [setOverprint] still records the state but fills/strokes composite
  /// normally, exactly as before overprint was consumed.
  ///
  /// This governs only the RGB stand-in below. Faithful overprint is resolved
  /// upstream in the interpreter's colorant buffer (issue #502), which hands
  /// this device an already-composited colour with the overprint flag cleared;
  /// `PdfInterpreter.debugResolveOverprint` is that path's switch.
  @visibleForTesting
  static bool debugOverprintCompositing = true;

  BlendMode _blend = BlendMode.srcOver;

  // Most CAD command buffers contain tens of thousands of paths but only a
  // handful of consecutive paint styles. ui.Canvas snapshots a Paint at each
  // draw, so the immutable prepared object can be reused until a style field
  // or effective blend mode changes. Keep just the last value (rather than a
  // map): the command stream is run-grouped, and lookup/allocation overhead on
  // light pages stays constant.
  Paint? _fillPaint;
  PdfColor? _fillColor;
  double _fillAlpha = -1;
  BlendMode? _fillBlend;
  Paint? _strokePaint;
  PdfColor? _strokeColor;
  PdfStroke? _strokeStyle;
  double _strokeAlpha = -1;
  BlendMode? _strokeBlend;

  /// The one-device-pixel overlay for the stroke paint last returned by
  /// [_solidStrokePaint], or null when that stroke needs none (always null when
  /// [fixedScale] is true).
  Paint? _strokeHairlinePaint;
  Paint? _thinRectPaint;
  PdfColor? _thinRectColor;
  BlendMode? _thinRectBlend;

  /// One entry per open transparency group: true while that group is a
  /// knockout group (§11.4.5). q/Q (save/restore) don't push here, so the
  /// top entry tracks the group directly enclosing the next paint call.
  final _knockout = <bool>[];
  final _groupLayerCounts = <int>[];
  final _groupBackdrops = <PdfColor?>[];
  final _softMaskBlends = <BlendMode>[];

  /// True when the next paint call is a top-level element of a knockout
  /// group, so it must replace rather than blend over the group result.
  bool get _knockoutActive => _knockout.isNotEmpty && _knockout.last;

  /// Blend mode for a paint primitive. Knockout elements use [BlendMode.src]
  /// so only the element's own coverage is replaced in the group buffer
  /// (drawing directly, with no intermediate full-bounds layer, keeps the
  /// areas it doesn't cover — earlier elements — intact).
  BlendMode get _elementBlend => _knockoutActive ? BlendMode.src : _blend;

  /// Converts rendered luminance into alpha — the compositing core of a
  /// /Luminosity soft mask.
  static const _luminanceToAlpha = ColorFilter.matrix([
    0, 0, 0, 0, 0, //
    0, 0, 0, 0, 0, //
    0, 0, 0, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0,
  ]);

  @override
  void save() => canvas.save();

  @override
  void restore() => canvas.restore();

  @override
  void setBlendMode(PdfBlendMode mode) {
    _blend = switch (mode) {
      PdfBlendMode.normal => BlendMode.srcOver,
      PdfBlendMode.multiply => BlendMode.multiply,
      PdfBlendMode.screen => BlendMode.screen,
      PdfBlendMode.overlay => BlendMode.overlay,
      PdfBlendMode.darken => BlendMode.darken,
      PdfBlendMode.lighten => BlendMode.lighten,
      PdfBlendMode.colorDodge => BlendMode.colorDodge,
      PdfBlendMode.colorBurn => BlendMode.colorBurn,
      PdfBlendMode.hardLight => BlendMode.hardLight,
      PdfBlendMode.softLight => BlendMode.softLight,
      PdfBlendMode.difference => BlendMode.difference,
      PdfBlendMode.exclusion => BlendMode.exclusion,
      PdfBlendMode.hue => BlendMode.hue,
      PdfBlendMode.saturation => BlendMode.saturation,
      PdfBlendMode.color => BlendMode.color,
      PdfBlendMode.luminosity => BlendMode.luminosity,
    };
  }

  bool _fillOverprint = false;
  bool _strokeOverprint = false;

  @override
  void setOverprint(
      {required bool fill, required bool stroke, required int mode}) {
    // [mode] (OPM 0/1) only distinguishes which DeviceCMYK components are
    // written, which is a colorant-space question: it is acted on by
    // PdfOverprintCompositor upstream and cannot be acted on here, so it is
    // intentionally not stored. Empirically (issue #502) no fixed RGB blend
    // that keys off OPM beats darken-always in this device: gating OPM-0 to a
    // knockout fixes the "over CMYK" patches but reintroduces the fail-marker
    // on the "over spot" patches (a separation colorant must survive the
    // knockout), and vice-versa. See
    // doc/dev-log/2026-07-23-overprint-rgb-ceiling.md.
    _fillOverprint = fill;
    _strokeOverprint = stroke;
  }

  /// Overprint (§8.6.7) is a subtractive colorant operation this RGB canvas
  /// cannot reproduce exactly, so it is normally resolved before reaching here:
  /// the interpreter's colorant buffer composites the draw in ink space and
  /// delivers the resulting colour with the flag cleared (issue #502).
  ///
  /// The flag only survives to this device when the buffer declined - the
  /// backdrop was an image, a gradient, a transparency group, or a colour space
  /// with no colorant reading. Then the historical stand-in applies: the fill
  /// composites with [BlendMode.darken] (per-channel min), which over a
  /// coloured backdrop preserves the darker colorant channels and clips the
  /// lighter ones, and over white is a no-op, so pages that set overprint
  /// defensively over the page background are unaffected. An explicit blend
  /// mode (/BM) or a knockout group takes precedence.
  BlendMode get _fillElementBlend {
    if (_knockoutActive) return BlendMode.src;
    if (debugOverprintCompositing &&
        _fillOverprint &&
        _blend == BlendMode.srcOver) {
      return BlendMode.darken;
    }
    return _blend;
  }

  /// Stroking (/OP) counterpart of [_fillElementBlend].
  BlendMode get _strokeElementBlend {
    if (_knockoutActive) return BlendMode.src;
    if (debugOverprintCompositing &&
        _strokeOverprint &&
        _blend == BlendMode.srcOver) {
      return BlendMode.darken;
    }
    return _blend;
  }

  @override
  void drawTiledCell(PdfDrawTiledCellCommand command) {
    // Record the cell once as a sub-picture and stamp it per origin -
    // PDFium's DrawPatternBitmap shape, on Skia's terms. Only when plain
    // srcOver compositing is in effect: an active blend mode, knockout
    // group, or overprint approximation must apply per paint primitive,
    // which drawPicture cannot express - those (rare) states take the exact
    // per-tile expansion instead.
    if (_blend != BlendMode.srcOver ||
        _knockoutActive ||
        _fillOverprint ||
        _strokeOverprint) {
      for (var t = 0; t < command.originsX.length; t++) {
        final dx = command.originsX[t], dy = command.originsY[t];
        replayCommands(command.cellCommands,
            dx == 0 && dy == 0 ? this : TranslatingPdfDevice(this, dx, dy));
      }
      return;
    }
    if (_drawMergedTiledCell(command)) return;
    // The retained transcript replays this same command object every frame
    // (and at every zoom bucket), so the sub-picture is cached against the
    // command's identity: recorded once for its lifetime, GC'd with it.
    // A picture is vector - stamping it is resolution-independent, so one
    // recording serves every scale. (Cells with decoded images resolve them
    // from this device's [images] at record time; the transcript cache
    // replaces image-bearing commands wholesale on re-decode, so the cached
    // picture can never hold a stale image.)
    final cache = _tiledCellPictures[command.cellCommands] ??= {};
    final cacheKey = (pixelRatio, fixedScale);
    var picture = cache[cacheKey];
    if (picture == null) {
      final recorder = ui.PictureRecorder();
      final cell = CanvasPdfDevice(Canvas(recorder),
          images: images, pixelRatio: pixelRatio, fixedScale: fixedScale);
      replayCommands(command.cellCommands, cell);
      picture = recorder.endRecording();
      if (cache.length >= 4) cache.remove(cache.keys.first);
      cache[cacheKey] = picture;
    }
    final visible = _tileCullWindow(command);
    for (var t = 0; t < command.originsX.length; t++) {
      if (visible != null &&
          !visible.contains(command.originsX[t], command.originsY[t])) {
        continue;
      }
      canvas.save();
      canvas.translate(command.originsX[t], command.originsY[t]);
      canvas.drawPicture(picture);
      canvas.restore();
    }
  }

  /// Kill switch for [_drawMergedTiledCell]: off, every cell is stamped repeat
  /// by repeat.
  @visibleForTesting
  static bool debugMergeTiledCells = true;

  /// Repeats below which merging cannot win back its setup.
  static const _minMergedTiles = 8;

  /// Path verbs per merged draw. One path for a whole region would make the
  /// rasterizer sort every edge of it together.
  static const _maxMergedVerbs = 4096;

  /// Draws a simple vector cell - a hatch, dots, bricks - with one engine call
  /// per paint command for the whole grid, instead of five per repeat. See
  /// [mergeTiledCell] for when that is the same picture. False when it is not,
  /// having drawn nothing.
  bool _drawMergedTiledCell(PdfDrawTiledCellCommand command) {
    final count = command.originsX.length;
    if (!debugMergeTiledCells || count < _minMergedTiles) return false;
    final useCache = pathCache != null;
    final cached = useCache ? _mergedCellCache[command] : null;
    final PdfMergedCell? cell;
    if (cached != null &&
        cached.pixelRatio == pixelRatio &&
        cached.fixedScale == fixedScale) {
      cell = cached.cell;
    } else {
      cell = mergeTiledCell(
        command,
        paintedWidth: fixedScale
            ? strokeWidthFor
            : (width) => pixelRatio > 0 &&
                    width * pixelRatio >= thinStrokeTrueWidthMin &&
                    width * pixelRatio < 1
                ? width
                : strokeWidthFor(width),
        needsFloor: (fill) =>
            pixelRatio > 0 &&
            fill.alpha >= 1 &&
            _thinRectFillFor(
                    fill.path, pdfThinRectFillMaxThickness / pixelRatio) !=
                null,
      );
      if (useCache) {
        _mergedCellCache[command] =
            _MergedCellCacheEntry(pixelRatio, fixedScale, cell);
      }
    }
    if (cell == null) return false;

    var originsX = command.originsX, originsY = command.originsY;
    final visible = _tileCullWindow(command);
    if (visible != null) {
      final xs = <double>[], ys = <double>[];
      for (var t = 0; t < count; t++) {
        if (!visible.contains(originsX[t], originsY[t])) continue;
        xs.add(originsX[t]);
        ys.add(originsY[t]);
      }
      originsX = Float64List.fromList(xs);
      originsY = Float64List.fromList(ys);
    }
    final tiles = originsX.length;
    if (tiles == 0) return true;

    final cull = cullBounds;
    final useRawPoints = kIsWeb || !ui.ImageFilter.isShaderFilterSupported;
    for (final layer in cell.layers) {
      final stroke = layer.strokeStyle;
      final paint = stroke == null
          ? _solidFillPaint(layer.color, layer.alpha)
          : _solidStrokePaint(layer.color, stroke, layer.alpha);
      final hairline = stroke == null ? null : _strokeHairlinePaint;
      final segments = layer.segments;
      if (segments != null) {
        final repeated = useCache
            ? (_repeatedHairlinesCache[layer] ??=
                repeatHairlines(segments, command, cell.columns))
            : repeatHairlines(segments, command, cell.columns);
        if (cull != null && repeated.length > _hairlineChunkFloats) {
          _drawCulledHairlineSegments(
            repeated,
            cull,
            paint,
            useRawPoints: useRawPoints,
          );
        } else {
          _drawLinePairs(repeated, paint);
        }
        continue;
      }
      final unit = _toUiPath(layer.path!, layer.rule);
      final perDraw = math.max(1, _maxMergedVerbs ~/ math.max(1, layer.verbs));
      for (var start = 0; start < tiles; start += perDraw) {
        final end = math.min(tiles, start + perDraw);
        final merged = ui.Path()..fillType = unit.fillType;
        for (var t = start; t < end; t++) {
          merged.addPath(unit, Offset(originsX[t], originsY[t]));
        }
        canvas.drawPath(merged, paint);
        if (hairline != null) canvas.drawPath(merged, hairline);
      }
    }
    return true;
  }

  /// Draws `PointMode.lines` pairs. As in [strokePath]: one drawRawPoints on
  /// Skia and the web, paths on Impeller, whose points geometry is far slower.
  void _drawLinePairs(Float32List points, Paint paint) {
    if (kIsWeb || !ui.ImageFilter.isShaderFilterSupported) {
      canvas.drawRawPoints(ui.PointMode.lines, points, paint);
      return;
    }
    for (var i = 0; i < points.length;) {
      final end = math.min(points.length, i + _maxMergedVerbs * 2);
      final lines = ui.Path();
      for (; i < end; i += 4) {
        lines
          ..moveTo(points[i], points[i + 1])
          ..lineTo(points[i + 2], points[i + 3]);
      }
      canvas.drawPath(lines, paint);
    }
  }

  /// The origins whose repeat can reach [cullBounds], or null when there is
  /// nothing to cull by - no region, or a cell with no /BBox clip up front to
  /// bound what it paints.
  PdfRect? _tileCullWindow(PdfDrawTiledCellCommand command) {
    final cull = cullBounds;
    if (cull == null || command.originsX.length < 2) return null;
    final clip = tiledCellClip(command.cellCommands);
    final box = clip == null ? null : pdfRenderPathBounds(clip.path);
    if (box == null) return null;
    return PdfRect(cull.left - box.right, cull.bottom - box.top,
        cull.right - box.left, cull.top - box.bottom);
  }

  /// Cell sub-pictures keyed by the *cell command list* (not the command):
  /// Type3 glyph stamping (#535) emits one single-origin command per glyph
  /// occurrence, all sharing one recorded cell - keying by the list gives
  /// every occurrence the same picture. An [Expando] so a picture lives
  /// exactly as long as the transcript retaining the list does - transcripts
  /// are already budgeted by the retained-record caches, and a cell picture
  /// (a handful of ops) is negligible next to its command list.
  static final Expando<Map<(double, bool), ui.Picture>> _tiledCellPictures =
      Expando();

  @override
  void beginGroup(double alpha, {bool knockout = false}) {
    canvas.saveLayer(
      null,
      Paint()
        ..color =
            Color.from(alpha: alpha.clamp(0, 1), red: 0, green: 0, blue: 0)
        ..blendMode = _blend,
    );
    _knockout.add(knockout);
    _groupLayerCounts.add(1);
    _groupBackdrops.add(null);
  }

  @override
  void beginTransparencyGroup(
    double alpha, {
    required bool knockout,
    required bool isolated,
    PdfRect? bounds,
    PdfColor? backdropColor,
  }) {
    final rect = bounds == null
        ? null
        : Rect.fromLTRB(
            math.min(bounds.left, bounds.right),
            math.min(bounds.bottom, bounds.top),
            math.max(bounds.left, bounds.right),
            math.max(bounds.bottom, bounds.top),
          );
    // A top-level object of a knockout group always composites against that
    // group's initial backdrop, not against siblings already accumulated.
    final inherited = _knockoutActive && _groupBackdrops.isNotEmpty
        ? _groupBackdrops.last
        : backdropColor;
    final seed = isolated ? null : inherited;
    if (seed != null && rect != null) {
      // saveLayer's bounds are only an allocation hint in Skia; BlendMode.src
      // would otherwise replace the page with transparent pixels outside the
      // group's BBox when the layer is restored. Clip before opening it so the
      // replacement is confined to the form's actual group bounds.
      canvas.clipRect(rect);
      // Outer replacement layer: it will carry an already-backdrop-composited
      // non-isolated result, so replace rather than blend it a second time.
      canvas.saveLayer(rect, Paint()..blendMode = BlendMode.src);
      canvas.drawRect(
          rect,
          Paint()
            ..color = Color.from(
                alpha: 1, red: seed.red, green: seed.green, blue: seed.blue));
      // Inner source layer: the group's current blend and alpha apply to its
      // composite as one object against the seeded initial backdrop.
      canvas.saveLayer(
        rect,
        Paint()
          ..color =
              Color.from(alpha: alpha.clamp(0, 1), red: 0, green: 0, blue: 0)
          ..blendMode = _blend,
      );
      _groupLayerCounts.add(2);
    } else {
      canvas.saveLayer(
        rect,
        Paint()
          ..color =
              Color.from(alpha: alpha.clamp(0, 1), red: 0, green: 0, blue: 0)
          ..blendMode = _blend,
      );
      _groupLayerCounts.add(1);
    }
    _knockout.add(knockout);
    _groupBackdrops.add(seed);
  }

  @override
  void endGroup() {
    _knockout.removeLast();
    _groupBackdrops.removeLast();
    final layers = _groupLayerCounts.removeLast();
    for (var i = 0; i < layers; i++) {
      canvas.restore();
    }
  }

  @override
  void beginSoftMasked() {
    // A soft mask modifies the source object's shape/opacity before that
    // object is composited with the backdrop (§11.6.5). Applying the object's
    // blend mode to primitives drawn into this initially-transparent layer is
    // observably different: Multiply can disappear and Screen can become an
    // unmasked white source. Capture the source normally, then apply its blend
    // mode when the completed masked source is restored onto the backdrop.
    final compositeBlend = _blend;
    canvas.saveLayer(null, Paint()..blendMode = compositeBlend);
    _softMaskBlends.add(compositeBlend);
    _blend = BlendMode.srcOver;
    // The mask group's content composites as one element of any enclosing
    // knockout group, through this layer — not element by element.
    _knockout.add(false);
  }

  @override
  void endSoftMasked(
      {required bool luminosity,
      required PdfRect backdrop,
      required void Function() drawMask,
      double backdropLuminance = 0,
      double transferScale = 1,
      double transferOffset = 0}) {
    beginSoftMaskComposite(
        luminosity: luminosity,
        backdrop: backdrop,
        backdropLuminance: backdropLuminance,
        transferScale: transferScale,
        transferOffset: transferOffset);
    drawMask();
    finishSoftMaskComposite();
  }

  /// First half of [endSoftMasked]'s compositing: opens the dstIn layer the
  /// mask group's content paints into (with the luminance/transfer colour
  /// filter and the /BC backdrop). Split out for callers that must
  /// interleave their own work with the mask draws - the strip device
  /// flushes its batched quads between the mask content and
  /// [finishSoftMaskComposite] - while keeping the exact canvas sequence.
  void beginSoftMaskComposite(
      {required bool luminosity,
      required PdfRect backdrop,
      double backdropLuminance = 0,
      double transferScale = 1,
      double transferOffset = 0}) {
    // A soft-mask's transparency-group form starts with a fresh graphics
    // state (§11.6.5.2), so its first paint is Normal even when the captured
    // source ended in Multiply/Screen. The interpreter's mask closure carries
    // only state changes made *inside* that fresh form; without this reset it
    // inherited the source layer's last blend and could turn a white
    // luminosity mask black against the /BC backdrop (GWG168 bevel/emboss).
    _blend = BlendMode.srcOver;
    final hasTransfer = transferScale != 1 || transferOffset != 0;
    final paint = Paint()..blendMode = BlendMode.dstIn;
    if (luminosity) {
      // Fold the /TR transfer (linearised) into the luminance→alpha matrix:
      // alpha = luminance * scale + offset.
      paint.colorFilter = hasTransfer
          ? ColorFilter.matrix(<double>[
              0, 0, 0, 0, 0, //
              0, 0, 0, 0, 0, //
              0, 0, 0, 0, 0, //
              0.2126 * transferScale, 0.7152 * transferScale,
              0.0722 * transferScale, 0, transferOffset * 255,
            ])
          : _luminanceToAlpha;
    } else if (hasTransfer) {
      // Alpha mask: remap the captured alpha through the transfer. Unpainted
      // (transparent) areas filter to transferOffset = TR(0), so the
      // out-of-bounds backdrop falls out for free.
      paint.colorFilter = ColorFilter.matrix(<double>[
        0, 0, 0, 0, 0, //
        0, 0, 0, 0, 0, //
        0, 0, 0, 0, 0, //
        0, 0, 0, transferScale, transferOffset * 255,
      ]);
    }
    canvas.saveLayer(null, paint);
    if (luminosity) {
      // Unpainted mask area takes the /BC backdrop luminance (default black →
      // fully transparent content); the colour filter turns it into alpha.
      final g = backdropLuminance.clamp(0.0, 1.0);
      canvas.drawRect(
        Rect.fromLTRB(
            backdrop.left, backdrop.bottom, backdrop.right, backdrop.top),
        Paint()..color = Color.from(alpha: 1, red: g, green: g, blue: g),
      );
    }
  }

  /// Second half of [endSoftMasked]'s compositing: composites the mask into
  /// the captured content (dstIn) and the masked content into the page.
  void finishSoftMaskComposite() {
    // Mask interpretation can leave the device in one of the mask form's
    // blend modes. Neither layer restoration should inherit that state: the
    // content layer's restore paint already carries the source object's mode.
    _blend = BlendMode.srcOver;
    canvas.restore(); // composite the mask into the content (dstIn)
    canvas.restore(); // composite the masked content into the page
    _blend = _softMaskBlends.removeLast();
    _knockout.removeLast();
  }

  @override
  void fillPath(PdfPath path, PdfColor color, PdfFillRule rule, double alpha) {
    canvas.drawPath(
      _cachedUiPath(path, rule),
      _solidFillPaint(color, alpha),
    );
    _floorThinRectFill(path, color, alpha);
  }

  /// Gives a thin filled rectangle - a rule or table border drawn as `re f`
  /// - the one-device-pixel floor [strokeWidthFor] gives a stroke.
  ///
  /// The fill above stays exact; this adds a Skia hairline down the middle
  /// of each thin rectangle, which is one device pixel at full alpha at
  /// *any* replay scale. Where the fill is wider than a pixel the hairline
  /// lies inside it and changes nothing, so - unlike widening the rectangle
  /// at record time - it is right for every ratio a picture is replayed at.
  /// Only opaque, idempotent paint qualifies: painting the same colour twice
  /// must not change a pixel the fill already covers.
  void _floorThinRectFill(PdfPath path, PdfColor color, double alpha) {
    if (pixelRatio <= 0 || alpha < 1) return;
    final blend = _fillElementBlend;
    if (blend != BlendMode.srcOver &&
        blend != BlendMode.src &&
        blend != BlendMode.darken) {
      return;
    }
    final rects =
        _thinRectFillFor(path, pdfThinRectFillMaxThickness / pixelRatio);
    if (rects == null) return;
    if (rects.length == 4) {
      final l = rects[0], b = rects[1], r = rects[2], t = rects[3];
      final w = r - l, h = t - b;
      if (!pdfRectIsRule(w, h)) return;
      final paint = _hairlinePaint(color, alpha, blend);
      if (w > h) {
        final y = (b + t) / 2;
        canvas.drawLine(Offset(l, y), Offset(r, y), paint);
      } else {
        final x = (l + r) / 2;
        canvas.drawLine(Offset(x, b), Offset(x, t), paint);
      }
      return;
    }
    final lines = ui.Path();
    var any = false;
    for (var i = 0; i < rects.length; i += 4) {
      final l = rects[i], b = rects[i + 1], r = rects[i + 2], t = rects[i + 3];
      final w = r - l, h = t - b;
      if (!pdfRectIsRule(w, h)) continue; // a speck stays exact
      any = true;
      if (w > h) {
        final y = (b + t) / 2;
        lines
          ..moveTo(l, y)
          ..lineTo(r, y);
      } else {
        final x = (l + r) / 2;
        lines
          ..moveTo(x, b)
          ..lineTo(x, t);
      }
    }
    if (!any) return;
    canvas.drawPath(lines, _hairlinePaint(color, alpha, blend));
  }

  Paint _hairlinePaint(PdfColor color, double alpha, BlendMode blend) {
    final cached = _thinRectPaint;
    if (cached != null && _thinRectColor == color && _thinRectBlend == blend) {
      return cached;
    }
    _thinRectColor = color;
    _thinRectBlend = blend;
    return _thinRectPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0
      ..color = _toColor(color, alpha)
      ..blendMode = blend;
  }

  @override
  void fillPathGradient(
      PdfPath path, PdfFillRule rule, PdfGradient gradient, double alpha) {
    canvas.drawPath(
      _cachedUiPath(path, rule),
      Paint()
        ..shader = _shaderFor(gradient)
        ..blendMode = _fillElementBlend
        ..color =
            Color.from(alpha: alpha.clamp(0, 1), red: 0, green: 0, blue: 0),
    );
  }

  @override
  void fillMesh(PdfMesh mesh, double alpha) {
    if (mesh.vertices.isEmpty || mesh.triangles.isEmpty) return;
    // Flutter 3.50's web engine rejects any index >= vertex count on every
    // backend (CanvasKit used to accept up to 2x). The mesh parser only emits
    // indices of vertices it added, so this holds by construction (#1275).
    assert(pdfVertexIndicesInRange(mesh.triangles, mesh.vertices.length),
        'mesh triangle index out of range');
    final positions = Float32List(mesh.vertices.length * 2);
    final colors = Int32List(mesh.vertices.length);
    final a = (alpha.clamp(0.0, 1.0) * 255).round();
    for (var i = 0; i < mesh.vertices.length; i++) {
      final v = mesh.vertices[i];
      positions[i * 2] = v.x;
      positions[i * 2 + 1] = v.y;
      colors[i] = (a << 24) |
          ((v.color.red * 255).round().clamp(0, 255) << 16) |
          ((v.color.green * 255).round().clamp(0, 255) << 8) |
          (v.color.blue * 255).round().clamp(0, 255);
    }
    // Uint16 indices cap the vertex count; expand huge meshes instead
    final ui.Vertices vertices;
    if (mesh.vertices.length <= 0xFFFF) {
      vertices = ui.Vertices.raw(
        ui.VertexMode.triangles,
        positions,
        colors: colors,
        indices: Uint16List.fromList(mesh.triangles),
      );
    } else {
      final expanded = Float32List(mesh.triangles.length * 2);
      final expandedColors = Int32List(mesh.triangles.length);
      for (var i = 0; i < mesh.triangles.length; i++) {
        final v = mesh.triangles[i];
        expanded[i * 2] = positions[v * 2];
        expanded[i * 2 + 1] = positions[v * 2 + 1];
        expandedColors[i] = colors[v];
      }
      vertices = ui.Vertices.raw(ui.VertexMode.triangles, expanded,
          colors: expandedColors);
    }
    // BlendMode.dst keeps the vertex colors (paint is the src side of
    // this mode); the paint still carries the PDF blend mode
    try {
      canvas.drawVertices(
          vertices, BlendMode.dst, Paint()..blendMode = _fillElementBlend);
    } finally {
      vertices.dispose();
    }
  }

  @override
  void strokePath(
      PdfPath path, PdfColor color, PdfStroke stroke, double alpha) {
    if (debugDrawSimpleLines &&
        stroke.dashArray.isEmpty &&
        path.segmentCount == 2) {
      final cursor = path.cursor();
      if (cursor.moveNext() && cursor.verb == PdfPathVerb.moveTo) {
        final x = cursor.x1, y = cursor.y1;
        if (cursor.moveNext() && cursor.verb == PdfPathVerb.lineTo) {
          final from = Offset(x, y), to = Offset(cursor.x1, cursor.y1);
          canvas.drawLine(from, to, _solidStrokePaint(color, stroke, alpha));
          final hairline = _strokeHairlinePaint;
          if (hairline != null) canvas.drawLine(from, to, hairline);
          return;
        }
      }
    }
    if (debugDrawSimpleLines &&
        path.segmentCount > 2 &&
        stroke.dashArray.isEmpty &&
        strokeWidthFor(stroke.width) == 0 &&
        !_thinStrokeOverlay(stroke.width, alpha, _strokeElementBlend)) {
      final points = _hairlineSegments(path);
      if (points != null) {
        final cull = cullBounds;
        final useRawPoints = kIsWeb || !ui.ImageFilter.isShaderFilterSupported;
        if (cull != null && path.segmentCount > 256) {
          _drawCulledHairlineSegments(
            points,
            cull,
            _solidStrokePaint(color, stroke, alpha),
            useRawPoints: useRawPoints,
          );
          return;
        }
        // Skia and Web benefit from one drawRawPoints(PointMode.lines) call,
        // avoiding per-verb Path construction / WASM crossings. On Impeller,
        // drawRawPoints hits a dramatically slower, higher-memory PointsGeometry
        // path than drawPath, so Impeller falls through to the cached ui.Path.
        if (useRawPoints) {
          canvas.drawRawPoints(ui.PointMode.lines, points,
              _solidStrokePaint(color, stroke, alpha));
          return;
        }
      }
    }
    final dashed = stroke.dashArray.any((d) => d > 0);
    if (dashed && _strokeDashedLines(path, color, stroke, alpha)) return;
    var uiPath = _cachedUiPath(path, PdfFillRule.nonzero);
    if (dashed) {
      uiPath = _dashPath(uiPath, stroke.dashArray, stroke.dashPhase);
    }
    canvas.drawPath(
      uiPath,
      _solidStrokePaint(color, stroke, alpha),
    );
    final hairline = _strokeHairlinePaint;
    if (hairline != null) canvas.drawPath(uiPath, hairline);
  }

  /// Kill switch for [_strokeDashedLines]: off, every dashed stroke is cut by
  /// the engine's path metrics.
  @visibleForTesting
  static bool debugDashLinesDirectly = true;

  /// Strokes a dashed path made of straight lines, cutting it without the
  /// engine ([dashStraightLines]). False, having drawn nothing, for a path with
  /// curves.
  bool _strokeDashedLines(
      PdfPath path, PdfColor color, PdfStroke stroke, double alpha) {
    if (!debugDashLinesDirectly) return false;
    final cull = cullBounds;
    PdfRect? visible;
    if (cull != null) {
      // A mitre joint reaches farthest from the path, then a square cap.
      final reach = stroke.width / 2 * math.max(1.5, stroke.miterLimit);
      visible = PdfRect(cull.left - reach, cull.bottom - reach,
          cull.right + reach, cull.top + reach);
    }
    final dashes = dashStraightLines(path, stroke.dashArray, stroke.dashPhase,
        visible: visible);
    if (dashes == null) return false;
    final paint = _solidStrokePaint(color, stroke, alpha);
    final hairline = _strokeHairlinePaint;
    // Point pairs save building a native path, but Skia paints them without
    // caps when they are hairlines - a dash-dot line would lose its dots - and
    // one by one, so a translucent line would show where it crosses itself.
    if (hairline == null &&
        dashes.joined == null &&
        paint.strokeWidth == 0 &&
        paint.strokeCap == StrokeCap.butt &&
        alpha >= 1 &&
        paint.blendMode == BlendMode.srcOver) {
      if (dashes.pairs.isNotEmpty) _drawLinePairs(dashes.pairs, paint);
    } else {
      final dashPath = dashes.toPath();
      canvas.drawPath(dashPath, paint);
      if (hairline != null) canvas.drawPath(dashPath, hairline);
    }
    return true;
  }

  List<double>? _thinRectFillFor(PdfPath path, double maxThickness) {
    if (path.segmentCount < 4) return null;
    if (pathCache == null) return pdfThinRectFill(path, maxThickness);
    final cached = _thinRectCache[path];
    if (cached != null && cached.maxThickness == maxThickness) {
      return cached.rects;
    }
    final rects = pdfThinRectFill(path, maxThickness);
    _thinRectCache[path] = _ThinRectCacheEntry(maxThickness, rects);
    return rects;
  }

  static Float32List _hairlineChunkBounds(Float32List points) {
    final cached = _hairlineChunks[points];
    if (cached != null) return cached;
    final chunkCount =
        (points.length + _hairlineChunkFloats - 1) ~/ _hairlineChunkFloats;
    final bounds = Float32List(chunkCount * 4);
    for (var c = 0; c < chunkCount; c++) {
      final start = c * _hairlineChunkFloats;
      final end = math.min(points.length, start + _hairlineChunkFloats);
      var minX = double.infinity;
      var minY = double.infinity;
      var maxX = double.negativeInfinity;
      var maxY = double.negativeInfinity;
      for (var i = start; i < end; i += 4) {
        final x0 = points[i], y0 = points[i + 1];
        final x1 = points[i + 2], y1 = points[i + 3];
        if (x0 < minX) minX = x0;
        if (x0 > maxX) maxX = x0;
        if (x1 < minX) minX = x1;
        if (x1 > maxX) maxX = x1;
        if (y0 < minY) minY = y0;
        if (y0 > maxY) maxY = y0;
        if (y1 < minY) minY = y1;
        if (y1 > maxY) maxY = y1;
      }
      final b = c * 4;
      bounds[b] = minX;
      bounds[b + 1] = minY;
      bounds[b + 2] = maxX;
      bounds[b + 3] = maxY;
    }
    return _hairlineChunks[points] = bounds;
  }

  void _drawCulledHairlineSegments(
    Float32List points,
    PdfRect cull,
    Paint paint, {
    required bool useRawPoints,
  }) {
    final left = cull.left;
    final bottom = cull.bottom;
    final right = cull.right;
    final top = cull.top;
    final useChunks = points.length > _hairlineChunkFloats;
    final Float32List? chunkBounds =
        useChunks ? _hairlineChunkBounds(points) : null;
    if (useRawPoints) {
      var count = 0;
      if (chunkBounds != null) {
        final activeChunks = <int>[];
        final chunkCount = chunkBounds.length >> 2;
        for (var c = 0; c < chunkCount; c++) {
          final b = c * 4;
          if (chunkBounds[b + 2] < left ||
              chunkBounds[b] > right ||
              chunkBounds[b + 3] < bottom ||
              chunkBounds[b + 1] > top) {
            continue;
          }
          final start = c * _hairlineChunkFloats;
          final end = math.min(points.length, start + _hairlineChunkFloats);
          var chunkHits = 0;
          for (var i = start; i < end; i += 4) {
            final x0 = points[i], y0 = points[i + 1];
            final x1 = points[i + 2], y1 = points[i + 3];
            final loX = x0 < x1 ? x0 : x1;
            final hiX = x0 > x1 ? x0 : x1;
            if (hiX < left || loX > right) continue;
            final loY = y0 < y1 ? y0 : y1;
            final hiY = y0 > y1 ? y0 : y1;
            if (hiY < bottom || loY > top) continue;
            chunkHits += 4;
          }
          if (chunkHits > 0) {
            activeChunks.add(c);
            count += chunkHits;
          }
        }
        if (count == 0) return;
        if (count == points.length) {
          canvas.drawRawPoints(ui.PointMode.lines, points, paint);
          return;
        }
        final filtered = Float32List(count);
        var out = 0;
        for (var a = 0; a < activeChunks.length; a++) {
          final start = activeChunks[a] * _hairlineChunkFloats;
          final end = math.min(points.length, start + _hairlineChunkFloats);
          for (var i = start; i < end; i += 4) {
            final x0 = points[i], y0 = points[i + 1];
            final x1 = points[i + 2], y1 = points[i + 3];
            final loX = x0 < x1 ? x0 : x1;
            final hiX = x0 > x1 ? x0 : x1;
            if (hiX < left || loX > right) continue;
            final loY = y0 < y1 ? y0 : y1;
            final hiY = y0 > y1 ? y0 : y1;
            if (hiY < bottom || loY > top) continue;
            filtered[out++] = x0;
            filtered[out++] = y0;
            filtered[out++] = x1;
            filtered[out++] = y1;
          }
        }
        canvas.drawRawPoints(ui.PointMode.lines, filtered, paint);
        return;
      }
      for (var i = 0; i < points.length; i += 4) {
        final x0 = points[i], y0 = points[i + 1];
        final x1 = points[i + 2], y1 = points[i + 3];
        final loX = x0 < x1 ? x0 : x1;
        final hiX = x0 > x1 ? x0 : x1;
        if (hiX < left || loX > right) continue;
        final loY = y0 < y1 ? y0 : y1;
        final hiY = y0 > y1 ? y0 : y1;
        if (hiY < bottom || loY > top) continue;
        count += 4;
      }
      if (count == 0) return;
      if (count == points.length) {
        canvas.drawRawPoints(ui.PointMode.lines, points, paint);
        return;
      }
      final filtered = Float32List(count);
      var out = 0;
      for (var i = 0; i < points.length; i += 4) {
        final x0 = points[i], y0 = points[i + 1];
        final x1 = points[i + 2], y1 = points[i + 3];
        final loX = x0 < x1 ? x0 : x1;
        final hiX = x0 > x1 ? x0 : x1;
        if (hiX < left || loX > right) continue;
        final loY = y0 < y1 ? y0 : y1;
        final hiY = y0 > y1 ? y0 : y1;
        if (hiY < bottom || loY > top) continue;
        filtered[out++] = x0;
        filtered[out++] = y0;
        filtered[out++] = x1;
        filtered[out++] = y1;
      }
      canvas.drawRawPoints(ui.PointMode.lines, filtered, paint);
      return;
    }
    ui.Path? culledPath;
    var pathSegments = 0;
    const maxPathSegments = _maxMergedVerbs ~/ 2;
    void emitSegment(double x0, double y0, double x1, double y1) {
      if (pathSegments >= maxPathSegments) {
        canvas.drawPath(culledPath!, paint);
        culledPath = null;
        pathSegments = 0;
      }
      (culledPath ??= ui.Path())
        ..moveTo(x0, y0)
        ..lineTo(x1, y1);
      pathSegments++;
    }

    if (chunkBounds != null) {
      final chunkCount = chunkBounds.length >> 2;
      for (var c = 0; c < chunkCount; c++) {
        final b = c * 4;
        if (chunkBounds[b + 2] < left ||
            chunkBounds[b] > right ||
            chunkBounds[b + 3] < bottom ||
            chunkBounds[b + 1] > top) {
          continue;
        }
        final start = c * _hairlineChunkFloats;
        final end = math.min(points.length, start + _hairlineChunkFloats);
        for (var i = start; i < end; i += 4) {
          final x0 = points[i], y0 = points[i + 1];
          final x1 = points[i + 2], y1 = points[i + 3];
          final loX = x0 < x1 ? x0 : x1;
          final hiX = x0 > x1 ? x0 : x1;
          if (hiX < left || loX > right) continue;
          final loY = y0 < y1 ? y0 : y1;
          final hiY = y0 > y1 ? y0 : y1;
          if (hiY < bottom || loY > top) continue;
          emitSegment(x0, y0, x1, y1);
        }
      }
    } else {
      for (var i = 0; i < points.length; i += 4) {
        final x0 = points[i], y0 = points[i + 1];
        final x1 = points[i + 2], y1 = points[i + 3];
        final loX = x0 < x1 ? x0 : x1;
        final hiX = x0 > x1 ? x0 : x1;
        if (hiX < left || loX > right) continue;
        final loY = y0 < y1 ? y0 : y1;
        final hiY = y0 > y1 ? y0 : y1;
        if (hiY < bottom || loY > top) continue;
        emitSegment(x0, y0, x1, y1);
      }
    }
    if (culledPath != null) {
      canvas.drawPath(culledPath!, paint);
    }
  }

  /// The endpoints of a path made only of two-point subpaths (`m l`, `m l`,
  /// ...), as `PointMode.lines` pairs - the shape of a merged hairline run
  /// (`PdfInterpreter.coalesceHairlineStrokes`). Null for any other path.
  ///
  /// Skia's `drawLine` is `drawPoints(lines)` with one pair, so one call with
  /// every pair paints exactly what one `drawLine` per subpath did. It is one
  /// engine call where building a `ui.Path` is one per verb - on the web each
  /// of those crosses into WASM.
  static Float32List? _hairlineSegments(PdfPath path) {
    final cached = _hairlinePairs[path];
    if (cached != null) return cached.isEmpty ? null : cached;
    final count = path.segmentCount;
    Float32List? points;
    if (count.isEven) {
      final pairs = Float32List(count * 2);
      final cursor = path.cursor();
      var i = 0;
      var ok = true;
      while (cursor.moveNext()) {
        // Even points open a subpath, odd points end it.
        final expected =
            (i >> 1).isEven ? PdfPathVerb.moveTo : PdfPathVerb.lineTo;
        if (cursor.verb != expected) {
          ok = false;
          break;
        }
        pairs[i++] = cursor.x1;
        pairs[i++] = cursor.y1;
      }
      if (ok) points = pairs;
    }
    _hairlinePairs[path] = points ?? Float32List(0);
    return points;
  }

  Paint _solidFillPaint(PdfColor color, double alpha) {
    final blend = _fillElementBlend;
    if (!debugReuseSolidPaints) {
      return Paint()
        ..style = PaintingStyle.fill
        ..color = _toColor(color, alpha)
        ..blendMode = blend;
    }
    final cached = _fillPaint;
    if (cached != null &&
        _fillColor == color &&
        _fillAlpha == alpha &&
        _fillBlend == blend) {
      return cached;
    }
    _fillColor = color;
    _fillAlpha = alpha;
    _fillBlend = blend;
    return _fillPaint = Paint()
      ..style = PaintingStyle.fill
      ..color = _toColor(color, alpha)
      ..blendMode = blend;
  }

  /// Whether a stroke [width] page units wide is floored by a hairline
  /// overlay rather than replaced by one.
  ///
  /// Only active when [fixedScale] is false (a single scale-free `ui.Picture`
  /// recorded without a known target ratio). Fixed-scale recordings know their
  /// exact [pixelRatio] and decide in one draw via [strokeWidthFor].
  bool _thinStrokeOverlay(double width, double alpha, BlendMode blend) =>
      !fixedScale &&
      pixelRatio > 0 &&
      width * pixelRatio >= thinStrokeTrueWidthMin &&
      width * pixelRatio < 1 &&
      alpha >= 1 &&
      (blend == BlendMode.srcOver ||
          blend == BlendMode.src ||
          blend == BlendMode.darken);

  Paint _buildStrokePaint(PdfColor color, PdfStroke stroke, double alpha,
      BlendMode blend, double width) {
    return Paint()
      ..style = PaintingStyle.stroke
      ..color = _toColor(color, alpha)
      ..strokeWidth = width
      ..strokeCap = strokeCapFor(stroke.cap, width)
      ..strokeJoin = switch (stroke.join) {
        1 => StrokeJoin.round,
        2 => StrokeJoin.bevel,
        _ => StrokeJoin.miter,
      }
      ..strokeMiterLimit = stroke.miterLimit
      ..blendMode = blend;
  }

  Paint _newStrokePaint(
      PdfColor color, PdfStroke stroke, double alpha, BlendMode blend) {
    final overlay = _thinStrokeOverlay(stroke.width, alpha, blend);
    _strokeHairlinePaint = overlay
        ? (Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0
          ..strokeCap = strokeCapFor(stroke.cap, 0)
          ..color = _toColor(color, alpha)
          ..blendMode = blend)
        : null;
    return _buildStrokePaint(color, stroke, alpha, blend,
        overlay ? stroke.width : strokeWidthFor(stroke.width));
  }

  Paint _solidStrokePaint(PdfColor color, PdfStroke stroke, double alpha) {
    final blend = _strokeElementBlend;
    if (!debugReuseSolidPaints) {
      return _newStrokePaint(color, stroke, alpha, blend);
    }
    final cached = _strokePaint;
    final style = _strokeStyle;
    if (cached != null &&
        _strokeColor == color &&
        style != null &&
        style.width == stroke.width &&
        style.cap == stroke.cap &&
        style.join == stroke.join &&
        style.miterLimit == stroke.miterLimit &&
        _strokeAlpha == alpha &&
        _strokeBlend == blend) {
      return cached;
    }
    _strokeColor = color;
    _strokeStyle = stroke;
    _strokeAlpha = alpha;
    _strokeBlend = blend;
    return _strokePaint = _newStrokePaint(color, stroke, alpha, blend);
  }

  /// Rebuilds [source] as its dashed segments (§8.4.3.6). Zero-length
  /// "on" dashes become near-zero slivers so round caps still paint dots.
  static ui.Path _dashPath(ui.Path source, List<double> pattern, double phase) {
    // odd-length patterns repeat doubled, per spec
    final dashes = [
      for (final d in pattern)
        if (d >= 0) d,
    ];
    if (dashes.length.isOdd) dashes.addAll(List.of(dashes));
    final cycle = dashes.fold(0.0, (a, b) => a + b);
    if (dashes.isEmpty || cycle <= 0) return source;

    final out = ui.Path();
    for (final metric in source.computeMetrics()) {
      var index = 0;
      var on = true;
      var remaining = dashes[0];
      var toSkip = phase.abs() % cycle;
      while (toSkip > 0) {
        if (toSkip >= remaining) {
          toSkip -= remaining;
          index = (index + 1) % dashes.length;
          on = !on;
          remaining = dashes[index];
        } else {
          remaining -= toSkip;
          toSkip = 0;
        }
      }
      var distance = 0.0;
      while (distance < metric.length) {
        var end = distance + remaining;
        if (end > metric.length) end = metric.length;
        if (on) {
          final sliver = end - distance < 1e-3
              ? (distance + 1e-3 > metric.length
                  ? metric.length
                  : distance + 1e-3)
              : end;
          out.addPath(metric.extractPath(distance, sliver), ui.Offset.zero);
        }
        remaining -= end - distance;
        distance = end;
        if (remaining <= 1e-9) {
          index = (index + 1) % dashes.length;
          on = !on;
          remaining = dashes[index];
          // all-zero tail protection: force progress
          if (remaining <= 0 && cycle <= 1e-9) break;
        }
      }
    }
    return out;
  }

  @override
  void clipPath(PdfPath path, PdfFillRule rule) {
    // Clip geometry is a coverage constraint, not another paint operation.
    // Antialiasing it independently multiplies edge coverage when the same
    // path was painted below the clipped object: a coverage `a` becomes
    // `a * (1 - a)` and leaves a visible seam. GWG173 constructs exactly that
    // case around its JBIG2 images. Keep clips hard and let the actual painted
    // geometry/image sampling provide edge antialiasing. This also preserves
    // the established no-seam behavior for abutting rectangular image tiles.
    final rect = _rectFor(path);
    if (rect != null) {
      canvas.clipRect(rect, doAntiAlias: false);
    } else {
      canvas.clipPath(_cachedUiPath(path, rule), doAntiAlias: false);
    }
  }

  ui.Rect? _rectFor(PdfPath path) {
    if (path.segmentCount < 4) return null;
    if (pathCache == null) return _computeRectOf(path);
    final cached = _pathRects[path];
    if (cached != null) {
      return identical(cached, _notARect) ? null : cached as ui.Rect;
    }
    final rect = _computeRectOf(path);
    _pathRects[path] = rect ?? _notARect;
    return rect;
  }

  static ui.Rect? _computeRectOf(PdfPath path) {
    var x0 = 0.0, y0 = 0.0;
    var x1 = 0.0, y1 = 0.0;
    var x2 = 0.0, y2 = 0.0;
    var x3 = 0.0, y3 = 0.0;
    var x4 = 0.0, y4 = 0.0;
    var n = 0;
    final cursor = path.cursor();
    while (cursor.moveNext()) {
      switch (cursor.verb) {
        case PdfPathVerb.moveTo:
          if (n != 0) return null;
          x0 = cursor.x1;
          y0 = cursor.y1;
          n = 1;
        case PdfPathVerb.lineTo:
          if (n == 0 || n == 5) return null;
          switch (n) {
            case 1:
              x1 = cursor.x1;
              y1 = cursor.y1;
            case 2:
              x2 = cursor.x1;
              y2 = cursor.y1;
            case 3:
              x3 = cursor.x1;
              y3 = cursor.y1;
            default:
              x4 = cursor.x1;
              y4 = cursor.y1;
          }
          n++;
        case PdfPathVerb.close:
          break;
        case PdfPathVerb.cubicTo:
          return null;
      }
    }
    if (n == 5) {
      if (x4 != x0 || y4 != y0) return null;
      n = 4;
    }
    if (n != 4) return null;
    var minX = x0, maxX = x0;
    if (x1 < minX) minX = x1;
    if (x1 > maxX) maxX = x1;
    if (x2 < minX) minX = x2;
    if (x2 > maxX) maxX = x2;
    if (x3 < minX) minX = x3;
    if (x3 > maxX) maxX = x3;
    if (minX == maxX) return null;
    var minY = y0, maxY = y0;
    if (y1 < minY) minY = y1;
    if (y1 > maxY) maxY = y1;
    if (y2 < minY) minY = y2;
    if (y2 > maxY) maxY = y2;
    if (y3 < minY) minY = y3;
    if (y3 > maxY) maxY = y3;
    if (minY == maxY) return null;

    var mask = 0;
    if ((x0 != minX && x0 != maxX) || (y0 != minY && y0 != maxY)) return null;
    mask |= 1 << ((x0 == maxX ? 1 : 0) | (y0 == maxY ? 2 : 0));
    if ((x1 != minX && x1 != maxX) || (y1 != minY && y1 != maxY)) return null;
    mask |= 1 << ((x1 == maxX ? 1 : 0) | (y1 == maxY ? 2 : 0));
    if ((x2 != minX && x2 != maxX) || (y2 != minY && y2 != maxY)) return null;
    mask |= 1 << ((x2 == maxX ? 1 : 0) | (y2 == maxY ? 2 : 0));
    if ((x3 != minX && x3 != maxX) || (y3 != minY && y3 != maxY)) return null;
    mask |= 1 << ((x3 == maxX ? 1 : 0) | (y3 == maxY ? 2 : 0));
    if (mask != 0xF) return null;
    return ui.Rect.fromLTRB(minX, minY, maxX, maxY);
  }

  @override
  void drawText(PdfTextRun run) {
    if (run.invisible) return; // OCR layers occupy geometry, paint nothing
    if (run.glyphs != null) {
      // embedded font: draw its real outlines, never substitute — blank
      // glyphs (invisible text layers, Type3 procs drawn by the
      // interpreter) stay blank
      _drawGlyphOutlines(run);
      return;
    }
    // No embedded font program: substitute a system font, drawn at 100px
    // and scaled down 100x (TextPainter quality degrades at tiny sizes; the
    // run transform already encodes the real size).
    const renderSize = 100.0;
    // Shaping the run is the single largest cost in the paint pass and the
    // same (text, font, colour) recur heavily within and across pages — reuse
    // a cached laid-out painter (immutable, repaints at any transform) and its
    // metrics. The plain painter doubles as the fill painter in the common
    // no-gradient case, exactly as the un-cached path did.
    //
    // Per-glyph composition (#454) applies only to plain fills of simple-script
    // runs; a gradient, a stroke, or complex text keeps whole-run shaping so the
    // fresh gradient/stroke painters and the layout stay width-consistent.
    // Edge whitespace (a leading/trailing space carrying a large Tw to reach a
    // table column) must open a real gap, not stretch the visible glyphs.
    // TextPainter drops leading/trailing whitespace from both placement and
    // layout.width, so paint a run trimmed to its visible core and shift it
    // right by the leading-whitespace advance; the original run's
    // width/transform stay full so extraction still sees the true gap. The
    // common no-edge-whitespace run is used as-is.
    final paintRun = run.leadingSpace != 0 || run.visibleWidth != null
        ? _trimmedForPaint(run)
        : run;

    // A gradient or a stroke paints through its own whole-run painter below,
    // which no per-character layout can stand in for - those keep whole-run
    // shaping so painter and layout stay width-consistent.
    final wholeRunPaint =
        paintRun.gradient != null || paintRun.strokeColor != null;
    // The PDF's own per-character pen offsets, when this run carries them and
    // its script lays one glyph out per character (#649). Preferred over both
    // the composed and the whole-run path: it is the only one whose interior
    // matches the geometry selection and search are computed from.
    final placements = exactSubstitutedGlyphPlacement && !wholeRunPaint
        ? _placeableOffsets(paintRun)
        : null;
    final compose = placements == null &&
        perGlyphSubstitutedText &&
        !wholeRunPaint &&
        paintRun.letterSpacing == 0 &&
        paintRun.wordSpacing == 0 &&
        _composableRun(paintRun.text);
    final layout = placements != null
        ? _placedLayout(paintRun, placements)
        : _measureLayout(paintRun, compose: compose);

    canvas.save();
    canvas.transform(_toFloat64(run.transform));
    // unflip: the page transform is y-up, text rasterizes y-down.
    if (run.leadingSpace != 0) canvas.translate(run.leadingSpace, 0);
    final targetWidth = paintRun.width * renderSize;
    final scaleX = paintRun.width > 0 && layout.width > 0
        ? targetWidth / layout.width
        : 1.0;

    // Fill (modes 0/2/4/6). A plain fill paints the cached/composed layout
    // (colour baked in); a gradient fill needs a fresh painter carrying the
    // shader, which can't be cached because the shader depends on this run's
    // own transform. The cached/composed layout serves every plain fill.
    TextPainter? gradientFill;
    if (paintRun.fill) {
      final gradient = paintRun.gradient;
      if (gradient != null) {
        final localToPage =
            PdfMatrix.scaled(scaleX / renderSize, -1 / renderSize)
                .concat(run.transform);
        final pageToLocal = localToPage.inverted();
        if (pageToLocal != null) {
          gradientFill = TextPainter(
            text: TextSpan(
                text: paintRun.text,
                style: _styleFor(paintRun,
                    foreground: Paint()
                      ..shader = _shaderFor(gradient,
                          transform: gradient.transform.concat(pageToLocal))
                      ..color = const Color(0xFFFFFFFF)
                          .withValues(alpha: paintRun.fillAlpha)
                      ..blendMode = _elementBlend)),
            textDirection: TextDirection.ltr,
          )..layout();
        }
      }
    }

    // Stroke painter (modes 1/2/5/6): outline the glyphs in the stroke colour.
    // The line width is page-space; map it into the painter's 100px-per-em
    // space (canvas is scaled by run.transform then 1/renderSize).
    TextPainter? strokePainter;
    if (paintRun.strokeColor != null) {
      final ts = run.transform.scaleFactor;
      // The page-space width goes through the same one-device-pixel floor as a
      // path stroke ([strokeWidthFor]) before it is mapped in: an outlined
      // glyph is linework like any other. A floored width is 0, Skia's
      // hairline, which survives the mapping unchanged and stays one pixel at
      // every replay scale.
      //
      // A width of 0 used to be rewritten here to one painter unit
      // (`ts / renderSize` page units), which is a *sub-pixel* page width at
      // every ordinary text size - so `0 w` stroked text painted at a few
      // percent alpha and read as blank paper.
      final w = strokeWidthFor(paintRun.strokeWidth);
      strokePainter = TextPainter(
        text: TextSpan(
          text: paintRun.text,
          style: _styleFor(
            paintRun,
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = w <= 0 || ts <= 0 ? w : w * renderSize / ts
              ..color = _toColor(paintRun.strokeColor!, paintRun.strokeAlpha)
              ..blendMode = _elementBlend,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
    }

    // Stem darkening (#912), the substituted-font half. A substituted face is
    // rasterized through Skia's glyph atlas, which does not hint either, so a
    // mixed page needs both halves treated or its two kinds of text diverge.
    TextPainter? darkenPainter;
    if (paintRun.fill && _canDarkenGlyphFill(paintRun)) {
      final ts = run.transform.scaleFactor;
      final w = glyphDarkeningFor(ts);
      if (w > 0 && ts > 0) {
        darkenPainter = TextPainter(
          text: TextSpan(
            text: paintRun.text,
            style: _styleFor(
              paintRun,
              foreground: Paint()
                ..color = _toColor(paintRun.color, 1).withValues(alpha: w)
                ..blendMode = _elementBlend,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
      }
    }

    canvas.scale(scaleX / renderSize, -1 / renderSize);
    try {
      if (paintRun.fill) {
        if (gradientFill != null) {
          gradientFill.paint(canvas, Offset(0, -layout.baseline));
        } else {
          layout.paint(canvas, Offset(0, -layout.baseline));
        }
        darkenPainter?.paint(canvas, Offset(0, -layout.baseline));
      }
      strokePainter?.paint(canvas, Offset(0, -layout.baseline));
    } finally {
      gradientFill?.dispose();
      darkenPainter?.dispose();
      strokePainter?.dispose();
      canvas.restore();
    }
  }

  @override
  void drawTextBatch(
      List<PdfRenderCommand> commands, int start, int endExclusive) {
    // The pixel-identical production path deliberately paints every run
    // separately. Avoid constructing paths and evaluating the batching gates
    // in that overwhelmingly common case; the opt-in path below is retained
    // for controlled experiments.
    if (!batchEmbeddedTextOutlines) {
      for (var i = start; i < endExclusive; i++) {
        drawText((commands[i] as PdfDrawTextCommand).run);
      }
      return;
    }

    ui.Path? pending;
    PdfColor? pendingColor;
    Rect? pendingBounds;

    void flush() {
      final path = pending;
      final color = pendingColor;
      if (path == null || color == null) return;
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.fill
          ..color = _toColor(color, 1)
          ..blendMode = BlendMode.srcOver,
      );
      pending = null;
      pendingColor = null;
      pendingBounds = null;
    }

    for (var i = start; i < endExclusive; i++) {
      final run = (commands[i] as PdfDrawTextCommand).run;
      final canBatch = batchEmbeddedTextOutlines &&
          // one combined path cannot carry per-run darkening amounts, and the
          // runs it merges may differ in em size
          !glyphStemDarkening &&
          _knockout.isEmpty &&
          !run.invisible &&
          run.glyphs != null &&
          run.fill &&
          run.gradient == null &&
          run.strokeColor == null &&
          run.fillAlpha == 1 &&
          _elementBlend == BlendMode.srcOver;
      if (!canBatch) {
        flush();
        drawText(run);
        continue;
      }
      if (pendingColor != run.color) {
        flush();
      }
      final runPath = ui.Path();
      _appendGlyphOutlines(runPath, run);
      // Separate draw calls alpha-composite overlapping antialiased contours;
      // one combined path resolves their winding and coverage only once. Those
      // are not pixel-equivalent (the Ghent 6pt overprint patch exposed it), so
      // only coalesce runs whose device-pixel-inflated bounds are disjoint.
      // A union bound is deliberately conservative: it may flush a run sitting
      // in a gap between earlier labels, but can never merge interacting ink.
      final guard =
          runPath.getBounds().inflate(pixelRatio > 0 ? 1 / pixelRatio : 1);
      if (pendingBounds?.overlaps(guard) ?? false) {
        flush();
      }
      if (pending == null) {
        pendingColor = run.color;
        pending = ui.Path();
      }
      pending!.addPath(runPath, Offset.zero);
      pendingBounds =
          pendingBounds == null ? guard : pendingBounds!.expandToInclude(guard);
    }
    flush();
  }

  /// A copy of [run] trimmed to its visible core for painting: edge whitespace
  /// removed from the text, and the width reduced to the visible-glyph advance
  /// (`visibleWidth - leadingSpace`). [leadingSpace] itself is applied by the
  /// caller as a canvas translation, so it is zeroed here. Everything else -
  /// transform, colour, spacing, stroke, gradient - is carried through unchanged.
  static PdfTextRun _trimmedForPaint(PdfTextRun run) {
    final text = run.text;
    var start = 0;
    var end = text.length;
    while (start < end && _isTrimWhitespace(text.codeUnitAt(start))) {
      start++;
    }
    while (end > start && _isTrimWhitespace(text.codeUnitAt(end - 1))) {
      end--;
    }
    final core = text.substring(start, end);
    final coreWidth = (run.visibleWidth ?? run.width) - run.leadingSpace;
    // Rebase the per-character offsets onto the trimmed text. They are rebased
    // by the caller's own translation ([leadingSpace]), not by `offsets[start]`,
    // so a disagreement between this trim and the interpreter's per-glyph
    // visibility test shifts nothing: every character keeps its absolute
    // position on the page.
    final offsets = run.charOffsets;
    final coreOffsets = offsets != null && offsets.length == text.length + 1
        ? [for (var i = start; i <= end; i++) offsets[i] - run.leadingSpace]
        : null;
    return PdfTextRun(
      text: core,
      charOffsets: coreOffsets,
      transform: run.transform,
      color: run.color,
      width: coreWidth,
      gradient: run.gradient,
      fontName: run.fontName,
      serif: run.serif,
      fontSize: run.fontSize,
      fill: run.fill,
      strokeColor: run.strokeColor,
      strokeWidth: run.strokeWidth,
      fillAlpha: run.fillAlpha,
      strokeAlpha: run.strokeAlpha,
      letterSpacing: run.letterSpacing,
      wordSpacing: run.wordSpacing,
      mcid: run.mcid,
    );
  }

  /// The code units [String.trim] strips - the interpreter's
  /// `text.trim().isNotEmpty` visibility test, which produced leadingSpace /
  /// visibleWidth, uses the same set. Tested by index rather than by trimming a
  /// substring so the character offsets can be sliced to match.
  static bool _isTrimWhitespace(int cu) =>
      (cu >= 0x09 && cu <= 0x0D) ||
      cu == 0x20 ||
      cu == 0x85 ||
      cu == 0xA0 ||
      cu == 0x1680 ||
      (cu >= 0x2000 && cu <= 0x200A) ||
      cu == 0x2028 ||
      cu == 0x2029 ||
      cu == 0x202F ||
      cu == 0x205F ||
      cu == 0x3000 ||
      cu == 0xFEFF;

  /// A laid-out painter (+ width/baseline) for a substituted-font run, served
  /// from the process-wide cache. The key is (text, font, colour) — everything
  /// [_styleFor] reads — so the cached painter and its metrics are exact.
  _TextLayout _measureLayout(PdfTextRun run, {required bool compose}) {
    // Composed runs are transient (built per paint from the glyph cache), so
    // they skip the run cache and its miss/hit instrumentation entirely.
    if (compose) return _composeLayout(run);
    return _cachedLayout(_RunLayoutKey(run, null), () => _shapeLayout(run));
  }

  /// The run-cache lookup, with the shaping instrumentation (#454) wrapped
  /// around it: [build] runs only on a miss, so timing it isolates the shaping
  /// cost and the flag separates miss from hit.
  _TextLayout _cachedLayout(_RunLayoutKey key, _TextLayout Function() build) {
    if (!PdfPerfLog.enabled) return _textCache.getOrAdd(key, build);
    var missed = false;
    final layout = _textCache.getOrAdd(key, () {
      missed = true;
      final clock = Stopwatch()..start();
      final l = build();
      debugTextShapeUs += clock.elapsedMicroseconds;
      return l;
    });
    if (missed) {
      debugTextShapeMiss++;
    } else {
      debugTextShapeHit++;
    }
    return layout;
  }

  _TextLayout _shapeLayout(PdfTextRun run) {
    debugTextPainterBuilds++;
    final painter = TextPainter(
      text: TextSpan(text: run.text, style: _styleFor(run, foreground: null)),
      textDirection: TextDirection.ltr,
    )..layout();
    final baseline =
        painter.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    return _TextLayout(painter, painter.width, baseline);
  }

  /// Builds a run layout by placing per-character layouts (each shaped once and
  /// cached in [_glyphCache]) at their cumulative natural advances. The total
  /// natural width still feeds the same `scaleX` that stretches the run to the
  /// PDF's own advance, so the run's overall placement is unchanged; only the
  /// intra-run distribution differs (no cross-character kerning) - which is why
  /// [_composableRun] gates it to text where that difference is nil-to-tiny.
  _TextLayout _composeLayout(PdfTextRun run) {
    final parts = <_GlyphRun>[];
    var dx = 0.0;
    double? baseline;
    for (final rune in run.text.runes) {
      final glyph = _glyphLayout(rune, run);
      parts.add(_GlyphRun(glyph, dx));
      dx += glyph.width;
      baseline ??= glyph.baseline;
    }
    return _TextLayout.composed(parts, dx, baseline ?? 0);
  }

  /// A single character's cached layout, keyed like the run cache but per rune.
  /// Laid out without the run's Tc/Tw: a per-character layout is positioned by
  /// its caller, which knows the real advances, so baking spacing into the
  /// glyph would double-count it - and it would make the key a lie.
  ///
  /// [suffix] is [_glyphKeySuffix] of [run], passed in by a caller that looks
  /// up many characters of one run.
  _TextLayout _glyphLayout(int rune, PdfTextRun run, [String? suffix]) {
    final key = '$rune${suffix ?? _glyphKeySuffix(run)}';
    return _glyphCache.getOrAdd(key, () {
      debugTextPainterBuilds++;
      final painter = TextPainter(
        text: TextSpan(
            text: String.fromCharCode(rune),
            style: _styleFor(run, foreground: null, applySpacing: false)),
        textDirection: TextDirection.ltr,
      )..layout();
      final baseline =
          painter.computeDistanceToActualBaseline(TextBaseline.alphabetic);
      return _TextLayout(painter, painter.width, baseline);
    });
  }

  /// The part of a [_glyphLayout] key every character of [run] shares - what
  /// [_styleFor] reads with spacing off: the font name, colour and fill alpha.
  /// Built once per run: formatting the four doubles on every character
  /// lookup was a large share of a placed run's cold build once its pieces
  /// stopped being shaped one by one.
  static String _glyphKeySuffix(PdfTextRun run) {
    final c = run.color;
    return ' ${run.fontName ?? ''}${run.serif ? ' serif' : ''} '
        '${c.red},${c.green},${c.blue},${run.fillAlpha}';
  }

  /// The per-character pen offsets to paint [run] at, or null when this run
  /// must keep whole-run (or naturally composed) placement (#649).
  ///
  /// Requires a table of the right shape, a positive advance to scale against,
  /// and a script that lays one glyph out per character - see [_placeableRun].
  static List<double>? _placeableOffsets(PdfTextRun run) {
    final offsets = run.charOffsets;
    if (offsets == null || run.text.isEmpty || run.width <= 0) return null;
    if (offsets.length != run.text.length + 1) return null;
    return _placeableRun(run.text) ? offsets : null;
  }

  /// How far, in em, a character shaped inside a piece may sit from the offset
  /// the PDF gives it before [_buildPlacedLayout] cuts the piece there and
  /// starts the next one on its own offset. 0.02 em is 0.24pt at 12pt - an
  /// order of magnitude under the drift this fixes, and small enough that the
  /// difference is invisible where it is tolerated.
  static const double _placementToleranceEm = 0.02;

  /// The most [_buildPlacedLayout] widens a substitute's glyph shapes to meet
  /// the PDF's advances. A narrower substitute is drawn at (nearly) its own
  /// proportions instead, and its pieces are placed - centred in their slots -
  /// at the PDF's offsets like any other disagreement.
  ///
  /// Impeller rasterizes a glyph at the transform's *larger* axis scale and
  /// maps it back down the other one, which snaps each glyph's vertical extent
  /// on its own: under a horizontal stretch the baseline of a stemmed `l`
  /// lands a device pixel away from an `n` beside it, and a heading reads as
  /// bouncing (Arial-Black drawn in TeX Gyre Heros, ~1.2x). Measured with
  /// `flutter test --enable-impeller` at 1 px/pt: 1.04 already shows it at
  /// some sub-pixel baselines, 1.02 and below never did, and compression
  /// (scale < 1) is exact - the larger axis is then the vertical one.
  static const double _maxPlacedShapeStretch = 1.02;

  /// A run laid out at the PDF's own pen offsets (#649) instead of at the
  /// substitute's cumulative advances, served from the run cache. The key
  /// carries the offsets as well as everything [_styleFor] reads, because the
  /// same text under different advances is a different layout.
  _TextLayout _placedLayout(PdfTextRun run, List<double> offsets) {
    // Tc/Tw are in the key as well as the offsets: they set the shape scale
    // and where the pieces are cut, and two runs can share an offset table
    // without sharing them.
    final key = _RunLayoutKey(run, _offsetsHash(offsets));
    // A run with nothing to scale against falls back to whole-run shaping,
    // cached under this key too so the failed attempt is not repeated.
    return _cachedLayout(
        key, () => _buildPlacedLayout(run, offsets) ?? _shapeLayout(run));
  }

  /// Builds the layout [_placedLayout] caches: one part per shapeable **piece**
  /// of a word - a maximal span the substitute can shape tight without any
  /// character landing more than [_placementToleranceEm] from its own PDF
  /// offset - drawn at the offset of that piece's first character, so nothing
  /// can drift from the geometry selection and search are computed from. A word
  /// the substitute agrees with is one piece; a run of prose against a
  /// mismatched substitute, or one whose Tc the shaped text does not carry,
  /// cuts as often as the tolerance demands and spends each disagreement at a
  /// cut instead of accumulating it. Whitespace lays no ink down and is
  /// positioned by the offsets around it, so it gets no part at all.
  ///
  /// Pieces rather than characters because the draw call is the cost: a
  /// `drawParagraph` per character measured 3.7x the record pass and 1.6x the
  /// full DPR-2 raster on a page of non-embedded prose. Shaping a piece whole
  /// also keeps its internal kerning, which the PDF's own advances do not
  /// contradict at this tolerance.
  ///
  /// The glyph *shapes* take one uniform horizontal scale, so their proportions
  /// stay even (scaling each word to its own advance would squeeze an `i` far
  /// harder than an `o`). That scale is
  /// `Σ natural ÷ Σ PDF glyph width` over the ink-bearing characters alone, so
  /// neither the substitute's idea of a space (Skia's width for a lone
  /// whitespace layout is not something to build on) nor the run's Tc/Tw can
  /// skew it: the PDF's width for a glyph is its pen step less the spacing
  /// that follows it ([PdfTextRun.glyphWidthAt]), because spacing is a gap to
  /// open, never a shape to stretch. A `( 3)Tj` under a `15.137 Tc` - a CAD
  /// export reaching the next table column - is a digit in a 2.24 em step, and
  /// scaling it to that step drew it four times too wide. The scale only
  /// narrows freely; it widens by at most [_maxPlacedShapeStretch], and a
  /// substitute narrower than that is placed piece by piece instead.
  ///
  /// A uniform scale only matches the substitute to the PDF on average. Where
  /// a face's proportions differ - Helvetica standing in for an unembedded
  /// Minion, whose `i` is wider and whose `e` is narrower - each piece is then
  /// fitted into the slot the PDF gives it ([pdfFitSubstitutedPiece]):
  /// centred when it draws narrower, so the difference falls either side of it
  /// instead of as a gap inside the word, and squeezed when it draws wider, so
  /// it no longer runs into its neighbour. A piece within the cut tolerance of
  /// its slot - every piece of a metric-compatible clone - is untouched.
  ///
  /// The caller derives `scaleX = run.width × renderSize ÷ layout.width` and
  /// paints under `scaleX / renderSize`, so reporting `run.width × k` for a
  /// layout laid out at `k` units per em recovers `renderSize ÷ k` whatever the
  /// run's total advance is - and every part lands in exactly its own slot.
  ///
  /// Null when there is nothing measurable to scale against.
  _TextLayout? _buildPlacedLayout(PdfTextRun run, List<double> offsets) {
    final text = run.text;
    final suffix = _glyphKeySuffix(run);
    // Each ink-bearing character's glyph-cache layout, by code-unit index,
    // resolved once here for the cut and emit passes below to share.
    final glyphs = List<_TextLayout?>.filled(text.length, null);
    var natural = 0.0; // Σ natural width of the ink-bearing glyphs
    var advance = 0.0; // Σ width the PDF gives the same glyphs, spacing off
    for (var i = 0; i < text.length;) {
      final step = _runeLengthAt(text, i);
      if (!_isTrimWhitespace(text.codeUnitAt(i))) {
        final width = run.glyphWidthAt(i, step);
        if (width == null) return null;
        final glyph = glyphs[i] = _glyphLayout(_runeAt(text, i), run, suffix);
        natural += glyph.width;
        advance += width;
      }
      i += step;
    }
    if (natural <= 0 || advance <= 0) return null;

    // The resolved layouts are borrowed from the glyph cache, not owned, so a
    // run with more distinct characters than the cache holds could have an
    // early one evicted - and disposed - by a later insert. Such a one is
    // looked up again; one still alive is safe to retain whether or not the
    // cache still lists it.
    _TextLayout glyphAt(int i) {
      final glyph = glyphs[i]!;
      if (!glyph._disposed) return glyph;
      return glyphs[i] = _glyphLayout(_runeAt(text, i), run, suffix);
    }

    // Layout units per em: the glyph layouts are shaped at 100 per em
    // ([_styleFor]), so k below 100 stretches the shapes - capped at
    // [_maxPlacedShapeStretch].
    final k = math.max(natural / advance, 100 / _maxPlacedShapeStretch);
    final parts = <_GlyphRun>[];
    double? baseline;
    TextStyle? style;

    // Where `[from, to)` sits in the slot the PDF gives it, when it draws
    // [drawn] layout units wide: pinned to its first character's offset,
    // then centred or squeezed there if the substitute's proportions differ
    // from the PDF's ([pdfFitSubstitutedPiece]). Returns the origin in
    // layout units and the horizontal squeeze.
    (double, double) fit(int from, int to, double drawn) {
      var last = to - 1;
      if (last > from && _runeLengthAt(text, last - 1) == 2) last--;
      final slot = offsets[last] -
          offsets[from] +
          run.glyphWidthAt(last, _runeLengthAt(text, last))!;
      final fitted = pdfFitSubstitutedPiece(slot: slot, drawn: drawn / k);
      return ((offsets[from] + fitted.shift) * k, fitted.scaleX);
    }

    // Emits `[from, to)` drawn from the offset the PDF gives its first
    // character. A single character is served from the glyph cache the
    // measuring pass above has already filled: retaining that painter beats
    // shaping a fresh paragraph for every character of every unique CAD label,
    // and the retained reference keeps it alive if the glyph-cache LRU later
    // drops its own ownership (disposing this layout releases it again).
    void emit(int from, int to) {
      if (to - from == _runeLengthAt(text, from)) {
        final glyph = glyphAt(from).retain();
        baseline ??= glyph.baseline;
        final (dx, scaleX) = fit(from, to, glyph.width);
        parts.add(_GlyphRun(glyph, dx, scaleX));
        return;
      }
      // A longer piece is shaped whole, through the piece cache: the same word
      // on the next line - a different run - reuses this paragraph, retained
      // like a glyph so either owner may let go first.
      final piece = text.substring(from, to);
      final part = _pieceCache.getOrAdd('$piece\u0000$suffix', () {
        style ??= _styleFor(run, foreground: null, applySpacing: false);
        return _shapeString(piece, style!);
      }).retain();
      baseline ??= part.baseline;
      final (dx, scaleX) = fit(from, to, part.width);
      parts.add(_GlyphRun(part, dx, scaleX));
    }

    if (debugWholeLabels) {
      final label =
          _wholeLabel(run, offsets, k, suffix, (i) => glyphAt(i).width);
      if (label != null) {
        final (from, layout) = label;
        return _TextLayout.composed([
          _GlyphRun(layout, offsets[from] * k)
        ], run.width * k, layout.baseline, ownsParts: true);
      }
    }

    var i = 0;
    while (i < text.length) {
      if (_isTrimWhitespace(text.codeUnitAt(i))) {
        i++;
        continue;
      }
      var end = i;
      while (end < text.length && !_isTrimWhitespace(text.codeUnitAt(end))) {
        end += _runeLengthAt(text, end);
      }
      // Cut the word into the longest pieces that can be shaped tight without
      // any character landing more than [_placementToleranceEm] from its own
      // PDF offset, each drawn at the offset of its first character. A word
      // whose substitute already agrees comes out whole - one part, shaping and
      // kerning intact - and every disagreement, whether the substitute's own
      // drift or a Tc the shaped text does not carry, is spent at a cut instead
      // of accumulating across the word.
      var start = i;
      var shaped = 0.0; // px shaped since [start]
      for (var j = i; j < end;) {
        if (j > start &&
            (shaped / k - (offsets[j] - offsets[start])).abs() >
                _placementToleranceEm) {
          emit(start, j);
          start = j;
          shaped = 0;
        }
        // The substitute's own advance stands in for where the shaped piece
        // puts this character: cross-character kerning is unaccounted for, a
        // fraction of the tolerance, and it can only cut a piece sooner.
        shaped += glyphAt(j).width;
        j += _runeLengthAt(text, j);
      }
      emit(start, end);
      i = end;
    }
    if (parts.isEmpty) return null;
    return _TextLayout.composed(parts, run.width * k, baseline ?? 0,
        ownsParts: true);
  }

  /// [run] shaped as one paragraph, spaces included, when that puts every word
  /// where the PDF does - or null when it must be drawn word by word. Returns
  /// the first ink-bearing index, whose offset the paragraph is drawn at, and
  /// the layout, owned by the caller.
  ///
  /// A drawing's labels ("D-5591 4010mm", "N1000.250 E7999.750") are nearly all
  /// unique, so neither the run cache nor the word cache saves shaping them,
  /// and every paragraph is a draw call each replay pays again: one per label
  /// instead of one per word halves both.
  ///
  /// Two checks keep the words on the PDF's offsets, both to
  /// [_wholeLabelToleranceEm]. The glyphs' own advances must reproduce every
  /// character's offset, which rules out Tw, `TJ` gaps and a substitute with
  /// other proportions before anything is shaped. Then the shaped width must
  /// equal the sum of those advances: kerning is the one thing that could move
  /// a later word, and it shows there.
  (int, _TextLayout)? _wholeLabel(PdfTextRun run, List<double> offsets,
      double k, String suffix, double Function(int index) glyphWidth) {
    final text = run.text;
    var from = 0;
    var to = text.length;
    while (from < to && _isTrimWhitespace(text.codeUnitAt(from))) {
      from++;
    }
    while (to > from && _isTrimWhitespace(text.codeUnitAt(to - 1))) {
      to--;
    }
    // Prose is left to the word cache: its words repeat, and it kerns, so the
    // paragraph would nearly always be shaped only to be thrown away.
    var digits = 0;
    var spaces = 0;
    for (var i = from; i < to; i++) {
      final cu = text.codeUnitAt(i);
      if (_isAsciiDigit(cu)) {
        digits++;
      } else if (cu == 0x20) {
        spaces++;
      } else if (cu < 0x20 || cu > 0x7E) {
        return null;
      }
    }
    if (spaces == 0 || digits * 3 < to - from - spaces) return null;

    // A lone space has no width Skia can be asked for, so it is measured
    // between two digits, once per face and colour.
    TextStyle style() => _styleFor(run, foreground: null, applySpacing: false);
    final space = _pieceCache
            .getOrAdd('0 0\u0000$suffix', () => _shapeString('0 0', style()))
            .width -
        2 * _glyphLayout(0x30, run, suffix).width;
    var natural = 0.0;
    for (var i = from; i < to; i++) {
      if ((natural / k - (offsets[i] - offsets[from])).abs() >
          _wholeLabelToleranceEm) {
        return null;
      }
      natural += text.codeUnitAt(i) == 0x20 ? space : glyphWidth(i);
    }
    final layout = _shapeString(text.substring(from, to), style());
    if ((layout.width - natural).abs() / k > _wholeLabelToleranceEm) {
      layout.dispose();
      return null;
    }
    return (from, layout);
  }

  /// How far, in em, [_wholeLabel] may put a character from its PDF offset.
  /// A tenth of [_placementToleranceEm]: a label it accepts is drawn where the
  /// word-by-word layout would draw it, to under a tenth of a pixel at 50 px
  /// per em.
  static const double _wholeLabelToleranceEm = 0.002;

  /// One laid-out [TextPainter] for [text] in [style], owned by the caller.
  _TextLayout _shapeString(String text, TextStyle style) {
    debugTextPainterBuilds++;
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    return _TextLayout(painter, painter.width,
        painter.computeDistanceToActualBaseline(TextBaseline.alphabetic));
  }

  /// Order-sensitive hash of a run's character offsets, for the layout key.
  static int _offsetsHash(List<double> offsets) {
    var h = 0x811c9dc5;
    for (final offset in offsets) {
      h = ((h ^ offset.hashCode) * 0x01000193) & 0x3FFFFFFF;
    }
    return h;
  }

  /// 2 when [i] starts a surrogate pair in [s], 1 otherwise.
  static int _runeLengthAt(String s, int i) {
    final cu = s.codeUnitAt(i);
    if (cu < 0xD800 || cu > 0xDBFF || i + 1 >= s.length) return 1;
    final low = s.codeUnitAt(i + 1);
    return low >= 0xDC00 && low <= 0xDFFF ? 2 : 1;
  }

  /// The code point starting at [i] in [s].
  static int _runeAt(String s, int i) => _runeLengthAt(s, i) == 2
      ? 0x10000 +
          ((s.codeUnitAt(i) - 0xD800) << 10) +
          (s.codeUnitAt(i + 1) - 0xDC00)
      : s.codeUnitAt(i);

  /// Whether [text] can be painted one character at a time at positions the
  /// caller dictates.
  ///
  /// Unlike [_composableRun] this does not care about kerning - the PDF's
  /// offsets replace it - only that the script needs no shaping: one glyph per
  /// character, in logical order, with no combining marks, joining behaviour,
  /// reordering, or format characters. So it admits Latin, Greek, Cyrillic,
  /// the common symbol blocks and CJK/kana/Hangul-syllable text (ordinary
  /// prose, which [_composableRun] excludes outright), and rejects Arabic,
  /// Hebrew, Indic, South-East Asian, Hangul jamo, combining sequences and
  /// anything astral, all of which keep whole-run shaping.
  static bool _placeableRun(String text) {
    for (var i = 0; i < text.length; i++) {
      if (!_placeableChar(text.codeUnitAt(i))) return false;
    }
    return true;
  }

  static bool _placeableChar(int cu) =>
      // ASCII printable, Latin-1 Supplement, Latin Extended-A/B, IPA and the
      // spacing modifier letters (0x2B0-0x2FF); 0x300+ is combining marks.
      (cu >= 0x20 && cu <= 0x2FF && cu != 0x7F) ||
      // Greek and Coptic; Cyrillic either side of its combining block
      // (0x483-0x489).
      (cu >= 0x370 && cu <= 0x482) ||
      (cu >= 0x48A && cu <= 0x52F) ||
      // General punctuation, minus the format and bidi controls at 0x200B-
      // 0x200F / 0x202A-0x202E / 0x2060+, and minus the combining marks at
      // 0x20D0+.
      (cu >= 0x2010 && cu <= 0x2027) ||
      (cu >= 0x2030 && cu <= 0x205E) ||
      (cu >= 0x20A0 && cu <= 0x20BF) ||
      // Letterlike, number forms, arrows, maths, technical, enclosed
      // alphanumerics, box drawing, geometric shapes and dingbats.
      (cu >= 0x2100 && cu <= 0x23FF) ||
      (cu >= 0x2460 && cu <= 0x27BF) ||
      // CJK punctuation and kana, minus the combining voiced marks
      // (0x3099/0x309A); ideographs; Hangul syllables (precomposed - jamo at
      // 0x1100 compose and are excluded); CJK compatibility; halfwidth and
      // fullwidth forms.
      (cu >= 0x3000 && cu <= 0x3098) ||
      (cu >= 0x309B && cu <= 0x30FF) ||
      (cu >= 0x3400 && cu <= 0x4DBF) ||
      (cu >= 0x4E00 && cu <= 0x9FFF) ||
      (cu >= 0xAC00 && cu <= 0xD7A3) ||
      (cu >= 0xF900 && cu <= 0xFAFF) ||
      (cu >= 0xFF01 && cu <= 0xFFEE);

  /// Whether [text] can be composed from independent per-character layouts
  /// without visibly changing the result. Composition drops cross-character
  /// kerning, so the run must contain no kernable adjacency: every character is
  /// an ASCII digit, uppercase letter, space, or common technical punctuation
  /// (no lowercase - those ligate), AND a letter only ever neighbours a digit or
  /// a space, never another letter or punctuation. That is exactly the shape of
  /// coordinate/survey/part labels ("N1234.567 E7654.321", "PLATE 12/48"), where
  /// tabular digits and isolated letters do not kern - a real-Chrome probe put
  /// the whole-run-vs-composed pixel diff at 0% for such runs and 20-56% for
  /// kerning-pair uppercase words (PAY, AVENUE, WATER), which this gate excludes.
  static bool _composableRun(String text) =>
      text.isNotEmpty && _composableSpan(text, 0, text.length);

  /// [_composableRun] over `text[from, to)`, without cutting the substring.
  static bool _composableSpan(String text, int from, int to) {
    for (var i = from; i < to; i++) {
      final cu = text.codeUnitAt(i);
      if (!_composableChar(cu)) return false;
      // A letter may only sit next to a digit or a space; a letter beside
      // another letter or beside punctuation is a kerning pair in the
      // substitute fonts, so the whole run falls back to whole-run shaping.
      if (i > from) {
        final prev = text.codeUnitAt(i - 1);
        final curLetter = _isAsciiUpper(cu);
        final prevLetter = _isAsciiUpper(prev);
        if (curLetter && !(_isAsciiDigit(prev) || prev == 0x20)) return false;
        if (prevLetter && !(_isAsciiDigit(cu) || cu == 0x20)) return false;
      }
    }
    return true;
  }

  static bool _isAsciiUpper(int cu) => cu >= 0x41 && cu <= 0x5A;
  static bool _isAsciiDigit(int cu) => cu >= 0x30 && cu <= 0x39;
  static bool _composableChar(int cu) =>
      _isAsciiDigit(cu) ||
      _isAsciiUpper(cu) ||
      cu == 0x20 || // space
      _composablePunct.contains(cu);

  // . , - + / : = ( ) % # * _
  static const _composablePunct = <int>{
    0x2E,
    0x2C,
    0x2D,
    0x2B,
    0x2F,
    0x3A,
    0x3D,
    0x28,
    0x29,
    0x25,
    0x23,
    0x2A,
    0x5F,
  };

  /// The em-space [ui.Path] for a glyph outline, built once per outline
  /// instance and memoized by identity. Glyph outlines fill nonzero.
  static ui.Path _glyphUiPath(PdfPath outline) =>
      _glyphPaths[outline] ??= _toUiPath(outline, PdfFillRule.nonzero);

  /// Draws real glyph outlines from the embedded font. The run transform
  /// maps em space (y-up) to page space, so no unflip is needed.
  void _drawGlyphOutlines(PdfTextRun run) {
    final path = ui.Path();
    _appendGlyphOutlines(path, run);
    if (run.fill) {
      final gradient = run.gradient;
      final Paint paint;
      if (gradient != null) {
        paint = Paint()
          ..blendMode = _fillElementBlend
          ..shader = _shaderFor(gradient)
          ..color = const Color(0xFFFFFFFF)
              .withValues(alpha: run.fillAlpha.clamp(0, 1));
      } else {
        paint = _solidFillPaint(run.color, run.fillAlpha);
      }
      canvas.drawPath(path, paint);
      // Stem darkening (#912): composite the same shape again so partially
      // covered stem pixels rise while fully covered ones stay put.
      final darkening = _canDarkenGlyphFill(run)
          ? glyphDarkeningFor(run.transform.scaleFactor)
          : 0.0;
      if (darkening > 0) {
        canvas.drawPath(
          path,
          Paint()
            ..color = _toColor(run.color, 1).withValues(alpha: darkening)
            ..blendMode = _fillElementBlend,
        );
      }
    }
    // The outline path is already in page space; stroke width is page-space,
    // floored at one device pixel like every other stroke ([strokeWidthFor]).
    if (run.strokeColor != null) {
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidthFor(run.strokeWidth)
          ..color = _toColor(run.strokeColor!, run.strokeAlpha)
          ..blendMode = _strokeElementBlend,
      );
    }
  }

  static final Float64List _glyphMatrixScratch = Float64List(16)
    ..[10] = 1
    ..[15] = 1;

  /// Appends an embedded run's glyph contours directly through their
  /// glyph-to-page transforms. Passing the matrix to [ui.Path.addPath] avoids
  /// allocating one transformed path per glyph (and gives batched replay one
  /// destination for many adjacent runs).
  static void _appendGlyphOutlines(ui.Path path, PdfTextRun run) {
    final transform = run.transform;
    // Reuse one scratch matrix per isolate on native (Path.addPath copies it
    // immediately across FFI); web takes a snapshot per deferred command below.
    final matrix = _glyphMatrixScratch
      ..[0] = transform.a
      ..[1] = transform.b
      ..[4] = transform.c
      ..[5] = transform.d
      ..[12] = transform.e
      ..[13] = transform.f;
    for (final glyph in run.glyphs!) {
      final outline = glyph.outline;
      if (outline == null) continue;
      matrix[12] = glyph.offset * transform.a +
          glyph.offsetY * transform.c +
          transform.e;
      matrix[13] = glyph.offset * transform.b +
          glyph.offsetY * transform.d +
          transform.f;
      // Flutter web's Path is lazy: addPath retains the matrix object in an
      // AddPathCommand until CanvasKit materializes the destination path. If
      // every glyph receives this same mutable list, they all observe a later
      // glyph's translation and collapse into the corrupted text seen on the
      // Time Without Tide pages. Native Path consumes the matrix immediately,
      // so keep its allocation-free loop; web needs a value snapshot per
      // deferred command.
      path.addPath(
        _glyphUiPath(outline),
        Offset.zero,
        matrix4: debugGlyphPathMatrixForEngine(matrix),
      );
    }
  }

  /// Returns the matrix representation appropriate for an immediate or lazy
  /// engine path command.
  @visibleForTesting
  static Float64List debugGlyphPathMatrixForEngine(
    Float64List matrix, {
    bool deferred = kIsWeb,
  }) =>
      deferred ? Float64List.fromList(matrix) : matrix;

  /// Materializes the combined outline bounds used by the web regression test.
  @visibleForTesting
  static Rect debugEmbeddedGlyphPathBounds(PdfTextRun run) {
    final path = ui.Path();
    _appendGlyphOutlines(path, run);
    return path.getBounds();
  }

  @override
  void drawImage(PdfImageRequest request) {
    final image = images[pdfImageKey(request)];
    if (image == null) return; // not decodable (yet): skip silently
    final softMask = pdfGpuSoftMaskOf(image);
    // antialiased edges leave hairline seams between abutting image slices
    // (PowerPoint and scanners split large images into strips)
    final paint = Paint()
      ..filterQuality = FilterQuality.medium
      ..isAntiAlias = false
      ..blendMode = softMask == null ? _fillElementBlend : BlendMode.srcOver;
    if (request.isStencil) {
      // stencil masks paint the fill color through the mask's alpha
      paint.colorFilter = ColorFilter.mode(
          _toColor(request.stencilColor, request.alpha), BlendMode.srcIn);
    } else {
      paint.color = Color.from(alpha: request.alpha, red: 0, green: 0, blue: 0);
    }
    canvas.save();
    canvas.transform(_toFloat64(request.transform));
    // image space: unit square, y-up; image pixels: y-down from the top
    canvas.translate(0, 1);
    canvas.scale(1, -1);
    if (softMask != null) {
      // Isolate the base + mask so the PDF blend mode applies to the finished
      // composite, not to the base against a transparent temporary surface.
      // The mask JPEG is grayscale, so its red sample is the specified alpha.
      canvas.saveLayer(
        const Rect.fromLTWH(0, 0, 1, 1),
        Paint()..blendMode = _fillElementBlend,
      );
    }
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      const Rect.fromLTWH(0, 0, 1, 1),
      paint,
    );
    if (softMask != null) {
      // The dstIn and the red->alpha filter go on a *layer* paint, not on the
      // mask's own draw paint. Impeller ignores a draw paint's blend mode when
      // that same paint also carries a colour filter: the mask then composites
      // srcOver, painting its filtered samples (opaque black where the mask is
      // white) over the base instead of cutting the base's alpha - every
      // /SMask'd JPEG on the page turns into a black rectangle (#675). Skia
      // honours both on one paint, and both engines honour this shape.
      canvas.saveLayer(
        const Rect.fromLTWH(0, 0, 1, 1),
        Paint()
          ..blendMode = BlendMode.dstIn
          ..colorFilter = const ColorFilter.matrix(_redToAlpha),
      );
      canvas.drawImageRect(
        softMask,
        Rect.fromLTWH(
          0,
          0,
          softMask.width.toDouble(),
          softMask.height.toDouble(),
        ),
        const Rect.fromLTWH(0, 0, 1, 1),
        Paint()
          ..filterQuality = FilterQuality.medium
          ..isAntiAlias = false,
      );
      canvas.restore();
      canvas.restore();
    }
    canvas.restore();
  }

  TextStyle _styleFor(PdfTextRun run,
      {Paint? foreground, bool applySpacing = true}) {
    final name = run.fontName ?? '';
    final cjk = _cjkPrimaryFontFor(name);
    final symbol = pdfSymbolFamily(name);
    // Symbolic families have no metric-compatible clone to bundle, so they keep
    // asking for a host symbol face; everything else draws in the bundled
    // TeX Gyre face whose advances match the PDF's own (font_substitution.dart).
    final substitute =
        symbol != null ? null : pdfBundledSubstituteFor(name, serif: run.serif);
    return TextStyle(
      color: foreground == null ? _toColor(run.color, run.fillAlpha) : null,
      foreground: foreground,
      fontSize: 100,
      fontFamily: cjk ?? substitute?.packageFamily ?? symbol,
      fontFamilyFallback: cjk != null
          ? _cjkFontFallbacks
          : substitute == null
              ? _symbolFontFallbacks
              : _substituteFontFallbacks[substitute]!,
      fontWeight: name.contains('Bold') ? FontWeight.bold : FontWeight.normal,
      fontStyle: name.contains('Italic') || name.contains('Oblique')
          ? FontStyle.italic
          : FontStyle.normal,
      // Reproduce the PDF's Tc/Tw as real tracking/word spacing (em → the 100px
      // render em) so the substitute's own advances match run.width. Without
      // this the layout is tight and run.width's spacing is recovered by
      // stretching the glyph shapes - which explodes when a space carries a
      // large Tw (issue: over-wide table digits). letterSpacing/wordSpacing 0
      // (the common case) is a no-op, so unspaced runs are unchanged. A
      // per-character layout opts out: its caller places it from the PDF's own
      // offsets, which already carry Tc/Tw.
      letterSpacing: applySpacing ? run.letterSpacing * 100 : 0,
      wordSpacing: applySpacing ? run.wordSpacing * 100 : 0,
      height: 1,
    );
  }

  static const _cjkFontFallbacks = [
    // Apple platforms. Hiragino leads: it resolves where PingFang sometimes
    // does not, and covers both Japanese and (via Sans GB) Chinese.
    'Hiragino Sans', // Japanese kana/kanji
    'Hiragino Mincho ProN',
    'PingFang SC',
    'Songti SC',
    'Heiti SC',
    'Hiragino Sans GB',
    // Android/Linux distributions.
    'Noto Sans CJK SC',
    'Noto Sans CJK JP',
    'Noto Serif CJK JP',
    'Noto Serif CJK SC',
    'Source Han Sans SC',
    'Source Han Serif SC',
    // Windows.
    'Microsoft YaHei',
    'Yu Gothic',
    'MS Gothic',
    'SimSun',
    'SimHei',
  ];

  static const _defaultFontFallbacks = [
    // Shipped in the optional dart_pdf_editor_assets package (registered by
    // registerBundledEditorAssets), so Arabic (including presentation forms
    // copied from shaped PDFs), Hebrew, Greek and Cyrillic render consistently
    // even when the host's Helvetica substitute has no suitable fallback. When
    // that package isn't present this family simply isn't registered and the
    // later candidates apply.
    'packages/dart_pdf_editor_assets/DejaVu Sans',
    // The unprefixed family is used when this package itself is the Flutter
    // application under test, and by hosts that register DejaVu system-wide.
    'DejaVu Sans',
    // Platform Arabic faces. These also cover the Arabic Presentation Forms
    // commonly exposed by PDFs that store already-shaped text.
    'Geeza Pro',
    '.SF Arabic',
    'Noto Naskh Arabic',
    'Noto Sans Arabic',
    'Segoe UI',
    'Arial Unicode MS',
    'Hiragino Sans',
    'PingFang SC',
    'Noto Sans CJK SC',
    'Noto Sans CJK JP',
    'Source Han Sans SC',
    'Microsoft YaHei',
  ];

  /// What stands behind each bundled substitute when its optional asset isn't
  /// registered: the bare family name first - a host that registers the face
  /// system-wide, and this package's own tests, address it that way - then the
  /// host faces that carry the same metrics, then the shared script-coverage
  /// chain above. A run only ever reaches DejaVu for a character the metric
  /// clone has no glyph for.
  static final Map<PdfBundledSubstitute, List<String>>
      _substituteFontFallbacks = {
    for (final substitute in PdfBundledSubstitute.values)
      substitute: [
        substitute.family,
        ...substitute.systemFallbacks,
        ..._defaultFontFallbacks,
      ],
  };

  static const _symbolFontFallbacks = [
    'packages/dart_pdf_editor_assets/DejaVu Sans',
    'Noto Sans Symbols',
    'Noto Sans Symbols 2',
    'DejaVu Sans',
    'Apple Symbols',
    'Segoe UI Symbol',
  ];

  static String? _cjkPrimaryFontFor(String name) {
    if (name.contains('ºÚÌå')) return 'Heiti SC'; // 黑体
    if (name.contains('ËÎÌå') ||
        name.contains('·ÂËÎ') ||
        name.contains('Ð¡±êËÎ')) {
      return 'STSong'; // 宋体 / 仿宋 / 小标宋
    }
    // Japanese CID fonts (Adobe-Japan1): pick a matching system face so the
    // weight/serif roughly tracks the document's. Tokens are specific enough
    // to avoid Latin look-alikes (we never match a bare "Gothic").
    if (name.contains('Mincho') ||
        name.contains('HeiseiMin') ||
        name.contains('Ryumin') ||
        name.contains('KozMin')) {
      return 'Hiragino Mincho ProN';
    }
    if (name.contains('HeiseiKakuGo') ||
        name.contains('GothicBBB') ||
        name.contains('KozGo') ||
        name.contains('Kaku') ||
        name.contains('MS-Gothic')) {
      return 'Hiragino Sans';
    }
    return null;
  }

  static Color _toColor(PdfColor color, double alpha) => Color.from(
        alpha: alpha.clamp(0, 1),
        red: color.red.clamp(0, 1),
        green: color.green.clamp(0, 1),
        blue: color.blue.clamp(0, 1),
      );

  static ui.Shader _shaderFor(PdfGradient gradient, {PdfMatrix? transform}) {
    final colors = [for (final c in gradient.colors) _toColor(c, 1)];
    final stops = List<double>.of(gradient.stops);
    // /Extend false paints nothing beyond that end: a zero-width
    // transparent stop makes TileMode.clamp continue with transparency
    // instead of the terminal color.
    if (!gradient.extendStart && colors.isNotEmpty) {
      colors.insert(0, colors.first.withAlpha(0));
      stops.insert(0, stops.first);
    }
    if (!gradient.extendEnd && colors.isNotEmpty) {
      colors.add(colors.last.withAlpha(0));
      stops.add(stops.last);
    }
    final matrix = _toFloat64(transform ?? gradient.transform);
    final c = gradient.coords;
    return gradient.isRadial
        ? ui.Gradient.radial(Offset(c[3], c[4]), c[5], colors, stops,
            TileMode.clamp, matrix, Offset(c[0], c[1]), c[2])
        : ui.Gradient.linear(Offset(c[0], c[1]), Offset(c[2], c[3]), colors,
            stops, TileMode.clamp, matrix);
  }

  ui.Path _cachedUiPath(PdfPath path, PdfFillRule rule) =>
      pathCache?.pathFor(path, rule, () => _toUiPath(path, rule)) ??
      _toUiPath(path, rule);

  static ui.Path _toUiPath(PdfPath path, PdfFillRule rule) {
    final out = _emptyUiPath(rule);
    _appendUiPath(out, path);
    return out;
  }

  static ui.Path _emptyUiPath(PdfFillRule rule) => ui.Path()
    ..fillType = rule == PdfFillRule.evenOdd
        ? PathFillType.evenOdd
        : PathFillType.nonZero;

  static void _appendUiPath(ui.Path out, PdfPath path) {
    final cursor = path.cursor();
    while (cursor.moveNext()) {
      switch (cursor.verb) {
        case PdfPathVerb.moveTo:
          out.moveTo(cursor.x1, cursor.y1);
        case PdfPathVerb.lineTo:
          out.lineTo(cursor.x1, cursor.y1);
        case PdfPathVerb.cubicTo:
          out.cubicTo(
              cursor.x1, cursor.y1, cursor.x2, cursor.y2, cursor.x3, cursor.y3);
        case PdfPathVerb.close:
          out.close();
      }
    }
  }

  /// [m] as a column-major 4x4, filled directly: a list literal copied through
  /// `Float64List.fromList` costs a second allocation and a copy per text run.
  /// Fresh per call, never a shared scratch buffer - a gradient hands its
  /// matrix to a [ui.Gradient], and web engine objects have been caught
  /// holding a mutable matrix before reading it (#659's lazy `Path.addPath`).
  static Float64List _toFloat64(PdfMatrix m) => Float64List(16)
    ..[0] = m.a
    ..[1] = m.b
    ..[4] = m.c
    ..[5] = m.d
    ..[10] = 1
    ..[12] = m.e
    ..[13] = m.f
    ..[15] = 1;
}

/// The run-layout cache key: everything [CanvasPdfDevice._styleFor] reads
/// (text, font, exact colour + fill alpha, Tc/Tw) plus, for an exactly placed
/// run, the hash of its pen offsets.
///
/// It replaces a string that formatted six doubles per drawn run - on a page of
/// ~1,700 short substituted runs that formatting, hashing and comparing was a
/// fifth of the whole replay, cache hit or not. The hash is computed once, and
/// the cheap fields are compared before the text. Doubles compare exactly, not
/// quantized (runs whose colours differ below 1/255 are distinct layouts, as
/// they always were), and NaN equals NaN: a key unequal to itself could never
/// be found again to evict, and on dart2js that spins the cache's trim loop.
final class _RunLayoutKey {
  _RunLayoutKey(PdfTextRun run, this.offsetsHash)
      : text = run.text,
        font = run.fontName,
        serif = run.serif,
        red = run.color.red,
        green = run.color.green,
        blue = run.color.blue,
        alpha = run.fillAlpha,
        letterSpacing = run.letterSpacing,
        wordSpacing = run.wordSpacing,
        hashCode = Object.hash(
            run.text,
            run.fontName,
            run.serif,
            _h(run.color.red),
            _h(run.color.green),
            _h(run.color.blue),
            _h(run.fillAlpha),
            _h(run.letterSpacing),
            _h(run.wordSpacing),
            offsetsHash);

  final String text;
  final String? font;
  final bool serif;
  final double red, green, blue, alpha, letterSpacing, wordSpacing;

  /// [CanvasPdfDevice._offsetsHash] of an exactly placed run's pen offsets;
  /// null for a whole-run layout, so the two never share an entry.
  final int? offsetsHash;

  @override
  final int hashCode;

  static int _h(double d) => d.isNaN ? 0x7ff8 : d.hashCode;
  static bool _same(double a, double b) => a == b || (a.isNaN && b.isNaN);

  @override
  bool operator ==(Object other) =>
      other is _RunLayoutKey &&
      other.hashCode == hashCode &&
      other.offsetsHash == offsetsHash &&
      _same(other.red, red) &&
      _same(other.green, green) &&
      _same(other.blue, blue) &&
      _same(other.alpha, alpha) &&
      _same(other.letterSpacing, letterSpacing) &&
      _same(other.wordSpacing, wordSpacing) &&
      other.font == font &&
      other.serif == serif &&
      other.text == text;
}

/// A laid-out substituted-text painter plus the metrics the renderer needs.
/// The painter's paragraph is immutable after layout and repaints at any
/// canvas transform, so one entry serves every occurrence of the run; width
/// and baseline are constant for a given (text, font, colour) so the per-run
/// horizontal squeeze (scaleX) and baseline offset are recomputed cheaply.
class _TextLayout {
  /// A whole-run layout: one [TextPainter] the cache owns and disposes.
  _TextLayout(TextPainter this.painter, this.width, this.baseline)
      : parts = null,
        ownsParts = false;

  /// A run built from several sub-layouts.
  ///
  /// With [ownsParts] false (#454's per-character composition) the parts are
  /// glyph-cache layouts this one does NOT own; such a layout is transient -
  /// built per paint, never cached - so the referenced glyphs cannot be
  /// evicted under it on the single thread. With [ownsParts] true (#649's
  /// word placement) this layout holds a reference of its own to every part -
  /// retained from the glyph or word-piece cache - which is what lets it be
  /// cached: nothing else can dispose them out from under it.
  _TextLayout.composed(List<_GlyphRun> this.parts, this.width, this.baseline,
      {this.ownsParts = false})
      : painter = null;

  final TextPainter? painter;
  final List<_GlyphRun>? parts;

  /// Whether [dispose] must dispose [parts] as well as [painter].
  final bool ownsParts;
  final double width;
  final double baseline;
  int _references = 1;
  bool _disposed = false;

  /// Adds one owner of this immutable layout. Exact-placement run layouts use
  /// this for glyph-cache entries they embed: cache eviction and run eviction
  /// can then happen in either order without handing either owner a disposed
  /// paragraph.
  _TextLayout retain() {
    assert(!_disposed);
    _references++;
    return this;
  }

  /// Paints the run at [offset] in the painter's 100px-per-em space.
  void paint(Canvas canvas, Offset offset) {
    final p = painter;
    if (p != null) {
      p.paint(canvas, offset);
      return;
    }
    for (final g in parts!) {
      if (g.scaleX == 1) {
        g.glyph.painter!.paint(canvas, offset.translate(g.dx, 0));
        continue;
      }
      // A piece squeezed into the PDF's slot for it ([pdfFitSubstitutedPiece]),
      // scaled about its own origin.
      canvas
        ..save()
        ..translate(offset.dx + g.dx, 0)
        ..scale(g.scaleX, 1);
      g.glyph.painter!.paint(canvas, Offset(0, offset.dy));
      canvas.restore();
    }
  }

  /// Disposes what this layout owns: its own painter, and its references to
  /// its parts when it retained them rather than borrowed them.
  void dispose() {
    if (_disposed) return;
    _references--;
    if (_references > 0) return;
    _disposed = true;
    painter?.dispose();
    if (ownsParts) {
      for (final part in parts!) {
        part.glyph.dispose();
      }
    }
  }
}

/// One character's layout within a composed run: the shared glyph-cache
/// layout and its x-offset (natural, un-scaled 100px-per-em space).
class _GlyphRun {
  const _GlyphRun(this.glyph, this.dx, [this.scaleX = 1]);
  final _TextLayout glyph;
  final double dx;

  /// Horizontal squeeze applied about [dx]; 1 except for an exactly placed
  /// piece the substitute draws wider than the PDF's slot for it.
  final double scaleX;
}

class _ThinRectCacheEntry {
  const _ThinRectCacheEntry(this.maxThickness, this.rects);
  final double maxThickness;
  final List<double>? rects;
}

class _MergedCellCacheEntry {
  const _MergedCellCacheEntry(this.pixelRatio, this.fixedScale, this.cell);
  final double pixelRatio;
  final bool fixedScale;
  final PdfMergedCell? cell;
}
