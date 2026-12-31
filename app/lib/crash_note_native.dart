import 'dart:convert';
import 'dart:typed_data';

import 'crash_note.dart';

String? crashSignal(int? number, {bool darwin = false}) => switch (number) {
      4 => 'SIGILL',
      5 => 'SIGTRAP',
      6 => 'SIGABRT',
      7 when !darwin => 'SIGBUS',
      8 => 'SIGFPE',
      9 => 'SIGKILL',
      10 when darwin => 'SIGBUS',
      11 => 'SIGSEGV',
      12 when darwin => 'SIGSYS',
      31 when !darwin => 'SIGSYS',
      _ => null,
    };

String? nativeVersion(String value) => RegExp(
        r'^(?:(?:macOS|Mac OS X|OS X|iPhone OS|iOS|iPadOS|Version) )?([0-9]{1,3}(?:\.[0-9]{1,6}){0,3})(?![.0-9])')
    .firstMatch(value)?[1];

CrashNote? nativeNote(String header, String? stopped, List<String> frames) {
  if (stopped == null || frames.isEmpty || !CrashNote.validHeader(header)) {
    return null;
  }
  final text =
      '$header\nStopped: $stopped\nWhere:\n${frames.take(32).join('\n')}';
  return CrashNote.parse(utf8.encode(text));
}

/// The runner projects only the crashing stack. The offsets are relative to
/// the Mach-O text segment, never absolute instruction pointers.
CrashNote? metricKitNote(Map<Object?, Object?> event,
    {required String platform,
    required String arch,
    required String source,
    required String graphics}) {
  final version = event['version'], build = event['build'], os = event['os'];
  final stack = event['frames'];
  if (version is! String ||
      build is! String ||
      os is! String ||
      stack is! List) {
    return null;
  }
  final system = nativeVersion(os);
  if (system == null) return null;
  final signal = event['signal'];
  final stopped = signal is int
      ? crashSignal(signal, darwin: true)
      : switch (event['exception']) {
          1 => 'SIGSEGV',
          2 => 'SIGILL',
          3 => 'SIGFPE',
          6 => 'SIGTRAP',
          10 => 'SIGABRT',
          _ => null,
        };
  final frames = <String>[];
  for (final pair in stack.take(32)) {
    if (pair is! List || pair.length != 2) continue;
    final offset = pair[1];
    if (offset is! int || offset < 0 || offset > 0xffffffff) continue;
    final name = CrashNote.nativeModule(platform, pair[0]);
    frames.add('$name+0x${offset.toRadixString(16)}');
  }
  return nativeNote(
      'DartPDF crash note 1\nApp: $version ($build), $source\nSystem: $platform $system, $arch\nGraphics: $graphics',
      stopped,
      frames);
}

CrashNote? javaCrashNote(String header, List<int> bytes) {
  if (bytes.length > 4096 || bytes.any((b) => b > 127)) return null;
  final lines = ascii.decode(bytes).split('\n');
  if (lines.length < 2 || lines.length > 33) return null;
  return nativeNote(header, lines.first, lines.sublist(1));
}

// debuggerd/proto/tombstone.proto. Explicit descent only: Tombstone ->
// map entry -> crashing Thread -> BacktraceFrame. No generic object tree.
const maxTombstoneBytes = 4 * 1024 * 1024;

CrashNote? tombstoneNote(String header, Uint8List bytes) {
  if (bytes.length > maxTombstoneBytes) return null;
  try {
    int? tid, signal;
    for (final field in _Fields(bytes)) {
      if (field.tag == 6) tid = field.number;
      if (field.tag == 10 && field.data != null) {
        for (final s in _Fields(field.data!)) {
          if (s.tag == 1) signal = s.number;
        }
      }
    }
    if (tid == null ||
        tid <= 0 ||
        tid > 0xffffffff ||
        crashSignal(signal) == null) {
      return null;
    }
    for (final field in _Fields(bytes)) {
      if (field.tag != 16 || field.data == null) continue;
      int? key;
      Uint8List? thread;
      for (final member in _Fields(field.data!)) {
        if (member.tag == 1) key = member.number;
        if (member.tag == 2) thread = member.data;
      }
      if (key != tid || thread == null) continue;
      final frames = <String>[];
      for (final item in _Fields(thread)) {
        if (item.tag != 4 || item.data == null) continue;
        // Zero-valued proto3 scalars can be omitted.
        int? offset = 0;
        Uint8List? file;
        for (final frame in _Fields(item.data!)) {
          if (frame.tag == 1) offset = frame.number;
          if (frame.tag == 6) file = frame.data;
        }
        if (offset == null || offset < 0 || offset > 0xffffffff) continue;
        var name = 'other';
        if (file != null) {
          var start = file.length;
          while (start > 0 && file[start - 1] != 47 && file[start - 1] != 33) {
            start--;
            if (file.length - start > 64) break;
          }
          if (file.length - start <= 64) {
            name = CrashNote.nativeModule('Android',
                ascii.decode(file.sublist(start), allowInvalid: true));
          }
        }
        frames.add('$name+0x${offset.toRadixString(16)}');
        if (frames.length == 32) break;
      }
      return nativeNote(header, crashSignal(signal), frames);
    }
  } on FormatException {
    return null;
  }
  return null;
}

typedef _Field = ({int tag, int? number, Uint8List? data});

class _Fields extends Iterable<_Field> {
  _Fields(this.bytes);
  final Uint8List bytes;

  @override
  Iterator<_Field> get iterator => _read().iterator;

  Iterable<_Field> _read() sync* {
    var pos = 0;
    int varint() {
      var value = 0;
      for (var shift = 0; shift <= 63; shift += 7) {
        if (pos >= bytes.length) throw const FormatException();
        final b = bytes[pos++];
        if (shift == 63 && b > 1) throw const FormatException();
        value |= (b & 127) << shift;
        if (b < 128) return value;
      }
      throw const FormatException();
    }

    var count = 0;
    while (pos < bytes.length) {
      final key = varint();
      if (key < 8 || key > 0xffffffff || ++count > 65536) {
        throw const FormatException();
      }
      final tag = key >> 3;
      final wire = key & 7;
      if (wire == 0) {
        yield (tag: tag, number: varint(), data: null);
        continue;
      }
      final size = switch (wire) {
        1 => 8,
        2 => varint(),
        5 => 4,
        _ => throw const FormatException()
      };
      if (size < 0 || size > bytes.length - pos) throw const FormatException();
      if (wire == 2) {
        yield (
          tag: tag,
          number: null,
          data: Uint8List.sublistView(bytes, pos, pos + size)
        );
      }
      pos += size;
    }
  }
}
