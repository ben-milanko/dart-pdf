import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf_cos/pdf_cos.dart' show CosInteger, CosReal;
import 'package:pdf_document/pdf_document.dart';

import '../design/editor_presenter.dart';
import '../design/pdf_icon.dart';
import '../l10n/pdf_l10n.dart';
import '../page_arrange_dialog.dart';
import '../page_crop_content_dialog.dart';
import '../page_resize_dialog.dart';
import '../pdf_viewer.dart';
import '../renderer.dart';
import 'editing_controller.dart';
import 'page_menu_action.dart';

// The page-thumbnail context menu - the right-click (secondary tap) menu
// on a strip or grid tile - plus the dense row styling it shares with the
// strip's header actions menu. Package-internal (not exported): the panels
// in editing_thumbnails.dart open it; hosts extend it through
// PdfPageMenuActionsBuilder.

/// Row height of the thumbnail panels' compact popup menus.
const densePopupMenuHeight = 34.0;

/// Text style of a [densePopupMenuHeight] row; [color] dims a disabled one.
TextStyle? densePopupTextStyle(BuildContext context, {Color? color}) =>
    Theme.of(context).textTheme.labelMedium?.copyWith(
          color: color,
          height: 1.1,
        );

/// The page actions a thumbnail's right-click (secondary tap) menu offers.
enum _PageTileAction {
  rotateLeft,
  rotateRight,
  rotate180,
  resize,
  cropContent,
  flatten,
  arrange,
  duplicate,
  copy,
  cut,
  paste,
  insertBefore,
  insertAfter,
  export,
  delete,
}

/// Shows the thumbnail context menu at [position] (global coordinates) for
/// the page right-clicked. When that page is already part of a multi-page
/// strip selection the actions span the whole selection; otherwise the
/// menu first selects just that page (so its target is unambiguous), then
/// acts on it alone. Resolves when the menu closes, after the picked
/// action ran.
///
/// The rows come in groups split by dividers - page shape (rotate, resize,
/// flatten), clipboard (duplicate, copy, cut, paste), insert, the host's
/// [pageMenuActionsBuilder] entries with Export, then Delete on its own -
/// and a group with nothing to show leaves no stray divider.
///
/// [allowPageEditing] gates the structural entries (rotate, resize,
/// flatten, duplicate, clipboard, insert, delete); [onExportPages] gates
/// Export - each is omitted when unavailable, so a read-only strip with no
/// export handler never opens a menu at all.
/// The page's /UserUnit (§14.11.2), physical points per user-space unit;
/// 1 when absent or unusable.
double _userUnit(PdfPage page) {
  final unit = switch (page.document.cos.resolve(page.dict['UserUnit'])) {
    CosInteger(:final value) => value.toDouble(),
    CosReal(:final value) => value,
    _ => 1.0,
  };
  return unit.isFinite && unit > 0 ? unit : 1.0;
}

Future<void> showPageTileMenu({
  required BuildContext context,
  required Offset position,
  required PdfEditingController controller,
  required PdfViewerController viewerController,
  required int pageIndex,
  required bool allowPageEditing,
  required void Function(Uint8List bytes)? onExportPages,
  PdfPageMenuActionsBuilder? pageMenuActionsBuilder,
}) async {
  final canExport = onExportPages != null;
  if (!allowPageEditing && !canExport && pageMenuActionsBuilder == null) {
    return;
  }
  // right-clicking a tile that isn't already selected selects just it (a
  // right-click on a tile that is part of a multi-selection keeps the
  // selection), so the pages the menu acts on always include this one
  if (!controller.isPageSelected(pageIndex)) controller.selectPage(pageIndex);
  final targets = controller.selectedPages;
  final multi = targets.length > 1;
  final pageCount = controller.document.pageCount;
  // a document must keep at least one page: cut and delete dim when they
  // would take every page
  final canRemove = multi ? targets.length < pageCount : pageCount > 1;
  final l10n = pdfL10n(context);
  // "Duplicate page" / "Export 3 pages" - the verb's object reflects how
  // many pages the action spans (each verb is its own ICU plural)
  final count = targets.length;
  final hostActions = pageMenuActionsBuilder?.call(
          context, pageIndex, List.unmodifiable(targets)) ??
      const <PdfPageMenuAction>[];

  PdfMenuItem<Object> row(
    _PageTileAction action,
    String key,
    IconData icon,
    String label, {
    bool enabled = true,
  }) =>
      _pageMenuRow(context, action,
          tileKey: 'pdf-thumbnail-menu-$key',
          icon: icon,
          label: label,
          enabled: enabled);

  // Object-typed so the host's entries (picked as their PdfPageMenuAction)
  // share the menu with the built-in _PageTileAction rows
  final groups = <List<PdfMenuEntry<Object>>>[
    if (allowPageEditing) ...[
      [
        row(_PageTileAction.rotateLeft, 'rotate-left', Icons.rotate_left,
            l10n.thumbRotateLeft),
        row(_PageTileAction.rotateRight, 'rotate-right', Icons.rotate_right,
            l10n.thumbRotateRight),
        row(_PageTileAction.rotate180, 'rotate-180', Icons.cached,
            l10n.thumbRotate180),
        row(_PageTileAction.resize, 'resize', Icons.aspect_ratio,
            l10n.thumbResizePages(count)),
        row(_PageTileAction.cropContent, 'crop-content', Icons.crop,
            l10n.pageCropToContent),
        // bakes the pages' annotations and form fields into their content;
        // dims when there is nothing on them to bake
        row(_PageTileAction.flatten, 'flatten', Icons.layers_clear_outlined,
            l10n.thumbFlattenPages(count),
            enabled: controller.canFlattenPages(targets)),
        // reverse / interleave / separate - the selection when there is
        // one, else the dialog offers the whole document
        row(_PageTileAction.arrange, 'arrange', Icons.swap_vert,
            l10n.thumbArrangePages,
            enabled: pageCount > 1),
      ],
      // copy/cut fill the shared page clipboard (cross-tab); paste drops
      // its pages after the right-clicked page
      [
        row(_PageTileAction.duplicate, 'duplicate', Icons.copy_all_outlined,
            l10n.thumbDuplicatePages(count)),
        row(_PageTileAction.copy, 'copy', Icons.copy_outlined,
            l10n.thumbCopyPages(count)),
        row(_PageTileAction.cut, 'cut', Icons.content_cut,
            l10n.thumbCutPages(count),
            enabled: canRemove),
        row(_PageTileAction.paste, 'paste', Icons.content_paste,
            l10n.thumbPastePages(controller.pageClipboard.pageCount),
            enabled: controller.hasPageClipboard),
      ],
      // insert is relative to the right-clicked page - a single insertion
      // point - so it stays singular even under a multi-selection
      [
        row(_PageTileAction.insertBefore, 'insert-before',
            Icons.vertical_align_top, l10n.thumbInsertBlankBefore),
        row(_PageTileAction.insertAfter, 'insert-after',
            Icons.vertical_align_bottom, l10n.thumbInsertBlankAfter),
      ],
    ],
    [
      for (final action in hostActions) _hostPageMenuRow(context, action),
      if (canExport)
        row(_PageTileAction.export, 'export', Icons.file_download_outlined,
            l10n.thumbExportPagesMenu(count)),
    ],
    if (allowPageEditing)
      [
        row(_PageTileAction.delete, 'delete', Icons.delete_outline,
            l10n.thumbDeletePages(count),
            enabled: canRemove),
      ],
  ];
  final items = <PdfMenuEntry<Object>>[];
  for (final group in groups) {
    if (group.isEmpty) continue;
    if (items.isNotEmpty) items.add(const PdfMenuDivider<Object>());
    items.addAll(group);
  }
  if (items.isEmpty) return;

  final picked = await PdfEditorPresenter.of(context).menu(
    context,
    PdfMenuRequest<Object>.at(position, entries: items),
  );
  switch (picked) {
    case null:
      return;
    case PdfPageMenuAction(:final onSelected):
      onSelected();
    case _PageTileAction.rotateLeft:
      controller.rotatePages(targets, -90);
    case _PageTileAction.rotateRight:
      controller.rotatePages(targets, 90);
    case _PageTileAction.rotate180:
      controller.rotatePages(targets, 180);
    case _PageTileAction.resize:
      // seeded with the right-clicked page's size as displayed
      final page = controller.document.page(pageIndex);
      final size = PdfPageRenderer.pageSize(page, rotation: page.rotation);
      // The dialog speaks physical points. normalizePageDimension takes them
      // as such (scaling each page by its own /UserUnit); resizePages works in
      // user space, so its size is converted back through this page's unit.
      // At unit 1 - nearly every page - the two are the same.
      final unit = _userUnit(page);
      if (!context.mounted) return;
      final request = await showPdfPageSizeToolDialog(
        context,
        width: size.width * unit,
        height: size.height * unit,
        pageCount: targets.length,
      );
      if (request == null || !context.mounted) return;
      if (request.dimension case final dimension?) {
        try {
          controller.normalizePageDimension(
              targets,
              dimension,
              dimension == PdfPageDimension.width
                  ? request.width
                  : request.height);
        } on ArgumentError {
          PdfEditorPresenter.of(context).notice(
            context,
            PdfEditorNotice(l10n.pageResizeInvalid, kind: PdfNoticeKind.error),
          );
        }
      } else {
        controller.resizePages(
            targets, request.width / unit, request.height / unit,
            mode: request.mode);
      }
    case _PageTileAction.cropContent:
      if (!context.mounted) return;
      FocusManager.instance.primaryFocus?.unfocus();
      await Future<void>.delayed(Duration.zero);
      if (!context.mounted) return;
      controller.finishInk();
      final revision = controller.revisionId;
      final document = controller.document;
      final bounds = await showPdfCropToContentDialog(
        context,
        document: document,
        indices: targets,
      );
      if (bounds != null &&
          context.mounted &&
          controller.revisionId == revision &&
          identical(controller.document, document)) {
        controller.apply((editor) => editor.cropPagesToBounds(bounds));
      }
    case _PageTileAction.flatten:
      controller.flattenPages(targets);
    case _PageTileAction.arrange:
      if (!context.mounted) return;
      await arrangePagesInteractively(context, controller);
    case _PageTileAction.duplicate:
      controller.duplicatePages(targets);
    case _PageTileAction.copy:
      controller.copyPages(targets);
    case _PageTileAction.cut:
      controller.cutPages(targets);
    case _PageTileAction.paste:
      final pastedAt = pageIndex + 1;
      if (controller.pastePages(at: pastedAt)) {
        unawaited(jumpToInsertedPage(viewerController, pastedAt));
      }
    case _PageTileAction.insertBefore:
      controller.addBlankPage(at: pageIndex);
    case _PageTileAction.insertAfter:
      final insertedPage = pageIndex + 1;
      controller.addBlankPage(at: insertedPage);
      unawaited(jumpToInsertedPage(viewerController, insertedPage));
    case _PageTileAction.export:
      onExportPages?.call(controller.exportPages(targets));
    case _PageTileAction.delete:
      controller.removeSelectedPages();
  }
}

/// Opens [showPdfPageArrangeDialog] over [controller]'s document - scoped to
/// the strip's page selection when it holds two or more pages - and applies
/// the arrangement picked. Resolves to whether the page order changed.
Future<bool> arrangePagesInteractively(
  BuildContext context,
  PdfEditingController controller,
) async {
  final document = controller.document;
  final request = await showPdfPageArrangeDialog(
    context,
    pageCount: document.pageCount,
    selectedPages: controller.selectedPages,
  );
  // a revision that landed while the dialog was open may have shifted the
  // pages the request names
  if (request == null || !identical(controller.document, document)) {
    return false;
  }
  return controller.arrangePages(request.pages, request.arrangement);
}

/// Scrolls [viewerController] to [pageIndex], a page an action just
/// inserted, once the viewer has caught up with the new page list.
Future<void> jumpToInsertedPage(
  PdfViewerController viewerController,
  int pageIndex,
) async {
  // The controller notification first rebuilds the viewer with the new page
  // list and restores its existing reading anchor. Navigate on the following
  // frame, after both the new list metrics and that restoration have landed,
  // so this deliberate reveal of the inserted page wins. `endOfFrame`
  // schedules a frame when idle and avoids leaving a test-host timer behind.
  await SchedulerBinding.instance.endOfFrame;
  await SchedulerBinding.instance.endOfFrame;
  await viewerController.jumpToPage(pageIndex);
}

/// A host [PdfPageMenuAction] as a dense menu row matching [_pageMenuRow];
/// picking it resolves the menu to the action itself.
PdfMenuItem<Object> _hostPageMenuRow(
  BuildContext context,
  PdfPageMenuAction action,
) {
  final enabled = action.enabled;
  final icon = action.icon;
  final key = action.key;
  final disabledColor = Theme.of(context).disabledColor;
  return PdfMenuItem<Object>(
    // ValueKey<String> exactly: the presenter reads the key back only from
    // that type (a ValueKey<String?> is silently dropped)
    key: key == null ? null : ValueKey<String>(key),
    value: action,
    label: action.label,
    icon: icon,
    enabled: enabled,
    height: densePopupMenuHeight,
    child: Row(children: [
      if (icon != null)
        PdfIcon(icon, size: 16, color: enabled ? null : disabledColor)
      else
        const SizedBox(width: 16),
      const SizedBox(width: 8),
      Flexible(
        child: Text(
          action.label,
          overflow: TextOverflow.ellipsis,
          style: densePopupTextStyle(context,
              color: enabled ? null : disabledColor),
        ),
      ),
    ]),
  );
}

PdfMenuItem<_PageTileAction> _pageMenuRow(
  BuildContext context,
  _PageTileAction action, {
  required String tileKey,
  required IconData icon,
  required String label,
  bool enabled = true,
}) =>
    PdfMenuItem<_PageTileAction>(
      key: ValueKey(tileKey),
      value: action,
      label: label,
      icon: icon,
      enabled: enabled,
      height: densePopupMenuHeight,
      child: Row(children: [
        // PopupMenuItem dims only its text when disabled; match it on the icon
        PdfIcon(icon,
            size: 16, color: enabled ? null : Theme.of(context).disabledColor),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: densePopupTextStyle(context,
                color: enabled ? null : Theme.of(context).disabledColor),
          ),
        ),
      ]),
    );
