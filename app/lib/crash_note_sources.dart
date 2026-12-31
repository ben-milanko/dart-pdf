import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'build_channel.dart';
import 'crash_note.dart';
import 'crash_note_native.dart';
import 'update_distribution_io.dart';

const _channel = MethodChannel('dev.milanko.dartpdf/crash_note');

String get _arch => switch (Abi.current()) {
      Abi.androidArm || Abi.linuxArm || Abi.iosArm => 'arm',
      Abi.androidArm64 ||
      Abi.iosArm64 ||
      Abi.macosArm64 ||
      Abi.linuxArm64 =>
        'arm64',
      Abi.androidX64 || Abi.iosX64 || Abi.macosX64 || Abi.linuxX64 => 'x64',
      _ => 'unknown',
    };

String _header(
        PackageInfo info, String source, String system, String graphics) =>
    'DartPDF crash note 1\nApp: ${info.version} (${info.buildNumber}), ${kIsNightlyBuild ? "Nightly" : source}\nSystem: $system, $_arch\nGraphics: $graphics';

/// A persisted note survives Escape. A later delivery may replace the file
/// while the old prompt is still visible, so acknowledge only its own text.
class AppleCrashSource implements CrashSource {
  static const _key = 'crashNotes.apple';
  late final SharedPreferences _prefs;
  final _next = Completer<CrashNote?>();
  String? _shown;

  @override
  Future<CrashNote?> installAndRead() async {
    _prefs = await SharedPreferences.getInstance();
    final source = kIsNightlyBuild
        ? 'Nightly'
        : Platform.isIOS || defaultStoreManagedUpdateChannel
            ? 'App Store'
            : 'Direct download';
    final device = Completer<Map<String, String>>();
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'diagnostic' || call.arguments is! Map) return false;
      final system = await device.future;
      final note = metricKitNote(call.arguments as Map<Object?, Object?>,
          platform: system['platform']!,
          arch: _arch,
          source: source,
          graphics: system['graphics'] ?? 'unknown');
      if (note == null) return false;
      if (_prefs.getString(_key) != note.text &&
          !await _prefs.setString(_key, note.text)) {
        return false;
      }
      if (!_next.isCompleted) {
        _shown = note.text;
        _next.complete(note);
      }
      return true;
    });
    final system = await _channel.invokeMapMethod<String, String>('install');
    if (system == null ||
        !const {'macOS', 'iOS', 'iPadOS'}.contains(system['platform'])) {
      _channel.setMethodCallHandler(null);
      return null;
    }
    device.complete(system);
    final saved = _prefs.getString(_key);
    if (saved != null) {
      final note =
          saved.length <= 4096 ? CrashNote.parse(utf8.encode(saved)) : null;
      if (note == null || note.system != system['platform']) {
        await _prefs.remove(_key);
      } else {
        _shown = saved;
        _next.complete(note);
      }
    }
    // MetricKit usually delivers right after launch, but it can take hours.
    // A late note is already saved, so it waits for the next launch instead
    // of opening a dialog over someone's work.
    return _next.future.timeout(const Duration(seconds: 10), onTimeout: () {
      if (!_next.isCompleted) _next.complete(null);
      return null;
    });
  }

  @override
  Future<void> delete() async {
    if (_prefs.getString(_key) == _shown) await _prefs.remove(_key);
  }
}

abstract class _FileSource implements CrashSource {
  late final File file;
  Future<void> prepare() async {
    file =
        File('${(await getApplicationSupportDirectory()).path}/crash-note.txt');
  }

  Future<CrashNote?> pending(String system) async {
    if (!await file.exists()) return null;
    final bytes = await file.openRead(0, 4097).expand((b) => b).toList();
    final note = CrashNote.parse(bytes);
    if (note != null && note.system == system) return note;
    await delete();
    return null;
  }

  @override
  Future<void> delete() async {
    await file.delete();
  }
}

class AndroidCrashSource extends _FileSource {
  static const _session = 'crashNotes.androidSession';

  @override
  Future<CrashNote?> installAndRead() async {
    await prepare();
    final java = File('${file.path}.java');
    final prefs = await SharedPreferences.getInstance();
    final previous = prefs.getStringList(_session);
    final until = DateTime.now().millisecondsSinceEpoch;
    final info = await PackageInfo.fromPlatform();
    final release =
        await _channel.invokeMethod<String>('install', {'path': java.path});
    final source = info.installerStore == 'com.android.vending'
        ? 'Google Play'
        : 'Direct download';
    final header = _header(
        info, source, 'Android ${nativeVersion(release ?? "")}', 'unknown');
    // ApplicationExitInfo has no version. Commit one checkpoint containing
    // both time and header, including OS and installer, before the lookup.
    await prefs.setStringList(_session, ['$until', header]);
    final saved = await pending('Android');
    final since = previous?.length == 2 ? int.tryParse(previous!.first) : null;
    CrashNote? note;
    if (await java.exists()) {
      if (since != null &&
          (await java.lastModified()).millisecondsSinceEpoch >= since) {
        note = javaCrashNote(previous!.last,
            await java.openRead(0, 4097).expand((b) => b).toList());
      }
      await java.delete();
    }
    if (note == null && since != null) {
      final trace = await _channel
          .invokeMethod<Uint8List>('exit', {'since': since, 'until': until});
      if (trace != null) note = tombstoneNote(previous!.last, trace);
    }
    if (note == null || note.system != 'Android') return saved;
    await file.writeAsString(note.text, flush: true);
    return note;
  }
}

class LinuxCrashSource extends _FileSource {
  @override
  Future<CrashNote?> installAndRead() async {
    await prepare();
    final info = await PackageInfo.fromPlatform();
    final env = Platform.environment;
    final source = env.containsKey('SNAP')
        ? 'Snap'
        : env.containsKey('FLATPAK_ID')
            ? 'Flatpak'
            : 'Direct download';
    final kernel =
        nativeVersion(await File('/proc/sys/kernel/osrelease').readAsString());
    final header = _header(info, source, 'Linux $kernel', await _graphics());
    if (CrashNote.validHeader(header)) {
      await _channel
          .invokeMethod<void>('install', {'path': file.path, 'header': header});
    }
    return pending('Linux');
  }

  Future<String> _graphics() async {
    try {
      await for (final card
          in Directory('/sys/class/drm').list(followLinks: false)) {
        if (!RegExp(r'/card[0-9]+$').hasMatch(card.path)) continue;
        Future<String?> id(String name) async {
          final text = await File('${card.path}/device/$name').readAsString();
          return RegExp(r'^0x([0-9a-f]{4})$')
              .firstMatch(text.trim().toLowerCase())?[1];
        }

        try {
          final vendor = await id('vendor'), device = await id('device');
          if (vendor != null && device != null) {
            return '${CrashNote.pciVendor(vendor)} $vendor:$device';
          }
        } on FileSystemException {
          // Integrated or virtual devices may have no PCI identifiers.
        }
      }
    } on FileSystemException {
      // No readable DRM devices.
    }
    return 'unknown';
  }
}
