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
    return _token(
        reuse, CosTokenType.name, start, _internCommonName(data, nameStart, p));
  }

  @pragma('vm:prefer-inline')
  static bool _matchName(Uint8List data, int start, String s) {
    for (var i = 1; i < s.length; i++) {
      if (data[start + i] != s.codeUnitAt(i)) return false;
    }
    return true;
  }

  /// Fast static interner for the most common PDF dictionary keys and name
  /// values, avoiding per-token string allocation during object/dictionary
  /// parsing.
  static String _internCommonName(Uint8List data, int start, int end) {
    final n = end - start;
    if (n == 0) return '';
    final first = data[start];
    if (n == 1) {
      return switch (first) {
        0x41 => 'A',
        0x42 => 'B',
        0x43 => 'C',
        0x44 => 'D',
        0x46 => 'F',
        0x47 => 'G',
        0x48 => 'H',
        0x49 => 'I',
        0x4B => 'K',
        0x4C => 'L',
        0x4D => 'M',
        0x4E => 'N',
        0x4F => 'O',
        0x50 => 'P',
        0x51 => 'Q',
        0x52 => 'R',
        0x53 => 'S',
        0x54 => 'T',
        0x55 => 'U',
        0x56 => 'V',
        0x57 => 'W',
        0x58 => 'X',
        _ => String.fromCharCode(first),
      };
    }
    switch ((n << 8) | first) {
      case 0x0241: // 2, 'A'
        if (data[start + 1] == 0x50) return 'AP';
        if (data[start + 1] == 0x53) return 'AS';
      case 0x0242: // 2, 'B'
        if (data[start + 1] == 0x4D) return 'BM';
      case 0x0243: // 2, 'C'
        if (data[start + 1] == 0x41) return 'CA';
        if (data[start + 1] == 0x53) return 'CS';
      case 0x0263: // 2, 'c'
        if (data[start + 1] == 0x61) return 'ca';
      case 0x0244: // 2, 'D'
        if (data[start + 1] == 0x57) return 'DW';
      case 0x0249: // 2, 'I'
        if (data[start + 1] == 0x44) return 'ID';
        if (data[start + 1] == 0x4D) return 'IM';
      case 0x024C: // 2, 'L'
        if (data[start + 1] == 0x57) return 'LW';
      case 0x024D: // 2, 'M'
        if (data[start + 1] == 0x4B) return 'MK';
      case 0x024F: // 2, 'O'
        if (data[start + 1] == 0x43) return 'OC';
        if (data[start + 1] == 0x50) return 'OP';
      case 0x026F: // 2, 'o'
        if (data[start + 1] == 0x70) return 'op';
      case 0x0254: // 2, 'T'
        if (data[start + 1] == 0x52) return 'TR';
      case 0x0342: // 3, 'B'
        if (_matchName(data, start, 'BPC')) return 'BPC';
      case 0x034F: // 3, 'O'
        if (_matchName(data, start, 'OPM')) return 'OPM';
      case 0x0352: // 3, 'R'
        if (_matchName(data, start, 'RGB')) return 'RGB';
      case 0x0442: // 4, 'B'
        if (_matchName(data, start, 'BBox')) return 'BBox';
      case 0x0443: // 4, 'C'
        if (_matchName(data, start, 'CMYK')) return 'CMYK';
      case 0x0446: // 4, 'F'
        if (_matchName(data, start, 'Font')) return 'Font';
        if (_matchName(data, start, 'Form')) return 'Form';
      case 0x0449: // 4, 'I'
        if (_matchName(data, start, 'Info')) return 'Info';
      case 0x044B: // 4, 'K'
        if (_matchName(data, start, 'Kids')) return 'Kids';
      case 0x044C: // 4, 'L'
        if (_matchName(data, start, 'Link')) return 'Link';
        if (_matchName(data, start, 'Line')) return 'Line';
      case 0x044D: // 4, 'M'
        if (_matchName(data, start, 'Mask')) return 'Mask';
      case 0x044E: // 4, 'N'
        if (_matchName(data, start, 'Name')) return 'Name';
        if (_matchName(data, start, 'None')) return 'None';
      case 0x0450: // 4, 'P'
        if (_matchName(data, start, 'Page')) return 'Page';
        if (_matchName(data, start, 'Prev')) return 'Prev';
      case 0x0452: // 4, 'R'
        if (_matchName(data, start, 'Rect')) return 'Rect';
        if (_matchName(data, start, 'Root')) return 'Root';
      case 0x0453: // 4, 'S'
        if (_matchName(data, start, 'Size')) return 'Size';
      case 0x0454: // 4, 'T'
        if (_matchName(data, start, 'Type')) return 'Type';
      case 0x0458: // 4, 'X'
        if (_matchName(data, start, 'XRef')) return 'XRef';
      case 0x0541: // 5, 'A'
        if (_matchName(data, start, 'Annot')) return 'Annot';
      case 0x0543: // 5, 'C'
        if (_matchName(data, start, 'Count')) return 'Count';
      case 0x0546: // 5, 'F'
        if (_matchName(data, start, 'First')) return 'First';
        if (_matchName(data, start, 'Flags')) return 'Flags';
      case 0x0547: // 5, 'G'
        if (_matchName(data, start, 'Group')) return 'Group';
      case 0x0549: // 5, 'I'
        if (_matchName(data, start, 'Image')) return 'Image';
        if (_matchName(data, start, 'Index')) return 'Index';
      case 0x0550: // 5, 'P'
        if (_matchName(data, start, 'Pages')) return 'Pages';
      case 0x0553: // 5, 'S'
        if (_matchName(data, start, 'SMask')) return 'SMask';
      case 0x0554: // 5, 'T'
        if (_matchName(data, start, 'Type0')) return 'Type0';
        if (_matchName(data, start, 'Type1')) return 'Type1';
        if (_matchName(data, start, 'Type3')) return 'Type3';
      case 0x0557: // 5, 'W'
        if (_matchName(data, start, 'Width')) return 'Width';
      case 0x0641: // 6, 'A'
        if (_matchName(data, start, 'Annots')) return 'Annots';
        if (_matchName(data, start, 'ArtBox')) return 'ArtBox';
        if (_matchName(data, start, 'Ascent')) return 'Ascent';
      case 0x0642: // 6, 'B'
        if (_matchName(data, start, 'Border')) return 'Border';
        if (_matchName(data, start, 'Bounds')) return 'Bounds';
      case 0x0644: // 6, 'D'
        if (_matchName(data, start, 'Decode')) return 'Decode';
        if (_matchName(data, start, 'Domain')) return 'Domain';
      case 0x0646: // 6, 'F'
        if (_matchName(data, start, 'Filter')) return 'Filter';
      case 0x0648: // 6, 'H'
        if (_matchName(data, start, 'Height')) return 'Height';
      case 0x064C: // 6, 'L'
        if (_matchName(data, start, 'Length')) return 'Length';
      case 0x064D: // 6, 'M'
        if (_matchName(data, start, 'Matrix')) return 'Matrix';
      case 0x064E: // 6, 'N'
        if (_matchName(data, start, 'Normal')) return 'Normal';
      case 0x064F: // 6, 'O'
        if (_matchName(data, start, 'ObjStm')) return 'ObjStm';
      case 0x0650: // 6, 'P'
        if (_matchName(data, start, 'Parent')) return 'Parent';
      case 0x0652: // 6, 'R'
        if (_matchName(data, start, 'Rotate')) return 'Rotate';
      case 0x0657: // 6, 'W'
        if (_matchName(data, start, 'Widths')) return 'Widths';
        if (_matchName(data, start, 'Widget')) return 'Widget';
      case 0x0743: // 7, 'C'
        if (_matchName(data, start, 'Catalog')) return 'Catalog';
        if (_matchName(data, start, 'CropBox')) return 'CropBox';
      case 0x0744: // 7, 'D'
        if (_matchName(data, start, 'Descent')) return 'Descent';
      case 0x0750: // 7, 'P'
        if (_matchName(data, start, 'Pattern')) return 'Pattern';
      case 0x0753: // 7, 'S'
        if (_matchName(data, start, 'Subtype')) return 'Subtype';
        if (_matchName(data, start, 'Shading')) return 'Shading';
      case 0x0754: // 7, 'T'
        if (_matchName(data, start, 'TrimBox')) return 'TrimBox';
      case 0x0758: // 7, 'X'
        if (_matchName(data, start, 'XObject')) return 'XObject';
      case 0x0842: // 8, 'B'
        if (_matchName(data, start, 'BaseFont')) return 'BaseFont';
        if (_matchName(data, start, 'BleedBox')) return 'BleedBox';
      case 0x0843: // 8, 'C'
        if (_matchName(data, start, 'Contents')) return 'Contents';
      case 0x0845: // 8, 'E'
        if (_matchName(data, start, 'Encoding')) return 'Encoding';
      case 0x0846: // 8, 'F'
        if (_matchName(data, start, 'FontBBox')) return 'FontBBox';
        if (_matchName(data, start, 'FontFile')) return 'FontFile';
        if (_matchName(data, start, 'FontName')) return 'FontName';
      case 0x0849: // 8, 'I'
        if (_matchName(data, start, 'ICCBased')) return 'ICCBased';
      case 0x084D: // 8, 'M'
        if (_matchName(data, start, 'MediaBox')) return 'MediaBox';
        if (_matchName(data, start, 'Metadata')) return 'Metadata';
      case 0x084F: // 8, 'O'
        if (_matchName(data, start, 'Outlines')) return 'Outlines';
      case 0x0854: // 8, 'T'
        if (_matchName(data, start, 'TrueType')) return 'TrueType';
      case 0x0944: // 9, 'D'
        if (_matchName(data, start, 'DCTDecode')) return 'DCTDecode';
        if (_matchName(data, start, 'DeviceRGB')) return 'DeviceRGB';
      case 0x0945: // 9, 'E'
        if (_matchName(data, start, 'ExtGState')) return 'ExtGState';
      case 0x0946: // 9, 'F'
        if (_matchName(data, start, 'FirstChar')) return 'FirstChar';
        if (_matchName(data, start, 'FontFile2')) return 'FontFile2';
        if (_matchName(data, start, 'FontFile3')) return 'FontFile3';
      case 0x0952: // 9, 'R'
        if (_matchName(data, start, 'Resources')) return 'Resources';
      case 0x0954: // 9, 'T'
        if (_matchName(data, start, 'ToUnicode')) return 'ToUnicode';
      case 0x0A43: // 10, 'C'
        if (_matchName(data, start, 'ColorSpace')) return 'ColorSpace';
      case 0x0A44: // 10, 'D'
        if (_matchName(data, start, 'DeviceCMYK')) return 'DeviceCMYK';
        if (_matchName(data, start, 'DeviceGray')) return 'DeviceGray';
      case 0x0A46: // 10, 'F'
        if (_matchName(data, start, 'FontMatrix')) return 'FontMatrix';
      case 0x0A49: // 10, 'I'
        if (_matchName(data, start, 'Identity-H')) return 'Identity-H';
      case 0x0A50: // 10, 'P'
        if (_matchName(data, start, 'Properties')) return 'Properties';
      case 0x0A53: // 10, 'S'
        if (_matchName(data, start, 'Separation')) return 'Separation';
      case 0x0B43: // 11, 'C'
        if (_matchName(data, start, 'CIDToGIDMap')) return 'CIDToGIDMap';
      case 0x0B44: // 11, 'D'
        if (_matchName(data, start, 'DecodeParms')) return 'DecodeParms';
      case 0x0B46: // 11, 'F'
        if (_matchName(data, start, 'FlateDecode')) return 'FlateDecode';
      case 0x0B49: // 11, 'I'
        if (_matchName(data, start, 'Interpolate')) return 'Interpolate';
      case 0x0C43: // 12, 'C'
        if (_matchName(data, start, 'CIDFontType2')) return 'CIDFontType2';
        if (_matchName(data, start, 'CIDFontType0')) return 'CIDFontType0';
      case 0x0C46: // 12, 'F'
        if (_matchName(data, start, 'FunctionType')) return 'FunctionType';
      case 0x0C4F: // 12, 'O'
        if (_matchName(data, start, 'OCProperties')) return 'OCProperties';
      case 0x0C54: // 12, 'T'
        if (_matchName(data, start, 'Transparency')) return 'Transparency';
      case 0x0E46: // 14, 'F'
        if (_matchName(data, start, 'FontDescriptor')) return 'FontDescriptor';
      case 0x0F44: // 15, 'D'
        if (_matchName(data, start, 'DescendantFonts')) {
          return 'DescendantFonts';
        }
      case 0x0F57: // 15, 'W'
        if (_matchName(data, start, 'WinAnsiEncoding')) {
          return 'WinAnsiEncoding';
        }
      case 0x1042: // 16, 'B'
        if (_matchName(data, start, 'BitsPerComponent')) {
          return 'BitsPerComponent';
        }
      case 0x1053: // 16, 'S'
        if (_matchName(data, start, 'StandardEncoding')) {
          return 'StandardEncoding';
        }
    }
    return String.fromCharCodes(data, start, end);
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
