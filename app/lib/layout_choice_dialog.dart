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
      return PopScope<bool>(
        canPop: false,
        child: Dialog(
          insetPadding: const EdgeInsets.all(16),
          constraints: const BoxConstraints(maxWidth: 720),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: _Choices(prefs),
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
  const _Choices(this.prefs);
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
                style: theme.textTheme.headlineSmall)),
        const SizedBox(height: 18),
        LayoutBuilder(builder: (context, bounds) {
          final across = bounds.maxWidth >= 488;
          Widget card(bool old) => DecoratedBox(
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerLowest,
                  border: Border.all(color: theme.colorScheme.outlineVariant),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      LayoutDrawing(
                          floating: old,
                          dock: prefs.toolbarDockFor(floating: old)),
                      const SizedBox(height: 12),
                      Text(
                          old
                              ? strings.layoutChoiceOld
                              : strings.layoutChoiceNew,
                          style: theme.textTheme.titleLarge),
                      const SizedBox(height: 6),
                      Text(
                          old
                              ? strings.layoutChoiceOldDescription
                              : strings.layoutChoiceNewDescription,
                          style: theme.textTheme.bodyLarge),
                      if (across) const Spacer(),
                      const SizedBox(height: 16),
                      FilledButton(
                        autofocus: !old,
                        style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 48),
                            visualDensity: VisualDensity.standard,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 12)),
                        onPressed: () => Navigator.of(context).pop(old),
                        child: Text(
                            old
                                ? strings.layoutChoiceUseOld
                                : strings.layoutChoiceUseNew,
                            textAlign: TextAlign.center),
                      ),
                    ],
                  ),
                ),
              );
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
        const SizedBox(height: 16),
        Text(strings.layoutChoiceFooter(pdfL10n(context).tbFloatingToolbars),
            style: theme.textTheme.bodyMedium),
      ],
    );
  }
}
