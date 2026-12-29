// What the annotation sidebar and the markups list share: opening a row's
// annotation in the viewer, review-state chips and the search field.

import 'dart:async';

import 'package:flutter/services.dart' show HardwareKeyboard;
import 'package:material_ui/material_ui.dart';
import 'package:pdf_document/pdf_document.dart';

import '../design/editor_theme.dart';
import '../design/material_host.dart';
import '../design/pdf_icon.dart';
import '../l10n/pdf_l10n.dart';
import '../pdf_viewer.dart';
import '../search_field_style.dart';
import 'editing_controller.dart';

/// Row taps in a list of annotations, kept in step with the viewer's own
/// selection.
class PdfAnnotationRowSelector {
  /// The slot a shift-click range extends from. A list clears it when the
  /// document's revision changes, because slots shift under edits.
  (int page, int slot)? anchor;

  /// Handles a tap on the row for [slot].
  ///
  /// A plain tap opens the annotation ([open]). ⌘/Ctrl-click toggles it in
  /// the selection and shift-click selects from the [anchor] to it along
  /// [ordered], the list's selectable slots in display order; both leave the
  /// viewport put.
  void tap(
    (int page, int slot) slot, {
    required PdfEditingController controller,
    required PdfViewerController viewer,
    required Iterable<(int page, int slot)> Function() ordered,
    void Function(int page, PdfRect rect)? frame,
  }) {
    final annotation = controller.annotationAt(slot.$1, slot.$2);
    if (annotation == null) return;
    final keys = HardwareKeyboard.instance;
    if (_selectable(controller, annotation)) {
      if (keys.isShiftPressed && anchor != null) {
        final slots = ordered().toList();
        final from = slots.indexOf(anchor!);
        final to = slots.indexOf(slot);
        if (from != -1 && to != -1) {
          final lo = from < to ? from : to;
          final hi = from < to ? to : from;
          controller.selectAnnotationSlots(slots.sublist(lo, hi + 1));
          return;
        }
      }
      if (keys.isControlPressed || keys.isMetaPressed) {
        controller.toggleAnnotationSelection(slot.$1, slot.$2);
        anchor = slot;
        return;
      }
    }
    open(slot, controller: controller, viewer: viewer, frame: frame);
  }

  /// Frames the annotation in [slot], selects it if it can be, and pulses it
  /// on the page so the eye lands right. [frame] brings it into view in place
  /// of [PdfViewerController.showRect].
  void open(
    (int page, int slot) slot, {
    required PdfEditingController controller,
    required PdfViewerController viewer,
    void Function(int page, PdfRect rect)? frame,
  }) {
    final annotation = controller.annotationAt(slot.$1, slot.$2);
    if (annotation == null) return;
    if (frame != null) {
      frame(slot.$1, annotation.rect);
    } else {
      unawaited(viewer.showRect(slot.$1, annotation.rect));
    }
    if (_selectable(controller, annotation)) {
      controller.selectAnnotation(slot.$1, slot.$2);
      anchor = slot;
    }
    controller.flashAnnotation(slot.$1, slot.$2);
  }

  static bool _selectable(
          PdfEditingController controller, PdfAnnotation annotation) =>
      annotation.behavior.selectable &&
      controller.isAnnotationEditable(annotation);
}

/// The localized name of a review [state], as chips, menus and exports show
/// it.
String pdfReviewStateLabel(BuildContext context, PdfReviewState state) {
  final l = pdfL10n(context);
  return switch (state) {
    PdfReviewState.completed => l.sbarStateResolved,
    PdfReviewState.accepted => l.sbarStateAccepted,
    PdfReviewState.rejected => l.sbarStateRejected,
    PdfReviewState.cancelled => l.sbarStateCancelled,
    PdfReviewState.marked => l.sbarStateMarked,
    PdfReviewState.unmarked => l.sbarStateUnmarked,
    PdfReviewState.none => l.none,
  };
}

/// A small rounded chip for a thread's review state. [PdfReviewState.none]
/// is an open thread and draws nothing.
class PdfReviewStatePill extends StatelessWidget {
  const PdfReviewStatePill({super.key, required this.state});

  final PdfReviewState state;

  @override
  Widget build(BuildContext context) {
    if (state == PdfReviewState.none) return const SizedBox.shrink();
    final theme = PdfEditorThemeData.of(context);
    final color = switch (state) {
      PdfReviewState.completed || PdfReviewState.accepted => theme.success!,
      PdfReviewState.rejected => theme.danger!,
      PdfReviewState.cancelled => theme.warning!,
      PdfReviewState.marked => theme.info!,
      _ => Theme.of(context).colorScheme.outline,
    };
    return PdfStatusPill(
        label: pdfReviewStateLabel(context, state), color: color);
  }
}

/// A small rounded chip in a status colour.
class PdfStatusPill extends StatelessWidget {
  const PdfStatusPill({super.key, required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.5)),
        ),
        child: Text(label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                // the plain colour on its own tint is too faint to read
                color: Color.lerp(
                    color, Theme.of(context).colorScheme.onSurface, 0.5),
                fontWeight: FontWeight.w600)),
      );
}

/// The search field at the top of a list panel, with a clear button once
/// there is text to clear.
class PdfPanelSearchField extends StatelessWidget {
  const PdfPanelSearchField({
    super.key,
    required this.fieldKey,
    required this.clearKey,
    required this.controller,
    required this.hint,
    required this.onChanged,
  });

  final Key fieldKey;
  final Key clearKey;
  final TextEditingController controller;
  final String hint;

  /// The text changed, by typing or by the clear button.
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) => TextField(
        key: fieldKey,
        controller: controller,
        onChanged: (_) => onChanged(),
        decoration: InputDecoration(
          hintText: hint,
          isDense: true,
          prefixIcon: const PdfIcon(Icons.search, size: 18),
          suffixIcon: controller.text.isEmpty
              ? null
              : IconButton(
                  key: clearKey,
                  icon: const PdfIcon(Icons.close, size: 18),
                  tooltip: pdfL10n(context).sidebarClearSearch,
                  onPressed: () {
                    controller.clear();
                    onChanged();
                  },
                ),
          border: const OutlineInputBorder(
              borderRadius: pdfSearchFieldBorderRadius),
        ),
        contextMenuBuilder: pdfTextContextMenu,
      );
}
