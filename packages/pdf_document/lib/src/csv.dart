import 'dart:convert';
import 'dart:typed_data';

/// Encodes [rows] as an RFC 4180 CSV file: comma separated, CRLF between
/// rows, a cell quoted when it needs it and quotes doubled inside.
///
/// The file is UTF-8 and starts with a byte-order mark unless [bom] is
/// false. Excel reads an unmarked file in the machine's legacy code page and
/// garbles every accent.
///
/// Cells keep their type:
///
/// * a number is written plainly, with a `.` decimal point and no grouping;
/// * a [DateTime] is written as [pdfCsvTimestamp];
/// * a [bool] is `TRUE` or `FALSE`;
/// * null is an empty cell;
/// * anything else is text, and goes through [pdfCsvSafeText].
Uint8List pdfEncodeCsv(Iterable<List<Object?>> rows, {bool bom = true}) {
  final out = StringBuffer();
  for (final row in rows) {
    for (var i = 0; i < row.length; i++) {
      if (i > 0) out.write(',');
      out.write(_cell(row[i]));
    }
    out.write('\r\n');
  }
  final body = utf8.encode(out.toString());
  if (!bom) return body;
  return Uint8List(body.length + 3)
    ..setAll(0, const [0xEF, 0xBB, 0xBF])
    ..setAll(3, body);
}

/// A timestamp in local time as `yyyy-mm-dd hh:mm:ss` (ISO 8601 with the
/// space RFC 3339 allows). Spreadsheets read this form as a date; the `T`
/// and zone-suffix forms they leave as text.
String pdfCsvTimestamp(DateTime time) {
  final t = time.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${t.year.toString().padLeft(4, '0')}-${two(t.month)}-${two(t.day)} '
      '${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
}

/// [text] made safe to open in a spreadsheet.
///
/// A cell that starts with `=`, `+`, `-` or `@` is run as a formula, and
/// this text comes from whoever wrote the PDF. Such a cell gets a leading
/// apostrophe, which spreadsheets take as "this is text". Leading white
/// space and full-width forms are looked through, since some spreadsheets
/// look through them too. Line breaks become a plain `\n` (PDF text uses
/// `\r`), and NULs are dropped.
String pdfCsvSafeText(String text) {
  final clean = text
      .replaceAll('\u0000', '')
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n');
  final formula = _formulaStart.hasMatch(clean) || clean.startsWith('\t');
  return formula ? "'$clean" : clean;
}

final RegExp _formulaStart = RegExp('^[\\s\u200B\uFEFF]*[=+\\-@＝＋－＠]');
final RegExp _needsQuotes = RegExp('[",;\r\n\t]|^\\s|\\s\$');

String _cell(Object? value) => switch (value) {
      null => '',
      bool() => value ? 'TRUE' : 'FALSE',
      int() => '$value',
      double() => _number(value),
      DateTime() => pdfCsvTimestamp(value),
      _ => _quoted(pdfCsvSafeText('$value')),
    };

String _quoted(String text) =>
    _needsQuotes.hasMatch(text) ? '"${text.replaceAll('"', '""')}"' : text;

/// At most six decimals: more is binary noise on a scaled measurement.
String _number(double value) {
  if (!value.isFinite) return '';
  var text = value.toStringAsFixed(6);
  if (text.contains('.') && !text.contains('e')) {
    text = text.replaceFirst(RegExp(r'\.?0+$'), '');
  }
  return text == '-0' ? '0' : text;
}
