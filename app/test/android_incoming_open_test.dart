// A PDF another Android app hands over ("Open with", a share) arrives as a
// reference, not as bytes: a large file overflowed the Java heap and closed
// the app. Dart puts the loading tab up, then reads by range where the
// provider can seek and through a private copy where it only streams. Driven
// with the native channels mocked; IncomingPdfHandlerTest.kt covers the runner.
import 'dart:io';

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dart_pdf_editor_app/devtools.dart';
import 'package:dart_pdf_editor_app/editor_screen.dart';
import 'package:dart_pdf_editor_app/file_io.dart';
import 'package:dart_pdf_editor_app/incoming_file.dart';
import 'package:dart_pdf_editor_app/pdf_mobile_source.dart';

void main() {
  const incoming = MethodChannel(IncomingFileService.channelName);
  const token = 'content://com.example.files/opaque/42';

  late PdfEditingPreferences prefs;
  late Uint8List pdfBytes;
  late Directory temp;
  late File copy;
  late List<String> calls;
  late List<String> shares;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    prefs = PdfEditingPreferences();
    pdfBytes = Uint8List.fromList(buildClassicPdf());
    temp = Directory.systemTemp.createTempSync('incoming');
    copy = File('${temp.path}/copy.pdf');
    calls = [];
    shares = [];
    AppDevTools.instance.clearLog();
  });

  tearDown(() {
    prefs.dispose();
    debugDefaultTargetPlatformOverride = null;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(mobileFileChannel, null);
    messenger.setMockMethodCallHandler(incoming, null);
    temp.deleteSync(recursive: true);
  });

  /// The runner: one file handed over at launch. A provider that can't seek
  /// refuses ranged reads, as a pipe does. [copyError] fails the private copy.
  void mockRunner({
    required bool seekable,
    PlatformException? copyError,
    bool replayed = false,
  }) {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(incoming, (call) async {
      if (call.method != 'getInitialFile') throw MissingPluginException();
      return {
        'name': 'site-plan.pdf',
        'token': token,
        'provider': 'com.example.files',
        'replayed': replayed,
      };
    });
    messenger.setMockMethodCallHandler(mobileFileChannel, (call) async {
      calls.add(call.method);
      switch (call.method) {
        case 'probeSeekable':
          return seekable;
        case 'fileLength':
          return seekable ? pdfBytes.length : -1;
        case 'readRange':
          if (!seekable) {
            throw PlatformException(
                code: 'read_failed', message: 'lseek failed: ESPIPE');
          }
          final start =
              (call.arguments['offset'] as int).clamp(0, pdfBytes.length);
          final end = (start + (call.arguments['length'] as int))
              .clamp(0, pdfBytes.length);
          return Uint8List.sublistView(pdfBytes, start, end);
        case 'copyToPrivateFile':
          expect(call.arguments['token'], token);
          if (copyError != null) throw copyError;
          copy.writeAsBytesSync(pdfBytes);
          return copy.path;
        default:
          return null;
      }
    });
  }

  Future<void> settle(WidgetTester tester,
      [Future<void> Function()? action]) async {
    await tester.runAsync(() async {
      await action?.call();
      for (var i = 0; i < 24; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    await tester.pump();
  }

  Future<void> launch(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await settle(
      tester,
      () => tester.pumpWidget(MaterialApp(
        home: EditorScreen(
          prefs: prefs,
          saveDocumentAs: (context, bytes, name) async {
            shares.add(name);
            return SaveResult.shared();
          },
        ),
      )),
    );
  }

  void androidTest(
      String description, Future<void> Function(WidgetTester) body) {
    testWidgets(description, (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        await body(tester);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  String log() => AppDevTools.instance.log.map((e) => e.message).join('\n');

  androidTest('a file its provider can seek in opens by ranged reads',
      (tester) async {
    mockRunner(seekable: true);
    await launch(tester);

    expect(find.byType(PdfEditorView), findsOneWidget);
    expect(calls, contains('readRange'));
    expect(calls, isNot(contains('copyToPrivateFile')));
    expect(log(), contains('open-trace: mobile-incoming platform=android '));
    expect(log(), contains('mode=progressive reason=single-seekable'));
    // The other app's file address stays out of exported diagnostics.
    expect(log(), isNot(contains(token)));
  });

  androidTest('a file its provider only streams opens from a private copy',
      (tester) async {
    mockRunner(seekable: false);
    await launch(tester);

    expect(find.byType(PdfEditorView), findsOneWidget);
    expect(calls, contains('copyToPrivateFile'));
    expect(copy.existsSync(), isFalse, reason: 'the copy is deleted once read');
  });

  for (final seekable in [true, false]) {
    androidTest(
        'Save never writes to the ${seekable ? 'shared file' : 'private copy'}',
        (tester) async {
      mockRunner(seekable: seekable);
      await launch(tester);
      tester
          .widget<PdfEditorView>(find.byType(PdfEditorView))
          .controller!
          .addBookmark('Edited');
      await tester.pump();
      await settle(tester,
          () async => tester.tap(find.byKey(const ValueKey('pdf-shell-save'))));

      expect(calls, isNot(contains('writeUri')));
      expect(shares, ['site-plan.pdf']);
      expect(copy.existsSync(), isFalse);
    });
  }

  androidTest('a file that cannot be read says so, without its address',
      (tester) async {
    mockRunner(
      seekable: false,
      copyError: PlatformException(
          code: 'read_failed', message: 'Permission Denial: reading $token'),
    );
    await launch(tester);

    expect(find.byType(PdfEditorView), findsNothing);
    expect(find.textContaining('Could not open site-plan'), findsOneWidget);
    expect(
        find.textContaining("DartPDF couldn't read the file"), findsOneWidget);
    expect(find.textContaining('content://'), findsNothing);
    expect(find.textContaining('PlatformException'), findsNothing);
  });

  androidTest('a full device is reported as a storage problem', (tester) async {
    mockRunner(seekable: false, copyError: PlatformException(code: 'no_space'));
    await launch(tester);

    expect(
        find.textContaining("There isn't enough free storage"), findsOneWidget);
  });

  androidTest('without room for a copy, a seekable file is still read whole',
      (tester) async {
    mockRunner(seekable: true, copyError: PlatformException(code: 'no_space'));
    final bytes = await tester.runAsync(() => readMobileReferenceWhole(token));
    expect(bytes, pdfBytes);
  });

  androidTest('a request replayed from recent apps fails quietly',
      (tester) async {
    mockRunner(
      seekable: false,
      replayed: true,
      copyError: PlatformException(code: 'read_failed'),
    );
    await launch(tester);

    expect(find.textContaining('Could not open'), findsNothing);
    expect(find.text('Open a PDF'), findsOneWidget);
  });
}
