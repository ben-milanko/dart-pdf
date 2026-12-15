import 'dart:typed_data';

import 'exceptions.dart';
import 'token.dart';

/// Tokenizer for PDF syntax (ISO 32000-1 §7.2).
class CosLexer {
  CosLexer(this.bytes, [this.position = 0]);

  final Uint8List bytes;

  /// Next byte to be read. Mutable so parsers can resynchronize after
  /// consuming raw (non-tokenized) byte ranges like stream payloads.
  int position;

  // 256-entry character-class table: 0 = regular, 1 = whitespace, 2 = delimiter.
  static final Uint8List _charClass = _buildCharClass();
  // 256-entry hex digit table: 0..15 for valid hex digits, -1 otherwise.
  static final Int8List _hexTable = _buildHexTable();

  static Uint8List _buildCharClass() {
    final t = Uint8List(256);
    for (final b in const [0x00, 0x09, 0x0A, 0x0C, 0x0D, 0x20]) {
      t[b] = 1;
    }
    for (final b in const [
      0x28,
      0x29,
      0x3C,
      0x3E,
      0x5B,
      0x5D,
      0x7B,
      0x7D,
      0x2F,
      0x25
    ]) {
      t[b] = 2;
    }
    return t;
  }

  static Int8List _buildHexTable() {
    final t = Int8List(256)..fillRange(0, 256, -1);
    for (var i = 0; i < 10; i++) {
      t[0x30 + i] = i;
    }
    for (var i = 0; i < 6; i++) {
      t[0x41 + i] = 10 + i;
      t[0x61 + i] = 10 + i;
    }
    return t;
  }

  static bool isWhitespace(int byte) =>
      (byte & ~0xFF) == 0 && _charClass[byte] == 1;

  static bool isDelimiter(int byte) =>
      (byte & ~0xFF) == 0 && _charClass[byte] == 2;

  static bool isRegular(int byte) =>
      (byte & ~0xFF) == 0 && _charClass[byte] == 0;

  static bool _isDigit(int b) => b >= 0x30 && b <= 0x39;

  static int? hexDigit(int b) {
    if ((b & ~0xFF) != 0) return null;
    final v = _hexTable[b];
    return v < 0 ? null : v;
  }

  void skipWhitespaceAndComments() {
    final data = bytes;
    final len = data.length;
    final cls = _charClass;
    var p = position;
    while (p < len) {
      final b = data[p];
      if (cls[b] == 1) {
        p++;
      } else if (b == 0x25) {
        // % comment runs to end of line
        p++;
        while (p < len && data[p] != 0x0A && data[p] != 0x0D) {
          p++;
        }
      } else {
        break;
      }
    }
    position = p;
  }

  /// Consumes one end-of-line sequence (CRLF, LF, or lone CR) if present.
  ///
  /// Needed after the `stream` keyword, where the EOL is a syntactic marker
  /// rather than skippable whitespace.
  void skipEol() {
    if (position < bytes.length && bytes[position] == 0x0D) {
      position++;
      if (position < bytes.length && bytes[position] == 0x0A) position++;
    } else if (position < bytes.length && bytes[position] == 0x0A) {
      position++;
    }
  }

  /// Returns the next token.
  ///
  /// When [reuse] is supplied, the returned object is that same mutable
  /// buffer. The caller must consume it before the next call that reuses it.
  CosToken nextToken([CosTokenBuffer? reuse]) {
    skipWhitespaceAndComments();
    final start = position;
    if (position >= bytes.length) {
      return _token(reuse, CosTokenType.eof, start);
    }
    final b = bytes[position];
    switch (b) {
      case 0x5B:
        position++;
        return _token(reuse, CosTokenType.arrayOpen, start);
      case 0x5D:
        position++;
        return _token(reuse, CosTokenType.arrayClose, start);
      case 0x3C:
        if (position + 1 < bytes.length && bytes[position + 1] == 0x3C) {
          position += 2;
          return _token(reuse, CosTokenType.dictOpen, start);
        }
        return _hexString(start, reuse);
      case 0x3E:
        if (position + 1 < bytes.length && bytes[position + 1] == 0x3E) {
          position += 2;
          return _token(reuse, CosTokenType.dictClose, start);
        }
        throw CosParseException('unexpected ">"', start);
      case 0x28:
        return _literalString(start, reuse);
      case 0x29:
        throw CosParseException('unexpected ")"', start);
      case 0x2F:
        return _name(start, reuse);
      // { and } only occur inside PostScript calculator functions; surface
      // them as keywords so a function parser can handle them. They carry no
      // [CosTokenBuffer.keywordCode] (setToken resets it to -1): a content
      // stream's stray brace must not read as the previous operator.
      case 0x7B:
        position++;
        return _token(reuse, CosTokenType.keyword, start, '{');
      case 0x7D:
        position++;
        return _token(reuse, CosTokenType.keyword, start, '}');
      default:
        if (b == 0x2B || b == 0x2D || b == 0x2E || _isDigit(b)) {
          return _number(start, reuse);
        }
        return _keyword(start, reuse);
    }
  }

  CosToken _token(CosTokenBuffer? reuse, CosTokenType type, int offset,
      [Object? value]) {
    if (reuse == null) return CosToken(type, offset, value);
    reuse.setToken(type, offset, value);
    return reuse;
  }

  CosToken _number(int start, CosTokenBuffer? reuse) {
    // Accumulate the mantissa while finding the token boundary. CAD exports
    // contain millions of coordinates; scanning each number again to parse it
    // needlessly doubles the byte walk on the tokenizer's hottest path.
    final data = bytes;
    final len = data.length;
    var p = start;
    final first = data[p];
    final negative = first == 0x2D;
    if (negative || first == 0x2B) p++;
    var mantissa = 0;
    var digits = 0;
    var dot = -1;
    var valid = true;
    while (p < len) {
      final b = data[p];
      final digit = b - 0x30;
      if (digit >= 0 && digit <= 9) {
        // Eighteen decimal digits fit in int64. Longer values use the exact
        // string fallback below; don't let their unused accumulator overflow.
        if (digits < 18) mantissa = mantissa * 10 + digit;
        digits++;
      } else if (b == 0x2E) {
        if (dot >= 0) valid = false;
        dot = p;
      } else if (b == 0x2B || b == 0x2D) {
        // Embedded signs belong to the same malformed token, matching the
        // ordinary parser's error boundary ("1-2" must not become 1 and -2).
        valid = false;
      } else {
        break;
      }
      p++;
    }
    position = p;

    if (dot < 0) {
      if (valid && digits > 0 && digits <= 18) {
        final v = negative ? -mantissa : mantissa;
        if (reuse != null) {
          reuse.setInt(start, v);
          return reuse;
        }
        return CosToken(CosTokenType.integer, start, v);
      }
      final raw = String.fromCharCodes(data, start, p);
      final value = int.tryParse(raw);
      if (value == null) {
        throw CosParseException('malformed number "$raw"', start);
      }
      if (reuse != null) {
        reuse.setInt(start, value);
        return reuse;
      }
      return CosToken(CosTokenType.integer, start, value);
    }

    // With at most 15 digits both integers in mantissa / 10^fraction are
    // exact doubles. One correctly-rounded division matches double.parse,
    // including a signed zero. Longer or malformed reals retain its string
    // semantics instead of trading precision for the fast path.
    if (valid && digits > 0 && digits <= 15) {
      final value = mantissa / _pow10[p - dot - 1];
      if (reuse != null) {
        reuse.setReal(start, negative ? -value : value);
        return reuse;
      }
      return CosToken(CosTokenType.real, start, negative ? -value : value);
    }

    final raw = String.fromCharCodes(bytes, start, p);
    var s = raw;
    if (s.startsWith('.')) s = '0$s';
    if (s.startsWith('-.')) s = '-0${s.substring(1)}';
    if (s.endsWith('.')) s = '${s}0';
    final value = double.tryParse(s);
    if (value == null) {
      throw CosParseException('malformed number "$raw"', start);
    }
    return _token(reuse, CosTokenType.real, start, value);
  }

  static const List<double> _pow10 = [
    1.0, 10.0, 100.0, 1e3, 1e4, 1e5, 1e6, 1e7, //
    1e8, 1e9, 1e10, 1e11, 1e12, 1e13, 1e14, 1e15,
  ];

  CosToken _literalString(int start, CosTokenBuffer? reuse) {
    position++; // (
    // Most strings - nearly every show-text operand - hold no escape, nested
    // parenthesis or CR, so their value is the bytes between the delimiters:
    // one exact-size copy, with no builder to grow and copy out of.
    var end = position;
    while (end < bytes.length) {
      final c = bytes[end];
      if (c == 0x29) {
        final value = bytes.sublist(position, end);
        position = end + 1;
        return _token(reuse, CosTokenType.string, start, value);
      }
      if (c == 0x5C || c == 0x28 || c == 0x0D) break;
      end++;
    }
    var depth = 1;
    final out = BytesBuilder();
    while (true) {
      // Fast path: bulk-append the run of ordinary bytes up to the next byte
      // that needs interpretation (escape, paren, or CR) in one copy rather
      // than one addByte per character.
      final runStart = position;
      while (position < bytes.length) {
        final c = bytes[position];
        if (c == 0x5C || c == 0x28 || c == 0x29 || c == 0x0D) break;
        position++;
      }
      if (position > runStart) {
        out.add(Uint8List.sublistView(bytes, runStart, position));
      }
      if (position >= bytes.length) {
        throw CosParseException('unterminated string', start);
      }
      final b = bytes[position++];
      if (b == 0x5C) {
        if (position >= bytes.length) {
          throw CosParseException('unterminated string', start);
        }
        final e = bytes[position++];
        switch (e) {
          case 0x6E: // \n
            out.addByte(0x0A);
          case 0x72: // \r
            out.addByte(0x0D);
          case 0x74: // \t
            out.addByte(0x09);
          case 0x62: // \b
            out.addByte(0x08);
          case 0x66: // \f
            out.addByte(0x0C);
          case 0x28 || 0x29 || 0x5C:
            out.addByte(e);
          case 0x0D: // backslash-EOL: line continuation
            if (position < bytes.length && bytes[position] == 0x0A) position++;
          case 0x0A:
            break;
          default:
            if (e >= 0x30 && e <= 0x37) {
              // up to three octal digits
              var code = e - 0x30;
              for (var i = 0; i < 2 && position < bytes.length; i++) {
                final d = bytes[position];
                if (d < 0x30 || d > 0x37) break;
                code = code * 8 + (d - 0x30);
                position++;
              }
              out.addByte(code & 0xFF);
            } else {
              // unknown escape: the backslash is dropped (§7.3.4.2)
              out.addByte(e);
            }
        }
      } else if (b == 0x28) {
        depth++;
        out.addByte(b);
      } else if (b == 0x29) {
        depth--;
        if (depth == 0) break;
        out.addByte(b);
      } else {
        // b == 0x0D: EOL inside a string is normalized to LF (§7.3.4.2)
        if (position < bytes.length && bytes[position] == 0x0A) position++;
        out.addByte(0x0A);
      }
    }
    return _token(reuse, CosTokenType.string, start, out.takeBytes());
  }

  CosToken _hexString(int start, CosTokenBuffer? reuse) {
    final data = bytes;
    final len = data.length;
    final hex = _hexTable;
    final cls = _charClass;
    var p = position + 1; // skip '<'
    final contentStart = p;
    // Fast scan to count hex digits and locate '>' without allocating a
    // 1 KB BytesBuilder for every 2-byte CID glyph or ToUnicode entry.
    var hexCount = 0;
    var hasWhitespace = false;
    while (true) {
      if (p >= len) {
        position = p;
        throw CosParseException('unterminated hex string', start);
      }
      final b = data[p];
      if (b == 0x3E) break;
      if (hex[b] >= 0) {
        hexCount++;
      } else if (cls[b] == 1) {
        hasWhitespace = true;
      } else {
        position = p + 1;
        throw CosParseException('invalid hex digit in string', p);
      }
      p++;
    }
    final end = p;
    position = end + 1; // past '>'
    final out = Uint8List((hexCount + 1) >> 1);
    if (!hasWhitespace) {
      var oi = 0;
      var i = contentStart;
      final pairEnd = end - (hexCount & 1);
      while (i < pairEnd) {
        out[oi++] = (hex[data[i]] << 4) | hex[data[i + 1]];
        i += 2;
      }
      if (i < end) out[oi] = hex[data[i]] << 4;
    } else {
      var oi = 0;
      var pending = -1;
      for (var i = contentStart; i < end; i++) {
        final d = hex[data[i]];
        if (d < 0) continue;
        if (pending < 0) {
          pending = d;
        } else {
          out[oi++] = (pending << 4) | d;
          pending = -1;
        }
      }
      if (pending >= 0) out[oi] = pending << 4;
    }
    return _token(reuse, CosTokenType.hexString, start, out);
  }

  CosToken _name(int start, CosTokenBuffer? reuse) {
    final data = bytes;
    final len = data.length;
    final cls = _charClass;
    var p = position + 1; // /
    final nameStart = p;
    // Fast path: a name with no `#XX` escape is just the regular-byte run, so
    // build the string straight from the range (most names have no escapes).
    while (p < len && cls[data[p]] == 0) {
      if (data[p] == 0x23) {
        position = nameStart;
        return _nameWithEscapes(start, nameStart, reuse);
      }
      p++;
    }
    position = p;
    return _token(reuse, CosTokenType.name, start,
        String.fromCharCodes(data, nameStart, p));
  }

  CosToken _nameWithEscapes(int start, int nameStart, CosTokenBuffer? reuse) {
    position = nameStart;
    final out = BytesBuilder();
    while (position < bytes.length && isRegular(bytes[position])) {
      var b = bytes[position++];
      if (b == 0x23 && position + 1 < bytes.length) {
        final h1 = hexDigit(bytes[position]);
        final h2 = hexDigit(bytes[position + 1]);
        if (h1 != null && h2 != null) {
          b = (h1 << 4) | h2;
          position += 2;
        }
      }
      out.addByte(b);
    }
    return _token(
        reuse, CosTokenType.name, start, String.fromCharCodes(out.takeBytes()));
  }

  CosToken _keyword(int start, CosTokenBuffer? reuse) {
    final data = bytes;
    final len = data.length;
    final cls = _charClass;
    var p = position;
    while (p < len && cls[data[p]] == 0) {
      p++;
    }
    if (p == start) {
      throw CosParseException(
          'unexpected byte 0x${data[position].toRadixString(16)}', start);
    }
    position = p;
    if (reuse == null) {
      return CosToken(
          CosTokenType.keyword, start, _internKeyword(start, p, null));
    }
    _internKeyword(start, p, reuse);
    return reuse;
  }

  /// Interned strings for keywords up to 3 bytes, packed little-endian into
  /// one int. Content streams repeat a tiny operator vocabulary millions of
  /// times; handing back one shared string per spelling replaces a
  /// String.fromCharCodes allocation per operator token.
  static final Map<int, String> _keywordIntern = {};

  /// Returns the keyword spelled by `bytes[start, end)`. When [reuse] is
  /// given, also stores the keyword token in it - with the packed code as its
  /// [CosTokenBuffer.keywordCode] for a keyword of at most three bytes.
  String _internKeyword(int start, int end, CosTokenBuffer? reuse) {
    final len = end - start;
    if (len > 3) {
      final keyword = String.fromCharCodes(bytes, start, end);
      reuse?.setToken(CosTokenType.keyword, start, keyword);
      return keyword;
    }
    var packed = bytes[start];
    if (len > 1) packed |= bytes[start + 1] << 8;
    if (len > 2) packed |= bytes[start + 2] << 16;
    // The content interpreter consumes a fixed operator vocabulary. Return
    // those canonical literals without a hash-table probe: a vector-dense CAD
    // stream can contain hundreds of thousands of one- and two-byte operators.
    // Unknown short keywords still use the bounded interner below, preserving
    // the general lexer contract for extensions and malformed real-world PDFs.
    final known = switch (packed) {
      0x6d => 'm',
      0x6c => 'l',
      0x63 => 'c',
      0x76 => 'v',
      0x79 => 'y',
      0x6572 => 're',
      0x6d63 => 'cm',
      0x68 => 'h',
      0x53 => 'S',
      0x73 => 's',
      0x66 => 'f',
      0x46 => 'F',
      0x2a66 => 'f*',
      0x42 => 'B',
      0x2a42 => 'B*',
      0x62 => 'b',
      0x2a62 => 'b*',
      0x6e => 'n',
      0x57 => 'W',
      0x2a57 => 'W*',
      0x71 => 'q',
      0x51 => 'Q',
      0x77 => 'w',
      0x4a => 'J',
      0x6a => 'j',
      0x4d => 'M',
      0x64 => 'd',
      0x7367 => 'gs',
      0x6972 => 'ri',
      0x69 => 'i',
      0x67 => 'g',
      0x47 => 'G',
      0x6772 => 'rg',
      0x4752 => 'RG',
      0x6b => 'k',
      0x4b => 'K',
      0x7363 => 'cs',
      0x5343 => 'CS',
      0x6373 => 'sc',
      0x6e6373 => 'scn',
      0x4353 => 'SC',
      0x4e4353 => 'SCN',
      0x5442 => 'BT',
      0x5445 => 'ET',
      0x6654 => 'Tf',
      0x6454 => 'Td',
      0x4454 => 'TD',
      0x6d54 => 'Tm',
      0x2a54 => 'T*',
      0x4c54 => 'TL',
      0x6354 => 'Tc',
      0x7754 => 'Tw',
      0x7a54 => 'Tz',
      0x7354 => 'Ts',
      0x7254 => 'Tr',
      0x6a54 => 'Tj',
      0x27 => "'",
      0x22 => '"',
      0x4a54 => 'TJ',
      0x6f44 => 'Do',
      0x4942 => 'BI',
      0x4449 => 'ID',
      0x4945 => 'EI',
      0x6873 => 'sh',
      0x434442 => 'BDC',
      0x434d42 => 'BMC',
      0x434d45 => 'EMC',
      0x504d => 'MP',
      0x5044 => 'DP',
      0x5842 => 'BX',
      0x5845 => 'EX',
      0x3064 => 'd0',
      0x3164 => 'd1',
      0x52 => 'R',
      0x6a626f => 'obj',
      0x646e65 => 'end',
      _ => null,
    };
    final keyword = known ?? _internUnknownKeyword(packed, start, end);
    reuse?.setKeyword(start, keyword, packed);
    return keyword;
  }

  String _internUnknownKeyword(int packed, int start, int end) {
    final hit = _keywordIntern[packed];
    if (hit != null) return hit;
    final s = String.fromCharCodes(bytes, start, end);
    if (_keywordIntern.length < 4096) _keywordIntern[packed] = s;
    return s;
  }
}
