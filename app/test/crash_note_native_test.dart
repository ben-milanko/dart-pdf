import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dart_pdf_editor_app/crash_note_native.dart';
import 'package:dart_pdf_editor_app/crash_note_sources.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

const header =
    'DartPDF crash note 1\nApp: 16.7.1 (65), Google Play\nSystem: Android 15, arm64\nGraphics: unknown';
const secret = '/home/ExampleUser/Confidential.pdf';

class _Support extends PathProviderPlatform {
  _Support(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

List<int> _var(int n) => n < 128 ? [n] : [(n & 127) | 128, ..._var(n >> 7)];
List<int> _number(int field, int n) => [..._var(field << 3), ..._var(n)];
List<int> _message(int field, List<int> bytes) =>
    [..._var((field << 3) | 2), ..._var(bytes.length), ...bytes];
List<int> _string(int field, String text) => _message(field, utf8.encode(text));

Uint8List _tombstone() {
  List<int> frame(int offset, String path) => _message(4, [
        ..._number(1, offset),
        ..._number(2, 0xdeadbeef),
        ..._string(4, 'privateFunction'),
        ..._string(6, path)
      ]);
  List<int> thread(int tid, List<int> frames) => _message(16, [
        ..._message(2, [
          ..._number(1, tid),
          ..._string(2, secret),
          ..._message(3, _string(1, 'register-marker')),
          ..._message(5, [
            ..._string(2, secret),
            ..._message(4, [0xff, ...utf8.encode('memory dump')])
          ]),
          ...frames,
        ]),
        ..._number(1, tid)
      ]);
  return Uint8List.fromList([
    ..._string(2, 'fingerprint'),
    ..._string(9, secret),
    ..._message(10, _number(1, 11)),
    ..._string(14, 'abort message $secret'),
    ...thread(123, frame(22, 'unrelated.so')),
    ...thread(42, [
      ...frame(0xabc, '/home/ExampleUser/base.apk!libreader.so'),
      ...frame(0x34, secret),
      ...frame(5, '/system/bin/linker64')
    ]),
    ..._message(1000, [0xff, 0xfd]),
    ..._number(6, 42),
  ]);
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('dev.milanko.dartpdf/crash_note');
  const diagnostic = {
    'version': '16.6.0',
    'build': '64',
    'os': 'iPhone OS 17.2.1 (21C66)',
    'signal': 10,
    'exception': 1,
    'frames': [
      ['Runner', 0x1234],
      ['libobjc.A.dylib', 10],
      [secret, 22]
    ],
    'ignored': secret,
  };

  test('MetricKit projection preserves the crashed version and text offsets',
      () {
    final note = metricKitNote(diagnostic,
        platform: 'iPadOS',
        arch: 'arm64',
        source: 'App Store',
        graphics: 'Apple M2')!;
    expect(note.text,
        'DartPDF crash note 1\nApp: 16.6.0 (64), App Store\nSystem: iPadOS 17.2.1, arm64\nGraphics: Apple M2\nStopped: SIGBUS\nWhere:\nRunner+0x1234\nlibobjc.A.dylib+0xa\nother+0x16');
    expect(
        metricKitNote({...diagnostic, 'version': secret},
            platform: 'iOS',
            arch: 'arm64',
            source: 'App Store',
            graphics: 'unknown'),
        isNull);
    expect(
        metricKitNote({...diagnostic, 'signal': null},
                platform: 'macOS',
                arch: 'x64',
                source: 'Direct download',
                graphics: 'unknown')!
            .stopped,
        'SIGSEGV');
    expect(nativeVersion('6.8.0-1024-generic'), '6.8.0');
  });

  test(
      'late MetricKit delivery can replace a displayed note without being deleted',
      () async {
    SharedPreferences.setMockInitialValues({});
    final messenger = binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        channel, (call) async => {'platform': 'macOS', 'graphics': 'Apple M3'});
    addTearDown(() {
      channel.setMethodCallHandler(null);
      messenger.setMockMethodCallHandler(channel, null);
    });
    Future<void> deliver(Map<String, Object> fields) async {
      await messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(MethodCall('diagnostic', fields)),
          (_) {});
    }

    final source = AppleCrashSource();
    final first = source.installAndRead();
    await pumpEventQueue();
    await deliver(diagnostic);
    expect((await first)!.version, '16.6.0');
    await deliver({...diagnostic, 'version': '16.7.1'});
    await source.delete();
    expect((await AppleCrashSource().installAndRead())!.version, '16.7.1');
  });

  test('only crashing tid and relative offsets survive the protobuf', () {
    final note = tombstoneNote(header, _tombstone())!;
    expect(note.text,
        '$header\nStopped: SIGSEGV\nWhere:\nlibreader.so+0xabc\nother+0x34\nlinker64+0x5');
  });

  test('truncated, oversized and random protobuf inputs fail quietly', () {
    final bytes = _tombstone();
    for (var n = 0; n < bytes.length; n++) {
      expect(tombstoneNote(header, Uint8List.sublistView(bytes, 0, n)), isNull);
    }
    expect(tombstoneNote(header, Uint8List(maxTombstoneBytes + 1)), isNull);
    final random = Random(751);
    for (var i = 0; i < 500; i++) {
      final junk = Uint8List.fromList(
          List.generate(random.nextInt(512), (_) => random.nextInt(256)));
      expect(tombstoneNote(header, junk), isNull);
    }
  });

  test('Java records accept only the class and class.method:line', () {
    const stack = 'java.lang.IllegalStateException\nexample.Reader.open:17';
    expect(javaCrashNote(header, ascii.encode(stack))!.frames,
        ['example.Reader.open:17']);
    expect(javaCrashNote(header, ascii.encode('$stack\n$secret')), isNull);
    expect(
        javaCrashNote(
            header,
            ascii.encode(
                'java.lang.RuntimeException: $secret\nexample.Reader.open:17')),
        isNull);
  });

  test('Android native exit uses the previous launch before an upgrade',
      () async {
    final dir = await Directory.systemTemp.createTemp();
    final old = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Support(dir.path);
    SharedPreferences.setMockInitialValues({
      'crashNotes.androidSession': ['100', header]
    });
    PackageInfo.setMockInitialValues(
        appName: 'Test',
        packageName: 'test',
        version: '17.0.0',
        buildNumber: '70',
        buildSignature: '');
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel,
        (call) async {
      if (call.method == 'install') return '16';
      expect(call.arguments['since'], 100);
      return _tombstone();
    });
    addTearDown(() async {
      binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
      PathProviderPlatform.instance = old;
      await dir.delete(recursive: true);
    });
    final source = AndroidCrashSource();
    final note = await source.installAndRead();
    expect(note!.text, startsWith(header));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('crashNotes.androidSession')!.last,
        contains('17.0.0 (70)'));
    expect(dir.listSync(), hasLength(1));
    expect(await File('${dir.path}/crash-note.txt').readAsString(), note.text);
    await source.delete();
  });
}
