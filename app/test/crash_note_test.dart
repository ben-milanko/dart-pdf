import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dart_pdf_editor/dart_pdf_editor.dart'
    show PdfEditingPreferences;
import 'package:dart_pdf_editor_app/layout_choice.dart';
import 'package:dart_pdf_editor_app/crash_note.dart';
import 'package:dart_pdf_editor_app/crash_note_dialog.dart';
import 'package:dart_pdf_editor_app/crash_note_io.dart';
import 'package:dart_pdf_editor_app/l10n/app_delegates.dart';
import 'package:dart_pdf_editor_app/l10n/app_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../tool/crash_note_preview.dart' show example;

const url = 'https://example.invalid/notes';

class _Support extends PathProviderPlatform {
  _Support(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

class _Device implements CrashSource {
  int reads = 0;
  int deletes = 0;
  int status = 204;
  final requests = <List<int>>[];
  String text = example;

  @override
  Future<CrashNote?> installAndRead() async {
    reads++;
    return CrashNote.parse(utf8.encode(text));
  }

  @override
  Future<void> delete() async {
    deletes++;
  }

  Future<int> post(Uri endpoint, List<int> body) async {
    expect(endpoint.toString(), url);
    requests.add(body);
    return status;
  }
}

Iterable<String> invalid() sync* {
  final lines = example.split('\n');
  for (var i = 0; i < lines.length; i++) {
    for (final bad in [
      r'C:\Users\ExampleUser\draft.pdf',
      'draft.pdf',
      'A line of private prose.',
      'FFFFFFFF',
      '100000000',
      '\r',
      '\nExtra',
      'а',
      '\u0000',
    ]) {
      yield (lines.toList()..[i] = lines[i] + bad).join('\n');
    }
  }
  yield example.replaceAll('\n', '\r\n');
  yield '$example\n';
  yield example.replaceFirst('10de', '10DE');
  yield example.replaceFirst('NVIDIA', 'AMD');
  yield example.replaceFirst('c0000005', 'C0000005');
  yield example.replaceFirst('c0000005', 'c00000050');
  yield example.replaceFirst('12ab34', '012ab34');
  yield example.replaceFirst('12ab34', 'fffffffff');
  yield example.replaceFirst('12ab34', '12AB34');
  yield example.replaceFirst('flutter', 'fluttеr');
  yield example.replaceFirst('flutter_windows.dll', 'report.pdf');
  yield example.replaceFirst('flutter_windows.dll', '${'a' * 37}.dll');
  yield example.replaceFirst('16.7.1', '1234.1.1');
  yield example.replaceFirst('65)', '1234567)');
  yield example.replaceFirst('26100', '1234567');
  yield example.replaceFirst('3623', '123456');
  yield example.split('\n').take(6).join('\n');
  yield example + '\nother+0x1' * 31;
  yield example + 'a' * 4097;
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('native and browser frames are specific to their stop reason', () {
    CrashNote? parse(String system, String stop, String where,
            {String source = 'Direct download', String graphics = 'unknown'}) =>
        CrashNote.parse(utf8.encode(
            'DartPDF crash note 1\nApp: 16.7.1 (65), $source\nSystem: $system\nGraphics: $graphics\nStopped: $stop\nWhere:\n$where'));
    for (final (system, stop, frames, source, graphics) in [
      (
        'Windows 10.0.26100.101, x64',
        'c000041d',
        'video.drv+0x1\nother+0x0',
        'Microsoft Store',
        'AMD 1002:0123'
      ),
      (
        'macOS 15.1, arm64',
        'SIGBUS',
        'DartPDF+0xff\nlibobjc.A.dylib+0x2',
        'App Store',
        'Apple M4 Max'
      ),
      ('iOS 18, arm64', 'SIGKILL', 'Flutter+0x0', 'Nightly', 'Apple A18 Pro'),
      (
        'iPadOS 18.2.1, arm64',
        'SIGABRT',
        'UIKitCore+0x5',
        'App Store',
        'Apple M2'
      ),
      (
        'Linux 6.1.4, x64',
        'SIGILL',
        'dart_pdf_editor_app+0x10\nlibc.so.6+0x1',
        'Snap',
        'Intel 8086:1234'
      ),
      (
        'Linux 6, arm',
        'SIGTRAP',
        'libfoo.so.1.2.3.4+0xf',
        'Flatpak',
        'unknown'
      ),
      (
        'Android 15, arm64',
        'SIGSYS',
        'linker64+0x1\nbase.apk+0x23\nlibapp.so+0x0',
        'Google Play',
        'Qualcomm 5143:a001'
      ),
      (
        'Android 14, arm',
        'java.lang.RuntimeException',
        r'com.demo.Main$Inner.<init>:9',
        'Direct download',
        'unknown'
      ),
      (
        'Android 15, arm64',
        'java.lang.AssertionError',
        'app.Main.run:41',
        'Google Play',
        'unknown'
      ),
      ('Web Edge 131', 'error', 'main.dart.js:1234:56', 'Web', 'unknown'),
    ]) {
      final note =
          parse(system, stop, frames, source: source, graphics: graphics);
      expect(note, isNotNull, reason: system);
      expect(note!.frames, frames.split('\n'));
      expect(note.version, '16.7.1');
      expect(note.build, '65');
      expect(note.stopped, stop);
      expect(parse(system, stop, 'report.pdf+0x1'), isNull);
      expect(parse(system, stop, 'other+0x00'), isNull);
    }
    for (final (system, stop, frame) in [
      ('Windows 10.0.1, x64', 'c000041d', 'other+0x0'),
      ('macOS 15, arm64', 'c000041d', 'other+0x0'),
      ('Linux 6, x64', 'SIGSEGV', 'private.exe+0x1'),
      ('Linux 6, x64', 'SIGSEGV', 'lib.so.12345+0x1'),
      ('iOS 18, arm64', 'SIGSEGV', 'lib.so+0x1'),
      ('Android 15, arm', 'SIGBUS', 'Main.test:8'),
      ('Android 15, arm', 'java.lang.RuntimeException', 'other+0x3'),
      ('Android 15, arm', 'java.lang.runtimeException', 'Main.test:8'),
      ('Web Chrome 130', 'error', 'other+0x1'),
      ('Web Firefox 100', 'SIGABRT', 'main.js:1:2'),
      ('Web Safari 17', 'error', 'https://example.invalid/main.js:1:2'),
      ('Web Other 1', 'error', 'main.js:1:123456789'),
      ('Linux 6, x64', 'error', 'main.js:1:2'),
      ('Linux 6, x64', 'SIGABRT', 'main.js:1:2'),
    ]) {
      expect(parse(system, stop, frame), isNull,
          reason: '$system $stop $frame');
    }
  });

  test('web prompts are seven days apart even after Escape', () async {
    final device = _Device()
      ..text =
          'DartPDF crash note 1\nApp: 1.0.0 (7), Web\nSystem: Web Chrome 131\nGraphics: unknown\nStopped: error\nWhere:\nmain.js:1:2';
    final now = DateTime.utc(2026);
    Future<CrashNotes> launch() async {
      final notes = CrashNotes(device, device.post, url: url);
      expect(await notes.start(), isNotNull);
      return notes;
    }

    expect((await launch()).beginPrompt(now), isTrue);
    expect((await launch()).beginPrompt(now.add(const Duration(days: 6))),
        isFalse);
    final next = await launch();
    expect(next.beginPrompt(now.add(const Duration(days: 7))), isTrue);
    await next.answer(false);
    expect(await CrashNotes(device, device.post, url: url).start(), isNull);
  });

  test('strict wire grammar and frame limits', () {
    expect(CrashNote.parse(utf8.encode(example))!.text, example);
    final max = example
            .replaceFirst('x64', 'arm64')
            .replaceFirst(RegExp('Graphics: .*'), 'Graphics: unknown') +
        '\nother+0x0' * 30;
    expect(CrashNote.parse(ascii.encode(max)), isNotNull);
    for (final bad in invalid()) {
      expect(CrashNote.parse(utf8.encode(bad)), isNull, reason: bad);
    }
  });

  test('invalid files are deleted without display, fallback or submission',
      () async {
    final dir = await Directory.systemTemp.createTemp();
    final provider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Support(dir.path);
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
        appName: 'Test',
        packageName: 'test',
        version: '16.7.1',
        buildNumber: '65',
        buildSignature: '');
    const channel = MethodChannel('dev.milanko.dartpdf/crash_note');
    final calls = <String>[];
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel,
        (call) async {
      calls.add(call.method);
      if (call.method == 'system') {
        return 'System: Windows 10.0.26100.2894, x64\nGraphics: unknown';
      }
      if (call.method == 'event') {
        return [
          'dart_pdf_editor_app.exe',
          '16.6.0.64',
          'unknown',
          'c000041d',
          '0000000000000001'
        ];
      }
      return true;
    });
    addTearDown(() async {
      PathProviderPlatform.instance = provider;
      binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
      await dir.delete(recursive: true);
    });
    final file = File('${dir.path}/crash-note.txt');
    CrashNotes launch() =>
        CrashNotes(WindowsCrashSource(), postCrashNote, url: url);
    expect(await launch().start(), isNull);
    expect(calls, ['system', 'install']);
    for (final bad in invalid()) {
      await file.writeAsBytes(utf8.encode(bad));
      final notes = launch();
      expect(await notes.start(), isNull);
      expect(await notes.answer(true), isNull);
      expect(await file.exists(), isFalse);
    }
    expect(calls, isNot(contains('event')));
    final recovered = await launch().start();
    expect(recovered!.text, contains('16.6.0 (64)'));
    expect(await file.readAsString(), recovered.text);
    expect((await launch().start())!.text, recovered.text);
    expect(calls.where((c) => c == 'event'), hasLength(1));
  });

  test('disabled without a valid HTTPS endpoint', () async {
    final device = _Device();
    for (final bad in [
      '',
      'http://example.invalid',
      'https:',
      'file:///tmp',
      'https://user@host'
    ]) {
      final notes = CrashNotes(device, device.post, url: bad);
      expect(await notes.start(), isNull);
      expect(await notes.answer(true), isNull);
    }
    expect(device.reads, 0);
    expect(device.requests, isEmpty);
    expect(device.deletes, 0);
  });

  test(
      'last 50 answers, first five frames and version/build determine identity',
      () async {
    final device = _Device();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
        'crashNotes.answered', List.generate(50, (i) => '$i'));
    device.text = example + '\nother+0x1' * 4;
    final notes = CrashNotes(device, device.post, url: url);
    expect(await notes.start(), isNotNull);
    expect(await notes.start(), isNull);
    await notes.answer(false);
    expect(prefs.getStringList('crashNotes.answered'), hasLength(50));
    expect(prefs.getStringList('crashNotes.answered')!.last, '48');
    device.text = '${device.text.substring(0, device.text.length - 1)}2';
    expect(await CrashNotes(device, device.post, url: url).start(), isNull);
    device.text = device.text.replaceFirst('(65)', '(66)');
    expect(await CrashNotes(device, device.post, url: url).start(), isNotNull);
  });

  Future<void> open(WidgetTester tester, _Device device) async {
    final notes = CrashNotes(device, device.post, url: url);
    final note = await notes.start();
    await tester
        .pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox())));
    showCrashNote(tester.element(find.byType(Scaffold)), note!, notes.answer);
    await tester.pumpAndSettle();
    expect(device.requests, isEmpty);
  }

  testWidgets('the toolbar decision precedes the crash question',
      (tester) async {
    SharedPreferences.setMockInitialValues({'crashNotes.checked': true});
    final layout = await LayoutChoice.read();
    final prefs = PdfEditingPreferences();
    addTearDown(prefs.dispose);
    final device = _Device();
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final context = tester.element(find.byType(Scaffold));
    layout.attach(context, () => true);
    final done = checkCrashNote(context, layout.afterRestore(prefs), (_) {},
        notes: CrashNotes(device, device.post, url: url));
    await tester.pumpAndSettle();
    expect(find.text('Send'), findsNothing);
    await tester.tap(find.text('Use new layout'));
    await tester.pumpAndSettle();
    expect(find.text('Use new layout'), findsNothing);
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    await done;
  });

  testWidgets('wait for restore and an uncovered route before asking',
      (tester) async {
    final device = _Device()..status = 400;
    final restored = Completer<void>();
    final toasts = <String>[];
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final context = tester.element(find.byType(Scaffold));
    final navigator = Navigator.of(context);
    final done = checkCrashNote(context, restored.future, toasts.add,
        notes: CrashNotes(device, device.post, url: url));
    await tester.pumpAndSettle();
    expect(find.text('Send'), findsNothing);
    navigator.push(MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Settings'))));
    restored.complete();
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Send'), findsNothing);
    navigator.pop();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    await done;
    expect(toasts,
        ["The note couldn't be sent. Check your connection and try again."]);
    expect(device.deletes, 1);
  });

  testWidgets('the complete web note stays left to right in Arabic',
      (tester) async {
    final device = _Device()
      ..text =
          'DartPDF crash note 1\nApp: 1.0.0 (7), Web\nSystem: Web Safari 17\nGraphics: unknown\nStopped: error\nWhere:\nmain.js:1:2';
    final notes = CrashNotes(device, device.post, url: url);
    final note = await notes.start();
    await tester.pumpWidget(const MaterialApp(
        locale: Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: appLocalizationsDelegates,
        home: Scaffold()));
    final context = tester.element(find.byType(Scaffold));
    showCrashNote(context, note!, notes.answer);
    await tester.pumpAndSettle();
    expect(
        find.text(AppLocalizations.of(context)!.crashWebTitle), findsOneWidget);
    expect(Directionality.of(context), TextDirection.rtl);
    final text = find.byType(SelectableText);
    expect(Directionality.of(tester.element(text)), TextDirection.ltr);
    expect(tester.widget<SelectableText>(text).data, device.text);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
  });

  testWidgets('a long note shows a scrollbar and scrolls to its last line',
      (tester) async {
    final device = _Device()
      ..text = [
        example,
        for (var i = 1; i <= 30; i++)
          'flutter_windows.dll+0x${(0x1000 + i).toRadixString(16)}'
      ].join('\n');
    await open(tester, device);
    final bar = find.byType(RawScrollbar);
    expect(tester.widget<RawScrollbar>(bar).thumbVisibility, isTrue);
    expect(
        bar, paints..rrect(color: tester.widget<RawScrollbar>(bar).thumbColor));
    final scroll = tester.widget<RawScrollbar>(bar).controller!;
    expect(scroll.position.maxScrollExtent, greaterThan(0));
    await tester.drag(bar, const Offset(0, -2000));
    await tester.pumpAndSettle();
    expect(scroll.position.extentAfter, 0);
  });

  testWidgets('barrier and Enter do nothing, Escape keeps the file',
      (tester) async {
    final device = _Device();
    await open(tester, device);
    await tester.tapAt(const Offset(1, 1));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('Send'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Send'), findsNothing);
    expect(device.deletes, 0);
    expect(
        (await SharedPreferences.getInstance())
            .getStringList('crashNotes.answered'),
        isNull);
    expect(device.requests, isEmpty);
  });

  testWidgets('decline is local and remembered', (tester) async {
    final device = _Device();
    await open(tester, device);
    await tester.tap(find.text("Don't send"));
    await tester.pumpAndSettle();
    expect(device.requests, isEmpty);
    expect(device.deletes, 1);
    expect(await CrashNotes(device, device.post, url: url).start(), isNull);
  });

  testWidgets(
      'only explicit Send transmits the displayed bytes, including retries',
      (tester) async {
    final device = _Device();
    await open(tester, device);
    final shown =
        tester.widget<SelectableText>(find.byType(SelectableText)).data!;
    expect(shown, example);
    var attempts = 0;
    for (final status in [302, 429, 503, 201]) {
      device.status = status;
      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 12));
      expect(device.requests, hasLength(++attempts));
      expect(device.requests.last, utf8.encode(shown));
      if (status != 201) {
        expect(find.textContaining("couldn't be sent"), findsOneWidget);
        expect(device.deletes, 0);
      }
    }
    expect(device.deletes, 1);
    expect(await CrashNotes(device, device.post, url: url).start(), isNull);
  });

  test('permanent client failure deletes the file', () async {
    final device = _Device()..status = 422;
    final notes = CrashNotes(device, device.post, url: url);
    await notes.start();
    expect(await notes.answer(true), CrashAnswer.rejected);
    expect(device.deletes, 1);
  });
}
