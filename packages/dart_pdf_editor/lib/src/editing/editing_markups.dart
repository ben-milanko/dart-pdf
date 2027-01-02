import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' show Bidi;
import 'package:material_ui/material_ui.dart';
import 'package:pdf_document/pdf_document.dart';

import '../design/pdf_icon.dart';
import '../l10n/pdf_l10n.dart';
import '../pdf_viewer.dart';
import '../viewer_intents.dart';
import 'annotation_list.dart';
import 'annotation_presentation.dart';
import 'annotation_preview.dart';
import 'editing_controller.dart';
import 'editing_panel.dart';
import 'editing_preferences.dart';
import 'markup_list_source.dart';

/// Saves a markups list exported as CSV. [csv] is the whole file: UTF-8 with
/// a byte-order mark, one row per markup under a heading row. The host picks
/// the name and place, and says how it went.
typedef PdfMarkupsExportCallback = FutureOr<void> Function(
    BuildContext context, Uint8List csv);

/// Every markup in the document as one table: a register to sort, filter,
/// work through and export.
///
/// It sits beside [PdfAnnotationSidebar] rather than replacing it. The
/// sidebar is for reading a page's annotations and their replies, links and
/// form fields included. This is for working across the whole document:
/// "every open cloud by this reviewer, newest first", then a spreadsheet of
/// it.
///
/// * A heading sorts by its column; choosing it again reverses it.
/// * Type, author, status, page and colour filter; the search looks in every
///   text column and in replies. The count shows how many of the document's
///   markups are left.
/// * Tapping a row opens its markup the way the sidebar does, and selecting
///   a markup on the page brings its row into view. ⌘/Ctrl-click and
///   shift-click select several.
/// * With the table focused, arrows, Page Up/Down, Home and End move a
///   cursor and Enter opens the markup.
/// * A status sets the review state, on every selected markup at once.
///
/// Where there is no room for a table - on a phone, or docked at the side -
/// each markup is a card, with the same filters, sorting and export.
///
/// The order and the hidden columns persist in [PdfEditingPreferences];
/// filters do not outlive the panel, so a document never opens with markups
/// quietly missing.
class PdfMarkupsPanel extends StatefulWidget {
  const PdfMarkupsPanel({
    super.key,
    required this.controller,
    required this.viewerController,
    this.dock = PdfPanelDock.bottom,
    this.resizable = true,
    this.bottomSheet = false,
    this.onClose,
    this.onExport,
    this.shortcuts,
  });

  final PdfEditingController controller;

  /// The viewer to navigate when a row is opened.
  final PdfViewerController viewerController;

  /// Which edge of the viewer the panel docks on.
  final PdfPanelDock dock;

  /// Whether the inner edge can be dragged to resize the panel.
  final bool resizable;

  /// Lays the panel out to fill its parent, for hosting in a bottom sheet.
  final bool bottomSheet;

  /// Closes the docked panel. Null leaves out the close button.
  final VoidCallback? onClose;

  /// Saves an exported CSV file. Null leaves out the export button.
  final PdfMarkupsExportCallback? onExport;

  /// The narrowest panel that shows a table rather than cards.
  static const double tableMinWidth = 600;

  /// The key bindings whose undo, redo and delete also work in the list, as
  /// given to `PdfViewer.shortcuts`. Null for the viewer's own.
  final Map<ShortcutActivator, Intent>? shortcuts;

  @override
  State<PdfMarkupsPanel> createState() => _PdfMarkupsPanelState();
}

class _PdfMarkupsPanelState extends State<PdfMarkupsPanel> {
  late PdfMarkupListSource _source;
  final TextEditingController _search = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final ScrollController _sideScroll = ScrollController();
  final FocusNode _tableFocus = FocusNode(debugLabel: 'Markups list');
  final PdfAnnotationRowSelector _selector = PdfAnnotationRowSelector();

  PdfMarkupFilter _filter = const PdfMarkupFilter();

  /// The rows on show, filtered and sorted, or null when they need working
  /// out again.
  List<PdfMarkup>? _visible;
  _Facets? _facets;
  PdfMarkupSort? _sortedBy;
  Object? _namesFor;

  /// The row the keyboard is on. Kept apart from the selection because a
  /// locked markup can be opened but not selected.
  PdfMarkup? _cursor;
  List<PdfMarkup>? _lastMarkups;
  bool _lastReading = false;
  List<(int, int)> _lastSelection = const [];
  int? _revision;
  PdfMarkupColumn? _lastSortColumn;
  bool? _lastSortAscending;
  Set<PdfMarkupColumn> _lastHiddenColumns = const {};
  double? _lastPanelWidth;
  double? _lastPanelHeight;
  bool _exporting = false;
  double _rowExtent = 34;
  double _headerExtent = 0;

  PdfEditingController get _controller => widget.controller;
  PdfEditingPreferences get _preferences => widget.controller.preferences;

  @override
  void initState() {
    super.initState();
    _attach();
  }

  void _attach() {
    _source = PdfMarkupListSource(_controller)..addListener(_onRows);
    _controller.addListener(_onController);
    _lastMarkups = _source.markups;
    _lastReading = _source.isReading;
    _revision = _controller.revisionId;
    _lastSelection = List.of(_controller.selectedAnnotationSlots);
    final sort = _preferences.markupsSort;
    _lastSortColumn = sort.column;
    _lastSortAscending = sort.ascending;
    _lastHiddenColumns = Set.of(_preferences.hiddenMarkupColumns);
    _lastPanelWidth = _preferences.markupsPanelWidth;
    _lastPanelHeight = _preferences.markupsPanelHeight;
    _visible = null;
    _facets = null;
    if (_lastSelection.isNotEmpty) _revealSelection();
  }

  void _detach(PdfMarkupsPanel from) {
    from.controller.removeListener(_onController);
    _source.dispose();
  }

  @override
  void didUpdateWidget(PdfMarkupsPanel old) {
    super.didUpdateWidget(old);
    if (identical(old.controller, _controller)) return;
    _detach(old);
    _cursor = null;
    _selector.anchor = null;
    _filter = const PdfMarkupFilter();
    _search.clear();
    _attach();
  }

  @override
  void dispose() {
    _detach(widget);
    _search.dispose();
    _scroll.dispose();
    _sideScroll.dispose();
    _tableFocus.dispose();
    super.dispose();
  }

  void _onRows() {
    if (!mounted) return;
    final markupsChanged = !identical(_source.markups, _lastMarkups);
    final readingChanged = _source.isReading != _lastReading;
    if (!markupsChanged && !readingChanged) return;
    setState(() {
      _lastReading = _source.isReading;
      if (markupsChanged) {
        _lastMarkups = _source.markups;
        _visible = null;
        _facets = null;
        final cursor = _cursor;
        if (cursor != null && !_source.isReading) {
          // slots shift under an edit; objects and names do not
          _cursor = _source.markups
              .where((m) =>
                  m.pageIndex == cursor.pageIndex &&
                  ((m.objectNumber != null &&
                          m.objectNumber == cursor.objectNumber) ||
                      (m.name != null && m.name == cursor.name)))
              .firstOrNull;
        }
      }
    });
  }

  void _onController() {
    if (!mounted) return;
    var changed = false;
    if (_controller.revisionId != _revision) {
      _revision = _controller.revisionId;
      _selector.anchor = null;
      changed = true;
    }
    final selection = _controller.selectedAnnotationSlots;
    if (!listEquals(selection, _lastSelection)) {
      _lastSelection = List.of(selection);
      changed = true;
      if (selection.isNotEmpty) _revealSelection();
    }
    final sort = _preferences.markupsSort;
    if (sort.column != _lastSortColumn ||
        sort.ascending != _lastSortAscending) {
      _lastSortColumn = sort.column;
      _lastSortAscending = sort.ascending;
      changed = true;
    }
    final hiddenColumns = _preferences.hiddenMarkupColumns;
    if (!setEquals(hiddenColumns, _lastHiddenColumns)) {
      _lastHiddenColumns = Set.of(hiddenColumns);
      changed = true;
    }
    if (_preferences.markupsPanelWidth != _lastPanelWidth ||
        _preferences.markupsPanelHeight != _lastPanelHeight) {
      _lastPanelWidth = _preferences.markupsPanelWidth;
      _lastPanelHeight = _preferences.markupsPanelHeight;
      changed = true;
    }
    if (changed) setState(() {});
  }

  /// Puts the cursor on the selected markup's row and brings it into view
  /// after the frame that lays the rows out.
  void _revealSelection() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _lastSelection.isEmpty) return;
      final (page, slot) = _lastSelection.last;
      final rows = _visible ?? const <PdfMarkup>[];
      final index = rows.indexWhere((m) => m.covers(page, slot));
      if (index == -1) return;
      setState(() => _cursor = rows[index]);
      _scrollTo(index);
    });
  }

  void _scrollTo(int index) {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    final top = index * _rowExtent;
    final bottom = top + _rowExtent;
    if (top >= position.pixels &&
        bottom <= position.pixels + position.viewportDimension) {
      return;
    }
    final target =
        top < position.pixels ? top : bottom - position.viewportDimension;
    position.jumpTo(target.clamp(
        position.minScrollExtent, math.max(0, position.maxScrollExtent)));
  }

  // --- rows -------------------------------------------------------------

  PdfMarkupNames get _names => PdfMarkupNames(
        type: (type) => pdfMarkupTypeLabel(context, type),
        status: (status) => status == PdfReviewState.none
            ? ''
            : pdfReviewStateLabel(context, status),
        column: (column) => _columnLabel(context, column),
        valueColumn: pdfL10n(context).markupsValue,
        unitColumn: pdfL10n(context).markupsUnit,
      );

  List<PdfMarkup> _rows() {
    final sort = _preferences.markupsSort;
    // the names sort and search in the language on screen
    final language = pdfL10n(context).localeName;
    final sorted = _sortedBy;
    if (_visible == null ||
        sorted?.column != sort.column ||
        sorted?.ascending != sort.ascending ||
        _namesFor != language) {
      _sortedBy = sort;
      _namesFor = language;
      _visible = sort.apply(_filter.apply(_source.markups, names: _names),
          names: _names, labels: _source.pageLabels);
    }
    return _visible!;
  }

  void _setFilter(PdfMarkupFilter filter) => setState(() {
        _filter = filter;
        _visible = null;
        if (_scroll.hasClients) _scroll.jumpTo(0);
      });

  void _clearFilter() {
    _search.clear();
    _setFilter(const PdfMarkupFilter());
  }

  void _sortBy(PdfMarkupColumn column) => setState(() {
        _preferences.markupsSort = _preferences.markupsSort.toggled(column);
        // a new order is asked for to see what comes first
        if (_scroll.hasClients) _scroll.jumpTo(0);
      });

  bool _isSelected(PdfMarkup markup) => markup.slots
      .any((slot) => _controller.isAnnotationSelected(markup.pageIndex, slot));

  void _tap(PdfMarkup markup) {
    _tableFocus.requestFocus();
    setState(() => _cursor = markup);
    _selector.tap(
      (markup.pageIndex, markup.slot),
      controller: _controller,
      viewer: widget.viewerController,
      ordered: () => _rows().map((m) => (m.pageIndex, m.slot)),
      frame: _frame,
    );
  }

  void _open(PdfMarkup markup) => _selector.open(
        (markup.pageIndex, markup.slot),
        controller: _controller,
        viewer: widget.viewerController,
        frame: _frame,
      );

  /// Brings [rect] into view at the zoom in use when it reads well there, so
  /// that working down the list does not lose the drawing around each markup.
  /// Otherwise zooms to it, but no closer than leaves some of that around it.
  void _frame(int page, PdfRect rect) {
    final viewer = widget.viewerController;
    final zoom = viewer.zoom;
    final window = MediaQuery.sizeOf(context);
    final width = rect.width * zoom;
    final height = rect.height * zoom;
    PdfRect grown(double dx, double dy) => PdfRect(
        rect.left - dx, rect.bottom - dy, rect.right + dx, rect.top + dy);
    final readable = zoom >= 0.5 || math.max(width, height) >= 48;
    if (readable && width < window.width / 2 && height < window.height / 3) {
      // clear of the edges, where the toolbar floats
      final margin = 60 / zoom;
      unawaited(viewer.revealRect(page, grown(margin, margin)));
      return;
    }
    unawaited(viewer.showRect(
        page,
        grown(math.max(0, (_leastFramed.width - rect.width) / 2),
            math.max(0, (_leastFramed.height - rect.height) / 2))));
  }

  /// The least of a page, in points, that a jump zooms in on.
  static const _leastFramed = Size(240, 160);

  /// The selected rows on show. A markup the filter hides can still be
  /// selected, but nothing done from the list may reach what it does not
  /// show.
  Iterable<PdfMarkup> get _selectedRows => _rows().where(_isSelected);

  /// What a status set on [markup] goes on: the selected rows when it is one
  /// of them, else itself.
  List<PdfMarkup> _statusTargets(PdfMarkup markup) => [
        for (final target in _isSelected(markup) ? _selectedRows : [markup])
          if (target.canSetStatus) target,
      ];

  void _deleteSelected() {
    final rows = _rows();
    final cursor = _cursor == null ? -1 : rows.indexOf(_cursor!);
    final targets = [
      for (final row in _selectedRows)
        for (final slot in row.slots) (row.pageIndex, slot),
    ];
    if (targets.isEmpty) return;
    _controller.deleteAnnotations(targets);
    final left = _rows();
    if (_cursor != null || cursor == -1 || left.isEmpty) return;
    // carry on from where the deleted row was
    setState(() => _cursor = left[math.min(cursor, left.length - 1)]);
  }

  /// The viewer's undo, redo and delete keys, which do not reach it while the
  /// list has the keyboard.
  KeyEventResult _onPanelKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final focused = FocusManager.instance.primaryFocus?.context;
    // the search field has an undo and a delete of its own
    if (focused == null ||
        focused.findAncestorWidgetOfExactType<EditableText>() != null) {
      return KeyEventResult.ignored;
    }
    final bindings = widget.shortcuts ?? pdfViewerDefaultShortcuts;
    for (final MapEntry(key: keys, value: intent) in bindings.entries) {
      if (!keys.accepts(event, HardwareKeyboard.instance)) continue;
      switch (intent) {
        case PdfUndoIntent():
          _controller.undo();
        case PdfRedoIntent():
          _controller.redo();
        case PdfDeleteSelectionIntent():
          _deleteSelected();
        default:
          continue;
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Sets [status] on [markup], and on the other selected rows when it is
  /// one of them.
  void _setStatus(PdfMarkup markup, PdfReviewState status) {
    _controller.setReviewStates([
      for (final target in _statusTargets(markup))
        if (target.status != status) (target.pageIndex, target.slot),
    ], status);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || !node.hasPrimaryFocus) {
      return KeyEventResult.ignored;
    }
    final keys = HardwareKeyboard.instance;
    if (keys.isControlPressed || keys.isMetaPressed || keys.isAltPressed) {
      return KeyEventResult.ignored;
    }
    final rows = _rows();
    if (rows.isEmpty) return KeyEventResult.ignored;
    final at = _cursor == null ? -1 : rows.indexOf(_cursor!);
    final page = _scroll.hasClients
        ? math.max(1, _scroll.position.viewportDimension ~/ _rowExtent - 1)
        : 10;
    final int next;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowDown:
        next = at + 1;
      case LogicalKeyboardKey.arrowUp:
        next = at == -1 ? 0 : at - 1;
      case LogicalKeyboardKey.pageDown:
        next = at + page;
      case LogicalKeyboardKey.pageUp:
        next = at - page;
      case LogicalKeyboardKey.home:
        next = 0;
      case LogicalKeyboardKey.end:
        next = rows.length - 1;
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter:
        if (at == -1) return KeyEventResult.ignored;
        _open(rows[at]);
        return KeyEventResult.handled;
      default:
        return KeyEventResult.ignored;
    }
    final index = next.clamp(0, rows.length - 1);
    setState(() => _cursor = rows[index]);
    _scrollTo(index);
    return KeyEventResult.handled;
  }

  // --- export -----------------------------------------------------------

  Future<void> _export({required bool all}) async {
    final export = widget.onExport;
    if (export == null || _exporting) return;
    final rows = all
        ? _preferences.markupsSort
            .apply(_source.markups, names: _names, labels: _source.pageLabels)
        : _rows();
    final csv = pdfMarkupsCsv(rows,
        columns: _columns(), names: _names, labels: _source.pageLabels);
    setState(() => _exporting = true);
    try {
      await export(context, csv);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  /// The columns on show, in order. Page labels are only offered when the
  /// document has some; without them they repeat the page number.
  List<PdfMarkupColumn> _columns() => [
        for (final column in _offeredColumns)
          if (!_preferences.hiddenMarkupColumns.contains(column)) column,
      ];

  Iterable<PdfMarkupColumn> get _offeredColumns =>
      PdfMarkupColumn.values.where((column) =>
          column != PdfMarkupColumn.pageLabel || !_source.pageLabels.isEmpty);

  void _toggleColumn(PdfMarkupColumn column) {
    final hidden = {..._preferences.hiddenMarkupColumns};
    if (!hidden.remove(column)) {
      // a table needs at least one column
      if (_columns().length == 1) return;
      hidden.add(column);
    }
    setState(() => _preferences.hiddenMarkupColumns = hidden);
  }

  // --- build ------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final side = widget.dock.isHorizontal;
    return PdfSidebarPanelFrame(
      // a side column and a bottom strip keep a size each
      key: ValueKey(side),
      width: side ? 320 : 280,
      minWidth: side ? 240 : 160,
      maxWidth: side ? 560 : 640,
      persistedWidth: side
          ? _preferences.markupsPanelWidth
          : _preferences.markupsPanelHeight,
      onPersistWidth: (extent) => side
          ? _preferences.markupsPanelWidth = extent
          : _preferences.markupsPanelHeight = extent,
      dock: widget.dock,
      panel: PdfDockablePanel.markups,
      resizable: widget.resizable,
      bottomSheet: widget.bottomSheet,
      gripKey: const ValueKey('pdf-markups-resize-grip'),
      onClose: widget.onClose,
      builder: (context, geometry) => Material(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        child: Focus(
          canRequestFocus: false,
          skipTraversal: true,
          includeSemantics: false,
          onKeyEvent: _onPanelKey,
          child: Padding(
            padding: EdgeInsets.only(
              // the resize grip rides the inner edge
              top: !geometry.bottomSheet && widget.dock == PdfPanelDock.bottom
                  ? PdfSidebarResizeGrip.width - 2
                  : 0,
              bottom: !geometry.bottomSheet && widget.dock == PdfPanelDock.top
                  ? PdfSidebarResizeGrip.width
                  : 0,
              left: geometry.contentStartInset,
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final table =
                    constraints.maxWidth >= PdfMarkupsPanel.tableMinWidth;
                final rows = _rows();
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: EdgeInsets.only(right: geometry.contentEndInset),
                      child: _toolbar(context, geometry, rows,
                          table: table, width: constraints.maxWidth),
                    ),
                    if (_source.isReading)
                      LinearProgressIndicator(
                        minHeight: 2,
                        semanticsLabel: pdfL10n(context).markupsReading,
                      )
                    else
                      const Divider(height: 1),
                    Expanded(
                      child: rows.isEmpty
                          ? _placeholder(context)
                          : table
                              ? _table(
                                  context, geometry, rows, constraints.maxWidth)
                              : _cards(context, geometry, rows),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _placeholder(BuildContext context) {
    final l10n = pdfL10n(context);
    final none = _source.markups.isEmpty;
    final text = none
        ? (_source.isReading ? l10n.markupsReading : l10n.markupsEmpty)
        : l10n.markupsNoMatches;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(text,
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant)),
          if (!none) ...[
            const SizedBox(height: 8),
            TextButton(
              key: const ValueKey('pdf-markups-no-matches-clear'),
              onPressed: _clearFilter,
              child: Text(l10n.sidebarFilterClear),
            ),
          ],
        ]),
      ),
    );
  }

  Widget _toolbar(
    BuildContext context,
    PdfSidebarPanelGeometry geometry,
    List<PdfMarkup> rows, {
    required bool table,
    required double width,
  }) {
    final l10n = pdfL10n(context);
    final total = _source.markups.length;
    final search = PdfPanelSearchField(
      fieldKey: const ValueKey('pdf-markups-search'),
      clearKey: const ValueKey('pdf-markups-search-clear'),
      controller: _search,
      hint: l10n.markupsSearchHint,
      onChanged: () => _setFilter(_filter.copyWith(query: _search.text)),
    );
    final count = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Semantics(
        liveRegion: true,
        child: Text(
          l10n.markupsCount(rows.length, total),
          key: const ValueKey('pdf-markups-count'),
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()]),
        ),
      ),
    );
    final oneRow = width >= 1080 * _scale(context);
    // beside the count rather than at the end of the filters, which scroll
    // out of reach when there are more of them than fit
    final actions = [
      if (oneRow && !_filter.isEmpty)
        TextButton.icon(
          key: const ValueKey('pdf-markups-filter-clear'),
          onPressed: _clearFilter,
          icon: const PdfIcon(Icons.filter_alt_off_outlined, size: 18),
          label: Text(l10n.sidebarFilterClear),
        ),
      count,
      if (!oneRow && !_filter.isEmpty)
        IconButton(
          key: const ValueKey('pdf-markups-filter-clear'),
          tooltip: l10n.sidebarFilterClear,
          visualDensity: VisualDensity.compact,
          onPressed: _clearFilter,
          icon: const PdfIcon(Icons.filter_alt_off_outlined, size: 20),
        ),
      if (table) _columnsButton(context),
      if (widget.onExport != null) _exportButton(context, rows),
      if (geometry.moveHandle(key: const ValueKey('pdf-markups-panel-move'))
          case final handle?)
        Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4), child: handle),
      if (geometry.closeButton(key: const ValueKey('pdf-markups-panel-close'))
          case final close?)
        close,
    ];
    final filters = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(children: [
        if (!table) _sortButton(context),
        ..._filterButtons(context),
      ]),
    );
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(12, 4, 4, 4),
      child: oneRow
          ? Row(children: [
              SizedBox(width: 240, child: search),
              const SizedBox(width: 8),
              Expanded(child: filters),
              ...actions,
            ])
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [Expanded(child: search), ...actions]),
              const SizedBox(height: 4),
              filters,
            ]),
    );
  }

  List<Widget> _filterButtons(BuildContext context) {
    final l10n = pdfL10n(context);
    final facets = _facets ??= _Facets(_source.markups);
    List<_FilterOption> options<T>(
      Map<T, int> present,
      Set<T> chosen,
      String Function(T) label,
      void Function(Set<T>) apply, {
      Widget Function(T)? leading,
      int Function(T, T)? order,
    }) {
      // a chosen value whose last markup has gone stays listed, so that it
      // can still be turned off
      final values = {...present.keys, ...chosen}.toList()
        ..sort(order ??
            (a, b) {
              if (a == null || b == null) {
                return a == b ? 0 : (a == null ? 1 : -1);
              }
              return label(a).toLowerCase().compareTo(label(b).toLowerCase());
            });
      return [
        for (final value in values)
          _FilterOption(
            id: '$value',
            label: label(value),
            count: present[value] ?? 0,
            leading: leading?.call(value),
            selected: chosen.contains(value),
            toggle: () => apply(chosen.contains(value)
                ? ({...chosen}..remove(value))
                : {...chosen, value}),
          ),
      ];
    }

    return [
      _FilterButton(
        id: 'type',
        label: l10n.sidebarFilterType,
        options: () => options(
          facets.types,
          _filter.types,
          (type) => pdfMarkupTypeLabel(context, type),
          (types) => _setFilter(_filter.copyWith(types: types)),
          leading: (type) => PdfIcon(pdfMarkupTypeIcon(type), size: 18),
        ),
        chosen: [
          for (final type in _filter.types) pdfMarkupTypeLabel(context, type),
        ],
      ),
      _FilterButton(
        id: 'author',
        label: l10n.sidebarFilterAuthor,
        options: () => options(
          facets.authors,
          _filter.authors,
          (author) => author ?? l10n.none,
          (authors) => _setFilter(_filter.copyWith(authors: authors)),
        ),
        chosen: [for (final author in _filter.authors) author ?? l10n.none],
      ),
      _FilterButton(
        id: 'status',
        label: l10n.markupsStatus,
        options: () => options(
          facets.statuses,
          _filter.statuses,
          (status) => pdfReviewStateLabel(context, status),
          (statuses) => _setFilter(_filter.copyWith(statuses: statuses)),
          order: (a, b) => a.index.compareTo(b.index),
        ),
        chosen: [
          for (final status in _filter.statuses)
            pdfReviewStateLabel(context, status),
        ],
      ),
      _FilterButton(
        id: 'page',
        label: l10n.propPageLabel,
        options: () {
          final current = widget.viewerController.currentPage;
          return [
            _FilterOption(
              id: 'current',
              label: l10n.markupsCurrentPage,
              count: facets.pages[current] ?? 0,
              selected: setEquals(_filter.pages, {current}),
              toggle: () => _setFilter(_filter.copyWith(
                  pages: setEquals(_filter.pages, {current})
                      ? const {}
                      : {current})),
            ),
            ...options(
              facets.pages,
              _filter.pages,
              _pageName,
              (pages) => _setFilter(_filter.copyWith(pages: pages)),
              order: (a, b) => a.compareTo(b),
            ),
          ];
        },
        chosen: [for (final page in _filter.pages) '${page + 1}'],
      ),
      _FilterButton(
        id: 'color',
        label: l10n.propColor,
        options: () => options(
          facets.colors,
          _filter.colors,
          (color) => color == null ? l10n.none : pdfMarkupColorCode(color),
          (colors) => _setFilter(_filter.copyWith(colors: colors)),
          leading: (color) => _Swatch(color),
        ),
        chosen: [
          for (final color in _filter.colors)
            color == null ? l10n.none : pdfMarkupColorCode(color),
        ],
      ),
    ];
  }

  String _pageName(int page) {
    final name = pdfL10n(context).sidebarPageHeader(page + 1);
    final label = _source.pageLabels.labelFor(page);
    return label == '${page + 1}' ? name : '$name ($label)';
  }

  Widget _sortButton(BuildContext context) {
    final sort = _preferences.markupsSort;
    final l10n = pdfL10n(context);
    return _MenuButton(
      buttonKey: const ValueKey('pdf-markups-sort'),
      menuChildren: () => [
        for (final column in _offeredColumns)
          MenuItemButton(
            key: ValueKey('pdf-markups-sort-${column.name}'),
            closeOnActivate: false,
            leadingIcon: SizedBox(
              width: 20,
              child: column == sort.column ? _sortArrow(sort) : null,
            ),
            onPressed: () => _sortBy(column),
            child: Text(_columnLabel(context, column)),
          ),
      ],
      builder: (context, key, open) => TextButton.icon(
        key: key,
        onPressed: open,
        icon: PdfIcon(
            sort.ascending ? Icons.arrow_upward : Icons.arrow_downward,
            size: 18),
        label: Text('${l10n.markupsSort}: '
            '${_columnLabel(context, sort.column)}'),
      ),
    );
  }

  Widget _sortArrow(PdfMarkupSort sort) => PdfIcon(
        sort.ascending ? Icons.arrow_upward : Icons.arrow_downward,
        size: 16,
        color: Theme.of(context).colorScheme.primary,
        semanticLabel: sort.ascending
            ? pdfL10n(context).markupsSortAscending
            : pdfL10n(context).markupsSortDescending,
      );

  Widget _columnsButton(BuildContext context) => _MenuButton(
        buttonKey: const ValueKey('pdf-markups-columns'),
        menuChildren: () => [
          for (final column in _offeredColumns)
            CheckboxMenuButton(
              key: ValueKey('pdf-markups-column-${column.name}'),
              value: !_preferences.hiddenMarkupColumns.contains(column),
              closeOnActivate: false,
              onChanged: (_) => _toggleColumn(column),
              child: Text(_columnLabel(context, column)),
            ),
        ],
        builder: (context, key, open) => IconButton(
          key: key,
          tooltip: pdfL10n(context).tableColumns,
          visualDensity: VisualDensity.compact,
          icon: const PdfIcon(Icons.view_column_outlined, size: 20),
          onPressed: open,
        ),
      );

  Widget _exportButton(BuildContext context, List<PdfMarkup> rows) {
    final l10n = pdfL10n(context);
    final ready = !_exporting && !_source.isReading;
    Widget button(Key? key, VoidCallback? onPressed) => IconButton(
          key: key,
          tooltip: l10n.markupsExport,
          visualDensity: VisualDensity.compact,
          icon: const PdfIcon(Icons.file_download_outlined, size: 20),
          onPressed: ready ? onPressed : null,
        );
    const key = ValueKey('pdf-markups-export');
    if (_filter.isEmpty) {
      return button(key, rows.isEmpty ? null : () => _export(all: true));
    }
    // filtered: say which markups go in, rather than leave some out quietly
    return _MenuButton(
      buttonKey: key,
      menuChildren: () => [
        MenuItemButton(
          key: const ValueKey('pdf-markups-export-shown'),
          onPressed: rows.isEmpty ? null : () => _export(all: false),
          child: Text(l10n.markupsExportShown(rows.length)),
        ),
        MenuItemButton(
          key: const ValueKey('pdf-markups-export-all'),
          onPressed: _source.markups.isEmpty ? null : () => _export(all: true),
          child: Text(l10n.markupsExportAll(_source.markups.length)),
        ),
      ],
      builder: (context, key, open) => button(key, open),
    );
  }

  // --- table ------------------------------------------------------------

  static double _scale(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(14) / 14;

  static bool get _touch => !pdfPanelControlsRevealOnHover();

  Widget _table(BuildContext context, PdfSidebarPanelGeometry geometry,
      List<PdfMarkup> rows, double width) {
    final scale = _scale(context);
    _rowExtent = math.max(_touch ? 48 : 32, 20 * scale + 12);
    _headerExtent = math.max(_touch ? 48 : 32, 20 * scale + 12);
    final columns = _columns();
    final widths = {
      for (final column in columns) column: _columnWidth(column) * scale,
    };
    final fixed = widths.values.fold<double>(0, (sum, w) => sum + w);
    final room = width - geometry.scrollbarClearance;
    // comments take whatever is left over; without them the last column does
    if (fixed < room) {
      final grows = columns.contains(PdfMarkupColumn.comment)
          ? PdfMarkupColumn.comment
          : columns.last;
      widths[grows] = widths[grows]! + room - fixed;
    }
    final tableWidth = math.max(fixed, room);
    final scheme = Theme.of(context).colorScheme;
    return geometry.withScrollbar(
      scroll: _scroll,
      thumbKey: const ValueKey('pdf-markups-scrollbar'),
      child: Padding(
        padding: EdgeInsets.only(right: geometry.scrollbarClearance),
        child: Scrollbar(
          controller: _sideScroll,
          thumbVisibility: tableWidth > room,
          child: SingleChildScrollView(
            controller: _sideScroll,
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: tableWidth,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: _headerExtent,
                    // a Material, so the headings' hover and press show
                    child: Material(
                      color: scheme.surfaceContainerHigh,
                      shape: Border(
                          bottom: BorderSide(color: scheme.outlineVariant)),
                      child: Row(children: [
                        for (final column in columns)
                          SizedBox(
                            width: widths[column],
                            child: _heading(context, column),
                          ),
                      ]),
                    ),
                  ),
                  Expanded(
                    child: _list(
                      padding: tableWidth > room
                          ? const EdgeInsets.only(bottom: 10)
                          : EdgeInsets.zero,
                      rows,
                      (context, markup) => _row(context, markup, widths),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The rows, as the one focus stop the arrow keys work in.
  Widget _list(List<PdfMarkup> rows,
          Widget Function(BuildContext, PdfMarkup) builder,
          {required EdgeInsets padding}) =>
      Focus(
        focusNode: _tableFocus,
        onKeyEvent: _onKey,
        onFocusChange: (_) => setState(() {
          // tabbed into: show where the arrow keys start from
          if (_tableFocus.hasPrimaryFocus && _cursor == null) {
            _cursor = _selectedRows.firstOrNull ?? _rows().firstOrNull;
          }
        }),
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: ListView.builder(
            key: const ValueKey('pdf-markups-list'),
            controller: _scroll,
            padding: padding,
            itemExtent: _rowExtent,
            itemCount: rows.length,
            itemBuilder: (context, i) => builder(context, rows[i]),
          ),
        ),
      );

  Widget _heading(BuildContext context, PdfMarkupColumn column) {
    final sort = _preferences.markupsSort;
    final sorted = sort.column == column;
    final scheme = Theme.of(context).colorScheme;
    final label = _columnLabel(context, column);
    return Tooltip(
      message: label,
      // above, clear of the first rows
      preferBelow: false,
      waitDuration: const Duration(milliseconds: 700),
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        child: InkWell(
          key: ValueKey('pdf-markups-heading-${column.name}'),
          onTap: () => _sortBy(column),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              mainAxisAlignment: _alignsEnd(column)
                  ? MainAxisAlignment.end
                  : MainAxisAlignment.start,
              children: [
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: sorted ? scheme.primary : null),
                  ),
                ),
                if (sorted) ...[const SizedBox(width: 2), _sortArrow(sort)],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _row(BuildContext context, PdfMarkup markup,
      Map<PdfMarkupColumn, double> widths) {
    return _RowFrame(
      key: ValueKey('pdf-markups-row-${markup.pageIndex}-${markup.slot}'),
      selected: _isSelected(markup),
      cursor: _tableFocus.hasFocus && identical(markup, _cursor),
      onTap: () => _tap(markup),
      child: Row(children: [
        for (final MapEntry(key: column, value: width) in widths.entries)
          SizedBox(
            width: width,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Align(
                alignment: _alignsEnd(column)
                    ? AlignmentDirectional.centerEnd
                    : AlignmentDirectional.centerStart,
                child: _cell(context, markup, column),
              ),
            ),
          ),
      ]),
    );
  }

  Widget? _cell(
      BuildContext context, PdfMarkup markup, PdfMarkupColumn column) {
    final style = Theme.of(context).textTheme.bodySmall;
    Widget text(String value) => Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textDirection: _directionOf(value, context),
          style: style,
        );
    // dates, sizes and colour codes read left to right everywhere
    Widget code(String value) => Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textDirection: TextDirection.ltr,
          style: style
              ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
        );
    return switch (column) {
      PdfMarkupColumn.type => Row(children: [
          PdfIcon(pdfMarkupTypeIcon(markup.type),
              size: 16, color: Theme.of(context).colorScheme.onSurfaceVariant),
          const SizedBox(width: 6),
          Expanded(child: text(pdfMarkupTypeLabel(context, markup.type))),
        ]),
      PdfMarkupColumn.subject => text(markup.subject ?? ''),
      PdfMarkupColumn.page => text('${markup.pageIndex + 1}'),
      PdfMarkupColumn.pageLabel =>
        text(_source.pageLabels.labelFor(markup.pageIndex)),
      PdfMarkupColumn.comment =>
        markup.comment.isEmpty ? null : _Comment(markup.comment, style: style),
      PdfMarkupColumn.author => text(markup.author ?? ''),
      PdfMarkupColumn.status => _status(context, markup),
      PdfMarkupColumn.measurement => code(markup.measurement?.text ?? ''),
      PdfMarkupColumn.color => markup.color == null
          ? null
          : Row(children: [
              _Swatch(markup.color),
              const SizedBox(width: 6),
              Expanded(
                child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: code(pdfMarkupColorCode(markup.color!))),
              ),
            ]),
      PdfMarkupColumn.replies =>
        text(markup.replyCount == 0 ? '' : '${markup.replyCount}'),
      PdfMarkupColumn.locked => markup.isLocked
          ? PdfIcon(Icons.lock_outline,
              size: 16, semanticLabel: pdfL10n(context).markupsLocked)
          : null,
      PdfMarkupColumn.created => code(pdfPanelTimestamp(markup.created)),
      PdfMarkupColumn.modified => code(pdfPanelTimestamp(markup.modified)),
    };
  }

  static const _statuses = [
    PdfReviewState.accepted,
    PdfReviewState.rejected,
    PdfReviewState.cancelled,
    PdfReviewState.completed,
    PdfReviewState.none,
  ];

  Widget _status(BuildContext context, PdfMarkup markup) {
    final pill = Flexible(child: PdfReviewStatePill(state: markup.status));
    if (!markup.canSetStatus) return Row(children: [pill]);
    return _MenuButton(
      buttonKey:
          ValueKey('pdf-markups-status-${markup.pageIndex}-${markup.slot}'),
      menuChildren: () => [
        if (_statusTargets(markup).length case final count when count > 1)
          Padding(
            key: const ValueKey('pdf-markups-set-count'),
            padding: const EdgeInsetsDirectional.symmetric(
                horizontal: 12, vertical: 8),
            child: Text(pdfL10n(context).tbSelectionCount(count),
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ),
        for (final status in _statuses)
          MenuItemButton(
            key: ValueKey('pdf-markups-set-${status.name}'),
            leadingIcon: SizedBox(
              width: 20,
              child: status == markup.status
                  ? const PdfIcon(Icons.check, size: 18)
                  : null,
            ),
            onPressed: () => _setStatus(markup, status),
            child: Text(pdfReviewStateLabel(context, status)),
          ),
      ],
      builder: (context, key, open) => Tooltip(
        message: pdfL10n(context).markupsSetStatus,
        child: InkWell(
          key: key,
          // one tab stop per table: only the cursor's row takes focus
          canRequestFocus: identical(markup, _cursor),
          borderRadius: BorderRadius.circular(10),
          onTap: open,
          child: SizedBox(
            height: math.min(_rowExtent, 48),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              pill,
              PdfIcon(Icons.arrow_drop_down,
                  size: 18,
                  color: Theme.of(context).colorScheme.onSurfaceVariant),
            ]),
          ),
        ),
      ),
    );
  }

  // --- cards ------------------------------------------------------------

  Widget _cards(BuildContext context, PdfSidebarPanelGeometry geometry,
      List<PdfMarkup> rows) {
    final scale = _scale(context);
    _rowExtent = 24 + 68 * scale + 8;
    return geometry.withScrollbar(
      scroll: _scroll,
      thumbKey: const ValueKey('pdf-markups-scrollbar'),
      child: Padding(
        padding: EdgeInsets.only(right: geometry.scrollbarClearance),
        child: _list(rows, _card, padding: EdgeInsets.zero),
      ),
    );
  }

  Widget _card(BuildContext context, PdfMarkup markup) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final annotation = _controller.annotationAt(markup.pageIndex, markup.slot);
    final icon = pdfMarkupTypeIcon(markup.type);
    final time = pdfPanelTimestamp(markup.modified ?? markup.created);
    Widget line(String text, TextStyle? style, {int maxLines = 1}) => Text(text,
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
        textDirection: _directionOf(text, context),
        style: style);
    return _RowFrame(
      key: ValueKey('pdf-markups-row-${markup.pageIndex}-${markup.slot}'),
      selected: _isSelected(markup),
      cursor: _tableFocus.hasFocus && identical(markup, _cursor),
      onTap: () => _tap(markup),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 0, 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (annotation == null)
            SizedBox(width: 48, child: PdfIcon(icon))
          else
            PdfAnnotationAppearancePreview(
              page: _controller.pageAt(markup.pageIndex),
              annotation: annotation,
              icon: icon,
            ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(children: [
                  Expanded(
                    child: line(
                        [
                          pdfMarkupTypeLabel(context, markup.type),
                          if (markup.subject case final subject?) subject,
                        ].join(' · '),
                        theme.textTheme.titleSmall),
                  ),
                  const SizedBox(width: 8),
                  if (markup.isLocked)
                    PdfIcon(Icons.lock_outline,
                        size: 14,
                        color: theme.colorScheme.onSurfaceVariant,
                        semanticLabel: pdfL10n(context).markupsLocked),
                  if (markup.replyCount > 0) ...[
                    const SizedBox(width: 4),
                    PdfIcon(Icons.reply,
                        size: 14,
                        color: theme.colorScheme.onSurfaceVariant,
                        semanticLabel: pdfL10n(context).markupsReplies),
                    Text('${markup.replyCount}', style: muted),
                  ],
                  const SizedBox(width: 8),
                  Text(
                      _source.pageLabels.isEmpty
                          ? pdfL10n(context)
                              .sidebarPageHeader(markup.pageIndex + 1)
                          : _source.pageLabels.labelFor(markup.pageIndex),
                      style: muted),
                ]),
                // what it says, or what it measures when it says no more
                line(
                    [
                      if (markup.measurement case final measured?
                          when measured.text != markup.comment)
                        measured.text,
                      if (markup.comment.isNotEmpty)
                        markup.comment.replaceAll('\n', ' '),
                    ].join(' · '),
                    theme.textTheme.bodySmall),
                line(
                    [
                      if (markup.author case final author?) author,
                      if (time.isNotEmpty) time,
                    ].join(' · '),
                    muted),
              ],
            ),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 40, maxWidth: 112),
            child: Align(
              widthFactor: 1,
              child: _status(context, markup),
            ),
          ),
        ]),
      ),
    );
  }
}

/// The markups in a document counted by each value they can be filtered on.
class _Facets {
  _Facets(List<PdfMarkup> markups) {
    void add<T>(Map<T, int> to, T value) => to[value] = (to[value] ?? 0) + 1;
    for (final markup in markups) {
      add(types, markup.type);
      add(authors, markup.author);
      add(statuses, markup.status);
      add(pages, markup.pageIndex);
      add(colors, markup.color);
    }
  }

  final Map<String, int> types = {};
  final Map<String?, int> authors = {};
  final Map<PdfReviewState, int> statuses = {};
  final Map<int, int> pages = {};
  final Map<int?, int> colors = {};
}

String _columnLabel(BuildContext context, PdfMarkupColumn column) {
  final l = pdfL10n(context);
  return switch (column) {
    PdfMarkupColumn.type => l.sidebarFilterType,
    PdfMarkupColumn.subject => l.markupsSubject,
    PdfMarkupColumn.page => l.propPageLabel,
    PdfMarkupColumn.pageLabel => l.markupsPageLabel,
    PdfMarkupColumn.comment => l.markupsComment,
    PdfMarkupColumn.author => l.sidebarFilterAuthor,
    PdfMarkupColumn.status => l.markupsStatus,
    PdfMarkupColumn.measurement => l.markupsMeasurement,
    PdfMarkupColumn.color => l.propColor,
    PdfMarkupColumn.replies => l.markupsReplies,
    PdfMarkupColumn.locked => l.markupsLocked,
    PdfMarkupColumn.created => l.markupsCreated,
    PdfMarkupColumn.modified => l.markupsModified,
  };
}

/// A column's width at the standard text size.
double _columnWidth(PdfMarkupColumn column) => switch (column) {
      PdfMarkupColumn.type => 140,
      PdfMarkupColumn.subject => 116,
      PdfMarkupColumn.page => 78,
      PdfMarkupColumn.pageLabel => 92,
      PdfMarkupColumn.comment => 180,
      PdfMarkupColumn.author => 112,
      PdfMarkupColumn.status => 116,
      PdfMarkupColumn.measurement => 116,
      PdfMarkupColumn.color => 96,
      PdfMarkupColumn.replies => 78,
      PdfMarkupColumn.locked => 78,
      PdfMarkupColumn.created || PdfMarkupColumn.modified => 128,
    };

/// The way [text] itself reads, which need not be the way the app does: a
/// Hebrew comment in an English list, or the reverse.
TextDirection _directionOf(String text, BuildContext context) =>
    Bidi.hasAnyRtl(text)
        ? (Bidi.detectRtlDirectionality(text)
            ? TextDirection.rtl
            : TextDirection.ltr)
        : Bidi.hasAnyLtr(text)
            ? TextDirection.ltr
            : Directionality.of(context);

/// Numbers line up on their last digit.
bool _alignsEnd(PdfMarkupColumn column) =>
    column == PdfMarkupColumn.page ||
    column == PdfMarkupColumn.measurement ||
    column == PdfMarkupColumn.replies;

/// A comment on one line, with the whole of it on hover when that line leaves
/// something out.
class _Comment extends StatelessWidget {
  const _Comment(this.comment, {required this.style});

  final String comment;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final line = comment.replaceAll('\n', ' ');
          final text = Text(line,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textDirection: _directionOf(line, context),
              style: style);
          final painter = TextPainter(
            text: TextSpan(
                text: line,
                style: DefaultTextStyle.of(context).style.merge(style)),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
            maxLines: 1,
          )..layout(maxWidth: constraints.maxWidth);
          final whole = !painter.didExceedMaxLines;
          painter.dispose();
          if (whole) return text;
          return Tooltip(
            message: comment,
            constraints: const BoxConstraints(maxWidth: 420),
            waitDuration: const Duration(milliseconds: 500),
            excludeFromSemantics: true,
            child: text,
          );
        },
      );
}

/// One row or card: its press, selection fill, keyboard cursor and rule.
class _RowFrame extends StatelessWidget {
  const _RowFrame({
    super.key,
    required this.selected,
    required this.cursor,
    required this.onTap,
    required this.child,
  });

  final bool selected;
  final bool cursor;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? scheme.secondaryContainer : Colors.transparent,
        child: InkWell(
          canRequestFocus: false,
          onTap: onTap,
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: cursor
                  ? Border.all(color: scheme.primary, width: 2)
                  : Border(
                      bottom: BorderSide(
                          color: scheme.outlineVariant.withValues(alpha: 0.5))),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// A markup's colour, ringed so that white and yellow still show.
class _Swatch extends StatelessWidget {
  const _Swatch(this.color);

  final int? color;

  @override
  Widget build(BuildContext context) {
    final color = this.color;
    return Container(
      width: 14,
      height: 14,
      decoration: BoxDecoration(
        color: color == null ? null : Color(0xFF000000 | color),
        shape: BoxShape.circle,
        border: Border.all(color: Theme.of(context).colorScheme.outline),
      ),
    );
  }
}

/// A menu whose entries are built only while it is open.
class _MenuButton extends StatefulWidget {
  const _MenuButton({
    required this.buttonKey,
    required this.menuChildren,
    required this.builder,
  });

  final Key buttonKey;
  final List<Widget> Function() menuChildren;

  /// Builds the button, keyed [buttonKey], that opens the menu.
  final Widget Function(BuildContext context, Key key, VoidCallback open)
      builder;

  @override
  State<_MenuButton> createState() => _MenuButtonState();
}

class _MenuButtonState extends State<_MenuButton> {
  bool _open = false;

  /// Holds the keyboard while the menu is open, so that Escape closes it and
  /// the arrows walk into it after a click too, then gives it back.
  final FocusNode _focus = FocusNode(skipTraversal: true);
  final FocusNode _items = FocusNode(skipTraversal: true);
  final MenuController _menu = MenuController();
  FocusNode? _before;

  @override
  void dispose() {
    _focus.dispose();
    _items.dispose();
    super.dispose();
  }

  void _opened() {
    _before = FocusManager.instance.primaryFocus;
    _focus.requestFocus();
    setState(() => _open = true);
  }

  void _closed() {
    if (!mounted) return;
    if (_focus.hasPrimaryFocus || _items.hasFocus) _before?.requestFocus();
    setState(() => _open = false);
  }

  /// Works the open menu, wherever in it the keyboard is. Handled here, not
  /// left to bubble: the button may sit in a table that wants the same keys.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (!_menu.isOpen || event is KeyUpEvent) return KeyEventResult.ignored;
    final choices = [
      for (final item in _items.descendants)
        if (item.canRequestFocus && !item.skipTraversal && item.context != null)
          item,
    ];
    final at = choices.indexWhere((item) => item.hasPrimaryFocus);
    final int next;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.escape:
        _menu.close();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowDown:
        next = at + 1;
      case LogicalKeyboardKey.arrowUp:
        next = at == -1 ? choices.length - 1 : at - 1;
      case LogicalKeyboardKey.enter ||
            LogicalKeyboardKey.numpadEnter ||
            LogicalKeyboardKey.space:
        // on an item it chooses it
        return at == -1 ? KeyEventResult.handled : KeyEventResult.ignored;
      case LogicalKeyboardKey.delete || LogicalKeyboardKey.backspace:
        return KeyEventResult.handled;
      default:
        return KeyEventResult.ignored;
    }
    if (next < 0 || next >= choices.length) return KeyEventResult.handled;
    choices[next].requestFocus();
    unawaited(Scrollable.ensureVisible(choices[next].context!,
        alignmentPolicy: next > at
            ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
            : ScrollPositionAlignmentPolicy.keepVisibleAtStart));
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => MenuAnchor(
        controller: _menu,
        onOpen: _opened,
        onClose: _closed,
        menuChildren: [
          if (_open)
            Focus(
              focusNode: _items,
              canRequestFocus: false,
              includeSemantics: false,
              onKeyEvent: _onKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: widget.menuChildren(),
              ),
            ),
        ],
        builder: (context, menu, _) => Focus(
          focusNode: _focus,
          includeSemantics: false,
          onKeyEvent: _onKey,
          child: widget.builder(
            context,
            widget.buttonKey,
            () => menu.isOpen ? menu.close() : menu.open(),
          ),
        ),
      );
}

class _FilterOption {
  const _FilterOption({
    required this.id,
    required this.label,
    required this.count,
    required this.selected,
    required this.toggle,
    this.leading,
  });

  final String id;
  final String label;

  /// How many markups in the document have this value.
  final int count;
  final bool selected;
  final VoidCallback toggle;
  final Widget? leading;
}

/// One filter: a button that says what it is set to, over a menu of values
/// that stays open while several are picked.
class _FilterButton extends StatelessWidget {
  const _FilterButton({
    required this.id,
    required this.label,
    required this.options,
    required this.chosen,
  });

  final String id;
  final String label;
  final List<_FilterOption> Function() options;

  /// The names of the values it is set to.
  final List<String> chosen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final active = chosen.isNotEmpty;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 4),
      child: _MenuButton(
        buttonKey: ValueKey('pdf-markups-filter-$id'),
        menuChildren: () => [_menu(context, options())],
        builder: (context, key, open) => TextButton(
          key: key,
          onPressed: open,
          style: TextButton.styleFrom(
            padding: const EdgeInsetsDirectional.only(start: 10, end: 4),
            minimumSize: const Size(0, 36),
            backgroundColor: active ? scheme.secondaryContainer : null,
            foregroundColor:
                active ? scheme.onSecondaryContainer : scheme.onSurfaceVariant,
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 180),
              child: Text(
                switch (chosen) {
                  [] => label,
                  [final only] => '$label: $only',
                  _ => '$label (${chosen.length})',
                },
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const PdfIcon(Icons.arrow_drop_down, size: 18),
          ]),
        ),
      ),
    );
  }

  /// The values in a list of its own, so that a drawing set with a thousand
  /// marked-up pages opens as fast as a small one.
  Widget _menu(BuildContext context, List<_FilterOption> options) {
    final extent = math.max(pdfPanelControlsRevealOnHover() ? 36.0 : 48.0,
        MediaQuery.textScalerOf(context).scale(20) + 14);
    return SizedBox(
      width: 280,
      // half a row over, so that a list that goes on looks like it
      height: math.min(options.length * extent, 8.5 * extent),
      child: ListView.builder(
        primary: false,
        padding: EdgeInsets.zero,
        itemExtent: extent,
        itemCount: options.length,
        itemBuilder: (context, i) {
          final option = options[i];
          return CheckboxMenuButton(
            key: ValueKey('pdf-markups-filter-$id-${option.id}'),
            value: option.selected,
            closeOnActivate: false,
            onChanged: (_) => option.toggle(),
            trailingIcon: Text('${option.count}',
                style: Theme.of(context).textTheme.bodySmall),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (option.leading case final leading?) ...[
                leading,
                const SizedBox(width: 8),
              ],
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 150),
                child: Text(option.label,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ]),
          );
        },
      ),
    );
  }
}
