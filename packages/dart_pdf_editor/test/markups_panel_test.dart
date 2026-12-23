import 'dart:convert';
import 'dart:ui' show PointerDeviceKind;

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:dart_pdf_editor/src/editing/markup_list_source.dart';
import 'package:dart_pdf_editor/src/shell_chrome.dart';
import 'package:dart_pdf_editor/src/ui_pause.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';
import 'package:shared_preferences/shared_preferences.dart';

// CheckboxMenuButton hands its key down to the button it builds: take one
Finder key(String key) => find.byKey(ValueKey('pdf-markups-$key')).first;
Finder none(String key) => find.byKey(ValueKey('pdf-markups-$key'));

void main() {
  late PdfEditingController editing;
  late PdfViewerController viewer;
  late List<String> exported;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    // a cold test process is slow enough to split even a small read
    PdfUiPause.debugSlice = const Duration(minutes: 1);
  });
  tearDown(() => PdfUiPause.debugSlice = null);

  /// The panel under a viewer, the way the editor docks it.
  Future<void> pump(
    WidgetTester tester, {
    Uint8List? bytes,
    Size size = const Size(1400, 900),
    PdfMarkupsExportCallback? onExport,
    bool export = true,
    Locale? locale,
    double textScale = 1,
    PdfEditingPreferences? preferences,
    PdfPanelDock dock = PdfPanelDock.bottom,
    bool bottomSheet = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    editing = PdfEditingController(bytes ?? buildMarkedUpDrawing(),
        preferences: preferences);
    viewer = PdfViewerController();
    exported = [];
    addTearDown(editing.dispose);
    addTearDown(viewer.dispose);
    final panel = PdfMarkupsPanel(
      controller: editing,
      viewerController: viewer,
      dock: dock,
      bottomSheet: bottomSheet,
      onExport: !export
          ? null
          : onExport ??
              (context, csv) => exported.add(utf8.decode(csv.sublist(3))),
    );
    final view = Expanded(
      child: PdfViewer(controller: viewer, editing: editing),
    );
    await tester.pumpWidget(MaterialApp(
      locale: locale,
      localizationsDelegates: DartPdfEditorLocalizations.localizationsDelegates,
      supportedLocales: DartPdfEditorLocalizations.supportedLocales,
      home: MediaQuery.withClampedTextScaling(
        minScaleFactor: textScale,
        maxScaleFactor: textScale,
        child: Scaffold(
          body: dock.isHorizontal
              ? Row(children: [view, panel])
              : Column(children: [
                  view,
                  if (bottomSheet)
                    SizedBox(height: 420, child: panel)
                  else
                    panel,
                ]),
        ),
      ),
    ));
    await tester.pump();
  }

  /// The rows on screen, top to bottom, as (page, slot).
  List<(int, int)> shown(WidgetTester tester) {
    final rows = <(double, (int, int))>[];
    for (final element in find.byWidgetPredicate((w) {
      final k = w.key;
      return k is ValueKey<String> && k.value.startsWith('pdf-markups-row-');
    }).evaluate()) {
      final parts = (element.widget.key! as ValueKey<String>).value.split('-');
      rows.add((
        tester.getTopLeft(find.byWidget(element.widget)).dy,
        (int.parse(parts[3]), int.parse(parts[4])),
      ));
    }
    rows.sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final row in rows) row.$2];
  }

  List<PdfMarkup> all() => PdfMarkup.of(editing.document);
  PdfMarkup markup(String comment) =>
      all().firstWhere((m) => m.comment.startsWith(comment));
  Finder rowOf(PdfMarkup m) => none('row-${m.pageIndex}-${m.slot}');
  String count(WidgetTester tester) => tester.widget<Text>(key('count')).data!;

  Future<void> filter(WidgetTester tester, String axis, String value) async {
    await tester.tap(key('filter-$axis'));
    await tester.pumpAndSettle();
    await tester.tap(key('filter-$axis-$value'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();
  }

  final desktop = TargetPlatformVariant.only(TargetPlatform.linux);

  group('table', () {
    testWidgets('lists every markup in page order', (tester) async {
      await pump(tester);
      expect(count(tester), '23 of 23');
      expect(shown(tester).first, (0, all().first.slot));
      expect(find.text('Cloud'), findsWidgets);
      expect(find.text('A-101'), findsWidgets);
      expect(find.text('26.46 m'), findsWidgets);
    }, variant: desktop);

    testWidgets('a heading sorts, then reverses, and is remembered',
        (tester) async {
      final preferences = PdfEditingPreferences();
      await pump(tester, preferences: preferences);
      await tester.tap(key('heading-modified'));
      await tester.pump();
      final oldest = shown(tester).first;
      await tester.tap(key('heading-modified'));
      await tester.pump();
      expect(shown(tester).first, isNot(oldest));
      expect(preferences.markupsSort.column, PdfMarkupColumn.modified);
      expect(preferences.markupsSort.ascending, isFalse);
      final dates = [
        for (final (page, slot) in shown(tester))
          all().firstWhere((m) => m.covers(page, slot)).modified!,
      ];
      expect(dates, [...dates]..sort((a, b) => b.compareTo(a)));
    }, variant: desktop);

    testWidgets('filters add up, show on their buttons and clear in one tap',
        (tester) async {
      await pump(tester);
      expect(none('filter-clear'), findsNothing);
      await filter(tester, 'type', PdfMarkup.cloud);
      expect(count(tester), '3 of 23');
      expect(find.text('Type: Cloud'), findsOneWidget);
      await filter(tester, 'author', 'Priya Nair');
      expect(count(tester), '2 of 23');
      await filter(tester, 'status', '${PdfReviewState.accepted}');
      expect(count(tester), '1 of 23');
      expect(shown(tester), hasLength(1));
      await tester.tap(key('filter-clear'));
      await tester.pump();
      expect(count(tester), '23 of 23');
      expect(none('filter-clear'), findsNothing);
    }, variant: desktop);

    testWidgets('several values of one filter, colour and page included',
        (tester) async {
      await pump(tester);
      await tester.tap(key('filter-color'));
      await tester.pumpAndSettle();
      await tester.tap(key('filter-color-${0xD32F2F}'));
      await tester.pumpAndSettle();
      // the menu stays open for the next one
      await tester.tap(key('filter-color-${0x1565C0}'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();
      expect(find.text('Color (2)'), findsOneWidget);
      expect(
          count(tester),
          '${all().where((m) => m.color == 0xD32F2F || m.color == 0x1565C0).length}'
          ' of 23');
      await tester.tap(key('filter-clear'));
      await tester.pump();
      await filter(tester, 'page', 'current');
      expect(count(tester), '11 of 23');
    }, variant: desktop);

    testWidgets('searches, says when nothing matches, and offers a way back',
        (tester) async {
      await pump(tester);
      await tester.enterText(key('search'), 'riser');
      await tester.pump();
      expect(count(tester), '1 of 23');
      await tester.enterText(key('search'), 'nothing says this');
      await tester.pump();
      expect(find.text('No markups match'), findsOneWidget);
      await tester.tap(key('no-matches-clear'));
      await tester.pump();
      expect(count(tester), '23 of 23');
      expect(find.text('nothing says this'), findsNothing);
    }, variant: desktop);

    testWidgets('columns turn off and on, down to the last one',
        (tester) async {
      final preferences = PdfEditingPreferences();
      await pump(tester, preferences: preferences);
      expect(none('heading-created'), findsNothing);
      await tester.tap(key('columns'));
      await tester.pumpAndSettle();
      await tester.tap(key('column-created'));
      await tester.tap(key('column-comment'));
      await tester.pumpAndSettle();
      expect(key('heading-created'), findsOneWidget);
      expect(none('heading-comment'), findsNothing);
      preferences.hiddenMarkupColumns = {...PdfMarkupColumn.values}
        ..remove(PdfMarkupColumn.type);
      await tester.pumpAndSettle();
      await tester.tap(key('column-type'));
      await tester.pumpAndSettle();
      expect(key('heading-type'), findsOneWidget);
    }, variant: desktop);

    testWidgets('page labels are not offered when the document has none',
        (tester) async {
      await pump(tester, bytes: buildManyMarkupsPdf(6, pages: 2));
      expect(key('heading-page'), findsOneWidget);
      expect(none('heading-pageLabel'), findsNothing);
    }, variant: desktop);

    testWidgets('an empty document says so and exports nothing',
        (tester) async {
      await pump(tester, bytes: buildMultiPagePdf(2));
      expect(find.text('No markups yet'), findsOneWidget);
      expect(tester.widget<IconButton>(key('export')).onPressed, isNull);
    }, variant: desktop);
  });

  group('with the page', () {
    testWidgets('a row opens and selects its markup', (tester) async {
      await pump(tester);
      final stair = markup('Stair needs');
      await tester.scrollUntilVisible(rowOf(stair), 80,
          scrollable: find.descendant(
              of: key('list'), matching: find.byType(Scrollable)));
      await tester.tap(rowOf(stair), kind: PointerDeviceKind.mouse);
      expect(editing.pendingFlash, isNotNull);
      await tester.pumpAndSettle();
      expect(editing.selectedAnnotationSlot, (2, stair.slot));
      expect(viewer.currentPage, 2);
      await tester.pump(const Duration(seconds: 5));
    }, variant: desktop);

    testWidgets('a locked markup opens without being selected', (tester) async {
      await pump(tester);
      final approved = markup('APPROVED');
      await tester.enterText(key('search'), 'approved');
      await tester.pump();
      await tester.tap(rowOf(approved), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(editing.hasAnnotationSelection, isFalse);
      expect(viewer.currentPage, 1);
      await tester.pump(const Duration(seconds: 5));
    }, variant: desktop);

    testWidgets('selecting on the page brings its row into view',
        (tester) async {
      await pump(tester);
      final note = markup('Check with');
      expect(rowOf(note), findsNothing);
      editing.selectAnnotation(2, note.slot);
      await tester.pump();
      await tester.pump();
      expect(rowOf(note).hitTestable(), findsOneWidget);
      expect(
          tester
              .getSemantics(rowOf(note))
              .flagsCollection
              .isSelected
              .toBoolOrNull(),
          isTrue);
    }, variant: desktop);

    testWidgets('control- and shift-click select several rows', (tester) async {
      await pump(tester);
      final rows = shown(tester);
      Finder at(int i) => key('row-${rows[i].$1}-${rows[i].$2}');
      await tester.tap(at(0), kind: PointerDeviceKind.mouse);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tap(at(2), kind: PointerDeviceKind.mouse);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(editing.selectedAnnotationSlots, [rows[0], rows[2]]);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.tap(at(4), kind: PointerDeviceKind.mouse);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(editing.selectedAnnotationSlots, rows.sublist(2, 5));
      await tester.pump(const Duration(seconds: 5));
    }, variant: desktop);

    testWidgets('arrows move the cursor and Enter opens it', (tester) async {
      await pump(tester);
      final rows = shown(tester);
      await tester.tap(key('row-${rows[0].$1}-${rows[0].$2}'),
          kind: PointerDeviceKind.mouse);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      // the cursor moves on its own; the page waits for Enter
      expect(editing.selectedAnnotationSlot, rows[0]);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(editing.selectedAnnotationSlot, rows[1]);
      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.pump();
      expect(shown(tester).last.$1, 2);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(viewer.currentPage, 2);
      await tester.pump(const Duration(seconds: 5));
    }, variant: desktop);

    testWidgets(
        'Escape closes a menu opened with the mouse and hands the '
        'arrow keys back to the rows', (tester) async {
      await pump(tester);
      final rows = shown(tester);
      await tester.tap(key('row-${rows[0].$1}-${rows[0].$2}'),
          kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      for (final (button, item) in [
        ('columns', 'column-type'),
        ('filter-type', 'filter-type-Cloud'),
        ('status-${rows[0].$1}-${rows[0].$2}', 'set-accepted'),
      ]) {
        await tester.tap(key(button), kind: PointerDeviceKind.mouse);
        await tester.pumpAndSettle();
        expect(none(item), findsWidgets, reason: button);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(none(item), findsNothing, reason: button);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(editing.selectedAnnotationSlot, rows[1]);
    }, variant: desktop);

    testWidgets('a menu can be worked from the keyboard', (tester) async {
      await pump(tester);
      await tester.tap(key('filter-status'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(count(tester), '1 of 23');
    }, variant: desktop);

    testWidgets('sizes and codes read left to right in an Arabic app',
        (tester) async {
      await pump(tester, locale: const Locale('ar'));
      TextDirection? of(String text) =>
          tester.widget<Text>(find.text(text).first).textDirection;
      expect(of('26.46 m'), TextDirection.ltr);
      expect(of('#D32F2F'), TextDirection.ltr);
      expect(
          of('Confirm slab set-down at the shower, 40 mm?'), TextDirection.ltr);
    }, variant: desktop);

    testWidgets('tabbing in shows where the keys start from', (tester) async {
      await pump(tester);
      Focus.of(tester.element(rowOf(all().first))).requestFocus();
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(editing.selectedAnnotationSlot, (0, all().first.slot));
    }, variant: desktop);

    testWidgets(
        'a jump keeps the zoom where the markup reads well, and stops '
        'short of losing the drawing', (tester) async {
      await pump(tester);
      final before = viewer.zoom;
      expect(before, greaterThan(0.5));
      final note = markup('Check with');
      await tester.enterText(key('search'), 'check with');
      await tester.pump();
      await tester.tap(rowOf(note), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(viewer.currentPage, 2);
      expect(viewer.zoom, before);
      viewer.setZoom(0.2);
      await tester.pumpAndSettle();
      await tester.tap(rowOf(note), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(viewer.zoom, inInclusiveRange(1, 3));
    }, variant: desktop);

    testWidgets(
        'without names, the cursor stays with its markup when an '
        'earlier one goes', (tester) async {
      // the same length, so that no offset moves
      await pump(tester,
          bytes: Uint8List.fromList(latin1.encode(
              latin1.decode(buildMarkedUpDrawing()).replaceAll('/NM', '/Nm'))));
      final rows = shown(tester);
      await tester.tap(key('row-${rows[4].$1}-${rows[4].$2}'),
          kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      // the keyboard walks on from the row that was opened
      editing.clearAnnotationSelection();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      final on = all()[5];
      expect(on.name, isNull);
      editing.deleteAnnotation(rows[1].$1, rows[1].$2);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(editing.selectedAnnotationSlot, (0, all()[4].slot));
      expect(all()[4].comment, on.comment);
    }, variant: desktop);

    testWidgets('typing in the search leaves the arrow keys to the field',
        (tester) async {
      await pump(tester);
      await tester.enterText(key('search'), 'cloud');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(editing.hasAnnotationSelection, isFalse);
    }, variant: desktop);
  });

  group('status', () {
    testWidgets('is set from its cell in one undo step', (tester) async {
      await pump(tester);
      final first = all().first;
      await tester.tap(key('status-0-${first.slot}'));
      await tester.pumpAndSettle();
      await tester.tap(key('set-rejected'));
      await tester.pumpAndSettle();
      expect(all().first.status, PdfReviewState.rejected);
      expect(find.text('Rejected'), findsWidgets);
      editing.undo();
      await tester.pump();
      expect(all().first.status, first.status);
      expect(count(tester), '23 of 23');
    }, variant: desktop);

    testWidgets('goes on every selected row together', (tester) async {
      await pump(tester);
      final rows = shown(tester);
      editing.selectAnnotationSlots(rows.take(3));
      await tester.pump();
      final revision = editing.revisionId;
      await tester.tap(key('status-${rows[1].$1}-${rows[1].$2}'));
      await tester.pumpAndSettle();
      await tester.tap(key('set-completed'));
      await tester.pumpAndSettle();
      expect(editing.revisionId, revision + 1);
      expect(all().take(3).map((m) => m.status).toSet(),
          {PdfReviewState.completed});
    }, variant: desktop);

    testWidgets('leaves alone the selected rows the filter hides',
        (tester) async {
      await pump(tester);
      final before = {for (final m in all()) m.name: m.status};
      editing.selectAnnotationSlots(shown(tester).take(4));
      await tester.enterText(key('search'), '26.46');
      await tester.pump();
      final row = markup('26.46');
      await tester.tap(key('status-0-${row.slot}'));
      await tester.pumpAndSettle();
      expect(none('set-count'), findsNothing);
      await tester.tap(key('set-rejected'));
      await tester.pumpAndSettle();
      expect({for (final m in all()) m.name: m.status},
          {...before, row.name: PdfReviewState.rejected});
    }, variant: desktop);

    testWidgets('says how many rows it goes on', (tester) async {
      await pump(tester);
      final rows = shown(tester);
      editing.selectAnnotationSlots(rows.take(3));
      await tester.pump();
      await tester.tap(key('status-${rows[1].$1}-${rows[1].$2}'));
      await tester.pumpAndSettle();
      expect(
          find.descendant(
              of: none('set-count'), matching: find.text('3 selected')),
          findsOneWidget);
    }, variant: desktop);

    testWidgets('is set from the keyboard, with the rows behind left alone',
        (tester) async {
      await pump(tester);
      final rows = shown(tester);
      await tester.tap(key('row-${rows[3].$1}-${rows[3].$2}'),
          kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      final button = key('status-${rows[3].$1}-${rows[3].$2}');
      for (final (keys, expected) in [
        ([LogicalKeyboardKey.arrowDown], PdfReviewState.accepted),
        (
          [LogicalKeyboardKey.arrowDown, LogicalKeyboardKey.arrowDown],
          PdfReviewState.rejected
        ),
        // the bottom one, from the bottom
        ([LogicalKeyboardKey.arrowUp], PdfReviewState.none),
      ]) {
        await tester.tap(button, kind: PointerDeviceKind.mouse);
        await tester.pumpAndSettle();
        for (final k in keys) {
          await tester.sendKeyEvent(k);
          await tester.pump();
        }
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(none('set-accepted'), findsNothing);
        expect(all()[3].status, expected);
        expect(editing.selectedAnnotationSlot, rows[3]);
      }
      await tester.tap(button, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(none('set-accepted'), findsNothing);
      expect(all()[3].status, PdfReviewState.none);
    }, variant: desktop);

    testWidgets('a locked markup can still be given one', (tester) async {
      await pump(tester);
      final approved = markup('APPROVED');
      await tester.enterText(key('search'), 'approved');
      await tester.pump();
      await tester.tap(key('status-1-${approved.slot}'));
      await tester.pumpAndSettle();
      await tester.tap(key('set-accepted'));
      await tester.pumpAndSettle();
      expect(markup('APPROVED').status, PdfReviewState.accepted);
    }, variant: desktop);
  });

  group('deleting', () {
    List<(int, String)> threads(PdfEditingController c) => [
          for (final m in PdfMarkup.of(c.document)) (m.pageIndex, m.comment),
        ];

    test('takes the thread too, in one undo step, and leaves the rest alone',
        () {
      final c = PdfEditingController(buildMarkedUpDrawing());
      addTearDown(c.dispose);
      final before = {
        for (final m in PdfMarkup.of(c.document)) m.name: m.status
      };
      final callout = PdfMarkup.of(c.document)
          .firstWhere((m) => m.type == PdfMarkup.callout);
      final slots = c.document.page(0).annotations.length;
      c.deleteAnnotation(0, callout.slot);
      expect({for (final m in PdfMarkup.of(c.document)) m.name: m.status},
          {...before}..remove(callout.name));
      final cloud = PdfMarkup.of(c.document).first;
      expect(cloud.replyCount, 2);
      c.deleteAnnotations([(0, cloud.slot)]);
      expect(PdfMarkup.of(c.document), hasLength(21));
      expect(threads(c).where((t) => t.$2.startsWith('Swing it')), isEmpty);
      c.undo();
      expect(PdfMarkup.of(c.document), hasLength(22));
      expect(PdfMarkup.of(c.document).first.replyCount, 2);
      c.undo();
      expect(c.document.page(0).annotations, hasLength(slots));
      expect(
          {for (final m in PdfMarkup.of(c.document)) m.name: m.status}, before);
    });

    test('keeps the selection on the same markups', () {
      final c = PdfEditingController(buildMarkedUpDrawing());
      addTearDown(c.dispose);
      final page = c.document.page(0).annotations;
      final last = PdfMarkup.of(c.document).lastWhere((m) => m.pageIndex == 0);
      c.selectAnnotation(0, last.slot);
      c.deleteAnnotation(0, PdfMarkup.of(c.document).first.slot);
      expect(c.selectedAnnotation?.name, page[last.slot].name);
    });

    test('one of a group leaves the others, and a locked one stays', () {
      final c = PdfEditingController(buildMarkedUpDrawing());
      addTearDown(c.dispose);
      final group = PdfMarkup.of(c.document).firstWhere((m) => m.isGroup);
      final locked = PdfMarkup.of(c.document).firstWhere((m) => m.isLocked);
      c.deleteAnnotations(
          [(group.pageIndex, group.slot), (locked.pageIndex, locked.slot)]);
      expect(PdfMarkup.of(c.document), hasLength(23));
      expect(PdfMarkup.of(c.document).where((m) => m.isGroup), isEmpty);
      expect(PdfMarkup.of(c.document).where((m) => m.isLocked), hasLength(1));
    });

    test('editing the words of a text box keeps its status', () {
      final c = PdfEditingController(buildMarkedUpDrawing());
      addTearDown(c.dispose);
      PdfMarkup callout() => PdfMarkup.of(c.document)
          .firstWhere((m) => m.type == PdfMarkup.callout);
      c.selectAnnotation(0, callout().slot);
      c.setSelectedText('Confirmed: 40 mm.');
      expect(callout().comment, 'Confirmed: 40 mm.');
      expect(callout().status, PdfReviewState.completed);
    });

    testWidgets('undo, redo and Delete work after clicking a row',
        (tester) async {
      await pump(tester);
      final rows = shown(tester);
      await tester.tap(key('row-${rows[0].$1}-${rows[0].$2}'),
          kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      Future<void> press(LogicalKeyboardKey k, {bool shift = false}) async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(k);
        if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
      }

      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pump();
      expect(count(tester), '22 of 22');
      await press(LogicalKeyboardKey.keyZ);
      expect(count(tester), '23 of 23');
      await press(LogicalKeyboardKey.keyZ, shift: true);
      expect(count(tester), '22 of 22');
      await press(LogicalKeyboardKey.keyZ);
      // the keyboard is still in the list
      await tester.sendKeyEvent(LogicalKeyboardKey.home);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(editing.selectedAnnotationSlot, shown(tester).first);
    }, variant: desktop);

    testWidgets('but not while typing in the search', (tester) async {
      await pump(tester);
      final first = all().first;
      editing.selectAnnotation(0, first.slot);
      await tester.enterText(key('search'), 'door');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pump();
      expect(all(), hasLength(23));
    }, variant: desktop);

    testWidgets('reaches only the selected rows on show', (tester) async {
      await pump(tester);
      final rows = shown(tester);
      editing.selectAnnotationSlots(rows.take(4));
      await tester.enterText(key('search'), '26.46');
      await tester.pump();
      expect(count(tester), '1 of 23');
      // back to the table without changing the selection
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      Focus.of(tester.element(rowOf(markup('26.46')))).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pump();
      expect(all(), hasLength(22));
    }, variant: desktop);
  });

  group('export', () {
    testWidgets('unfiltered, goes straight to the whole list', (tester) async {
      await pump(tester);
      await tester.tap(key('export'));
      await tester.pumpAndSettle();
      final csv = exported.single;
      expect(
          csv.split('\r\n').first,
          'Type,Subject,Page,Page label,Comment,Author,Status,Measurement,'
          'Value,Unit,Color,Replies,Modified');
      expect(csv, contains("'=HYPERLINK"));
      expect('\r\n'.allMatches(csv), hasLength(24));
    }, variant: desktop);

    testWidgets(
        'filtered, offers what is shown or everything, in the '
        "table's order and columns", (tester) async {
      await pump(tester);
      editing.preferences
        ..markupsSort =
            const PdfMarkupSort(PdfMarkupColumn.comment, ascending: false)
        ..hiddenMarkupColumns = {
          for (final column in PdfMarkupColumn.values)
            if (column != PdfMarkupColumn.type &&
                column != PdfMarkupColumn.comment)
              column,
        };
      await filter(tester, 'type', PdfMarkup.cloud);
      await tester.tap(key('export'));
      await tester.pumpAndSettle();
      expect(find.text('Shown markups (3)'), findsOneWidget);
      await tester.tap(key('export-shown'));
      await tester.pumpAndSettle();
      final lines = exported.single.split('\r\n');
      expect(lines.first, 'Type,Comment');
      expect(lines[1], 'Cloud,Stair needs a second handrail.');
      await tester.tap(key('export'));
      await tester.pumpAndSettle();
      await tester.tap(key('export-all'));
      await tester.pumpAndSettle();
      expect('\r\n'.allMatches(exported.last), hasLength(24));
    }, variant: desktop);

    testWidgets('waits for one save before starting another', (tester) async {
      var calls = 0;
      await pump(tester, onExport: (_, __) async {
        calls++;
        await Future<void>.delayed(const Duration(seconds: 1));
      });
      await tester.tap(key('export'));
      await tester.pump();
      await tester.tap(key('export'), warnIfMissed: false);
      await tester.pump();
      expect(calls, 1);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(tester.widget<IconButton>(key('export')).onPressed, isNotNull);
    }, variant: desktop);

    testWidgets('no host to save it, no button', (tester) async {
      await pump(tester, export: false);
      expect(none('export'), findsNothing);
    }, variant: desktop);
  });

  group('small screens', () {
    testWidgets('cards replace the table, with the same tools', (tester) async {
      await pump(tester, size: const Size(390, 844), bottomSheet: true);
      expect(none('heading-type'), findsNothing);
      expect(find.text('Cloud · Coordination'), findsWidgets);
      expect(count(tester), '23 of 23');
      await tester.tap(key('sort'));
      await tester.pumpAndSettle();
      await tester.tap(key('sort-author'));
      await tester.pumpAndSettle();
      expect(editing.preferences.markupsSort.column, PdfMarkupColumn.author);
      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();
      await filter(tester, 'type', PdfMarkup.cloud);
      expect(count(tester), '3 of 23');
      await tester.tap(key('export'));
      await tester.pumpAndSettle();
      await tester.tap(key('export-shown'));
      await tester.pumpAndSettle();
      expect('\r\n'.allMatches(exported.single), hasLength(4));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a card opens its markup', (tester) async {
      await pump(tester, size: const Size(390, 844), bottomSheet: true);
      await tester.enterText(key('search'), 'handrail');
      await tester.pump();
      await tester.tap(rowOf(markup('Stair needs')));
      await tester.pumpAndSettle();
      expect(viewer.currentPage, 2);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('a side dock keeps its own width', (tester) async {
      final preferences = PdfEditingPreferences()..markupsPanelHeight = 300;
      await pump(tester, dock: PdfPanelDock.right, preferences: preferences);
      expect(tester.getSize(find.byType(PdfMarkupsPanel)).width, 320);
      await tester.drag(key('resize-grip'), const Offset(-60, 0),
          kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(preferences.markupsPanelWidth, greaterThan(320));
      expect(preferences.markupsPanelHeight, 300);
    }, variant: desktop);

    for (final (name, locale, scale, size) in [
      ('right to left', const Locale('ar'), 1.0, const Size(1400, 900)),
      ('large text', const Locale('de'), 2.0, const Size(1400, 1100)),
      ('large text on a phone', const Locale('de'), 2.0, const Size(390, 1000)),
      (
        'right to left on a phone',
        const Locale('ar'),
        1.0,
        const Size(360, 844)
      ),
    ]) {
      testWidgets('$name lays out without overflowing', (tester) async {
        await pump(tester,
            locale: locale,
            textScale: scale,
            size: size,
            bottomSheet: size.width < 600);
        expect(shown(tester), isNotEmpty);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('large documents', () {
    testWidgets('builds only the rows on screen', (tester) async {
      await pump(tester, bytes: buildManyMarkupsPdf(3000, pages: 30));
      expect(count(tester), '3000 of 3000');
      expect(shown(tester).length, lessThan(30));
      await tester.tap(key('heading-comment'));
      await tester.pump();
      expect(shown(tester).length, lessThan(30));
    }, variant: desktop);

    test('an edit reads one page again, and undo the same', () async {
      final controller =
          PdfEditingController(buildManyMarkupsPdf(400, pages: 40));
      addTearDown(controller.dispose);
      final source = PdfMarkupListSource(controller);
      addTearDown(source.dispose);
      while (source.isReading) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(source.markups, hasLength(400));
      expect(source.debugPagesRead, 40);
      controller.setReviewStates(
          [(7, source.markups.firstWhere((m) => m.pageIndex == 7).slot)],
          PdfReviewState.rejected);
      expect(source.debugPagesRead, 41);
      expect(source.markups.firstWhere((m) => m.pageIndex == 7).status,
          PdfReviewState.rejected);
      controller.undo();
      expect(source.debugPagesRead, 42);
      expect(source.markups.firstWhere((m) => m.pageIndex == 7).status,
          isNot(PdfReviewState.rejected));
      controller.movePage(0, 3);
      expect(source.markups, hasLength(400));
      expect(
          source.markups.map((m) => (m.pageIndex, m.slot, m.comment)),
          PdfMarkup.of(controller.document)
              .map((m) => (m.pageIndex, m.slot, m.comment)));
    });

    test('an edit while still reading carries on from there', () async {
      PdfUiPause.debugSlice = Duration.zero;
      final controller =
          PdfEditingController(buildManyMarkupsPdf(60, pages: 20));
      addTearDown(controller.dispose);
      final source = PdfMarkupListSource(controller);
      addTearDown(source.dispose);
      await Future<void>.delayed(Duration.zero);
      expect(source.isReading, isTrue);
      expect(source.markups, isEmpty);
      controller.setReviewStates([(19, 0)], PdfReviewState.accepted);
      while (source.isReading) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(source.markups, hasLength(60));
      expect(source.debugPagesRead, lessThan(30));
      expect(source.markups.firstWhere((m) => m.pageIndex == 19).status,
          PdfReviewState.accepted);
    });

    test('closing the list mid-read is quiet', () async {
      PdfUiPause.debugSlice = Duration.zero;
      final controller =
          PdfEditingController(buildManyMarkupsPdf(60, pages: 20));
      PdfMarkupListSource(controller).dispose();
      controller.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
  });

  testWidgets(
      'in the editor: opens from its toggle, docks at the bottom, '
      'and becomes a sheet on a phone', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final (size, sheet) in [
      (const Size(1280, 900), false),
      (const Size(390, 844), true),
    ]) {
      tester.view.physicalSize = size;
      final preferences = PdfEditingPreferences();
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: PdfEditorView(
            key: UniqueKey(),
            bytes: buildMarkedUpDrawing(),
            preferences: preferences,
          ),
        ),
      ));
      await tester.pumpAndSettle();
      if (sheet) {
        await tester.tap(find.byKey(const ValueKey('pdf-shell-controls')));
        await tester.pumpAndSettle();
      }
      final toggle = find.byKey(const ValueKey('pdf-shell-markups-toggle'));
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(preferences.showMarkupsPanel, isTrue);
      final panel = find.byType(PdfMarkupsPanel);
      expect(panel, findsOneWidget);
      expect(tester.getBottomLeft(panel).dy, size.height);
      expect(find.byType(PdfPanelBottomSheet),
          sheet ? findsOneWidget : findsNothing);
      await tester.tap(sheet
          ? find.byKey(const ValueKey('pdf-shell-markups-sheet-close'))
          : key('panel-close'));
      await tester.pumpAndSettle();
      expect(panel, findsNothing);
      expect(preferences.showMarkupsPanel, isFalse);
    }
  });

  testWidgets('on a phone the page keeps clear of the sheet', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final preferences = PdfEditingPreferences()..showMarkupsPanel = true;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PdfEditorView(
            bytes: buildMarkedUpDrawing(), preferences: preferences),
      ),
    ));
    await tester.pumpAndSettle();
    double viewerBottom() => tester.getBottomLeft(find.byType(PdfViewer)).dy;
    double sheetTop() => tester.getTopLeft(find.byType(PdfPanelBottomSheet)).dy;
    // tucked under the rounded corners, no further
    expect(viewerBottom() - sheetTop(), closeTo(16, 0.01));
    final before = sheetTop();
    await tester.drag(find.text('Markups list').last, const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(sheetTop(), lessThan(before - 60));
    expect(viewerBottom() - sheetTop(), closeTo(16, 0.01));
    final state = tester.state(find.byType(PdfViewer));
    preferences.showMarkupsPanel = false;
    await tester.pumpAndSettle();
    expect(viewerBottom(), greaterThan(700));
    expect(tester.state(find.byType(PdfViewer)), same(state));
  });

  test('the layout is remembered', () async {
    final a = PdfEditingPreferences();
    await a.ready;
    a
      ..showMarkupsPanel = true
      ..markupsPanelDock = PdfPanelDock.top
      ..markupsPanelHeight = 333
      ..markupsPanelWidth = 444
      ..markupsSort =
          const PdfMarkupSort(PdfMarkupColumn.author, ascending: false)
      ..hiddenMarkupColumns = {PdfMarkupColumn.color};
    await pumpEventQueue();
    final b = PdfEditingPreferences();
    await b.ready;
    expect(b.showMarkupsPanel, isTrue);
    expect(b.markupsPanelDock, PdfPanelDock.top);
    expect(b.panelDock(PdfDockablePanel.markups), PdfPanelDock.top);
    expect(b.markupsPanelHeight, 333);
    expect(b.markupsPanelWidth, 444);
    expect(b.markupsSort.column, PdfMarkupColumn.author);
    expect(b.markupsSort.ascending, isFalse);
    expect(b.hiddenMarkupColumns, {PdfMarkupColumn.color});
  });

  testWidgets('closed, it adds no work to a scroll, a setting or an edit',
      (tester) async {
    PdfUiPause.debugSlice = const Duration(minutes: 1);
    addTearDown(() => PdfUiPause.debugSlice = null);
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    /// Widgets rebuilt by a scroll, a stroke width drag and an edit.
    Future<List<int>> rebuilds({required bool markupsList}) async {
      final preferences = PdfEditingPreferences();
      addTearDown(preferences.dispose);
      final session = PdfEditingController(buildMarkedUpDrawing(),
          preferences: preferences);
      addTearDown(session.dispose);
      final view = PdfViewerController();
      addTearDown(view.dispose);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: PdfEditorView(
            key: UniqueKey(),
            controller: session,
            viewerController: view,
            features: PdfEditorFeatures(markupsList: markupsList),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(none('list'), findsNothing);
      expect(find.byType(PdfMarkupsPanel), findsNothing);
      final counts = <int>[];
      final before = debugOnRebuildDirtyWidget;
      Future<void> count(void Function(int i) act) async {
        var built = 0;
        debugOnRebuildDirtyWidget = (_, __) => built++;
        try {
          for (var i = 0; i < 10; i++) {
            act(i);
            await tester.pump(const Duration(milliseconds: 16));
          }
        } finally {
          debugOnRebuildDirtyWidget = before;
        }
        counts.add(built);
        await tester.pumpAndSettle();
      }

      final centre = tester.getCenter(find.byType(PdfViewer));
      final mouse = TestPointer(1, PointerDeviceKind.mouse)..hover(centre);
      await count((_) =>
          tester.binding.handlePointerEvent(mouse.scroll(const Offset(0, 40))));
      await count((i) => preferences.strokeWidth = 2.0 + i);
      await count((i) => session.addNote(0, 50.0 + i * 20, 300, 'Note $i'));
      return counts;
    }

    await rebuilds(markupsList: false); // the first one warms up more
    final without = await rebuilds(markupsList: false);
    final closed = await rebuilds(markupsList: true);
    printOnFailure('without $without, closed $closed');
    expect(without.first, greaterThan(0));
    // scrolling: nothing at all
    expect(closed[0], without[0]);
    // the header rebuilds as it always has, now with one more button in it
    // that hands back what it built before
    expect(closed[1] - without[1], inInclusiveRange(0, 10));
    expect(closed[2] - without[2], inInclusiveRange(0, 10));
  }, variant: desktop);
}
