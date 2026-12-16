import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:web/web.dart';

Stream<List<int>> deflateExportRows(Stream<Uint8List> rows) async* {
  if (!globalContext.has('CompressionStream')) {
    throw UnsupportedError('Large PNG export needs streaming compression');
  }
  final codec = CompressionStream('deflate');
  final reader = ReadableStreamDefaultReader(codec.readable);
  final writer = WritableStreamDefaultWriter(codec.writable);
  Object? writeError;
  final pump = () async {
    try {
      await for (final band in rows) {
        await writer.write(band.toJS).toDart;
      }
      await writer.close().toDart;
    } catch (e) {
      writeError = e;
      try {
        await writer.abort().toDart;
      } catch (_) {
        // A cancelled reader may already have closed the other end.
      }
    }
  }();
  try {
    while (true) {
      final next = await reader.read().toDart;
      if (next.done) break;
      yield (next.value as JSUint8Array).toDart;
    }
    await pump;
    if (writeError != null) throw writeError!;
  } finally {
    try {
      await reader.cancel().toDart;
    } catch (_) {
      // An errored stream is already closed.
    }
    await pump;
    reader.releaseLock();
    writer.releaseLock();
  }
}
