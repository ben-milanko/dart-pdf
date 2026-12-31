import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'crash_note.dart';

String browserVersion(String agent) {
  for (final entry in {
    'Edge': r'Edg(?:e|A|iOS)?',
    'Firefox': r'(?:Firefox|FxiOS)',
    'Chrome': r'(?:Chrome|CriOS)',
    if (agent.contains('Safari/')) 'Safari': 'Version',
  }.entries) {
    final major =
        RegExp('(?:^| )${entry.value}/([0-9]{1,4})(?![0-9])').firstMatch(agent);
    if (major != null) return '${entry.key} ${major[1]}';
  }
  return 'Other 0';
}

/// Require a complete script location at the end of a stack frame. Taking
/// the path before the query also prevents a query value posing as a script.
final _location = RegExp(
    r'^(?:at (?:[^()]*\()?|[^\s@]*@)?((?:https?://[^\s()]+/)?[a-z0-9_.]{1,40}\.js(?:[?#][^\s()]*)?):([0-9]{1,8}):([0-9]{1,8})\)?$');
final _script = RegExp(r'^[a-z0-9_.]{1,40}\.js$');

List<String> scriptFrames(StackTrace stack) {
  final frames = <String>[];
  for (final line in const LineSplitter().convert(stack.toString())) {
    final match = _location.firstMatch(line.trim());
    if (match == null) continue;
    final path = match[1]!.split(RegExp('[?#]')).first;
    final script = path.substring(path.lastIndexOf('/') + 1);
    if (!_script.hasMatch(script)) continue;
    frames.add('$script:${match[2]}:${match[3]}');
    if (frames.length == 32) break;
  }
  return frames;
}

/// No error object, exception type or message is passed to storage. Forward
/// every error to the handlers the host already installed, even after capture.
class BrowserCrashCapture {
  BrowserCrashCapture(this.header, this.save);
  final String header;
  final void Function(String) save;
  bool _seen = false;

  void record(StackTrace? stack) {
    if (_seen) return;
    _seen = true;
    if (stack == null) return;
    try {
      final frames = scriptFrames(stack);
      if (frames.isEmpty) return;
      final note = CrashNote.parse(
          utf8.encode('$header\nStopped: error\nWhere:\n${frames.join('\n')}'));
      if (note == null || !note.isWeb) return;
      save(note.text);
    } catch (_) {
      // Storage can be disabled. Never disrupt error handling.
    }
  }

  void install() {
    final dispatcher = PlatformDispatcher.instance;
    final previous = dispatcher.onError;
    dispatcher.onError = (error, stack) {
      record(stack);
      return previous?.call(error, stack) ?? false;
    };
    final flutter = FlutterError.onError;
    FlutterError.onError = (details) {
      if (!details.silent) record(details.stack);
      flutter?.call(details);
    };
  }
}
