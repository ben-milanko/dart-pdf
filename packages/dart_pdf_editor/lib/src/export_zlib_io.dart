import 'dart:io' show ZLibEncoder;
import 'dart:typed_data';

Stream<List<int>> deflateExportRows(Stream<Uint8List> rows) =>
    ZLibEncoder(level: 3).bind(rows);
