import 'dart:typed_data';

import '../objects.dart';
import 'filters.dart';

/// RunLengthDecode (§7.4.5): length byte 0–127 copies the next length+1
/// bytes literally; 129–255 repeats the next byte 257−length times; 128
/// is EOD.
class RunLengthFilter extends CosFilter {
  const RunLengthFilter();

  @override
  Uint8List decode(Uint8List data, CosDictionary? params) {
    final len = data.length;
    // Pass 1: compute exact decoded byte length without allocations.
    var totalLen = 0;
    var i = 0;
    while (i < len) {
      final length = data[i++];
      if (length == 128) break;
      if (length < 128) {
        final count = length + 1;
        final avail = len - i;
        final take = count < avail ? count : avail;
        totalLen += take;
        i += take;
      } else {
        if (i >= len) break;
        totalLen += 257 - length;
        i++;
      }
    }
    // Pass 2: write directly into exact-sized output buffer.
    final out = Uint8List(totalLen);
    var outPos = 0;
    i = 0;
    while (i < len) {
      final length = data[i++];
      if (length == 128) break;
      if (length < 128) {
        final count = length + 1;
        final end = i + count > len ? len : i + count;
        final take = end - i;
        out.setRange(outPos, outPos + take, data, i);
        outPos += take;
        i = end;
      } else {
        if (i >= len) break;
        final count = 257 - length;
        out.fillRange(outPos, outPos + count, data[i++]);
        outPos += count;
      }
    }
    return out;
  }
}
