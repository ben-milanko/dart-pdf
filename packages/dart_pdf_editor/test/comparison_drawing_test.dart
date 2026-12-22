// Comparing two revisions of a drawing: what is found, where, and what is not.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:dart_pdf_editor/src/comparison/change_clusters.dart';
import 'package:dart_pdf_editor/src/comparison/page_identity.dart';
import 'package:dart_pdf_editor/src/design/viewer_tokens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_document/pdf_document.dart' show PdfPage;
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';

import 'render_smoke_test.dart' show loadSystemFonts;

const _added = PdfDiffChangeKind.inserted;
const _removed = PdfDiffChangeKind.deleted;

PdfDocument _drawing(
  DrawingRevision revision, {
  double width = 1191,
  double height = 842,
  double scale = 1,
  double dx = 0,
  double dy = 0,
  int rotate = 0,
  bool text = true,
  int sheets = 1,
  Set<int> revisedSheets = const {0},
  int? insertedAt,
}) =>
    PdfDocument.open(buildDrawingRevision(revision,
        width: width,
        height: height,
        scale: scale,
        dx: dx,
        dy: dy,
        rotate: rotate,
        text: text,
        sheets: sheets,
        revisedSheets: revisedSheets,
        insertedAt: insertedAt));

void main() {
  setUpAll(loadSystemFonts);

  group('PdfComparisonController with drawings', () {
    test('lists removed, added and moved work and the changed note', () async {
      final c = PdfComparisonController(
          before: _drawing(DrawingRevision.a),
          after: _drawing(DrawingRevision.b));
      addTearDown(c.dispose);
      await c.buildPaced();
      expect(c.isComplete, isTrue);
      expect(c.failedPairs, isEmpty);
      expect(c.changes.length, inInclusiveRange(6, 12),
          reason: 'a dozen edits are not hundreds of stops: '
              '${c.changes.map((e) => '${e.kind.name} ${e.label}')}');
      expect(
          c.changes.where((e) => e.label.contains('LIFT')).single.kind, _added);
      final store = c.changes.where((e) => e.label == 'STORE').single;
      expect(store.kind, _removed);
      expect(store.beforeBounds!.right - store.beforeBounds!.left,
          greaterThan(100),
          reason: 'the room and its name are one stop');
      expect(c.changes.map((e) => e.label),
          contains('B Store removed, lift added, wall moved'),
          reason: 'a row of the revision table is one stop');
      expect(c.changes.where((e) => e.label.contains('steel stud')).single.kind,
          PdfDiffChangeKind.replaced);
      // the moved wall: linework with no words, gone here and new there
      final lines = c.changes.where((e) => e.label.isEmpty);
      expect(lines.map((e) => e.kind), containsAll([_added, _removed]));
    });

    test('sees linework on a sheet that has no text at all', () async {
      final c = PdfComparisonController(
          before: _drawing(DrawingRevision.a, text: false),
          after: _drawing(DrawingRevision.b, text: false));
      addTearDown(c.dispose);
      await c.buildPaced();
      expect(c.changes.length, greaterThanOrEqualTo(3));
      expect(c.changes.map((e) => e.kind), containsAll([_added, _removed]));
    });

    test('the text pass alone reports no linework', () {
      final c = PdfComparisonController(
          before: _drawing(DrawingRevision.a, text: false),
          after: _drawing(DrawingRevision.b, text: false));
      addTearDown(c.dispose);
      c.build();
      expect(c.changes, isEmpty);
    });

    test('a replot of the same drawing has no changes', () async {
      final c = PdfComparisonController(
          before: _drawing(DrawingRevision.a),
          after: _drawing(DrawingRevision.a, scale: .985, dx: 9.3, dy: 5.4));
      addTearDown(c.dispose);
      await c.buildPaced();
      expect(c.alignmentOf(0).scale, closeTo(.985, .0005));
      expect(c.changes.map((e) => '${e.kind.name} ${e.label}'), isEmpty);
    });

    test('a shifted, scaled revision gives places right on both sheets',
        () async {
      final before = _drawing(DrawingRevision.a);
      final straight = PdfComparisonController(
          before: before, after: _drawing(DrawingRevision.b));
      final replotted = PdfComparisonController(
          before: before,
          after: _drawing(DrawingRevision.b, scale: .97, dx: 12, dy: 8));
      addTearDown(straight.dispose);
      addTearDown(replotted.dispose);
      await straight.buildPaced();
      await replotted.buildPaced();
      PdfDiffChange lift(PdfComparisonController c) =>
          c.changes.firstWhere((e) => e.label.contains('LIFT'));
      final a = lift(straight), b = lift(replotted);
      expect(b.beforeBounds!.left, closeTo(a.beforeBounds!.left, 2));
      expect(b.beforeBounds!.top, closeTo(a.beforeBounds!.top, 2));
      expect(b.afterBounds!.left, closeTo(a.afterBounds!.left * .97 + 12, 2));
      expect(b.afterBounds!.top, closeTo(a.afterBounds!.top * .97 + 8, 2));
      expect((replotted.changes.length - straight.changes.length).abs(),
          lessThanOrEqualTo(1));
    });

    for (final rotate in [90, 180, 270]) {
      test('a sheet stored turned by $rotate still lines up', () async {
        final c = PdfComparisonController(
            before: _drawing(DrawingRevision.a),
            after: _drawing(DrawingRevision.b, rotate: rotate));
        addTearDown(c.dispose);
        await c.buildPaced();
        expect(_shift(c.alignmentOf(0)), lessThan(.5));
        expect(c.changes.length, inInclusiveRange(6, 12));
        final lift = c.changes.firstWhere((e) => e.label.contains('LIFT'));
        final view = _geometry(c.after.page(0)).toViewRect(lift.afterBounds!);
        final straight =
            _geometry(c.before.page(0)).toViewRect(lift.beforeBounds!);
        expect((view.center - straight.center).distance, lessThan(2));
      });
    }

    test('an A3 sheet lines up with the same sheet printed on A4', () async {
      final c = PdfComparisonController(
          before: _drawing(DrawingRevision.a),
          after: _drawing(DrawingRevision.b, width: 842, height: 595.3));
      addTearDown(c.dispose);
      await c.buildPaced();
      expect(c.alignmentOf(0).scale, closeTo(.707, .003));
      expect(c.changes.where((e) => e.label.contains('LIFT')), hasLength(1));
      expect(c.changes.length, lessThan(16));
    });

    test('a sheet put in the middle does not shift the ones after it',
        () async {
      final c = PdfComparisonController(
          before: _drawing(DrawingRevision.a, sheets: 4),
          after: _drawing(DrawingRevision.b,
              sheets: 4, revisedSheets: {2}, insertedAt: 1));
      addTearDown(c.dispose);
      await c.buildPaced();
      expect([for (final p in c.pairs) (p.beforeIndex, p.afterIndex)],
          [(0, 0), (null, 1), (1, 2), (2, 3), (3, 4)]);
      expect(c.changes.map((e) => e.displayPage).toSet(), {1, 3});
      expect(
          c.changes
              .where((e) => e.kind == PdfDiffChangeKind.pageInserted)
              .single
              .afterPage,
          1);
    });

    test('a picture asked for early is made again once pages are paired',
        () async {
      final c = PdfComparisonController(
          before: _drawing(DrawingRevision.a, sheets: 2),
          after: _drawing(DrawingRevision.b,
              sheets: 2, revisedSheets: {}, insertedAt: 1));
      addTearDown(c.dispose);
      // the added sheet, so far against the old second sheet
      final early = await c.pixelDiff(1);
      final revision = c.alignmentRevision(1);
      await c.buildPaced();
      expect(c.pairs[1].kind, PdfPagePairKind.inserted);
      expect(c.alignmentRevision(1), greaterThan(revision));
      final late = await c.pixelDiff(1);
      expect(early.pixels.changes, contains(PdfPixelChange.deleted.index));
      expect(
          late.pixels.changes, isNot(contains(PdfPixelChange.deleted.index)));
    });

    test('the page being read is compared first', () async {
      final c = PdfComparisonController(
          before: _drawing(DrawingRevision.a, sheets: 5),
          after:
              _drawing(DrawingRevision.b, sheets: 5, revisedSheets: {0, 3, 4}));
      addTearDown(c.dispose);
      c.readingPage = () => 3;
      final order = <int>[];
      c.addListener(() {
        for (var i = 0; i < c.pairs.length; i++) {
          if (c.isCompared(i) && !order.contains(i)) order.add(i);
        }
      });
      await c.buildPaced();
      final slow = order.where({0, 3, 4}.contains).toList();
      expect(slow.first, 3);
      expect(c.isComplete, isTrue);
    });

    test('leaving part way stops the work', () async {
      final c = PdfComparisonController(
          before: _drawing(DrawingRevision.a, sheets: 6),
          after: _drawing(DrawingRevision.b,
              sheets: 6, revisedSheets: {0, 1, 2, 3, 4, 5}));
      final running = c.buildPaced();
      await Future<void>.delayed(const Duration(milliseconds: 60));
      c.dispose();
      await running.timeout(const Duration(seconds: 5));
      expect(c.isComplete, isFalse);
    });

    test('lining up again by hand compares that page again', () async {
      final c = PdfComparisonController(
          before: _drawing(DrawingRevision.a),
          after: _drawing(DrawingRevision.b));
      addTearDown(c.dispose);
      await c.buildPaced();
      final good = c.changes.length;
      final revision = c.alignmentRevision(0);

      c.setAlignment(0, const PdfPageAlignment.raw(1, 0, 6, 6));
      expect(c.isAlignedByHand(0), isTrue);
      expect(c.isComplete, isFalse);
      expect(c.alignmentRevision(0), greaterThan(revision));
      await _done(c);
      // six points out, everything on the sheet differs
      expect(
          c.changes.fold<double>(
              0,
              (sum, e) =>
                  sum +
                  (e.afterBounds == null
                      ? 0
                      : (e.afterBounds!.right - e.afterBounds!.left) *
                          (e.afterBounds!.top - e.afterBounds!.bottom))),
          greaterThan(1191 * 842 / 3));

      c.autoAlign(0);
      expect(c.isAlignedByHand(0), isFalse);
      await _done(c);
      expect(c.changes, hasLength(good));
    });

    test('two picked points line the sheets up', () async {
      final after = _drawing(DrawingRevision.b, scale: .9, dx: 30, dy: 20);
      final c = PdfComparisonController(
          before: _drawing(DrawingRevision.a), after: after);
      addTearDown(c.dispose);
      // the corners of the border, picked a point or so out
      final found = await c.alignmentFromPoints(0,
          before1: (28.3, 28.3),
          after1: (28.3 * .9 + 31, 28.3 * .9 + 19),
          before2: (1162, 813),
          after2: (1162 * .9 + 29.2, 813 * .9 + 21));
      expect(found!.scale, closeTo(.9, .001));
      expect(
          await c.alignmentFromPoints(0,
              before1: (10, 10),
              after1: (10, 10),
              before2: (10, 11),
              after2: (300, 300)),
          isNull);
    });

    test('hiding a kind takes it out of the stops', () async {
      final c = PdfComparisonController(
          before: _drawing(DrawingRevision.a),
          after: _drawing(DrawingRevision.b));
      addTearDown(c.dispose);
      await c.buildPaced();
      c.setKindShown(_removed, false);
      expect(c.shownChanges, isNotEmpty);
      for (var i = 0; i < c.shownChanges.length * 2; i++) {
        c.nextChange();
        expect(c.changes[c.currentChange].kind, isNot(_removed));
      }
      for (final kind in PdfDiffChangeKind.values) {
        c.setKindShown(kind, false);
      }
      c.nextChange();
      expect(c.shownChanges, isEmpty);
    });

    test('the change being read stays current as more pages arrive', () async {
      final c = PdfComparisonController(
          before: _drawing(DrawingRevision.a, sheets: 3),
          after:
              _drawing(DrawingRevision.b, sheets: 3, revisedSheets: {0, 1, 2}));
      addTearDown(c.dispose);
      c.readingPage = () => 2;
      final done = c.buildPaced();
      while (!c.isCompared(2)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      c.goToChange(c.changes.lastIndexWhere((e) => e.displayPage == 2));
      final reading = c.changes[c.currentChange].afterBounds;
      await done;
      expect(c.changes[c.currentChange].afterBounds, reading);
      expect(c.changes[c.currentChange].displayPage, 2);
    });
  });

  group('false changes', () {
    test('an edge that lands between pixels is not a change', () async {
      // the same drawing a fraction of a pixel over, compared as it lies
      final diff = await PdfPageComparison.comparePages(
        _drawing(DrawingRevision.a).page(0),
        _drawing(DrawingRevision.a, dx: .3, dy: .2).page(0),
        edgeTolerance: 1,
      );
      expect(diff.pixels.differenceFraction, lessThan(.0005));
      final strict = await PdfPageComparison.comparePages(
        _drawing(DrawingRevision.a).page(0),
        _drawing(DrawingRevision.a, dx: .3, dy: .2).page(0),
      );
      expect(strict.pixels.differingPixels,
          greaterThan(diff.pixels.differingPixels * 10));
    });

    test('byte-identical pages are known without drawing them', () {
      final a = _drawing(DrawingRevision.a, sheets: 2),
          b = _drawing(DrawingRevision.b, sheets: 2);
      expect(pdfPagesAreIdentical(a.page(1), b.page(1)), isTrue);
      expect(pdfPagesAreIdentical(a.page(0), b.page(0)), isFalse);
    });
  });

  group('PdfChangeClusters', () {
    PdfPixelDiff diffOf(int w, int h, Map<ui.Rect, int> marks) {
      final mask = Uint8List(w * h);
      marks.forEach((r, kind) {
        for (var y = r.top.toInt(); y < r.bottom; y++) {
          mask.fillRange(y * w + r.left.toInt(), y * w + r.right.toInt(), kind);
        }
      });
      return PdfPixelDiff(
          width: w,
          height: h,
          differingPixels: mask.where((v) => v != 0).length,
          totalPixels: w * h,
          diffMap: Uint8List(w * h * 4),
          changedMask: mask);
    }

    test('joins what is near and keeps what is far apart', () {
      final found = PdfChangeClusters.of(
          diffOf(800, 600, {
            const ui.Rect.fromLTWH(100, 100, 40, 3): 1,
            const ui.Rect.fromLTWH(100, 112, 40, 3): 1,
            const ui.Rect.fromLTWH(600, 400, 30, 30): 2,
          }),
          cell: 12);
      expect(found.clusters, hasLength(2));
      expect(found.clusters.first.inserted, 240);
      expect(found.clusters.first.deleted, 0);
      expect(found.clusters.last.deleted, 900);
    });

    test('hundreds of specks become a list a person can step through', () {
      final random = math.Random(4);
      final found = PdfChangeClusters.of(
          diffOf(3000, 2000, {
            for (var i = 0; i < 900; i++)
              ui.Rect.fromLTWH(random.nextInt(2990).toDouble(),
                  random.nextInt(1990).toDouble(), 5, 5): 1 + i % 3,
          }),
          cell: 12);
      expect(found.clusters.length, inInclusiveRange(1, 60));
    });

    test('a sheet with no changes has no clusters', () {
      expect(PdfChangeClusters.of(diffOf(100, 100, {}), cell: 12).clusters,
          isEmpty);
    });
  });

  group('colours', () {
    test('added, removed and changed stay apart without red and green', () {
      // Viénot, Brettel and Mollon's reductions, in linear light.
      const views = <String, List<double>>{
        'deuteranopia': [
          .29275,
          .70725,
          0,
          .29275,
          .70725,
          0,
          -.02234,
          .02234,
          1
        ],
        'protanopia': [
          .11238,
          .88762,
          0,
          .11238,
          .88762,
          0,
          .00401,
          -.00401,
          1
        ],
      };
      double linear(double v) => v <= .04045
          ? v / 12.92
          : math.pow((v + .055) / 1.055, 2.4).toDouble();
      List<double> seen(ui.Color c, List<double> m) {
        final v = [linear(c.r), linear(c.g), linear(c.b)];
        return [
          for (var i = 0; i < 9; i += 3)
            math
                .pow(
                    (m[i] * v[0] + m[i + 1] * v[1] + m[i + 2] * v[2])
                        .clamp(0, 1),
                    1 / 2.4)
                .toDouble()
        ];
      }

      const colors = [
        PdfViewerDefaults.diffInserted,
        PdfViewerDefaults.diffDeleted,
        PdfViewerDefaults.diffReplaced,
      ];
      views.forEach((name, m) {
        for (var i = 0; i < 3; i++) {
          for (var j = i + 1; j < 3; j++) {
            final a = seen(colors[i], m), b = seen(colors[j], m);
            final apart = math.sqrt([
              for (var k = 0; k < 3; k++) math.pow(a[k] - b[k], 2)
            ].fold<double>(0, (s, v) => s + v));
            expect(apart, greaterThan(.15), reason: '$name $i-$j');
          }
        }
      });
    });

    test('one picture serves every colour and every legend switch', () async {
      final rgba = Uint8List.fromList([
        ...[255, 255, 255, 255], // paper in both
        ...[255, 255, 255, 255], // added
        ...[0, 0, 0, 255], // removed
        ...[0, 0, 0, 255], // unchanged black
      ]);
      final after = Uint8List.fromList(rgba)
        ..setAll(4, [0, 0, 0])
        ..setAll(8, [255, 255, 255]);
      final diff = PdfPageComparison.comparePixels(rgba, after,
          width: 4, height: 1, style: PdfDiffStyle.layers);
      final layers = await diff.toLayerImage();
      addTearDown(layers.dispose);

      Future<List<int>> painted(PdfDiffLayers filter, int x) async {
        final recorder = ui.PictureRecorder();
        ui.Canvas(recorder).drawImage(layers, ui.Offset.zero,
            ui.Paint()..colorFilter = filter.colorFilter);
        final image = await recorder.endRecording().toImage(4, 1);
        final data = await image.toByteData();
        image.dispose();
        return [for (var i = 0; i < 4; i++) data!.getUint8(x * 4 + i)];
      }

      const blue = ui.Color(0xFF1565C0), red = ui.Color(0xFFE53935);
      PdfDiffLayers of({bool added = true, bool unchanged = true}) =>
          PdfDiffLayers(
              inserted: blue,
              deleted: red,
              replaced: const ui.Color(0xFFF57C00),
              showInserted: added,
              showUnchanged: unchanged);
      Matcher near(int r, int g, int b) => predicate<List<int>>(
          (p) =>
              (p[0] - r).abs() < 4 &&
              (p[1] - g).abs() < 4 &&
              (p[2] - b).abs() < 4 &&
              p[3] == 255,
          'about $r,$g,$b');
      expect(await painted(of(), 0), near(255, 255, 255));
      expect(await painted(of(), 1), near(0x15, 0x65, 0xC0));
      expect(await painted(of(), 2), near(0xE5, 0x39, 0x35));
      const grey = PdfDiffLayers.unchangedGrey;
      expect(await painted(of(), 3), near(grey, grey, grey));
      expect(await painted(of(added: false), 1), near(255, 255, 255));
      expect(await painted(of(unchanged: false), 3), near(255, 255, 255));
    });
  });
}

/// Waits for a comparison that is already under way.
Future<void> _done(PdfComparisonController c) async {
  while (!c.isComplete) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

PdfPageGeometry _geometry(PdfPage page) => PdfPageGeometry(
    cropBox: page.cropBox,
    rotation: page.rotation,
    viewSize: PdfPageRenderer.pageSize(page));

/// How far an alignment moves the sheet's corners, at most.
double _shift(PdfPageAlignment t) {
  var most = 0.0;
  for (final p in const [ui.Offset.zero, ui.Offset(1191, 842)]) {
    most = math.max(most, (t.apply(p) - p).distance);
  }
  return most;
}
