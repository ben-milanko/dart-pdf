/// Windows Application Error event 1000. The native query projects only
/// EventData positions 1, 2, 4, 7 and 8 before handing anything to Dart.
String? windowsEventNote(List<String> fields, String source, String system) {
  if (fields.length != 5 ||
      fields.first.toLowerCase() != 'dart_pdf_editor_app.exe') {
    return null;
  }
  final version = RegExp(r'^([0-9]{1,3}(?:\.[0-9]{1,3}){2})\.([0-9]{1,6})$')
      .firstMatch(fields[1]);
  final raw = fields[2];
  final module =
      RegExp(r'^[A-Za-z0-9_.-]{1,36}\.(?:dll|exe|drv)$', caseSensitive: false)
              .hasMatch(raw)
          ? raw.toLowerCase()
          : 'other';
  String? hex(String value) {
    final match =
        RegExp(r'^(?:0[xX])?0{0,8}([0-9A-Fa-f]{1,8})$').firstMatch(value);
    if (match == null) return null;
    return int.parse(match[1]!, radix: 16).toRadixString(16);
  }

  final code = hex(fields[3]);
  final offset = hex(fields[4]);
  if (version == null || code == null || offset == null) return null;
  return 'DartPDF crash note 1\nApp: ${version[1]} (${version[2]}), $source\n'
      '$system\nStopped: ${code.padLeft(8, "0")}\nWhere:\n$module+0x$offset';
}
