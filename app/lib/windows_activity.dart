import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Coarse milestones only. Never pass file names, keystrokes, document
/// content, queue names or command-line arguments to this channel.
enum WindowsActivity {
  startup,
  openDocument,
  editDocument,
  saveDocument,
  exportImage,
  reduceFileSize,
  signDocument,
  printPreview,
  print,
  manualOcr,
  automaticOcr,
  openOcrResult,
}

/// A single overwritten record, including after a normal exit. Compare the
/// timestamp with the Windows event before interpreting it (#1368).
class WindowsActivityRecord {
  const WindowsActivityRecord(this.activity, this.time, this.disableImpeller);

  final WindowsActivity activity;
  final DateTime time;
  final bool disableImpeller;

  String get rendererRequest =>
      disableImpeller ? 'Disable Impeller' : 'Default';

  String encode() =>
      'v1;${time.millisecondsSinceEpoch};${activity.name};${disableImpeller ? 1 : 0}';

  static WindowsActivityRecord? parse(String? value) {
    if (value == null) return null;
    final fields = value.split(';');
    if (fields.length != 4 || fields[0] != 'v1') return null;
    final ms = int.tryParse(fields[1]);
    if (ms == null || ms <= 0 || ms > 8640000000000000) return null;
    final activity = WindowsActivity.values
        .where((entry) => entry.name == fields[2])
        .firstOrNull;
    if (activity == null || !const {'0', '1'}.contains(fields[3])) return null;
    return WindowsActivityRecord(activity,
        DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true), fields[3] == '1');
  }

  Map<String, Object> toJson() => {
        'activity': activity.name,
        'time': time.toUtc().toIso8601String(),
        'rendererRequest': rendererRequest,
      };
}

class WindowsActivityJournal {
  static const _channel = MethodChannel('dev.milanko.dartpdf/activity');
  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
  static bool _disableImpeller = false;

  static void start(List<String> args) {
    if (!supported) return;
    _disableImpeller = args.contains('--disable-impeller');
    record(WindowsActivity.startup);
  }

  static void record(WindowsActivity activity) {
    if (!supported) return;
    final record =
        WindowsActivityRecord(activity, DateTime.now(), _disableImpeller);
    // Never block editor actions on diagnostics. The runner handles messages
    // in order and captures the previous session before Dart starts writing.
    _channel.invokeMethod<void>('record', record.encode()).ignore();
  }

  static Future<WindowsActivityRecord?> previous() async {
    if (!supported) return null;
    try {
      return WindowsActivityRecord.parse(
          await _channel.invokeMethod<String>('previous'));
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}
