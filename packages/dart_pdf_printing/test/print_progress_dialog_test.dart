// PrintProgressDialog shows "page X of Y" while a print job rasterises pages.
import 'package:dart_pdf_printing/dart_pdf_printing.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

/// The dialog's progress bar.
final progressBar = find.byKey(const ValueKey('print-progress-bar'));

void main() {
  Future<void> pump(WidgetTester tester, ValueListenable<(int, int)?> p) {
    return tester.pumpWidget(MaterialApp(
      home: Scaffold(body: PrintProgressDialog(progress: p)),
    ));
  }

  testWidgets(
      'shows "Preparing…" and an indeterminate bar before the first page',
      (tester) async {
    final progress = ValueNotifier<(int, int)?>(null);
    addTearDown(progress.dispose);
    await pump(tester, progress);

    expect(find.text('Preparing…'), findsOneWidget);
    final bar = tester.widget<LinearProgressIndicator>(progressBar);
    expect(bar.value, isNull); // indeterminate
  });

  testWidgets('shows the page counter and a determinate bar as it advances',
      (tester) async {
    final progress = ValueNotifier<(int, int)?>((2, 5));
    addTearDown(progress.dispose);
    await pump(tester, progress);

    expect(find.text('Rendering page 3 of 5…'), findsOneWidget);
    final bar = tester.widget<LinearProgressIndicator>(progressBar);
    expect(bar.value, closeTo(0.4, 1e-9));

    // Advancing the notifier updates the dialog in place.
    progress.value = (5, 5);
    await tester.pump();
    expect(find.text('Rendering page 5 of 5…'), findsOneWidget);
    final done = tester.widget<LinearProgressIndicator>(progressBar);
    expect(done.value, closeTo(1.0, 1e-9));
  });

  group('sending stage (#1377)', () {
    Future<void> pumpSending(
        WidgetTester tester, ValueListenable<PrintSpoolProgress?> spool,
        {VoidCallback? onCancel}) {
      return tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: PrintProgressDialog(
                progress: ValueNotifier((3, 3)),
                spool: spool,
                onCancel: onCancel)),
      ));
    }

    testWidgets('replaces the render counter with the sheet being sent',
        (tester) async {
      final spool = ValueNotifier<PrintSpoolProgress?>(
          const PrintSpoolProgress(total: 4, sent: 1));
      addTearDown(spool.dispose);
      await pumpSending(tester, spool);
      expect(find.text('Sending page 2 of 4 to the printer…'), findsOneWidget);
      expect(tester.widget<LinearProgressIndicator>(progressBar).value,
          closeTo(0.25, 1e-9));
      expect(find.byKey(const ValueKey('print-progress-not-responding')),
          findsNothing);

      spool.value = const PrintSpoolProgress(total: 4, sent: 4);
      await tester.pump();
      expect(find.text('Sending page 4 of 4 to the printer…'), findsOneWidget);
    });

    testWidgets('an unreported spool is indeterminate', (tester) async {
      final spool = ValueNotifier<PrintSpoolProgress?>(
          const PrintSpoolProgress(total: 4));
      addTearDown(spool.dispose);
      await pumpSending(tester, spool);
      expect(find.text('Sending to the printer…'), findsOneWidget);
      expect(tester.widget<LinearProgressIndicator>(progressBar).value, isNull);
    });

    testWidgets('a stalled driver says so and Cancel stops waiting',
        (tester) async {
      final spool = ValueNotifier<PrintSpoolProgress?>(
          const PrintSpoolProgress(total: 87, sent: 86, stalled: true));
      addTearDown(spool.dispose);
      var cancels = 0;
      await pumpSending(tester, spool, onCancel: () => cancels++);
      expect(find.byKey(const ValueKey('print-progress-not-responding')),
          findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('print-progress-cancel')));
      await tester.pump();
      expect(cancels, 1);
      expect(find.text('Canceling…'), findsOneWidget);
      expect(find.byKey(const ValueKey('print-progress-not-responding')),
          findsNothing);
      // A second press does nothing while the job winds down.
      await tester.tap(find.byKey(const ValueKey('print-progress-cancel')));
      await tester.pump();
      expect(cancels, 1);
    });

    testWidgets('no Cancel button without a callback', (tester) async {
      final spool = ValueNotifier<PrintSpoolProgress?>(null);
      addTearDown(spool.dispose);
      await pumpSending(tester, spool);
      expect(find.byKey(const ValueKey('print-progress-cancel')), findsNothing);
      expect(find.text('Rendering page 3 of 3…'), findsOneWidget);
    });
  });
}
