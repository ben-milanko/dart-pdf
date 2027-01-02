import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_cos/pdf_cos.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  PdfEditingController scaled() {
    final c = PdfEditingController(buildMultiPagePdf(1));
    c.measurementScale = PdfMeasurementScale(
        unitsPerPoint: 20 / 72, unitLabel: 'ft', precision: 1);
    return c;
  }

  group('takeoff measurement kinds via the controller', () {
    test('volume stamps area × depth', () {
      final editing = scaled();
      addTearDown(editing.dispose);
      editing.addMeasurement(0, PdfMeasurementKind.volume,
          const [(0, 0), (72, 0), (72, 72), (0, 72)],
          depth: 2);
      final annot = editing.document.page(0).annotations.single;
      expect(annot.measurementKind, PdfMeasurementKind.volume);
      expect(annot.measurementText, '800 ft³');
    });

    test('count marker needs no scale and tallies', () {
      final editing = PdfEditingController(buildMultiPagePdf(1));
      addTearDown(editing.dispose);
      expect(editing.hasMeasurementScale, isFalse);
      editing.addCountMark(0, (10, 10), label: 'Doors');
      editing.addCountMark(0, (20, 20), label: 'Doors');
      final summary = editing.takeoffSummary;
      final doors = summary.groups.firstWhere((g) => g.label == 'Doors');
      expect(doors.kind, PdfMeasurementKind.count);
      expect(doors.count, 2);
      expect(summary.totalCount, 2);
    });

    test('live readouts cover the new kinds', () {
      final editing = scaled();
      addTearDown(editing.dispose);
      expect(editing.measuredAngle(const [(100, 100), (0, 100), (0, 200)]),
          '90 °');
      expect(editing.measuredSlope((0, 0), (100, 100)), '45 °');
      expect(
          editing.measuredVolume(const [(0, 0), (72, 0), (72, 72), (0, 72)], 2),
          '800 ft³');
      expect(
          editing.measuredNetArea(const [
            (0, 0),
            (72, 0),
            (72, 72),
            (0, 72)
          ], const [
            [(18, 18), (54, 18), (54, 54), (18, 54)],
          ]),
          '300 ft²');
    });
  });

  group('running totals', () {
    test('groups by label and sums', () {
      final editing = scaled();
      addTearDown(editing.dispose);
      editing.addMeasurement(0, PdfMeasurementKind.area,
          const [(0, 0), (72, 0), (72, 72), (0, 72)],
          label: 'Slab');
      editing.addMeasurement(0, PdfMeasurementKind.area,
          const [(0, 0), (36, 0), (36, 36), (0, 36)],
          label: 'Slab');
      final summary = editing.takeoffSummary;
      final slab = summary.groups.firstWhere((g) => g.label == 'Slab');
      expect(slab.count, 2);
      expect(slab.total, closeTo(500, 0.5));
    });

    test('the existing Bluebeam count tool feeds the running total', () {
      final editing = PdfEditingController(buildMultiPagePdf(1));
      addTearDown(editing.dispose);
      editing.tool = PdfEditTool.count;
      editing.placeCheckMark(0, 30, 30);
      editing.placeCheckMark(0, 40, 40);
      expect(editing.takeoffSummary.totalCount, 2);
    });
  });

  group('document-borne scale', () {
    testWidgets(
        'different viewport scales require an explicit page calibration',
        (tester) async {
      final source = PdfDocument.open(buildMultiPagePdf(3));
      final updater = CosIncrementalUpdater(source.cos);
      CosDictionary viewport(int bottom, int ratio) => CosDictionary({
            'BBox': CosArray([
              const CosInteger(0),
              CosInteger(bottom),
              const CosInteger(612),
              CosInteger(bottom + 396)
            ]),
            'Measure':
                PdfMeasure.scale(unitsPerPoint: ratio / 72, unitLabel: 'in')
                    .toCosDictionary(),
          });
      for (final i in [0, 1]) {
        final page = source.page(i);
        page.dict['VP'] =
            CosArray([viewport(0, 20), viewport(396, i == 0 ? 100 : 20)]);
        updater.markChanged(page.dict);
      }
      final editing = PdfEditingController(updater.save());
      final viewer = PdfViewerController();
      final commands =
          PdfEditorCommands(controller: editing, viewerController: viewer);
      addTearDown(editing.dispose);
      addTearDown(viewer.dispose);
      addTearDown(commands.dispose);
      expect(editing.pageAt(0).measure!.formatDistance(72), '20 in');
      expect(editing.measuredDistance((0, 0), (72, 0)), isNull);
      expect(editing.measuredDistance((0, 0), (72, 0), pageIndex: 1), '20 in');
      editing.setMeasurementScale(
          2, const PdfMeasurementScale(unitsPerPoint: 50, unitLabel: 'in'),
          allUnscaled: true);
      expect(editing.measurementScaleFor(2)!.unitsPerPoint, 50);
      expect(editing.measurementScaleFor(1)!.ratioLabel, '1 in = 20 in');
      expect(editing.hasMeasurementScale, isFalse);
      expect((editing.pageAt(0).dict['VP'] as CosArray).length, 2);
      await tester.pumpWidget(const MaterialApp(home: Scaffold()));
      final done = commands.toggleTool(
          tester.element(find.byType(Scaffold)), PdfEditTool.measureDistance);
      await tester.pumpAndSettle();
      expect(find.byType(PdfScaleDialog), findsOneWidget);
      await tester.enterText(
          find.byKey(const ValueKey('pdf-scale-value')), '72');
      await tester.tap(find.byKey(const ValueKey('pdf-scale-apply')));
      await tester.pumpAndSettle();
      await done;
      expect(editing.tool, PdfEditTool.measureDistance);
      final reopened = PdfEditingController(editing.bytes);
      addTearDown(reopened.dispose);
      expect(reopened.measuredDistance((0, 0), (1, 0)), '1 in');
      final viewports = reopened.pageAt(0).dict['VP'] as CosArray;
      expect(
          viewports.items.skip(1).map((vp) => PdfMeasure.fromDict(
                  reopened.document, (vp as CosDictionary)['Measure'])!
              .formatDistance(72)),
          ['20 in', '100 in']);
      editing.undo();
      expect(editing.hasMeasurementScale, isFalse);
    });

    testWidgets(
        'the toolbar follows the page and prompts only on an unscaled page',
        (tester) async {
      final source = PdfEditor(PdfDocument.open(buildMultiPagePdf(3)))
        ..setPageMeasurementScale(
            0, PdfMeasure.scale(unitsPerPoint: 1, unitLabel: 'ft'))
        ..setPageMeasurementScale(
            1, PdfMeasure.scale(unitsPerPoint: 2, unitLabel: 'm'));
      final editing = PdfEditingController(source.save());
      final viewer = PdfViewerController();
      addTearDown(editing.dispose);
      addTearDown(viewer.dispose);
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: Align(
        child: PdfEditingToolbar(
            controller: editing,
            viewerController: viewer,
            groups: const {PdfEditToolGroup.measure}),
      ))));
      await tester.tap(find.byKey(const ValueKey('pdf-group-measure')));
      await tester.pumpAndSettle();
      expect(find.text('1 in = 72 ft'), findsOneWidget);
      viewer.reflowReportPage(1);
      await tester.pumpAndSettle();
      expect(find.text('1 in = 144 m'), findsOneWidget);
      final distance = find.byKey(const ValueKey('pdf-tool-measureDistance'));
      final commands = PdfEditorCommands.of(tester.element(distance));
      editing.tool = PdfEditTool.select;
      await commands.toggleTool(
          tester.element(distance), PdfEditTool.measureDistance);
      expect(editing.tool, PdfEditTool.measureDistance);
      expect(editing.isModified, isFalse);
      viewer.reflowReportPage(2);
      editing.tool = PdfEditTool.select;
      await tester.pumpAndSettle();
      final done = commands.toggleTool(
          tester.element(find.byType(PdfEditingToolbar)),
          PdfEditTool.measureDistance);
      await tester.pumpAndSettle();
      expect(find.byType(PdfScaleDialog), findsOneWidget);
      expect(find.text('Page 3'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('pdf-scale-apply')));
      await tester.pumpAndSettle();
      await done;
      expect(editing.measurementScaleFor(2), isNotNull);
      expect(editing.measurementScaleFor(0)!.unitLabel, 'ft');
      expect(editing.measurementScaleFor(1)!.unitLabel, 'm');
    });

    test('a page scale round-trips through a reopen', () {
      final editing = scaled();
      addTearDown(editing.dispose);
      final bytes = editing.bytes;

      // a fresh session with no preference adopts the document's scale.
      final reopened = PdfEditingController(bytes);
      addTearDown(reopened.dispose);
      expect(reopened.hasMeasurementScale, isTrue);
      expect(reopened.adoptDocumentScale(), isTrue);
      expect(reopened.measurementScale!.unitLabel, 'ft');
      expect(reopened.measuredDistance((100, 100), (316, 100)), '60 ft');
    });
  });

  group('PdfTakeoffPanel', () {
    testWidgets('lists groups and totals', (tester) async {
      final editing = scaled();
      addTearDown(editing.dispose);
      editing.addMeasurement(0, PdfMeasurementKind.area,
          const [(0, 0), (72, 0), (72, 72), (0, 72)],
          label: 'Slab');
      editing.addCountMark(0, (10, 10), label: 'Doors');

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: PdfTakeoffPanel(controller: editing),
          ),
        ),
      ));
      await tester.pump();

      expect(find.text('Slab'), findsOneWidget);
      expect(find.text('Doors'), findsOneWidget);
      expect(find.text('400 ft²'), findsOneWidget);
    });

    testWidgets('opens from the measure toolbar totals button', (tester) async {
      final editing = scaled();
      final viewer = PdfViewerController();
      addTearDown(editing.dispose);
      addTearDown(viewer.dispose);
      editing.addMeasurement(0, PdfMeasurementKind.area,
          const [(0, 0), (72, 0), (72, 72), (0, 72)],
          label: 'Slab');

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(
              width: 780,
              child: PdfEditingToolbar(
                controller: editing,
                viewerController: viewer,
                groups: const {PdfEditToolGroup.measure},
              ),
            ),
          ),
        ),
      ));
      await tester.pump();

      await tester.tap(find.byKey(const ValueKey('pdf-group-measure')));
      await tester.pump();
      final totals = find.byKey(const ValueKey('pdf-takeoff-totals'));
      expect(totals, findsOneWidget);

      await tester.tap(totals);
      await tester.pumpAndSettle();

      expect(find.byType(PdfTakeoffPanel), findsOneWidget);
      expect(find.text('Slab'), findsOneWidget);
      expect(find.text('400 ft²'), findsOneWidget);
    });

    testWidgets('opens from the compact measure tools sheet', (tester) async {
      final editing = scaled();
      final viewer = PdfViewerController();
      addTearDown(editing.dispose);
      addTearDown(viewer.dispose);
      editing.addMeasurement(0, PdfMeasurementKind.area,
          const [(0, 0), (72, 0), (72, 72), (0, 72)],
          label: 'Slab');

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(
              width: 380,
              child: PdfEditingToolbar(
                controller: editing,
                viewerController: viewer,
                groups: const {PdfEditToolGroup.measure},
              ),
            ),
          ),
        ),
      ));
      await tester.pump();

      await tester.tap(find.byKey(const ValueKey('pdf-tools-handle')));
      await tester.pumpAndSettle();
      final totals = find.byKey(const ValueKey('pdf-takeoff-totals'));
      expect(totals, findsOneWidget);

      await tester.tap(totals);
      await tester.pumpAndSettle();

      expect(find.byType(PdfTakeoffPanel), findsOneWidget);
      expect(find.text('Slab'), findsOneWidget);
      expect(find.text('400 ft²'), findsOneWidget);
    });
  });
}
