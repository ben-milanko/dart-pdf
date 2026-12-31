import 'package:dart_pdf_editor/dart_pdf_editor.dart' show showPdfDialog;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'crash_note.dart';
import 'crash_note_stub.dart'
    if (dart.library.io) 'crash_note_io.dart'
    if (dart.library.js_interop) 'crash_note_web.dart';
import 'l10n/app_l10n.dart';

final _launch = CrashNotes(crashSource, postCrashNote);

/// Start recording before restore, but wait for the primary window to finish
/// recovery before presenting anything.
Future<void> checkCrashNote(
    BuildContext context, Future<void> restored, ValueChanged<String> toast,
    {CrashNotes? notes}) async {
  final launch = notes ?? _launch;
  final note = await launch.start();
  if (note == null) return;
  await restored;
  await WidgetsBinding.instance.endOfFrame;
  while (context.mounted && ModalRoute.of(context)?.isCurrent == false) {
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }
  if (!context.mounted || !launch.beginPrompt(DateTime.now())) return;
  final strings = appL10n(context);
  final answer = await showCrashNote(context, note, launch.answer);
  if (!context.mounted) return;
  if (answer == CrashAnswer.sent) toast(strings.crashSent);
  if (answer == CrashAnswer.rejected) toast(strings.crashFailure);
}

Future<CrashAnswer?> showCrashNote(BuildContext context, CrashNote note,
    Future<CrashAnswer?> Function(bool) answer) {
  var busy = false;
  var failed = false;
  return showPdfDialog<CrashAnswer>(
    context: context,
    barrierDismissible: false,
    builder: (context) => StatefulBuilder(builder: (context, setState) {
      final strings = appL10n(context);
      Future<void> respond(bool send) async {
        if (busy) return;
        setState(() => busy = true);
        final result = await answer(send);
        if (!context.mounted) return;
        if (result != null) {
          Navigator.of(context).pop(result);
        } else {
          setState(() {
            busy = false;
            failed = true;
          });
        }
      }

      return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): () {
              if (!busy) Navigator.of(context).pop();
            },
          },
          child: Focus(
            autofocus: true,
            child: AlertDialog(
              scrollable: true,
              title:
                  Text(note.isWeb ? strings.crashWebTitle : strings.crashTitle),
              content: SizedBox(
                width: 510,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(strings.crashQuestion),
                    const SizedBox(height: 16),
                    _NoteText(note.text),
                    TextButton(
                      // Line the label up with the text above it.
                      style: TextButton.styleFrom(padding: EdgeInsets.zero),
                      onPressed: () =>
                          launchUrl(Uri.parse('https://dart-pdf.com/privacy')),
                      child: Text(strings.privacyPolicy),
                    ),
                    if (failed)
                      Text(strings.crashFailure,
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.error)),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: busy ? null : () => respond(false),
                  child: Text(strings.crashDecline),
                ),
                FilledButton(
                  onPressed: busy ? null : () => respond(true),
                  child: Text(strings.crashSend),
                ),
              ],
            ),
          ));
    }),
  );
}

/// The whole note, scrolling when it is too long to fit. The scrollbar stays
/// visible so nobody sends a note without knowing there is more of it.
class _NoteText extends StatefulWidget {
  const _NoteText(this.text);

  final String text;

  @override
  State<_NoteText> createState() => _NoteTextState();
}

class _NoteTextState extends State<_NoteText> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        constraints: const BoxConstraints(maxHeight: 240),
        width: double.infinity,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: colors.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(8),
        ),
        child: RawScrollbar(
          controller: _scroll,
          thumbVisibility: true,
          // The default thumb is too faint to notice until it moves.
          thumbColor: colors.outline,
          thickness: 6,
          radius: const Radius.circular(3),
          crossAxisMargin: 3,
          mainAxisMargin: 4,
          // Desktop adds a scrollbar of its own that only shows on use.
          child: ScrollConfiguration(
            behavior:
                ScrollConfiguration.of(context).copyWith(scrollbars: false),
            child: SingleChildScrollView(
              controller: _scroll,
              padding: const EdgeInsets.all(12),
              child: SelectableText(widget.text,
                  style:
                      const TextStyle(fontFamily: 'monospace', fontSize: 13)),
            ),
          ),
        ),
      ),
    );
  }
}
