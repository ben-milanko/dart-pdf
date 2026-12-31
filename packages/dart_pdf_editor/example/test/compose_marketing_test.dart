import 'dart:convert';
import 'dart:io';

// Use the workspace's Dart test runner so this tool test runs without a
// Flutter engine. The example itself only declares flutter_test.
// ignore: depend_on_referenced_packages
import 'package:test/test.dart';

import '../tool/compose_marketing.dart';

void main() {
  const path = 'doc/screenshots/captions';
  final directory = Directory(path).existsSync()
      ? Directory(path)
      : Directory('../../../$path');
  final files = directory
      .listSync()
      .whereType<File>()
      .where((file) => file.path.endsWith('.json'));
  final defaults = Map.of(englishCaptions)
    ..removeWhere((key, _) => !key.startsWith('app/'));

  test('English app copy matches the composer and omits upload claims', () {
    final english =
        _read(files.singleWhere((f) => f.path.endsWith('/en.json')));
    expect(english, defaults);
    for (final copy in [english, defaults]) {
      expect(copy['app/02-private'],
          ('No account.', 'Files stay on your device.'));
      for (final (headline, subtitle) in copy.values) {
        expect('$headline $subtitle'.toLowerCase(), isNot(contains('upload')));
      }
    }
  });

  test('advance estimates distinguish wide letters and ignore combining marks',
      () {
    double width(String s) => captionWidthEm(s, bold: true);
    expect(width('MWЩЖш'), greaterThan(width('abcde')));
    expect(width('漢あ한'), 3);
    expect(width('e\u0301'), width('e'));
  });

  test('landscape joins headlines and fits each block independently', () {
    final wide = '漢' * 30;
    final layout = fitCaption(
      width: 1440,
      height: 900,
      portrait: false,
      headline: 'Short',
      subtitle: 'Short\n$wide$wide\nShort',
    );
    expect(layout.headSize, 54);
    expect(layout.subSize * 60, lessThanOrEqualTo(1440 * 0.82));

    final joined = fitCaption(
      width: 1440,
      height: 900,
      portrait: false,
      headline: '溢れる。\n$wide',
      subtitle: 'Short',
    );
    expect(joined.headLines, ['溢れる。$wide']);
    expect(joined.headSize * 34, lessThanOrEqualTo(1440 * 0.82));
    expect(joined.subSize, 900 * 0.034);
  });

  for (final file in files) {
    final name = file.uri.pathSegments.last;
    test('$name fits the capture margins on every store canvas', () {
      final captions = _read(file);
      expect(captions.keys, unorderedEquals(defaults.keys));
      for (final (w, h) in const [
        (1320, 2868),
        (1284, 2778),
        (2064, 2752),
        (1320, 2640),
        (1440, 900),
        (2560, 1600),
        (1398, 2034),
        (2853, 2007),
      ]) {
        final portrait = h > w;
        final unit = portrait ? w : h;
        final limit = w * (portrait ? 0.86 : 0.82);
        for (final entry in captions.entries) {
          final (headline, subtitle) = entry.value;
          final layout = fitCaption(
              width: w,
              height: h,
              portrait: portrait,
              headline: headline,
              subtitle: subtitle);
          final reason = '${entry.key} on ${w}x$h';
          final heads = portrait
              ? headline.split('\n')
              : [headline.replaceAll('。\n', '。').replaceAll('\n', ' ')];
          expect(layout.headLines, heads, reason: reason);
          void check(List<String> lines, double size, double maximum,
              {required bool bold}) {
            expect(size, greaterThan(0), reason: reason);
            expect(
                size,
                name == 'en.json'
                    ? equals(maximum)
                    : lessThanOrEqualTo(maximum),
                reason: reason);
            for (final line in lines) {
              expect(captionWidthEm(line, bold: bold) * size,
                  lessThanOrEqualTo(limit),
                  reason: '$reason: $line');
            }
          }

          check(heads, layout.headSize, unit * (portrait ? 0.066 : 0.060),
              bold: true);
          check(subtitle.split('\n'), layout.subSize,
              unit * (portrait ? 0.040 : 0.034),
              bold: false);
        }
      }
    });
  }
}

Map<String, (String, String)> _read(File file) {
  final data = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  final captions = data['captions'] as Map<String, dynamic>;
  return {
    for (final entry in captions.entries)
      if (entry.key.startsWith('app/'))
        entry.key: (
          entry.value['headline'] as String,
          entry.value['subtitle'] as String
        ),
  };
}
