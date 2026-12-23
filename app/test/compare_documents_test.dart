// "Compare with…": what is asked, which document counts as the older, and
// what happens when the reader backs out or picks a file that is no PDF.
import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:file_selector/file_selector.dart';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart'
    show FileSelectorPlatform;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dart_pdf_editor_app/compare_documents.dart';
import 'package:dart_pdf_editor_app/editor_screen.dart';

class _Selector extends FileSelectorPlatform {
  final List<XFile?> answers = [];
  int asked = 0;

  @override
  Future<XFile?> openFile({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async {
    asked++;
    return answers.isEmpty ? null : answers.removeAt(0);
  }
}

final _revA = buildDrawingRevision(DrawingRevision.a,
    width: 595, height: 421, creationDate: 'D:20260901090000Z');
final _revB = buildDrawingRevision(DrawingRevision.b,
    width: 595, height: 421, creationDate: 'D:20261101090000Z');

XFile _file(String name, List<int> bytes) =>
    XFile.fromData(Uint8List.fromList(bytes), name: name, path: name);

void main() {
  late PdfEditingPreferences prefs;
  late _Selector picker;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    prefs = PdfEditingPreferences();
    final original = FileSelectorPlatform.instance;
    FileSelectorPlatform.instance = picker = _Selector();
    addTearDown(() => FileSelectorPlatform.instance = original);
  });
  tearDown(() => prefs.dispose());

  Future<void> open(WidgetTester tester, Uint8List bytes, String title) async {
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      home: EditorScreen(
          prefs: prefs, initialDocument: (bytes: bytes, title: title)),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  /// Lets the picked file be read and what follows show.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> compare(WidgetTester tester) async {
    await tester.tap(find.byTooltip('DartPDF menu'));
    await tester.pumpAndSettle();
    final entry = find.byKey(const ValueKey('menu-compare'));
    await tester.ensureVisible(entry);
    await tester.tap(entry);
    await settle(tester);
  }

  PdfComparisonView view(WidgetTester tester) =>
      tester.widget<PdfComparisonView>(find.byType(PdfComparisonView));

  testWidgets('the menu compares with a picked file, older one first',
      (tester) async {
    await open(tester, _revB, 'Plan B.pdf');
    picker.answers.add(_file('Plan A.pdf', _revA));
    await compare(tester);
    expect(view(tester).beforeName, 'Plan A.pdf');
    expect(view(tester).afterName, 'Plan B.pdf');
  });

  testWidgets('reading the older one, the picked file is the new one',
      (tester) async {
    await open(tester, _revA, 'Plan A.pdf');
    picker.answers.add(_file('Plan B.pdf', _revB));
    await compare(tester);
    expect(view(tester).beforeName, 'Plan A.pdf');
    expect(view(tester).afterName, 'Plan B.pdf');
  });

  testWidgets('the command palette runs it too', (tester) async {
    await open(tester, _revB, 'Plan B.pdf');
    picker.answers.add(_file('Plan A.pdf', _revA));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('command-palette-field')), 'compare');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    expect(find.byType(PdfComparisonView), findsOneWidget);
  });

  testWidgets('backing out of the file picker changes nothing', (tester) async {
    await open(tester, _revB, 'Plan B.pdf');
    await compare(tester);
    expect(picker.asked, 1);
    expect(find.byType(PdfComparisonView), findsNothing);
    expect(find.textContaining('Compare failed'), findsNothing);
  });

  testWidgets('a file that is no PDF says so instead of comparing',
      (tester) async {
    await open(tester, _revB, 'Plan B.pdf');
    picker.answers.add(_file('notes.pdf', 'not a pdf'.codeUnits));
    await compare(tester);
    expect(find.byType(PdfComparisonView), findsNothing);
    expect(
        find.text("Couldn't open notes.pdf. The file may be damaged or "
            'password-protected.'),
        findsOneWidget);
    expect(find.textContaining('Compare failed'), findsNothing,
        reason: 'no dead tab is left behind');
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('a file with a password says so in plain words', (tester) async {
    await open(tester, _revB, 'Plan B.pdf');
    picker.answers.add(
        _file('locked.pdf', buildEncryptedPdf(userPassword: 'open sesame')));
    await compare(tester);
    expect(find.byType(PdfComparisonView), findsNothing);
    expect(find.textContaining("Couldn't open locked.pdf"), findsOneWidget);
    expect(find.textContaining('Exception'), findsNothing);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  group('with another document open', () {
    Future<Object?> ask(WidgetTester tester, String tap) async {
      ComparedDocument? chosen;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => chosen = await chooseComparedDocument(
                context, [(title: 'Plan A.pdf', bytes: _revA)]),
            child: const Text('go'),
          ),
        ),
      ));
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      if (tap.isEmpty) {
        await tester.tapAt(const Offset(4, 4));
      } else {
        await tester.tap(find.byKey(ValueKey(tap)));
      }
      await settle(tester);
      return chosen;
    }

    testWidgets('it is offered by name, with no file picker', (tester) async {
      final chosen = await ask(tester, 'compare-with-open-0');
      expect((chosen! as ComparedDocument).bytes, same(_revA));
      expect(picker.asked, 0);
    });

    testWidgets('a file can still be chosen', (tester) async {
      picker.answers.add(_file('Plan C.pdf', _revB));
      final chosen = await ask(tester, 'compare-with-file');
      expect((chosen! as ComparedDocument).title, 'Plan C.pdf');
    });

    testWidgets('dismissing it asks for nothing more', (tester) async {
      expect(await ask(tester, ''), isNull);
      expect(picker.asked, 0);
    });
  });

  group('ComparisonSetup', () {
    ComparedDocument doc(String title, String? date) => (
          title: title,
          bytes: buildDrawingRevision(DrawingRevision.a, creationDate: date)
        );

    test('without dates the document being read is the newer', () {
      final setup = ComparisonSetup.of(doc('read', null), doc('other', null));
      expect(setup.before.title, 'other');
      expect(setup.after.title, 'read');
    });

    test('dates win, across time zones', () {
      final setup = ComparisonSetup.of(doc('read', "D:20260101090000+10'00'"),
          doc('other', 'D:20260101000000Z'));
      expect(setup.before.title, 'read');
    });

    test('drawing sheets open overlaid, letters side by side', () {
      expect(
          ComparisonSetup.of(doc('a', null), doc('b', null)).overlay, isTrue);
      final letter = (title: 'c', bytes: buildMultiPagePdf(1));
      expect(ComparisonSetup.of(letter, letter).overlay, isFalse);
    });

    test('reads dates leniently', () {
      expect(parsePdfDate('D:2026'), DateTime.utc(2026));
      expect(parsePdfDate("20260131093000+10'00'"),
          DateTime.utc(2026, 1, 30, 23, 30));
      expect(parsePdfDate('yesterday'), isNull);
      expect(parsePdfDate(null), isNull);
    });
  });
}
