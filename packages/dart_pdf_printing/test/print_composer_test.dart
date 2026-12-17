import 'package:dart_pdf_printing/dart_pdf_printing.dart';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_cos/pdf_cos.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:pdf_graphics/pdf_graphics.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';

void main() {
  PdfDocument prepare(PdfDocument source, PrintSettings settings,
          {bool includeCopies = true,
          bool twoSided = false,
          int? sheetIndex}) =>
      PdfDocument.open(preparePrintDocument(source, settings,
          includeCopies: includeCopies,
          twoSided: twoSided,
          sheetIndex: sheetIndex));

  List<String> texts(PdfDocument document) => [
        for (var page = 0; page < document.pageCount; page++)
          PdfTextExtractor.extract(document, page).text.trim(),
      ];

  test('settings snapshot pages and clearing a selected print region', () {
    final pages = [0];
    final settings =
        PrintSettings(pages: pages, region: const PdfRect(10, 20, 100, 200));
    pages.add(1);
    expect(settings.pages, [0]);
    expect(() => settings.pages.add(2), throwsUnsupportedError);
    expect(settings.copyWith(copies: 3).region, settings.region);
    expect(settings.copyWith(clearRegion: true).region, isNull);
  });

  test('copies, collation, reverse and sparse page order preserve vector text',
      () {
    final source = PdfDocument.open(buildMultiPagePdf(4));
    final settings = PrintSettings(pages: [0, 3, 1], copies: 2);
    expect(texts(prepare(source, settings)),
        ['Page 1', 'Page 4', 'Page 2', 'Page 1', 'Page 4', 'Page 2']);
    expect(texts(prepare(source, settings.copyWith(collate: false))),
        ['Page 1', 'Page 1', 'Page 4', 'Page 4', 'Page 2', 'Page 2']);
    expect(
        texts(prepare(source, settings.copyWith(reverse: true),
            includeCopies: false)),
        ['Page 2', 'Page 4', 'Page 1']);
  });

  test(
      'n-up grouping happens before copies and preview selects the actual sheet',
      () {
    final source = PdfDocument.open(buildMultiPagePdf(5));
    final settings = PrintSettings(
        pages: [0, 1, 2, 3, 4],
        scaling: PrintScaling.multiple,
        pagesPerSheet: 2,
        copies: 3,
        collate: false,
        paperSize: PrintPaperSize.letter,
        rotation: PrintRotation.none);
    final full = prepare(source, settings);
    expect(printSheetCount(settings), 3);
    expect(full.pageCount, 9);
    expect(texts(full)[0], contains('Page 1'));
    expect(texts(full)[0], contains('Page 2'));
    expect(texts(full)[3], contains('Page 3'));
    expect(texts(full)[6], 'Page 5');
    final preview = prepare(source, settings, sheetIndex: 1);
    expect(preview.pageCount, 1);
    expect(texts(preview).single, texts(full)[3]);
    expect(preview.page(0).cropBox, full.page(3).cropBox);
    expect(preview.page(0).contentBytes(), full.page(3).contentBytes());
  });

  test('collated duplex copies start on a fresh sheet after an odd last page',
      () {
    final source = PdfDocument.open(buildMultiPagePdf(3));
    final output = prepare(source, PrintSettings(pages: [0, 1, 2], copies: 2),
        twoSided: true);
    expect(texts(output),
        ['Page 1', 'Page 2', 'Page 3', '', 'Page 1', 'Page 2', 'Page 3', '']);
    expect(output.page(3).cropBox, output.page(2).cropBox);
    expect(output.page(7).cropBox, output.page(6).cropBox);
  });

  test('uncollated duplex duplicates front/back pairs together', () {
    final source = PdfDocument.open(buildMultiPagePdf(4));
    final output = prepare(
        source, PrintSettings(pages: [0, 1, 2, 3], copies: 2, collate: false),
        twoSided: true);
    expect(texts(output), [
      'Page 1',
      'Page 2',
      'Page 1',
      'Page 2',
      'Page 3',
      'Page 4',
      'Page 3',
      'Page 4'
    ]);
  });

  test('duplex pairing follows n-up layout and reversed page order', () {
    final source = PdfDocument.open(buildMultiPagePdf(5));
    final settings = PrintSettings(
        pages: [0, 1, 2, 3, 4],
        scaling: PrintScaling.multiple,
        pagesPerSheet: 2,
        copies: 2,
        collate: false,
        reverse: true);
    final output = texts(prepare(source, settings, twoSided: true));
    expect(output, hasLength(8));
    expect(output[0], contains('Page 5'));
    expect(output[0], contains('Page 4'));
    expect(output[1], contains('Page 3'));
    expect(output[1], contains('Page 2'));
    expect(output.sublist(2, 4), output.sublist(0, 2));
    expect(output.sublist(4), ['Page 1', '', 'Page 1', '']);
    final preview = prepare(source, settings, twoSided: true, sheetIndex: 2);
    expect(texts(preview), ['Page 1']);
  });

  test('duplex paper-size changes start a new sheet with a matching blank back',
      () {
    final source = PdfDocument.open(buildVariedHeightPdf(3));
    final output =
        prepare(source, PrintSettings(pages: [0, 1, 2]), twoSided: true);
    expect(output.pageCount, 6);
    for (var i = 0; i < 3; i++) {
      expect(output.page(i * 2).cropBox, source.page(i).cropBox);
      expect(output.page(i * 2 + 1).cropBox, output.page(i * 2).cropBox);
      expect(texts(output)[i * 2 + 1], isEmpty);
    }
  });

  test('n-up reading directions position pages in the expected cells', () {
    final source = PdfDocument.open(buildMultiPagePdf(4));
    final base = PrintSettings(
        pages: [0, 1, 2, 3],
        scaling: PrintScaling.multiple,
        pagesPerSheet: 4,
        paperSize: PrintPaperSize.letter,
        rotation: PrintRotation.none);
    Map<String, PdfRect> bounds(PrintPageLayout layout) {
      final doc = prepare(source, base.copyWith(layout: layout));
      return {
        for (final run in PdfTextExtractor.extract(doc, 0).runs)
          run.text: run.bounds
      };
    }

    final horizontal = bounds(PrintPageLayout.horizontal);
    expect(horizontal['Page 1']!.left, lessThan(horizontal['Page 2']!.left));
    expect(horizontal['Page 1']!.top, greaterThan(horizontal['Page 3']!.top));
    final reversed = bounds(PrintPageLayout.horizontalReverse);
    expect(reversed['Page 1']!.left, greaterThan(reversed['Page 2']!.left));
    final vertical = bounds(PrintPageLayout.vertical);
    expect(vertical['Page 1']!.top, greaterThan(vertical['Page 2']!.top));
    expect(vertical['Page 1']!.left, lessThan(vertical['Page 3']!.left));
    final verticalReverse = bounds(PrintPageLayout.verticalReverse);
    expect(verticalReverse['Page 1']!.top,
        greaterThan(verticalReverse['Page 2']!.top));
    expect(verticalReverse['Page 1']!.left,
        greaterThan(verticalReverse['Page 3']!.left));
  });

  test('copies share forms and resources instead of duplicating artwork', () {
    final source = PdfDocument.open(buildMultiPagePdf(1));
    final bytes = preparePrintDocument(source, PrintSettings(pages: [0]));
    final copies =
        preparePrintDocument(source, PrintSettings(pages: [0], copies: 99));
    final output = PdfDocument.open(copies);
    expect(copies.length - bytes.length, lessThan(30000));
    final first = output.page(0).dict['Contents'];
    for (var page = 1; page < output.pageCount; page++) {
      expect(output.page(page).dict['Contents'], first);
    }
  });

  test('paper dimensions and UserUnit preserve real physical size', () {
    final source =
        _fixture(rotation: 90, unit: 2, box: const PdfRect(20, 30, 220, 330));
    final printed = prepare(source, PrintSettings(pages: [0]));
    expect(printed.page(0).cropBox, const PdfRect(0, 0, 600, 400));
    expect(printed.page(0).rotation, 0);
    final letter = prepare(
        source,
        PrintSettings(
            pages: [0],
            paperSize: PrintPaperSize.letter,
            orientation: PrintOrientation.landscape));
    expect(letter.page(0).cropBox, const PdfRect(0, 0, 792, 612));
    final cropped = prepare(
        source,
        PrintSettings(
            pages: [0],
            region: const PdfRect(30, 40, 130, 90),
            rotation: PrintRotation.none));
    expect(cropped.page(0).cropBox, const PdfRect(0, 0, 200, 100));
  });

  test('custom scale, fit and reduce-only produce distinct text geometry', () {
    final source = PdfDocument.open(buildMultiPagePdf(1));
    final base = PrintSettings(
        pages: [0],
        rotation: PrintRotation.none,
        paperSize: PrintPaperSize.tabloid,
        center: false);
    double textWidth(PrintSettings settings) =>
        PdfTextExtractor.extract(prepare(source, settings), 0)
            .runs
            .single
            .bounds
            .width;
    final original = textWidth(base);
    expect(
        textWidth(base.copyWith(scaling: PrintScaling.custom, customScale: 50)),
        closeTo(original / 2, 0.001));
    expect(textWidth(base.copyWith(scaling: PrintScaling.reducePaper)),
        closeTo(original, 0.001));
    expect(textWidth(base.copyWith(scaling: PrintScaling.fitPaper)),
        greaterThan(original));
    expect(
        textWidth(base.copyWith(scaling: PrintScaling.fitMargins, margin: 100)),
        lessThan(textWidth(base.copyWith(scaling: PrintScaling.fitPaper))));
  });

  test('print flags, NoView, widgets and content choices match paper semantics',
      () {
    final source = _fixture(annotations: [
      _annotation('Shown', flags: 4),
      _annotation('PrintOnly', flags: 4 | 32),
      _annotation('ScreenOnly', flags: 0),
      _annotation('Hidden', flags: 4 | 2),
      _annotation('FieldValue', flags: 4, subtype: 'Widget'),
    ]);
    final before = source.page(0).dict.toString();
    final settings = PrintSettings(pages: [0]);
    final all = texts(prepare(source, settings)).single;
    expect(all, contains('Page content'));
    expect(all, contains('Shown'));
    expect(all, contains('PrintOnly'));
    expect(all, contains('FieldValue'));
    expect(all, isNot(contains('ScreenOnly')));
    expect(all, isNot(contains('Hidden')));
    final document = texts(prepare(
            source, settings.copyWith(content: PrintContent.documentOnly)))
        .single;
    expect(document, contains('Page content'));
    expect(document, contains('FieldValue'));
    expect(document, isNot(contains('Shown')));
    final markups = texts(prepare(
            source, settings.copyWith(content: PrintContent.markupsOnly)))
        .single;
    expect(markups, contains('Shown'));
    expect(markups, isNot(contains('Page content')));
    expect(markups, isNot(contains('FieldValue')));
    expect(source.page(0).dict.toString(), before);
    expect(source.page(0).annotations, hasLength(5));
  });

  test('encrypted source opens as an unencrypted printable copy', () {
    for (final revision in [2, 3, 4, 6]) {
      final source = PdfDocument.open(
          buildEncryptedPdf(revision: revision, userPassword: 'private'),
          password: 'private');
      final output = prepare(source, PrintSettings(pages: [0]));
      expect(output.cos.isEncrypted, isFalse);
      expect(texts(output).single, 'Hello, world!');
      expect(source.cos.isEncrypted, isTrue);
    }
  });

  test('optional-content visibility survives the new document catalog', () {
    final source = _fixture(
        hideContent: true,
        annotations: [_annotation('Visible markup', flags: 4)]);
    final output = prepare(source, PrintSettings(pages: [0]));
    expect(texts(output).single, contains('Visible markup'));
    expect(texts(output).single, isNot(contains('Page content')));
    expect(output.cos.resolve(output.catalog['OCProperties']),
        isA<CosDictionary>());
  });

  test('fallback annotations retain independent fill and stroke opacity', () {
    final shape = _annotation('', flags: 4, subtype: 'Square')
      ..['C'] = CosArray(
          [const CosInteger(1), const CosInteger(0), const CosInteger(0)])
      ..['IC'] = CosArray(
          [const CosInteger(1), const CosInteger(0), const CosInteger(0)])
      ..['CA'] = const CosReal(0.2)
      ..['ca'] = const CosReal(0.6);
    final source = _fixture(annotations: [shape]);
    final original = RecordingPdfDevice();
    PdfInterpreter(cos: source.cos, device: original)
        .drawAnnotations(source.page(0), forPrint: true);
    final output = prepare(source, PrintSettings(pages: [0]));
    final printed = RecordingPdfDevice();
    PdfInterpreter(cos: output.cos, device: printed).drawPage(output.page(0));
    expect(original.commands.whereType<PdfFillPathCommand>().single.alpha, 0.6);
    expect(
        original.commands.whereType<PdfStrokePathCommand>().single.alpha, 0.2);
    expect(printed.commands.whereType<PdfFillPathCommand>().single.alpha, 0.6);
    expect(
        printed.commands.whereType<PdfStrokePathCommand>().single.alpha, 0.2);
  });

  test('fallback highlight opacity uses declared values before its default',
      () {
    for (final opacity in [null, 0.7]) {
      final highlight = _annotation('', flags: 4, subtype: 'Highlight')
        ..['QuadPoints'] = CosArray([
          for (final value in [50, 500, 400, 500, 50, 400, 400, 400])
            CosInteger(value)
        ]);
      if (opacity != null) highlight['CA'] = CosReal(opacity);
      final source = _fixture(annotations: [highlight]);
      final output = prepare(source, PrintSettings(pages: [0]));
      final printed = RecordingPdfDevice();
      PdfInterpreter(cos: output.cos, device: printed).drawPage(output.page(0));
      expect(printed.commands.whereType<PdfFillPathCommand>().single.alpha,
          opacity ?? 0.35);
    }
  });

  test('interleaved form widgets and markups retain annotation paint order',
      () {
    final source = _fixture(annotations: [
      _appearanceAnnotation('Square', 0xFF0000),
      _appearanceAnnotation('Widget', 0x0000FF),
      _appearanceAnnotation('Square', 0x00FF00),
    ]);
    final original = RecordingPdfDevice();
    PdfInterpreter(cos: source.cos, device: original)
        .drawAnnotations(source.page(0), forPrint: true);
    final expected = original.commands
        .whereType<PdfFillPathCommand>()
        .map((command) => command.color)
        .toList();
    expect(expected, [
      const PdfColor(1, 0, 0),
      const PdfColor(0, 0, 1),
      const PdfColor(0, 1, 0),
    ]);
    for (final content in PrintContent.values) {
      final output =
          prepare(source, PrintSettings(pages: [0], content: content));
      final printed = RecordingPdfDevice();
      PdfInterpreter(cos: output.cos, device: printed).drawPage(output.page(0));
      expect(
          printed.commands.whereType<PdfFillPathCommand>().map((c) => c.color),
          switch (content) {
            PrintContent.documentAndMarkups => expected,
            PrintContent.documentOnly => [expected[1]],
            PrintContent.markupsOnly => [expected[0], expected[2]],
          });
    }
  });

  test('print layer usage is frozen identically for preview and native print',
      () {
    for (final printVisible in [true, false]) {
      final source =
          _fixture(hideContent: printVisible, printVisible: printVisible);
      final output = prepare(source, PrintSettings(pages: [0]));
      expect(texts(output).single.contains('Page content'), printVisible);
      final properties =
          output.cos.resolve(output.catalog['OCProperties']) as CosDictionary;
      final config = output.cos.resolve(properties['D']) as CosDictionary;
      expect(config['AS'], isNull);
      final groups = output.cos.resolve(properties['OCGs']) as CosArray;
      final group = output.cos.resolve(groups[0]) as CosDictionary;
      expect(group['Usage'], isNull);
    }
  });

  test('whole-job validation catches margins on a smaller later sheet', () {
    final source = PdfDocument.open(buildVariedHeightPdf(3));
    final settings = PrintSettings(
        pages: [0, 1, 2], scaling: PrintScaling.fitMargins, margin: 200);
    expect(() => prepare(source, settings, sheetIndex: 0), returnsNormally);
    expect(() => validatePrintSettings(source, settings), throwsArgumentError);
    expect(() => validatePrintSettings(source, settings.copyWith(margin: 10)),
        returnsNormally);
  });

  test('plot tiles use row-major margin and overlap at actual size', () {
    const margin = 20.0;
    const overlap = 40.0;
    const options = PlotTileSettings(
      paperSize: PrintPaperSize.a4,
      landscape: false,
      margin: margin,
      overlap: overlap,
    );
    final source = _fixture(box: const PdfRect(0, 0, 1300, 1000));
    final plan = planPlotTiles(source, 0, options);
    expect((plan.columns, plan.rows, plan.pageCount), (3, 2, 6));
    final output = PdfDocument.open(prepareTiledPlotPdf(source, 0, options));
    expect(output.pageCount, plan.pageCount);
    final resources = output.page(0).dict['Resources'];
    final positions = <(double, double)>[];
    for (var i = 0; i < output.pageCount; i++) {
      final page = output.page(i);
      expect(page.mediaBox.width, closeTo(210 * 72 / 25.4, 1e-8));
      expect(page.mediaBox.height, closeTo(297 * 72 / 25.4, 1e-8));
      expect(page.dict['Resources'], resources,
          reason: 'every sheet draws the same vector Form');
      final lines = String.fromCharCodes(page.contentBytes()).split('\n');
      final rect = lines.singleWhere((line) => line.endsWith(' re'));
      final rectArgs = rect.split(' ').take(4).map(double.parse).toList();
      expect(rectArgs[0], margin);
      expect(rectArgs[1], margin);
      expect(rectArgs[2], closeTo(plan.printableWidth, 1e-8));
      expect(rectArgs[3], closeTo(plan.printableHeight, 1e-8));
      expect(lines, containsAllInOrder(['W', 'n', '/Plot Do']));
      final cm = lines.singleWhere((line) => line.endsWith(' cm'));
      final transform = cm.split(' ').take(6).map(double.parse).toList();
      expect(transform.take(4), [1, 0, 0, 1]);
      positions.add((transform[4], transform[5]));
      expect(page.annotations, isEmpty);
    }
    expect(positions[0].$1, margin);
    expect(positions[0].$2, closeTo(plan.paperHeight - margin - 1000, 1e-8));
    for (final firstInRow in [0, 3]) {
      expect(positions[firstInRow].$1, margin);
      for (var i = firstInRow + 1; i <= firstInRow + 2; i++) {
        expect(positions[i - 1].$1 - positions[i].$1,
            closeTo(plan.printableWidth - overlap, 1e-8));
      }
    }
    expect(positions[3].$2 - positions[0].$2,
        closeTo(plan.printableHeight - overlap, 1e-8));
    // The preview geometry agrees with what each sheet actually draws: the
    // plot's top-left lands sheetOffset() up and left of the clip corner.
    expect((plan.plotWidth, plan.plotHeight), (1300, 1000));
    expect(plan.overlap, overlap);
    for (var i = 0; i < output.pageCount; i++) {
      final offset = plan.sheetOffset(i ~/ plan.columns, i % plan.columns);
      expect(positions[i].$1, closeTo(margin - offset.left, 1e-8));
      expect(positions[i].$2 + 1000,
          closeTo(plan.paperHeight - margin + offset.top, 1e-8));
    }
    expect(() => plan.sheetOffset(2, 0), throwsRangeError);
    expect(source.pageCount, 1);
    expect(source.page(0).mediaBox, const PdfRect(0, 0, 1300, 1000));
  });

  test('plot geometry respects rotated offset boxes, UserUnit and scale', () {
    final source =
        _fixture(rotation: 90, unit: 2, box: const PdfRect(20, 30, 420, 730));
    const options = PlotTileSettings(margin: 20, overlap: 5);
    final plan = planPlotTiles(source, 0, options);
    expect((plan.columns, plan.rows), (2, 1));
    final output = PdfDocument.open(prepareTiledPlotPdf(source, 0, options));
    expect(output.page(0).rotation, 0);
    expect(output.page(0).mediaBox.width, closeTo(420 * 72 / 25.4, 1e-8));
    expect(output.page(0).mediaBox.height, closeTo(297 * 72 / 25.4, 1e-8));
    expect(texts(output).join(' '), contains('Page content'));
    const half = PlotTileSettings(scale: 0.5);
    expect(planPlotTiles(source, 0, half).pageCount, 1);
    final halfPdf = PdfDocument.open(prepareTiledPlotPdf(source, 0, half));
    expect(String.fromCharCodes(halfPdf.page(0).contentBytes()),
        contains('0.5 0 0 0.5 0 '));
  });

  test('tiles flatten visible notes and stamps without changing print flags',
      () {
    final source = _fixture(
      printVisible: false,
      annotations: [
        _annotation('Blue notes', flags: 0),
        _annotation('Print only', flags: 4 | 32),
        _annotation('Hidden', flags: 2),
        _appearanceAnnotation('Stamp', 0xFF0000)..['F'] = const CosInteger(0),
      ],
    );
    final before = source.page(0).dict.toString();
    final output = PdfDocument.open(prepareTiledPlotPdf(
        source, 0, const PlotTileSettings(landscape: false)));
    final tiled = texts(output).single;
    expect(tiled, contains('Page content'));
    expect(tiled, contains('Blue notes'));
    expect(tiled, isNot(contains('Print only')));
    expect(tiled, isNot(contains('Hidden')));
    final device = RecordingPdfDevice();
    PdfInterpreter(cos: output.cos, device: device).drawPage(output.page(0));
    expect(device.commands.whereType<PdfFillPathCommand>().map((c) => c.color),
        contains(const PdfColor(1, 0, 0)));
    expect(output.page(0).annotations, isEmpty);
    expect(source.page(0).dict.toString(), before);
    expect(source.page(0).annotations, hasLength(4));
    final printed = texts(prepare(source, PrintSettings(pages: [0]))).single;
    expect(printed, isNot(contains('Page content')));
    expect(printed, isNot(contains('Blue notes')));
    expect(printed, contains('Print only'));
  });

  test('plot tiles fit the largest print onto a sheet budget', () {
    // A3 is 841.89 x 1190.55 pt; with no margin or overlap a landscape
    // sheet is 1190.55 wide.
    const a3Long = 420 * 72 / 25.4;
    const a3Short = 297 * 72 / 25.4;
    final square = _fixture(box: const PdfRect(0, 0, 1000, 1000));
    final four = planPlotTiles(
        square, 0, const PlotTileSettings(sheets: 4, landscape: null));
    expect(four.pageCount, 4);
    expect((four.columns, four.rows), (2, 2));
    // 2 x 2 portrait is 1683.8 x 2381.1, so the square is 1683.8 wide;
    // landscape gives the same 2381.1 x 1683.8 bound - the tie keeps
    // landscape, the default.
    expect(four.scale, closeTo(2 * a3Short / 1000, 1e-6));
    expect(four.landscape, isTrue);

    // A long strip: four sheets in a row beat any grid, and the automatic
    // orientation picks landscape because its long side runs along the plot.
    final strip = _fixture(box: const PdfRect(0, 0, 4000, 500));
    final row = planPlotTiles(
        strip, 0, const PlotTileSettings(sheets: 4, landscape: null));
    expect((row.columns, row.rows, row.landscape), (4, 1, true));
    expect(row.scale, closeTo(4 * a3Long / 4000, 1e-6));
    final portrait = planPlotTiles(
        strip, 0, const PlotTileSettings(sheets: 4, landscape: false));
    expect((portrait.columns, portrait.rows), (4, 1));
    expect(portrait.scale, lessThan(row.scale));

    // Overlap and margins come out of each sheet before the fit.
    const margin = 10.0;
    const overlap = 20.0;
    final overlapped = planPlotTiles(strip, 0,
        const PlotTileSettings(sheets: 4, margin: margin, overlap: overlap));
    final usable = a3Long - 2 * margin;
    expect(overlapped.columns, 4);
    expect(overlapped.scale, closeTo((4 * usable - 3 * overlap) / 4000, 1e-6));

    // A budget that the plot does not need is not spent: a 3-sheet budget
    // on a square only uses a single row or column's worth.
    final three = planPlotTiles(
        square, 0, const PlotTileSettings(sheets: 3, landscape: null));
    expect(three.pageCount, lessThanOrEqualTo(3));
    expect(three.scale, greaterThan(a3Short / 1000));

    // Fitting scales down too, and the output really lands on the sheets.
    final big = _fixture(box: const PdfRect(0, 0, 9000, 3000));
    const settings = PlotTileSettings(sheets: 2, landscape: null);
    final plan = planPlotTiles(big, 0, settings);
    expect(plan.pageCount, 2);
    expect(plan.scale, lessThan(1));
    final output = PdfDocument.open(prepareTiledPlotPdf(big, 0, settings));
    expect(output.pageCount, 2);
    expect(output.page(0).mediaBox.width, closeTo(a3Long, 1e-8));
    final cm = String.fromCharCodes(output.page(0).contentBytes())
        .split('\n')
        .singleWhere((line) => line.endsWith(' cm'));
    expect(double.parse(cm.split(' ').first), closeTo(plan.scale, 1e-9));
  });

  test('automatic orientation in scale mode needs the fewest sheets', () {
    final tall = _fixture(box: const PdfRect(0, 0, 800, 1150));
    final landscape = planPlotTiles(tall, 0, const PlotTileSettings());
    expect(landscape.pageCount, 2);
    final auto =
        planPlotTiles(tall, 0, const PlotTileSettings(landscape: null));
    expect((auto.pageCount, auto.landscape, auto.scale), (1, false, 1));
  });

  test('plot planning rejects unreasonable inputs before reading artwork', () {
    final source = _fixture();
    for (final options in [
      const PlotTileSettings(paperSize: PrintPaperSize.auto),
      const PlotTileSettings(margin: 999),
      const PlotTileSettings(overlap: 999),
      const PlotTileSettings(overlap: -1),
      const PlotTileSettings(scale: 0),
      const PlotTileSettings(scale: double.nan),
      const PlotTileSettings(scale: 1000),
      const PlotTileSettings(sheets: 0),
      const PlotTileSettings(sheets: 1000),
      const PlotTileSettings(sheets: 4, overlap: 999, landscape: null),
    ]) {
      expect(() => planPlotTiles(source, 0, options), throwsArgumentError);
    }
    expect(() => planPlotTiles(source, 1, const PlotTileSettings()),
        throwsRangeError);
    final huge = _fixture(box: const PdfRect(0, 0, 100000000, 100));
    expect(() => prepareTiledPlotPdf(huge, 0, const PlotTileSettings()),
        throwsArgumentError);
  });

  test('validation rejects empty, invalid, nonfinite and impossible jobs', () {
    final source = PdfDocument.open(buildMultiPagePdf(1));
    for (final settings in [
      PrintSettings(pages: []),
      PrintSettings(pages: [1]),
      PrintSettings(pages: [0], copies: 0),
      PrintSettings(pages: [0], customScale: double.nan),
      PrintSettings(pages: [0], offsetX: double.infinity),
      PrintSettings(pages: [0], scaling: PrintScaling.fitMargins, margin: 999),
      PrintSettings(pages: [0], region: const PdfRect(1000, 1000, 1100, 1100)),
    ]) {
      expect(() => prepare(source, settings), throwsArgumentError);
    }
    expect(() => prepare(source, PrintSettings(pages: [0]), sheetIndex: 1),
        throwsRangeError);
  });

  for (final name in [
    'pdfkit_compressed.pdf',
    'openoffice.pdf',
    'cmykjpeg.pdf',
    'xobject-image.pdf'
  ]) {
    test('checked-in corpus keeps text and encoded image content: $name', () {
      final source = PdfDocument.open(
          File('../../test_corpora/pdfjs/$name').readAsBytesSync());
      final before = source.page(0).contentBytes();
      final output = prepare(
          source,
          PrintSettings(
              pages: [0],
              content: PrintContent.documentOnly,
              rotation: PrintRotation.none));
      final original = RecordingPdfDevice();
      PdfInterpreter(cos: source.cos, device: original)
          .drawPageContent(source.page(0), before);
      final printed = RecordingPdfDevice();
      PdfInterpreter(cos: output.cos, device: printed).drawPage(output.page(0));
      expect(printed.imageRequests.length, original.imageRequests.length);
      for (var i = 0; i < original.imageRequests.length; i++) {
        final input = original.imageRequests[i].stream;
        final copied = printed.imageRequests[i].stream;
        expect(copied.rawBytes, input.rawBytes);
        expect(output.cos.resolve(copied.dictionary['Filter']).toString(),
            source.cos.resolve(input.dictionary['Filter']).toString());
      }
      expect(PdfTextExtractor.extract(output, 0).text,
          PdfTextExtractor.extract(source, 0).text);
      expect(source.page(0).contentBytes(), before);
    });
  }
}

PdfDocument _fixture({
  int rotation = 0,
  double unit = 1,
  bool hideContent = false,
  bool? printVisible,
  PdfRect box = const PdfRect(0, 0, 612, 792),
  List<CosDictionary> annotations = const [],
}) {
  final builder = CosDocumentBuilder();
  final pages = CosDictionary({'Type': const CosName('Pages')});
  final root = builder.add(pages);
  final layer = builder.add(CosDictionary({
    'Type': const CosName('OCG'),
    'Name': CosString.fromText('Hidden'),
    if (printVisible != null)
      'Usage': CosDictionary({
        'Print': CosDictionary({
          'PrintState': CosName(printVisible ? 'ON' : 'OFF'),
        })
      }),
  }));
  final content = (ContentWriter()
        ..op('/OC /Layer BDC')
        ..beginText()
        ..font('F1', 12)
        ..textAt(box.left + 20, box.top - 30)
        ..showText('Page content')
        ..endText()
        ..endMarkedContent())
      .takeBytes();
  for (final annotation in annotations) {
    final appearance = annotation['AP'];
    if (appearance is CosDictionary && appearance['N'] is CosStream) {
      appearance['N'] = builder.add(appearance['N']!);
    }
  }
  final page = builder.add(CosDictionary({
    'Type': const CosName('Page'),
    'Parent': root,
    'MediaBox': CosArray([
      CosReal(box.left),
      CosReal(box.bottom),
      CosReal(box.right),
      CosReal(box.top)
    ]),
    'Rotate': CosInteger(rotation),
    'UserUnit': CosReal(unit),
    'Contents': builder.add(CosStream(
        CosDictionary({'Length': CosInteger(content.length)}), content)),
    'Resources': CosDictionary({
      'Properties': CosDictionary({'Layer': layer}),
      'Font': CosDictionary({
        'F1': CosDictionary({
          'Type': const CosName('Font'),
          'Subtype': const CosName('Type1'),
          'BaseFont': const CosName('Helvetica'),
        })
      })
    }),
    'Annots': CosArray(
        [for (final annotation in annotations) builder.add(annotation)]),
  }));
  pages['Kids'] = CosArray([page]);
  pages['Count'] = const CosInteger(1);
  return PdfDocument.open(builder.build(
      root: builder.add(CosDictionary({
    'Type': const CosName('Catalog'),
    'Pages': root,
    'OCProperties': CosDictionary({
      'OCGs': CosArray([layer]),
      'D': CosDictionary({
        'BaseState': const CosName('ON'),
        'OFF': CosArray([if (hideContent) layer]),
        if (printVisible != null)
          'AS': CosArray([
            CosDictionary({
              'Event': const CosName('Print'),
              'Category': CosArray([const CosName('Print')]),
              'OCGs': CosArray([layer]),
            })
          ]),
      }),
    }),
  }))));
}

CosDictionary _annotation(String text,
        {required int flags, String subtype = 'FreeText'}) =>
    CosDictionary({
      'Type': const CosName('Annot'),
      'Subtype': CosName(subtype),
      'Rect': CosArray([
        const CosInteger(50),
        const CosInteger(400),
        const CosInteger(400),
        const CosInteger(500)
      ]),
      'F': CosInteger(flags),
      'Contents': CosString.fromText(text),
      'DA': CosString.fromText('/Helv 12 Tf 0 g'),
      if (subtype == 'Widget') ...{
        'FT': const CosName('Tx'),
        'T': CosString.fromText('field'),
        'V': CosString.fromText(text),
      },
    });

CosDictionary _appearanceAnnotation(String subtype, int color) {
  final content = (ContentWriter()
        ..fillColor(color)
        ..rect(0, 0, 350, 100)
        ..fill())
      .takeBytes();
  return _annotation('', flags: 4, subtype: subtype)
    ..['AP'] = CosDictionary({
      'N': CosStream(
          CosDictionary({
            'Type': const CosName('XObject'),
            'Subtype': const CosName('Form'),
            'BBox': CosArray([
              const CosInteger(0),
              const CosInteger(0),
              const CosInteger(350),
              const CosInteger(100),
            ]),
            'Resources': CosDictionary(),
            'Length': CosInteger(content.length),
          }),
          content),
    });
}
