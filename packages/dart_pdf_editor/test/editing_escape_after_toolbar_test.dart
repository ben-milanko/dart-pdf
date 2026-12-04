import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Escape must back out of whatever the toolbar just armed, without a click
/// on the page first: every toolbar path that changes the mode hands the
/// keyboard back to the viewer, and the viewer's Escape leaves every mode
/// (Hand included).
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

  testWidgets('opening a tool group, then Escape, disarms its tool',
      (tester) async {
    final editing = await pumpEditor(tester);
    await tester.tap(find.byKey(const ValueKey('pdf-group-shapes')));
    await tester.pump();
    expect(editing.tool, PdfEditTool.rectangle);

    await escape(tester);
    expect(editing.tool, isNull,
        reason: 'the group tap must hand the keyboard back to the viewer');
    await settle(tester);
  });

  testWidgets('a strip tool, then Escape, disarms it', (tester) async {
    final editing = await pumpEditor(tester);
    await tester.tap(find.byKey(const ValueKey('pdf-group-shapes')));
    await tester.pump();
    await tester.tap(find.byTooltip('Ellipse (O)'));
    await tester.pump();
    expect(editing.tool, PdfEditTool.ellipse);

    await escape(tester);
    expect(editing.tool, isNull);
    await settle(tester);
  });

  testWidgets('the Select dock button, then Escape, drops to the reader',
      (tester) async {
    final editing = await pumpEditor(tester);
    await tester.tap(find.byKey(const ValueKey('pdf-mode-hand')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('pdf-group-select')));
    await tester.pump();
    expect(editing.tool, PdfEditTool.select);

    await escape(tester);
    expect(editing.tool, isNull);
    await settle(tester);
  });

  testWidgets('Hand mode, then Escape, leaves Hand mode', (tester) async {
    final editing = await pumpEditor(tester);
    await tester.tap(find.byKey(const ValueKey('pdf-mode-hand')));
    await tester.pump();
    expect(editing.isHandMode, isTrue);

    await escape(tester);
    expect(editing.isHandMode, isFalse);
    expect(editing.mode, const PdfReaderMode());
    await settle(tester);
  });
}
