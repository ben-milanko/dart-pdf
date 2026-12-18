import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:pdf_cos/pdf_cos.dart';

import 'document.dart';
import 'page.dart';

/// What the scanned line-art pass found or changed.
class PdfLineArtStats {
  const PdfLineArtStats({
    required this.drawingsConverted,
    required this.strokesReplaced,
    required this.pages,
    this.peakRasterBytes = 0,
    this.skipped = const [],
  });

  /// Runs of strokes rebuilt as one image each (or, for a survey, that
  /// would be).
  final int drawingsConverted;

  /// Vector strokes those images replace.
  final int strokesReplaced;

  /// Distinct pages involved.
  final int pages;

  /// The most 1-bit raster the pass held at once, in bytes. Detection works
  /// on runs, not pixels, so a survey holds none; a conversion holds one tile
  /// at a time, never more than its `maxRasterBytes`.
  final int peakRasterBytes;

  /// Drawings that qualified as scans but were left as vectors, and why.
  final List<PdfLineArtSkip> skipped;
}

/// A scanned drawing the pass recognised but could not convert.
class PdfLineArtSkip {
  const PdfLineArtSkip(
      {required this.page, required this.strokes, required this.reason});

  /// Zero-based page index.
  final int page;

  /// Strokes the drawing would have replaced.
  final int strokes;

  /// Human-readable cause, e.g. a work limit.
  final String reason;

  @override
  String toString() => 'Page ${page + 1}: a scanned drawing of $strokes '
      'strokes was left as vectors: $reason';
}

/// The fewest lattice strokes worth treating as a scanned drawing. Real
/// vector art (CAD hatching, charts) rarely lines up this many hairline,
/// pixel-quantized, mostly-touching segments.
const int pdfLineArtMinStrokes = 1000;

/// Coarsest print rounding (as a fraction of a pixel) the pass will undo.
/// Six significant digits of a 14000-unit coordinate are 0.1-unit steps,
/// half a pixel of a 0.2-unit scan grid. Each pixel edge still prints to a
/// distinct decimal while the step is under a pixel; past three quarters
/// the nearest edge is no longer clear-cut, so the geometry is left alone.
const double _maxPrintQuantumInPixels = 0.75;

/// Print rounding up to this fraction of a pixel is accepted value by value,
/// as it always was. Coarser rounding must also be verified as a population.
const double _trustedPrintQuantumInPixels = 0.26;

/// Fewest coordinates of one print magnitude that can verify coarse
/// rounding; with a chance hit rate near one half, 95% of 64 is not luck.
const int _minRoundedBandValues = 64;

/// The shortest a scan stroke can be written: `0 0 m 0 1 l S` plus a
/// separator.
const int _minStrokeBytes = 14;

// The translated-path fallback also keeps the placement of untouched paths.
// Bound its bookkeeping.
const int _maxTranslatedPaths = 250000;

bool _translation(Float64List n, int count) =>
    count == 6 &&
    n[0] == 1 &&
    n[1] == 0 &&
    n[2] == 0 &&
    n[3] == 1 &&
    n[4].isFinite &&
    n[5].isFinite;

/// Most distinct pixels one drawing may paint. This bounds the pass's work,
/// not its memory: there is no limit on a drawing's extent, since detection
/// works on runs and output is rasterized one bounded tile at a time. A
/// solidly black A0 sheet at 1200 dpi paints about 2.2 G pixels; real scans
/// are mostly paper. A drawing past it stays vectors and is reported in
/// [PdfLineArtStats.skipped].
const int pdfLineArtMaxInkPixels = 2147483648;

/// Default for the raster the pass holds at once (bytes): one tile of
/// [pdfLineArtMaxTilePixels] 1-bit samples.
const int pdfLineArtMaxRasterBytes = pdfLineArtMaxTilePixels >> 3;

/// Largest single image the pass writes (pixels). A bigger drawing is split
/// into a grid of abutting tiles, the way scanners write large pages as
/// strips: some readers cap one image's canvas (Safari at 16.7 MP), and a
/// tile only decodes when it is on screen.
const int pdfLineArtMaxTilePixels = 1 << 24;

/// Longest edge of a single image the pass writes (pixels).
const int pdfLineArtMaxTileEdge = 8192;

/// Rebuilds **scanned line art stored as vector strokes** as 1-bit image
/// masks.
///
/// Raster-to-vector converters (Rasterex and similar scan products) often
/// write a scanned drawing as one hairline stroke per run of black pixels -
/// hundreds of thousands of `x y m x y l S` triples on a single page. That is
/// a bitmap spelled out in content-stream syntax: megabytes on disk and a slow
/// page to draw. This pass finds those runs and paints the same pixels with
/// one Flate `/ImageMask` in their place, which is typically 10x smaller and
/// renders as a single image.
///
/// A run of paths becomes a candidate only when every one is stroked (`S`)
/// with no state change in between, so they share one opaque colour and the
/// order they paint in cannot matter. Within it, axis-aligned two-point
/// segments are fitted to a square pixel lattice: their cross-axis positions
/// must be pixel centres and their endpoints pixel edges (95% of them, to
/// within a tenth of a pixel, or within six-significant-digit print rounding
/// of large coordinates, under a pixel and verified magnitude by magnitude
/// against the grid the finely printed coordinates establish), at least
/// [pdfLineArtMinStrokes] must fit, the stroke must be no wider than a pixel,
/// and at least half of the painted pixels must touch a neighbour across the
/// run direction - which is what separates a scan (solid strokes several
/// pixels thick) from regular vector hatching. Square pixels keep evenly
/// spaced hatching from passing as a scan whose pixels are its spacing.
/// Segments off the lattice, curves and the other orientation stay vectors.
/// The same fit also handles adjacent balanced groups that only translate
/// before stroking each path; it never absorbs a change of paint or clip.
///
/// Only page content streams are rewritten (a form XObject inherits its
/// caller's colour and alpha, so the image could not reproduce them). Dashed
/// strokes, pattern colour, text objects and any transparency, blend mode,
/// soft mask or overprint state are left alone. Shared content streams are
/// skipped.
///
/// This is **visually lossless at the scan's own resolution** but not
/// pixel-identical (a hairline is one device pixel wide at any zoom; the image
/// is one scan pixel wide), so callers opt in. With [apply] false the
/// document is only surveyed. Mutates [document]'s loaded graph; a full
/// rewrite is required to persist it.
///
/// A drawing larger than [maxTilePixels] or [maxTileEdge] is written as a grid
/// of abutting tiles; empty tiles are left out. A drawing has no size limit:
/// detection works on the runs themselves, and output is rasterized one tile
/// at a time, each holding at most [maxRasterBytes] of samples (tiles shrink
/// to fit; the scan is never downsampled). [maxInkPixels] bounds the work of
/// one drawing; a drawing past it is reported in [PdfLineArtStats.skipped].
PdfLineArtStats convertPdfScannedLineArt(
  PdfDocument document, {
  bool apply = true,
  int deflateLevel = 9,
  int maxTilePixels = pdfLineArtMaxTilePixels,
  int maxTileEdge = pdfLineArtMaxTileEdge,
  int maxRasterBytes = pdfLineArtMaxRasterBytes,
  int maxInkPixels = pdfLineArtMaxInkPixels,
}) {
  // Tiles split columns on byte boundaries, so the smallest tile is one row
  // of eight pixels: one byte of samples.
  if (maxTilePixels < 8) {
    throw RangeError.range(maxTilePixels, 8, null, 'maxTilePixels');
  }
  if (maxTileEdge < 8) {
    throw RangeError.range(maxTileEdge, 8, null, 'maxTileEdge');
  }
  if (maxRasterBytes < 1) {
    throw RangeError.range(maxRasterBytes, 1, null, 'maxRasterBytes');
  }
  RangeError.checkNotNegative(maxInkPixels, 'maxInkPixels');
  final meter = _RasterMeter(maxRasterBytes);
  final skipped = <PdfLineArtSkip>[];
  final cos = document.cos;
  // Content streams referenced by more than one page are left alone: the
  // image name would have to exist in every page's resources.
  final uses = <CosReference, int>{};
  final pageStreams = <List<CosReference>?>[];
  for (var i = 0; i < document.pageCount; i++) {
    final refs = _contentRefs(cos, document.page(i).dict['Contents']);
    pageStreams.add(refs);
    for (final ref in refs ?? const <CosReference>[]) {
      uses.update(ref, (n) => n + 1, ifAbsent: () => 1);
    }
  }

  var drawings = 0;
  var strokes = 0;
  var pages = 0;
  for (var i = 0; i < pageStreams.length; i++) {
    final refs = pageStreams[i];
    if (refs == null || refs.isEmpty || refs.any((r) => uses[r] != 1)) {
      continue;
    }
    final page = document.page(i);
    final scanner = _LineArtScanner(cos, page.resources, maxInkPixels);
    final edits = <(CosReference, CosStream, Uint8List, List<_Block>)>[];
    try {
      for (final ref in refs) {
        final stream = cos.resolve(ref);
        if (stream is! CosStream) throw const FormatException('no stream');
        final bytes = cos.decodeStreamData(stream);
        // A block never spans streams, and a stream this short cannot hold
        // the minimum number of `x y m x y l S` strokes, so skip tokenizing
        // it. It may still change graphics state, which a later stream of the
        // same page inherits, so only pages of one stream are skipped.
        if (refs.length == 1 &&
            bytes.length < pdfLineArtMinStrokes * _minStrokeBytes) {
          continue;
        }
        final blocks = scanner.scan(bytes);
        if (blocks.isNotEmpty) edits.add((ref, stream, bytes, blocks));
      }
    } on Object {
      continue; // undecodable or malformed: preserve the page as it is
    }
    for (final count in scanner.overLimit) {
      skipped.add(PdfLineArtSkip(
          page: i,
          strokes: count,
          reason: 'it would paint more than $maxInkPixels pixels, the '
              "line-art converter's work limit"));
    }
    if (edits.isEmpty) continue;
    pages++;
    for (final (_, _, _, blocks) in edits) {
      drawings += blocks.length;
      for (final block in blocks) {
        strokes += block.strokes;
      }
    }
    if (!apply) continue;

    final xobjects = _xobjectsFor(cos, page);
    var serial = 0;
    String freshName() {
      String name;
      do {
        name = 'DartPdfLineArt${serial++}';
      } while (xobjects.containsKey(name));
      return name;
    }

    for (final (ref, stream, bytes, blocks) in edits) {
      final out = BytesBuilder(copy: false);
      var cursor = 0;
      for (final block in blocks) {
        final tiles = [
          for (final (matrix, image) in block.tiles(
              deflateLevel: deflateLevel,
              maxPixels: maxTilePixels,
              maxEdge: maxTileEdge,
              meter: meter))
            (freshName(), matrix, image),
        ];
        for (final (name, _, image) in tiles) {
          xobjects[name] = image;
        }
        out.add(Uint8List.sublistView(bytes, cursor, block.start));
        out.add(block.invocation([
          for (final (name, matrix, _) in tiles) (name, matrix),
        ]));
        for (final (start, end, translation) in block.leftovers) {
          if (translation case (final x, final y)) {
            out.add(
                latin1.encode('\nq 1 0 0 1 ${_number(x)} ${_number(y)} cm\n'));
          }
          out.add(Uint8List.sublistView(bytes, start, end));
          if (translation != null) {
            out.add(const [10, 81, 10]); // newline, Q, newline
          }
        }
        cursor = block.end;
      }
      out.add(Uint8List.sublistView(bytes, cursor));
      final content = out.takeBytes();
      final payload =
          const ZLibEncoder().encodeBytes(content, level: deflateLevel);
      final dict = CosDictionary();
      stream.dictionary.entries.forEach((key, value) {
        if (const {'Filter', 'DecodeParms', 'DP', 'Length'}.contains(key)) {
          return;
        }
        dict[key] = value;
      });
      dict['Filter'] = const CosName('FlateDecode');
      dict['Length'] = CosInteger(payload.length);
      cos.adoptObject(ref, CosStream(dict, Uint8List.fromList(payload)));
    }
  }
  return PdfLineArtStats(
      drawingsConverted: drawings,
      strokesReplaced: strokes,
      pages: pages,
      peakRasterBytes: meter.peak,
      skipped: List.unmodifiable(skipped));
}

/// Accounts for the 1-bit raster the pass holds, so its peak is measured
/// rather than inferred from tile sizes, and refuses to exceed the budget.
class _RasterMeter {
  _RasterMeter(this.budget);

  final int budget;
  int _live = 0;
  int peak = 0;

  /// A fresh, unpainted (all 0xFF) buffer of [bytes].
  Uint8List take(int bytes) {
    if (_live + bytes > budget) {
      throw StateError('line-art raster of ${_live + bytes} bytes exceeds '
          'the $budget-byte budget');
    }
    _live += bytes;
    if (_live > peak) peak = _live;
    return Uint8List(bytes)..fillRange(0, bytes, 0xFF);
  }

  void give(Uint8List buffer) => _live -= buffer.length;
}

List<CosReference>? _contentRefs(CosDocument cos, CosObject? contents) {
  if (contents is CosReference) {
    final target = cos.resolve(contents);
    if (target is CosStream) return [contents];
    if (target is CosArray) contents = target;
  }
  if (contents is CosArray) {
    final refs = <CosReference>[];
    for (final item in contents.items) {
      if (item is! CosReference) return null;
      refs.add(item);
    }
    return refs;
  }
  return contents == null ? const [] : null;
}

/// The page's own /XObject dictionary, materializing an inherited
/// /Resources as the page's own so new names stay local to it.
CosDictionary _xobjectsFor(CosDocument cos, PdfPage page) {
  final pageDict = page.dict;
  var resources = cos.resolve(pageDict['Resources']);
  if (resources is! CosDictionary) {
    final own = CosDictionary();
    page.resources.entries.forEach((key, value) => own[key] = value);
    pageDict['Resources'] = own;
    resources = own;
  }
  final existing = cos.resolve(resources['XObject']);
  if (existing is CosDictionary) return existing;
  final created = CosDictionary();
  resources['XObject'] = created;
  return created;
}

/// Graphics state the pass tracks for stroking paths.
class _State {
  _State();

  _State.from(_State other)
      : fillSpace = other.fillSpace,
        fillColour = other.fillColour,
        colourSupported = other.colourSupported,
        width = other.width,
        cap = other.cap,
        dashed = other.dashed,
        unsafe = other.unsafe,
        translatedScopeSafe = other.translatedScopeSafe;

  /// The stroke colour, re-spelled with fill operators (`cs`, `scn`, `g`).
  String? fillSpace;
  String fillColour = '0 g';
  bool colourSupported = true;
  double width = 1;
  int cap = 0;
  bool dashed = false;

  /// Transparency, blend, soft mask or overprint: painting order (or the
  /// fill-vs-stroke split) could become visible.
  bool unsafe = false;

  // Do not use the translated-path fallback inside an explicit clip or a
  // transform with a non-identity linear part. q/Q restores this flag.
  bool translatedScopeSafe = true;

  bool get eligible => colourSupported && !dashed && !unsafe;
}

class _LineArtScanner {
  _LineArtScanner(this.cos, this.resources, this.maxInkPixels);

  final CosDocument cos;
  final CosDictionary resources;
  final int maxInkPixels;

  /// Strokes of each qualifying block left alone for exceeding
  /// [maxInkPixels].
  final List<int> overLimit = [];
  _State _state = _State();
  final List<_State> _stack = [];
  bool _inText = false;
  // A path that began in an earlier stream of a /Contents array.
  bool _pathCarried = false;

  /// Scans one stream of the page, carrying graphics state across the
  /// /Contents array. Returns the qualifying blocks in stream order.
  List<_Block> scan(Uint8List bytes) {
    final found = <_Block>[];
    final cursor = ContentStreamParser.cursor(bytes);
    final translated = _TranslatedRunScanner(maxInkPixels, overLimit);
    var block = _BlockBuilder(_state);
    var lastEnd = 0;

    // The path under construction.
    var inPath = _pathCarried;
    var pathStart = _pathCarried ? -1 : 0;
    var simple = !_pathCarried; // only two-point axis-aligned subpaths
    var subpathPoints = 0;
    var mx = 0.0, my = 0.0, lx = 0.0, ly = 0.0;
    final segments = <double>[];

    void flush() {
      final done = block.finish(maxInkPixels, overLimit);
      if (done != null) found.add(done);
      block = _BlockBuilder(_state);
    }

    void closeSubpath() {
      if (subpathPoints == 0) return;
      if (subpathPoints != 2 ||
          (mx != lx && my != ly) ||
          (mx == lx && my == ly)) {
        simple = false;
      } else {
        segments.addAll([mx, my, lx, ly]);
      }
      subpathPoints = 0;
    }

    void beginPath() {
      if (inPath) return;
      inPath = true;
      pathStart = lastEnd;
      simple = true;
      subpathPoints = 0;
      segments.clear();
    }

    String? op;
    while ((op = cursor.nextOperator()) != null) {
      final numbers = cursor.numbers;
      final count = cursor.pendingIsNumeric ? cursor.numberCount : -1;
      final end = cursor.offset;
      translated.see(op!, numbers, count, lastEnd, end,
          !_inText && !inPath ? _state : null);
      switch (op) {
        case 'm' when count == 2:
          beginPath();
          closeSubpath();
          mx = numbers[0];
          my = numbers[1];
          subpathPoints = 1;
        case 'l' when count == 2 && inPath:
          if (subpathPoints == 0) {
            simple = false;
          } else {
            lx = numbers[0];
            ly = numbers[1];
            subpathPoints++;
          }
        case 'c' || 'v' || 'y' || 'h' || 're':
          beginPath();
          simple = false;
        case 'S':
          closeSubpath();
          final member = inPath &&
              pathStart >= 0 &&
              !_inText &&
              _state.eligible &&
              identical(block.state, _state);
          if (member) {
            block.add(pathStart, end, simple ? segments : const []);
          } else {
            flush();
          }
          inPath = false;
        default:
          flush();
          inPath = false;
          _apply(op, cursor, count, numbers, bytes, lastEnd, end);
          block = _BlockBuilder(_state);
      }
      lastEnd = end;
    }
    flush();
    _pathCarried = inPath;
    final extra = translated.finish();
    if (extra.isEmpty) return found;
    // The old scanner can already convert a long contiguous portion under
    // a fixed translation. Keep that result only if it is not covered by
    // a qualifying replacement of the entire balanced group.
    return [
      ...found.where((block) => !extra.any((replacement) =>
          replacement.start <= block.start && block.end <= replacement.end)),
      ...extra,
    ]..sort((a, b) => a.start.compareTo(b.start));
  }

  void _apply(String op, ContentOperationCursor cursor, int count,
      Float64List numbers, Uint8List bytes, int start, int end) {
    String fillSpelling(int dropUpper) {
      // The operator's own source text with its (upper-case) stroke
      // operator re-spelled as the fill operator: `0.2 0.3 0.4 RG` ->
      // `0.2 0.3 0.4 rg`. Operands are copied byte for byte.
      final text = latin1.decode(Uint8List.sublistView(bytes, start, end));
      return '${text.substring(0, text.length - dropUpper)}'
          '${op.toLowerCase()}';
    }

    switch (op) {
      case 'q':
        _stack.add(_state);
        _state = _State.from(_state);
      case 'Q':
        if (_stack.isNotEmpty) _state = _stack.removeLast();
      case 'cm' when !_translation(numbers, count):
      case 'W' || 'W*':
        _state = _State.from(_state)..translatedScopeSafe = false;
      case 'BT':
        _inText = true;
      case 'ET':
        _inText = false;
      case 'w' when count == 1:
        _state = _State.from(_state)..width = numbers[0].abs();
      case 'J' when count == 1:
        _state = _State.from(_state)..cap = numbers[0].round();
      case 'd':
        final operands = cursor.takeOperation().operands;
        final dash = operands.isEmpty ? null : cos.resolve(operands.first);
        _state = _State.from(_state)
          ..dashed = dash is! CosArray || dash.items.isNotEmpty;
      case 'G' || 'RG' || 'K':
        _state = _State.from(_state)
          ..fillSpace = null
          ..fillColour = fillSpelling(op.length)
          ..colourSupported = count >= 0;
      case 'CS':
        final operands = cursor.takeOperation().operands;
        final name = operands.isEmpty ? null : operands.first;
        _state = _State.from(_state)
          ..fillSpace = fillSpelling(op.length)
          ..fillColour = ''
          ..colourSupported = name is CosName && !_isPatternSpace(name.value);
      case 'SC' || 'SCN':
        final device = _state.fillSpace == null;
        // In a device space (set by G/RG/K) the fill operator must also
        // select the space, or the image would inherit the fill space.
        final deviceOp =
            switch (count) { 1 => 'g', 3 => 'rg', 4 => 'k', _ => null };
        final text = latin1.decode(Uint8List.sublistView(bytes, start, end));
        final operands = text.substring(0, text.length - op.length);
        _state = _State.from(_state)
          ..fillColour =
              device ? '$operands${deviceOp ?? ''}' : fillSpelling(op.length)
          // A name operand selects a pattern.
          ..colourSupported = _state.colourSupported &&
              count >= 0 &&
              (!device || deviceOp != null);
      case 'gs':
        final operands = cursor.takeOperation().operands;
        final name = operands.isEmpty ? null : operands.first;
        _state = _State.from(_state);
        if (name is! CosName) {
          _state.unsafe = true;
        } else {
          _applyExtGState(name.value);
        }
      default:
        break; // everything else only ends the current block
    }
  }

  bool _isPatternSpace(String name) {
    if (name == 'Pattern') return true;
    if (name.startsWith('Device')) return false;
    final spaces = cos.resolve(resources['ColorSpace']);
    final space = spaces is CosDictionary ? cos.resolve(spaces[name]) : null;
    if (space == null) return true; // unresolvable: be conservative
    final family =
        space is CosArray && space.length > 0 ? cos.resolve(space[0]) : space;
    return family is! CosName || family.value == 'Pattern';
  }

  void _applyExtGState(String name) {
    final states = cos.resolve(resources['ExtGState']);
    final gs = states is CosDictionary ? cos.resolve(states[name]) : null;
    if (gs is! CosDictionary) {
      _state.unsafe = true;
      return;
    }
    gs.entries.forEach((key, raw) {
      final value = cos.resolve(raw);
      switch (key) {
        case 'Type' || 'LJ' || 'ML' || 'RI' || 'FL' || 'SM' || 'SA' || 'OPM':
          break;
        case 'LW':
          if (value is CosInteger) _state.width = value.value.abs().toDouble();
          if (value is CosReal) _state.width = value.value.abs();
        case 'LC':
          if (value is CosInteger) _state.cap = value.value;
        case 'D':
          final dash = value is CosArray && value.length > 0
              ? cos.resolve(value[0])
              : null;
          _state.dashed = dash is! CosArray || dash.items.isNotEmpty;
        case 'CA' || 'ca':
          final alpha = switch (value) {
            CosInteger(:final value) => value.toDouble(),
            CosReal(:final value) => value,
            _ => 0.0,
          };
          if (alpha < 1) _state.unsafe = true;
        case 'BM':
          final mode = value is CosArray && value.length > 0
              ? cos.resolve(value[0])
              : value;
          if (mode is! CosName ||
              (mode.value != 'Normal' && mode.value != 'Compatible')) {
            _state.unsafe = true;
          }
        case 'SMask':
          if (value != const CosName('None')) _state.unsafe = true;
        case 'OP' || 'op' || 'AIS':
          if (value != const CosBoolean(false)) _state.unsafe = true;
        case 'TK':
          if (value != const CosBoolean(true)) _state.unsafe = true;
        default:
          _state.unsafe = true; // unknown keys: assume they matter
      }
    });
  }
}

typedef _TranslatedPath = (
  int start,
  int end,
  (double, double) shift,
  List<double> line,
);

/// A flat q ... Q scope where each stroke is preceded by an ordinary
/// translation. Replacing it is safe only after finding its matching Q.
/// Curves and non-lattice straight paths keep their original bytes.
class _TranslatedGroup {
  _TranslatedGroup(this.state, this.start);

  final _State state;
  final int start;
  final paths = <_TranslatedPath>[];
  double x = 0, y = 0;
  double x0 = 0, y0 = 0, x1 = 0, y1 = 0;
  int pathStart = 0;
  // 0: require cm; 1: require m; 2: path under construction.
  int phase = 0;
  int parts = 0;
  bool simple = false;

  bool add(String op, Float64List n, int count, int start, int end) {
    if (phase == 0) {
      if (op != 'cm' || !_translation(n, count)) return false;
      x += n[4];
      y += n[5];
      phase = 1;
      return x.abs() <= 1e7 && y.abs() <= 1e7;
    }
    if (phase == 1) {
      if (op != 'm' || count != 2) return false;
      x0 = n[0] + x;
      y0 = n[1] + y;
      pathStart = start;
      parts = 0;
      simple = true;
      phase = 2;
      return x0.abs() <= 1e7 && y0.abs() <= 1e7;
    }
    if (op == 'S' && count == 0 && parts > 0) {
      if (paths.length >= _maxTranslatedPaths) return false;
      final axisAligned = (x0 == x1) != (y0 == y1);
      paths.add((
        pathStart,
        end,
        (x, y),
        simple && parts == 1 && axisAligned ? [x0, y0, x1, y1] : const []
      ));
      phase = 0;
      return true;
    }
    if (op == 'l' && count == 2) {
      x1 = n[0] + x;
      y1 = n[1] + y;
      parts++;
      return x1.abs() <= 1e7 && y1.abs() <= 1e7;
    }
    if ((op == 'c' && count == 6) ||
        ((op == 'v' || op == 'y') && count == 4) ||
        (op == 'h' && count == 0)) {
      simple = false;
      parts++;
      return true;
    }
    return false;
  }
}

/// Batches consecutive neutral groups into one lattice fit, without crossing
/// unknown operators, text, mismatched graphics state, or stream boundaries.
class _TranslatedRunScanner {
  _TranslatedRunScanner(this.maxInkPixels, this.overLimit);

  final int maxInkPixels;
  final List<int> overLimit;
  final blocks = <_Block>[];
  _TranslatedGroup? group;
  _BlockBuilder? batch;

  void _flush() {
    final done = batch?.finish(maxInkPixels, overLimit);
    if (done != null) blocks.add(done);
    batch = null;
  }

  List<_Block> finish() {
    _flush(); // An incomplete group was never added to the batch.
    return blocks;
  }

  void see(
      String op, Float64List n, int count, int start, int end, _State? parent) {
    final active = group;
    if (active != null) {
      if (op == 'Q' &&
          count == 0 &&
          active.phase == 0 &&
          active.paths.isNotEmpty) {
        var run = batch;
        if (run != null &&
            run.pathStarts.length + active.paths.length > _maxTranslatedPaths) {
          _flush();
          run = null;
        }
        run ??= batch = _BlockBuilder(active.state, translated: true);
        for (final (from, to, shift, line) in active.paths) {
          run.add(from, to, line, translation: shift);
        }
        if (run.pathStarts.length == active.paths.length) {
          run.start = active.start;
        }
        run.end = end;
        group = null;
      } else if (!active.add(op, n, count, start, end)) {
        group = null;
        _flush();
      }
      return;
    }
    if (op == 'q' &&
        count == 0 &&
        parent != null &&
        parent.eligible &&
        parent.translatedScopeSafe) {
      if (batch != null && !identical(batch!.state, parent)) _flush();
      group = _TranslatedGroup(parent, start);
    } else {
      _flush();
    }
  }
}

typedef _Leftover = (int, int, (double, double)?);

/// Collects the consecutive same-state stroked paths of one block.
class _BlockBuilder {
  _BlockBuilder(this.state, {this.translated = false});

  final _State state;
  final bool translated;
  final offsets = <(double, double)>[];
  int start = -1;
  int end = -1;
  final List<int> pathStarts = [];
  final List<int> pathEnds = [];
  // Per path: index range into [segments] (4 doubles per segment).
  final List<int> segmentStarts = [];
  final List<double> segments = [];

  void add(int pathStart, int pathEnd, List<double> segs,
      {(double, double)? translation}) {
    if (translated) offsets.add(translation!);
    if (start < 0) start = pathStart;
    end = pathEnd;
    pathStarts.add(pathStart);
    pathEnds.add(pathEnd);
    segmentStarts.add(segments.length);
    segments.addAll(segs);
  }

  /// The qualifying drawing as a [_Block], or null. A drawing that qualifies
  /// but would paint more than [maxInkPixels] is left alone and its stroke
  /// count added to [overLimit].
  _Block? finish(int maxInkPixels, List<int> overLimit) {
    if (segments.length < pdfLineArtMinStrokes * 4) return null;
    final paths = pathStarts.length;
    int segEnd(int p) => p + 1 < paths ? segmentStarts[p + 1] : segments.length;

    // Orientation: whichever axis carries more segments.
    var vertical = 0, horizontal = 0;
    for (var i = 0; i < segments.length; i += 4) {
      if (segments[i] == segments[i + 2]) {
        vertical++;
      } else {
        horizontal++;
      }
    }
    final isVertical = vertical >= horizontal;
    if (math.max(vertical, horizontal) < pdfLineArtMinStrokes) return null;

    // pos: cross-axis pixel centre; a/b: along-axis pixel edges.
    final pos = <double>[];
    final edges = <double>[];
    for (var i = 0; i < segments.length; i += 4) {
      final v = segments[i] == segments[i + 2];
      if (v != isVertical) continue;
      if (isVertical) {
        pos.add(segments[i]);
        edges
          ..add(segments[i + 1])
          ..add(segments[i + 3]);
      } else {
        pos.add(segments[i + 1]);
        edges
          ..add(segments[i])
          ..add(segments[i + 2]);
      }
    }
    final posLattice = _Lattice.fitScan(pos);
    if (posLattice == null) return null;
    // Run ends can be sparse (a ruled table has few distinct edges), so
    // their gaps say little about the pitch: fit them to the cross-axis
    // pitch. The pixels must be square. Evenly spaced hatching otherwise
    // passes as a scan whose pixels are as wide as its spacing, with ends on
    // a finer grid, and would come back as a solid block.
    final edgeLattice = _Lattice.fitScan(edges, squarePitch: posLattice.pitch);
    if (edgeLattice == null ||
        (edgeLattice.pitch / posLattice.pitch - 1).abs() > 1e-4) {
      return null;
    }
    // No wider than a pixel; a capped stroke wider than a hairline would
    // also extend past the run's end edges.
    final width = state.width;
    // Some scan exporters use a narrow round pen. For a translated scan
    // only, allow it if the radius plus the fitting tolerance cannot reach
    // the centre of another pixel at either end of a run.
    final roundPixelCap = translated &&
        state.cap == 1 &&
        width <= math.min(posLattice.pitch, edgeLattice.pitch) * 0.74;
    if (width > posLattice.pitch * 1.05 ||
        (width > 0 && state.cap != 0 && !roundPixelCap)) {
      return null;
    }

    // Classify paths: lifted into the image, or left as vectors. Lifted
    // segments are kept as runs of pixel cells - never as a bitmap, so the
    // memory this takes follows the stroke count, not the drawing's area.
    final lifted = List<bool>.filled(paths, false);
    final runRow = <int>[], runFrom = <int>[], runTo = <int>[];
    for (var p = 0; p < paths; p++) {
      final from = segmentStarts[p], to = segEnd(p);
      if (from == to) continue;
      final rowStart = runRow.length;
      var ok = true;
      for (var i = from; i < to; i += 4) {
        final v = segments[i] == segments[i + 2];
        final c = v != isVertical
            ? null
            : posLattice.index(isVertical ? segments[i] : segments[i + 1]);
        final a = edgeLattice.index(isVertical ? segments[i + 1] : segments[i]);
        final b =
            edgeLattice.index(isVertical ? segments[i + 3] : segments[i + 2]);
        if (c == null || a == null || b == null || a == b) {
          ok = false;
          break;
        }
        runRow.add(c);
        runFrom.add(math.min(a, b));
        runTo.add(math.max(a, b));
      }
      if (ok) {
        lifted[p] = true;
      } else {
        runRow.length = runFrom.length = runTo.length = rowStart;
      }
    }
    final liftedSegments = runRow.length;
    if (liftedSegments < pdfLineArtMinStrokes) return null;
    var kMin = runRow[0], kMax = runRow[0];
    var jMin = runFrom[0], jMax = runTo[0];
    for (var i = 1; i < liftedSegments; i++) {
      kMin = math.min(kMin, runRow[i]);
      kMax = math.max(kMax, runRow[i]);
      jMin = math.min(jMin, runFrom[i]);
      jMax = math.max(jMax, runTo[i]);
    }
    final crossCount = kMax - kMin + 1; // pixel rows across the runs
    final alongCount = jMax - jMin; // pixel cells along the runs
    if (crossCount < 16 || alongCount < 16) return null;
    for (var i = 0; i < liftedSegments; i++) {
      runRow[i] -= kMin;
      runFrom[i] -= jMin;
      runTo[i] -= jMin;
    }
    final runs = _Runs.merge(runRow, runFrom, runTo);

    // A scan's strokes are several pixels thick, so most painted cells touch
    // a neighbour across the run direction. Regular vector hatching on a
    // grid never does.
    if (runs.ink == 0 || runs.touching() * 2 < runs.ink) return null;
    if (runs.ink > maxInkPixels) {
      overLimit.add(liftedSegments);
      return null;
    }

    // Placement: the pixel cells' bounds in user space.
    final crossLow = posLattice.at(kMin) - posLattice.pitch / 2;
    final alongLow = edgeLattice.at(jMin);

    return _Block(
      start: start,
      end: end,
      strokes: liftedSegments,
      fill: '${state.fillSpace ?? ''}\n${state.fillColour}',
      left: isVertical ? crossLow : alongLow,
      bottom: isVertical ? alongLow : crossLow,
      pitchX: isVertical ? posLattice.pitch : edgeLattice.pitch,
      pitchY: isVertical ? edgeLattice.pitch : posLattice.pitch,
      vertical: isVertical,
      crossCount: crossCount,
      alongCount: alongCount,
      runs: runs,
      leftovers: [
        for (var p = 0; p < paths; p++)
          if (!lifted[p])
            (pathStarts[p], pathEnds[p], translated ? offsets[p] : null),
      ],
    );
  }
}

/// The pixel cells of a drawing as runs: for each pixel row across the run
/// direction (ascending), its painted cells as disjoint half-open spans
/// along it (ascending, merged where they overlap or abut). Proportional to
/// the strokes, not the drawing's area.
class _Runs {
  _Runs._(this.rows, this.rowStart, this.from, this.to, this.ink);

  /// Distinct cross-axis rows, ascending.
  final List<int> rows;

  /// For row `i`, its spans are `rowStart[i] <= s < rowStart[i + 1]`.
  final List<int> rowStart;
  final List<int> from;
  final List<int> to;

  /// Distinct painted cells.
  final int ink;

  factory _Runs.merge(List<int> row, List<int> from, List<int> to) {
    final n = row.length;
    // Scan exporters write runs in raster order, so this is usually sorted.
    var sorted = true;
    for (var i = 1; i < n && sorted; i++) {
      sorted = row[i - 1] < row[i] ||
          (row[i - 1] == row[i] && from[i - 1] <= from[i]);
    }
    final order = List<int>.generate(n, (i) => i);
    if (!sorted) {
      order.sort((x, y) {
        final d = row[x].compareTo(row[y]);
        return d != 0 ? d : from[x].compareTo(from[y]);
      });
    }
    final rows = <int>[], rowStart = <int>[];
    final spanFrom = <int>[], spanTo = <int>[];
    var ink = 0;
    for (var k = 0; k < n; k++) {
      final i = order[k];
      if (rows.isEmpty || rows.last != row[i]) {
        rows.add(row[i]);
        rowStart.add(spanFrom.length);
      } else if (from[i] <= spanTo.last) {
        if (to[i] > spanTo.last) {
          ink += to[i] - spanTo.last;
          spanTo.last = to[i];
        }
        continue;
      }
      spanFrom.add(from[i]);
      spanTo.add(to[i]);
      ink += to[i] - from[i];
    }
    rowStart.add(spanFrom.length);
    return _Runs._(rows, rowStart, spanFrom, spanTo, ink);
  }

  /// Index of the first row `>= value`.
  int rowAtLeast(int value) {
    var lo = 0, hi = rows.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (rows[mid] < value) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  /// Index of row [r]'s first span that ends after [value].
  int spanEndingAfter(int r, int value) {
    var lo = rowStart[r], hi = rowStart[r + 1];
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (to[mid] <= value) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  /// Painted cells with a painted neighbour in the row before or after.
  int touching() {
    var total = 0;
    final nFrom = <int>[], nTo = <int>[];
    for (var r = 0; r < rows.length; r++) {
      final below = r > 0 && rows[r - 1] == rows[r] - 1;
      final above = r + 1 < rows.length && rows[r + 1] == rows[r] + 1;
      if (!below && !above) continue;
      // The neighbours' union, then this row's overlap with it.
      nFrom.clear();
      nTo.clear();
      var i = below ? rowStart[r - 1] : 0, j = above ? rowStart[r + 1] : 0;
      final iEnd = below ? rowStart[r] : 0, jEnd = above ? rowStart[r + 2] : 0;
      while (i < iEnd || j < jEnd) {
        final int lo, hi;
        if (j >= jEnd || (i < iEnd && from[i] <= from[j])) {
          lo = from[i];
          hi = to[i++];
        } else {
          lo = from[j];
          hi = to[j++];
        }
        if (nTo.isNotEmpty && lo <= nTo.last) {
          if (hi > nTo.last) nTo.last = hi;
        } else {
          nFrom.add(lo);
          nTo.add(hi);
        }
      }
      total += _overlap(r, nFrom, nTo);
    }
    return total;
  }

  /// Cells of row [r] inside the disjoint ascending spans [sFrom]/[sTo].
  int _overlap(int r, List<int> sFrom, List<int> sTo) {
    var total = 0;
    var a = rowStart[r], b = 0;
    final aEnd = rowStart[r + 1];
    while (a < aEnd && b < sFrom.length) {
      final lo = math.max(from[a], sFrom[b]), hi = math.min(to[a], sTo[b]);
      if (hi > lo) total += hi - lo;
      if (to[a] < sTo[b]) {
        a++;
      } else {
        b++;
      }
    }
    return total;
  }
}

/// Clears (paints) bits [x0, x1) of the row starting at byte [row].
void _paintSpan(Uint8List bits, int row, int x0, int x1) {
  if (x0 >= x1) return;
  final first = row + (x0 >> 3), last = row + ((x1 - 1) >> 3);
  final head = 0xFF >> (x0 & 7);
  final tail = (0xFF << (7 - ((x1 - 1) & 7))) & 0xFF;
  if (first == last) {
    bits[first] &= ~(head & tail) & 0xFF;
    return;
  }
  bits[first] &= ~head & 0xFF;
  bits.fillRange(first + 1, last, 0);
  bits[last] &= ~tail & 0xFF;
}

/// One rewritten block: an image invocation replacing a byte span.
class _Block {
  _Block({
    required this.start,
    required this.end,
    required this.strokes,
    required this.fill,
    required this.left,
    required this.bottom,
    required this.pitchX,
    required this.pitchY,
    required this.vertical,
    required this.crossCount,
    required this.alongCount,
    required this.runs,
    required this.leftovers,
  });

  final int start;
  final int end;
  final int strokes;
  final String fill;

  /// User-space corner of the bitmap's bottom-left pixel, and pixel size.
  final double left;
  final double bottom;
  final double pitchX;
  final double pitchY;

  /// Runs are image columns (vertical) or rows (horizontal). Row 0 of a PDF
  /// image is its top; run row 0 is the bottom (horizontal) and along cell
  /// 0 the bottom of a column (vertical).
  final bool vertical;
  final int crossCount;
  final int alongCount;
  final _Runs runs;

  /// Image size in pixels.
  int get width => vertical ? crossCount : alongCount;
  int get height => vertical ? alongCount : crossCount;

  /// Byte spans of paths kept as vectors, re-emitted after the image. Every
  /// path in the block paints the same opaque colour, so order is moot.
  final List<_Leftover> leftovers;

  /// Paints every tile with the stroke colour.
  Uint8List invocation(List<(String, List<double>)> tiles) {
    // `fill` is the stroke colour's own source text, re-spelled as fill
    // operators; it can span lines, so it is kept on its own.
    final out = StringBuffer('\nq\n${fill.trim()}\n');
    if (tiles.length == 1) {
      final (name, matrix) = tiles.single;
      out.write('${matrix.map(_number).join(' ')} cm\n/$name Do\n');
    } else {
      for (final (name, matrix) in tiles) {
        out.write('q ${matrix.map(_number).join(' ')} cm /$name Do Q\n');
      }
    }
    out.write('Q');
    return Uint8List.fromList(latin1.encode('$out'));
  }

  /// The drawing as image masks no larger than [maxPixels] / [maxEdge], each
  /// with the matrix that places it. Tiles abut on pixel edges of the one
  /// native grid (the renderer draws images without edge antialiasing, so
  /// strips leave no seam). Only tiles with something painted are built, one
  /// at a time from the runs, each within [meter]'s budget, so the raster
  /// held never depends on the drawing's area.
  List<(List<double>, CosStream)> tiles({
    required int deflateLevel,
    required int maxPixels,
    required int maxEdge,
    required _RasterMeter meter,
  }) {
    // Columns split on byte boundaries, so tiles sit on the full mask's bytes.
    final columns = (width + maxEdge - 1) ~/ maxEdge;
    var tileWidth =
        math.min(width, ((width + columns - 1) ~/ columns + 7) & ~7);
    // A tile row of the budget's width; never wider than maxPixels.
    final widest = math.max(8, math.min(maxPixels, meter.budget * 8) & ~7);
    if (tileWidth > widest) tileWidth = widest;
    final rowBytes = (tileWidth + 7) >> 3;
    final tileRows = math.max(
        1,
        math.min(maxEdge,
            math.min(maxPixels ~/ tileWidth, meter.budget ~/ rowBytes)));

    // Which tiles hold ink: tile row -> tile columns.
    final touched = <int, Set<int>>{};
    void touch(int row, int column) => (touched[row] ??= <int>{}).add(column);
    for (var r = 0; r < runs.rows.length; r++) {
      final c = runs.rows[r];
      for (var s = runs.rowStart[r]; s < runs.rowStart[r + 1]; s++) {
        final a = runs.from[s], b = runs.to[s];
        if (vertical) {
          final column = c ~/ tileWidth;
          final last = (alongCount - 1 - a) ~/ tileRows;
          for (var row = (alongCount - b) ~/ tileRows; row <= last; row++) {
            touch(row, column);
          }
        } else {
          final row = (crossCount - 1 - c) ~/ tileRows;
          final last = (b - 1) ~/ tileWidth;
          for (var column = a ~/ tileWidth; column <= last; column++) {
            touch(row, column);
          }
        }
      }
    }

    final out = <(List<double>, CosStream)>[];
    for (final tileRow in touched.keys.toList()..sort()) {
      final r0 = tileRow * tileRows;
      final r1 = math.min(height, r0 + tileRows);
      for (final tileColumn in touched[tileRow]!.toList()..sort()) {
        final c0 = tileColumn * tileWidth;
        final c1 = math.min(width, c0 + tileWidth);
        final bytesPerRow = (c1 - c0 + 7) >> 3;
        final samples = meter.take(bytesPerRow * (r1 - r0));
        if (vertical) {
          // Image columns are run rows; image row y is along cell
          // alongCount - 1 - y.
          final jLow = alongCount - r1, jHigh = alongCount - r0;
          for (var r = runs.rowAtLeast(c0);
              r < runs.rows.length && runs.rows[r] < c1;
              r++) {
            final x = runs.rows[r] - c0;
            final byte = x >> 3, bit = ~(0x80 >> (x & 7)) & 0xFF;
            for (var s = runs.spanEndingAfter(r, jLow);
                s < runs.rowStart[r + 1] && runs.from[s] < jHigh;
                s++) {
              final top = math.min(runs.to[s], jHigh);
              for (var j = math.max(runs.from[s], jLow); j < top; j++) {
                samples[(alongCount - 1 - j - r0) * bytesPerRow + byte] &= bit;
              }
            }
          }
        } else {
          // Image rows are run rows, top first.
          for (var r = runs.rowAtLeast(crossCount - r1);
              r < runs.rows.length && runs.rows[r] < crossCount - r0;
              r++) {
            final row = (crossCount - 1 - runs.rows[r] - r0) * bytesPerRow;
            for (var s = runs.spanEndingAfter(r, c0);
                s < runs.rowStart[r + 1] && runs.from[s] < c1;
                s++) {
              _paintSpan(samples, row, math.max(runs.from[s], c0) - c0,
                  math.min(runs.to[s], c1) - c0);
            }
          }
        }
        final image = _image(samples, c1 - c0, r1 - r0, deflateLevel);
        meter.give(samples);
        out.add((
          [
            (c1 - c0) * pitchX,
            0.0,
            0.0,
            (r1 - r0) * pitchY,
            left + c0 * pitchX,
            bottom + (height - r1) * pitchY,
          ],
          image,
        ));
      }
    }
    return out;
  }

  static CosStream _image(
      Uint8List samples, int width, int height, int deflateLevel) {
    final payload =
        const ZLibEncoder().encodeBytes(samples, level: deflateLevel);
    return CosStream(
      CosDictionary({
        'Type': const CosName('XObject'),
        'Subtype': const CosName('Image'),
        'Width': CosInteger(width),
        'Height': CosInteger(height),
        'ImageMask': const CosBoolean(true),
        'BitsPerComponent': CosInteger(1),
        'Filter': const CosName('FlateDecode'),
        'Length': CosInteger(payload.length),
      }),
      Uint8List.fromList(payload),
    );
  }
}

String _number(double value) {
  if (value == value.roundToDouble() && value.abs() < 1e15) {
    return value.toInt().toString();
  }
  return CosSerializer.formatRealExact(value);
}

/// A regular grid `origin + k * pitch` fitted to coordinates.
class _Lattice {
  _Lattice(this.origin, this.pitch, {this.maxQuantum = 0});

  final double origin;
  final double pitch;

  /// Coarsest six-significant-digit print step a coordinate may have been
  /// rounded to and still be matched to its grid line (0: no rounding
  /// model; only the tenth-of-a-pixel gate applies).
  final double maxQuantum;

  double at(int k) => origin + k * pitch;

  /// The step six significant digits print [value] to.
  static double _quantum(double value) =>
      math.pow(10, (math.log(value.abs()) / math.ln10).floor() - 5).toDouble();

  /// The grid index of [value], or null when it does not fit the grid.
  int? index(double value) {
    final k = ((value - origin) / pitch).round();
    final error = (value - at(k)).abs();
    if (error <= pitch * 0.1) return k;
    if (maxQuantum == 0 || value == 0) return null;

    // Six significant digits at 10,000 units mean 0.1-unit increments.
    // Require the actual coordinate to lie on this decimal grid, and allow
    // only half an increment of rounding. Fine increments are covered by
    // the tenth-of-a-pixel gate above; coarser ones than [maxQuantum] were
    // not verified for this grid.
    final quantum = _quantum(value);
    if (quantum <= pitch * 0.2 || quantum > maxQuantum) return null;
    final decimal = value / quantum;
    if ((decimal - decimal.roundToDouble()).abs() > 1e-8) return null;
    // The inferred lattice is itself estimated from rounded coordinates.
    // Allow at most 1/200 pixel for that fitting error at a half-decimal
    // boundary.
    const gridFitUncertainty = 1 / 200;
    return error <= quantum / 2 + pitch * gridFitUncertainty ? k : null;
  }

  double fraction(List<double> values) {
    var on = 0;
    for (final v in values) {
      if (index(v) != null) on++;
    }
    return values.isEmpty ? 0 : on / values.length;
  }

  /// This grid, matching coordinates printed to six significant digits.
  ///
  /// Print steps up to [_trustedPrintQuantumInPixels] are accepted value by
  /// value. A coarser step lets a stray coordinate land within half a step
  /// of some grid line by chance (about half the time at half a pixel), so
  /// each coarser magnitude must be verified on its own: at least
  /// [_minRoundedBandValues] of [values] print at that step, and 95% of them
  /// fall within half a step of this grid. The first magnitude that fails,
  /// and every coarser one, stays unmatched. Steps past
  /// [_maxPrintQuantumInPixels] are ambiguous and never matched.
  _Lattice rounded(List<double> values) {
    final limit = pitch * _maxPrintQuantumInPixels;
    final probe = _Lattice(origin, pitch, maxQuantum: limit);
    final total = <double, int>{}, hits = <double, int>{};
    for (final v in values) {
      if (v == 0 || !v.isFinite) continue;
      final quantum = _quantum(v);
      if (quantum <= pitch * _trustedPrintQuantumInPixels || quantum > limit) {
        continue;
      }
      total.update(quantum, (n) => n + 1, ifAbsent: () => 1);
      if (probe.index(v) != null) {
        hits.update(quantum, (n) => n + 1, ifAbsent: () => 1);
      }
    }
    var verified = pitch * _trustedPrintQuantumInPixels;
    for (final quantum in total.keys.toList()..sort()) {
      final n = total[quantum]!;
      if (n < _minRoundedBandValues || (hits[quantum] ?? 0) < n * 0.95) break;
      verified = quantum;
    }
    return _Lattice(origin, pitch, maxQuantum: verified);
  }

  /// Fits the scan grid of [values]: pixel centres (no [squarePitch]) or
  /// pixel edges seeded with the centres' pitch [squarePitch]. 95% of the
  /// values must fit within a tenth of a pixel, or else within the verified
  /// six-significant-digit rounding an exporter applies to large
  /// coordinates. The rounding model is only tried on a grid that the
  /// finely printed coordinates (or most values) already establish at the
  /// strict gate.
  static _Lattice? fitScan(List<double> values, {double? squarePitch}) {
    final first = fit(values, pitchHint: squarePitch);
    if (first != null && first.fraction(values) >= 0.95) return first;

    // On wide drawings, an exporter printing six significant digits can
    // round large coordinates farther than one tenth of a pixel.
    final pitch = squarePitch ?? first?.pitch;
    if (pitch == null) return null;
    // Use the finely printed coordinates first, so coarse samples cannot
    // skew the estimated grid; they establish it at the strict gate.
    final fineLimit =
        math.pow(10, (math.log(pitch * 0.2) / math.ln10).floor() + 6);
    final fine = [
      for (final v in values)
        if (v.abs() < fineLimit) v,
    ];
    final refined = fine.length >= pdfLineArtMinStrokes
        ? fit(fine, pitchHint: pitch)
        : null;
    for (final (grid, support) in [
      (refined, refined == null ? 0.0 : refined.fraction(fine)),
      (first, first == null ? 0.0 : first.fraction(values)),
    ]) {
      if (grid == null) continue;
      // Square pixels: the edges' grid must match the centres' pitch.
      if (squarePitch != null && (grid.pitch / squarePitch - 1).abs() > 1e-4) {
        continue;
      }
      if (support < (identical(grid, refined) ? 0.95 : 0.90)) continue;
      final rounded = grid.rounded(values);
      if (rounded.fraction(values) >= 0.95) return rounded;
    }
    return null;
  }

  /// Fits a grid to [values]: [pitchHint] or else the median gap between
  /// distinct values seeds the pitch, a walk assigns indices gap by gap
  /// (robust to print rounding), and least squares over the on-grid values
  /// refines both.
  static _Lattice? fit(List<double> values, {double? pitchHint}) {
    if (values.length < 2) return null;
    final sorted = Float64List.fromList(values)..sort();
    final span = sorted.last - sorted.first;
    if (!span.isFinite || span <= 0) return null;
    final magnitude = math.max(sorted.first.abs(), sorted.last.abs());
    // Distinct after six-significant-digit printing noise.
    final same = math.max(1e-9, magnitude * 2e-6);
    final distinct = <double>[sorted.first];
    for (final v in sorted) {
      if (v - distinct.last > same) distinct.add(v);
    }
    if (distinct.length < 3) return null;
    final gaps = [
      for (var i = 1; i < distinct.length; i++) distinct[i] - distinct[i - 1],
    ]..sort();
    var pitch = pitchHint ?? gaps[gaps.length >> 1];
    var origin = distinct.first;
    for (var pass = 0; pass < 3; pass++) {
      if (!(pitch > same * 8)) return null;
      var anchorValue = distinct.first;
      var anchorIndex = 0;
      var n = 0;
      double sk = 0, sv = 0, skk = 0, skv = 0;
      for (final v in distinct) {
        final steps = (v - anchorValue) / pitch;
        final k = anchorIndex + steps.round();
        // Seed loosely, then refit on the values that are truly on grid.
        if ((steps - steps.round()).abs() > (pass == 0 ? 0.25 : 0.1)) {
          continue;
        }
        anchorValue = v;
        anchorIndex = k;
        n++;
        sk += k;
        sv += v;
        skk += k.toDouble() * k;
        skv += k * v;
      }
      final denominator = n * skk - sk * sk;
      if (n < 3 || denominator == 0) return null;
      pitch = (n * skv - sk * sv) / denominator;
      origin = (sv - pitch * sk) / n;
    }
    if (!pitch.isFinite || pitch <= 0) return null;
    return _Lattice(origin, pitch);
  }
}
