import 'dart:convert';
import 'dart:typed_data';

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:dart_pdf_editor_app/editor_screen.dart';
import 'package:dart_pdf_editor_app/file_io.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_cos/pdf_cos.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_finders.dart';

PdfCompressionResult _result(Uint8List bytes,
        {int? bytesBefore, List<String> warnings = const []}) =>
    PdfCompressionResult(
      bytes: bytes,
      bytesBefore: bytesBefore ?? bytes.length,
      bytesAfter: bytes.length,
      objectsBefore: 5,
      objectsAfter: 4,
      streamsDeflated: 1,
      compacted: bytesBefore != null,
      warnings: warnings,
      steps: [
        PdfCompressionStep(
          kind: PdfCompressionKind.structure,
          bytesBefore: bytesBefore ?? bytes.length,
          bytesAfter: bytes.length,
        ),
      ],
    );

/// A one-page PDF past the survey's size floor. The bulk is a content-stream
/// comment, so the page draws nothing; the survey itself is injected.
Uint8List _largePdf() {
  final content = '%${'x' * (300 * 1024)}\n';
  final builder = CosDocumentBuilder();
  final stream = builder.add(CosStream(
      CosDictionary({'Length': CosInteger(content.length)}),
      Uint8List.fromList(latin1.encode(content))));
  final pagesDict = CosDictionary({'Type': const CosName('Pages')});
  final pages = builder.add(pagesDict);
  final page = builder.add(CosDictionary({
    'Type': const CosName('Page'),
    'Parent': pages,
    'MediaBox': CosArray([
      const CosInteger(0),
      const CosInteger(0),
      const CosInteger(612),
      const CosInteger(792),
    ]),
    'Contents': stream,
  }));
  pagesDict['Kids'] = CosArray([page]);
  pagesDict['Count'] = const CosInteger(1);
  final root = builder
      .add(CosDictionary({'Type': const CosName('Catalog'), 'Pages': pages}));
  return builder.build(root: root);
}

Future<void> _tap(WidgetTester tester, String key) async {
  final target = find.byKey(ValueKey(key));
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pump();
}

Finder _tabTitle(String name) => find.descendant(
      of: find.byKey(const ValueKey('tab-strip')),
      matching: findMiddleEllipsisText(name),
    );

void main() {
  testWidgets(
      'optimised copy opens with current ink and preserves original history',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = PdfEditingPreferences();
    addTearDown(prefs.dispose);
    Uint8List? saved;
    var requests = 0;
    await tester.pumpWidget(MaterialApp(
        home: EditorScreen(
      prefs: prefs,
      initialDocument: (bytes: buildClassicPdf(), title: 'Original.pdf'),
      compressDocument: (bytes, _) async {
        requests++;
        final pdf = PdfDocument.open(bytes);
        expect(pdf.page(0).annotations.where((a) => a.subtype == 'Ink'),
            hasLength(1));
        return _result(bytes);
      },
      saveDocumentAs: (_, bytes, name) async {
        saved = bytes;
        expect(name, 'Original-reduced.pdf');
        return SaveResult.saved(r'C:\Documents\Result.pdf');
      },
    )));
    await tester.pumpAndSettle();
    final session =
        tester.widget<PdfEditorView>(find.byType(PdfEditorView)).controller!;
    session.inkCommitDelay = null;
    session.addInkStroke(0, [(100, 500), (200, 550)]);
    expect(session.hasPendingInk, isTrue);
    await tester.tap(find.byTooltip('DartPDF menu'));
    await tester.pumpAndSettle();
    final action = find.byKey(const ValueKey('menu-reduce-file-size'));
    expect(
        tester.getTopLeft(action).dy,
        greaterThan(tester
            .getTopLeft(
                find.byKey(const ValueKey('menu-section-This document')))
            .dy));
    expect(
        tester.getTopLeft(action).dy,
        lessThan(tester
            .getTopLeft(find.byKey(const ValueKey('menu-section-App')))
            .dy));
    await _tap(tester, 'menu-reduce-file-size');
    await tester.pumpAndSettle();
    expect(session.hasPendingInk, isFalse);
    final revision = session.revisionId;
    final original = Uint8List.fromList(session.bytes);
    await _tap(tester, 'reduce-size-run');
    await tester.pumpAndSettle();
    await _tap(tester, 'reduce-size-save');
    await tester.pumpAndSettle();

    expect(requests, 1);
    expect(saved, orderedEquals(original));
    final shell = tester.widget<PdfEditorView>(find.byType(PdfEditorView));
    expect(shell.controller, isNot(same(session)));
    expect(shell.documentId, r'C:\Documents\Result.pdf');
    expect(shell.controller!.bytes, orderedEquals(saved!));
    expect(_tabTitle('Original.pdf'), findsOneWidget);
    expect(_tabTitle('Result.pdf'), findsOneWidget);
    await tester.tap(_tabTitle('Original.pdf'));
    await tester.pumpAndSettle();
    expect(tester.widget<PdfEditorView>(find.byType(PdfEditorView)).controller,
        same(session));
    expect(session.revisionId, revision);
    expect(session.bytes, orderedEquals(original));
    expect(session.canUndo, isTrue);
    expect(session.isModified, isTrue);
  });

  testWidgets('cancel and failure do not open a tab; a download retry does',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = PdfEditingPreferences();
    addTearDown(prefs.dispose);
    final optimised = buildMultiPagePdf(2);
    final outcomes = [
      SaveResult.cancelled,
      SaveResult.failed('disk full'),
      SaveResult.downloaded('Original-reduced.pdf'),
    ];
    var attempts = 0;
    await tester.pumpWidget(MaterialApp(
        home: EditorScreen(
      prefs: prefs,
      initialDocument: (bytes: buildClassicPdf(), title: 'Original.pdf'),
      compressDocument: (_, __) async => _result(optimised),
      saveDocumentAs: (_, bytes, name) async {
        expect(bytes, orderedEquals(optimised));
        expect(name, 'Original-reduced.pdf');
        return outcomes[attempts++];
      },
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('DartPDF menu'));
    await tester.pumpAndSettle();
    await _tap(tester, 'menu-reduce-file-size');
    await tester.pumpAndSettle();
    await _tap(tester, 'reduce-size-run');
    await tester.pumpAndSettle();

    for (var attempt = 0; attempt < 2; attempt++) {
      await _tap(tester, 'reduce-size-save');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('reduce-size-dialog')), findsOneWidget);
      expect(_tabTitle('Original-reduced.pdf'), findsNothing);
      expect(find.textContaining('disk full'),
          attempt == 0 ? findsNothing : findsOneWidget);
    }

    await _tap(tester, 'reduce-size-save');
    await tester.pumpAndSettle();
    expect(attempts, 3);
    expect(find.byKey(const ValueKey('reduce-size-dialog')), findsNothing);
    expect(_tabTitle('Original.pdf'), findsOneWidget);
    expect(_tabTitle('Original-reduced.pdf'), findsOneWidget);
    final shell = tester.widget<PdfEditorView>(find.byType(PdfEditorView));
    expect(shell.documentId, 'Original-reduced.pdf');
    expect(shell.controller!.document.pageCount, 2);
    expect(shell.controller!.bytes, orderedEquals(optimised));
  });

  testWidgets('command palette opens the same reduce-file-size tool',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = PdfEditingPreferences();
    addTearDown(prefs.dispose);
    final source = buildClassicPdf();
    var requests = 0;
    await tester.pumpWidget(MaterialApp(
        home: EditorScreen(
      prefs: prefs,
      initialDocument: (bytes: source, title: 'Original.pdf'),
      compressDocument: (bytes, options) async {
        requests++;
        expect(bytes, orderedEquals(source));
        expect(options, isA<PdfCompressionOptions>());
        return _result(bytes);
      },
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('DartPDF menu'));
    await tester.pumpAndSettle();
    await _tap(tester, 'menu-command-palette');
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('command-palette-field')),
        'reduce file size');
    await tester.pumpAndSettle();
    await _tap(tester, 'palette-result-menu-reduce-file-size');
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('command-palette')), findsNothing);
    expect(find.byKey(const ValueKey('reduce-size-dialog')), findsOneWidget);
    expect(requests, 0);
    await _tap(tester, 'reduce-size-run');
    await tester.pumpAndSettle();
    expect(requests, 1);
    expect(find.byKey(const ValueKey('reduce-size-report')), findsOneWidget);
  });

  testWidgets('menu commits inline text before taking its revision snapshot',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = PdfEditingPreferences();
    addTearDown(prefs.dispose);
    String? copiedText;
    await tester.pumpWidget(MaterialApp(
        home: EditorScreen(
      prefs: prefs,
      initialDocument: (bytes: buildClassicPdf(), title: 'Original.pdf'),
      compressDocument: (bytes, _) async {
        copiedText =
            PdfDocument.open(bytes).page(0).annotations.single.contents;
        return _result(bytes);
      },
    )));
    await tester.pumpAndSettle();
    final session =
        tester.widget<PdfEditorView>(find.byType(PdfEditorView)).controller!;
    session.addFreeText(0, const PdfRect(100, 600, 300, 650), 'Before');
    session.selectAnnotation(0, 0);
    await tester.pumpAndSettle();
    expect(session.requestEditSelectedTextInline(), isTrue);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('pdf-freetext-editor')),
        'Currently being typed');
    expect(session.isEditingText, isTrue);
    await tester.tap(find.byTooltip('DartPDF menu'));
    await tester.pumpAndSettle();
    await _tap(tester, 'menu-reduce-file-size');
    await tester.pumpAndSettle();
    await _tap(tester, 'reduce-size-run');
    await tester.pumpAndSettle();
    expect(copiedText, 'Currently being typed');
    expect(session.isEditingText, isFalse);
  });

  testWidgets('encrypted documents are refused before the worker is invoked',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = PdfEditingPreferences();
    addTearDown(prefs.dispose);
    var requests = 0;
    await tester.pumpWidget(MaterialApp(
        home: EditorScreen(
      prefs: prefs,
      initialDocument: (bytes: buildEncryptedPdf(), title: 'Private.pdf'),
      compressDocument: (bytes, _) async {
        requests++;
        return _result(bytes);
      },
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('DartPDF menu'));
    await tester.pumpAndSettle();
    await _tap(tester, 'menu-reduce-file-size');
    await tester.pumpAndSettle();
    expect(find.text('Encrypted PDFs cannot be optimized.'), findsOneWidget);
    expect(requests, 0);
    expect(find.byKey(const ValueKey('reduce-size-dialog')), findsNothing);
  });

  testWidgets('reduce-file-size menu is absent without a document',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = PdfEditingPreferences();
    addTearDown(prefs.dispose);
    await tester.pumpWidget(MaterialApp(home: EditorScreen(prefs: prefs)));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('DartPDF menu'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('menu-reduce-file-size')), findsNothing);
    await _tap(tester, 'menu-command-palette');
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('command-palette-field')),
        'reduce file size');
    await tester.pumpAndSettle();
    final action =
        find.byKey(const ValueKey('palette-result-menu-reduce-file-size'));
    expect(action, findsOneWidget);
    expect(tester.getSemantics(action), isSemantics(hasTapAction: false));
    expect(find.text('Needs an open document'), findsOneWidget);
    expect(find.byKey(const ValueKey('reduce-size-dialog')), findsNothing);
  });

  testWidgets(
      'a scanned drawing suggests Reduce file size with line art switched on',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = PdfEditingPreferences();
    addTearDown(prefs.dispose);
    final source = _largePdf();
    final surveyed = <Uint8List>[];
    final requests = <PdfCompressionOptions>[];
    await tester.pumpWidget(MaterialApp(
        home: EditorScreen(
      prefs: prefs,
      initialDocument: (bytes: source, title: 'Drawing.pdf'),
      surveyLineArt: (bytes) async {
        surveyed.add(bytes);
        return 513804;
      },
      compressDocument: (bytes, options) async {
        requests.add(options);
        return _result(bytes);
      },
    )));
    await tester.pumpAndSettle();
    expect(surveyed, isEmpty, reason: 'waits for the first paint to settle');
    expect(find.byKey(const ValueKey('line-art-suggestion')), findsNothing);

    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(surveyed, hasLength(1));
    expect(surveyed.single, orderedEquals(source));
    expect(find.byKey(const ValueKey('line-art-suggestion')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('line-art-suggestion-action')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reduce-size-dialog')), findsOneWidget);
    await _tap(tester, 'reduce-size-run');
    await tester.pumpAndSettle();
    expect(requests.single.convertScannedLineArt, isTrue);
    expect(requests.single.targetDpi, isNull,
        reason: 'images stay lossless; only the line art converts');
  });

  testWidgets('small documents and few strokes are not suggested',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = PdfEditingPreferences();
    addTearDown(prefs.dispose);
    for (final (bytes, strokes, surveys) in [
      (buildClassicPdf(), 900000, 0),
      (_largePdf(), 4000, 1),
    ]) {
      var calls = 0;
      await tester.pumpWidget(MaterialApp(
          key: UniqueKey(),
          home: EditorScreen(
            prefs: prefs,
            initialDocument: (bytes: bytes, title: 'Doc.pdf'),
            surveyLineArt: (_) async {
              calls++;
              return strokes;
            },
          )));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(calls, surveys);
      expect(find.byKey(const ValueKey('line-art-suggestion')), findsNothing);
    }
  });
}
