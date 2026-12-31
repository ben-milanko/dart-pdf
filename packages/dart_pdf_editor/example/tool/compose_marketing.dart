// Turns raw device/window captures into App Store / Play Store marketing
// screenshots: each capture is dropped onto a brand gradient canvas with a
// headline and subtitle, framed with rounded corners and a soft shadow, and
// rendered at an exact store dimension.
//
// The whole composition is one SVG (gradient + text + the capture embedded as
// a base64 <image> with a rounded clip and a blurred drop shadow) rendered to
// PNG with `rsvg-convert -w <W> -h <H>` - no per-pixel work in Dart, crisp
// type from a real system font.
//
// Usage (tool/screenshots.sh drives this after each capture run):
//   dart run tool/compose_marketing.dart \
//     --in  doc/screenshots/<target>/<platform> \
//     --out doc/marketing/<target>/<platform> \
//     --orientation landscape|portrait \
//     --width 1440 --height 900 \
//     --target app|example
//
// Requires `rsvg-convert` on PATH (brew install librsvg).

import 'dart:convert';
import 'dart:io';

/// Headline + subtitle per screenshot, keyed `<target>/<basename>` (the raw
/// PNG name without its extension). These are the **English** defaults and the
/// source of truth for the marketing copy. Localized caption sets live in
/// `doc/screenshots/captions/<locale>.json` and are overlaid on top of these
/// when `--locale` is passed (see [_loadCaptions]); any key a translation omits
/// falls back to the English string here. A line break in a headline is used on
/// the narrow portrait canvases only; the wide ones set it on one line.
const _captions = <String, (String, String)>{
  // The standalone DartPDF app.
  'app/01-free': (
    'Free PDF editor.\nNo subscription.',
    'Every tool included. No ads.',
  ),
  'app/02-private': ('No account.', 'Files stay on your device.'),
  'app/03-sign': (
    'Sign a lease',
    'Draw your signature once,\nthen place it on the line.',
  ),
  'app/04-fill': (
    'Fill in a tax form',
    'Type into the fields and tick the boxes.',
  ),
  'app/05-redact': (
    'Redact a bank statement',
    'The text under each box\nis removed from the file.',
  ),
  'app/06-merge': (
    'Merge two files',
    'See every page and drag them into order.',
  ),
  'app/07-markup': (
    'Mark up a floor plan',
    'Highlight, circle, stamp, and add notes.',
  ),
  'app/08-dark': ('Easy on the eyes', 'Dark mode follows your system setting.'),

  // The dart_pdf_editor example showcase.
  'example/01-document': (
    'Open any PDF',
    'Rendered in pure Dart, on every platform',
  ),
  'example/02-graphics': ('Graphics', 'Gradients, shadings, and transparency'),
  'example/03-annotations': (
    'Annotations',
    'Highlights, ink, notes, stamps, and forms',
  ),
  'example/04-markup': (
    'Markup tools',
    'Draw, add shapes, and sign on the page',
  ),
  'example/05-reader': ('Reading view', 'Reflows text to fit the screen'),
};

/// The immutable defaults, before any locale overrides.
Map<String, (String, String)> get englishCaptions => _captions;

void main(List<String> argv) async {
  final args = _parseArgs(argv);
  final inDir = Directory(args['in']!);
  final outDir = Directory(args['out']!)..createSync(recursive: true);
  final orientation = args['orientation'] ?? 'landscape';
  final locale = args['locale'] ?? 'en';
  // Localized caption sets sit in doc/screenshots/captions/<locale>.json, a
  // sibling of the raw-capture tree (doc/screenshots/<target>/<platform>).
  final captionsDir =
      args['captions-dir'] ?? '${inDir.parent.parent.path}/captions';
  final captions = _loadCaptions(locale, captionsDir);
  final width = int.parse(
    args['width'] ?? (orientation == 'portrait' ? '1320' : '1440'),
  );
  final height = int.parse(
    args['height'] ?? (orientation == 'portrait' ? '2868' : '900'),
  );
  final target =
      args['target'] ??
      inDir.parent.uri.pathSegments
          .where((s) => s.isNotEmpty)
          .last; // <target>/<platform>

  if (!inDir.existsSync()) {
    stderr.writeln('[compose] no input dir: ${inDir.path}');
    exit(1);
  }
  if (!await _has('rsvg-convert')) {
    stderr.writeln('[compose] rsvg-convert not found (brew install librsvg).');
    exit(1);
  }

  final shots =
      inDir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.toLowerCase().endsWith('.png'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  if (shots.isEmpty) {
    stderr.writeln('[compose] no PNGs in ${inDir.path}');
    exit(1);
  }

  var made = 0;
  for (final shot in shots) {
    final base = shot.uri.pathSegments.last.replaceAll('.png', '');
    final caption = captions['$target/$base'] ?? (_titleCase(base), '');
    final svg = _composeSvg(
      shotBytes: shot.readAsBytesSync(),
      width: width,
      height: height,
      portrait: orientation == 'portrait',
      rtl: locale == 'ar',
      headline: caption.$1,
      subtitle: caption.$2,
    );
    final tmp = File('${outDir.path}/.$base.svg')..writeAsStringSync(svg);
    final out = '${outDir.path}/$base.png';
    final r = await Process.run('rsvg-convert', [
      '-w',
      '$width',
      '-h',
      '$height',
      '-o',
      out,
      tmp.path,
    ]);
    tmp.deleteSync();
    if (r.exitCode != 0) {
      stderr.writeln('[compose] $base failed: ${r.stderr}');
    } else {
      stdout.writeln('[compose] $out  (${width}x$height)');
      made++;
    }
  }
  stdout.writeln('[compose] $made marketing image(s) → ${outDir.path}/');
  if (made == 0) exit(1);
}

/// Use the capture's horizontal margins for both text blocks. Measure the
/// lines as displayed, including the joined headline on wide canvases.
({List<String> headLines, double headSize, double subSize, double boxWidth})
fitCaption({
  required int width,
  required int height,
  required bool portrait,
  required String headline,
  required String subtitle,
}) {
  final unit = portrait ? width : height;
  final boxWidth = width - 2 * width * (portrait ? 0.07 : 0.09);
  final headLines = portrait ? headline.split('\n') : [_oneLine(headline)];

  double fit(List<String> lines, double size, {required bool bold}) {
    var longest = 0.0;
    for (final line in lines) {
      final em = captionWidthEm(line, bold: bold);
      if (em > longest) longest = em;
    }
    // Leave a little extra room for differences between system fonts.
    final available = boxWidth * 0.98;
    return longest * size > available ? available / longest : size;
  }

  return (
    headLines: headLines,
    headSize: fit(headLines, unit * (portrait ? 0.066 : 0.060), bold: true),
    subSize: fit(
      subtitle.split('\n'),
      unit * (portrait ? 0.040 : 0.034),
      bold: false,
    ),
    boxWidth: boxWidth,
  );
}

final _mark = RegExp(r'\p{M}', unicode: true);
final _upper = RegExp(r'\p{Lu}', unicode: true);

/// Approximate glyph advances in em, biased toward wider fallback fonts.
double captionWidthEm(String line, {required bool bold}) {
  var width = 0.0;
  for (final rune in line.runes) {
    final char = String.fromCharCode(rune);
    if (_mark.hasMatch(char)) continue;
    width += switch (rune) {
      // Hangul jamo, CJK punctuation, kana, ideographs, Hangul syllables,
      // compatibility forms, full-width characters and supplementary glyphs.
      >= 0x1100 && <= 0x11ff ||
      >= 0x2e80 && <= 0x9fff ||
      >= 0xac00 && <= 0xd7af ||
      >= 0xf900 => 1.0,
      >= 0x0600 && <= 0x06ff => 0.68, // Arabic
      >= 0x0900 && <= 0x097f => 0.85, // Devanagari, including vowel spacing
      >= 0x0e00 && <= 0x0e7f => 0.68, // Thai
      _ when 'MWmwЩщЖжШшЮюФЫДΩ'.contains(char) => 0.98,
      _ when ' ilI.,:;!|'.contains(char) => 0.32,
      _ when 'ftjr'.contains(char) => 0.40,
      _ when _upper.hasMatch(char) => 0.78,
      _ => bold ? 0.60 : 0.57,
    };
  }
  return width;
}

/// Builds the marketing SVG for one capture. The capture is scaled to fit a
/// content box (sized per orientation), centred horizontally, with a blurred
/// shadow behind it and a rounded clip in front; the headline/subtitle sit
/// above it.
String _composeSvg({
  required List<int> shotBytes,
  required int width,
  required int height,
  required bool portrait,
  required bool rtl,
  required String headline,
  required String subtitle,
}) {
  final (sw, sh) = _pngSize(shotBytes);
  final b64 = base64Encode(shotBytes);
  final w = width.toDouble(), h = height.toDouble();

  final layout = fitCaption(
    width: width,
    height: height,
    portrait: portrait,
    headline: headline,
    subtitle: subtitle,
  );
  final headLines = layout.headLines;
  final headSize = layout.headSize;
  final subSize = layout.subSize;
  final cornerRadius = (portrait ? w : h) * 0.028;

  // Text block near the top, then the capture fills the rest.
  final headStep = headSize * 1.12;
  var headY =
      h * (portrait ? 0.085 : 0.135) - (headLines.length - 1) * headStep * 0.62;
  // On a squat canvas such as an iPad's, a two-line headline would sit against
  // the top edge. Capitals stand about 0.72 em above the baseline.
  final headTop = headY - headSize * 0.72;
  if (portrait && headTop < w * 0.045) headY += w * 0.045 - headTop;
  final subY =
      headY +
      (headLines.length - 1) * headStep +
      headSize * (portrait ? 1.0 : 1.15);
  final contentTop = h * (portrait ? 0.20 : 0.28);
  final contentBottom = h * (portrait ? 0.97 : 0.93);
  final boxW = layout.boxWidth;
  final boxH = contentBottom - contentTop;
  final scale = (boxW / sw).clamp(0.0, boxH / sh);
  final dw = sw * scale, dh = sh * scale;
  final dx = (w - dw) / 2;
  // Portrait anchors the device to the top of the content box (phone peeks off
  // the bottom edge); landscape centres the window in the box.
  final dy = portrait ? contentTop : contentTop + (boxH - dh) / 2;

  final shadowDy = h * 0.012;
  final blur = (portrait ? w : h) * 0.012;

  final head = [
    for (var i = 0; i < headLines.length; i++)
      '<tspan x="${w / 2}" y="${headY + i * headStep}">'
          '${_esc(headLines[i])}</tspan>',
  ].join();
  // Puts Arabic full stops at the left end of the line.
  final direction = rtl ? ' direction="rtl"' : '';
  final subtitleSvg = _subtitleSvg(
    subtitle: subtitle,
    x: w / 2,
    y: subY,
    fontSize: subSize,
    direction: direction,
  );

  return '''
<svg xmlns="http://www.w3.org/2000/svg" width="$width" height="$height"
     viewBox="0 0 $width $height">
  <defs>
    <linearGradient id="bg" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0"   stop-color="#0A1B3D"/>
      <stop offset="0.5" stop-color="#123E92"/>
      <stop offset="1"   stop-color="#1AA0E0"/>
    </linearGradient>
    <radialGradient id="glow" cx="0.5" cy="0.0" r="0.9">
      <stop offset="0" stop-color="#FFFFFF" stop-opacity="0.16"/>
      <stop offset="1" stop-color="#FFFFFF" stop-opacity="0"/>
    </radialGradient>
    <clipPath id="shot">
      <rect x="$dx" y="$dy" width="$dw" height="$dh" rx="$cornerRadius" ry="$cornerRadius"/>
    </clipPath>
    <filter id="soft" x="-20%" y="-20%" width="140%" height="140%">
      <feGaussianBlur stdDeviation="$blur"/>
    </filter>
  </defs>

  <rect width="$width" height="$height" fill="url(#bg)"/>
  <rect width="$width" height="$height" fill="url(#glow)"/>

  <text fill="#FFFFFF" text-anchor="middle"$direction
        font-family="Helvetica Neue, Helvetica, Arial, sans-serif"
        font-weight="700" font-size="$headSize">$head</text>
  $subtitleSvg

  <rect x="$dx" y="${dy + shadowDy}" width="$dw" height="$dh" rx="$cornerRadius" ry="$cornerRadius"
        fill="#000000" fill-opacity="0.38" filter="url(#soft)"/>
  <image x="$dx" y="$dy" width="$dw" height="$dh" clip-path="url(#shot)"
         preserveAspectRatio="none"
         xlink:href="data:image/png;base64,$b64"
         xmlns:xlink="http://www.w3.org/1999/xlink"/>
  <rect x="$dx" y="$dy" width="$dw" height="$dh" rx="$cornerRadius" ry="$cornerRadius"
        fill="none" stroke="#FFFFFF" stroke-opacity="0.10" stroke-width="2"/>
</svg>''';
}

/// The caption map for [locale]: the English [_captions] defaults with the
/// locale's `<captionsDir>/<locale>.json` overlaid on top (each entry is a
/// `{"headline": ..., "subtitle": ...}` object keyed `<target>/<basename>`).
/// Missing or malformed files fall back to English so a compose run never
/// breaks on a partial translation; an untranslated key keeps its English text.
Map<String, (String, String)> _loadCaptions(String locale, String captionsDir) {
  final captions = Map<String, (String, String)>.from(_captions);
  if (locale == 'en') return captions;
  final file = File('$captionsDir/$locale.json');
  if (!file.existsSync()) {
    stderr.writeln(
      '[compose] no caption file for "$locale" '
      '(${file.path}); using English captions.',
    );
    return captions;
  }
  try {
    final data = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    final entries = (data['captions'] as Map<String, dynamic>?) ?? const {};
    entries.forEach((key, value) {
      final m = value as Map<String, dynamic>;
      final headline = (m['headline'] as String?) ?? _captions[key]?.$1 ?? '';
      final subtitle = (m['subtitle'] as String?) ?? _captions[key]?.$2 ?? '';
      captions[key] = (headline, subtitle);
    });
  } catch (e) {
    stderr.writeln(
      '[compose] bad caption file ${file.path}: $e; '
      'using English captions.',
    );
    return Map<String, (String, String)>.from(_captions);
  }
  return captions;
}

/// Reads width/height from a PNG's IHDR (bytes 16–23, big-endian).
(int, int) _pngSize(List<int> b) {
  int u32(int o) =>
      (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];
  return (u32(16), u32(20));
}

/// A two-line headline on one line. Chinese and Japanese set no space between
/// sentences, and their full stop already carries the gap.
String _oneLine(String s) =>
    s.replaceAll('\u3002\n', '\u3002').replaceAll('\n', ' ');

String _esc(String s) =>
    s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');

String _subtitleSvg({
  required String subtitle,
  required double x,
  required double y,
  required double fontSize,
  required String direction,
}) {
  final lines = subtitle.split('\n').where((line) => line.isNotEmpty).toList();
  if (lines.isEmpty) return '';

  final lineHeight = fontSize * 1.22;
  final spans = <String>[];
  for (var i = 0; i < lines.length; i++) {
    final pos = i == 0 ? 'x="$x" y="$y"' : 'x="$x" dy="$lineHeight"';
    spans.add('<tspan $pos>${_esc(lines[i])}</tspan>');
  }
  return '''
  <text fill="#FFFFFF" fill-opacity="0.82" text-anchor="middle"$direction
        font-family="Helvetica Neue, Helvetica, Arial, sans-serif"
        font-weight="400" font-size="$fontSize">${spans.join()}</text>''';
}

String _titleCase(String name) => name
    .replaceAll(RegExp(r'^\d+-'), '')
    .split(RegExp(r'[-_]'))
    .map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}')
    .join(' ');

Map<String, String> _parseArgs(List<String> argv) {
  final out = <String, String>{};
  for (var i = 0; i < argv.length; i++) {
    if (argv[i].startsWith('--')) {
      final key = argv[i].substring(2);
      final val = (i + 1 < argv.length && !argv[i + 1].startsWith('--'))
          ? argv[++i]
          : 'true';
      out[key] = val;
    }
  }
  return out;
}

Future<bool> _has(String cmd) async {
  try {
    final r = await Process.run('command', ['-v', cmd], runInShell: true);
    return r.exitCode == 0;
  } catch (_) {
    return false;
  }
}
