// Zooming out and back in to a view whose tiles are all cached must show them
// at once instead of rasterizing the view again - and never when the page
// changed in between.
import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';

void main() {
  late PdfTileStore store;
  late PdfDocument doc;

  setUp(() {
    store = PdfTileStore(tilePixels: 256, registerForMemoryPressure: false);
    doc = PdfDocument.open(buildClassicPdf());
    final tiles = PdfPageView.tileStoreDetail;
    final direct = PdfPageView.directPicturePresentation;
    PdfPageView.tileStoreDetail = true;
    PdfPageView.directPicturePresentation = false;
    PdfPageView.debugTileStoreOverride = store;
    PdfPageView.debugTileViewReuses = 0;
    addTearDown(() {
      PdfPageView.tileStoreDetail = tiles;
      PdfPageView.directPicturePresentation = direct;
      PdfPageView.debugTileStoreOverride = null;
      PdfPageView.reuseTilesAfterZoom = true;
      store.dispose();
    });
  });

  const detail = ValueKey('pdf-page-detail-image');
  const layer = ValueKey('pdf-page-tile-layer');

  Widget page(double scale, int generation, {int contentStamp = 0}) => Center(
        child: SizedBox(
          width: 400,
          child: PdfPageView(
            page: doc.page(0),
            baseRasterScale: 1,
            scale: scale,
            settleGeneration: generation,
            contentStamp: contentStamp,
          ),
        ),
      );

  Future<void> settle(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 300; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      if (done()) return;
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)));
    }
    fail('the page did not settle');
  }

  Future<void> idle(WidgetTester tester) async {
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)));
    }
  }

  Future<void> visitAndZoomOut(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(page(1, 0));
    await idle(tester);
    await tester.pumpWidget(page(3, 1));
    await settle(tester, () => find.byKey(detail).evaluate().isNotEmpty);
    await settle(tester, () => find.byKey(layer).evaluate().isNotEmpty);
    await idle(tester);
    expect(store.tileCount, greaterThan(0));
    expect(PdfPageView.debugTileViewReuses, 0);
    await tester.pumpWidget(page(1, 2));
    await idle(tester);
    expect(find.byKey(detail), findsNothing);
  }

  testWidgets('returning to a finished view shows its tiles', (tester) async {
    await visitAndZoomOut(tester);
    final tiles = store.tileCount;
    expect(tiles, greaterThan(0), reason: 'only the zoom changed');

    await tester.pumpWidget(page(3, 3));
    await settle(tester, () => PdfPageView.debugTileViewReuses == 1);
    await idle(tester);
    expect(find.byKey(layer), findsOneWidget);
    expect(find.byKey(detail), findsNothing);
    expect(store.tileCount, tiles);
  });

  testWidgets('a zoom that lands elsewhere still rasterizes the view',
      (tester) async {
    await visitAndZoomOut(tester);
    await tester.pumpWidget(page(5, 3));
    await settle(tester, () => find.byKey(detail).evaluate().isNotEmpty);
    expect(PdfPageView.debugTileViewReuses, 0);
  });

  testWidgets('an edited page is not shown from its old tiles', (tester) async {
    await visitAndZoomOut(tester);
    await tester.pumpWidget(page(3, 3, contentStamp: 1));
    await settle(tester, () => find.byKey(detail).evaluate().isNotEmpty);
    expect(PdfPageView.debugTileViewReuses, 0);
  });

  testWidgets('the switch restores rasterizing every time', (tester) async {
    PdfPageView.reuseTilesAfterZoom = false;
    await visitAndZoomOut(tester);
    await tester.pumpWidget(page(3, 3));
    await settle(tester, () => find.byKey(detail).evaluate().isNotEmpty);
    expect(PdfPageView.debugTileViewReuses, 0);
  });
}
