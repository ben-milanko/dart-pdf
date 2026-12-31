part of 'comparison_view.dart';

/// Width below which the comparison stacks its panes, shows the change list
/// over the page and gives the toolbar two rows.
const double _kNarrow = 700;

class _LabeledPane extends StatelessWidget {
  const _LabeledPane({
    required this.label,
    required this.name,
    required this.child,
    this.active = false,
  });

  final String label;
  final String? name;

  /// Marks the pane whose turn it is while points are picked.
  final bool active;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(children: [
        _PaneLabel(label: label, name: name, active: active),
        Expanded(child: child),
      ]);
}

/// Says which of the two documents this is, and what file that is.
class _PaneLabel extends StatelessWidget {
  const _PaneLabel({
    required this.label,
    required this.name,
    this.active = false,
    this.sign,
  });

  final String label;
  final String? name;
  final bool active;

  /// How work that only this document has looks on the page.
  final Widget? sign;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = Theme.of(context)
        .textTheme
        .labelMedium
        ?.copyWith(color: active ? scheme.onPrimary : scheme.onSurfaceVariant);
    final name = this.name, sign = this.sign;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      color: active ? scheme.primary : scheme.surfaceContainerHighest,
      child: Row(children: [
        if (sign != null) ...[sign, const SizedBox(width: 8)],
        Text(label, style: style?.copyWith(fontWeight: FontWeight.w700)),
        if (name != null) ...[
          const SizedBox(width: 8),
          Expanded(
            child: Tooltip(
              message: name,
              child: Text(name,
                  style: style, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ),
        ],
      ]),
    );
  }
}

/// Up to five of the pages of [failed], a line each.
String _failures(BuildContext context, List<PdfPagePair> failed) => [
      for (final pair in failed.take(5))
        pdfL10n(context)
            .compareFailedPage((pair.afterIndex ?? pair.beforeIndex ?? 0) + 1)
    ].join('\n');

/// What keeps the number of changes from being the whole story: pages that
/// could not be compared, or a legend that hides everything there is.
class _ComparisonMessage extends StatelessWidget {
  const _ComparisonMessage({required this.comparison});

  final PdfComparisonController comparison;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: comparison,
        builder: (context, _) {
          final failed = comparison.failedPairs;
          final hidden = comparison.isEverythingHidden;
          if (failed.isEmpty && !hidden) return const SizedBox.shrink();
          final scheme = Theme.of(context).colorScheme;
          return Semantics(
            liveRegion: true,
            child: Container(
              width: double.infinity,
              color: failed.isEmpty
                  ? scheme.secondaryContainer
                  : scheme.errorContainer,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Text(
                [
                  if (failed.isNotEmpty) _failures(context, failed),
                  if (hidden) pdfL10n(context).compareAllHidden,
                ].join('\n'),
                key: const ValueKey('pdf-compare-message'),
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: failed.isEmpty
                        ? scheme.onSecondaryContainer
                        : scheme.onErrorContainer),
              ),
            ),
          );
        },
      );
}

class _PdfComparisonToolbar extends StatelessWidget {
  const _PdfComparisonToolbar({
    required this.view,
    required this.width,
  });

  final _PdfComparisonViewState view;
  final double width;

  @override
  Widget build(BuildContext context) {
    // how much fits, with larger text too
    final room = width / MediaQuery.textScalerOf(context).scale(1);
    final narrow = room < _kNarrow;
    final l10n = pdfL10n(context);
    final comparison = view._comparison;
    final modes = SegmentedButton<PdfComparisonMode>(
      key: const ValueKey('pdf-compare-mode'),
      showSelectedIcon: false,
      segments: [
        ButtonSegment(
          value: PdfComparisonMode.sideBySide,
          icon: const PdfIcon(Icons.view_column_outlined),
          label: narrow ? null : Text(l10n.compareSideBySide),
          tooltip: narrow ? l10n.compareSideBySide : null,
        ),
        ButtonSegment(
          value: PdfComparisonMode.overlay,
          icon: const PdfIcon(Icons.layers_outlined),
          label: narrow ? null : Text(l10n.compareOverlay),
          tooltip: narrow ? l10n.compareOverlay : null,
        ),
      ],
      selected: {view._mode},
      // lining up has its own way of showing the sheets
      onSelectionChanged: view._aligning ? null : (s) => view._setMode(s.first),
    );
    final stepping = ListenableBuilder(
      listenable: comparison,
      builder: (context, _) {
        final shown = comparison.shownChanges;
        final at = shown.indexOf(comparison.currentChange);
        return Row(mainAxisSize: MainAxisSize.min, children: [
          Flexible(
            child: Semantics(
              liveRegion: true,
              child: Text(
                shown.isEmpty
                    ? !comparison.isComplete
                        ? l10n.compareComparing
                        // the message under the toolbar has it
                        : comparison.isEverythingHidden ||
                                comparison.failedPairs.isNotEmpty
                            ? ''
                            : l10n.compareNoChanges
                    : at < 0
                        ? l10n.compareChangeCount(shown.length)
                        : l10n.compareChangePosition(at + 1, shown.length),
                key: const ValueKey('pdf-compare-position'),
                style: Theme.of(context).textTheme.labelMedium,
                textAlign: TextAlign.end,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            key: const ValueKey('pdf-compare-prev'),
            tooltip: '${l10n.comparePreviousChange} (P)',
            icon: const PdfIcon(Icons.keyboard_arrow_up),
            onPressed: shown.isEmpty ? null : comparison.previousChange,
          ),
          IconButton(
            key: const ValueKey('pdf-compare-next'),
            tooltip: '${l10n.compareNextChange} (N)',
            icon: const PdfIcon(Icons.keyboard_arrow_down),
            onPressed: shown.isEmpty ? null : comparison.nextChange,
          ),
        ]);
      },
    );
    final list = view.widget.showNavigator
        ? IconButton(
            key: const ValueKey('pdf-compare-list'),
            tooltip: l10n.compareChangeList,
            isSelected: view._listShown,
            icon: const PdfIcon(Icons.format_list_bulleted),
            onPressed: view._toggleList,
          )
        : null;
    if (narrow) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Column(children: [
          Row(children: [
            modes,
            const SizedBox(width: 8),
            Expanded(child: stepping),
            if (list != null) list,
            PopupMenuButton<VoidCallback>(
              key: const ValueKey('pdf-compare-more'),
              onSelected: (run) => run(),
              itemBuilder: (context) => [
                PopupMenuItem(
                  key: const ValueKey('pdf-compare-line-up'),
                  value: view._startAligning,
                  // which sheets to line up is not known yet
                  enabled: view._comparison.isPairingSettled,
                  child: ListTile(
                    leading: const PdfIcon(Icons.straighten),
                    title: Text(l10n.compareLineUp),
                  ),
                ),
                PopupMenuItem(
                  key: const ValueKey('pdf-compare-swap'),
                  value: view._swap,
                  child: ListTile(
                    leading: const PdfIcon(Icons.swap_horiz),
                    title: Text(l10n.compareSwap),
                  ),
                ),
              ],
            ),
          ]),
          if (!view._aligning)
            SizedBox(
              height: 48,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [_Legend(view: view)],
              ),
            ),
        ]),
      );
    }
    // everything on one row only where it fits
    final oneRow = room >= 1200;
    // while lining up the colours stand for the two files, not for changes
    final legend = view._aligning
        ? const SizedBox.shrink()
        : SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: _Legend(view: view),
          );
    void lineUp() =>
        view._aligning ? view._cancelAligning() : view._startAligning();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          if (list != null) list,
          const SizedBox(width: 4),
          modes,
          const SizedBox(width: 12),
          if (oneRow) ...[Expanded(child: legend), stepping] else
            Expanded(
              child: Align(
                  alignment: AlignmentDirectional.centerEnd, child: stepping),
            ),
          const SizedBox(width: 4),
          ListenableBuilder(
            listenable: view._comparison,
            builder: (context, _) {
              // which sheets to line up is known once they are paired
              final run = view._comparison.isPairingSettled ? lineUp : null;
              return room >= 900
                  ? TextButton.icon(
                      key: const ValueKey('pdf-compare-line-up'),
                      icon: const PdfIcon(Icons.straighten, size: 20),
                      label: Text(l10n.compareLineUp),
                      onPressed: run,
                    )
                  : IconButton(
                      key: const ValueKey('pdf-compare-line-up'),
                      tooltip: l10n.compareLineUp,
                      isSelected: view._aligning,
                      icon: const PdfIcon(Icons.straighten),
                      onPressed: run,
                    );
            },
          ),
          IconButton(
            key: const ValueKey('pdf-compare-swap'),
            tooltip: l10n.compareSwap,
            icon: const PdfIcon(Icons.swap_horiz),
            onPressed: view._swap,
          ),
        ]),
        if (!oneRow) legend,
      ]),
    );
  }
}

/// What the colours mean. Each entry also shows or hides its kind of work.
class _Legend extends StatelessWidget {
  const _Legend({required this.view});

  final _PdfComparisonViewState view;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: view._comparison,
        builder: (context, _) => Row(mainAxisSize: MainAxisSize.min, children: [
          for (final kind in const [
            PdfDiffChangeKind.inserted,
            PdfDiffChangeKind.deleted,
            PdfDiffChangeKind.replaced,
          ])
            _entry(
              context,
              _changeStyle(context, kind),
              kind.name,
              view._comparison.isKindShown(kind),
              (shown) => view._comparison.setKindShown(kind, shown),
            ),
          if (view._mode == PdfComparisonMode.overlay)
            _entry(
              context,
              _ChangeStyle(const Color(0xFFB0B0B0), Icons.drag_handle,
                  pdfL10n(context).compareUnchanged),
              'unchanged',
              view._showUnchanged,
              view._setShowUnchanged,
            ),
        ]),
      );

  Widget _entry(BuildContext context, _ChangeStyle style, String key,
          bool shown, ValueChanged<bool> onChanged) =>
      Padding(
        padding: const EdgeInsetsDirectional.only(end: 6),
        child: FilterChip(
          key: ValueKey('pdf-compare-show-$key'),
          showCheckmark: false,
          avatar: shown
              ? _ChangeBadge(style: style)
              : const PdfIcon(Icons.visibility_off_outlined, size: 18),
          labelPadding: const EdgeInsets.symmetric(horizontal: 6),
          label: Text(style.name),
          selected: shown,
          onSelected: onChanged,
        ),
      );
}

/// The controls for laying the before sheet on the after sheet by hand.
class _AlignBar extends StatelessWidget {
  const _AlignBar({required this.view});

  final _PdfComparisonViewState view;

  /// Points one press of an arrow moves the sheet.
  static const double step = 0.5;

  @override
  Widget build(BuildContext context) {
    final l10n = pdfL10n(context);
    final scheme = Theme.of(context).colorScheme;
    final picking = view._picking;
    final busy = view._alignBusy;
    final turn = view._picks.length;
    final ltr = Directionality.of(context) == TextDirection.ltr;
    final text = picking
        ? turn.isEven
            ? l10n.comparePickOld(turn ~/ 2 + 1)
            : l10n.comparePickNew(turn ~/ 2 + 1)
        : busy
            ? l10n.compareComparing
            : view._alignMessage ??
                l10n.compareAlignDetail(
                    view._draft.scale * 100, view._draftMove);

    Widget nudge(String key, IconData icon, String tip, double x, double y) =>
        IconButton(
          key: ValueKey('pdf-compare-nudge-$key'),
          tooltip: tip,
          icon: PdfIcon(icon, size: 32),
          onPressed: busy ? null : () => view._nudge(x * step, y * step),
        );

    return Material(
      key: const ValueKey('pdf-compare-align-bar'),
      color: scheme.surfaceContainerHigh,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: SizedBox(
          width: double.infinity,
          child: Wrap(
            spacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 40),
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: Align(
                    widthFactor: 1,
                    heightFactor: 1,
                    child: Semantics(
                      liveRegion: true,
                      child: Text(text,
                          key: const ValueKey('pdf-compare-align-status'),
                          style: Theme.of(context).textTheme.bodyMedium),
                    ),
                  ),
                ),
              ),
              if (picking)
                TextButton(
                  key: const ValueKey('pdf-compare-pick-cancel'),
                  onPressed: view._stopPicking,
                  child: Text(l10n.cancel),
                )
              else ...[
                TextButton.icon(
                  key: const ValueKey('pdf-compare-pick'),
                  icon: const PdfIcon(Icons.my_location, size: 18),
                  label: Text(l10n.comparePickPoints),
                  onPressed: busy ? null : view._startPicking,
                ),
                // the arrows point where the sheet goes, whichever way the
                // interface reads
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    nudge(
                        'left', Icons.arrow_left, l10n.compareMoveLeft, -1, 0),
                    nudge('up', Icons.arrow_drop_up, l10n.insertPagesMoveUp, 0,
                        -1),
                    nudge('down', Icons.arrow_drop_down,
                        l10n.insertPagesMoveDown, 0, 1),
                    nudge('right', Icons.arrow_right, l10n.compareMoveRight, 1,
                        0),
                  ]),
                ),
                TextButton(
                  key: const ValueKey('pdf-compare-align-auto'),
                  onPressed: busy ? null : view._alignAutomatically,
                  child: Text(l10n.compareAlignAutomatic),
                ),
                TextButton(
                  key: const ValueKey('pdf-compare-align-reset'),
                  onPressed: busy || view._draft.isIdentity
                      ? null
                      : () => view._setDraft(PdfPageAlignment.identity),
                  child: Text(l10n.reset),
                ),
                if (view._comparison.pairs.length > 1)
                  FilterChip(
                    key: const ValueKey('pdf-compare-align-all'),
                    label: Text(l10n.compareAlignAllPages),
                    selected: view._alignAllPages,
                    onSelected: view._setAlignAllPages,
                  ),
                TextButton(
                  key: const ValueKey('pdf-compare-align-cancel'),
                  onPressed: view._cancelAligning,
                  child: Text(l10n.cancel),
                ),
                Padding(
                  padding:
                      EdgeInsets.only(left: ltr ? 8 : 0, right: ltr ? 0 : 8),
                  child: FilledButton(
                    key: const ValueKey('pdf-compare-align-done'),
                    onPressed: busy ? null : view._finishAligning,
                    child: Text(l10n.done),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
