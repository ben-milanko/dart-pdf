@TestOn('vm')
library;

import 'dart:io';

import 'package:file_selector_platform_interface/file_selector_platform_interface.dart'
    as fs;
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';
import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:dart_pdf_editor_app/editor_screen.dart';
import 'package:dart_pdf_editor_app/incoming_file.dart';
import 'package:dart_pdf_editor_app/image_open.dart';
import 'package:dart_pdf_editor_app/file_io.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_finders.dart';

class _MixedPicker extends fs.FileSelectorPlatform {
  final jpeg = img.encodeJpg(img.Image(width: 10, height: 10));

  @override
  Future<List<fs.XFile>> openFiles(
          {List<fs.XTypeGroup>? acceptedTypeGroups,
          String? initialDirectory,
          String? confirmButtonText}) async =>
      [
        fs.XFile.fromData(buildClassicPdf(), path: 'Report.pdf'),
        fs.XFile.fromData(Uint8List.sublistView(jpeg, 0, jpeg.length - 2),
            path: 'Broken.jpg'),
        fs.XFile.fromData(img.encodePng(img.Image(width: 80, height: 40)),
            path: 'Garden.png'),
      ];
}

void main() {
  test('EXIF rotation determines page shape without enlarging small JPEGs',
      () async {
    final image = img.Image(width: 40, height: 20)
      ..exif.imageIfd.orientation = 6;
    final bytes = img.encodeJpg(image);
    expect(isPicture(bytes), isTrue);
    final doc = PdfDocument.open(await pictureToPdf(bytes));
    expect(doc.page(0).cropBox.width, 20);
    expect(doc.page(0).cropBox.height, 40);
  });
  test('Open offers a mixed filter while PDF-only pickers stay restricted', () {
    final group = openableTypeGroups('PDFs and pictures', 'XDP').first;
    expect(group.label, 'PDFs and pictures');
    expect(group.extensions, containsAll(['pdf', 'png', 'jpg', 'jpeg']));
    expect(group.uniformTypeIdentifiers,
        containsAll(['com.adobe.pdf', 'public.jpeg', 'public.png']));
    expect(pdfTypeGroup('Documents').extensions, ['pdf']);
  });

  testWidgets('a broken picture in a mixed pick leaves both good tabs usable',
      (tester) async {
    final original = fs.FileSelectorPlatform.instance;
    fs.FileSelectorPlatform.instance = _MixedPicker();
    addTearDown(() => fs.FileSelectorPlatform.instance = original);
    await tester.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SharedPreferences.setMockInitialValues({});
    final prefs = PdfEditingPreferences();
    addTearDown(prefs.dispose);
    await tester.pumpWidget(MaterialApp(home: EditorScreen(prefs: prefs)));
    await tester.pumpAndSettle();
    // The picker and conversion must start in a real isolate event loop.
    final open = tester
        .widget<FilledButton>(find.byKey(const ValueKey('welcome-open-pdf')));
    await tester.runAsync(() async {
      open.onPressed!();
    });
    for (var i = 0;
        i < 100 && find.byType(PdfEditorView).evaluate().isEmpty;
        i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(PdfEditorView), findsOneWidget);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    PdfEditingController active() =>
        tester.widget<PdfEditorView>(find.byType(PdfEditorView)).controller!;
    expect(active().document.page(0).cropBox.width, 80);
    await tester.tap(findMiddleEllipsisText('Broken.jpg'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(find.textContaining('Could not open Broken.jpg'), findsOneWidget);
    expect(
        find.textContaining(
            "DartPDF couldn't read this picture. It may be damaged."),
        findsOneWidget);
    await tester.tap(findMiddleEllipsisText('Report.pdf'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(active().document.pageCount, 1);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('opening, editing and saving a PNG leaves the source untouched',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SharedPreferences.setMockInitialValues({});
    final prefs = PdfEditingPreferences();
    final dir = Directory.systemTemp.createTempSync('picture_open');
    addTearDown(() {
      prefs.dispose();
      dir.deleteSync(recursive: true);
    });
    final bytes = img.encodePng(img.Image(width: 1000, height: 500));
    final picture = File('${dir.path}/Plan.png')..writeAsBytesSync(bytes);
    final pdf = File('${dir.path}/Plan.pdf');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel(IncomingFileService.channelName),
        (call) async => [
              {
                'name': 'Plan.png',
                'bytes': bytes,
                'path': picture.path,
                'bookmark': 'picture'
              }
            ]);
    await tester.pumpWidget(MaterialApp(
        home: EditorScreen(
            prefs: prefs,
            saveDocumentToPath: (data, path, {bookmark}) async {
              File(path).writeAsBytesSync(data);
              return SaveResult.saved(path);
            },
            saveDocumentAs: (_, data, name) async {
              expect(name, 'Plan.pdf');
              pdf.writeAsBytesSync(data);
              return SaveResult.saved(pdf.path);
            })));
    for (var i = 0;
        i < 150 && find.byType(PdfEditorView).evaluate().isEmpty;
        i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(PdfEditorView), findsOneWidget);
    final editor =
        tester.widget<PdfEditorView>(find.byType(PdfEditorView)).controller!;
    expect(editor.document.pageCount, 1);
    expect(editor.document.page(0).cropBox.width, 842);
    expect(editor.document.page(0).cropBox.height, 421);
    editor.addBookmark('Entry');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pdf-shell-save')));
    await tester.pumpAndSettle();
    expect(picture.readAsBytesSync(), bytes);
    expect(pdf.readAsBytesSync(), editor.bytes);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}
