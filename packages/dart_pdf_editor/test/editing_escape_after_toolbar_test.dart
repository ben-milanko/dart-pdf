import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Escape must back out of whatever the toolbar just armed, without a click
/// on the page first: every toolbar path that changes the mode hands the
/// keyboard back to the viewer. It backs out to whichever of Hand or Select
/// was used last, and rests there.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  /// Mounts viewer + toolbar with the keyboard parked on an unrelated
  /// focusable (a host's tab strip, a sidebar, the last dialog's opener) -
  /// the state a desktop window is in before the user reaches for a tool.
  Future<PdfEditingController> pumpEditor(WidgetTester tester) async {
    final editing = PdfEditingController(buildMultiPagePdf(1));
    final viewer = PdfViewerController();
    final elsewhere = FocusNode(debugLabel: 'elsewhere');
    addTearDown(editing.dispose);
    addTearDown(viewer.dispose);
    addTearDown(elsewhere.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        appBar: PreferredSize(
          preferredSize: const Size.fromHeight(8),
          child: Focus(focusNode: elsewhere, child: const SizedBox(height: 8)),
        ),
        body: PdfViewer(
          initialFit: PdfViewerFit.width,
          controller: viewer,
          editing: editing,
        ),
        bottomNavigationBar: PdfEditingToolbar(
          controller: editing,
          viewerController: viewer,
        ),
      ),
    ));
    await tester.pump();
    elsewhere.requestFocus();
    await tester.pump();
    return editing;
  }

  Future<void> escape(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
  }

  Future<void> settle(WidgetTester tester) =>
      tester.pumpAndSettle(const Duration(milliseconds: 300));

  Finder dock(String mode) => find.byKey(ValueKey('pdf-$mode'));

  testWidgets('Escape from a group tool returns to Select', (tester) async {
    final editing = await pumpEditor(tester);
    await tester.tap(dock('group-select'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('pdf-group-shapes')));
    await tester.pump();
    expect(editing.tool, PdfEditTool.rectangle);

    await escape(tester);
    expect(editing.tool, PdfEditTool.select,
        reason: 'the group tap must hand the keyboard back to the viewer, '
            'and Escape lands on the navigation mode used last');
    await settle(tester);
    expect(find.byTooltip('Ellipse (O)'), findsNothing,
        reason: "the Shapes strip closes with the tool it armed");
  });

  testWidgets('Escape from a strip tool returns to Hand', (tester) async {
    final editing = await pumpEditor(tester);
    await tester.tap(dock('mode-hand'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('pdf-group-shapes')));
    await tester.pump();
    await tester.tap(find.byTooltip('Ellipse (O)'));
    await tester.pump();
    expect(editing.tool, PdfEditTool.ellipse);

    await escape(tester);
    expect(editing.isHandMode, isTrue);
    await settle(tester);
    expect(find.byTooltip('Ellipse (O)'), findsNothing);
  });

  testWidgets('the navigation mode used last wins', (tester) async {
    final editing = await pumpEditor(tester);
    await tester.tap(dock('mode-hand'));
    await tester.pump();
    await tester.tap(dock('group-select'));
    await tester.pump();
    editing.tool = PdfEditTool.ink;
    await tester.pump();
    await escape(tester);
    expect(editing.tool, PdfEditTool.select);

    await tester.tap(dock('mode-hand'));
    await tester.pump();
    editing.markupTool = PdfMarkupKind.highlight;
    await tester.pump();
    await escape(tester);
    expect(editing.markupTool, isNull);
    expect(editing.isHandMode, isTrue);
    await settle(tester);
  });

  testWidgets('Escape rests in Hand and in Select', (tester) async {
    final editing = await pumpEditor(tester);
    await tester.tap(dock('mode-hand'));
    await tester.pump();
    await escape(tester);
    expect(editing.isHandMode, isTrue);

    await tester.tap(dock('group-select'));
    await tester.pump();
    await escape(tester);
    expect(editing.tool, PdfEditTool.select);
    await settle(tester);
  });

  testWidgets('without Hand or Select used, Escape backs out to the reader',
      (tester) async {
    final editing = await pumpEditor(tester);
    expect(editing.navigationMode, const PdfReaderMode());
    await tester.tap(find.byKey(const ValueKey('pdf-group-shapes')));
    await tester.pump();
    expect(editing.tool, PdfEditTool.rectangle);

    await escape(tester);
    expect(editing.mode, const PdfReaderMode());
    await settle(tester);
  });

  test('returnToNavigationMode lands on the last of Hand or Select', () {
    final editing = PdfEditingController(buildMultiPagePdf(1))
      ..activateHandMode()
      ..tool = PdfEditTool.rectangle;
    addTearDown(editing.dispose);
    editing.returnToNavigationMode();
    expect(editing.isHandMode, isTrue);
    editing.tool = PdfEditTool.select;
    editing.tool = PdfEditTool.ink;
    editing.addInkStroke(0, [(100, 650), (160, 690)]);
    editing.returnToNavigationMode();
    expect(editing.tool, PdfEditTool.select);
    expect(editing.hasPendingInk, isFalse,
        reason: 'backing out commits the stroke, never drops it');
    expect(editing.document.page(0).annotations.single.subtype, 'Ink');
  });

  group('under a commands scope covering the viewer (the stock shell)', () {
    /// Viewer wrapped in [PdfEditorCommandsScope], as [PdfEditorView] does,
    /// with the keyboard parked elsewhere.
    Future<(PdfEditingController, PdfEditorCommands, FocusNode)> pumpScoped(
        WidgetTester tester) async {
      final editing = PdfEditingController(buildMultiPagePdf(1));
      final viewer = PdfViewerController();
      final commands =
          PdfEditorCommands(controller: editing, viewerController: viewer);
      final elsewhere = FocusNode(debugLabel: 'elsewhere');
      addTearDown(editing.dispose);
      addTearDown(viewer.dispose);
      addTearDown(commands.dispose);
      addTearDown(elsewhere.dispose);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          appBar: PreferredSize(
            preferredSize: const Size.fromHeight(8),
            child:
                Focus(focusNode: elsewhere, child: const SizedBox(height: 8)),
          ),
          body: PdfEditorCommandsScope(
            commands: commands,
            child: PdfViewer(
              initialFit: PdfViewerFit.width,
              controller: viewer,
              editing: editing,
            ),
          ),
        ),
      ));
      await tester.pump();
      elsewhere.requestFocus();
      await tester.pump();
      return (editing, commands, elsewhere);
    }

    PdfToolGroup group(String id) =>
        pdfToolGroups.firstWhere((group) => group.id == id);

    testWidgets('Escape goes through the commands, so the strip follows',
        (tester) async {
      final (editing, commands, _) = await pumpScoped(tester);
      commands.activateSelectMode();
      commands.openGroup(group('shapes'));
      await tester.pump();
      expect(editing.tool, PdfEditTool.rectangle);
      expect(commands.currentGroupId, 'shapes');

      await escape(tester);
      expect(editing.tool, PdfEditTool.select);
      expect(commands.currentGroupId, isNot('shapes'));

      commands.activateHandMode();
      commands.openGroup(group('shapes'));
      await tester.pump();
      await escape(tester);
      expect(editing.isHandMode, isTrue);
      expect(commands.currentGroupId, isNull);
      await settle(tester);
    });

    testWidgets('a signature box backs out to Hand once Hand was used',
        (tester) async {
      final (editing, commands, _) = await pumpScoped(tester);
      commands.activateHandMode();
      editing.tool = PdfEditTool.signatureBox;
      await tester.pump();

      await escape(tester);
      expect(editing.isHandMode, isTrue);
      await settle(tester);
    });

    testWidgets('disarming a measure or signature tool returns the keyboard',
        (tester) async {
      final (editing, commands, elsewhere) = await pumpScoped(tester);
      final context = tester.element(find.byType(PdfViewer));
      for (final tool in [
        PdfEditTool.measureDistance,
        PdfEditTool.signature,
      ]) {
        editing.tool = tool;
        elsewhere.requestFocus();
        await tester.pump();
        await commands.toggleTool(context, tool);
        await tester.pump();
        expect(editing.tool, PdfEditTool.select);

        // armed behind the toolbar's back: only the returned focus lets
        // Escape reach it
        editing.tool = PdfEditTool.rectangle;
        await tester.pump();
        await escape(tester);
        expect(editing.tool, PdfEditTool.select, reason: '$tool');
      }
      await settle(tester);
    });
  });
}
