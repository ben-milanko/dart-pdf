import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';

import 'package:dart_pdf_editor_app/editor_screen.dart';

void main() {
  late PdfEditingPreferences prefs;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    prefs = PdfEditingPreferences();
  });

  tearDown(() => prefs.dispose());

  Future<void> openSettings(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(home: EditorScreen(prefs: prefs)));
    await tester.pump();

    await tester.tap(find.byTooltip('DartPDF menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
  }

  testWidgets('leaving phone settings preserves the edited document and tool',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
        home: EditorScreen(
      prefs: prefs,
      initialDocument: (bytes: buildClassicPdf(), title: 'working.pdf'),
    )));
    await tester.pumpAndSettle();
    final editing = tester.widget<PdfViewer>(find.byType(PdfViewer)).editing!;
    editing.addBookmark('Unsaved work');
    editing.tool = PdfEditTool.rectangle;
    final revision = editing.bytes;
    await tester.tap(find.byTooltip('DartPDF menu'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Settings'));
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    final restored = tester.widget<PdfViewer>(find.byType(PdfViewer)).editing!;
    expect(restored, same(editing));
    expect(restored.bytes, orderedEquals(revision));
    expect(restored.tool, PdfEditTool.rectangle);
    expect(restored.canUndo, isTrue);
    expect(find.byKey(const ValueKey('pdf-tools-handle')), findsOneWidget);
  });

  testWidgets('language picker writes the chosen locale to prefs',
      (tester) async {
    await openSettings(tester);

    // Defaults to "System default" (null locale).
    expect(prefs.locale, isNull);
    expect(find.byKey(const ValueKey('settings-language')), findsOneWidget);

    await tester.ensureVisible(find.byKey(const ValueKey('settings-language')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-language')));
    await tester.pumpAndSettle();
    // The menu lists each language by its native name; pick Spanish.
    await tester.tap(find.text('Español').last);
    await tester.pumpAndSettle();

    expect(prefs.locale, const Locale('es'));
  });

  testWidgets('appearance color picks and resets the saved app accent',
      (tester) async {
    await openSettings(tester);
    final accent = find.byKey(const ValueKey('settings-theme-accent'));
    final pickerOk = find.byKey(const ValueKey('pdf-color-picker-ok'));
    expect(prefs.themeAccent, isNull);
    final toolColor = prefs.color;
    await tester.ensureVisible(accent);
    await tester.tap(accent);
    await tester.pumpAndSettle();
    final swatch =
        find.byKey(const ValueKey('pdf-color-swatch-palette-43A047'));
    await tester.ensureVisible(swatch);
    await tester.tap(swatch);
    await tester.pumpAndSettle();
    await tester.tap(pickerOk);
    await tester.pumpAndSettle();
    expect(prefs.themeAccent, const Color(0xFF43A047));
    expect(prefs.color, toolColor);

    final reset = find.byKey(const ValueKey('settings-theme-accent-reset'));
    await tester.ensureVisible(reset);
    await tester.tap(reset);
    await tester.pumpAndSettle();
    expect(prefs.themeAccent, isNull);
  });

  testWidgets('the floating switch restores each main toolbar edge',
      (tester) async {
    await openSettings(tester);
    final toggle = find.byKey(const ValueKey('settings-floating-toolbars'));
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    prefs.toolbarDock = PdfPanelDock.right;
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(prefs.toolbarDock, PdfPanelDock.bottom);
    prefs.toolbarDock = PdfPanelDock.left;
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(prefs.toolbarDock, PdfPanelDock.right);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(prefs.toolbarDock, PdfPanelDock.left);
  });

  testWidgets('settings switch the docked toolbars to tight packing and back',
      (tester) async {
    await openSettings(tester);
    final pack = find.byKey(const ValueKey('settings-pack-toolbars'));
    await tester.ensureVisible(pack);
    await tester.pumpAndSettle();
    // the current, in-order layout stays the default
    expect(prefs.toolbarPackTightly, isFalse);
    await tester.tap(pack);
    await tester.pumpAndSettle();
    expect(prefs.toolbarPackTightly, isTrue);
    await tester.tap(pack);
    await tester.pumpAndSettle();
    expect(prefs.toolbarPackTightly, isFalse);

    // floating toolbars have no rows to pack
    prefs.toolbarFloating = true;
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(pack).onChanged, isNull);

    // toolbar names are off by default and a switch away
    prefs.toolbarFloating = false;
    await tester.pumpAndSettle();
    final names = find.byKey(const ValueKey('settings-toolbar-names'));
    await tester.ensureVisible(names);
    await tester.pumpAndSettle();
    expect(prefs.toolbarShowNames, isFalse);
    await tester.tap(names);
    await tester.pumpAndSettle();
    expect(prefs.toolbarShowNames, isTrue);
  });

  testWidgets('settings move the main toolbar into the app header and back',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
        home: EditorScreen(
      prefs: prefs,
      initialDocument: (bytes: buildClassicPdf(), title: 'working.pdf'),
    )));
    await tester.pumpAndSettle();
    final tools = find.byKey(const ValueKey('pdf-header-tools'));
    expect(tools, findsNothing, reason: 'the current layout by default');

    await tester.tap(find.byTooltip('DartPDF menu'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    final toggle =
        find.byKey(const ValueKey('settings-main-toolbar-in-header'));
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(prefs.toolbarMainInHeader, isTrue);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    // the app's header row carries it, beside search
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('editor-app-bar')), matching: tools),
        findsOneWidget);
    expect(find.byKey(const ValueKey('pdf-docked-main')), findsNothing);
    expect(find.byKey(const ValueKey('pdf-undo')), findsOneWidget);

    prefs.toolbarMainInHeader = false;
    await tester.pumpAndSettle();
    expect(tools, findsNothing);
    expect(find.byKey(const ValueKey('pdf-docked-main')), findsOneWidget);
  });

  testWidgets('settings offer default application setup', (tester) async {
    await openSettings(tester);

    expect(find.byKey(const ValueKey('settings-default-app')), findsOneWidget);
    expect(find.text('Set up as default application'), findsOneWidget);

    final tile = find.byKey(const ValueKey('settings-default-app'));
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pumpAndSettle();

    expect(find.text('Set up as default application'), findsWidgets);
    expect(find.textContaining('PDF'), findsWidgets);
  });

  for (final scenario in [
    (
      platform: TargetPlatform.windows,
      subtitle: 'Open Windows default apps settings for PDFs.',
      dialogText: 'Windows Settings will open to Default apps.',
      openSettingsButton: true,
    ),
    (
      platform: TargetPlatform.macOS,
      subtitle: 'Follow Finder',
      dialogText: 'In Finder, select any PDF',
      openSettingsButton: false,
    ),
    (
      platform: TargetPlatform.linux,
      subtitle: 'default applications settings',
      dialogText: 'Open your desktop settings',
      openSettingsButton: false,
    ),
    (
      platform: TargetPlatform.android,
      subtitle: 'tap Always',
      dialogText: 'Open a PDF from Files or Downloads',
      openSettingsButton: false,
    ),
    (
      platform: TargetPlatform.iOS,
      subtitle: 'Open In from Files',
      dialogText: 'iOS does not provide a global default PDF editor.',
      openSettingsButton: false,
    ),
    (
      platform: TargetPlatform.fuchsia,
      subtitle: 'PDF file handler',
      dialogText: 'Use the system settings for file handlers',
      openSettingsButton: false,
    ),
  ]) {
    testWidgets('default app setup copy for ${scenario.platform.name}',
        (tester) async {
      await openSettings(tester);

      expect(find.textContaining(scenario.subtitle), findsOneWidget);
      // The settings content scrolls; ensure the default-app tile is on-screen
      // before tapping (a longer per-platform subtitle can push it below the
      // fold on the smaller mobile surfaces).
      final tile = find.byKey(const ValueKey('settings-default-app'));
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();

      expect(find.textContaining(scenario.dialogText), findsOneWidget);
      expect(
        find.byKey(const ValueKey('default-app-open-settings')),
        scenario.openSettingsButton ? findsOneWidget : findsNothing,
      );
    }, variant: TargetPlatformVariant.only(scenario.platform));
  }
}
