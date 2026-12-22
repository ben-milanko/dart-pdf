// The comparison view on a revised drawing: list, legend, stepping, lining up.

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';

import 'render_smoke_test.dart' show loadSystemFonts;

Finder _key(String key) => find.byKey(ValueKey(key));

final Uint8List _a = buildDrawingRevision(DrawingRevision.a);
final Uint8List _b = buildDrawingRevision(DrawingRevision.b);

Future<void> _pumpUntil(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 600 && !done(); i++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(done(), isTrue, reason: 'still waiting');
}

String _position(WidgetTester tester) =>
    tester.widget<Text>(_key('pdf-compare-position')).data!;

Future<PdfComparisonController> _open(
  WidgetTester tester, {
  Uint8List? before,
  Uint8List? after,
  PdfComparisonMode mode = PdfComparisonMode.overlay,
  Size size = const Size(1280, 800),
  TextDirection direction = TextDirection.ltr,
  double textScale = 1,
  bool finish = true,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(MaterialApp(
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: Directionality(textDirection: direction, child: child!),
    ),
    home: Scaffold(
      body: PdfComparisonView(
        before: before ?? _a,
        after: after ?? _b,
        beforeName: 'Plan rev A.pdf',
        afterName: 'Plan rev B.pdf',
        initialMode: mode,
      ),
    ),
  ));
  await tester.pump();
  if (_key('pdf-diff-list').evaluate().isEmpty &&
      find.byType(PdfDiffNavigatorPanel).evaluate().isEmpty) {
    await tester.tap(_key('pdf-compare-list'));
    await tester.pump();
  }
  final controller = tester
      .widget<PdfDiffNavigatorPanel>(find.byType(PdfDiffNavigatorPanel))
      .controller;
  if (finish) await _pumpUntil(tester, () => controller.isComplete);
  await tester.pump();
  return controller;
}

void main() {
  setUpAll(loadSystemFonts);

  testWidgets('opens on the whole sheet with every change listed',
      (tester) async {
    final c = await _open(tester);
    expect(_position(tester), '${c.changes.length} changes');
    expect(c.currentChange, -1);
    expect(_key('pdf-diff-change-0'), findsOneWidget);
    expect(find.text('LIFT'), findsOneWidget);
  });

  testWidgets('buttons and keys step through and wrap', (tester) async {
    final c = await _open(tester);
    final n = c.changes.length;
    await tester.tap(_key('pdf-compare-next'));
    await tester.pumpAndSettle();
    expect(_position(tester), startsWith('1 / $n'));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
    await tester.pumpAndSettle();
    expect(_position(tester), startsWith('2 / $n'));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
    await tester.pumpAndSettle();
    expect(_position(tester), startsWith('$n / $n'));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(_position(tester), startsWith('$n / $n'),
        reason: 'Ctrl+N belongs to the host');
  });

  testWidgets('a step brings the change into view with room around it',
      (tester) async {
    final c = await _open(tester);
    final viewer = tester.widget<PdfViewer>(find.byType(PdfViewer)).controller!;
    c.goToChange(c.changes.indexWhere((e) => e.label == 'LIFT'));
    await tester.pumpAndSettle();
    final seen = viewer.visiblePageRegion(0)!;
    final at = c.changes[c.currentChange].afterBounds!;
    final page = PdfDocument.open(_b).page(0).cropBox;
    expect(seen.width, lessThan(.9), reason: 'closer than the whole sheet');
    expect(seen.left, lessThan((at.left - 30) / page.width));
    expect(seen.right, greaterThan((at.right + 30) / page.width));
  });

  testWidgets('the legend hides a kind from the list and the stops',
      (tester) async {
    final c = await _open(tester);
    final all = c.shownChanges.length;
    await tester.tap(_key('pdf-compare-show-deleted'));
    await tester.pumpAndSettle();
    expect(c.shownChanges.length, lessThan(all));
    expect(find.text('STORE'), findsNothing);
    await tester.tap(_key('pdf-compare-show-deleted'));
    await tester.pumpAndSettle();
    expect(find.text('STORE'), findsOneWidget);
  });

  testWidgets('panes carry the file names, and swap trades them',
      (tester) async {
    var c = await _open(tester, mode: PdfComparisonMode.sideBySide);
    Finder named(String pane, String name) => find.ancestor(
        of: _key('pdf-compare-$pane'),
        matching: find.ancestor(
            of: find.textContaining(name), matching: find.byType(Column)));
    expect(named('before', 'Plan rev A'), findsWidgets);
    expect(tester.getCenter(find.textContaining('Plan rev A')).dx,
        lessThan(tester.getCenter(find.textContaining('Plan rev B')).dx));
    await tester.tap(_key('pdf-compare-swap'));
    await tester.pump();
    c = tester
        .widget<PdfDiffNavigatorPanel>(find.byType(PdfDiffNavigatorPanel))
        .controller;
    await _pumpUntil(tester, () => c.isComplete);
    expect(tester.getCenter(find.textContaining('Plan rev A')).dx,
        greaterThan(tester.getCenter(find.textContaining('Plan rev B')).dx));
    expect(c.changes.firstWhere((e) => e.label == 'LIFT').kind,
        PdfDiffChangeKind.deleted,
        reason: 'seen from the other side, the lift was taken out');
  });

  testWidgets('nudging lines the sheet up by hand, and Esc backs out',
      (tester) async {
    final c = await _open(tester);
    await tester.tap(_key('pdf-compare-line-up'));
    await tester.pump();
    expect(_key('pdf-compare-align-bar'), findsOneWidget);
    await tester.tap(_key('pdf-compare-nudge-right'));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(_key('pdf-compare-align-bar'), findsNothing);
    expect(c.alignmentOf(0), PdfPageAlignment.identity);

    await tester.tap(_key('pdf-compare-line-up'));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    await tester.tap(_key('pdf-compare-align-done'));
    await tester.pump();
    expect(c.alignmentOf(0).dx, .5);
    expect(c.alignmentOf(0).dy, 5);
    expect(c.isAlignedByHand(0), isTrue);
    await _pumpUntil(tester, () => c.isComplete);
  });

  testWidgets('picking two points on each sheet lines them up', (tester) async {
    final c = await _open(tester,
        after:
            buildDrawingRevision(DrawingRevision.b, scale: .95, dx: 20, dy: 15),
        finish: false);
    await tester.tap(_key('pdf-compare-line-up'));
    await tester.pump();
    await tester.tap(_key('pdf-compare-pick'));
    await tester.pumpAndSettle();
    expect(_key('pdf-compare-before'), findsOneWidget);
    expect(
        find.descendant(
            of: _key('pdf-compare-pick-before'),
            matching: find.byWidgetPredicate(
                (w) => w is GestureDetector && !w.excludeFromSemantics)),
        findsNothing,
        reason: 'a tap from a screen reader has no position');
    for (final (x, y) in [(400.0, 700.0), (900.0, 500.0)]) {
      for (final (pane, px, py) in [
        ('before', x, y),
        ('after', x * .95 + 20, y * .95 + 15)
      ]) {
        final box = tester.getRect(_key('pdf-compare-pick-$pane'));
        await tester.tapAt(box.topLeft +
            Offset(px / 1191 * box.width, (842 - py) / 842 * box.height));
        // past the wait for a second tap
        await tester.pump(const Duration(milliseconds: 400));
      }
    }
    await _pumpUntil(
        tester,
        () =>
            _key('pdf-compare-align-done').evaluate().isNotEmpty &&
            tester
                    .widget<FilledButton>(_key('pdf-compare-align-done'))
                    .onPressed !=
                null);
    await tester.tap(_key('pdf-compare-align-done'));
    await tester.pump();
    expect(c.alignmentOf(0).scale, closeTo(.95, .002));
    await _pumpUntil(tester, () => c.isComplete);
    expect(c.changes.length, inInclusiveRange(5, 12));
  });

  testWidgets('a removed sheet says so over the overlay', (tester) async {
    final c = await _open(tester,
        before:
            buildDrawingRevision(DrawingRevision.a, sheets: 3, insertedAt: 1),
        after: buildDrawingRevision(DrawingRevision.a, sheets: 3));
    c.goToChange(
        c.changes.indexWhere((e) => e.kind == PdfDiffChangeKind.pageRemoved));
    await tester.pump();
    final notice = _key('pdf-compare-missing-page');
    expect(notice, findsOneWidget);
    await tester
        .tap(find.descendant(of: notice, matching: find.byType(TextButton)));
    await tester.pumpAndSettle();
    expect(_key('pdf-compare-before'), findsOneWidget);
    expect(notice, findsNothing);
  });

  testWidgets('every sheet gets its picture when one was put in between',
      (tester) async {
    await _open(tester,
        before: buildDrawingRevision(DrawingRevision.a, sheets: 3),
        after:
            buildDrawingRevision(DrawingRevision.b, sheets: 3, insertedAt: 1),
        size: const Size(1000, 1200));
    int pictures() => find
        .byWidgetPredicate(
            (w) => w is RawImage && w.image != null && w.fit == BoxFit.fill)
        .evaluate()
        .length;
    await _pumpUntil(tester, () => pictures() >= 2);
    await _pumpUntil(
        tester, () => _key('pdf-compare-waiting').evaluate().isEmpty);
  });

  testWidgets('no differences reads as none, and stepping is off',
      (tester) async {
    await _open(tester, after: _a);
    expect(
        tester.widget<IconButton>(_key('pdf-compare-next')).onPressed, isNull);
    expect(find.text('No differences between the two documents'), findsWidgets);
  });

  testWidgets('leaving part way through leaves nothing running',
      (tester) async {
    await _open(tester,
        before: buildDrawingRevision(DrawingRevision.a, sheets: 6),
        after: buildDrawingRevision(DrawingRevision.b,
            sheets: 6, revisedSheets: {0, 1, 2, 3, 4, 5}),
        finish: false);
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)));
    expect(tester.takeException(), isNull);
  });

  group('small and large', () {
    testWidgets('on a phone the list lies over the sheet and closes on a tap',
        (tester) async {
      final c = await _open(tester, size: const Size(390, 780));
      expect(_key('pdf-diff-change-0'), findsOneWidget);
      await tester.tap(_key('pdf-diff-change-0'));
      await tester.pumpAndSettle();
      expect(_key('pdf-diff-change-0'), findsNothing);
      expect(c.currentChange, 0);
    });

    for (final (name, size, direction, scale) in [
      ('phone', const Size(360, 740), TextDirection.ltr, 1.0),
      ('phone with large text', const Size(360, 740), TextDirection.ltr, 2.0),
      ('tablet with large text', const Size(800, 1000), TextDirection.ltr, 2.0),
      ('right to left', const Size(1280, 800), TextDirection.rtl, 1.0),
    ]) {
      testWidgets('every part fits: $name', (tester) async {
        await _open(tester,
            size: size, direction: direction, textScale: scale, finish: false);
        // an overflow would fail the test
        for (final target in ['pdf-compare-prev', 'pdf-compare-next']) {
          final box = tester.getSize(_key(target));
          expect(box.height, greaterThanOrEqualTo(40));
          expect(box.width, greaterThanOrEqualTo(40));
        }
        if (_key('pdf-compare-line-up').evaluate().isEmpty) {
          await tester.tap(_key('pdf-compare-more'));
          await tester.pumpAndSettle();
        }
        await tester.tap(_key('pdf-compare-line-up'));
        await tester.pumpAndSettle();
        expect(_key('pdf-compare-align-bar'), findsOneWidget);
        await tester.tap(_key('pdf-compare-pick'));
        await tester.pumpAndSettle();
        await tester.tap(_key('pdf-compare-pick-cancel'));
        await tester.pumpAndSettle();
      });
    }
  });

  testWidgets('a mouse press on the sheet keeps the keys working',
      (tester) async {
    final c = await _open(tester);
    await tester.tapAt(tester.getCenter(find.byType(PdfViewer)),
        kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
    await tester.pumpAndSettle();
    expect(c.currentChange, 0);
  });
}
