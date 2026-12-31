import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:dart_pdf_editor_app/editor_screen.dart';
import 'package:dart_pdf_editor_app/incoming_file.dart';
import 'package:dart_pdf_editor_app/l10n/app_delegates.dart';
import 'package:dart_pdf_editor_app/l10n/app_localizations.dart';
import 'package:dart_pdf_editor_app/layout_choice.dart';
import 'package:dart_pdf_editor_app/layout_choice_dialog.dart';
import 'package:dart_pdf_editor_app/layout_drawing.dart';
import 'package:dart_pdf_editor_app/ocr.dart';
import 'package:dart_pdf_editor_app/ocr_auto.dart';
import 'package:dart_pdf_editor_app/unsaved_changes.dart';
import 'package:dart_pdf_editor_app/window_support.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _prefix = 'dart_pdf_editor.editing.';
const _session = 'dart_pdf_editor_app.session';
const _title = 'Choose a toolbar layout';

class _Ocr extends OnDeviceOcr {
  @override
  Future<void> recover(
    BuildContext context, {
    required void Function(String) onToast,
    required void Function(Uint8List, String) onComplete,
    bool Function()? automaticEnabled,
  }) async {}
}

class _FailingStore extends PdfMemoryPreferencesStore {
  @override
  Future<bool> setBool(String key, bool value) async => false;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({_session: '[]'}));

  test('no app keys at first launch or prompt on the second launch', () async {
    SharedPreferences.setMockInitialValues({'other': true});
    expect((await LayoutChoice.read()).pending, isFalse);
    await (await SharedPreferences.getInstance()).setString(_session, '[]');
    expect((await LayoutChoice.read()).pending, isFalse);
  });

  for (final mode in [false, true]) {
    test('a switch to $mode counts even without a marker', () async {
      SharedPreferences.setMockInitialValues(
          {'${_prefix}toolbarFloating': mode});
      expect((await LayoutChoice.read()).pending, isFalse);
      await (await SharedPreferences.getInstance())
          .remove('${_prefix}toolbarFloating');
      expect((await LayoutChoice.read()).pending, isFalse);
    });
  }

  Future<PdfEditingPreferences> start(WidgetTester tester,
      {PdfPreferencesStore? store,
      bool document = false,
      bool pair = false}) async {
    final choice = await LayoutChoice.read();
    final prefs = PdfEditingPreferences(store: store);
    addTearDown(prefs.dispose);
    Widget window(bool primary) => MaterialApp(
            home: EditorScreen(
          prefs: prefs,
          layoutChoice: choice,
          unsavedChangesStore: InMemoryUnsavedChangesStore(),
          ocr: _Ocr(),
          autoOcr: AutoOcrSetting(),
          ownsApplicationSession: primary,
          initialDocument: document
              ? (bytes: buildClassicPdf(), title: 'Example.pdf')
              : null,
        ));
    await tester.pumpWidget(pair
        ? Row(textDirection: TextDirection.ltr, children: [
            Expanded(child: window(true)),
            Expanded(child: window(false))
          ])
        : window(true));
    await tester.pumpAndSettle();
    return prefs;
  }

  for (final left in [false, true]) {
    for (final old in [false, true]) {
      testWidgets('16.7.1 left=$left choose floating=$old and restart',
          (tester) async {
        SharedPreferences.setMockInitialValues(
            {_session: '[]', if (left) '${_prefix}toolbarDock': 'left'});
        await start(tester);
        expect(find.text(_title), findsOneWidget);
        final edge = left ? PdfPanelDock.left : PdfPanelDock.bottom;
        expect(
            tester
                .widgetList<LayoutDrawing>(find.byType(LayoutDrawing))
                .map((d) => d.dock),
            [PdfPanelDock.top, edge]);
        await tester.tap(find.text(old ? 'Use old layout' : 'Use new layout'));
        await tester.pumpAndSettle();
        expect((await LayoutChoice.read()).pending, isFalse);
        final next = PdfEditingPreferences();
        await next.ready;
        expect(next.toolbarFloating, old);
        expect(next.toolbarDock, old ? edge : PdfPanelDock.top);
        next.dispose();
      });
    }
  }

  testWidgets('moving the fixed bar alone leaves the decision open',
      (tester) async {
    SharedPreferences.setMockInitialValues(
        {'${_prefix}fixedToolbarDock': 'right'});
    final prefs = await start(tester);
    expect(
        tester
            .widgetList<LayoutDrawing>(find.byType(LayoutDrawing))
            .map((d) => d.dock),
        [PdfPanelDock.right, PdfPanelDock.bottom]);
    await tester.tap(find.text('Use new layout'));
    await tester.pumpAndSettle();
    expect(prefs.toolbarDock, PdfPanelDock.right);
  });

  testWidgets('a route and then a text field keep the chooser waiting',
      (tester) async {
    final choice = await LayoutChoice.read();
    final prefs = PdfEditingPreferences();
    addTearDown(prefs.dispose);
    await tester
        .pumpWidget(const MaterialApp(home: Scaffold(body: TextField())));
    final context = tester.element(find.byType(Scaffold));
    choice.attach(context, () => true);
    await tester.enterText(find.byType(TextField), 'draft');
    final nav = Navigator.of(context);
    nav.push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
    choice.afterRestore(prefs);
    await tester.pumpAndSettle();
    expect(find.text(_title), findsNothing);
    nav.pop();
    await tester.pumpAndSettle();
    expect(find.text(_title), findsNothing);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    expect(find.text(_title), findsOneWidget);
    expect(find.text('draft'), findsOneWidget);
    await tester.tap(find.text('Use new layout'));
    await tester.pumpAndSettle();
  });

  testWidgets('storage failure keeps choice in memory and retries next launch',
      (tester) async {
    final prefs = await start(tester, store: _FailingStore());
    await tester.tap(find.text('Use old layout'));
    await tester.pumpAndSettle();
    expect(prefs.toolbarFloating, isTrue);
    expect((await LayoutChoice.read()).pending, isTrue);
  });

  testWidgets('two windows share one prompt and one decision', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1600, 800);
    addTearDown(tester.view.reset);
    final prefs = await start(tester, pair: true);
    expect(find.text(_title), findsOneWidget);
    await tester.tap(find.text('Use old layout'));
    await tester.pumpAndSettle();
    expect(find.text(_title), findsNothing);
    expect(
        tester
            .widgetList<EditorScreen>(find.byType(EditorScreen))
            .map((s) => s.prefs.toolbarFloating),
        [true, true]);
    expect(prefs.toolbarFloating, isTrue);
  });

  testWidgets('pending while compact, typing, drawing, marking up or pressing',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(600, 800);
    addTearDown(tester.view.reset);
    await start(tester, document: true);
    final edit = tester.widget<PdfViewer>(find.byType(PdfViewer)).editing!;
    expect(find.text(_title), findsNothing);
    edit.setEditingText(true);
    final bytes = edit.bytes;
    tester.view.physicalSize = const Size(844, 600);
    await tester.pumpAndSettle();
    expect(edit.isEditingText, isTrue);
    expect(find.text(_title), findsNothing);
    edit.setEditingText(false);
    edit.tool = PdfEditTool.ink;
    await tester.pumpAndSettle();
    expect(find.text(_title), findsNothing);
    edit.markupTool = PdfMarkupKind.highlight;
    await tester.pumpAndSettle();
    expect(find.text(_title), findsNothing);
    final pointer = await tester.startGesture(const Offset(2, 2));
    edit.markupTool = null;
    await tester.pumpAndSettle();
    expect(find.text(_title), findsNothing);
    final draft = Object();
    edit.setPlacementDraftUndo(draft, () => true);
    await pointer.cancel();
    await tester.pumpAndSettle();
    expect(edit.hasPlacementDraft, isTrue);
    expect(find.text(_title), findsNothing);
    edit.setPlacementDraftUndo(draft, null);
    edit.addInkStroke(0, [(1, 1), (2, 2)]);
    await tester.pump();
    expect(edit.hasPendingInk, isTrue);
    expect(find.text(_title), findsNothing);
    edit.discardInk();
    await tester.pumpAndSettle();
    expect(find.text(_title), findsOneWidget);
    expect(edit.bytes, same(bytes));
  });

  testWidgets('a choice in another tab before widening wins', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(600, 800);
    addTearDown(tester.view.reset);
    final prefs = await start(tester);
    await (await SharedPreferences.getInstance())
        .setBool('${_prefix}toolbarFloating', true);
    tester.view.physicalSize = const Size(900, 800);
    await tester.pumpAndSettle();
    expect(find.text(_title), findsNothing);
    expect(prefs.toolbarFloating, isTrue);
  });

  testWidgets('an OS open lands behind the prompt, close can ask about edits',
      (tester) async {
    final coordinator = DartPdfWindowCloseCoordinator();
    final choice = await LayoutChoice.read();
    final prefs = PdfEditingPreferences();
    addTearDown(prefs.dispose);
    await tester.pumpWidget(DartPdfWindowCloseScope(
        coordinator: coordinator,
        child: MaterialApp(
            home: EditorScreen(
                prefs: prefs,
                layoutChoice: choice,
                unsavedChangesStore: InMemoryUnsavedChangesStore(),
                ocr: _Ocr(),
                autoOcr: AutoOcrSetting()))));
    await tester.pumpAndSettle();
    expect(find.text(_title), findsOneWidget);
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      IncomingFileService.channelName,
      const StandardMethodCodec().encodeMethodCall(MethodCall(
          'openFile', {'name': 'report.pdf', 'bytes': buildClassicPdf()})),
      (_) {},
    );
    await tester.pumpAndSettle();
    expect(find.text(_title), findsOneWidget);
    tester
        .widget<PdfViewer>(find.byType(PdfViewer))
        .editing!
        .addBookmark('Work');
    final cancelled = coordinator.requestClose();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(await cancelled, isFalse);
    expect(find.text(_title), findsOneWidget);
    final approved = coordinator.requestClose();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(await approved, isTrue);
    await tester.pumpWidget(const SizedBox());
    expect((await LayoutChoice.read()).pending, isTrue);
  });

  testWidgets(
      'only the two accessible buttons dismiss, arrows and Space choose old',
      (tester) async {
    final prefs = await start(tester);
    await tester.tapAt(const Offset(2, 2));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text(_title), findsOneWidget);
    for (final label in ['Use new layout', 'Use old layout']) {
      expect(find.bySemanticsLabel(label), findsOneWidget);
      expect(tester.getSize(find.widgetWithText(FilledButton, label)).height,
          greaterThanOrEqualTo(48));
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(prefs.toolbarFloating, isTrue);
  });

  testWidgets('Tab, Shift+Tab and Enter return to the first action',
      (tester) async {
    final prefs = await start(tester);
    bool focused(String label) =>
        Focus.of(tester.element(find.text(label))).hasFocus;
    expect(focused('Use new layout'), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(focused('Use old layout'), isTrue);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text(_title), findsNothing);
    expect(prefs.toolbarFloating, isFalse);
  });

  testWidgets('the keyboard ring follows focus and disappears on touch',
      (tester) async {
    final manager = FocusManager.instance;
    final original = manager.highlightStrategy;
    addTearDown(() => manager.highlightStrategy = original);
    manager.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
    await start(tester);
    bool ring(String label) {
      final box = tester.widget<DecoratedBox>(find
          .ancestor(
              of: find.widgetWithText(FilledButton, label),
              matching: find.byType(DecoratedBox))
          .first);
      return (box.decoration as BoxDecoration).border != null;
    }

    expect(ring('Use new layout'), isTrue);
    expect(ring('Use old layout'), isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(ring('Use new layout'), isFalse);
    expect(ring('Use old layout'), isTrue);
    manager.highlightStrategy = FocusHighlightStrategy.alwaysTouch;
    await tester.pumpAndSettle();
    expect(ring('Use old layout'), isFalse);
  });

  for (final locale in const [Locale('en'), Locale('de')]) {
    testWidgets('$locale landscape fits both actions and footer',
        (tester) async {
      // Use a proportional typeface for the line breaks in the short cards.
      await tester.runAsync(() async {
        await (FontLoader('Layout test')
              ..addFont(rootBundle.load(
                  'packages/dart_pdf_editor_assets/assets/fonts/TeXGyreHeros-Regular.otf')))
            .load();
      });
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final prefs = PdfEditingPreferences();
      addTearDown(prefs.dispose);
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(fontFamily: 'Layout test'),
        locale: locale,
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(),
      ));
      showLayoutChoice(tester.element(find.byType(Scaffold)), prefs);
      for (final size in [const Size(844, 390), const Size(667, 375)]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        final scroll = tester.state<ScrollableState>(find.descendant(
            of: find.byType(Dialog), matching: find.byType(Scrollable)));
        expect(scroll.position.maxScrollExtent, 0, reason: '$size');
        expect(find.byType(FilledButton).hitTestable(), findsNWidgets(2));
        final drawings = find.byType(LayoutDrawing);
        expect(tester.getTopLeft(drawings.first).dy,
            tester.getTopLeft(drawings.last).dy,
            reason: "$size");
      }
    });
  }

  for (final locale in AppLocalizations.supportedLocales) {
    testWidgets('$locale at 200% on short and narrow screens', (tester) async {
      final prefs = PdfEditingPreferences();
      addTearDown(prefs.dispose);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
          locale: locale,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(2)),
              child: child!),
          home: const Scaffold()));
      showLayoutChoice(tester.element(find.byType(Scaffold)), prefs);
      for (final size in [
        const Size(844, 390),
        const Size(600, 800),
        const Size(390, 844)
      ]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        expect(find.byType(FilledButton), findsNWidgets(2));
        expect(tester.takeException(), isNull);
      }
    });
  }
}
