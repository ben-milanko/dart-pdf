import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:package_info_plus/package_info_plus.dart';
import 'package:web/web.dart' as web;

import 'build_channel.dart';
import 'crash_note.dart';
import 'crash_note_browser.dart';

CrashSource get crashSource => _WebCrashSource();

class _WebCrashSource implements CrashSource {
  static const _key = 'dartpdf.crash-note';
  String? _previous;

  @override
  Future<CrashNote?> installAndRead() async {
    final storage = web.window.localStorage;
    _previous = storage.getItem(_key);
    final info = await PackageInfo.fromPlatform();
    final source = kIsNightlyBuild ? 'Nightly' : 'Web';
    final browser = browserVersion(web.window.navigator.userAgent);
    final header =
        'DartPDF crash note 1\nApp: ${info.version} (${info.buildNumber}), $source\nSystem: Web $browser\nGraphics: unknown';
    BrowserCrashCapture(header, (text) => storage.setItem(_key, text))
        .install();
    final saved = _previous;
    if (saved == null) return null;
    final note =
        saved.length <= 4096 ? CrashNote.parse(utf8.encode(saved)) : null;
    if (note == null || !note.isWeb) {
      await delete();
      return null;
    }
    return note;
  }

  @override
  Future<void> delete() async {
    // The page may have recorded a new error while the dialog was open.
    final storage = web.window.localStorage;
    if (storage.getItem(_key) == _previous) storage.removeItem(_key);
  }
}

Future<int> postCrashNote(Uri url, List<int> bytes) async {
  final controller = web.AbortController();
  final timer = Timer(const Duration(seconds: 10), () => controller.abort());
  try {
    final response = await web.window
        .fetch(
            url.toString().toJS,
            web.RequestInit(
              method: 'POST',
              headers: web.Headers()
                ..set('Content-Type', 'text/plain; charset=utf-8'),
              credentials: 'omit',
              referrer: '',
              referrerPolicy: 'no-referrer',
              redirect: 'error',
              signal: controller.signal,
              body: Uint8List.fromList(bytes).toJS,
            ))
        .toDart;
    return response.status;
  } finally {
    timer.cancel();
  }
}
