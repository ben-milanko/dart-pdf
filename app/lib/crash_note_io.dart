import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'build_channel.dart';
import 'crash_note.dart';
import 'crash_note_event.dart';
import 'crash_note_sources.dart';
import 'update_distribution_io.dart';

CrashSource? get crashSource {
  if (Platform.isWindows) return WindowsCrashSource();
  if (Platform.isMacOS || Platform.isIOS) return AppleCrashSource();
  if (Platform.isAndroid) return AndroidCrashSource();
  if (Platform.isLinux) return LinuxCrashSource();
  return null;
}

class WindowsCrashSource implements CrashSource {
  static const _channel = MethodChannel('dev.milanko.dartpdf/crash_note');
  static const _checked = 'crashNotes.checked';
  late final File _file;

  @override
  Future<CrashNote?> installAndRead() async {
    final dir = await getApplicationSupportDirectory();
    _file = File('${dir.path}/crash-note.txt');
    final prefs = await SharedPreferences.getInstance();
    final since = prefs.getInt(_checked);
    final until = DateTime.now().millisecondsSinceEpoch;
    await prefs.setInt(_checked, until);
    final info = await PackageInfo.fromPlatform();
    final source = kIsNightlyBuild
        ? 'Nightly'
        : defaultStoreManagedUpdateChannel
            ? 'Microsoft Store'
            : 'Direct download';
    final system = await _channel.invokeMethod<String>('system');
    final current =
        'DartPDF crash note 1\nApp: ${info.version} (${info.buildNumber}), $source\n$system';
    if (CrashNote.validHeader(current)) {
      await _channel.invokeMethod<bool>(
          'install', {'path': _file.path, 'header': current});
    }
    if (await _file.exists()) {
      final bytes = <int>[];
      await for (final chunk in _file.openRead(0, 4097)) {
        bytes.addAll(chunk);
      }
      final note = CrashNote.parse(bytes);
      if (note?.system != 'Windows') {
        await delete();
        return null;
      }
      return note;
    }
    if (since == null || system == null) return null;
    // Only poll for completion of this single local lookup. No network work
    // starts here. A fail-fast note must survive Escape just like a file.
    for (var i = 0; i < 50; i++) {
      final event = await _channel.invokeListMethod<String>(
          'event', i == 0 ? {'since': since, 'until': until} : null);
      if (event != null) {
        final text = windowsEventNote(event, source, system);
        if (text == null) return null;
        final bytes = utf8.encode(text);
        final note = CrashNote.parse(bytes);
        if (note?.system != 'Windows') return null;
        await _file.writeAsBytes(bytes, flush: true);
        return note;
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    return null;
  }

  @override
  Future<void> delete() async {
    await _file.delete();
  }
}

Future<int> postCrashNote(Uri url, List<int> body) async {
  final client = HttpClient()..userAgent = 'DartPDF';
  try {
    return await (() async {
      final request = await client.postUrl(url);
      request.followRedirects = false;
      request.headers.contentType =
          ContentType('text', 'plain', charset: 'utf-8');
      request.contentLength = body.length;
      request.add(body);
      return (await request.close()).statusCode;
    })()
        .timeout(const Duration(seconds: 10));
  } finally {
    client.close(force: true);
  }
}
