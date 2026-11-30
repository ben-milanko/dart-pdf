import 'dart:typed_data';

import '../exceptions.dart';
import '../lexer.dart';
import '../objects.dart';
import 'filters.dart';

class AsciiHexFilter extends CosFilter {
  const AsciiHexFilter();

  // Single-byte classification: 0..15 = hex value, -2 = whitespace,
  // -3 = '>' terminator, -1 = invalid.
  static final Int8List _hexLut = _buildHexLut();

  static Int8List _buildHexLut() {
    final t = Int8List(256)..fillRange(0, 256, -1);
    for (var i = 0x30; i <= 0x39; i++) {
      t[i] = i - 0x30;
    }
    for (var i = 0x41; i <= 0x46; i++) {
      t[i] = i - 0x41 + 10;
    }
    for (var i = 0x61; i <= 0x66; i++) {
      t[i] = i - 0x61 + 10;
    }
    t[0x00] = -2;
    t[0x09] = -2;
    t[0x0A] = -2;
    t[0x0C] = -2;
    t[0x0D] = -2;
    t[0x20] = -2;
    t[0x3E] = -3; // '>'
    return t;
  }

  @override
  Uint8List decode(Uint8List data, CosDictionary? params) {
    final len = data.length;
    final out = Uint8List((len + 1) >> 1);
    final lut = _hexLut;
    var outPos = 0;
    var pending = -1;
    for (var i = 0; i < len; i++) {
      final d = lut[data[i]];
      if (d >= 0) {
        if (pending < 0) {
          pending = d;
        } else {
          out[outPos++] = (pending << 4) | d;
          pending = -1;
        }
      } else if (d == -2) {
        continue;
      } else if (d == -3) {
        break;
      } else {
        throw CosParseException('invalid character in ASCIIHexDecode data');
      }
    }
    if (pending >= 0) out[outPos++] = pending << 4;
    return outPos == out.length ? out : Uint8List.sublistView(out, 0, outPos);
  }
}

class Ascii85Filter extends CosFilter {
  const Ascii85Filter();

  @override
  Uint8List decode(Uint8List data, CosDictionary? params) {
    final len = data.length;
    var out = Uint8List(len < 16 ? 16 : len);
    var outPos = 0;
    var value = 0;
    var groupCount = 0;

    for (var i = 0; i < len; i++) {
      final b = data[i];
      if (b <= 0x20 && CosLexer.isWhitespace(b)) continue;
      if (b == 0x7E) break; // ~> terminator
      if (b == 0x7A && groupCount == 0) {
        // z is shorthand for four zero bytes
        if (outPos + 4 > out.length) {
          final grown = Uint8List(out.length << 1);
          grown.setRange(0, outPos, out);
          out = grown;
        }
        out[outPos++] = 0;
        out[outPos++] = 0;
        out[outPos++] = 0;
        out[outPos++] = 0;
        continue;
      }
      if (b < 0x21 || b > 0x75) {
        throw CosParseException('invalid character in ASCII85Decode data');
      }
      value = value * 85 + (b - 0x21);
      groupCount++;
      if (groupCount == 5) {
        if (outPos + 4 > out.length) {
          final grown = Uint8List(out.length << 1);
          grown.setRange(0, outPos, out);
          out = grown;
        }
        out[outPos++] = (value >>> 24) & 0xFF;
        out[outPos++] = (value >>> 16) & 0xFF;
        out[outPos++] = (value >>> 8) & 0xFF;
        out[outPos++] = value & 0xFF;
        value = 0;
        groupCount = 0;
      }
    }
    if (groupCount > 0) {
      if (groupCount == 1) {
        throw CosParseException('truncated ASCII85Decode data');
      }
      final emitCount = groupCount - 1;
      for (var k = groupCount; k < 5; k++) {
        value = value * 85 + 84; // pad with 'u'
      }
      if (outPos + emitCount > out.length) {
        final grown = Uint8List(outPos + emitCount);
        grown.setRange(0, outPos, out);
        out = grown;
      }
      out[outPos++] = (value >>> 24) & 0xFF;
      if (emitCount >= 2) out[outPos++] = (value >>> 16) & 0xFF;
      if (emitCount >= 3) out[outPos++] = (value >>> 8) & 0xFF;
    }
    return outPos == out.length ? out : Uint8List.sublistView(out, 0, outPos);
  }
}
