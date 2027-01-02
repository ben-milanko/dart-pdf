import 'dart:convert';
import 'dart:math' show Random;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:dart_pdf_editor/src/editing/models/measurement_scale.dart'
    show debugPdfTimeZoneOffset;
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  // The test device locale is en_US, and an imperial device locale is
  // cross-checked against the clock (the VM runs in UTC), so pin the clock
  // to a US zone (New York, standard time) unless a test says otherwise.
  setUp(() => debugPdfTimeZoneOffset = () => const Duration(hours: -5));
  tearDown(() => debugPdfTimeZoneOffset = null);

  test('a second drawing never measures with the first drawing’s scale', () {
    final preferences = PdfEditingPreferences();
    final a =
        PdfEditingController(buildMultiPagePdf(1), preferences: preferences);
    final b =
        PdfEditingController(buildMultiPagePdf(2), preferences: preferences);
    addTearDown(preferences.dispose);
    addTearDown(a.dispose);
    addTearDown(b.dispose);
    a.calibrateScale((0, 0), (72, 0), 100, 'in');
    expect(a.measuredDistance((0, 0), (72, 0)), '100 in');
    expect(b.measuredDistance((0, 0), (72, 0)), isNull);
    b.calibrateScale((0, 0), (72, 0), 50, 'in');
    expect(a.measuredDistance((0, 0), (72, 0)), '100 in');
    final later =
        PdfEditingController(buildMultiPagePdf(3), preferences: preferences);
    addTearDown(later.dispose);
    expect(later.hasMeasurementScale, isFalse);
    expect(b.measuredDistance((0, 0), (72, 0)), '50 in');
  });

  test('mixed page scales follow the target, including a missing viewport', () {
    final source = PdfEditor(PdfDocument.open(buildMultiPagePdf(3)))
      ..setPageMeasurementScale(
          0, PdfMeasure.scale(unitsPerPoint: 2, unitLabel: 'ft'))
      ..setPageMeasurementScale(
          1, PdfMeasure.scale(unitsPerPoint: 3, unitLabel: 'm'));
    final editing = PdfEditingController(source.save());
    addTearDown(editing.dispose);
    expect(editing.isModified, isFalse);
    expect(editing.measuredDistance((0, 0), (10, 0)), '20 ft');
    expect(editing.measuredDistance((0, 0), (10, 0), pageIndex: 1), '30 m');
    expect(editing.measuredArea(const [(0, 0), (10, 0), (0, 10)], pageIndex: 1),
        '450 m²');
    expect(editing.measurementScaleFor(2), isNull);
    for (var i = 0; i < 3; i++) {
      editing.addMeasurement(
          i, PdfMeasurementKind.distance, const [(0, 0), (10, 0)]);
    }
    expect(editing.pageAt(2).annotations, isEmpty);
    editing.calibrateScale((0, 0), (10, 0), 40, 'cm',
        pageIndex: 1, pageUnitLabel: 'mm');
    expect(editing.measuredDistance((0, 0), (10, 0), pageIndex: 1), '40 cm');
    expect(editing.pageAt(1).annotations.single.measurementText, '30 m');
    expect(editing.pageAt(0).annotations.single.measurementText, '20 ft');
    expect(editing.measurementScaleFor(2), isNull);
    expect(
        editing.takeoffSummary.groups.map((g) => g.formattedTotal(g.measure)),
        ['20 ft', '30 m']);
    final reopened = PdfEditingController(editing.bytes);
    addTearDown(reopened.dispose);
    expect(reopened.measurementScaleFor(1)!.ratioLabel, '1 mm = 11.34 cm');
    expect(reopened.measurementScaleFor(0)!.unitLabel, 'ft');
    expect(reopened.measurementScaleFor(2), isNull);
  });

  test('calibrating page one leaves page five free to use another scale', () {
    final editing = PdfEditingController(buildMultiPagePdf(5));
    addTearDown(editing.dispose);
    editing.calibrateScale((0, 0), (72, 0), 100, 'in');
    expect(editing.document.pages.skip(1).every((page) => page.measure == null),
        isTrue);
    editing.calibrateScale((0, 0), (72, 0), 50, 'in', pageIndex: 4);
    expect(editing.measuredDistance((0, 0), (72, 0)), '100 in');
    expect(editing.measuredDistance((0, 0), (72, 0), pageIndex: 4), '50 in');
    editing.undo();
    expect(editing.measurementScaleFor(4), isNull);
    editing.redo();
    editing.measurementScale = null;
    expect(editing.measurementScale, isNull);
    expect(editing.measuredDistance((0, 0), (72, 0), pageIndex: 4), '50 in');
    editing.undo();
    expect(editing.hasMeasurementScale, isTrue);
  });

  test('undo and redo of recalibration retain earlier captions and totals', () {
    final editing = PdfEditingController(buildMultiPagePdf(1));
    addTearDown(editing.dispose);
    editing.calibrateScale((0, 0), (10, 0), 20, 'ft');
    editing.addMeasurement(
        0, PdfMeasurementKind.distance, const [(0, 0), (10, 0)]);
    editing.addMeasurement(
        0, PdfMeasurementKind.distance, const [(0, 0), (15, 0)]);
    void verify(String readout) {
      expect(editing.measuredDistance((0, 0), (10, 0)), readout);
      expect(editing.pageAt(0).annotations.map((a) => a.measurementText),
          ['20 ft', '30 ft']);
      final group = editing.takeoffSummary.groups.single;
      expect(group.formattedTotal(group.measure), '50 ft');
      expect(editing.takeoffSummary.totalLength, 50);
    }

    editing.calibrateScale((0, 0), (10, 0), 3, 'm');
    verify('3 m');
    editing.undo();
    verify('20 ft');
    editing.redo();
    verify('3 m');
  });

  for (final revision in [4, 6]) {
    test(
        'restricted encrypted R$revision keeps calibration locally across reopen',
        () async {
      SharedPreferences.setMockInitialValues({});
      final bytes =
          buildEncryptedPdf(revision: revision, userPassword: 'sample');
      final editing = PdfEditingController(bytes, password: 'sample');
      addTearDown(editing.dispose);
      await editing.preferences.ready;
      editing.calibrateScale((0, 0), (10, 0), 40, 'cm');
      expect(editing.measuredDistance((0, 0), (10, 0)), '40 cm');
      expect(editing.isModified, isFalse);
      expect(editing.bytes, orderedEquals(bytes));
      expect(editing.pageAt(0).measure, isNull);
      await pumpEventQueue();
      final reopened = PdfEditingController(bytes, password: 'sample');
      addTearDown(reopened.dispose);
      await reopened.preferences.ready;
      expect(reopened.measuredDistance((0, 0), (10, 0)), '40 cm');
    });
  }

  test('signed drawings restore locally without modifying signed bytes',
      () async {
    SharedPreferences.setMockInitialValues({});
    final pki = TestRevocationPki.generate(random: Random(936));
    final signed = PdfEditor(PdfDocument.open(buildMultiPagePdf(1)))
        .saveSignedEcdsa(
            privateKey: pki.signerKey,
            certificates: pki.chain,
            signingTime: DateTime.utc(2026, 6, 10));
    final editing = PdfEditingController(signed);
    addTearDown(editing.dispose);
    await editing.preferences.ready;
    editing.calibrateScale((0, 0), (10, 0), 40, 'cm');
    await pumpEventQueue();
    expect(editing.bytes, orderedEquals(signed));
    expect(editing.isModified, isFalse);
    expect(editing.signatures.single.validate().intact, isTrue);
    final reopened = PdfEditingController(signed);
    addTearDown(reopened.dispose);
    await reopened.preferences.ready;
    expect(reopened.measuredDistance((0, 0), (10, 0)), '40 cm');
    final other = PdfEditingController(buildMultiPagePdf(1),
        preferences: reopened.preferences);
    addTearDown(other.dispose);
    expect(other.hasMeasurementScale, isFalse);
  });

  const readoutKey = ValueKey('pdf-measure-readout');

  group('calibration and the controller scale', () {
    test('calibrateScale derives units per point from a reference segment', () {
      final editing = PdfEditingController(buildMultiPagePdf(1));
      addTearDown(editing.dispose);
      expect(editing.hasMeasurementScale, isFalse);

      // a 216 pt (3 in) reference segment that represents 60 ft
      editing.calibrateScale((100, 100), (316, 100), 60, 'ft');

      expect(editing.hasMeasurementScale, isTrue);
      final scale = editing.preferences.measurementScale!;
      expect(scale.unitLabel, 'ft');
      expect(scale.unitsPerPoint, closeTo(60 / 216, 1e-9));
      // 1 in = 72 pt → 72 × (60/216) = 20 ft
      expect(scale.ratioLabel, '1 in = 20 ft');
    });

    test('the controller remembers a confirmed scale as a suggestion', () {
      final editing = PdfEditingController(buildMultiPagePdf(1));
      addTearDown(editing.dispose);
      expect(editing.measurementScale, isNull);

      final scale =
          PdfMeasurementScale(unitsPerPoint: 20 / 72, unitLabel: 'ft');
      editing.measurementScale = scale;
      expect(editing.measurementScale!.unitsPerPoint,
          closeTo(scale.unitsPerPoint, 5e-7));
      expect(editing.preferences.measurementScale, same(scale));
    });

    test('live readouts compute distance, perimeter, and area', () {
      final editing = PdfEditingController(buildMultiPagePdf(1));
      addTearDown(editing.dispose);
      editing.measurementScale =
          PdfMeasurementScale(unitsPerPoint: 20 / 72, unitLabel: 'ft');

      expect(editing.measuredDistance((100, 100), (316, 100)), '60 ft');
      expect(
          editing.measuredPerimeter(const [(100, 100), (172, 100), (172, 172)]),
          '40 ft');
      expect(editing.measuredArea(const [(0, 0), (72, 0), (72, 72), (0, 72)]),
          '400 ft²');
    });

    test('addMeasurement stamps a /Measure annotation with the active scale',
        () {
      final editing = PdfEditingController(buildMultiPagePdf(1));
      addTearDown(editing.dispose);
      editing.measurementScale =
          PdfMeasurementScale(unitsPerPoint: 20 / 72, unitLabel: 'ft');

      editing.addMeasurement(
          0, PdfMeasurementKind.distance, const [(100, 100), (316, 100)]);

      final annotation = editing.document.page(0).annotations.single;
      expect(annotation.subtype, 'Line');
      expect(annotation.measure, isNotNull);
      expect(annotation.measurementText, '60 ft');
    });

    test('new measurements adopt the active caption font and line endings', () {
      final editing = PdfEditingController(buildMultiPagePdf(1));
      addTearDown(editing.dispose);
      editing.measurementScale =
          PdfMeasurementScale(unitsPerPoint: 20 / 72, unitLabel: 'ft');
      editing.fontFamily = PdfStandardFont.times;
      editing.preferences.fontSize = 14;
      editing.preferences.lineStartEnding = PdfLineEnding.openArrow;
      editing.preferences.lineEndEnding = PdfLineEnding.closedArrow;

      editing.addMeasurement(
          0, PdfMeasurementKind.distance, const [(100, 100), (316, 100)]);

      final annot = editing.document.page(0).annotations.single;
      // caption font/size recorded for re-styling, endings on /LE
      expect(annot.defaultAppearance, contains('/TiRo 14 Tf'));
      expect(pdfLineEndings(annot),
          (PdfLineEnding.openArrow, PdfLineEnding.closedArrow));
      expect(annot.measurementText, '60 ft');
    });

    test('changing a selected measurement keeps its caption visible', () {
      final editing = PdfEditingController(buildMultiPagePdf(1));
      addTearDown(editing.dispose);
      editing.measurementScale =
          PdfMeasurementScale(unitsPerPoint: 20 / 72, unitLabel: 'ft');
      editing.addMeasurement(
          0, PdfMeasurementKind.distance, const [(100, 100), (316, 100)]);
      editing.selectAnnotation(0, 0);

      editing.restyleSelected(strokeWidth: 6);

      // the reported bug: a width change must not drop the label
      final annot = editing.document.page(0).annotations.single;
      final stream = annot.normalAppearance!;
      final text = latin1.decode(editing.document.cos.decodeStreamData(stream));
      expect(text, contains('(60 ft)'));
      expect(annot.borderWidth, 6);
    });

    test('the panel can restyle a selected measurement caption font', () {
      final editing = PdfEditingController(buildMultiPagePdf(1));
      addTearDown(editing.dispose);
      editing.measurementScale =
          PdfMeasurementScale(unitsPerPoint: 20 / 72, unitLabel: 'ft');
      editing.addMeasurement(
          0, PdfMeasurementKind.distance, const [(100, 100), (316, 100)]);
      editing.selectAnnotation(0, 0);

      // the font controls are now offered for a selected measurement
      expect(editing.canRestyleMeasurementCaption, isTrue);
      expect(editing.selectedMeasurementCaptionStyle?.font,
          PdfStandardFont.helvetica);

      editing.setSelectedMeasurementCaption(
          font: PdfStandardFont.times, size: 18);

      final annot = editing.document.page(0).annotations.single;
      expect(annot.defaultAppearance, contains('/TiRo 18 Tf'));
      expect(editing.selectedMeasurementCaptionStyle?.size, 18);
      final text = latin1.decode(
          editing.document.cos.decodeStreamData(annot.normalAppearance!));
      expect(text, contains('/TiRo 18 Tf')); // redrawn in the new face
      expect(text, contains('(60 ft)')); // label kept
    });

    test('addMeasurement is a no-op without a scale', () {
      final editing = PdfEditingController(buildMultiPagePdf(1));
      addTearDown(editing.dispose);
      editing.addMeasurement(
          0, PdfMeasurementKind.distance, const [(0, 0), (72, 0)]);
      expect(editing.document.page(0).annotations, isEmpty);
      expect(editing.isModified, isFalse);
    });

    test('the measurement scale persists across sessions', () async {
      SharedPreferences.setMockInitialValues({});
      final a = PdfEditingPreferences();
      await a.ready;
      expect(a.measurementScale, isNull);
      a.measurementScale =
          PdfMeasurementScale(unitsPerPoint: 20 / 72, unitLabel: 'ft');
      await pumpEventQueue();

      final b = PdfEditingPreferences();
      await b.ready;
      expect(b.measurementScale, isNotNull);
      expect(b.measurementScale!.unitLabel, 'ft');
      expect(b.measurementScale!.unitsPerPoint, closeTo(20 / 72, 1e-9));
    });

    test('ratioLabel quotes the configurable on-page reference unit', () {
      // 1 cm on the page (72/2.54 pt) = 5 m in the world.
      final scale = PdfMeasurementScale(
        unitsPerPoint: 5 / (72 / 2.54),
        unitLabel: 'm',
        pageUnitLabel: 'cm',
      );
      expect(scale.ratioLabel, '1 cm = 5 m');
    });

    test('an inch page unit stays the default and label', () {
      final scale =
          PdfMeasurementScale(unitsPerPoint: 20 / 72, unitLabel: 'ft');
      expect(scale.pageUnitLabel, 'in');
      expect(scale.ratioLabel, '1 in = 20 ft');
    });

    test('the page unit round-trips through encode/decode', () {
      final scale = PdfMeasurementScale(
        unitsPerPoint: 5 / (72 / 2.54),
        unitLabel: 'm',
        pageUnitLabel: 'cm',
      );
      final restored = PdfMeasurementScale.decode(scale.encode());
      expect(restored, scale);
      expect(restored!.pageUnitLabel, 'cm');
      // a legacy payload without the page unit decodes as inches.
      final legacy = PdfMeasurementScale.decode('{"u":${20 / 72},"l":"ft"}');
      expect(legacy!.pageUnitLabel, 'in');
    });
  });

  group('locale-based default unit', () {
    test('pdfDefaultMeasurementUnit picks imperial vs metric by country', () {
      expect(pdfDefaultMeasurementUnit(const Locale('en', 'US')), 'ft');
      expect(pdfDefaultMeasurementUnit(const Locale('en', 'LR')), 'ft');
      expect(pdfDefaultMeasurementUnit(const Locale('my', 'MM')), 'ft');
      expect(pdfDefaultMeasurementUnit(const Locale('en', 'GB')), 'm');
      expect(pdfDefaultMeasurementUnit(const Locale('fr', 'FR')), 'm');
      expect(pdfDefaultMeasurementUnit(const Locale('de', 'DE')), 'm');
    });

    Future<String> shownUnit(WidgetTester tester, Locale device) async {
      // The dialog follows the DEVICE locale, not the app's UI locale, so
      // drive platformDispatcher rather than MaterialApp.locale.
      tester.platformDispatcher.localeTestValue = device;
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);
      // A blank tree first, so a second call gets a fresh State (else the
      // dialog reuses the prior element and keeps its already-set unit).
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: PdfScaleDialog())));
      await tester.pumpAndSettle();
      final dropdown = tester.widget<PdfDropdown<String>>(
          find.byKey(const ValueKey('pdf-scale-unit')));
      return dropdown.value!;
    }

    testWidgets('the scale dialog follows the device region', (tester) async {
      // An English-only app (the demo) used to clamp Localizations to en_US
      // and always show feet; the device region is what should decide.
      expect(await shownUnit(tester, const Locale('en', 'US')), 'ft');
      expect(await shownUnit(tester, const Locale('en', 'AU')), 'm');
      expect(await shownUnit(tester, const Locale('fr', 'FR')), 'm');
    });

    testWidgets('an existing scale wins over the device default',
        (tester) async {
      tester.platformDispatcher.localeTestValue = const Locale('en', 'US');
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: PdfScaleDialog(
            initial: PdfMeasurementScale(unitsPerPoint: 1, unitLabel: 'cm'),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      final dropdown = tester.widget<PdfDropdown<String>>(
          find.byKey(const ValueKey('pdf-scale-unit')));
      expect(dropdown.value, 'cm');
    });

    Future<String> shownPageUnit(WidgetTester tester, Locale device) async {
      tester.platformDispatcher.localeTestValue = device;
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: PdfScaleDialog())));
      await tester.pumpAndSettle();
      final dropdown = tester.widget<PdfDropdown<String>>(
          find.byKey(const ValueKey('pdf-scale-page-unit')));
      return dropdown.value!;
    }

    testWidgets('the page-unit (left side) follows the device region',
        (tester) async {
      expect(await shownPageUnit(tester, const Locale('en', 'US')), 'in');
      expect(await shownPageUnit(tester, const Locale('en', 'AU')), 'cm');
      expect(await shownPageUnit(tester, const Locale('fr', 'FR')), 'cm');
    });

    testWidgets('a US browser language outside US time zones is metric',
        (tester) async {
      // Brave (and many non-US users' systems) report en-US everywhere; a
      // device clock at UTC+10 (Sydney) says it is not in the US.
      debugPdfTimeZoneOffset = () => const Duration(hours: 10);
      expect(await shownUnit(tester, const Locale('en', 'US')), 'm');
      expect(await shownPageUnit(tester, const Locale('en', 'US')), 'cm');
      // Hawaii and Eastern daylight time are the ends of the US range.
      debugPdfTimeZoneOffset = () => const Duration(hours: -10);
      expect(await shownUnit(tester, const Locale('en', 'US')), 'ft');
      debugPdfTimeZoneOffset = () => const Duration(hours: -4);
      expect(await shownUnit(tester, const Locale('en', 'US')), 'ft');
      // London in summer.
      debugPdfTimeZoneOffset = () => const Duration(hours: 1);
      expect(await shownUnit(tester, const Locale('en', 'US')), 'm');
    });

    testWidgets('Liberia and Myanmar locales are checked against their zones',
        (tester) async {
      debugPdfTimeZoneOffset = () => Duration.zero; // Monrovia
      expect(await shownUnit(tester, const Locale('en', 'LR')), 'ft');
      expect(await shownUnit(tester, const Locale('my', 'MM')), 'm');
      debugPdfTimeZoneOffset = () => const Duration(hours: 6, minutes: 30);
      expect(await shownUnit(tester, const Locale('my', 'MM')), 'ft');
      expect(await shownUnit(tester, const Locale('en', 'LR')), 'm');
    });

    testWidgets('without the seam the real device clock decides',
        (tester) async {
      debugPdfTimeZoneOffset = null;
      final minutes = DateTime.now().timeZoneOffset.inMinutes;
      final inUs = minutes >= -10 * 60 && minutes <= -4 * 60;
      expect(
          await shownUnit(tester, const Locale('en', 'US')), inUs ? 'ft' : 'm');
    });

    test('an explicit locale is not second-guessed by the clock', () {
      debugPdfTimeZoneOffset = () => const Duration(hours: 10);
      expect(pdfDefaultMeasurementUnit(const Locale('en', 'US')), 'ft');
    });

    testWidgets('the scale dialog fits its ratio row', (tester) async {
      // PdfDropdown's option box used an unfactored Align, which grew to the
      // dialog's max height inside the ratio Row: a screen-tall dialog with
      // the pickers' underlines at its foot.
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showPdfScaleDialog(context, onCalibrate: () {}),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      for (final key in ['pdf-scale-unit', 'pdf-scale-page-unit']) {
        expect(tester.getSize(find.byKey(ValueKey(key))).height,
            lessThanOrEqualTo(kMinInteractiveDimension));
      }
      final dialog = tester.getSize(find
          .descendant(of: find.byType(Dialog), matching: find.byType(Material))
          .first);
      expect(dialog.height, lessThan(300));
    });

    testWidgets('a metric page unit produces the right per-point scale',
        (tester) async {
      tester.platformDispatcher.localeTestValue = const Locale('fr', 'FR');
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);
      PdfMeasurementScale? result;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async => result = await showPdfScaleDialog(context),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      // Defaults to "1 cm = N m" in a metric region.
      final pageUnit = tester.widget<PdfDropdown<String>>(
          find.byKey(const ValueKey('pdf-scale-page-unit')));
      expect(pageUnit.value, 'cm');
      await tester.enterText(
          find.byKey(const ValueKey('pdf-scale-value')), '5');
      await tester.tap(find.byKey(const ValueKey('pdf-scale-apply')));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.pageUnitLabel, 'cm');
      expect(result!.unitLabel, 'm');
      // 1 cm = 72/2.54 pt, so 5 m over that span.
      expect(result!.unitsPerPoint, closeTo(5 / (72 / 2.54), 1e-9));
      expect(result!.ratioLabel, '1 cm = 5 m');
    });
  });

  Future<void> selectAllUnscaled(WidgetTester tester) async {
    final picker = find.byKey(const ValueKey('pdf-scale-scope'));
    expect(tester.widget<PdfDropdown<bool>>(picker).value, isFalse);
    await tester.tap(picker);
    await tester.pumpAndSettle();
    await tester.tap(find.text('All pages without a scale').last);
    await tester.pumpAndSettle();
    expect(tester.widget<PdfDropdown<bool>>(picker).value, isTrue);
  }

  for (final width in [390, 1400]) {
    testWidgets('scope at width $width fills only unscaled pages in one undo',
        (tester) async {
      tester.view.physicalSize = Size(width.toDouble(), 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final source = PdfEditor(PdfDocument.open(buildMultiPagePdf(80)))
        ..setPageMeasurementScale(
            0, PdfMeasure.scale(unitsPerPoint: 2, unitLabel: 'ft'))
        ..setPageMeasurementScale(
            4, PdfMeasure.scale(unitsPerPoint: 3, unitLabel: 'm'));
      final editing = PdfEditingController(source.save());
      final viewer = PdfViewerController();
      final commands =
          PdfEditorCommands(controller: editing, viewerController: viewer);
      addTearDown(editing.dispose);
      addTearDown(viewer.dispose);
      addTearDown(commands.dispose);
      await tester
          .pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox())));
      final context = tester.element(find.byType(Scaffold));
      final done = commands.setMeasurementScale(context);
      await tester.pumpAndSettle();
      await selectAllUnscaled(tester);
      await tester.enterText(
          find.byKey(const ValueKey('pdf-scale-value')), '72');
      await tester.tap(find.byKey(const ValueKey('pdf-scale-apply')));
      await tester.pumpAndSettle();
      await done;
      expect(editing.document.pages.map((p) => p.measure?.scaleFactor), [
        for (var i = 0; i < 80; i++)
          i == 0
              ? 2
              : i == 4
                  ? 3
                  : 1
      ]);
      editing.undo();
      expect(editing.isModified, isFalse);
      expect(
          editing.document.pages.where((p) => p.measure != null), hasLength(2));
      editing.redo();
      expect(editing.measurementScaleFor(79)!.unitsPerPoint, 1);
      final next =
          commands.setMeasurementScale(tester.element(find.byType(Scaffold)));
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<PdfDropdown<bool>>(
                  find.byKey(const ValueKey('pdf-scale-scope')))
              .value,
          isFalse);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await next;
    });
  }

  group('calibrate by drawing a reference segment', () {
    testWidgets('the scale dialog hides Calibrate without a callback',
        (tester) async {
      await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: PdfScaleDialog())));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pdf-scale-calibrate')), findsNothing);
    });

    testWidgets('Calibrate dismisses the dialog and fires the callback',
        (tester) async {
      var called = 0;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () =>
                  showPdfScaleDialog(context, onCalibrate: () => called++),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pdf-scale-calibrate')));
      await tester.pumpAndSettle();
      expect(called, 1);
      // the scale dialog is gone (no typed-ratio field left on screen)
      expect(find.byKey(const ValueKey('pdf-scale-value')), findsNothing);
    });

    testWidgets('Calibrate carries the chosen scope through the reference drag',
        (tester) async {
      tester.platformDispatcher.localeTestValue = const Locale('en', 'US');
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);
      const scale = 800 / 612;
      Offset view(double x, double y) => Offset(x * scale, (792 - y) * scale);

      SharedPreferences.setMockInitialValues({});
      final editing = PdfEditingController(buildMultiPagePdf(2));
      final viewer = PdfViewerController();
      addTearDown(editing.dispose);
      addTearDown(viewer.dispose);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: editing,
            builder: (context, _) => PdfViewer(
              initialFit: PdfViewerFit.width,
              document: editing.document,
              controller: viewer,
              editing: editing,
            ),
          ),
        ),
      ));
      await tester.pump();

      final commands =
          PdfEditorCommands(controller: editing, viewerController: viewer);
      addTearDown(commands.dispose);
      final done =
          commands.setMeasurementScale(tester.element(find.byType(PdfViewer)));
      await tester.pumpAndSettle();
      await selectAllUnscaled(tester);
      await tester.tap(find.byKey(const ValueKey('pdf-scale-calibrate')));
      await tester.pumpAndSettle();
      await done;
      expect(editing.tool, PdfEditTool.calibrate);
      await tester.pump();
      expect(editing.hasMeasurementScale, isFalse);

      // a 200 page-point segment (page x 100→300 at y 700)
      final from = view(100, 700);
      final to = view(300, 700);
      final gesture =
          await tester.startGesture(from, kind: PointerDeviceKind.mouse);
      await gesture.moveTo(Offset.lerp(from, to, 0.5)!);
      await gesture.moveTo(to);
      await gesture.up();
      await tester.pumpAndSettle();

      // the calibration-length dialog asks how long the drawn line is
      expect(find.byKey(const ValueKey('pdf-calibrate-value')), findsOneWidget);
      expect(find.text('All pages without a scale'), findsOneWidget);
      final unit = tester.widget<PdfDropdown<String>>(
          find.byKey(const ValueKey('pdf-calibrate-unit')));
      expect(unit.value, 'ft'); // US device region
      await tester.enterText(
          find.byKey(const ValueKey('pdf-calibrate-value')), '50');
      await tester.tap(find.byKey(const ValueKey('pdf-calibrate-apply')));
      await tester.pumpAndSettle();

      expect(editing.hasMeasurementScale, isTrue);
      final result = editing.preferences.measurementScale!;
      expect(result.unitLabel, 'ft');
      // 50 ft over 200 page points
      expect(result.unitsPerPoint, closeTo(50 / 200, 1e-6));
      // nothing was stamped on the page, and the tool stepped back
      expect(editing.document.page(0).annotations, isEmpty);
      expect(editing.tool, PdfEditTool.select);
      expect(editing.calibrateAllUnscaled, isFalse);
      expect(
          editing.measurementScaleFor(1)!.unitsPerPoint, closeTo(0.25, 1e-6));
      editing.undo();
      await tester.pumpAndSettle();
      expect(editing.document.pages.every((p) => p.measure == null), isTrue);
    });

    testWidgets('cancelling the length dialog leaves the scale unset',
        (tester) async {
      const scale = 800 / 612;
      Offset view(double x, double y) => Offset(x * scale, (792 - y) * scale);
      SharedPreferences.setMockInitialValues({});
      final editing = PdfEditingController(buildMultiPagePdf(2));
      final viewer = PdfViewerController();
      addTearDown(editing.dispose);
      addTearDown(viewer.dispose);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: editing,
            builder: (context, _) => PdfViewer(
              initialFit: PdfViewerFit.width,
              document: editing.document,
              controller: viewer,
              editing: editing,
            ),
          ),
        ),
      ));
      await tester.pump();
      editing.tool = PdfEditTool.calibrate;
      await tester.pump();

      final from = view(100, 700);
      final to = view(300, 700);
      final gesture =
          await tester.startGesture(from, kind: PointerDeviceKind.mouse);
      await gesture.moveTo(to);
      await gesture.up();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(editing.hasMeasurementScale, isFalse);
    });
  });

  group('live readout chip in the viewer', () {
    const scale = 800 / 612;
    Offset view(double x, double y) => Offset(x * scale, (792 - y) * scale);

    Future<(PdfEditingController, PdfViewerController)> pumpEditor(
        WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final editing = PdfEditingController(buildMultiPagePdf(2))
        ..measurementScale =
            PdfMeasurementScale(unitsPerPoint: 20 / 72, unitLabel: 'ft');
      final viewer = PdfViewerController();
      addTearDown(editing.dispose);
      addTearDown(viewer.dispose);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: editing,
            builder: (context, _) => PdfViewer(
              initialFit: PdfViewerFit.width,
              document: editing.document,
              controller: viewer,
              editing: editing,
            ),
          ),
        ),
      ));
      await tester.pump();
      return (editing, viewer);
    }

    testWidgets('an armed tool prompts again after undo removes the scale',
        (tester) async {
      final (editing, _) = await pumpEditor(tester);
      editing.tool = PdfEditTool.measureDistance;
      editing.undo();
      await tester.pump();
      await tester.dragFrom(view(100, 700), const Offset(100, 0),
          kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(find.byType(PdfScaleDialog), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(editing.pageAt(0).annotations, isEmpty);
      expect(editing.hasMeasurementScale, isFalse);
    });

    testWidgets('mouse: readout rides just off the cursor', (tester) async {
      final (editing, _) = await pumpEditor(tester);
      editing.tool = PdfEditTool.measureDistance;
      await tester.pump();

      final from = view(100, 700);
      final to = view(300, 700);
      final gesture =
          await tester.startGesture(from, kind: PointerDeviceKind.mouse);
      await gesture.moveTo(Offset.lerp(from, to, 0.5)!);
      await gesture.moveTo(to);
      await tester.pump();

      expect(find.byKey(readoutKey), findsOneWidget);
      // mouse chip is offset down-right of the cursor (+16, -36)
      final topLeft = tester.getTopLeft(find.byKey(readoutKey));
      expect(topLeft.dx, closeTo(to.dx + 16, 0.5));
      expect(topLeft.dy, closeTo(to.dy - 36, 0.5));

      await gesture.up();
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      // the gesture committed a measurement annotation
      expect(editing.document.page(0).annotations.single.subtype, 'Line');
    });

    testWidgets('touch: readout floats well above the finger', (tester) async {
      final (editing, _) = await pumpEditor(tester);
      editing.tool = PdfEditTool.measureDistance;
      await tester.pump();

      final from = view(100, 600);
      final to = view(320, 600);
      final gesture =
          await tester.startGesture(from, kind: PointerDeviceKind.touch);
      await gesture.moveTo(Offset.lerp(from, to, 0.5)!);
      await gesture.moveTo(to);
      await tester.pump();

      expect(find.byKey(readoutKey), findsOneWidget);
      final box = tester.getRect(find.byKey(readoutKey));
      // sits clearly above the contact point and is horizontally centered
      expect(box.top, closeTo(to.dy - 64, 0.5));
      expect(box.center.dx, closeTo(to.dx, 1.0));
      // farther above than the mouse offset (36)
      expect(to.dy - box.bottom, greaterThan(0));

      await gesture.up();
      await tester.pumpAndSettle(const Duration(milliseconds: 400));
    });

    testWidgets('no readout once the tool is disarmed', (tester) async {
      final (editing, _) = await pumpEditor(tester);
      editing.tool = PdfEditTool.measureDistance;
      await tester.pump();
      // nothing drawn yet → no readout
      expect(find.byKey(readoutKey), findsNothing);
    });
  });
}
