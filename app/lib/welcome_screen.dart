import 'dart:async';

import 'package:dart_pdf_editor/dart_pdf_editor.dart'
    show PdfIcon, pdfFloatingToastMargin, pdfSearchFieldBorderRadius;
import 'package:dart_pdf_tabs/dart_pdf_tabs.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'devtools.dart';
import 'file_io.dart';
import 'l10n/app_l10n.dart';
import 'recent_thumbnails.dart';
import 'recents.dart';

/// How the recent-documents section is laid out.
enum RecentsView {
  /// A vertical list of rows with a small leading thumbnail.
  list,

  /// A reflowing grid of large thumbnail tiles.
  grid,
}

/// Body width at or above which the grid is the default recents layout. Below
/// it (phones / narrow windows) the list is the default. Mirrors the editor's
/// own mobile breakpoint so the two agree on what "narrow" means.
const double _gridDefaultBreakpoint = 700;

/// The start panel's width cap, independent of the recents column's.
const double _startPanelMaxWidth = 560;

/// Body height below which the hero goes compact when there are recents.
const double _compactHeroHeight = 760;

/// The landing surface shown when no document is open: a hero with the open
/// action and, below it, the most-recent documents.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({
    super.key,
    required this.recents,
    required this.onOpen,
    required this.onOpenRecent,
    this.onOpenRecentInNewWindow,
    this.onNewDocument,
    this.thumbnails,
    this.excludedIds = const {},
    this.showHero = true,
    this.autofocusSearch = false,
  });

  final RecentsStore recents;
  final VoidCallback onOpen;
  final void Function(RecentFile entry) onOpenRecent;

  /// Opens a recent entry in a second native window, offered by the entry's
  /// context menu. Null (single-window hosts, web/mobile) hides that item.
  final void Function(RecentFile entry)? onOpenRecentInNewWindow;

  /// Creates a blank document, offered beside the open action. Null hides it.
  final VoidCallback? onNewDocument;

  /// Recent entries already open in document tabs are omitted when this set
  /// is provided by the full recent-files browser.
  final Set<String> excludedIds;

  /// Whether to show the DartPDF logo and primary open button above recents.
  /// The dedicated recent-files route hides this welcome-only chrome.
  final bool showHero;

  /// Focuses the recent search when opening the dedicated browser route.
  final bool autofocusSearch;

  /// Renders the first-page thumbnail shown beside each recent entry. When
  /// null (or an entry has no readable source), the list shows a generic
  /// document icon instead.
  final RecentThumbnailCache? thumbnails;

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

/// Full list/grid recent-files browser opened from the Open Recent submenu.
///
/// It shares the same search and layouts as [WelcomeScreen], so both entry
/// points behave consistently.
class RecentFilesScreen extends StatelessWidget {
  const RecentFilesScreen({
    super.key,
    required this.recents,
    required this.onOpenRecent,
    this.onOpenRecentInNewWindow,
    this.thumbnails,
    this.excludedIds = const {},
  });

  final RecentsStore recents;
  final void Function(RecentFile entry) onOpenRecent;
  final void Function(RecentFile entry)? onOpenRecentInNewWindow;
  final RecentThumbnailCache? thumbnails;
  final Set<String> excludedIds;

  @override
  Widget build(BuildContext context) {
    final l10n = appL10n(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.settingsRecentFiles),
        actions: [
          ListenableBuilder(
            listenable: recents,
            builder: (context, _) => IconButton(
              key: const ValueKey('recent-files-clear'),
              tooltip: l10n.editorClearRecentFiles,
              onPressed: recents.isEmpty ? null : recents.clear,
              icon: const PdfIcon(Icons.clear_all),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: WelcomeScreen(
        recents: recents,
        onOpen: () {},
        onOpenRecent: (entry) {
          Navigator.of(context).pop();
          onOpenRecent(entry);
        },
        onOpenRecentInNewWindow: onOpenRecentInNewWindow == null
            ? null
            : (entry) {
                // The document leaves this window entirely, so the browser
                // route closes behind it exactly as a plain open does.
                Navigator.of(context).pop();
                onOpenRecentInNewWindow!(entry);
              },
        thumbnails: thumbnails,
        excludedIds: excludedIds,
        showHero: false,
        autofocusSearch: true,
      ),
    );
  }
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  // Null until the user explicitly picks a layout with the toggle; while null
  // the layout follows the available width (grid when wide, list when narrow),
  // so resizing the window flips the default but an explicit choice sticks.
  RecentsView? _view;
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _search.addListener(_searchChanged);
  }

  @override
  void dispose() {
    _search
      ..removeListener(_searchChanged)
      ..dispose();
    super.dispose();
  }

  void _searchChanged() => setState(() {});

  bool _matchesSearch(RecentFile entry) {
    final query = _search.text.trim().toLowerCase();
    if (query.isEmpty) return true;
    return entry.title.toLowerCase().contains(query) ||
        (entry.path?.toLowerCase().contains(query) ?? false);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final view = _view ??
            (constraints.maxWidth >= _gridDefaultBreakpoint
                ? RecentsView.grid
                : RecentsView.list);
        // The grid wants more room to lay out several tiles per row; the list
        // reads better kept narrow.
        final maxWidth = view == RecentsView.grid ? 900.0 : 520.0;
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: ListenableBuilder(
                listenable: widget.recents,
                builder: (context, _) {
                  final allItems = [
                    for (final item in widget.recents.items)
                      if (!widget.excludedIds.contains(item.id)) item,
                  ];
                  final items = [
                    for (final item in allItems)
                      if (_matchesSearch(item)) item,
                  ];
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.showHero)
                        // Sized to its content, not to the recents column
                        // below it: stretched to the grid's 900px it read as
                        // an empty slab. The app bar already names the app.
                        Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                                maxWidth: _startPanelMaxWidth),
                            child: _StartPanel(
                              // With recents on a phone or a short window,
                              // the recents are what a returning reader came
                              // for; keep the hero short so they stay above
                              // the fold.
                              compact: allItems.isNotEmpty &&
                                  (constraints.maxWidth <
                                          _gridDefaultBreakpoint ||
                                      constraints.maxHeight <
                                          _compactHeroHeight),
                              onOpen: widget.onOpen,
                              onNewDocument: widget.onNewDocument,
                            ),
                          ),
                        ),
                      if (allItems.isNotEmpty) ...[
                        SizedBox(height: widget.showHero ? 28 : 8),
                        _RecentsHeader(
                          view: view,
                          search: _search,
                          autofocusSearch: widget.autofocusSearch,
                          onViewChanged: (v) => setState(() => _view = v),
                        ),
                        const SizedBox(height: 8),
                        Flexible(
                          child: items.isEmpty
                              ? const _NoMatchingRecents()
                              : view == RecentsView.grid
                                  ? _RecentsGrid(
                                      items: items,
                                      recents: widget.recents,
                                      onOpenRecent: widget.onOpenRecent,
                                      onOpenRecentInNewWindow:
                                          widget.onOpenRecentInNewWindow,
                                      thumbnails: widget.thumbnails,
                                    )
                                  : _RecentsList(
                                      items: items,
                                      recents: widget.recents,
                                      onOpenRecent: widget.onOpenRecent,
                                      onOpenRecentInNewWindow:
                                          widget.onOpenRecentInNewWindow,
                                      thumbnails: widget.thumbnails,
                                    ),
                        ),
                      ] else if (!widget.showHero) ...[
                        const SizedBox(height: 96),
                        Center(
                            child: Text(appL10n(context).editorNoRecentFiles)),
                      ],
                    ],
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Whether the host takes files dropped onto the window (desktop, and the web
/// on a desktop browser).
bool get _acceptsFileDrops =>
    defaultTargetPlatform == TargetPlatform.linux ||
    defaultTargetPlatform == TargetPlatform.macOS ||
    defaultTargetPlatform == TargetPlatform.windows;

/// The welcome hero: a drop zone holding the open/new actions, with the
/// privacy promise underneath.
class _StartPanel extends StatefulWidget {
  const _StartPanel({
    required this.onOpen,
    this.onNewDocument,
    this.compact = false,
  });

  final VoidCallback onOpen;

  /// Drops the icon and tightens the padding.
  final bool compact;
  final VoidCallback? onNewDocument;

  @override
  State<_StartPanel> createState() => _StartPanelState();
}

class _StartPanelState extends State<_StartPanel> {
  // The pointer is over the zone: the outline and fill pick up the primary
  // colour, telling a mouse user the whole zone opens the picker.
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final onOpen = widget.onOpen;
    final onNewDocument = widget.onNewDocument;
    final compact = widget.compact;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = appL10n(context);
    final drops = _acceptsFileDrops;
    const buttonPadding = EdgeInsets.symmetric(horizontal: 24);
    const buttonSize = Size(0, 48);
    final openShortcut = _shortcutHint('O');
    final newShortcut = _shortcutHint('N');
    return Column(
      key: const ValueKey('welcome-start-panel'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // A click anywhere on the zone opens the picker, as drop zones do. The
        // buttons inside keep their own semantics; this is a pointer
        // convenience, so it stays out of the semantics tree.
        MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            key: const ValueKey('welcome-drop-zone'),
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: onOpen,
            child: CustomPaint(
              foregroundPainter: drops
                  ? _DashedBorderPainter(
                      color: _hovered ? scheme.primary : scheme.outlineVariant,
                      radius: _dropZoneRadius)
                  : null,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                decoration: BoxDecoration(
                  color: _hovered
                      ? Color.alphaBlend(scheme.primary.withValues(alpha: 0.06),
                          scheme.surfaceContainerLow)
                      : scheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(_dropZoneRadius),
                ),
                padding: compact
                    ? const EdgeInsets.fromLTRB(24, 24, 24, 24)
                    : const EdgeInsets.fromLTRB(32, 40, 32, 36),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!compact) ...[
                      Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer,
                          shape: BoxShape.circle,
                        ),
                        child: PdfIcon(Icons.upload_file_outlined,
                            size: 36, color: scheme.onPrimaryContainer),
                      ),
                      const SizedBox(height: 20),
                    ],
                    Text(
                      drops ? l10n.welcomeDropHeadline : l10n.welcomeHeadline,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      l10n.welcomeSubtitle,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                    SizedBox(height: compact ? 20 : 28),
                    LayoutBuilder(builder: (context, constraints) {
                      final open = FilledButton.icon(
                        key: const ValueKey('welcome-open-pdf'),
                        onPressed: onOpen,
                        style: FilledButton.styleFrom(
                            padding: buttonPadding, minimumSize: buttonSize),
                        icon: const PdfIcon(Icons.folder_open),
                        label: _labelWithShortcut(
                            l10n.welcomeOpenPdf, openShortcut),
                      );
                      final create = onNewDocument == null
                          ? null
                          : OutlinedButton.icon(
                              key: const ValueKey('welcome-new-document'),
                              onPressed: onNewDocument,
                              style: OutlinedButton.styleFrom(
                                  padding: buttonPadding,
                                  minimumSize: buttonSize),
                              icon: const PdfIcon(Icons.note_add_outlined),
                              label: _labelWithShortcut(
                                  l10n.welcomeNewDocument, newShortcut),
                            );
                      if (create == null) return open;
                      // Side by side when both labels fit; otherwise stacked at
                      // one shared width rather than wrapping to ragged rows.
                      final needed = _buttonGap +
                          _buttonWidth(
                              context, l10n.welcomeOpenPdf, openShortcut) +
                          _buttonWidth(
                              context, l10n.welcomeNewDocument, newShortcut);
                      if (needed <= constraints.maxWidth) {
                        return Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            open,
                            const SizedBox(width: _buttonGap),
                            create
                          ],
                        );
                      }
                      return ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 280),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            open,
                            const SizedBox(height: _buttonGap),
                            create,
                          ],
                        ),
                      );
                    }),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            PdfIcon(Icons.lock_outline,
                size: 16, color: scheme.onSurfaceVariant),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                l10n.welcomePrivacy,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

const double _dropZoneRadius = 24;
const double _buttonGap = 12;

/// The app's open/new shortcut for [key] as a menu shows it, on native desktop
/// only: a browser claims these chords before the page sees them, and touch
/// platforms rarely have a keyboard. Null hides the hint.
String? _shortcutHint(String key) {
  if (kIsWeb) return null;
  return switch (defaultTargetPlatform) {
    TargetPlatform.macOS => '⌘$key',
    TargetPlatform.linux || TargetPlatform.windows => 'Ctrl+$key',
    _ => null,
  };
}

/// Gap between a button label and its shortcut hint.
const double _shortcutGap = 10;

/// A button label followed by its keyboard shortcut, muted so it reads as a
/// hint rather than part of the action's name.
Widget _labelWithShortcut(String label, String? shortcut) {
  if (shortcut == null) return Text(label);
  return Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Flexible(child: Text(label)),
      const SizedBox(width: _shortcutGap),
      Opacity(opacity: 0.6, child: Text(shortcut)),
    ],
  );
}

/// The natural width of a hero button: its label (and [shortcut] hint) at the
/// current text scale plus the icon, the icon gap and [_StartPanel]'s
/// horizontal padding (with a little slack so a rounding difference never tips
/// it into overflow).
double _buttonWidth(BuildContext context, String label, String? shortcut) {
  double measure(String text) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: Theme.of(context).textTheme.labelLarge),
      maxLines: 1,
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: Directionality.of(context),
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  final hint = shortcut == null ? 0.0 : _shortcutGap + measure(shortcut);
  return measure(label) + hint + 18 + 8 + 2 * 24 + 4;
}

/// Strokes a dashed rounded-rectangle outline, the usual drop-zone affordance.
class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter({required this.color, required this.radius});

  final Color color;
  final double radius;

  static const _dash = 8.0;
  static const _gap = 6.0;
  static const _width = 1.5;

  @override
  void paint(Canvas canvas, Size size) {
    final inset = _width / 2;
    final rrect = RRect.fromRectAndRadius(
        (Offset.zero & size).deflate(inset), Radius.circular(radius - inset));
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = _width;
    for (final metric in (Path()..addRRect(rrect)).computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += _dash + _gap) {
        canvas.drawPath(metric.extractPath(d, d + _dash), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorderPainter old) =>
      old.color != color || old.radius != radius;
}

class _RecentsHeader extends StatelessWidget {
  const _RecentsHeader({
    required this.view,
    required this.search,
    required this.autofocusSearch,
    required this.onViewChanged,
  });

  final RecentsView view;
  final TextEditingController search;
  final bool autofocusSearch;
  final ValueChanged<RecentsView> onViewChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final title = Text(
      appL10n(context).welcomeRecent,
      style: theme.textTheme.titleSmall,
    );
    final toggle = _ViewToggle(view: view, onChanged: onViewChanged);
    final searchField = _RecentSearchField(
      controller: search,
      autofocus: autofocusSearch,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 560) {
          return Row(
            children: [
              Expanded(child: title),
              SizedBox(width: 280, child: searchField),
              const SizedBox(width: 12),
              toggle,
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [Expanded(child: title), toggle]),
            const SizedBox(height: 8),
            searchField,
          ],
        );
      },
    );
  }
}

class _RecentSearchField extends StatelessWidget {
  const _RecentSearchField({
    required this.controller,
    required this.autofocus,
  });

  final TextEditingController controller;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => TextField(
        key: const ValueKey('recent-files-search'),
        controller: controller,
        autofocus: autofocus,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: appL10n(context).welcomeSearchRecentFiles,
          prefixIcon: const PdfIcon(Icons.search),
          suffixIcon: controller.text.isEmpty
              ? null
              : IconButton(
                  key: const ValueKey('recent-files-search-clear'),
                  tooltip: appL10n(context).clear,
                  onPressed: controller.clear,
                  icon: const PdfIcon(Icons.close),
                ),
          border: const OutlineInputBorder(
              borderRadius: pdfSearchFieldBorderRadius),
          isDense: true,
        ),
      );
}

class _NoMatchingRecents extends StatelessWidget {
  const _NoMatchingRecents();

  @override
  Widget build(BuildContext context) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            PdfIcon(
              Icons.search_off,
              size: 48,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text(appL10n(context).welcomeNoMatchingRecentFiles),
          ],
        ),
      );
}

/// The list/grid layout switch shown beside the "Recent" header.
class _ViewToggle extends StatelessWidget {
  const _ViewToggle({required this.view, required this.onChanged});

  final RecentsView view;
  final ValueChanged<RecentsView> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = appL10n(context);
    return SegmentedButton<RecentsView>(
      showSelectedIcon: false,
      style: const ButtonStyle(
        visualDensity: VisualDensity.compact,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      segments: [
        ButtonSegment(
          value: RecentsView.list,
          icon: const PdfIcon(Icons.view_list_outlined, size: 18),
          tooltip: l10n.welcomeViewAsList,
        ),
        ButtonSegment(
          value: RecentsView.grid,
          icon: const PdfIcon(Icons.grid_view_outlined, size: 18),
          tooltip: l10n.welcomeViewAsGrid,
        ),
      ],
      selected: {view},
      onSelectionChanged: (s) => onChanged(s.first),
    );
  }
}

/// What the recent entry's context menu offers. Items that cannot apply to an
/// entry (no origin path, no multi-window host) are left out rather than shown
/// disabled; only [open] stays visible-but-disabled, because an entry that
/// can't be reopened is exactly what the menu's other actions are for.
enum _RecentMenuAction {
  open,
  openInNewWindow,
  openFolder,
  copyPath,
  copyName,
  remove,
  clear,
}

/// Row height for the recents menu: the app menu's tight desktop rows, with
/// the full tap target kept on touch platforms (mirrors the editor screen's
/// `_appMenuItemHeight`).
double _recentMenuItemHeight() => switch (defaultTargetPlatform) {
      TargetPlatform.macOS ||
      TargetPlatform.windows ||
      TargetPlatform.linux =>
        36.0,
      _ => kMinInteractiveDimension,
    };

/// Adds the recents context menu to a row or tile: right-click on desktop,
/// long-press on touch. Both gestures carry a global position, so the menu
/// opens where the user pointed.
///
/// The detector defers hit testing to [child] so it never claims the gaps
/// between tiles, and it leaves primary taps alone - the row/tile keeps its
/// own open-on-tap and its close button.
class _RecentContextMenuTarget extends StatelessWidget {
  const _RecentContextMenuTarget({
    required this.entry,
    required this.recents,
    required this.onOpenRecent,
    required this.onOpenRecentInNewWindow,
    required this.child,
  });

  final RecentFile entry;
  final RecentsStore recents;
  final void Function(RecentFile entry) onOpenRecent;
  final void Function(RecentFile entry)? onOpenRecentInNewWindow;
  final Widget child;

  void _open(BuildContext context, Offset position) {
    unawaited(showRecentContextMenu(
      context,
      entry: entry,
      position: position,
      recents: recents,
      onOpen: onOpenRecent,
      onOpenInNewWindow: onOpenRecentInNewWindow,
    ));
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        onSecondaryTapUp: (details) => _open(context, details.globalPosition),
        onLongPressStart: (details) => _open(context, details.globalPosition),
        child: child,
      );
}

/// Opens the context menu for a recent [entry] at [position] (global
/// coordinates).
///
/// Shared by the list rows and the grid tiles, and so by both entry points -
/// the welcome screen and the full recent-files browser - which is why it
/// takes its dependencies rather than reaching for an ancestor state.
Future<void> showRecentContextMenu(
  BuildContext context, {
  required RecentFile entry,
  required Offset position,
  required RecentsStore recents,
  required void Function(RecentFile entry) onOpen,
  void Function(RecentFile entry)? onOpenInNewWindow,
}) async {
  final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
  final l10n = appL10n(context);
  // Everything the actions need from this context is resolved up front: the
  // menu is modal, so the rest of the work happens after an await.
  final messenger = ScaffoldMessenger.maybeOf(context);
  final toastMargin = pdfFloatingToastMargin(context);
  final path = entry.path;
  final height = _recentMenuItemHeight();
  final selected = await showMenu<_RecentMenuAction>(
    context: context,
    position: RelativeRect.fromRect(
      position & const Size(40, 40),
      Offset.zero & overlay.size,
    ),
    items: [
      PopupMenuItem(
        key: const ValueKey('recent-menu-open'),
        height: height,
        value: _RecentMenuAction.open,
        enabled: entry.isReopenable,
        child: Text(l10n.welcomeOpen),
      ),
      if (onOpenInNewWindow != null && entry.isReopenable)
        PopupMenuItem(
          key: const ValueKey('recent-menu-new-window'),
          height: height,
          value: _RecentMenuAction.openInNewWindow,
          child: Text(l10n.welcomeOpenInNewWindow),
        ),
      const PopupMenuDivider(),
      if (supportsOpenContainingFolder && path != null)
        PopupMenuItem(
          key: const ValueKey('recent-menu-open-folder'),
          height: height,
          value: _RecentMenuAction.openFolder,
          child: Text(openContainingFolderLabel),
        ),
      if (path != null)
        PopupMenuItem(
          key: const ValueKey('recent-menu-copy-path'),
          height: height,
          value: _RecentMenuAction.copyPath,
          child: Text(l10n.welcomeCopyPath),
        ),
      PopupMenuItem(
        key: const ValueKey('recent-menu-copy-name'),
        height: height,
        value: _RecentMenuAction.copyName,
        child: Text(l10n.welcomeCopyName),
      ),
      const PopupMenuDivider(),
      PopupMenuItem(
        key: const ValueKey('recent-menu-remove'),
        height: height,
        value: _RecentMenuAction.remove,
        child: Text(l10n.welcomeRemoveFromRecent),
      ),
      PopupMenuItem(
        key: const ValueKey('recent-menu-clear'),
        height: height,
        value: _RecentMenuAction.clear,
        child: Text(l10n.editorClearRecentFiles),
      ),
    ],
  );
  if (selected == null) return;
  switch (selected) {
    case _RecentMenuAction.open:
      onOpen(entry);
    case _RecentMenuAction.openInNewWindow:
      onOpenInNewWindow?.call(entry);
    case _RecentMenuAction.openFolder:
      final opened = await openContainingFolder(path, bookmark: entry.bookmark);
      if (!opened) {
        _recentMenuToast(messenger, toastMargin, l10n.editorCouldNotOpenFolder);
      }
    case _RecentMenuAction.copyPath:
      await Clipboard.setData(ClipboardData(text: path ?? ''));
      _recentMenuToast(messenger, toastMargin, l10n.editorCopiedToClipboard);
    case _RecentMenuAction.copyName:
      await Clipboard.setData(ClipboardData(text: entry.title));
      _recentMenuToast(messenger, toastMargin, l10n.editorCopiedToClipboard);
    case _RecentMenuAction.remove:
      await recents.remove(entry.id);
    case _RecentMenuAction.clear:
      await recents.clear();
  }
}

/// The editor screen's transient toast, addressed through a messenger captured
/// before the menu opened (the originating row may be gone by the time an
/// action resolves - removing it is one of them).
void _recentMenuToast(
  ScaffoldMessengerState? messenger,
  EdgeInsetsGeometry margin,
  String message,
) {
  AppDevTools.instance.addLog('toast: $message');
  if (messenger == null || !messenger.mounted) return;
  messenger
    ..clearSnackBars()
    ..showSnackBar(SnackBar(
      content: Text(message),
      behavior: SnackBarBehavior.floating,
      margin: margin,
      duration: const Duration(seconds: 2),
    ));
}

/// The recents rendered as a vertical list, each row leading with a small
/// first-page thumbnail.
class _RecentsList extends StatelessWidget {
  const _RecentsList({
    required this.items,
    required this.recents,
    required this.onOpenRecent,
    required this.onOpenRecentInNewWindow,
    required this.thumbnails,
  });

  final List<RecentFile> items;
  final RecentsStore recents;
  final void Function(RecentFile entry) onOpenRecent;
  final void Function(RecentFile entry)? onOpenRecentInNewWindow;
  final RecentThumbnailCache? thumbnails;

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      key: const ValueKey('recent-files-list'),
      shrinkWrap: true,
      itemCount: items.length,
      itemBuilder: (context, i) {
        final entry = items[i];
        return _RecentContextMenuTarget(
          entry: entry,
          recents: recents,
          onOpenRecent: onOpenRecent,
          onOpenRecentInNewWindow: onOpenRecentInNewWindow,
          child: ListTile(
            key: ValueKey('recent-${entry.id}'),
            leading: _RecentThumbnail(
              key: ValueKey('recent-leading-${entry.id}'),
              entry: entry,
              thumbnails: thumbnails,
              width: 48,
              height: 62,
            ),
            title: MiddleEllipsisText(
              entry.title,
              hidePdfExtension: true,
            ),
            subtitle: entry.path != null
                ? MiddleEllipsisText(entry.path!)
                : entry.isReopenable
                    // Mobile: reopens from a private snapshot, so no path to
                    // show and no re-pick needed.
                    ? Text(appL10n(context).welcomeTapToReopen)
                    : Text(appL10n(context).welcomePickAgainToReopen),
            enabled: entry.isReopenable,
            trailing: IconButton(
              icon: const PdfIcon(Icons.close, size: 18),
              tooltip: appL10n(context).welcomeRemoveFromRecent,
              onPressed: () => recents.remove(entry.id),
            ),
            onTap: entry.isReopenable ? () => onOpenRecent(entry) : null,
          ),
        );
      },
    );
  }
}

/// The recents rendered as a reflowing grid of large thumbnail tiles.
class _RecentsGrid extends StatelessWidget {
  const _RecentsGrid({
    required this.items,
    required this.recents,
    required this.onOpenRecent,
    required this.onOpenRecentInNewWindow,
    required this.thumbnails,
  });

  final List<RecentFile> items;
  final RecentsStore recents;
  final void Function(RecentFile entry) onOpenRecent;
  final void Function(RecentFile entry)? onOpenRecentInNewWindow;
  final RecentThumbnailCache? thumbnails;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      key: const ValueKey('recent-files-grid'),
      child: Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 8),
        child: Wrap(
          spacing: 16,
          runSpacing: 16,
          children: [
            for (final entry in items)
              _RecentGridTile(
                key: ValueKey('recent-tile-${entry.id}'),
                entry: entry,
                recents: recents,
                thumbnails: thumbnails,
                onOpen: () => onOpenRecent(entry),
                onOpenRecent: onOpenRecent,
                onOpenRecentInNewWindow: onOpenRecentInNewWindow,
                onRemove: () => recents.remove(entry.id),
              ),
          ],
        ),
      ),
    );
  }
}

/// A single grid cell: a large first-page thumbnail with the document title
/// below and a corner remove button. Disabled (dimmed, non-tappable) when the
/// entry can no longer be reopened directly.
class _RecentGridTile extends StatelessWidget {
  const _RecentGridTile({
    super.key,
    required this.entry,
    required this.recents,
    required this.thumbnails,
    required this.onOpen,
    required this.onOpenRecent,
    required this.onOpenRecentInNewWindow,
    required this.onRemove,
  });

  final RecentFile entry;
  final RecentsStore recents;
  final RecentThumbnailCache? thumbnails;
  final VoidCallback onOpen;
  final void Function(RecentFile entry) onOpenRecent;
  final void Function(RecentFile entry)? onOpenRecentInNewWindow;
  final VoidCallback onRemove;

  static const double _tileWidth = 150;
  // Fixed height of the thumbnail slot (~A4 portrait at [_tileWidth]). The
  // aspect-sized thumbnail is centred within it, so every tile keeps a common
  // height and the titles below share one bottom baseline regardless of each
  // page's shape.
  static const double _slotHeight = 210;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final enabled = entry.isReopenable;
    // The tooltip shows the full path when we have one (titles ellipsize),
    // otherwise the same reopen hint the list row carries.
    final tooltip = entry.path != null
        ? '${entry.title}\n${entry.path}'
        : enabled
            ? appL10n(context).welcomeTapToReopen
            : appL10n(context).welcomePickAgainToReopen;

    final thumbnail = _HoverBuilder(
      builder: (context, hovered) => Stack(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: enabled ? onOpen : null,
            child: _RecentThumbnail(
              key: ValueKey('recent-tile-thumb-${entry.id}'),
              entry: entry,
              thumbnails: thumbnails,
              width: _tileWidth,
              // Aspect-aware, but bounded to the slot so it stays centred in it.
              maxHeight: _slotHeight,
              iconSize: 48,
            ),
          ),
          Positioned(
            top: 2,
            right: 2,
            // On a mouse platform the remove button waits for the pointer, so
            // a grid of tiles isn't a grid of crosses; touch keeps it shown.
            // Hidden, it ignores pointers but stays in the semantics tree.
            child: _revealed(
              hovered,
              Material(
                color: theme.colorScheme.surface.withValues(alpha: 0.85),
                shape: const CircleBorder(),
                child: IconButton(
                  icon: const PdfIcon(Icons.close, size: 16),
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.all(4),
                  constraints: const BoxConstraints(),
                  tooltip: appL10n(context).welcomeRemoveFromRecent,
                  onPressed: onRemove,
                ),
              ),
            ),
          ),
        ],
      ),
    );

    final tile = SizedBox(
      width: _tileWidth,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Fixed slot: the thumbnail is centred vertically within it.
          SizedBox(
            height: _slotHeight,
            child: Center(child: thumbnail),
          ),
          const SizedBox(height: 6),
          // Fixed two-line box with the title pinned to the bottom, so a
          // one-line title sits on the same baseline as a two-line one and
          // titles line up across the whole grid.
          SizedBox(
            height: _twoLineHeight(context, theme.textTheme.bodySmall),
            child: Align(
              alignment: Alignment.bottomCenter,
              child: MiddleEllipsisText(
                entry.title,
                hidePdfExtension: true,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall,
              ),
            ),
          ),
        ],
      ),
    );

    // The context-menu gesture sits *inside* the tooltip: a tooltip's own
    // long-press recognizer is the deeper arena member when it wraps the
    // detector, and would swallow the touch-platform menu gesture.
    // The path is a lookup, not a hover affordance: wait for a deliberate
    // rest so sweeping the pointer across the grid doesn't throw a wide
    // banner over the neighbouring tiles.
    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 1200),
      child: _RecentContextMenuTarget(
        entry: entry,
        recents: recents,
        onOpenRecent: onOpenRecent,
        onOpenRecentInNewWindow: onOpenRecentInNewWindow,
        child: Opacity(opacity: enabled ? 1.0 : 0.5, child: tile),
      ),
    );
  }

  /// Height of two lines of [style] at the current text scale, so the reserved
  /// title box always fits a wrapped two-line title.
  static double _twoLineHeight(BuildContext context, TextStyle? style) {
    final painter = TextPainter(
      text: TextSpan(text: 'Ag\nAg', style: style),
      maxLines: 2,
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: Directionality.of(context),
    )..layout(maxWidth: _tileWidth);
    final height = painter.height;
    painter.dispose();
    return height;
  }
}

/// Whether the platform has a hovering pointer, so hover-revealed controls can
/// wait for it. Touch platforms show them always.
bool get _hoverReveals => switch (defaultTargetPlatform) {
      TargetPlatform.macOS ||
      TargetPlatform.windows ||
      TargetPlatform.linux =>
        true,
      _ => false,
    };

/// Shows [child] when [hovered] or on a touch platform; otherwise fades it out
/// and lets pointers through, leaving it reachable by assistive technology.
Widget _revealed(bool hovered, Widget child) {
  final shown = hovered || !_hoverReveals;
  return IgnorePointer(
    ignoring: !shown,
    child: AnimatedOpacity(
      opacity: shown ? 1 : 0,
      duration: const Duration(milliseconds: 120),
      child: child,
    ),
  );
}

/// Rebuilds [builder] with whether a mouse pointer is over it.
class _HoverBuilder extends StatefulWidget {
  const _HoverBuilder({required this.builder});

  final Widget Function(BuildContext context, bool hovered) builder;

  @override
  State<_HoverBuilder> createState() => _HoverBuilderState();
}

class _HoverBuilderState extends State<_HoverBuilder> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: widget.builder(context, _hovered),
      );
}

/// A first-page thumbnail for a recent entry: renders once (memoized in the
/// [RecentThumbnailCache], keyed on [RecentFile.id]) and holds the future
/// across rebuilds so scrolling / recents changes don't flash back to the
/// placeholder. Falls back to a generic document icon while the render is
/// pending, when no cache is provided, or when the render fails.
///
/// With a fixed [height] (the list) the box is [width]×[height] and the
/// hairline border hugs the contained image. With [height] null (the grid)
/// the box takes [width] and derives its height from the rendered page's
/// aspect ratio, so each tile is shaped like its own page instead of being
/// letterboxed into a common box; the image then fills that box.
class _RecentThumbnail extends StatefulWidget {
  const _RecentThumbnail({
    super.key,
    required this.entry,
    required this.thumbnails,
    required this.width,
    this.height,
    this.maxHeight,
    this.iconSize,
  });

  final RecentFile entry;
  final RecentThumbnailCache? thumbnails;
  final double width;

  /// Fixed box height (list). Null makes the thumbnail aspect-aware (grid):
  /// its height follows the rendered page's aspect ratio.
  final double? height;

  /// Upper bound for the aspect-derived height (grid); ignored when [height]
  /// is set. Keeps the thumbnail inside the grid tile's fixed slot.
  final double? maxHeight;
  final double? iconSize;

  @override
  State<_RecentThumbnail> createState() => _RecentThumbnailState();
}

class _RecentThumbnailState extends State<_RecentThumbnail> {
  // A4 portrait - the box shape assumed before the real aspect ratio is known,
  // so the placeholder box already resembles a typical page.
  static const double _defaultAspect = 0.7071;
  // Clamp derived heights so a pathological page (a banner or a tall receipt)
  // can't blow the row height out; extremes get cropped by the cover fit.
  static const double _minHeight = 90;
  static const double _maxHeight = 260;

  // Fetched once and held for the widget's lifetime. The widget is keyed by
  // entry.id, so a different entry lands on a fresh state (and re-fetches from
  // the cache, which memoizes) rather than mutating this one.
  late final Future<RecentThumbnail?>? _thumbnail =
      widget.thumbnails?.thumbnailFor(widget.entry);

  bool get _aspectAware => widget.height == null;

  double _heightFor(RecentThumbnail? thumb) {
    if (!_aspectAware) return widget.height!;
    final aspect = thumb?.aspectRatio ?? _defaultAspect;
    return (widget.width / aspect)
        .clamp(_minHeight, widget.maxHeight ?? _maxHeight);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // A blank page-shaped sheet, so a tile without a render still reads as a
    // document (and its corner remove button has something to sit on).
    final placeholder = DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: const BorderRadius.all(Radius.circular(4)),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Center(
        child: PdfIcon(Icons.description_outlined,
            size: widget.iconSize, color: scheme.onSurfaceVariant),
      ),
    );
    final future = _thumbnail;
    const radius = BorderRadius.all(Radius.circular(4));

    Widget framed(RecentThumbnail thumb, double height) {
      // Aspect-aware tiles size their box to the page, so the image fills it
      // (cover, cropping only a clamped extreme); the fixed-box list lets the
      // border hug the contained image.
      final image = Image.memory(
        thumb.pngBytes,
        fit: _aspectAware ? BoxFit.cover : BoxFit.contain,
        gaplessPlayback: true,
        width: _aspectAware ? widget.width : null,
        height: _aspectAware ? height : null,
      );
      return DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(color: theme.dividerColor),
        ),
        child: ClipRRect(borderRadius: radius, child: image),
      );
    }

    Widget box(double height, Widget child) =>
        SizedBox(width: widget.width, height: height, child: child);

    if (future == null) {
      return box(_heightFor(null), placeholder);
    }
    return FutureBuilder<RecentThumbnail?>(
      future: future,
      builder: (context, snapshot) {
        final thumb = snapshot.data;
        final height = _heightFor(thumb);
        if (thumb == null) return box(height, placeholder);
        return box(height, Center(child: framed(thumb, height)));
      },
    );
  }
}
