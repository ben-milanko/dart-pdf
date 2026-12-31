import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:pdf_graphics/pdf_graphics.dart'
    show PdfCancellationToken, PdfCancelledException;

import '../design/material_host.dart';
import '../design/pdf_icon.dart';
import '../design/viewer_tokens.dart';
import '../editing/editing_panel.dart';
import '../l10n/pdf_l10n.dart';
import '../page_geometry.dart';
import '../pdf_viewer.dart';
import '../preview_cache.dart';
import '../raster_warm.dart';
import '../renderer.dart';
import '../scrollbar.dart';
import '../theme.dart';
import '../tile_raster_backend.dart';
import 'document_comparison.dart';
import 'page_alignment.dart';
import 'page_comparison.dart';

part 'comparison_overlays.dart';
part 'comparison_toolbar.dart';
part 'diff_navigator.dart';

/// How a [PdfComparisonView] presents the two documents.
enum PdfComparisonMode {
  /// Two synchronized panes, scroll and zoom locked together.
  sideBySide,

  /// One pane showing the after document with a per-page colored diff
  /// composited over it: work only in the before document in one colour, work
  /// only in the after document in another, the rest in light grey.
  overlay,
}

/// Compares two PDF documents visually.
///
/// Pairs the documents' pages, lays each pair over each other, finds what
/// changed in the drawings and the text, and presents the result as either
/// synchronized side-by-side panes or a single overlay pane. A
/// [PdfDiffNavigatorPanel] steps through the changes; so do the N and P keys.
///
/// The colours are the `diffInserted`, `diffDeleted` and `diffReplaced` tokens
/// of [PdfViewerThemeData], in the list, the legend and on the pages alike.
class PdfComparisonView extends StatefulWidget {
  const PdfComparisonView({
    super.key,
    required this.before,
    required this.after,
    this.beforeName,
    this.afterName,
    this.initialMode = PdfComparisonMode.sideBySide,
    this.showNavigator = true,
    this.pixelRatio = 1.5,
    this.viewerTheme,
    this.pagePreviewLodPolicy = const PdfPagePreviewLodPolicy(),
    this.pageRasterCachePolicy = const PdfPageRasterCachePolicy(),
    this.pageRasterWarmPolicy = const PdfPageRasterWarmPolicy.disabled(),
    this.tileRasterBackend = const PdfCanvasTileRasterBackend(),
  });

  /// The original ("before") document bytes.
  final Uint8List before;

  /// The revised ("after") document bytes.
  final Uint8List after;

  /// What to call the two documents over their panes, usually file names.
  final String? beforeName;
  final String? afterName;

  final PdfComparisonMode initialMode;

  /// Whether to dock the diff navigator panel.
  final bool showNavigator;

  /// Resolution the overlay diff rasters render at.
  final double pixelRatio;

  /// Wraps both panes in a [PdfViewerTheme].
  final PdfViewerThemeData? viewerTheme;

  /// Intermediate fast-scroll preview levels and their shared memory budget.
  final PdfPagePreviewLodPolicy pagePreviewLodPolicy;

  /// Memory policy for exact full-resolution rasters of previously visited
  /// pages in each comparison pane.
  final PdfPageRasterCachePolicy pageRasterCachePolicy;

  /// Whether idle time is spent baking exact page rasters ahead of
  /// navigation. See [PdfViewer.pageRasterWarmPolicy].
  final PdfPageRasterWarmPolicy pageRasterWarmPolicy;

  /// Renderer used by the shared deep-zoom tile store in each comparison
  /// pane. Unsupported accelerated scenes fall back to Canvas normally.
  final PdfTileRasterBackend tileRasterBackend;

  @override
  State<PdfComparisonView> createState() => _PdfComparisonViewState();
}

class _PdfComparisonViewState extends State<PdfComparisonView> {
  late PdfDocument _beforeDoc;
  late PdfDocument _afterDoc;
  late PdfComparisonController _comparison;
  final PdfViewerController _beforeCtl = PdfViewerController();
  final PdfViewerController _afterCtl = PdfViewerController();
  final FocusNode _focus = FocusNode(debugLabel: 'PdfComparisonView');
  _PdfSyncLink? _link;
  late PdfComparisonMode _mode;
  bool _showUnchanged = true;

  /// Whether the reader swapped which document is the old one.
  bool _swapped = false;

  /// Whether the change list shows; null until the reader says, when it is up
  /// to the width.
  bool? _listChoice;
  bool _narrow = false;
  bool get _listShown => widget.showNavigator && (_listChoice ?? !_narrow);

  // Finished overlay-mode diff images by after-page index, least recently
  // shown first. A mounted overlay holds its own handle, so dropping one here
  // never takes a picture off the screen.
  final Map<int, _OverlayImage> _overlayImages = {};
  static const int _maxOverlayImages = 3;

  // Mounted overlays still waiting for their picture.
  final List<_PdfDiffOverlayState> _overlaysWaiting = [];
  bool _overlayWorking = false;

  /// The last step the viewer followed (see
  /// [PdfComparisonController.visits]), so more of the list arriving does not
  /// scroll a reader back.
  int _framedVisit = 0;

  /// The page a removed-page notice is up for, in overlay mode.
  int? _missingPage;

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    _beforeDoc = PdfDocument.open(widget.before);
    _afterDoc = PdfDocument.open(widget.after);
    _start();
  }

  /// Compares the open documents from scratch, or with the pairs [reversed]
  /// found for them the other way round.
  void _start({PdfComparisonController? reversed}) {
    _framedVisit = 0;
    _missingPage = null;
    final comparison = _comparison = PdfComparisonController(
      before: _beforeDoc,
      after: _afterDoc,
      pixelRatio: widget.pixelRatio,
    );
    if (reversed != null) comparison.startFromReverse(reversed);
    comparison
      ..readingPage = (() => _afterCtl.currentPage)
      ..addListener(_onComparison);
    // Build the change list after the first frame so the panes can attach.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(comparison.buildPaced());
    });
  }

  void _stop() {
    _cancelAligning(rebuild: false);
    _comparison
      ..removeListener(_onComparison)
      ..dispose();
    _disposeOverlays();
  }

  @override
  void didUpdateWidget(PdfComparisonView old) {
    super.didUpdateWidget(old);
    if (!_sameBytes(old.before, widget.before) ||
        !_sameBytes(old.after, widget.after)) {
      _stop();
      _swapped = false;
      _beforeDoc = PdfDocument.open(widget.before);
      _afterDoc = PdfDocument.open(widget.after);
      _start();
    }
  }

  bool _sameBytes(Uint8List a, Uint8List b) => identical(a, b);

  @override
  void dispose() {
    _link?.dispose();
    _stop();
    _beforeCtl.dispose();
    _afterCtl.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _disposeOverlays() {
    for (final picture in _overlayImages.values) {
      picture.image.dispose();
    }
    _overlayImages.clear();
  }

  String? get _beforeName => _swapped ? widget.afterName : widget.beforeName;
  String? get _afterName => _swapped ? widget.beforeName : widget.afterName;

  /// Makes the old document the new one and the other way round.
  void _swap() {
    final was = _comparison;
    final byHand = {
      for (var i = 0; i < was.pairs.length; i++)
        if (was.isAlignedByHand(i)) i: was.alignmentOf(i).inverse
    };
    final pairs = was.pairs;
    final hidden = [
      for (final kind in PdfDiffChangeKind.values)
        if (!was.isKindShown(kind)) kind
    ];
    setState(() {
      _stop();
      _swapped = !_swapped;
      final older = _beforeDoc;
      _beforeDoc = _afterDoc;
      _afterDoc = older;
      _start(reversed: was);
      for (final kind in hidden) {
        _comparison.setKindShown(kind, false);
      }
    });
    // what was lined up by hand still is, seen from the other side
    byHand.forEach((i, alignment) {
      final now = _comparison.pairForAfterPage(pairs[i].beforeIndex!);
      if (now >= 0 && _comparison.pairs[now].kind == PdfPagePairKind.matched) {
        _comparison.setAlignment(now, alignment);
      }
    });
  }

  // ----- stepping -----

  void _onComparison() {
    if (!mounted) return;
    if (_comparison.visits == _framedVisit) return;
    _framedVisit = _comparison.visits;
    _frameCurrentChange();
  }

  /// Room left around a change when moving to it, in points, so that it can
  /// be placed on the sheet.
  static const double _context = 60;

  void _frameCurrentChange() {
    final index = _comparison.currentChange;
    if (index < 0 || index >= _comparison.changes.length) return;
    final change = _comparison.changes[index];
    final afterPage = change.afterPage;
    final missing = afterPage == null && _mode == PdfComparisonMode.overlay
        ? change.beforePage
        : null;
    if (missing != _missingPage) setState(() => _missingPage = missing);
    if (afterPage == null) {
      // Only the before document has this page.
      if (_mode == PdfComparisonMode.sideBySide) {
        unawaited(_beforeCtl.jumpToPage(change.beforePage ?? 0));
      }
      return;
    }
    // Drive the after pane; in side-by-side the sync link takes the before
    // pane to the same place on its sheet.
    final rect = change.afterBounds;
    if (rect == null) {
      unawaited(_afterCtl.jumpToPage(afterPage));
    } else {
      unawaited(_afterCtl.showRect(
          afterPage,
          PdfRect(rect.left - _context, rect.bottom - _context,
              rect.right + _context, rect.top + _context)));
    }
  }

  void _setMode(PdfComparisonMode mode) {
    if (mode == _mode) return;
    _keepingPlace(() {
      _mode = mode;
      _missingPage = null;
    });
  }

  /// The page of [viewer] that what it shows is about: the one with the
  /// current change while that is on screen, else the one in the middle.
  int _readPage(PdfViewerController viewer, {required bool onAfter}) {
    if (_isStepOnScreen(viewer, onAfter: onAfter)) {
      final change = _comparison.changes[_comparison.currentChange];
      return (onAfter ? change.afterPage : change.beforePage)!;
    }
    // a last page too short to reach the middle is still what was gone to
    final at = viewer.scrollMetrics;
    if (at != null && at.hasOverflow && at.position > 0.999) {
      final last = at.pageCount - 1;
      final seen = viewer.visiblePageRegion(last);
      if (seen != null && seen.height > 0.98) return last;
    }
    return viewer.currentPage;
  }

  bool _isStepOnScreen(PdfViewerController viewer, {required bool onAfter}) {
    final index = _comparison.currentChange;
    if (index < 0 || index >= _comparison.changes.length) return false;
    final change = _comparison.changes[index];
    final page = onAfter ? change.afterPage : change.beforePage;
    final seen = page == null ? null : viewer.visiblePageRegion(page);
    if (seen == null) return false;
    final bounds = onAfter ? change.afterBounds : change.beforeBounds;
    if (bounds == null) return true;
    final paper = (onAfter ? _afterDoc : _beforeDoc).page(page!);
    final size = PdfPageRenderer.pageSize(paper);
    final at = PdfPageGeometry(
            cropBox: paper.cropBox, rotation: paper.rotation, viewSize: size)
        .toViewRect(bounds)
        .center;
    return seen.contains(Offset(at.dx / size.width, at.dy / size.height));
  }

  /// Runs [change], which may put other viewers up, and takes them to where
  /// the after document was being read - or to [page] of it, when that was
  /// somewhere else.
  void _keepingPlace(VoidCallback change, {int? page}) {
    final mode = _mode;
    final shown = _readPage(_afterCtl, onAfter: true);
    final was =
        page == null || page == shown ? _viewportOn(_afterCtl, shown) : null;
    final top = PdfViewport(page: page ?? shown, zoom: was?.zoom ?? 1);
    // zoomed in, or stepping, it is the middle of the view that is being read
    final middle = was != null &&
        (was.zoom > 1.01 || _isStepOnScreen(_afterCtl, onAfter: true));
    final height = _heightInPoints(_afterCtl, was?.zoom ?? 1);
    setState(change);
    if (mode == _mode && page == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final now = _heightInPoints(_afterCtl, was?.zoom ?? 1);
      if (!middle || height == null || now == null) {
        // a page that began further down goes to the top, or a smaller view
        // might not reach it
        _afterCtl.restoreViewport(was == null || was.top < 0 ? top : was);
        return;
      }
      final paper = PdfPageRenderer.pageSize(_afterDoc.page(was.page));
      _afterCtl.restoreViewport(PdfViewport(
        page: was.page,
        top: was.top + (height - now) / 2 / math.max(1, paper.height),
        left: was.left,
        zoom: was.zoom,
      ));
    });
  }

  /// How much of a sheet [viewer] shows from top to bottom at [zoom].
  double? _heightInPoints(PdfViewerController viewer, double zoom) {
    final seen = viewer.scrollMetrics, now = viewer.captureViewport();
    if (seen == null || now == null || viewer.zoom <= 0) return null;
    final pixels = seen.viewportPixels * math.max(1, now.zoom);
    return pixels / (viewer.zoom / now.zoom * zoom);
  }

  /// Between pages, in every pane.
  static const double _pageSpacing = 12;

  /// Where [viewer] is, told from the top left of [page] rather than from the
  /// page at its upper edge.
  PdfViewport? _viewportOn(PdfViewerController viewer, int page) {
    final at = viewer.captureViewport();
    if (at == null || at.page == page || viewer.zoom <= 0) return at;
    final document = identical(viewer, _afterCtl) ? _afterDoc : _beforeDoc;
    Size paper(int i) => PdfPageRenderer.pageSize(document.page(i));
    final from = paper(at.page), to = paper(page);
    if (from.isEmpty || to.isEmpty) return at;
    // the gap keeps its size on the paper as laid out, before magnifying
    final gap = _pageSpacing * math.max(1, at.zoom) / viewer.zoom;
    var down = at.top * from.height;
    for (var i = at.page; i < page; i++) {
      down -= paper(i).height + gap;
    }
    for (var i = page; i < at.page; i++) {
      down += paper(i).height + gap;
    }
    return PdfViewport(
      page: page,
      top: down / to.height,
      left: (at.left * from.width + (to.width - from.width) / 2) / to.width,
      zoom: at.zoom,
    );
  }

  void _setShowUnchanged(bool shown) => setState(() => _showUnchanged = shown);

  void _toggleList() => setState(() => _listChoice = !_listShown);

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    if (keys.isControlPressed || keys.isMetaPressed || keys.isAltPressed) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (_aligning) {
      if (key == LogicalKeyboardKey.escape) {
        _picking ? _stopPicking() : _cancelAligning();
        return KeyEventResult.handled;
      }
      final move = switch (key) {
        LogicalKeyboardKey.arrowLeft => const Offset(-1, 0),
        LogicalKeyboardKey.arrowRight => const Offset(1, 0),
        LogicalKeyboardKey.arrowUp => const Offset(0, -1),
        LogicalKeyboardKey.arrowDown => const Offset(0, 1),
        _ => null,
      };
      if (move != null && !_picking) {
        final by = _AlignBar.step * (keys.isShiftPressed ? 10 : 1);
        if (!_alignBusy) _nudge(move.dx * by, move.dy * by);
        return KeyEventResult.handled;
      }
    }
    if (key == LogicalKeyboardKey.keyN) {
      _comparison.nextChange();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyP) {
      _comparison.previousChange();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  // ----- lining up by hand -----

  bool _aligning = false;
  bool _picking = false;
  bool _alignBusy = false;
  bool _alignAllPages = false;
  String? _alignMessage;

  /// The pair being lined up, and how it is so far. Nothing is compared again
  /// until the reader is done. The index holds, since lining up starts only
  /// once the pairs are final.
  int _alignPair = -1;
  PdfPageAlignment _draft = PdfPageAlignment.identity;
  bool _draftByHand = false;
  PdfComparisonMode? _modeBeforeAligning;

  /// Before 1, after 1, before 2, after 2, each in its own page's space.
  final List<(double, double)> _picks = [];

  /// The before page, for showing the draft over the after page.
  ui.Image? _alignImage;
  double _alignImageRatio = 1;
  PdfCancellationToken? _alignWork;

  /// How far the draft moves the middle of the sheet, in millimetres.
  double get _draftMove {
    if (_alignPair < 0) return 0;
    final page = _beforeDoc.page(_comparison.pairs[_alignPair].beforeIndex!);
    final middle = PdfPageRenderer.pageSize(page).center(Offset.zero);
    return (_draft.apply(middle) - middle).distance * 25.4 / 72;
  }

  void _startAligning() {
    if (_aligning || !_comparison.isPairingSettled) return;
    var pair =
        _comparison.pairForAfterPage(_readPage(_afterCtl, onAfter: true));
    if (pair < 0 || _comparison.pairs[pair].kind != PdfPagePairKind.matched) {
      pair = _comparison.pairs
          .indexWhere((p) => p.kind == PdfPagePairKind.matched);
    }
    if (pair < 0) return;
    _keepingPlace(page: _comparison.pairs[pair].afterIndex, () {
      _aligning = true;
      _alignPair = pair;
      _alignAllPages = false;
      _alignMessage = null;
      _draft = _comparison.alignmentOf(pair);
      _draftByHand = _comparison.isAlignedByHand(pair);
      _modeBeforeAligning = _mode;
      _mode = PdfComparisonMode.overlay;
      _missingPage = null;
      if (_narrow) _listChoice = false;
    });
    _focus.requestFocus();
    unawaited(_renderAlignImage(pair));
  }

  /// Most pixels the before page's picture is given while it is lined up.
  static const int _maxAlignPixels = 9 << 20;

  Future<void> _renderAlignImage(int pair) async {
    final work = _alignWork = PdfCancellationToken();
    final page = _beforeDoc.page(_comparison.pairs[pair].beforeIndex!);
    final size = PdfPageRenderer.pageSize(page);
    final ratio = math.min(2.0,
        math.sqrt(_maxAlignPixels / math.max(1, size.width * size.height)));
    try {
      final picture = await PdfPageRenderer.renderPictureWithPlan(
          page, const PdfPageRenderPlan(),
          maxImagePixelRatio: ratio, devicePixelRatio: ratio, pacedUntil: work);
      final ui.Image image;
      try {
        image = await PdfPageRenderer.rasterize(picture, size, ratio);
      } finally {
        picture.dispose();
      }
      if (!mounted || work.cancelled) {
        image.dispose();
        return;
      }
      setState(() {
        _alignImage?.dispose();
        _alignImage = image;
        _alignImageRatio = ratio;
      });
    } catch (_) {
      // a page that does not render leaves the after page on its own
    }
  }

  void _setDraft(PdfPageAlignment alignment) => setState(() {
        _draft = alignment;
        _draftByHand = true;
        _alignMessage = null;
      });

  void _nudge(double x, double y) => _setDraft(_draft.nudged(x, y));

  void _setAlignAllPages(bool all) => setState(() => _alignAllPages = all);

  Future<void> _alignAutomatically() async {
    final pair = _alignPair;
    final work = _alignWork;
    setState(() => _alignBusy = true);
    var found = _draft;
    try {
      found = await _comparison.estimateAlignment(pair);
    } catch (_) {
      // leaves the sheet where it is
    }
    if (!mounted || !_aligning || !identical(work, _alignWork)) return;
    setState(() {
      _alignBusy = false;
      _draft = found;
      _draftByHand = false;
      _alignMessage = null;
    });
  }

  void _startPicking() =>
      _keepingPlace(page: _comparison.pairs[_alignPair].afterIndex, () {
        _picking = true;
        _picks.clear();
        _alignMessage = null;
        _mode = PdfComparisonMode.sideBySide;
      });

  void _stopPicking() => _keepingPlace(() {
        _picking = false;
        _picks.clear();
        _mode = PdfComparisonMode.overlay;
      });

  Future<void> _pick((double, double) point) async {
    if (!_picking || _picks.length >= 4) return;
    setState(() => _picks.add(point));
    if (_picks.length < 4) return;
    final picks = [..._picks];
    final work = _alignWork;
    // lets the last mark show
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (!mounted || !_picking || !identical(work, _alignWork)) return;
    setState(() => _alignBusy = true);
    _stopPicking();
    final found = await _comparison.alignmentFromPoints(
      _alignPair,
      before1: picks[0],
      after1: picks[1],
      before2: picks[2],
      after2: picks[3],
    );
    if (!mounted || !_aligning || !identical(work, _alignWork)) return;
    setState(() {
      _alignBusy = false;
      if (found == null) {
        _alignMessage = pdfL10n(context).comparePointsDoNotFit;
      } else {
        _draft = found;
        _draftByHand = true;
      }
    });
  }

  void _finishAligning() {
    final pair = _alignPair;
    final draft = _draft, byHand = _draftByHand, all = _alignAllPages;
    _cancelAligning();
    if (!byHand) {
      if (_comparison.isAlignedByHand(pair) || all) {
        _comparison.autoAlign(pair, allPages: all);
      }
    } else if (all || draft != _comparison.alignmentOf(pair)) {
      _comparison.setAlignment(pair, draft, allPages: all);
    }
  }

  void _cancelAligning({bool rebuild = true}) {
    if (!_aligning) return;
    void leave() {
      _aligning = _picking = _alignBusy = false;
      _picks.clear();
      _alignMessage = null;
      _mode = _modeBeforeAligning ?? _mode;
      _alignWork?.cancelled = true;
      _alignWork = null;
      _alignImage?.dispose();
      _alignImage = null;
    }

    rebuild ? _keepingPlace(leave) : leave();
  }

  // ----- building -----

  @override
  Widget build(BuildContext context) {
    // the stock chrome under any host (a pass-through under a Material one)
    Widget view = PdfMaterialHost(
      child: LayoutBuilder(builder: (context, constraints) {
        final narrow = _narrow = constraints.maxWidth < _kNarrow;
        final panes = _mode == PdfComparisonMode.sideBySide
            ? _sideBySide(narrow)
            : _overlayPane(narrow);
        return Column(children: [
          _PdfComparisonToolbar(view: this, width: constraints.maxWidth),
          const Divider(height: 1),
          if (_aligning) _AlignBar(view: this),
          _ComparisonMessage(comparison: _comparison),
          Expanded(
            child: Stack(children: [
              Row(children: [
                if (_listShown && !narrow) ...[
                  PdfDiffNavigatorPanel(controller: _comparison),
                  const VerticalDivider(width: 1),
                ],
                Expanded(key: const ValueKey('panes'), child: panes),
              ]),
              if (_listShown && narrow)
                Positioned.fill(
                  child: PdfDiffNavigatorPanel(
                    controller: _comparison,
                    width: constraints.maxWidth,
                    maxWidth: constraints.maxWidth,
                    minWidth: 0,
                    resizable: false,
                    onChangeTap: () => setState(() => _listChoice = false),
                  ),
                ),
            ]),
          ),
        ]);
      }),
    );
    if (widget.viewerTheme != null) {
      view = PdfViewerTheme(data: widget.viewerTheme!, child: view);
    }
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: view,
    );
  }

  Widget _viewer({
    required Key key,
    required PdfDocument document,
    required PdfViewerController controller,
    required PdfPageOverlayBuilder overlayBuilder,
  }) =>
      PdfViewer(
        key: key,
        document: document,
        controller: controller,
        initialFit: PdfViewerFit.width,
        pageSpacing: _pageSpacing,
        pagePreviewLodPolicy: widget.pagePreviewLodPolicy,
        pageRasterCachePolicy: widget.pageRasterCachePolicy,
        pageRasterWarmPolicy: widget.pageRasterWarmPolicy,
        tileRasterBackend: widget.tileRasterBackend,
        pageOverlayBuilder: overlayBuilder,
      );

  Widget _sideBySide(bool narrow) {
    // (Re)attach the sync link to the live controllers.
    _link ??= _PdfSyncLink(this);
    final l10n = pdfL10n(context);
    final panes = [
      Expanded(
        child: _LabeledPane(
          label: l10n.compareBefore,
          name: _beforeName,
          active: _picking && _picks.length.isEven,
          child: _viewer(
            key: const ValueKey('pdf-compare-before'),
            document: _beforeDoc,
            controller: _beforeCtl,
            overlayBuilder: (context, page, geometry) =>
                _paneOverlay(page, geometry, onAfter: false),
          ),
        ),
      ),
      if (narrow) const Divider(height: 1) else const VerticalDivider(width: 1),
      Expanded(
        child: _LabeledPane(
          label: l10n.compareAfter,
          name: _afterName,
          active: _picking && _picks.length.isOdd,
          child: _viewer(
            key: const ValueKey('pdf-compare-after'),
            document: _afterDoc,
            controller: _afterCtl,
            overlayBuilder: (context, page, geometry) =>
                _paneOverlay(page, geometry, onAfter: true),
          ),
        ),
      ),
    ];
    return narrow ? Column(children: panes) : Row(children: panes);
  }

  List<Widget> _paneOverlay(int page, PdfPageGeometry geometry,
      {required bool onAfter}) {
    final viewer = onAfter ? _afterCtl : _beforeCtl;
    if (_picking) {
      final pair = _comparison.pairs[_alignPair];
      if ((onAfter ? pair.afterIndex : pair.beforeIndex) != page) {
        return const [];
      }
      final turn = _picks.length < 4 && _picks.length.isOdd == onAfter;
      return [
        Positioned.fill(
          child: _PickLayer(
            key: ValueKey('pdf-compare-pick-${onAfter ? 'after' : 'before'}'),
            viewer: viewer,
            geometry: geometry,
            points: [
              for (var i = onAfter ? 1 : 0; i < _picks.length; i += 2) _picks[i]
            ],
            color: Theme.of(context).colorScheme.primary,
            onPick: turn ? _pick : null,
          ),
        ),
      ];
    }
    return [
      Positioned.fill(
        child: IgnorePointer(
          child: _ChangeOutlines(
            comparison: _comparison,
            viewer: viewer,
            page: page,
            onAfter: onAfter,
            geometry: geometry,
            quiet: false,
          ),
        ),
      ),
    ];
  }

  Widget _overlayPane(bool narrow) {
    // The overlay pane has no second viewer, so drop the link.
    _link?.dispose();
    _link = null;
    final l10n = pdfL10n(context);
    final missing = _missingPage;
    final theme = PdfViewerTheme.of(context);
    // What each file's own ink looks like here: while lining up, all of it.
    Widget sign(PdfDiffChangeKind kind, Color ink) => _aligning
        ? Container(
            width: 16,
            height: 16,
            decoration: BoxDecoration(
                color: ink,
                border: Border.all(color: const Color(0xFFFFFFFF)),
                borderRadius: BorderRadius.circular(4)))
        : _ChangeBadge(style: _changeStyle(context, kind), size: 16);
    final names = [
      _PaneLabel(
        label: l10n.compareBefore,
        name: _beforeName,
        sign: sign(PdfDiffChangeKind.deleted, theme.diffDeleted),
      ),
      _PaneLabel(
        label: l10n.compareAfter,
        name: _afterName,
        sign: sign(PdfDiffChangeKind.inserted, const Color(0xFF000000)),
      ),
    ];
    final pages = Stack(children: [
      _viewer(
        key: const ValueKey('pdf-compare-overlay'),
        document: _afterDoc,
        controller: _afterCtl,
        overlayBuilder: _overlayBuilder,
      ),
      if (missing != null)
        Positioned(
          top: 8,
          left: 8,
          right: 8,
          child: Center(
            child: _Notice(
              key: const ValueKey('pdf-compare-missing-page'),
              text: l10n.comparePageOnlyBefore(missing + 1),
              action: l10n.compareSideBySide,
              onAction: () {
                _setMode(PdfComparisonMode.sideBySide);
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) unawaited(_beforeCtl.jumpToPage(missing));
                });
              },
            ),
          ),
        )
      else if (!_aligning)
        Positioned(
          top: 8,
          left: 8,
          right: 8,
          child: Center(
            child: ListenableBuilder(
              listenable: Listenable.merge([_comparison, _afterCtl]),
              builder: (context, _) {
                final pair =
                    _comparison.pairForAfterPage(_afterCtl.currentPage);
                final waiting = pair >= 0 && _isWaiting(pair);
                return waiting
                    ? _Notice(
                        key: const ValueKey('pdf-compare-waiting'),
                        text: l10n.compareComparing,
                        busy: true)
                    : const SizedBox.shrink();
              },
            ),
          ),
        ),
    ]);
    return Column(children: [
      // on a phone each name gets a line, to be read to its end
      if (narrow)
        ...names
      else
        Row(children: [for (final name in names) Expanded(child: name)]),
      Expanded(child: pages),
    ]);
  }

  /// Whether the page being read has no difference picture yet, and will.
  bool _isWaiting(int pair) {
    final page = _comparison.pairs[pair].afterIndex;
    return _overlayWorking &&
        !_overlayImages.containsKey(page) &&
        !_comparison.failedPairs.contains(_comparison.pairs[pair]);
  }

  List<Widget> _overlayBuilder(
      BuildContext context, int pageIndex, PdfPageGeometry geometry) {
    final theme = PdfViewerTheme.of(context);
    if (_comparison.pairForAfterPage(pageIndex) < 0) return const [];
    if (_aligning) {
      final image = _alignImage;
      return [
        if (pageIndex == _comparison.pairs[_alignPair].afterIndex &&
            image != null)
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                key: const ValueKey('pdf-compare-align-preview'),
                painter: _AlignPreviewPainter(
                    image,
                    _alignImageRatio,
                    PdfPageRenderer.pageSize(_afterDoc.page(pageIndex)),
                    _draft,
                    theme.diffDeleted),
              ),
            ),
          ),
      ];
    }
    return [
      Positioned.fromRect(
        rect: geometry.toViewRect(geometry.cropBox),
        child: IgnorePointer(
          child: ListenableBuilder(
            listenable: _comparison,
            builder: (context, _) => _PdfDiffOverlay(
              key: ValueKey((_comparison, pageIndex)),
              view: this,
              page: pageIndex,
              // asked each time: the pairs may have changed since the page
              // was laid out
              revision: _comparison
                  .alignmentRevision(_comparison.pairForAfterPage(pageIndex)),
              layers: PdfDiffLayers(
                inserted: theme.diffInserted,
                deleted: theme.diffDeleted,
                replaced: theme.diffReplaced,
                showInserted:
                    _comparison.isKindShown(PdfDiffChangeKind.inserted),
                showDeleted: _comparison.isKindShown(PdfDiffChangeKind.deleted),
                showReplaced:
                    _comparison.isKindShown(PdfDiffChangeKind.replaced),
                showUnchanged: _showUnchanged,
              ),
            ),
          ),
        ),
      ),
      Positioned.fill(
        child: IgnorePointer(
          child: _ChangeOutlines(
            comparison: _comparison,
            viewer: _afterCtl,
            page: pageIndex,
            onAfter: true,
            geometry: geometry,
            quiet: true,
          ),
        ),
      ),
    ];
  }

  // ----- difference pictures -----

  /// A handle on [overlay]'s finished picture, which the caller disposes, or
  /// null when it has to wait.
  _OverlayImage? _requestOverlay(_PdfDiffOverlayState overlay) {
    final page = overlay.widget.page;
    final picture = _overlayImages.remove(page);
    if (picture != null) {
      if (_overlayRevisions[page] == overlay.widget.revision) {
        _overlayImages[page] = picture;
        return picture.clone();
      }
      picture.image.dispose();
    }
    if (!_overlaysWaiting.contains(overlay)) _overlaysWaiting.add(overlay);
    unawaited(_workOverlays());
    return null;
  }

  /// The alignment revision each of [_overlayImages] shows.
  final Map<int, int> _overlayRevisions = {};

  /// Makes the pictures mounted overlays wait for, one at a time and the page
  /// being read first. A page scrolled past before its turn costs nothing.
  Future<void> _workOverlays() async {
    if (_overlayWorking) return;
    _overlayWorking = true;
    // the rest of this frame's pages ask before the first is chosen
    await null;
    while (mounted && _overlaysWaiting.isNotEmpty) {
      final reading = _afterCtl.currentPage;
      final overlay = _overlaysWaiting.reduce((a, b) =>
          (a.widget.page - reading).abs() <= (b.widget.page - reading).abs()
              ? a
              : b);
      final page = overlay.widget.page;
      final comparison = _comparison;
      final pairIndex = comparison.pairForAfterPage(page);
      final revision = overlay.widget.revision;
      _OverlayImage picture;
      try {
        if (pairIndex < 0) throw StateError('no pair');
        final diff = await comparison.pixelDiff(pairIndex);
        picture = _OverlayImage(
            await diff.pixels.toLayerImage(),
            diff.pixelRatio,
            PdfPageRenderer.pageSize(comparison.after.page(page)));
      } on PdfCancelledException {
        // Overtaken, by its sheets being paired or lined up differently; it
        // has another turn coming.
        if (!overlay.mounted || !identical(comparison, _comparison)) {
          _overlaysWaiting.remove(overlay);
        }
        // lets the page take up its new pairing first
        await WidgetsBinding.instance.endOfFrame;
        continue;
      } catch (_) {
        // A page that fails to render leaves no overlay; the underlying page
        // still shows.
        if (mounted && overlay.widget.revision == revision) {
          _overlaysWaiting.remove(overlay);
        }
        continue;
      }
      if (!mounted || !identical(comparison, _comparison)) {
        picture.image.dispose();
        _overlaysWaiting.remove(overlay);
        continue;
      }
      if (overlay.mounted && overlay.widget.revision != revision) {
        picture.image.dispose();
        continue;
      }
      // a page scrolled away meanwhile still keeps its picture for a while
      if (_overlaysWaiting.remove(overlay)) overlay.show(picture.clone());
      _overlayImages.remove(page)?.image.dispose();
      _overlayImages[page] = picture;
      _overlayRevisions[page] = revision;
      if (_overlayImages.length > _maxOverlayImages) {
        _overlayImages.remove(_overlayImages.keys.first)!.image.dispose();
      }
    }
    _overlayWorking = false;
    // the notice over the page goes
    if (mounted) setState(() {});
  }
}

/// A short message over the pages.
class _Notice extends StatelessWidget {
  const _Notice({
    super.key,
    required this.text,
    this.busy = false,
    this.action,
    this.onAction,
  });

  final String text;
  final bool busy;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.inverseSurface,
      borderRadius: BorderRadius.circular(20),
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (busy) ...[
            // Still, not spinning: a spinner repaints the whole view between
            // the slices of the work it is waiting for.
            PdfIcon(Icons.hourglass_empty,
                size: 16, color: scheme.onInverseSurface),
            const SizedBox(width: 10),
          ],
          Flexible(
            child: Text(text,
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: scheme.onInverseSurface)),
          ),
          if (action != null)
            TextButton(
              onPressed: onAction,
              style:
                  TextButton.styleFrom(foregroundColor: scheme.inversePrimary),
              child: Text(action!),
            ),
        ]),
      ),
    );
  }
}

/// Keeps the two panes on the same place of the same sheet, with a guard so
/// an applied change doesn't echo back.
class _PdfSyncLink {
  _PdfSyncLink(this.view) {
    view._beforeCtl.viewportChanges.addListener(_fromBefore);
    view._afterCtl.viewportChanges.addListener(_fromAfter);
  }

  final _PdfComparisonViewState view;

  /// The pane being followed this frame. What the other one reports meanwhile
  /// is only its following.
  PdfViewerController? _lead;

  void _fromBefore() => _mirror(toAfter: true);
  void _fromAfter() => _mirror(toAfter: false);

  void _mirror({required bool toAfter}) {
    final from = toAfter ? view._beforeCtl : view._afterCtl;
    final to = toAfter ? view._afterCtl : view._beforeCtl;
    if (_lead != null && !identical(_lead, from)) return;
    final target = _across(from, toAfter);
    if (target == null) return;
    _lead = from;
    to.restoreViewport(target);
    // a change of layout lands after the next frame
    SchedulerBinding.instance
      ..addPostFrameCallback((_) => _lead = null)
      ..ensureVisualUpdate();
  }

  /// Where the other document shows what [viewer] does. A sheet it does not
  /// have is passed over for the one next to it.
  PdfViewport? _across(PdfViewerController viewer, bool toAfter) {
    final comparison = view._comparison;
    final pairs = comparison.pairs;
    var page = view._readPage(viewer, onAfter: !toAfter);
    var index = toAfter
        ? comparison.pairForBeforePage(page)
        : comparison.pairForAfterPage(page);
    if (index < 0) return null;
    if (pairs[index].kind != PdfPagePairKind.matched) {
      int? here(int i) => toAfter ? pairs[i].beforeIndex : pairs[i].afterIndex;
      bool matched(int i) => pairs[i].kind == PdfPagePairKind.matched;
      final next = [
        for (var i = index + 1; i < pairs.length; i++)
          if (matched(i)) i
      ].firstOrNull;
      final last = [
        for (var i = index - 1; i >= 0; i--)
          if (matched(i)) i
      ].firstOrNull;
      final seen = [next, last]
          .nonNulls
          .where((i) => viewer.visiblePageRegion(here(i)!) != null)
          .firstOrNull;
      if (seen == null) {
        final near = next ?? last;
        if (near == null) return null;
        return PdfViewport(
            page: (toAfter ? pairs[near].afterIndex : pairs[near].beforeIndex)!,
            zoom: viewer.captureViewport()?.zoom ?? 1);
      }
      index = seen;
      page = here(seen)!;
    }
    final from = view._viewportOn(viewer, page);
    if (from == null) return null;
    page = (toAfter ? pairs[index].afterIndex : pairs[index].beforeIndex)!;
    final mine = PdfPageRenderer.pageSize(
        (toAfter ? comparison.before : comparison.after).page(from.page));
    final theirs = PdfPageRenderer.pageSize(
        (toAfter ? comparison.after : comparison.before).page(page));
    if (mine.isEmpty || theirs.isEmpty) return null;
    var alignment = view._picking && index == view._alignPair
        ? view._draft
        : comparison.alignmentOf(index);
    if (!toAfter) alignment = alignment.inverse;
    if (alignment.isIdentity && mine == theirs) {
      return PdfViewport(
          page: page, top: from.top, left: from.left, zoom: from.zoom);
    }
    final corner =
        alignment.apply(Offset(from.left * mine.width, from.top * mine.height));
    var zoom = from.zoom * theirs.width / (mine.width * alignment.scale);
    // a percent or two is not worth a different layout
    if ((zoom / from.zoom - 1).abs() < 0.04) zoom = from.zoom;
    return PdfViewport(
      page: page,
      top: corner.dy / theirs.height,
      left: corner.dx / theirs.width,
      zoom: zoom,
    );
  }

  void dispose() {
    view._beforeCtl.viewportChanges.removeListener(_fromBefore);
    view._afterCtl.viewportChanges.removeListener(_fromAfter);
  }
}
