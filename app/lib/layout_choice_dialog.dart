import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'l10n/app_l10n.dart';
import 'layout_drawing.dart';

Future<bool?> showLayoutChoice(
    BuildContext context, PdfEditingPreferences prefs) async {
  final title = appL10n(context).layoutChoiceTitle;
  ModalRoute<bool>? route;
  final result = await showPdfDialog<bool>(
    context: context,
    barrierDismissible: false,
    routeSettings: RouteSettings(name: title),
    traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop,
    builder: (context) {
      route = ModalRoute.of<bool>(context);
      final short = MediaQuery.sizeOf(context).height < 540;
      return PopScope<bool>(
        canPop: false,
        child: Dialog(
          insetPadding: EdgeInsets.all(short ? 10 : 16),
          constraints: const BoxConstraints(maxWidth: 720),
          child: SingleChildScrollView(
            padding: EdgeInsets.all(short ? 14 : 22),
            child: _Choices(prefs, short),
          ),
        ),
      );
    },
  );
  // Navigator.pop resolves before the reverse transition finishes. Let the
  // barrier leave the overlay before the next startup dialog takes focus.
  await route?.completed;
  return result;
}

class _Choices extends StatelessWidget {
  const _Choices(this.prefs, this.short);
  final bool short;
  final PdfEditingPreferences prefs;

  @override
  Widget build(BuildContext context) {
    final strings = appL10n(context);
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
            namesRoute: true,
            header: true,
            child: Text(strings.layoutChoiceTitle,
                style: short
                    ? theme.textTheme.titleLarge
                    : theme.textTheme.headlineSmall)),
        SizedBox(height: short ? 10 : 18),
        LayoutBuilder(builder: (context, bounds) {
          final across = bounds.maxWidth >= 488;
          Widget card(bool old) {
            final beside = short && across;
            final drawing = LayoutDrawing(
                floating: old, dock: prefs.toolbarDockFor(floating: old));
            final description = Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(old ? strings.layoutChoiceOld : strings.layoutChoiceNew,
                    style: beside
                        ? theme.textTheme.titleMedium
                        : theme.textTheme.titleLarge),
                SizedBox(height: beside ? 3 : 6),
                Text(
                    old
                        ? strings.layoutChoiceOldDescription
                        : strings.layoutChoiceNewDescription,
                    style: beside
                        ? theme.textTheme.bodyMedium
                        : theme.textTheme.bodyLarge),
              ],
            );
            return DecoratedBox(
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerLowest,
                border: Border.all(color: theme.colorScheme.outlineVariant),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Padding(
                padding: EdgeInsets.all(beside ? 10 : 14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (beside)
                      Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 2, child: drawing),
                            const SizedBox(width: 10),
                            Expanded(flex: 3, child: description),
                          ])
                    else ...[
                      drawing,
                      const SizedBox(height: 12),
                      description,
                    ],
                    if (across) const Spacer(),
                    SizedBox(height: beside ? 10 : 16),
                    _ChoiceButton(
                        old: old,
                        label: old
                            ? strings.layoutChoiceUseOld
                            : strings.layoutChoiceUseNew),
                  ],
                ),
              ),
            );
          }

          return CallbackShortcuts(
            bindings: {
              for (final arrow in [
                LogicalKeyboardKey.arrowDown,
                LogicalKeyboardKey.arrowUp,
                LogicalKeyboardKey.arrowRight,
                LogicalKeyboardKey.arrowLeft
              ])
                SingleActivator(arrow): () =>
                    FocusScope.of(context).nextFocus(),
            },
            child: across
                ? IntrinsicHeight(
                    child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: card(false)),
                      const SizedBox(width: 16),
                      Expanded(child: card(true))
                    ],
                  ))
                : Column(children: [
                    card(false),
                    const SizedBox(height: 14),
                    card(true)
                  ]),
          );
        }),
        SizedBox(height: short ? 10 : 16),
        Text(strings.layoutChoiceFooter(pdfL10n(context).tbFloatingToolbars),
            style: theme.textTheme.bodyMedium),
      ],
    );
  }
}

class _ChoiceButton extends StatefulWidget {
  const _ChoiceButton({required this.old, required this.label});
  final bool old;
  final String label;

  @override
  State<_ChoiceButton> createState() => _ChoiceButtonState();
}

class _ChoiceButtonState extends State<_ChoiceButton> {
  // Observe the button's focus without adding a traversal stop.
  final _observer = FocusNode(canRequestFocus: false, skipTraversal: true);
  bool _highlight = false;

  @override
  void dispose() {
    _observer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FocusableActionDetector(
        focusNode: _observer,
        onShowFocusHighlight: (show) => setState(() => _highlight = show),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            border: _highlight
                ? Border.all(
                    color: Theme.of(context).colorScheme.primary,
                    width: 2,
                    strokeAlign: 3)
                : null,
          ),
          child: FilledButton(
            autofocus: !widget.old,
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 48),
              visualDensity: VisualDensity.standard,
              padding: const EdgeInsets.all(12),
            ).copyWith(
                overlayColor: WidgetStateProperty.resolveWith((states) =>
                    states.contains(WidgetState.focused) &&
                            !states.contains(WidgetState.pressed) &&
                            !states.contains(WidgetState.hovered)
                        ? Colors.transparent
                        : null)),
            onPressed: () => Navigator.of(context).pop(widget.old),
            child: Text(widget.label, textAlign: TextAlign.center),
          ),
        ),
      );
}
