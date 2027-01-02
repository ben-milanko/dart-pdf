import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  for (final reader in [true, false]) {
    testWidgets(
        'closing the first panel keeps the ${reader ? "bookmarks" : "host panel"} state',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 800);
      addTearDown(tester.view.reset);
      final prefs = PdfEditingPreferences();
      addTearDown(prefs.dispose);
      await prefs.ready;
      prefs
        ..showThumbnailSidebar = reader
        ..showBookmarkSidebar = reader;
      final first = ValueNotifier(true);
      final second = ValueNotifier(true);
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      PdfEditorPanel panel(String id, ValueNotifier<bool> open) =>
          PdfEditorPanel(
              id: id,
              label: id,
              open: open,
              icon: Icons.notes,
              builder: (_, __) => StatefulBuilder(
                  key: ValueKey(id), builder: (_, __) => const SizedBox()));
      final bytes = buildMultiPagePdf(3);
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: reader
                  ? PdfReader(bytes: bytes, preferences: prefs)
                  : PdfEditorView(
                      bytes: bytes,
                      preferences: prefs,
                      extraPanels: [
                          panel('first', first),
                          panel('second', second)
                        ]))));
      await tester.pumpAndSettle();
      final removed = reader
          ? find.byType(PdfThumbnailSidebar)
          : find.byKey(const ValueKey('first'));
      final kept = reader
          ? find.byType(PdfBookmarkSidebar)
          : find.byKey(const ValueKey('second'));
      expect(removed, findsOneWidget);
      final state = tester.state(kept);
      if (reader) {
        prefs.showThumbnailSidebar = false;
      } else {
        first.value = false;
      }
      await tester.pumpAndSettle();
      expect(removed, findsNothing);
      expect(tester.state(kept), same(state));
    });
  }
  testWidgets('reader pages sheet scrolls the last thumbnail above navigation',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.padding =
        tester.view.viewPadding = const FakeViewPadding(bottom: 48);
    addTearDown(tester.view.reset);
    final prefs = PdfEditingPreferences();
    addTearDown(prefs.dispose);
    await prefs.ready;
    prefs.showThumbnailSidebar = true;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: PdfReader(bytes: buildMultiPagePdf(5), preferences: prefs))));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pdf-thumbnail-add-page')), findsNothing);
    final list = find
        .descendant(
            of: find.byKey(const ValueKey('pdf-thumbnail-list')),
            matching: find.byType(Scrollable))
        .first;
    final position = tester.state<ScrollableState>(list).position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(
        tester
            .getBottomLeft(
                find.byKey(const ValueKey('pdf-thumbnail-tile-chip-4')))
            .dy,
        lessThanOrEqualTo(796));
  });
  testWidgets('the grid intercepts taps below its footer', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.padding =
        tester.view.viewPadding = const FakeViewPadding(bottom: 48);
    addTearDown(tester.view.reset);
    final editing = PdfEditingController(buildMultiPagePdf(3));
    final viewer = PdfViewerController();
    addTearDown(editing.dispose);
    addTearDown(viewer.dispose);
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Stack(fit: StackFit.expand, children: [
      Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (_) => taps++,
          child: PdfViewer(document: editing.document, controller: viewer)),
      PdfThumbnailView(controller: editing, viewerController: viewer)
    ]))));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(195, 820));
    await tester.pumpAndSettle();
    expect(taps, 0);
  });
}
