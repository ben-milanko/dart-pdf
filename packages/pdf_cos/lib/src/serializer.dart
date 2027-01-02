import 'dart:typed_data';

import 'objects.dart';

/// Serializes COS objects back to PDF syntax.
///
/// This is the building block for the document writer (full rewrites and
/// incremental updates), which will sit on top of it.
class CosSerializer {
  CosSerializer(this._out,
      {this.preserveRealPrecision = false,
      this.buffered = false,
      int bufferSize = 8192})
      : _buf = Uint8List(bufferSize);

  final BytesBuilder _out;

  /// Keep every parsed double's precision during lossless graph rewrites.
  /// Ordinary authored content retains the historical six-decimal output.
  final bool preserveRealPrecision;

  /// Whether output stays in the staging buffer between top-level writes. The
  /// caller must then [flush] before it writes to or reads the sink itself.
  final bool buffered;

  // Staging buffer so writing into BytesBuilder(copy: false) emits compact
  // chunks instead of millions of 1-byte Uint8List allocations, while keeping
  // CosStream.rawBytes zero-copy.
  // Its cost is the allocation: a caller that writes one small object per
  // serializer should ask for a small one.
  final Uint8List _buf;
  int _pos = 0;
  int _depth = 0;

  static final Uint8List _hexUpper =
      Uint8List.fromList('0123456789ABCDEF'.codeUnits);

  // 128-byte table: 1 when plain PDF name byte (0x21..0x7E excluding '#' and
  // PDF delimiters).
  static final Uint8List _plainNameChar = _buildPlainNameTable();

  static Uint8List _buildPlainNameTable() {
    final t = Uint8List(128);
    for (var c = 0x21; c < 0x7F; c++) {
      t[c] = 1;
    }
    for (final c in const [
      0x23, // #
      0x28, 0x29, 0x3C, 0x3E, 0x5B, 0x5D, 0x7B, 0x7D, 0x2F, 0x25, // delims
    ]) {
      t[c] = 0;
    }
    return t;
  }

  static Uint8List serialize(CosObject object,
      {bool preserveRealPrecision = false}) {
    final out = BytesBuilder();
    CosSerializer(out, preserveRealPrecision: preserveRealPrecision)
        .writeObject(object);
    return out.takeBytes();
  }

  /// Total bytes written to the sink plus bytes currently staged in the buffer.
  int get length => _out.length + _pos;

  /// Hands everything staged so far to the sink.
  void flush() => _flush();

  /// Writes one raw byte.
  void writeByte(int byte) {
    _writeByte(byte);
    if (!buffered && _depth == 0) _flush();
  }

  /// Writes [text], one byte per code unit.
  void writeText(String text) {
    _writeText(text);
    if (!buffered && _depth == 0) _flush();
  }

  void _flush() {
    if (_pos == 0) return;
    _out.add(_buf.sublist(0, _pos));
    _pos = 0;
  }

  void _writeByte(int b) {
    if (_pos == _buf.length) _flush();
    _buf[_pos++] = b;
  }

  void _writeText(String text) {
    final len = text.length;
    if (_pos + len > _buf.length) {
      _flush();
      if (len >= _buf.length) {
        final chunk = Uint8List(len);
        for (var i = 0; i < len; i++) {
          chunk[i] = text.codeUnitAt(i);
        }
        _out.add(chunk);
        return;
      }
    }
    var p = _pos;
    for (var i = 0; i < len; i++) {
      _buf[p++] = text.codeUnitAt(i);
    }
    _pos = p;
  }

  void writeObject(CosObject object) {
    _depth++;
    try {
      switch (object) {
        case CosNull():
          _writeText('null');
        case CosBoolean(:final value):
          _writeText(value ? 'true' : 'false');
        case CosInteger(:final value):
          _writeText('$value');
        case CosReal(:final value):
          _writeText(preserveRealPrecision
              ? formatRealExact(value)
              : formatReal(value));
        case CosString string:
          _writeString(string);
        case CosName(:final value):
          _writeName(value);
        case CosArray(:final items):
          _writeByte(0x5B);
          for (var i = 0; i < items.length; i++) {
            if (i > 0) _writeByte(0x20);
            writeObject(items[i]);
          }
          _writeByte(0x5D);
        case CosStream stream:
          writeObject(stream.dictionary);
          _writeText('\nstream\n');
          _flush();
          _out.add(stream.rawBytes);
          _writeText('\nendstream');
        case CosDictionary dictionary:
          _writeText('<<');
          dictionary.entries.forEach((key, value) {
            _writeByte(0x20);
            _writeName(key);
            _writeByte(0x20);
            writeObject(value);
          });
          _writeText(' >>');
        case CosReference(:final objectNumber, :final generation):
          _writeText('$objectNumber $generation R');
      }
    } finally {
      _depth--;
      if (_depth == 0 && !buffered) _flush();
    }
  }

  void writeIndirectObject(CosIndirectObject object) {
    _depth++;
    try {
      _writeText('${object.objectNumber} ${object.generation} obj\n');
      writeObject(object.object);
      _writeText('\nendobj\n');
    } finally {
      _depth--;
      if (_depth == 0 && !buffered) _flush();
    }
  }

  /// The magnitude an infinite real is written as.
  ///
  /// NaN and the infinities have no PDF spelling (§7.3.3 allows only an
  /// optional sign, digits and one period), so the writers never emit them:
  /// NaN is written as `0` and ±infinity as ±32767, the conservative real
  /// limit of the PDF 1.4 implementation limits (Annex C) - a value every
  /// reader accepts, and far off any page (Acrobat caps a page at 14400
  /// units). A non-finite number on the way out comes from an upstream
  /// division gone wrong (a zero-size rect turned into a scale, say), most
  /// often seeded by a broken input file, so it is clamped rather than
  /// thrown: lenient on input, strict on output. Finite values are never
  /// clamped; a coordinate past 32767 is legitimate.
  static const double infinityLimit = 32767;

  /// [value] if it is finite; otherwise the number the writers put in its
  /// place - `0` for NaN, ±[infinityLimit] for ±infinity. For callers that
  /// round or convert a double themselves before it reaches a formatter
  /// (`Infinity.toInt()` throws).
  static double finiteReal(double value) {
    if (value.isFinite) return value;
    if (value.isNaN) return 0;
    return value > 0 ? infinityLimit : -infinityLimit;
  }

  /// A real at six-decimal precision, never in exponent notation, never
  /// `NaN`/`Infinity` (see [infinityLimit]), never `-0`.
  static String formatReal(double value) {
    if (value == value.roundToDouble()) {
      // Integral or infinite - NaN fails the comparison.
      if (value.abs() < 1e15) return '${value.toInt()}.0';
      return _formatLargeIntegral(value);
    }
    if (value.isNaN) return '0.0';
    final s = value.toStringAsFixed(6);
    var end = s.length;
    while (end > 0 && s.codeUnitAt(end - 1) == 0x30) {
      end--;
    }
    if (end > 0 && s.codeUnitAt(end - 1) == 0x2E) end--;
    // A tiny negative rounds to "-0.000000".
    if (end == 2 && s.codeUnitAt(0) == 0x2D && s.codeUnitAt(1) == 0x30) {
      return '0';
    }
    return end == s.length ? s : s.substring(0, end);
  }

  /// An integral double at or past 1e15, or an infinity. Kept off the hot
  /// path: `toStringAsFixed` switches to exponent notation at 1e21, and
  /// `toInt` throws on an infinity. The trailing `.0` keeps it a real
  /// token - without it a reader (ours included) lexes an integer, and one
  /// past int64 does not parse at all.
  static String _formatLargeIntegral(double value) {
    if (value.isInfinite) {
      return value > 0 ? '32767.0' : '-32767.0';
    }
    return '${BigInt.from(value)}.0';
  }

  /// Round-tripping decimal representation without PDF-illegal exponents.
  /// Small font matrices in particular can carry meaningful digits beyond
  /// six decimal places; rounding those changes every transformed outline.
  /// Non-finite values are written as [formatReal] writes them.
  static String formatRealExact(double value) {
    if (!value.isFinite) return formatReal(value);
    if (value == 0) return '0.0'; // -0.0 too
    final text = value.toString();
    final e = text.indexOf('e');
    if (e < 0) return text;
    final sign = text.startsWith('-') ? '-' : '';
    final mantissa = text.substring(sign.length, e);
    final dot = mantissa.indexOf('.');
    final digits = mantissa.replaceAll('.', '');
    final decimal =
        (dot < 0 ? mantissa.length : dot) + int.parse(text.substring(e + 1));
    if (decimal <= 0) return '${sign}0.${'0' * -decimal}$digits';
    if (decimal >= digits.length) {
      return '$sign$digits${'0' * (decimal - digits.length)}.0';
    }
    return '$sign${digits.substring(0, decimal)}.${digits.substring(decimal)}';
  }

  void _writeString(CosString string) {
    final data = string.bytes;
    if (string.isHex) {
      final hex = _hexUpper;
      _writeByte(0x3C);
      for (var i = 0; i < data.length; i++) {
        final b = data[i];
        if (_pos + 2 > _buf.length) _flush();
        _buf[_pos++] = hex[b >> 4];
        _buf[_pos++] = hex[b & 0x0F];
      }
      _writeByte(0x3E);
      return;
    }
    _writeByte(0x28);
    for (var i = 0; i < data.length; i++) {
      final b = data[i];
      if (_pos + 2 > _buf.length) _flush();
      switch (b) {
        case 0x28 || 0x29 || 0x5C:
          _buf[_pos++] = 0x5C;
          _buf[_pos++] = b;
        case 0x0A:
          _buf[_pos++] = 0x5C;
          _buf[_pos++] = 0x6E;
        case 0x0D:
          _buf[_pos++] = 0x5C;
          _buf[_pos++] = 0x72;
        default:
          _buf[_pos++] = b;
      }
    }
    _writeByte(0x29);
  }

  void _writeName(String name) {
    final plain = _plainNameChar;
    final hex = _hexUpper;
    _writeByte(0x2F);
    final len = name.length;
    for (var i = 0; i < len; i++) {
      final c = name.codeUnitAt(i);
      if (c < 128 && plain[c] != 0) {
        if (_pos == _buf.length) _flush();
        _buf[_pos++] = c;
      } else {
        if (_pos + 3 > _buf.length) _flush();
        _buf[_pos++] = 0x23;
        _buf[_pos++] = hex[(c >> 4) & 0x0F];
        _buf[_pos++] = hex[c & 0x0F];
      }
    }
  }
}
