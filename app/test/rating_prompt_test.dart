import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:dart_pdf_editor_app/digital_signature.dart';
import 'package:dart_pdf_editor_app/editor_screen.dart';
import 'package:dart_pdf_editor_app/file_io.dart';
import 'package:dart_pdf_editor_app/rating_prompt.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late int requests;
  late bool available;
  late DateTime now;
  late RatingPrompt prompt;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    requests = 0;
    available = true;
    now = DateTime(2026, 12, 1);
    prompt = RatingPrompt(
      isAvailable: () async => available,
      requestReview: () async => requests++,
      now: () => now,
    );
  });

  group('which builds ask', () {
    const channel = MethodChannel('dev.britannio.in_app_review');
    // Tests run outside the Mac App Store, so macOS here is the downloaded build.
    for (final (platform, asks) in [
      (TargetPlatform.iOS, true),
      (TargetPlatform.android, true),
      (TargetPlatform.macOS, false),
      (TargetPlatform.windows, false),
      (TargetPlatform.linux, false),
    ]) {
      testWidgets('${platform.name}: $asks', (tester) async {
        final calls = <String>[];
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          return call.method == 'isAvailable' ? true : null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final storePrompt = RatingPrompt();
        for (var i = 0; i < RatingPrompt.winsBeforeAsking; i++) {
          await storePrompt.recordWin(canInterrupt: () => true);
        }
        await tester.pump(RatingPrompt.settleDelay);
        await tester.pump();
        expect(calls, asks ? ['isAvailable', 'requestReview'] : isEmpty);
      }, variant: TargetPlatformVariant.only(platform));
    }
  });

  group('when to ask', () {
    Future<void> win(WidgetTester tester, {bool canInterrupt = true}) async {
      await prompt.recordWin(canInterrupt: () => canInterrupt);
      await tester.pump(RatingPrompt.settleDelay);
      await tester.pump();
    }

    testWidgets('on the third win, after the delay', (tester) async {
      await win(tester);
      await win(tester);
      expect(requests, 0);
      await prompt.recordWin(canInterrupt: () => true);
      await tester.pump(const Duration(seconds: 1));
      expect(requests, 0, reason: 'the save message is still up');
      await tester.pump(RatingPrompt.settleDelay);
      expect(requests, 1);
    });

    testWidgets('again only after three more wins and 120 days',
        (tester) async {
      for (var i = 0; i < 3; i++) {
        await win(tester);
      }
      expect(requests, 1);
      for (var i = 0; i < 5; i++) {
        await win(tester);
      }
      expect(requests, 1);
      now = now.add(const Duration(days: 119));
      await win(tester);
      expect(requests, 1);
      now = now.add(const Duration(days: 1));
      await win(tester);
      expect(requests, 2);
    });

    testWidgets('a moment that cannot be interrupted waits for the next win',
        (tester) async {
      await win(tester);
      await win(tester);
      await win(tester, canInterrupt: false);
      expect(requests, 0);
      await win(tester);
      expect(requests, 1);
    });

    testWidgets('a store that cannot ask leaves the request unspent',
        (tester) async {
      available = false;
      for (var i = 0; i < 4; i++) {
        await win(tester);
      }
      expect(requests, 0);
      available = true;
      await win(tester);
      expect(requests, 1);
    });

    testWidgets('a store error is swallowed', (tester) async {
      prompt = RatingPrompt(
        isAvailable: () async => true,
        requestReview: () => throw PlatformException(code: 'error'),
        now: () => now,
      );
      for (var i = 0; i < 3; i++) {
        await win(tester);
      }
      expect(tester.takeException(), isNull);
    });
  });

  group('in the editor', () {
    late PdfEditingPreferences prefs;
    setUp(() => prefs = PdfEditingPreferences());
    tearDown(() => prefs.dispose());

    /// Two wins already counted, so the next one is due a request.
    Future<void> open(
      WidgetTester tester, {
      SaveResult? saveResult,
      bool sign = false,
    }) async {
      SharedPreferences.setMockInitialValues({RatingPrompt.winsKey: 2});
      await tester.pumpWidget(MaterialApp(
        home: EditorScreen(
          prefs: prefs,
          initialDocument: (
            bytes: Uint8List.fromList(buildClassicPdf()),
            title: 'Lease.pdf'
          ),
          ratingPrompt: prompt,
          digitalSignatureOptionsProvider: !sign
              ? null
              : (context) async => DigitalSignatureOptions(
                  selfSignedIdentity:
                      PdfSigningIdentity.generate(name: 'Maya Chen')),
          saveDocumentAs: (context, bytes, name) async =>
              saveResult ?? SaveResult.downloaded(name),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }

    PdfEditingController session(WidgetTester tester) =>
        tester.widget<PdfEditorView>(find.byType(PdfEditorView)).controller!;

    Future<void> edit(WidgetTester tester) async {
      session(tester).addNote(0, 100, 100, 'Checked');
      await tester.pump();
    }

    Future<void> save(WidgetTester tester) async {
      tester
          .widget<PdfEditorView>(find.byType(PdfEditorView))
          .onSave!(session(tester).bytes);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets('opening a document never asks', (tester) async {
      await open(tester);
      await tester.pump(const Duration(minutes: 1));
      expect(requests, 0);
    });

    testWidgets('a completed save asks', (tester) async {
      await open(tester);
      await edit(tester);
      await save(tester);
      expect(requests, 0);
      await tester.pump(RatingPrompt.settleDelay);
      await tester.pump();
      expect(requests, 1);
    });

    testWidgets('a cancelled, failed or unchanged save does not',
        (tester) async {
      await open(tester, saveResult: SaveResult.cancelled);
      await save(tester);
      await edit(tester);
      await save(tester);
      await tester.pump(const Duration(seconds: 10));
      final stored = await SharedPreferences.getInstance();
      expect(requests, 0);
      expect(stored.getInt(RatingPrompt.winsKey), 2);
    });

    testWidgets('an edit started during the delay holds the request back',
        (tester) async {
      await open(tester);
      await edit(tester);
      await save(tester);
      await edit(tester);
      await tester.pump(RatingPrompt.settleDelay);
      await tester.pump();
      expect(requests, 0);
    });

    testWidgets('a signature asks once its Undo offer has gone',
        (tester) async {
      await open(tester, sign: true);
      await tester.tap(find.byTooltip('DartPDF menu'));
      await tester.pumpAndSettle();
      final item = find.byKey(const ValueKey('menu-digital-signature'));
      await tester.ensureVisible(item);
      await tester.pumpAndSettle();
      await tester.tap(item);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Undo'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      expect(requests, 0);
      await tester.pump(const Duration(seconds: 10));
      await tester.pump();
      expect(requests, 1);
    });

    testWidgets('undoing the signature drops the request', (tester) async {
      await open(tester, sign: true);
      await tester.tap(find.byTooltip('DartPDF menu'));
      await tester.pumpAndSettle();
      final item = find.byKey(const ValueKey('menu-digital-signature'));
      await tester.ensureVisible(item);
      await tester.pumpAndSettle();
      await tester.tap(item);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Undo'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 20));
      expect(requests, 0);
    });
  });
}
