part of 'comparison_view.dart';

/// Lists every change in a [PdfComparisonController], grouped by page -
/// tap to jump, mirroring [PdfSearchResultsPanel]'s shape. The inner edge
/// is draggable.
class PdfDiffNavigatorPanel extends StatefulWidget {
  const PdfDiffNavigatorPanel({
    super.key,
    required this.controller,
    this.width = 280,
    this.side = PdfSidebarSide.left,
    this.resizable = true,
    this.minWidth = 200,
    this.maxWidth = 480,
    this.onChangeTap,
  });

  final PdfComparisonController controller;
  final double width;
  final PdfSidebarSide side;
  final bool resizable;
  final double minWidth;
  final double maxWidth;

  /// Called after a change in the list was tapped and became the current one.
  final VoidCallback? onChangeTap;

  @override
  State<PdfDiffNavigatorPanel> createState() => _PdfDiffNavigatorPanelState();
}

class _PdfDiffNavigatorPanelState extends State<PdfDiffNavigatorPanel> {
  final ScrollController _scroll = ScrollController();
  double? _dragWidth;

  double get _width =>
      (_dragWidth ?? widget.width).clamp(widget.minWidth, widget.maxWidth);

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _onResizeDelta(double delta) => setState(() {
        _dragWidth = (_width + delta).clamp(widget.minWidth, widget.maxWidth);
      });

  Widget _hint(String message) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(message, textAlign: TextAlign.center),
        ),
      );

  String _failures(BuildContext context, List<PdfPagePair> failed) => [
        for (final pair in failed.take(5))
          pdfL10n(context)
              .compareFailedPage((pair.afterIndex ?? pair.beforeIndex ?? 0) + 1)
      ].join('\n');

  /// How much of the documents has been compared, along the panel's top.
  Widget _progress(PdfComparisonController controller) => Align(
        alignment: Alignment.topCenter,
        heightFactor: 1,
        child: LinearProgressIndicator(
          key: const ValueKey('pdf-diff-progress'),
          value: controller.progress,
          minHeight: 2,
        ),
      );

  Widget _tile(BuildContext context, int index, PdfDiffChange change) {
    final scheme = Theme.of(context).colorScheme;
    final style = _changeStyle(context, change.kind);
    final textTheme = Theme.of(context).textTheme;
    final l10n = pdfL10n(context);
    final title = switch (change.kind) {
      PdfDiffChangeKind.pageInserted =>
        l10n.comparePageAdded((change.afterPage ?? 0) + 1),
      PdfDiffChangeKind.pageRemoved =>
        l10n.comparePageRemoved((change.beforePage ?? 0) + 1),
      _ => change.label,
    };
    final spot = widget.controller._spotOf(change);
    return ListTile(
      key: ValueKey('pdf-diff-change-$index'),
      dense: true,
      contentPadding: const EdgeInsetsDirectional.only(start: 16, end: 8),
      horizontalTitleGap: 12,
      leading: _ChangeBadge(style: style),
      selected: index == widget.controller.currentChange,
      selectedTileColor: scheme.secondaryContainer,
      selectedColor: scheme.onSecondaryContainer,
      title: Text(
        title.isEmpty ? style.name : title,
        style: textTheme.bodySmall,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: change.label.isEmpty || title != change.label
          ? null
          : Text(style.name,
              style: textTheme.labelSmall
                  ?.copyWith(color: scheme.onSurfaceVariant)),
      trailing: spot == null
          ? null
          : ExcludeSemantics(
              child: CustomPaint(
                size: spot.paper.aspectRatio >= 1
                    ? Size(32, 32 / spot.paper.aspectRatio)
                    : Size(32 * spot.paper.aspectRatio, 32),
                painter: _SheetSpotPainter(
                    spot.paper, spot.at, style.color, scheme.outline),
              ),
            ),
      onTap: () {
        widget.controller.goToChange(index);
        widget.onChangeTap?.call();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final barClearance = PdfScrollbar.hitExtent +
        (widget.resizable && widget.side == PdfSidebarSide.left
            ? PdfSidebarResizeGrip.width
            : 0);
    final textTheme = Theme.of(context).textTheme;
    return SizedBox(
      width: _width,
      child: Stack(children: [
        Positioned.fill(
          child: Material(
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            child: ListenableBuilder(
              listenable: controller,
              builder: (context, _) {
                final changes = controller.changes;
                final shown = controller.shownChanges;
                final failed = controller.failedPairs;
                if (changes.isEmpty) {
                  if (!controller.isComplete) return _progress(controller);
                  // a page that would not compare may well differ
                  return failed.isEmpty
                      ? _hint(pdfL10n(context).compareNoDifferences)
                      : _hint(_failures(context, failed));
                }
                // Group entries by their display page with headers.
                final entries = <({int? header, int? change})>[];
                int? page;
                for (final i in shown) {
                  final p = changes[i].displayPage;
                  if (p != page) {
                    page = p;
                    entries.add((header: p, change: null));
                  }
                  entries.add((header: null, change: i));
                }
                return Stack(children: [
                  // over the list, so nothing moves when it goes
                  if (!controller.isComplete)
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: _progress(controller),
                    ),
                  Column(children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: Text(
                        pdfL10n(context).compareChangeCount(shown.length),
                        style: textTheme.labelLarge,
                      ),
                    ),
                    if (failed.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                        child: Text(_failures(context, failed),
                            style: textTheme.bodySmall?.copyWith(
                                color: Theme.of(context).colorScheme.error)),
                      ),
                    Expanded(
                      child: ScrollConfiguration(
                        behavior: ScrollConfiguration.of(context)
                            .copyWith(scrollbars: false),
                        child: ListView.builder(
                          key: const ValueKey('pdf-diff-list'),
                          controller: _scroll,
                          padding:
                              EdgeInsets.only(right: barClearance, bottom: 8),
                          itemCount: entries.length,
                          itemBuilder: (context, i) {
                            final entry = entries[i];
                            if (entry.header != null) {
                              return Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(16, 10, 16, 2),
                                child: Text(
                                    pdfL10n(context)
                                        .comparePageHeader(entry.header! + 1),
                                    style: textTheme.labelMedium?.copyWith(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primary)),
                              );
                            }
                            return _tile(
                                context, entry.change!, changes[entry.change!]);
                          },
                        ),
                      ),
                    ),
                  ]),
                  Positioned(
                    top: 0,
                    bottom: 0,
                    right:
                        widget.resizable && widget.side == PdfSidebarSide.left
                            ? PdfSidebarResizeGrip.width
                            : 0,
                    child: PdfScrollbar(
                      scroll: _scroll,
                      thumbKey: const ValueKey('pdf-diff-scrollbar-thumb'),
                    ),
                  ),
                ]);
              },
            ),
          ),
        ),
        if (widget.resizable)
          Positioned(
            top: 0,
            bottom: 0,
            left: widget.side == PdfSidebarSide.right ? 0 : null,
            right: widget.side == PdfSidebarSide.left ? 0 : null,
            child: PdfSidebarResizeGrip(
              key: const ValueKey('pdf-diff-resize-grip'),
              side: widget.side,
              onWidthDelta: _onResizeDelta,
              onResizeEnd: () {},
            ),
          ),
      ]),
    );
  }
}

/// How a kind of change is shown, everywhere it is: the same colour, sign and
/// word in the list, the legend and on the page.
class _ChangeStyle {
  const _ChangeStyle(this.color, this.icon, this.name);

  final Color color;
  final IconData icon;
  final String name;
}

_ChangeStyle _changeStyle(BuildContext context, PdfDiffChangeKind kind) {
  final theme = PdfViewerTheme.of(context);
  final l10n = pdfL10n(context);
  return switch (kind) {
    PdfDiffChangeKind.inserted ||
    PdfDiffChangeKind.pageInserted =>
      _ChangeStyle(theme.diffInserted, Icons.add, l10n.compareAdded),
    PdfDiffChangeKind.deleted ||
    PdfDiffChangeKind.pageRemoved =>
      _ChangeStyle(theme.diffDeleted, Icons.remove, l10n.compareRemoved),
    PdfDiffChangeKind.replaced =>
      _ChangeStyle(theme.diffReplaced, Icons.swap_horiz, l10n.compareChanged),
  };
}

/// The sign of a change on its colour, so that colour is never the only clue.
class _ChangeBadge extends StatelessWidget {
  const _ChangeBadge({required this.style});

  final _ChangeStyle style;

  @override
  Widget build(BuildContext context) => Container(
        width: 20,
        height: 20,
        decoration: BoxDecoration(
            color: style.color, borderRadius: BorderRadius.circular(5)),
        child: Icon(style.icon,
            size: 16,
            color: style.color.computeLuminance() > 0.3
                ? const Color(0xFF1B1B1B)
                : const Color(0xFFFFFFFF)),
      );
}

extension on PdfComparisonController {
  /// Where [change] is on its sheet, for a thumbnail of the spot.
  ({Size paper, Rect at})? _spotOf(PdfDiffChange change) {
    final onAfter = change.afterPage != null && change.afterBounds != null;
    final bounds = onAfter ? change.afterBounds : change.beforeBounds;
    final index = onAfter ? change.afterPage : change.beforePage;
    if (bounds == null || index == null) return null;
    final page = (onAfter ? after : before).page(index);
    final paper = PdfPageRenderer.pageSize(page);
    if (paper.isEmpty) return null;
    final geometry = PdfPageGeometry(
        cropBox: page.cropBox, rotation: page.rotation, viewSize: paper);
    return (paper: paper, at: geometry.toViewRect(bounds));
  }
}

/// A sheet the size of an icon with the change marked on it.
class _SheetSpotPainter extends CustomPainter {
  _SheetSpotPainter(this.paper, this.at, this.color, this.outline);

  final Size paper;
  final Rect at;
  final Color color;
  final Color outline;

  @override
  void paint(Canvas canvas, Size size) {
    final sheet = Offset.zero & size;
    canvas
      ..drawRect(sheet, Paint()..color = const Color(0xFFFFFFFF))
      ..drawRect(
          sheet.deflate(0.5),
          Paint()
            ..color = outline
            ..style = PaintingStyle.stroke);
    final k = size.width / paper.width;
    final spot =
        Rect.fromLTRB(at.left * k, at.top * k, at.right * k, at.bottom * k);
    canvas.drawRect(
        Rect.fromCenter(
                center: spot.center,
                width: math.max(4, spot.width),
                height: math.max(4, spot.height))
            .intersect(sheet),
        Paint()..color = color);
  }

  @override
  bool shouldRepaint(_SheetSpotPainter old) =>
      old.at != at ||
      old.paper != paper ||
      old.color != color ||
      old.outline != outline;
}
