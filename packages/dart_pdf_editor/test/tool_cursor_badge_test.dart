import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final badge = find.byKey(const ValueKey('pdf-tool-cursor-badge'));

  void expectBadge(IconData icon) {
    expect(badge, findsOneWidget);
    expect(find.descendant(of: badge, matching: find.byIcon(icon)),
        findsOneWidget);
  }

  Future<(PdfEditingController, PdfViewerController)> editor(
      WidgetTester tester,
      {ThemeData? theme}) async {
    final editing = PdfEditingController(buildMultiPagePdf(1));
    final viewer = PdfViewerController();
    addTearDown(editing.dispose);
    addTearDown(viewer.dispose);
    await tester.pumpWidget(MaterialApp(
      theme: theme,
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 540,
            height: 420,
            child: PdfViewer(
              initialFit: PdfViewerFit.width,
              document: editing.document,
              controller: viewer,
              editing: editing,
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    return (editing, viewer);
  }

  Future<TestGesture> hover(WidgetTester tester, Offset at) async {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(1, 1));
    addTearDown(mouse.removePointer);
    await mouse.moveTo(at);
    await tester.pump();
    return mouse;
  }

  testWidgets('armed tool badges follow the mouse and change in place',
      (tester) async {
    final (editing, _) = await editor(tester);
    editing.tool = PdfEditTool.rectangle;
    await tester.pump();
    final center = tester.getCenter(find.byType(PdfViewer));
    final mouse = await hover(tester, center);
    expectBadge(Icons.rectangle_outlined);
    expect(tester.getRect(badge).topLeft, center + const Offset(8, 8));
    expect(tester.getSize(badge), const Size.square(12));

    final next = center + const Offset(40, -25);
    await mouse.moveTo(next);
    await tester.pump();
    expect(tester.getRect(badge).topLeft, next + const Offset(8, 8));

    // Change the actual tool without moving the mouse, including text markup.
    editing.tool = PdfEditTool.ink;
    await tester.pump();
    expectBadge(Icons.draw);
    editing.markupTool = PdfMarkupKind.underline;
    await tester.pump();
    expectBadge(Icons.format_underlined);
    editing.tool = PdfEditTool.select;
    await tester.pump();
    expectBadge(Icons.near_me);

    await mouse.moveTo(const Offset(1, 1));
    await tester.pump();
    expect(badge, findsNothing);
  });

  testWidgets('modifier badges appear and restore the armed tool immediately',
      (tester) async {
    final (editing, _) = await editor(tester);
    final center = tester.getCenter(find.byType(PdfViewer));
    await hover(tester, center);
    expect(badge, findsNothing);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expectBadge(Icons.near_me);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(badge, findsNothing);

    editing.tool = PdfEditTool.line;
    await tester.pump();
    expectBadge(Icons.horizontal_rule);
    // Shift constrains a drawing tool, it does not enter selection.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expectBadge(Icons.horizontal_rule);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expectBadge(Icons.zoom_in);
    expect(editing.tool, PdfEditTool.line);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expectBadge(Icons.horizontal_rule);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();

    // macOS Command is the existing equivalent of Ctrl+wheel zoom.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.pump();
    expectBadge(Icons.zoom_in);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pump();
    expectBadge(Icons.horizontal_rule);
    expect(tester.takeException(), isNull);
  });

  testWidgets('badge remains screen sized and flips inside viewport edges',
      (tester) async {
    final (editing, viewer) = await editor(tester);
    editing.tool = PdfEditTool.rectangle;
    await tester.pump();
    final viewport = tester.getRect(find.byType(PdfViewer));
    final center = viewport.center;
    final mouse = await hover(tester, center);
    expectBadge(Icons.rectangle_outlined);
    viewer.setZoom(2);
    await tester.pumpAndSettle();
    expect(tester.getSize(badge), const Size.square(12));
    expect(tester.getRect(badge).topLeft, center + const Offset(8, 8));

    // Stay clear of the actual scrollbar gutter while testing both edges.
    final edge = viewport.bottomRight - const Offset(16, 16);
    await mouse.moveTo(edge);
    await tester.pump();
    final rect = tester.getRect(badge);
    expect(rect.bottomRight.dx, lessThan(edge.dx));
    expect(rect.bottomRight.dy, lessThan(edge.dy));
    expect(viewport.contains(rect.topLeft), isTrue);
    expect(viewport.contains(rect.bottomRight), isTrue);
  });

  testWidgets('decorative badge never intercepts drawing and touch hides it',
      (tester) async {
    final (editing, _) = await editor(tester);
    editing.tool = PdfEditTool.rectangle;
    await tester.pump();
    final center = tester.getCenter(find.byType(PdfViewer));
    final mouse = await hover(tester, center);
    expectBadge(Icons.rectangle_outlined);
    final before = editing.document.pages.first.annotations.length;
    await mouse.down(center);
    await tester.pump();
    // The mouse path crosses the old badge position while placing a shape.
    await mouse.moveTo(center + const Offset(40, 45));
    await tester.pump();
    await mouse.up();
    await tester.pumpAndSettle();
    expect(editing.document.pages.first.annotations.length, before + 1);

    // Touch uses its existing tool/gesture affordance, not a floating mouse
    // badge. A lift must not leave a fake hover in the document.
    await tester.tapAt(center, kind: PointerDeviceKind.touch);
    await tester.pumpAndSettle();
    expect(badge, findsNothing);
  });

  for (final cancel in [false, true]) {
    final action = cancel ? 'cancelled' : 'released';
    testWidgets('a mouse drag can be $action after the viewer is disposed',
        (tester) async {
      final (editing, _) = await editor(tester);
      editing.tool = PdfEditTool.snapshot;
      await tester.pump();
      final center = tester.getCenter(find.byType(PdfViewer));
      final mouse =
          await tester.startGesture(center, kind: PointerDeviceKind.mouse);
      await mouse.moveBy(const Offset(20, 20));
      await tester.pump();
      expect(badge, findsOneWidget);

      // Flutter retains the pointer-down hit-test path until the gesture
      // ends, even when closing the document has disposed its viewer.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      expect(badge, findsNothing);
      if (cancel) {
        await mouse.cancel();
      } else {
        await mouse.up();
      }
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('hover moves do not rebuild the viewer or its page widgets',
      (tester) async {
    final (editing, _) = await editor(tester);
    editing.tool = PdfEditTool.rectangle;
    await tester.pump();
    final center = tester.getCenter(find.byType(PdfViewer));
    final mouse = await hover(tester, center);
    expectBadge(Icons.rectangle_outlined);
    var rebuilds = 0;
    debugOnRebuildDirtyWidget = (element, _) {
      if (element.widget is PdfViewer || element.widget is PdfPageView) {
        rebuilds++;
      }
    };
    try {
      for (var i = 1; i <= 5; i++) {
        await mouse.moveTo(center + Offset(i * 3, i * 2));
        await tester.pump();
      }
      expectBadge(Icons.rectangle_outlined);
      expect(rebuilds, 0);
    } finally {
      debugOnRebuildDirtyWidget = null;
    }
  });

  for (final brightness in Brightness.values) {
    testWidgets('cursor glyph has no floating tile in $brightness mode',
        (tester) async {
      final theme = ThemeData(
          colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF0E817A),
        brightness: brightness,
      ));
      final (editing, _) = await editor(tester, theme: theme);
      editing.tool = PdfEditTool.rectangle;
      await tester.pump();
      await hover(tester, tester.getCenter(find.byType(PdfViewer)));
      expectBadge(Icons.rectangle_outlined);
      expect(tester.widget<SizedBox>(badge).width, 12);
      expect(tester.widget<SizedBox>(badge).height, 12);
      expect(find.descendant(of: badge, matching: find.byType(DecoratedBox)),
          findsNothing);
      expect(
          tester
              .widget<PdfIcon>(find.descendant(
                of: badge,
                matching: find.byIcon(Icons.rectangle_outlined),
              ))
              .size,
          12);
      expect(
          Theme.of(tester.element(badge)).colorScheme.brightness, brightness);
    });
  }

  testWidgets('window inactivity clears a stationary badge', (tester) async {
    final (editing, _) = await editor(tester);
    editing.tool = PdfEditTool.select;
    await tester.pump();
    final center = tester.getCenter(find.byType(PdfViewer));
    await hover(tester, center);
    expectBadge(Icons.near_me);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expectBadge(Icons.zoom_in);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(badge, findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(badge, findsNothing);
  });
}
