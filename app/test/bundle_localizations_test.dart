import 'dart:io';

import 'package:dart_pdf_editor_app/l10n/app_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

// Read the flat file, group, target and phase records by id. Xcode's
// display comments can say "in Resources" even for an orphaned build file.
Set<String> _entries(String source, String key) {
  final list =
      RegExp('$key\\s*=\\s*\\(([^)]*)\\)').firstMatch(source)!.group(1)!;
  return list
      .split(',')
      .map((s) => s.trim().replaceAll('"', ''))
      .where((s) => s.isNotEmpty)
      .toSet();
}

void _checkResources(String platform, Set<String> locales) {
  final project = File('$platform/Runner.xcodeproj/project.pbxproj')
      .readAsStringSync()
      .replaceAll(RegExp(r'/\*.*?\*/'), '');
  expect(_entries(project, 'knownRegions'), containsAll({'Base', ...locales}));
  final objects = {
    for (final match in RegExp(r'([A-F0-9]{24})\s*=\s*\{\s*(isa = [^{}]*)\};')
        .allMatches(project))
      match.group(1)!: match.group(2)!,
  };
  final runner = objects.values.singleWhere((s) =>
      s.contains('isa = PBXNativeTarget;') && s.contains('name = Runner;'));
  final resources = _entries(runner, 'buildPhases')
      .map((id) => objects[id])
      .nonNulls
      .singleWhere((s) => s.contains('isa = PBXResourcesBuildPhase;'));
  final group = _entries(resources, 'files')
      .map((id) => RegExp(r'fileRef = ([A-F0-9]{24})')
          .firstMatch(objects[id]!)
          ?.group(1))
      .map((id) => objects[id])
      .nonNulls
      .singleWhere((s) =>
          s.contains('isa = PBXVariantGroup;') &&
          s.contains('name = InfoPlist.strings;'));
  // The macOS Resources group points one level above Runner. Its
  // variant groups restore that path, just like MainMenu.xib.
  if (platform == 'macos') expect(group, contains('path = Runner;'));
  final variants =
      _entries(group, 'children').map((id) => objects[id]!).toList();
  expect(variants, hasLength(locales.length));
  for (final locale in locales) {
    final path = '$locale.lproj/InfoPlist.strings';
    expect(File('$platform/Runner/$path').existsSync(), isTrue, reason: path);
    expect(variants, contains(predicate<String>((s) {
      final ref = s.replaceAll('"', '');
      return ref.contains('isa = PBXFileReference;') &&
          ref.contains('name = $locale;') &&
          ref.contains('path = $path;');
    })), reason: path);
  }
}

/// CFBundleLocalizations declares the languages to the system. The App
/// Store also looks for localized resources in the submitted bundle.
void main() {
  for (final platform in ['ios', 'macos']) {
    test('$platform declares every shipped language', () {
      final plist = File('$platform/Runner/Info.plist').readAsStringSync();
      final array = RegExp(
              r'<key>CFBundleLocalizations</key>\s*<array>(.*?)</array>',
              dotAll: true)
          .firstMatch(plist)!
          .group(1)!;
      final declared = RegExp('<string>(.*?)</string>')
          .allMatches(array)
          .map((m) => m.group(1)!)
          .toSet();
      final locales = {
        for (final locale in AppLocalizations.supportedLocales)
          locale.toLanguageTag() == 'zh' ? 'zh-Hans' : locale.toLanguageTag(),
      };
      expect(declared, locales);
      _checkResources(platform, locales);
    });
  }
}
