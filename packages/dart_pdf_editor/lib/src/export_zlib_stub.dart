import 'dart:typed_data';

Stream<List<int>> deflateExportRows(Stream<Uint8List> rows) async* {
  throw UnsupportedError('Large PNG export needs streaming compression');
}
