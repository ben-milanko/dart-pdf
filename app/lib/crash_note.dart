import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

const kCrashNotesUrl = String.fromEnvironment('CRASH_NOTES_URL');

/// One source per launch. Install capture and return at most one validated
/// note from a previous run. Discard invalid input within the source.
abstract interface class CrashSource {
  Future<CrashNote?> installAndRead();
  Future<void> delete();
}

typedef CrashPost = Future<int> Function(Uri url, List<int> body);

/// Only ASCII is legal on the wire. Preserve the exact validated text for
/// display and transmission, including the version of the failed build.
class CrashNote {
  CrashNote._(this.text, this.version, this.build, this.system, this.stopped,
      this.frames, this.fingerprint);
  final String text, version, build, system, stopped, fingerprint;
  final List<String> frames;
  bool get isWeb => system == 'Web';

  static final _app = RegExp(
      r'^App: ([0-9]{1,3}(?:\.[0-9]{1,3}){2}) \(([0-9]{1,6})\), (Microsoft Store|App Store|Google Play|Snap|Flatpak|Direct download|Web|Nightly)$');
  static final _native = RegExp(
      r'^System: (Windows|macOS|Linux|iOS|iPadOS|Android) ([0-9]{1,3}(?:\.[0-9]{1,6}){0,3}), (?:x64|arm64|arm)$');
  static final _browser =
      RegExp(r'^System: Web (Chrome|Edge|Firefox|Safari|Other) [0-9]{1,4}$');
  static final _graphics = RegExp(
      r'^Graphics: ([A-Za-z]+) ([0-9a-f]{4}):[0-9a-f]{4}(?:, driver [0-9]{1,5}(?:\.[0-9]{1,5}){3})?$');
  static final _apple =
      RegExp(r'^Graphics: Apple [AM][0-9]{1,2}(?: (?:Pro|Max|Ultra))?$');
  static final _code = RegExp(r'^[0-9a-f]{8}$');
  static final _signal =
      RegExp(r'^SIG(?:SEGV|BUS|ABRT|ILL|FPE|TRAP|SYS|KILL)$');
  static final _exception = RegExp(
      r'^(?:[a-z][a-z0-9_]{0,30}\.){1,8}[A-Z][A-Za-z0-9]{0,60}(?:Exception|Error)$');
  static final _java = RegExp(r'^[A-Za-z0-9_$.<>]{3,120}:[0-9]{1,6}$');
  static final _js = RegExp(r'^[a-z0-9_.]{1,40}\.js:[0-9]{1,8}:[0-9]{1,8}$');
  static final _offset = RegExp(r'\+0x(?:0|[1-9a-f][0-9a-f]{0,7})$');
  static final _windows = RegExp(r'^[a-z0-9_.-]{1,36}\.(?:dll|exe|drv)$');
  static final _darwin =
      RegExp(r'^(?:[A-Za-z0-9_+-]{1,64}|[A-Za-z0-9_.+-]{1,64}\.dylib)$');
  static final _linux = RegExp(
      r'^(?:dart_pdf_editor_app|[A-Za-z0-9_.+-]{1,64}\.so(?:\.[0-9]{1,4}){0,4})$');
  static final _android = RegExp(
      r'^(?:app_process(?:32|64)|linker(?:64)?|[A-Za-z0-9_.+-]+\.(?:so|odex|oat|apk|jar))$');

  static bool _validGraphics(String line) {
    if (line == 'Graphics: unknown' || _apple.hasMatch(line)) return true;
    final match = _graphics.firstMatch(line);
    if (match == null) return false;
    return match[1] == pciVendor(match[2]!);
  }

  static String pciVendor(String id) => switch (id) {
        '10de' => 'NVIDIA',
        '1002' || '1022' => 'AMD',
        '8086' => 'Intel',
        '5143' || '4d4f' => 'Qualcomm',
        '1414' => 'Microsoft',
        _ => 'Other',
      };

  static String? _system(List<String> lines) {
    if (lines.length < 4 ||
        lines.first != 'DartPDF crash note 1' ||
        !_app.hasMatch(lines[1]) ||
        !_validGraphics(lines[3])) {
      return null;
    }
    if (_browser.hasMatch(lines[2])) return 'Web';
    final match = _native.firstMatch(lines[2]);
    if (match == null ||
        (match[1] == 'Windows' && match[2]!.split('.').length != 4)) {
      return null;
    }
    return match[1];
  }

  static bool validHeader(String text) {
    final lines = text.split('\n');
    return lines.length == 4 && _system(lines) != null;
  }

  static String nativeModule(String system, Object? name) {
    if (name is! String || (system == 'Android' && name.length > 64)) {
      return 'other';
    }
    final rule = switch (system) {
      'Windows' => _windows,
      'Android' => _android,
      'Linux' => _linux,
      _ => _darwin,
    };
    return rule.hasMatch(name) ? name : 'other';
  }

  static bool _matches(String system, String stopped, List<String> frames) {
    if (system == 'Web') {
      return stopped == 'error' && frames.every(_js.hasMatch);
    }
    if (system == 'Android' && _exception.hasMatch(stopped)) {
      return frames.every(_java.hasMatch);
    }
    if (!(system == 'Windows' ? _code : _signal).hasMatch(stopped)) {
      return false;
    }
    for (final frame in frames) {
      final offset = _offset.firstMatch(frame);
      if (offset == null) return false;
      final name = frame.substring(0, offset.start);
      if (name != nativeModule(system, name)) {
        return false;
      }
    }
    return true;
  }

  static CrashNote? parse(List<int> bytes) {
    if (bytes.length > 4096 || bytes.any((b) => b < 0 || b > 127)) return null;
    final text = ascii.decode(bytes);
    final lines = text.split('\n');
    if (lines.length < 7 ||
        lines.length > 38 ||
        lines[5] != 'Where:' ||
        !lines[4].startsWith('Stopped: ')) {
      return null;
    }
    final system = _system(lines);
    final stopped = lines[4].substring(9);
    final frames = lines.sublist(6);
    if (system == null || !_matches(system, stopped, frames)) return null;
    final app = _app.firstMatch(lines[1])!;
    final key = [app[1], app[2], stopped, ...frames.take(5)].join('\n');
    return CrashNote._(
        text,
        app[1]!,
        app[2]!,
        system,
        stopped,
        List.unmodifiable(frames),
        sha256.convert(ascii.encode(key)).toString());
  }
}

enum CrashAnswer { declined, sent, rejected }

class CrashNotes {
  CrashNotes(this.source, this.post, {String url = kCrashNotesUrl})
      : endpoint = Uri.tryParse(url);

  static const _answered = 'crashNotes.answered';
  static const _asked = 'crashNotes.webAsked';
  final CrashSource? source;
  final CrashPost post;
  final Uri? endpoint;
  bool _started = false;
  CrashNote? _pending;
  late final SharedPreferences _prefs;

  Future<CrashNote?> start() async {
    final url = endpoint;
    final device = source;
    if (_started ||
        device == null ||
        url == null ||
        url.scheme != 'https' ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty ||
        url.hasFragment) {
      return null;
    }
    _started = true;
    try {
      final note = await device.installAndRead();
      if (note == null) return null;
      _prefs = await SharedPreferences.getInstance();
      if ((_prefs.getStringList(_answered) ?? []).contains(note.fingerprint)) {
        await device.delete();
        return null;
      }
      return _pending = note;
    } catch (_) {
      return null;
    }
  }

  /// Count an actual prompt, including Escape, not a launch hidden behind
  /// session recovery. A suppressed note stays available for a later visit.
  bool beginPrompt(DateTime now) {
    if (_pending == null) return false;
    if (!_pending!.isWeb) return true;
    final last = _prefs.getInt(_asked);
    if (last != null &&
        now.millisecondsSinceEpoch - last <
            const Duration(days: 7).inMilliseconds) {
      return false;
    }
    _prefs.setInt(_asked, now.millisecondsSinceEpoch).ignore();
    return true;
  }

  Future<CrashAnswer?> answer(bool send) async {
    final note = _pending;
    if (note == null) return null;
    var answer = CrashAnswer.declined;
    if (send) {
      try {
        final status = await post(endpoint!, utf8.encode(note.text));
        if (status >= 200 && status < 300) {
          answer = CrashAnswer.sent;
        } else if (status >= 400 && status < 500 && status != 429) {
          answer = CrashAnswer.rejected;
        } else {
          return null;
        }
      } catch (_) {
        return null;
      }
    }
    _pending = null;
    try {
      final hashes = [note.fingerprint, ...?_prefs.getStringList(_answered)];
      await _prefs.setStringList(_answered, hashes.take(50).toList());
    } catch (_) {
      // Still remove an answered note if preferences are unavailable.
    }
    try {
      await source!.delete();
    } catch (_) {
      // The saved fingerprint also suppresses a leftover file.
    }
    return answer;
  }
}
