@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// pub.dev drops the Web platform tag from a package as soon as one library
/// reachable from its public ones imports a VM-only `dart:` library without a
/// conditional import, even where the web build itself still compiles.
void main() {
  const vmOnly = {'dart:io', 'dart:isolate', 'dart:ffi', 'dart:cli'};
  const webLibraries = {
    'dart.library.js_interop',
    'dart.library.html',
    'dart.library.js_util',
    'dart.library.ui',
    'dart.library.ui_web',
  };
  // The packages that promise web support, by their directory here.
  const packages = [
    'pdf_cos',
    'pdf_document',
    'pdf_graphics',
    'dart_pdf_editor',
    'dart_pdf_editor_assets',
    'dart_pdf_editor_flutter_gpu',
    'dart_pdf_optimizer',
    'dart_pdf_printing',
    'dart_pdf_tabs',
    'pdf_ocr_vlm',
  ];
  final directive = RegExp(
      r"^(?:import|export|part)\s+(?!of\b)'([^']+)'((?:\s+if\s*\([^)]*\)\s*'[^']+')*)",
      multiLine: true);
  final condition = RegExp(r"if\s*\(\s*([\w.]+)[^)]*\)\s*'([^']+)'");

  /// Where the directive goes on the web: the first true condition wins.
  String webTarget(RegExpMatch match) {
    for (final c in condition.allMatches(match.group(2)!)) {
      if (webLibraries.contains(c.group(1))) return c.group(2)!;
    }
    return match.group(1)!;
  }

  test('no public library reaches a VM-only dart: library on the web', () {
    final problems = <String>[];
    for (final package in packages) {
      final lib = Directory('../$package/lib').absolute.uri;
      final queue = [
        for (final entry in Directory.fromUri(lib).listSync())
          if (entry is File && entry.path.endsWith('.dart')) entry.absolute.uri,
      ];
      expect(queue, isNotEmpty, reason: package);
      final seen = <Uri>{...queue};
      while (queue.isNotEmpty) {
        final file = queue.removeLast();
        final source = File.fromUri(file).readAsStringSync();
        for (final match in directive.allMatches(source)) {
          final target = webTarget(match);
          if (vmOnly.contains(target)) {
            final path = file.path.substring(lib.path.length);
            problems.add('$package/lib/$path imports $target');
          }
          if (target.startsWith('dart:') || target.startsWith('package:')) {
            continue;
          }
          final next = file.resolve(target);
          if (seen.add(next)) queue.add(next);
        }
      }
    }
    expect(problems, isEmpty);
  });
}
