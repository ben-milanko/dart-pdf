import 'dart:convert';

import 'package:pdf_document/pdf_document.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';
import 'package:test/test.dart';

PdfDocument edited(PdfDocument doc, void Function(PdfEditor) edit) {
  final editor = PdfEditor(doc);
  edit(editor);
  return PdfDocument.open(editor.save());
}

/// A CSV reader strict enough to notice bad quoting.
List<List<String>> parseCsv(String text) {
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var i = 0;
  while (i < text.length) {
    if (text[i] == '"') {
      expect(cell.isEmpty, isTrue, reason: 'quote inside a bare cell');
      i++;
      while (true) {
        if (text[i] == '"') {
          if (i + 1 < text.length && text[i + 1] == '"') {
            cell.write('"');
            i += 2;
            continue;
          }
          i++;
          break;
        }
        cell.write(text[i++]);
      }
      expect(text[i] == ',' || text.startsWith('\r\n', i), isTrue,
          reason: 'text after a closing quote');
      continue;
    }
    if (text[i] == ',') {
      row.add(cell.toString());
      cell.clear();
      i++;
    } else if (text.startsWith('\r\n', i)) {
      row.add(cell.toString());
      cell.clear();
      rows.add(row);
      row = [];
      i += 2;
    } else {
      cell.write(text[i++]);
    }
  }
  expect(row, isEmpty, reason: 'the last row ends with CRLF');
  return rows;
}

void main() {
  late PdfDocument document;
  late List<PdfMarkup> markups;
  setUpAll(() {
    document = PdfDocument.open(buildMarkedUpDrawing());
    markups = PdfMarkup.of(document);
  });

  PdfMarkup byComment(String start) =>
      markups.singleWhere((m) => m.comment.startsWith(start));

  group('rows', () {
    test('one per markup: no links, pop-ups, replies or states', () {
      expect([
        for (var page = 0; page < 4; page++)
          markups.where((m) => m.pageIndex == page).length,
      ], [
        11,
        7,
        5,
        0
      ]);
      expect(markups.map((m) => m.type), isNot(contains('Link')));
      expect(markups.map((m) => m.type), isNot(contains('Popup')));
    });

    test('reads what the markup carries', () {
      final cloud = byComment('Door D04');
      expect(cloud.type, PdfMarkup.cloud);
      expect(cloud.subject, 'Coordination');
      expect(cloud.author, 'Priya Nair');
      expect(cloud.status, PdfReviewState.accepted);
      expect(cloud.replyCount, 2);
      expect(cloud.color, 0xD32F2F);
      expect(cloud.comment.split('\n'), hasLength(4));
      expect(cloud.created, DateTime.utc(2026, 11, 3, 1));
      expect(cloud.isLocked, isFalse);
      expect(cloud.canSetStatus, isTrue);
      expect(cloud.covers(0, cloud.slot), isTrue);
      expect(cloud.covers(1, cloud.slot), isFalse);
    });

    test('leaves out what it does not', () {
      final ink = byComment('Not to scale');
      expect(ink.author, isNull);
      expect(ink.created, isNull);
      expect(ink.modified, isNull);
      expect(ink.subject, isNull);
      expect(ink.measurement, isNull);
      expect(ink.status, PdfReviewState.none);
      expect(byComment('APPROVED').color, isNull);
      expect(byComment('APPROVED').isLocked, isTrue);
    });

    test('tells callouts and text boxes apart, by their ink not their fill',
        () {
      expect(byComment('Confirm slab').type, PdfMarkup.callout);
      expect(byComment('Confirm slab').color, 0x1565C0);
      expect(byComment('Hold until').type, 'FreeText');
      expect(byComment('Hold until').color, 0xD32F2F);
    });

    test('measurements split into a number and a unit', () {
      final length = byComment('26.46 m').measurement!;
      expect(length.kind, PdfMeasurementKind.distance);
      expect(length.value, closeTo(26.458, 0.001));
      expect(length.unit, 'm');
      final area = markups.firstWhere(
          (m) => m.type == PdfMarkup.measurementType(PdfMeasurementKind.area));
      expect(area.measurement!.unit, 'm²');
      final written = byComment('TYP.').measurement!;
      expect(written.value, isNull);
      expect(written.unit, isEmpty);
      expect(written.text, 'TYP.');
      expect(PdfMarkup.measurementKindOf(area.type), PdfMeasurementKind.area);
      expect(PdfMarkup.measurementKindOf('Square'), isNull);
    });

    test('a group is one row for its lead', () {
      final group = markups.singleWhere((m) => m.isGroup);
      expect(group.type, 'Square');
      expect(group.slots, hasLength(2));
      expect(group.comment, startsWith('Keep this zone'));
      for (final slot in group.slots) {
        expect(group.covers(1, slot), isTrue);
      }
    });

    test('a grouped row borrows missing values and adds measurements up', () {
      var doc = edited(PdfDocument.open(buildClassicPdf()), (e) {
        const rect = PdfRect(10, 10, 60, 60);
        e.addSquare(0, rect);
        final measure = PdfMeasure.scale(unitsPerPoint: 0.1, unitLabel: 'm');
        e.addMeasurement(
            0, PdfMeasurementKind.distance, const [(0, 0), (100, 0)],
            measure: measure, author: 'Ann');
        e.addMeasurement(
            0, PdfMeasurementKind.distance, const [(0, 9), (50, 9)],
            measure: measure);
      });
      doc = edited(
          doc, (e) => e.groupAnnotations(0, e.document.page(0).annotations));
      final row = PdfMarkup.of(doc).single;
      expect(row.slots, hasLength(3));
      expect(row.author, 'Ann');
      expect(row.measurement!.value, closeTo(15, 1e-6));
      expect(row.measurement!.text, '15 m');
    });

    test('a reply whose parent is gone keeps a row', () {
      var doc = edited(PdfDocument.open(buildClassicPdf()),
          (e) => e.addSquare(0, const PdfRect(10, 10, 60, 60)));
      doc = edited(
          doc,
          (e) => e.replyToAnnotation(
              0, e.document.page(0).annotations.single, 'Orphan'));
      expect(PdfMarkup.of(doc).single.replyCount, 1);
      doc.page(0).annotations.last.dict.entries.remove('IRT');
      expect(PdfMarkup.of(doc).map((m) => m.comment), ['', 'Orphan']);
    });

    test('a page or document with none has no rows', () {
      expect(PdfMarkup.of(PdfDocument.open(buildClassicPdf())), isEmpty);
      expect(PdfMarkup.onPage(document.page(3), 3), isEmpty);
    });
  });

  group('sorting', () {
    List<PdfMarkup> sort(PdfMarkupColumn column, {bool ascending = true}) =>
        PdfMarkupSort(column, ascending: ascending)
            .apply(markups, labels: PdfPageLabels.of(document));

    test('keeps every row, whatever the column', () {
      for (final column in PdfMarkupColumn.values) {
        for (final ascending in [true, false]) {
          expect(sort(column, ascending: ascending).toSet(), markups.toSet(),
              reason: '$column');
        }
      }
    });

    test('measurements go by size, not by their text', () {
      final values = [
        for (final m in sort(PdfMarkupColumn.measurement))
          if (m.measurement?.value case final value?
              when m.type.endsWith('distance'))
            value,
      ];
      expect(values, hasLength(3));
      expect(values, [...values]..sort());
      expect(values.first, lessThan(10)); // 8.47 before 18.34 and 26.46
    });

    test('mixed units compare in one unit', () {
      final doc = edited(PdfDocument.open(buildClassicPdf()), (e) {
        for (final (unit, perPoint) in [('m', 0.02), ('mm', 9.0)]) {
          e.addMeasurement(
              0, PdfMeasurementKind.distance, const [(0, 0), (100, 0)],
              measure:
                  PdfMeasure.scale(unitsPerPoint: perPoint, unitLabel: unit));
        }
      });
      final sorted = const PdfMarkupSort(PdfMarkupColumn.measurement)
          .apply(PdfMarkup.of(doc));
      expect(sorted.map((m) => m.measurement!.unit), ['mm', 'm']);
    });

    test('dates go by time and empties go last both ways', () {
      for (final ascending in [true, false]) {
        final rows = sort(PdfMarkupColumn.created, ascending: ascending);
        expect(rows.last.created, isNull);
        final dates = rows.map((m) => m.created).whereType<DateTime>();
        final expected = [...dates]..sort();
        expect(dates, ascending ? expected : expected.reversed);
      }
    });

    test('ties stay in document order both ways', () {
      for (final ascending in [true, false]) {
        final rows = sort(PdfMarkupColumn.author, ascending: ascending)
            .where((m) => m.author == 'Site team')
            .toList();
        final expected = markups.where((m) => m.author == 'Site team');
        expect(rows, expected);
      }
    });

    test('text reads digits as numbers and ignores case', () {
      final doc = edited(PdfDocument.open(buildClassicPdf()), (e) {
        for (final text in ['Detail 10', 'detail 2', 'Cover', '7']) {
          e.addSquare(0, const PdfRect(0, 0, 9, 9), contents: text);
        }
      });
      final sorted =
          const PdfMarkupSort(PdfMarkupColumn.comment).apply(PdfMarkup.of(doc));
      expect(sorted.map((m) => m.comment),
          ['7', 'Cover', 'detail 2', 'Detail 10']);
    });

    test('types go by their visible names', () {
      final sorted = const PdfMarkupSort(PdfMarkupColumn.type).apply(markups,
          names: PdfMarkupNames(
              type: (type) => type == PdfMarkup.cloud ? 'AAA' : 'BBB'));
      expect(sorted.first.type, PdfMarkup.cloud);
      expect(sorted[3].type, isNot(PdfMarkup.cloud));
    });

    test('choosing a heading sorts, then reverses', () {
      const sort = PdfMarkupSort(PdfMarkupColumn.page);
      final author = sort.toggled(PdfMarkupColumn.author);
      expect(author.column, PdfMarkupColumn.author);
      expect(author.ascending, isTrue);
      final back = author.toggled(PdfMarkupColumn.author);
      expect(back.ascending, isFalse);
      expect(back.toggled(PdfMarkupColumn.author).ascending, isTrue);
      expect(back.toggled(PdfMarkupColumn.page).ascending, isTrue);
    });
  });

  group('filtering', () {
    test('values on one axis widen, axes narrow', () {
      const clouds = PdfMarkupFilter(types: {PdfMarkup.cloud});
      expect(clouds.apply(markups), hasLength(3));
      expect(
          clouds.copyWith(authors: {'Priya Nair', 'Zoë Müller'}).apply(markups),
          hasLength(3));
      expect(clouds.copyWith(pages: {0}).apply(markups), hasLength(1));
      expect(
          clouds.copyWith(statuses: {PdfReviewState.rejected}).apply(markups),
          hasLength(1));
      expect(clouds.copyWith(colors: {0xD32F2F}).apply(markups), hasLength(2));
    });

    test('null finds the markups with no author or colour', () {
      expect(
          const PdfMarkupFilter(authors: {null}).apply(markups).single.comment,
          'Not to scale');
      expect(
          const PdfMarkupFilter(colors: {null}).apply(markups), hasLength(2));
    });

    test('searches comments, replies, names and measurements', () {
      int found(String query) => PdfMarkupFilter(query: query)
          .apply(markups,
              names: PdfMarkupNames(
                  type: (type) => type == PdfMarkup.cloud ? 'Wolke' : type))
          .length;
      expect(found('riser'), 1);
      expect(found('SERVICES WILL'), 1, reason: 'a reply');
      expect(found('door priya'), 1, reason: 'words in any order');
      expect(found('wolke'), 3, reason: 'the visible type name');
      expect(found('rejected'), 1);
      expect(found('26.46'), 1);
      expect(found('zoë'), 4);
      expect(found('nothing like this'), 0);
      expect(found('   '), markups.length);
    });

    test('knows when it is on', () {
      expect(const PdfMarkupFilter().isEmpty, isTrue);
      expect(const PdfMarkupFilter(query: '  ').isEmpty, isTrue);
      expect(const PdfMarkupFilter(query: 'a').hasValues, isFalse);
      expect(const PdfMarkupFilter(query: 'a').isEmpty, isFalse);
      expect(const PdfMarkupFilter(pages: {1}).hasValues, isTrue);
    });
  });

  group('CSV', () {
    String text(List<int> bytes) => utf8.decode(bytes.sublist(3));

    test('starts with a byte-order mark, which can be left off', () {
      expect(pdfEncodeCsv([]), [0xEF, 0xBB, 0xBF]);
      expect(
          pdfEncodeCsv([
            ['é']
          ], bom: false),
          utf8.encode('é\r\n'));
    });

    test('quotes only what needs it', () {
      expect(
          text(pdfEncodeCsv([
            ['plain', 'a,b', 'say "hi"', 'two\nlines', ' padded', '']
          ])),
          'plain,"a,b","say ""hi""","two\nlines"," padded",\r\n');
    });

    test('keeps numbers, dates and flags typed', () {
      final time = DateTime(2026, 3, 4, 5, 6, 7);
      expect(
          text(pdfEncodeCsv([
            [1, 2.5, 26.45835, 100.0, -3.25, 0.1 + 0.2, double.nan, null],
            [time, true, false, 1e-9, -1e-9],
          ])),
          '1,2.5,26.45835,100,-3.25,0.3,,\r\n'
          '2026-03-04 05:06:07,TRUE,FALSE,0,0\r\n');
    });

    test('a UTC time is written in local time', () {
      final utc = DateTime.utc(2026, 3, 4, 5, 6, 7);
      expect(pdfCsvTimestamp(utc), pdfCsvTimestamp(utc.toLocal()));
    });

    test('text that would run as a formula is disarmed', () {
      for (final text in [
        '=1+1',
        '+61 400 000 000',
        '-1',
        '@SUM(A1)',
        '\t=1',
        '\r=1',
        '  =1',
        '＝1+1',
      ]) {
        expect(pdfCsvSafeText(text), startsWith("'"), reason: text);
      }
      for (final text in ['1 = 1', 'a-b', '', '5%', "'ok"]) {
        expect(pdfCsvSafeText(text), text);
      }
    });

    test('exports the given rows, order and columns', () {
      final rows = PdfMarkupSort(PdfMarkupColumn.measurement, ascending: false)
          .apply(const PdfMarkupFilter(authors: {'Site team'}).apply(markups));
      final csv = parseCsv(text(pdfMarkupsCsv(rows,
          columns: [
            PdfMarkupColumn.page,
            PdfMarkupColumn.pageLabel,
            PdfMarkupColumn.measurement,
          ],
          labels: PdfPageLabels.of(document))));
      expect(csv.first, ['page', 'pageLabel', 'measurement', 'Value', 'Unit']);
      expect(csv, hasLength(rows.length + 1));
      expect(csv[1], ['2', 'A-102', '74.67 m²', '74.67139', 'm²']);
      expect(csv.last, ['2', 'A-102', 'TYP.', '', '']);
    });

    test('every column of a full export survives a strict reader', () {
      final csv = parseCsv(
          text(pdfMarkupsCsv(markups, columns: PdfMarkupColumn.values)));
      expect(csv, hasLength(markups.length + 1));
      expect(csv.map((row) => row.length).toSet(), {15});
      final comment = csv.first.indexOf('comment');
      expect(csv[1][comment], markups.first.comment);
      expect(csv.map((row) => row[comment]),
          contains('\'=HYPERLINK("https://example.com","click me")'));
      expect(csv.map((row) => row[comment]), contains('נא לאשר את רוחב הדלת'));
      expect(csv.map((row) => row[csv.first.indexOf('color')]),
          contains('#D32F2F'));
      expect(
          csv.map((row) => row[csv.first.indexOf('locked')]), contains('TRUE'));
    });

    test('no rows still gives the headings', () {
      expect(text(pdfMarkupsCsv(const [], columns: [PdfMarkupColumn.type])),
          'type\r\n');
    });
  });
}
