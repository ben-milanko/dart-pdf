import 'dart:typed_data';

import '../exceptions.dart';
import '../objects.dart';
import 'filters.dart';

/// LZWDecode (§7.4.4): TIFF-style LZW with 9–12 bit codes packed MSB-first,
/// optionally followed by a PNG/TIFF predictor.
class LzwFilter extends CosFilter {
  const LzwFilter();

  static const int _clearCode = 256;
  static const int _eodCode = 257;
  static const int _firstFree = 258;
  static const int _maxCode = 4095;

  @override
  Uint8List decode(Uint8List data, CosDictionary? params) {
    // /EarlyChange 1 (the default) bumps the code width one code early.
    var earlyChange = 1;
    final early = params?['EarlyChange'];
    if (early is CosInteger && early.value == 0) earlyChange = 0;

    // Flat dictionary arrays (4096 max codes) eliminate per-code Uint8List
    // copies and O(L^2) chain duplication.
    final prefix = Int16List(4096);
    final suffix = Uint8List(4096);
    final firstByte = Uint8List(4096);
    final lengths = Uint16List(4096);
    for (var i = 0; i < 256; i++) {
      prefix[i] = -1;
      suffix[i] = i;
      firstByte[i] = i;
      lengths[i] = 1;
    }

    var out = Uint8List(data.length > 64 ? data.length * 2 : 128);
    var outLen = 0;

    var nextTableCode = _firstFree;
    var codeWidth = 9;
    var codeMask = (1 << 9) - 1;
    var prevCode = -1;

    var buffer = 0;
    var bitsInBuffer = 0;
    var position = 0;
    final dataLen = data.length;

    while (true) {
      while (bitsInBuffer < codeWidth) {
        if (position >= dataLen) {
          return applyPredictor(
            outLen == out.length ? out : Uint8List.sublistView(out, 0, outLen),
            params,
          );
        }
        buffer = (buffer << 8) | data[position++];
        bitsInBuffer += 8;
      }
      bitsInBuffer -= codeWidth;
      final code = (buffer >> bitsInBuffer) & codeMask;
      buffer &= (1 << bitsInBuffer) - 1;

      if (code == _eodCode) break;
      if (code == _clearCode) {
        nextTableCode = _firstFree;
        codeWidth = 9;
        codeMask = (1 << 9) - 1;
        prevCode = -1;
        continue;
      }

      if (code < nextTableCode) {
        // Emit entry [code] directly into [out].
        final seqLen = lengths[code];
        final needed = outLen + seqLen;
        if (needed > out.length) {
          var newCap = out.length << 1;
          while (newCap < needed) {
            newCap <<= 1;
          }
          final grown = Uint8List(newCap);
          grown.setRange(0, outLen, out);
          out = grown;
        }
        if (code < 256) {
          out[outLen] = code;
        } else {
          var pos = needed - 1;
          var c = code;
          while (c >= 0) {
            out[pos--] = suffix[c];
            c = prefix[c];
          }
        }
        outLen = needed;

        if (prevCode != -1 && nextTableCode <= _maxCode) {
          prefix[nextTableCode] = prevCode;
          suffix[nextTableCode] = firstByte[code];
          firstByte[nextTableCode] = firstByte[prevCode];
          lengths[nextTableCode] = lengths[prevCode] + 1;
          nextTableCode++;
        }
        prevCode = code;
      } else if (code == nextTableCode && prevCode != -1) {
        // Special case: code being defined by this very step (prev + prev[0]).
        final first = firstByte[prevCode];
        prefix[nextTableCode] = prevCode;
        suffix[nextTableCode] = first;
        firstByte[nextTableCode] = first;
        final seqLen = lengths[prevCode] + 1;
        lengths[nextTableCode] = seqLen;
        nextTableCode++;

        final needed = outLen + seqLen;
        if (needed > out.length) {
          var newCap = out.length << 1;
          while (newCap < needed) {
            newCap <<= 1;
          }
          final grown = Uint8List(newCap);
          grown.setRange(0, outLen, out);
          out = grown;
        }
        var pos = needed - 1;
        var c = code;
        while (c >= 0) {
          out[pos--] = suffix[c];
          c = prefix[c];
        }
        outLen = needed;
        prevCode = code;
      } else {
        throw CosParseException(
            'LZWDecode: code referenced before it was defined');
      }

      if (codeWidth < 12 && nextTableCode + earlyChange > (1 << codeWidth)) {
        codeWidth++;
        codeMask = (1 << codeWidth) - 1;
      }
    }
    return applyPredictor(
      outLen == out.length ? out : Uint8List.sublistView(out, 0, outLen),
      params,
    );
  }
}
