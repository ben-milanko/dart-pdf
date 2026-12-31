import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<void> pumpViewer(WidgetTester tester,
      {ThemeData? theme, Color? backgroundColor}) async {
    await tester.pumpWidget(MaterialApp(
      theme: theme,
      home: Scaffold(
        body: PdfViewer(
          document: PdfDocument.open(buildMultiPagePdf(1)),
          backgroundColor: backgroundColor,
        ),
      ),
    ));
    await tester.pump();
  }

  Iterable<Color> canvasColors(WidgetTester tester) => tester
      .widgetList<ColoredBox>(find.descendant(
          of: find.byType(PdfViewer), matching: find.byType(ColoredBox)))
      .map((box) => box.color);

  testWidgets('a light theme keeps the desktop-viewer slate canvas',
      (tester) async {
    await pumpViewer(tester);
    expect(canvasColors(tester), contains(const Color(0xFF404347)));
  });

  testWidgets('a dark theme deepens the canvas', (tester) async {
    await pumpViewer(tester, theme: ThemeData(brightness: Brightness.dark));
    expect(canvasColors(tester), contains(const Color(0xFF202124)));
    expect(canvasColors(tester), isNot(contains(const Color(0xFF404347))));
  });

  testWidgets('backgroundColor overrides the theme default', (tester) async {
    await pumpViewer(tester, backgroundColor: const Color(0xFF123456));
    expect(canvasColors(tester), contains(const Color(0xFF123456)));
    expect(canvasColors(tester), isNot(contains(const Color(0xFF404347))));
  });

  testWidgets('toolbar palette swatches keep a visible border in dark mode',
      (tester) async {
    final editing = PdfEditingController(buildMultiPagePdf(1));
    final viewer = PdfViewerController();
    addTearDown(editing.dispose);
    addTearDown(viewer.dispose);
    final theme =
        ThemeData(colorSchemeSeed: Colors.indigo, brightness: Brightness.dark);
    await tester.pumpWidget(MaterialApp(
      theme: theme,
      home: Scaffold(
        bottomNavigationBar: PdfEditingToolbar(
          controller: editing,
          viewerController: viewer,
        ),
      ),
    ));
    await tester.pump();
    // the palette swatches live in a group's contextual strip - open one
    await tester.tap(find.byKey(const ValueKey('pdf-group-shapes')));
    await tester.pump();

    // the unselected swatches outline with the scheme's outline color -
    // the old hardcoded black26 was invisible on a dark toolbar
    final borders = tester
        .widgetList<Container>(find.byType(Container))
        .map((c) => c.decoration)
        .whereType<BoxDecoration>()
        .where((d) => d.shape == BoxShape.circle && d.border != null)
        .map((d) => (d.border! as Border).top.color)
        .toSet();
    expect(borders, contains(theme.colorScheme.outline));
    expect(borders, isNot(contains(Colors.black26)));
  });

  test('the theme preference persists as a preference', () async {
    SharedPreferences.setMockInitialValues({});
    final a = PdfEditingPreferences();
    await a.ready;
    expect(a.themePreference, PdfThemePreference.system);
    a.themePreference = PdfThemePreference.dark;
    await pumpEventQueue();

    final b = PdfEditingPreferences();
    await b.ready;
    expect(b.themePreference, PdfThemePreference.dark);
  });

  test('a custom theme accent persists, resets and never changes tool color',
      () async {
    SharedPreferences.setMockInitialValues({});
    final a = PdfEditingPreferences();
    await a.ready;
    final toolColor = a.color;
    expect(a.themeAccent, isNull);
    a.themeAccent = const Color(0x8840A070);
    await pumpEventQueue();
    expect(a.themeAccent, const Color(0xFF40A070));
    expect(a.color, toolColor);

    final b = PdfEditingPreferences();
    await b.ready;
    expect(b.themeAccent, const Color(0xFF40A070));
    expect(b.color, toolColor);
    b.themeAccent = null;
    await pumpEventQueue();
    final c = PdfEditingPreferences();
    await c.ready;
    expect(c.themeAccent, isNull);
    a.dispose();
    b.dispose();
    c.dispose();
  });

  test('a theme saved by the ThemeMode-typed member reads back', () async {
    // Older builds wrote ThemeMode.name under this key; the new enum
    // shares the key and the value names.
    SharedPreferences.setMockInitialValues(
        {'dart_pdf_editor.editing.themeMode': 'light'});
    final prefs = PdfEditingPreferences();
    await prefs.ready;
    expect(prefs.themePreference, PdfThemePreference.light);
  });
}
