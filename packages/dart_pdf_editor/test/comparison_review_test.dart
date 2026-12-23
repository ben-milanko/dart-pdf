// What an independent review of drawing compare found, kept from coming back.
import 'dart:async';
import 'dart:typed_data';

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:dart_pdf_editor/src/comparison/page_identity.dart';
import 'package:dart_pdf_editor/src/ui_pause.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf_cos/pdf_cos.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:pdf_graphics/pdf_graphics.dart' show PdfCancelledException;
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';

import 'render_smoke_test.dart' show loadSystemFonts;

Finder _key(String key) => find.byKey(ValueKey(key));

/// A page that draws form XObjects called [names]; [forms] gives each one's
/// content. [extra] goes on the page, [annotation] is its only one.
PdfDocument _formPage(Map<String, String> forms,
    {Map<String, CosObject> extra = const {},
    Map<String, CosObject>? annotation}) {
  final builder = CosDocumentBuilder();
  CosReference stream(String content, [Map<String, CosObject>? entries]) {
    final bytes = Uint8List.fromList(content.codeUnits);
    return builder.add(CosStream(
        CosDictionary({...?entries, 'Length': CosInteger(bytes.length)}),
        bytes));
  }

  CosArray box() => CosArray([
        for (final v in [0, 0, 300, 300]) CosInteger(v)
      ]);
  final pages = CosDictionary({'Type': const CosName('Pages')});
  final pagesRef = builder.add(pages);
  final page = builder.add(CosDictionary({
    'Type': const CosName('Page'),
    'Parent': pagesRef,
    'MediaBox': box(),
    'Contents': stream(forms.keys.map((n) => '/$n Do').join('\n')),
    'Resources': CosDictionary({
      'XObject': CosDictionary({
        for (final MapEntry(:key, :value) in forms.entries)
          key: stream(value, {
            'Type': const CosName('XObject'),
            'Subtype': const CosName('Form'),
            'BBox': box(),
          })
      }),
    }),
    if (annotation != null)
      'Annots': CosArray([builder.add(CosDictionary(annotation))]),
    ...extra,
  }));
  pages.entries['Kids'] = CosArray([page]);
  pages.entries['Count'] = const CosInteger(1);
  return PdfDocument.open(builder.build(
      root: builder.add(CosDictionary(
          {'Type': const CosName('Catalog'), 'Pages': pagesRef}))));
}

Uint8List _without(Uint8List pdf, int page) =>
    (PdfEditor(PdfDocument.open(pdf))..removePage(page)).save();

Uint8List _pages(List<String> texts) {
  final builder = CosDocumentBuilder();
  final font = builder.add(CosDictionary({
    'Type': const CosName('Font'),
    'Subtype': const CosName('Type1'),
    'BaseFont': const CosName('Helvetica'),
  }));
  final pages = CosDictionary({'Type': const CosName('Pages')});
  final pagesRef = builder.add(pages);
  pages.entries['Kids'] = CosArray([
    for (final text in texts)
      builder.add(CosDictionary({
        'Type': const CosName('Page'),
        'Parent': pagesRef,
        'MediaBox': CosArray([
          for (final v in [0, 0, 400, 300]) CosInteger(v)
        ]),
        'Contents': () {
          final bytes = Uint8List.fromList(
              'BT /F1 9 Tf 20 200 Td ($text) Tj ET'.codeUnits);
          return builder.add(CosStream(
              CosDictionary({'Length': CosInteger(bytes.length)}), bytes));
        }(),
        'Resources': CosDictionary({
          'Font': CosDictionary({'F1': font})
        }),
      }))
  ]);
  pages.entries['Count'] = CosInteger(texts.length);
  return builder.build(
      root: builder.add(CosDictionary(
          {'Type': const CosName('Catalog'), 'Pages': pagesRef})));
}

List<(int?, int?)> _pairsOf(Uint8List before, Uint8List after) {
  final c = PdfComparisonController(
      before: PdfDocument.open(before), after: PdfDocument.open(after))
    ..build();
  addTearDown(c.dispose);
  return [for (final p in c.pairs) (p.beforeIndex, p.afterIndex)];
}

Future<void> _pumpUntil(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 900 && !done(); i++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(done(), isTrue, reason: 'still waiting');
}

Future<PdfComparisonController> _open(
  WidgetTester tester, {
  required Uint8List before,
  required Uint8List after,
  PdfComparisonMode mode = PdfComparisonMode.overlay,
  Size size = const Size(1280, 800),
  bool finish = true,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: PdfComparisonView(
        before: before,
        after: after,
        beforeName: 'Plan rev A.pdf',
        afterName: 'Plan rev B.pdf',
        initialMode: mode,
      ),
    ),
  ));
  await tester.pump();
  final wasShut = find.byType(PdfDiffNavigatorPanel).evaluate().isEmpty;
  if (wasShut) {
    await tester.tap(_key('pdf-compare-list'));
    await tester.pump();
  }
  final c = tester
      .widget<PdfDiffNavigatorPanel>(find.byType(PdfDiffNavigatorPanel))
      .controller;
  if (wasShut) {
    await tester.tap(_key('pdf-compare-list'));
    await tester.pump();
  }
  if (finish) await _pumpUntil(tester, () => c.isComplete);
  await tester.pump();
  return c;
}

PdfViewerController _pane(WidgetTester tester, String key) =>
    tester.widget<PdfViewer>(_key('pdf-compare-$key')).controller!;

String _position(WidgetTester tester) =>
    tester.widget<Text>(_key('pdf-compare-position')).data!;

String? _message(WidgetTester tester) {
  final found = _key('pdf-compare-message');
  return found.evaluate().isEmpty ? null : tester.widget<Text>(found).data;
}

void main() {
  setUpAll(loadSystemFonts);

  group('identical pages', () {
    test('a form that differs is seen whatever it is called', () {
      for (final name in const [
        'A', 'B', 'P', 'AA', 'Dest', 'Parent', 'Popup', 'Thumb', 'Fm0', //
      ]) {
        bool same(String after) => pdfPagesAreIdentical(
            _formPage({name: '10 10 50 50 re S'}).page(0),
            _formPage({name: after}).page(0));
        expect(same('10 10 50 50 re S'), isTrue, reason: name);
        expect(same('10 10 90 50 re S'), isFalse, reason: name);
      }
    });

    test('what does not show on the page is still left out', () {
      Map<String, CosObject> note(String target) => {
            'Type': const CosName('Annot'),
            'Subtype': const CosName('Link'),
            'Rect': CosArray([
              for (final v in [0, 0, 9, 9]) CosInteger(v)
            ]),
            'A': CosDictionary({
              'URI': CosString(Uint8List.fromList(target.codeUnits)),
            }),
          };
      const form = {'Fm0': '10 10 50 50 re S'};
      expect(
          pdfPagesAreIdentical(
              _formPage(form,
                      extra: {'StructParents': const CosInteger(1)},
                      annotation: note('one'))
                  .page(0),
              _formPage(form,
                      extra: {'StructParents': const CosInteger(2)},
                      annotation: note('two'))
                  .page(0)),
          isTrue);
    });
  });

  group('pairing sets of the same length', () {
    final before = buildDrawingRevision(DrawingRevision.a, sheets: 6);

    test('one sheet out and one in are found, and the rest stay together', () {
      final after = _without(
          buildDrawingRevision(DrawingRevision.b,
              sheets: 6, revisedSheets: {3}, insertedAt: 5),
          1);
      expect(PdfDocument.open(after).pageCount, 6);
      expect(_pairsOf(before, after),
          [(0, 0), (1, null), (2, 1), (3, 2), (4, 3), (null, 4), (5, 5)]);
    });

    test('sheets with nothing but labels of their own pair up too', () {
      String sheet(int n) => [
            'TRACK LAYOUT PLAN SIG-000$n',
            for (var i = 0; i < 12; i++) 'SIG ${n * 37 + i * 101}.${n}7$i'
          ].join(' ');
      expect(
          _pairsOf(
              _pages([
                for (final n in const [1, 2, 3, 4, 5]) sheet(n)
              ]),
              _pages([
                for (final n in const [1, 3, 4, 5, 6]) sheet(n)
              ])),
          [(0, 0), (1, null), (2, 1), (3, 2), (4, 3), (null, 4)]);
    });

    test('the first sheets are listed before a long set is read', () async {
      PdfUiPause.debugSlice = Duration.zero;
      addTearDown(() => PdfUiPause.debugSlice = null);
      final c = PdfComparisonController(
          before: PdfDocument.open(before),
          after: PdfDocument.open(buildDrawingRevision(DrawingRevision.b,
              sheets: 6, revisedSheets: {0, 1, 2, 3, 4, 5})),
          compareDrawings: false);
      addTearDown(c.dispose);
      final sizes = <int>[];
      c.addListener(
          () => sizes.add({for (final e in c.changes) e.displayPage}.length));
      await c.buildPaced();
      expect(sizes.first, 1);
      expect(sizes.toSet(), containsAll([1, 2, 3]));
      expect(sizes.last, 6);
    });

    test('scans and sheets that read alike keep their places', () {
      const straight = [(0, 0), (1, 1), (2, 2), (3, 3)];
      // no words at all
      expect(
          _pairsOf(
              buildDrawingRevision(DrawingRevision.a, sheets: 4, text: false),
              buildDrawingRevision(DrawingRevision.b,
                  sheets: 4, text: false, revisedSheets: {0, 1, 2, 3})),
          straight);
      const block = 'General notes for all sheets do not scale in millimetres';
      // the same words on every sheet but a plot time that never repeats
      expect(
          _pairsOf(_pages([for (var i = 0; i < 4; i++) '$block 10:0$i']),
              _pages([for (var i = 0; i < 4; i++) '$block 14:3$i'])),
          straight);
      // and one stray label that was on the next sheet before
      expect(
          _pairsOf(
              _pages([for (var i = 0; i < 4; i++) '$block X$i Y$i']),
              _pages([
                for (final own in const ['X0', 'X1 X2', 'X2 Y2', 'Y3'])
                  '$block $own'
              ])),
          straight);
      // all of it rewritten
      expect(
          _pairsOf(_pages(['one two three', 'four five six']),
              _pages(['red green blue', 'black white grey'])),
          [(0, 0), (1, 1)]);
    });
  });

  group('keeping the place', () {
    final before = buildDrawingRevision(DrawingRevision.a, sheets: 5);
    final after =
        buildDrawingRevision(DrawingRevision.b, sheets: 5, revisedSheets: {2});

    testWidgets('switching between the modes', (tester) async {
      final c = await _open(tester, before: before, after: after);
      c.goToChange(c.changes.indexWhere((e) => e.label == 'LIFT'));
      await tester.pumpAndSettle();
      final zoom = _pane(tester, 'overlay').captureViewport()!.zoom;
      expect(zoom, greaterThan(1.2));
      final bounds = c.changes[c.currentChange].afterBounds!;
      final lift = Offset((bounds.left + bounds.right) / 2 / 1191,
          1 - (bounds.top + bounds.bottom) / 2 / 842);
      void isOn(String pane) {
        final viewer = _pane(tester, pane);
        expect(viewer.currentPage, 2, reason: pane);
        expect(viewer.captureViewport()!.zoom, closeTo(zoom, .1));
        final seen = viewer.visiblePageRegion(2)!;
        expect(seen.contains(lift), isTrue, reason: '$pane $seen $lift');
        expect(seen.center.dx, closeTo(lift.dx, .05), reason: pane);
      }

      await tester.tap(find.text('Side by side'));
      await tester.pumpAndSettle();
      isOn('before');
      isOn('after');
      await tester.tap(find.text('Overlay'));
      await tester.pumpAndSettle();
      isOn('overlay');
      expect(_pane(tester, 'overlay').visiblePageRegion(2)!.center.dy,
          closeTo(lift.dy, .05));
    });

    for (final (size, page) in const [
      (Size(1280, 800), 2),
      (Size(1280, 800), 4),
      (Size(390, 780), 2),
      (Size(390, 780), 4),
    ]) {
      testWidgets('lining up and picking on page $page, ${size.width}',
          (tester) async {
        final c = await _open(tester,
            before: before,
            after: after,
            mode: PdfComparisonMode.sideBySide,
            size: size);
        void isOn(String pane) => expect(
            _pane(tester, pane).visiblePageRegion(page)?.height,
            greaterThan(.8),
            reason: '$pane ${_pane(tester, pane).captureViewport()}');
        unawaited(_pane(tester, 'after').jumpToPage(page));
        await tester.pumpAndSettle();
        if (_key('pdf-compare-line-up').evaluate().isEmpty) {
          await tester.tap(_key('pdf-compare-more'));
          await tester.pumpAndSettle();
        }
        await tester.tap(_key('pdf-compare-line-up'));
        await tester.pumpAndSettle();
        isOn('overlay');
        await tester.tap(_key('pdf-compare-pick'));
        await tester.pumpAndSettle();
        for (final pane in const ['before', 'after']) {
          isOn(pane);
          expect(_key('pdf-compare-pick-$pane'), findsOneWidget);
        }
        // a tap on each takes
        for (final pane in const ['before', 'after']) {
          final seen = tester
              .getRect(_key('pdf-compare-$pane'))
              .intersect(tester.getRect(_key('pdf-compare-pick-$pane')));
          await tester.tapAt(seen.center);
          await tester.pump(const Duration(milliseconds: 400));
        }
        expect(tester.widget<Text>(_key('pdf-compare-align-status')).data,
            startsWith('Point 2'));
        await tester.tap(_key('pdf-compare-pick-cancel'));
        await tester.pumpAndSettle();
        isOn('overlay');
        await tester.tap(_key('pdf-compare-align-cancel'));
        await tester.pumpAndSettle();
        isOn('after');
        expect(c.isAlignedByHand(page), isFalse);
      });
    }
  });

  group('side by side round a sheet only one set has', () {
    for (final removed in const [false, true]) {
      testWidgets(removed ? 'removed' : 'added', (tester) async {
        final longer = buildDrawingRevision(DrawingRevision.b,
            sheets: 4, revisedSheets: {2}, insertedAt: 2);
        final shorter = buildDrawingRevision(DrawingRevision.a, sheets: 4);
        final c = await _open(tester,
            before: removed ? longer : shorter,
            after: removed ? shorter : longer,
            mode: PdfComparisonMode.sideBySide,
            // tall, so that two or three sheets show at once
            size: const Size(1280, 1000));
        final before = _pane(tester, 'before'), after = _pane(tester, 'after');
        for (var i = 0; i < c.changes.length; i++) {
          c.goToChange(i);
          await tester.pumpAndSettle();
          final change = c.changes[i];
          if (change.beforePage == null || change.afterPage == null) {
            // the sheet that was next to it, not wherever the pane was left
            final other = change.beforePage == null ? before : after;
            expect(other.visiblePageRegion(2) ?? other.visiblePageRegion(1),
                isNotNull);
            continue;
          }
          final p = tester.getRect(_key('pdf-compare-before'));
          final q = tester.getRect(_key('pdf-compare-after'));
          Offset spot(PdfViewerController v, int page, Size view) {
            final seen = v.visiblePageRegion(page);
            expect(seen, isNotNull, reason: '$i: the changed sheet shows');
            return seen!.center;
          }

          expect(
              (spot(before, change.beforePage!, p.size) -
                      spot(after, change.afterPage!, q.size))
                  .distance,
              lessThan(.02),
              reason: 'change $i ${change.kind} ${change.label}');
        }
      });
    }
  });

  group('what the overlay and its bar say', () {
    final a = buildDrawingRevision(DrawingRevision.a);
    final b = buildDrawingRevision(DrawingRevision.b);

    for (final size in const [Size(1280, 800), Size(360, 740)]) {
      testWidgets('which file is which, ${size.width}', (tester) async {
        await _open(tester, before: a, after: b, size: size, finish: false);
        expect(find.textContaining('Plan rev A.pdf').hitTestable(),
            findsOneWidget);
        expect(find.textContaining('Plan rev B.pdf').hitTestable(),
            findsOneWidget);
        expect(find.text('Before').hitTestable(), findsOneWidget);
        await tester.pump(const Duration(seconds: 1));
      });
    }

    testWidgets('hiding every kind is not the same as no changes',
        (tester) async {
      await _open(tester, before: a, after: b);
      for (final kind in const ['inserted', 'deleted', 'replaced']) {
        await tester.ensureVisible(_key('pdf-compare-show-$kind'));
        await tester.tap(_key('pdf-compare-show-$kind'));
        await tester.pump();
      }
      expect(_position(tester), isNot('No changes'));
      expect(_message(tester), 'All changes hidden');
      expect(find.text('0 changes'), findsNothing);
    });

    for (final size in const [Size(1280, 800), Size(390, 780)]) {
      testWidgets('a page that failed is not no changes, ${size.width}',
          (tester) async {
        final c = await _open(tester, before: a, after: a, size: size);
        expect(_position(tester), 'No changes');
        c.debugFailPair(0);
        await tester.pump();
        expect(_position(tester), isNot('No changes'));
        expect(_message(tester), 'Page 1 could not be compared');
      });

      testWidgets('a failure beside changes shows, ${size.width}',
          (tester) async {
        final c = await _open(tester,
            before: buildDrawingRevision(DrawingRevision.a, sheets: 2),
            after: buildDrawingRevision(DrawingRevision.b, sheets: 2),
            size: size);
        expect(_message(tester), isNull);
        c.debugFailPair(1);
        await tester.pump();
        expect(_position(tester), endsWith('changes'));
        expect(_message(tester), 'Page 2 could not be compared');
      });
    }

    testWidgets('lining up can be called off with a button', (tester) async {
      final c =
          await _open(tester, before: a, after: b, size: const Size(390, 780));
      final was = c.alignmentOf(0);
      await tester.tap(_key('pdf-compare-more'));
      await tester.pumpAndSettle();
      await tester.tap(_key('pdf-compare-line-up'));
      await tester.pumpAndSettle();
      await tester.tap(_key('pdf-compare-nudge-right'));
      await tester.pump();
      await tester.tap(_key('pdf-compare-align-cancel'));
      await tester.pumpAndSettle();
      expect(_key('pdf-compare-align-bar'), findsNothing);
      expect(c.alignmentOf(0), was);
      expect(c.isAlignedByHand(0), isFalse);
    });
  });

  group('while a set is still being paired', () {
    final six = buildDrawingRevision(DrawingRevision.a, sheets: 6);
    // the same number of sheets, all but one of them a place further on
    final added = _without(
        buildDrawingRevision(DrawingRevision.b, sheets: 6, insertedAt: 0), 6);
    final removed =
        _without(buildDrawingRevision(DrawingRevision.b, sheets: 6), 0);

    setUp(() => PdfUiPause.debugSlice = Duration.zero);
    tearDown(() => PdfUiPause.debugSlice = null);

    List<(int?, int?)> byHand(PdfComparisonController c) => [
          for (final (i, p) in c.pairs.indexed)
            if (c.isAlignedByHand(i)) (p.beforeIndex, p.afterIndex)
        ];

    for (final (name, after, pair) in [
      ('added', added, (0, 1)),
      ('removed', removed, (1, 0)),
    ]) {
      testWidgets('lining up reaches the right sheet, first one $name',
          (tester) async {
        final c = await _open(tester, before: six, after: after, finish: false);
        expect(c.pairForBeforePage(0), c.pairForAfterPage(0));
        await tester.tap(_key('pdf-compare-line-up'));
        await tester.pump();
        await _pumpUntil(tester, () => c.isComplete);
        expect(tester.takeException(), isNull);
        expect(c.pairForBeforePage(0), isNot(c.pairForAfterPage(0)));
        if (_key('pdf-compare-align-bar').evaluate().isEmpty) {
          await tester.tap(_key('pdf-compare-line-up'));
          await tester.pumpAndSettle();
        }
        await tester.tap(_key('pdf-compare-nudge-right'));
        await tester.pump();
        await tester.tap(_key('pdf-compare-align-done'));
        await _pumpUntil(tester, () => c.isComplete);
        expect(tester.takeException(), isNull);
        expect(byHand(c), [pair]);
      });
    }

    testWidgets('lining up does not land on the sheet next to it',
        (tester) async {
      // the second sheet gone and one added near the end, read at the seventh
      final c = await _open(tester,
          before: buildDrawingRevision(DrawingRevision.a, sheets: 9),
          after: _without(
              buildDrawingRevision(DrawingRevision.b,
                  sheets: 9, revisedSheets: const {}, insertedAt: 8),
              1),
          finish: false);
      expect(c.before.pageCount, c.after.pageCount);
      unawaited(_pane(tester, 'overlay').jumpToPage(6));
      await tester.pumpAndSettle();
      await tester.tap(_key('pdf-compare-line-up'));
      await tester.pump();
      await _pumpUntil(tester, () => c.isComplete);
      if (_key('pdf-compare-align-bar').evaluate().isEmpty) {
        await tester.tap(_key('pdf-compare-line-up'));
        await tester.pumpAndSettle();
      }
      for (var i = 0; i < 9; i++) {
        await tester.tap(_key('pdf-compare-nudge-right'));
        await tester.pump();
      }
      await tester.tap(_key('pdf-compare-align-done'));
      await _pumpUntil(tester, () => c.isComplete);
      expect(byHand(c), [(7, 6)]);
      expect({for (final e in c.changes) e.afterPage}, isNot(contains(5)));
    });

    testWidgets('lining up waits on a phone too', (tester) async {
      final c = await _open(tester,
          before: six,
          after: removed,
          size: const Size(390, 780),
          finish: false);
      PopupMenuItem<VoidCallback> item() =>
          tester.widget(_key('pdf-compare-line-up'));
      await tester.tap(_key('pdf-compare-more'));
      await tester.pump(const Duration(seconds: 1));
      expect(item().enabled, isFalse);
      await tester.tapAt(const Offset(20, 700));
      await _pumpUntil(tester, () => c.isComplete);
      await tester.pumpAndSettle();
      await tester.tap(_key('pdf-compare-more'));
      await tester.pumpAndSettle();
      expect(item().enabled, isTrue);
    });

    testWidgets('side by side moves to the sheet it was paired with',
        (tester) async {
      final c = await _open(tester,
          before: six,
          after: removed,
          mode: PdfComparisonMode.sideBySide,
          finish: false);
      unawaited(_pane(tester, 'after').jumpToPage(2));
      await tester.pumpAndSettle();
      expect(_pane(tester, 'before').visiblePageRegion(2), isNotNull);
      await _pumpUntil(tester, () => c.isComplete);
      await tester.pumpAndSettle();
      final before = _pane(tester, 'before').visiblePageRegion(3);
      final after = _pane(tester, 'after').visiblePageRegion(2);
      expect(before, isNotNull);
      expect((before!.center - after!.center).distance, lessThan(.02));
    });

    testWidgets('a hand line-up outlives a swap in a set that shifted',
        (tester) async {
      final c = await _open(tester, before: six, after: removed);
      final at = c.pairForAfterPage(2);
      expect(c.pairs[at].beforeIndex, 3);
      final moved = PdfPageAlignment(dx: 12, dy: 5);
      c.setAlignment(at, moved);
      await _pumpUntil(tester, () => c.isComplete);
      await tester.tap(_key('pdf-compare-swap'));
      await tester.pump();
      final now = tester
          .widget<PdfDiffNavigatorPanel>(find.byType(PdfDiffNavigatorPanel))
          .controller;
      expect(now, isNot(same(c)));
      await _pumpUntil(tester, () => now.isComplete);
      expect(byHand(now), [(2, 3)]);
      expect(now.alignmentOf(now.pairForAfterPage(3)), moved.inverse);
    });

    testWidgets('a picture asked for before is never of other sheets',
        (tester) async {
      final c = PdfComparisonController(
          before: PdfDocument.open(six), after: PdfDocument.open(removed));
      addTearDown(c.dispose);
      await tester.runAsync(() async {
        Future<Object?> outcome(int pair) =>
            c.pixelDiff(pair).then<Object?>((d) => d, onError: (Object e) => e);
        final first = outcome(3), queued = outcome(4);
        c.build();
        expect(await first, isA<PdfCancelledException>());
        expect(await queued, isA<PdfCancelledException>());
      });
    });
  });

  group('points picked wrong', () {
    test('a sheet blown up or shrunk out of all reason is refused', () async {
      final c = PdfComparisonController(
          before: PdfDocument.open(buildDrawingRevision(DrawingRevision.a)),
          after: PdfDocument.open(buildDrawingRevision(DrawingRevision.b)));
      addTearDown(c.dispose);
      Future<PdfPageAlignment?> pick(double apart, double becomes) =>
          c.alignmentFromPoints(0,
              before1: (100, 100),
              after1: (100, 100),
              before2: (100 + apart, 100),
              after2: (100 + becomes, 100));
      expect(await pick(10, 985), isNull);
      expect(await pick(985, 10), isNull);
      expect(await pick(900, 900), isNotNull);
    });

    test('a sheet laid over larger stays within the pixels allowed', () async {
      final page =
          PdfDocument.open(buildDrawingRevision(DrawingRevision.a)).page(0);
      final diff = await PdfPageComparison.comparePages(page, page,
          alignment: const PdfPageAlignment.raw(6, 0, 0, 0),
          maxPixels: 1 << 20);
      expect(diff.pixels.totalPixels, lessThanOrEqualTo((1 << 20) + 9000));
      // and says where things are in the same points as ever
      expect(diff.pixelRatio, closeTo(.17, .02));
    });
  });
}
