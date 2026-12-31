@TestOn('browser')
library;

import 'dart:convert';
import 'dart:js_interop';

import 'package:dart_pdf_editor_app/crash_note_browser.dart';
import 'package:dart_pdf_editor_app/crash_note_web.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:web/web.dart' as web;

@JS('window.fetch')
external JSFunction get _fetch;
@JS('window.fetch')
external set _fetch(JSFunction value);

void main() {
  const key = 'dartpdf.crash-note';
  final storage = web.window.localStorage;
  final dispatcher = PlatformDispatcher.instance;
  setUp(() {
    final previous = dispatcher.onError;
    final flutter = FlutterError.onError;
    storage.removeItem(key);
    PackageInfo.setMockInitialValues(
        appName: 'Test',
        packageName: 'test',
        version: '16.7.1',
        buildNumber: '65',
        buildSignature: '');
    addTearDown(() {
      dispatcher.onError = previous;
      FlutterError.onError = flutter;
      storage.removeItem(key);
    });
  });

  test('user agent is reduced to family and major only', () {
    for (final (agent, browser) in [
      ('Chrome/130.0 Safari/537.36 Edg/131.2', 'Edge 131'),
      ('Mozilla/5.0 Firefox/114.0', 'Firefox 114'),
      ('Mozilla/5.0 Version/18.3 Mobile/1 Safari/604', 'Safari 18'),
      ('Mozilla/5.0 CriOS/122.5 Safari/604', 'Chrome 122'),
      ('Unknown private browser', 'Other 0'),
    ]) {
      expect(browserVersion(agent), browser);
    }
  });

  test('only script locations survive, even with URLs and query strings', () {
    final frames = scriptFrames(StackTrace.fromString('''
Error: private.pdf
Error: document.js:4:9
    at printPage (https://example.invalid/Users/Alex/main.dart.js?v=private.pdf:22:34)
run@https://example.invalid/secret/widget.js:1:123
https://example.invalid/private.pdf?redirect=/hidden.js:1:3
    at https://example.invalid/denied-name.js:1:2
    at https://example.invalid/a/1.part.js:44:3
    at https://example.invalid/safe.js:123456789:1
'''));
    expect(frames, ['main.dart.js:22:34', 'widget.js:1:123', '1.part.js:44:3']);
    expect(scriptFrames(StackTrace.fromString('at main.js:1:2\n' * 50)),
        hasLength(32));
  });

  for (final first in ['dispatcher', 'flutter']) {
    test(
        'chain both handlers, retain only the first $first stack for next launch',
        () async {
      var platformCalls = 0, flutterCalls = 0;
      dispatcher.onError = (error, stack) {
        platformCalls++;
        return true;
      };
      FlutterError.onError = (_) {
        flutterCalls++;
      };
      expect(await crashSource.installAndRead(), isNull);
      final error =
          StateError('private.pdf The document contains a private sentence.');
      final stack = StackTrace.fromString(
          'at run (https://private.invalid/Users/Alex/main.dart.js:123:45)');
      FlutterError.onError!(
          FlutterErrorDetails(exception: error, stack: stack, silent: true));
      expect(storage.getItem(key), isNull);
      void platform(StackTrace trace) {
        expect(dispatcher.onError!(error, trace), isTrue);
      }

      void flutter(StackTrace trace) {
        FlutterError
            .onError!(FlutterErrorDetails(exception: error, stack: trace));
      }

      final next = StackTrace.fromString('at another.js:2:3');
      if (first == 'dispatcher') {
        platform(stack);
        flutter(next);
      } else {
        flutter(stack);
        platform(next);
      }
      expect(platformCalls, 1);
      expect(flutterCalls, 2);
      final saved = storage.getItem(key)!;
      expect(saved,
          'DartPDF crash note 1\nApp: 16.7.1 (65), Web\nSystem: Web ${browserVersion(web.window.navigator.userAgent)}\nGraphics: unknown\nStopped: error\nWhere:\nmain.dart.js:123:45');
      final reopened = crashSource;
      expect((await reopened.installAndRead())!.text, saved);
      await reopened.delete();
      expect(storage.getItem(key), isNull);
    });
  }

  test('invalid stored data and errors without usable scripts yield nothing',
      () async {
    storage.setItem(key, 'private.pdf');
    dispatcher.onError = (_, __) => false;
    expect(await crashSource.installAndRead(), isNull);
    expect(
        dispatcher.onError!(
            StateError('message'), StackTrace.fromString('private.pdf')),
        isFalse);
    expect(storage.getItem(key), isNull);
  });

  test('fetch sends exact bytes without credentials, referrer or redirects',
      () async {
    final old = _fetch;
    addTearDown(() => _fetch = old);
    final requests = <web.Request>[];
    _fetch = ((JSString url, web.RequestInit init) {
      requests.add(web.Request(url, init));
      return Future.value(web.Response(null, web.ResponseInit(status: 204)))
          .toJS;
    }).toJS;
    final body = utf8.encode('line one\nline two');
    expect(
        await postCrashNote(Uri.parse('https://example.invalid/notes'), body),
        204);
    final request = requests.single;
    expect(request.method, 'POST');
    expect(request.credentials, 'omit');
    expect(request.referrer, '');
    expect(request.referrerPolicy, 'no-referrer');
    expect(request.redirect, 'error');
    expect(request.headers.get('content-type'), 'text/plain; charset=utf-8');
    expect((await request.arrayBuffer().toDart).toDart.asUint8List(), body);
  });
}
