// Host side of the sandboxed Mac screenshot build. Run from app/ after
// building tool/screenshots_main.dart, with the raw output directory as argv[0].
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:image/image.dart' as img;

const _scenes = [
  '01-free',
  '02-private',
  '03-sign',
  '04-fill',
  '05-redact',
  '06-merge',
  '07-markup',
  '08-dark',
];

void checkFrame(String name, Uint8List bytes, Set<String> hashes) {
  final frame = img.decodePng(bytes);
  if (frame == null || frame.width != 2880 || frame.height != 2080) {
    throw StateError('$name must be a 2880 × 2080 PNG');
  }
  final colors = <int>{};
  for (var y = 40; y < frame.height; y += 20) {
    for (var x = 20; x < frame.width; x += 20) {
      final p = frame.getPixel(x, y);
      colors.add(p.r.toInt() << 16 | p.g.toInt() << 8 | p.b.toInt());
    }
  }
  if (colors.length < 20) throw StateError('$name appears blank');
  if (!hashes.add(sha256.convert(bytes).toString())) {
    throw StateError('$name duplicates another scene');
  }
}

Future<void> _waitFor(File marker) async {
  final deadline = DateTime.now().add(const Duration(seconds: 90));
  while (!await marker.exists()) {
    if (DateTime.now().isAfter(deadline)) {
      throw TimeoutException('Missing ${marker.path}');
    }
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
}

Future<void> main(List<String> args) async {
  final output = Directory(args.single);
  final app = await Process.start(
    'build/macos/Build/Products/Debug/DartPDF.app/Contents/MacOS/DartPDF',
    const [],
    environment: {'DARTPDF_SHOT_SIGNAL_DIR': 'auto'},
  );
  final directory = Completer<String>();
  const marker = '@@SHOT_DIR@@ ';
  app.stdout
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .listen((line) {
    stdout.writeln(line);
    if (line.startsWith(marker) && !directory.isCompleted) {
      directory.complete(line.substring(marker.length));
    }
  });
  app.stderr.listen(stderr.add);
  try {
    final path = await directory.future.timeout(const Duration(seconds: 90));
    final hashes = <String>{};
    final frames = <String, Uint8List>{};
    for (final name in _scenes) {
      await _waitFor(File('$path/$name.ready'));
      await File('$path/$name.capture').create();
      await _waitFor(File('$path/$name.captured'));
      final bytes = await File('$path/$name.png').readAsBytes();
      checkFrame(name, bytes, hashes);
      frames[name] = bytes;
      stdout.writeln('Verified $name at 2880x2080');
    }
    // Publish only complete sets, never a mix of old and new scenes.
    await output.create(recursive: true);
    for (final entry in frames.entries) {
      await File('${output.path}/${entry.key}.png').writeAsBytes(entry.value);
    }
  } finally {
    app.kill();
    await app.exitCode.timeout(const Duration(seconds: 10), onTimeout: () {
      app.kill(ProcessSignal.sigkill);
      return app.exitCode;
    });
  }
}
