import 'dart:math' as math;
import 'dart:typed_data';

import 'mq.dart';

/// A decoded JPEG 2000 image: 8-bit samples, components interleaved.
class JpxImage {
  const JpxImage(this.width, this.height, this.components, this.samples);

  final int width;
  final int height;
  final int components;
  final Uint8List samples;
}

/// JPEG 2000 decoder (ITU-T T.800) for PDF JPXDecode streams.
///
/// Coverage: raw codestreams and JP2 containers; 5/3 reversible and 9/7
/// irreversible wavelets; RCT and ICT component transforms; LRCP, RLCP,
/// and RPCL progressions; multiple layers, tiles, and resolution levels;
/// no-quantization, scalar-derived, and scalar-expounded quantization.
/// Out of scope (decode → null, image skipped): component subsampling,
/// PCRL/CPRL progressions, code-block style options (bypass, reset,
/// vertical causal, segmentation symbols), region of interest, and
/// depths above 16 bits.
class JpxDecoder {
  /// Decodes a JPXDecode stream to 8-bit samples.
  ///
  /// [reduceLevels] is PDFium's `cp_reduce` / OpenJPEG resolution skip: when
  /// >0 and the codestream decomposes uniformly, the decoder synthesizes the
  /// image at a resolution level `reduceLevels` steps below full, i.e. 2^N
  /// smaller in each dimension. It stops the inverse wavelet N synthesis steps
  /// early and skips the tier-1 (MQ) decode of the finest N resolutions' code
  /// blocks — the dominant cost — while still parsing every packet so the
  /// bitstream stays in sync. `reduceLevels: 0` is byte-for-byte the full
  /// decode. The actual reduction is clamped to the available decomposition
  /// levels, so an over-large request simply yields the smallest resolution.
  static JpxImage? decode(Uint8List bytes, {int reduceLevels = 0}) {
    try {
      return _JpxParser(_codestreamOf(bytes), reduceLevels: reduceLevels)
          .decode();
    } on Object {
      return null;
    }
  }

  /// Unwraps a JP2 container down to its contiguous codestream, or
  /// returns [bytes] unchanged when they already start with SOC.
  static Uint8List _codestreamOf(Uint8List bytes) {
    if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0x4F) {
      return bytes;
    }
    final view = ByteData.sublistView(bytes);
    var p = 0;
    while (p + 8 <= bytes.length) {
      var length = view.getUint32(p);
      final type = String.fromCharCodes(bytes, p + 4, p + 8);
      var headerSize = 8;
      if (length == 1) {
        // 64-bit extended length
        length = view.getUint32(p + 12); // high half assumed zero
        headerSize = 16;
      } else if (length == 0) {
        length = bytes.length - p;
      }
      if (type == 'jp2c') {
        return Uint8List.sublistView(bytes, p + headerSize,
            p + length.clamp(headerSize, bytes.length - p));
      }
      p += length;
    }
    throw const FormatException('no codestream in JP2 container');
  }
}

// ---------------------------------------------------------------------
// codestream structures
// ---------------------------------------------------------------------

class _Component {
  _Component(this.depth, this.signed);
  final int depth;
  final bool signed;
}

class _CodingStyle {
  int progression = 0;
  int layers = 1;
  int mct = 0;
  int levels = 5;
  int cbWidthExp = 6;
  int cbHeightExp = 6;
  int cbStyle = 0;
  int transform = 0; // 0 = 9/7 irreversible, 1 = 5/3 reversible
  bool sop = false;
  bool eph = false;
  List<int> precinctWidths = const [];
  List<int> precinctHeights = const [];

  int precinctWidth(int r) => precinctWidths.isEmpty ? 15 : precinctWidths[r];
  int precinctHeight(int r) =>
      precinctHeights.isEmpty ? 15 : precinctHeights[r];
}

class _Quantization {
  int style = 0; // 0 none, 1 scalar derived, 2 scalar expounded
  int guardBits = 2;
  List<int> exponents = const [];
  List<int> mantissas = const [];
}

class _JpxParser {
  _JpxParser(this.data, {this.reduceLevels = 0})
      : view = ByteData.sublistView(data);

  final Uint8List data;
  final ByteData view;

  /// Requested resolution-level skip (see [JpxDecoder.decode]); the effective
  /// reduction actually applied is [_reduce], resolved once geometry is known.
  final int reduceLevels;
  int _reduce = 0;

  late int width, height, x0, y0;
  late int tileWidth, tileHeight, tileX0, tileY0;
  final components = <_Component>[];
  final _CodingStyle cod = _CodingStyle();
  final Map<int, _CodingStyle> codPerComponent = {};
  final _Quantization qcd = _Quantization();
  final Map<int, _Quantization> qcdPerComponent = {};

  JpxImage decode() {
    var p = 0;
    if (view.getUint16(p) != 0xFF4F) {
      throw const FormatException('missing SOC');
    }
    p += 2;

    // (tile index → list of bitstream chunks)
    final tileData = <int, List<Uint8List>>{};
    while (p + 4 <= data.length) {
      final marker = view.getUint16(p);
      if (marker == 0xFFD9) break; // EOC
      final length = view.getUint16(p + 2);
      switch (marker) {
        case 0xFF51: // SIZ
          _readSiz(p + 4);
        case 0xFF52: // COD
          _readCod(p + 4, cod);
        case 0xFF53: // COC
          final c = data[p + 4];
          final style = _CodingStyle()
            ..progression = cod.progression
            ..layers = cod.layers
            ..mct = cod.mct;
          _readCodingParameters(p + 5, style, data[p + 4 + 1]);
          codPerComponent[c] = style;
        case 0xFF5C: // QCD
          _readQuant(p + 4, length - 2, qcd);
        case 0xFF5D: // QCC
          final c = data[p + 4];
          final quant = _Quantization();
          _readQuant(p + 5, length - 3, quant);
          qcdPerComponent[c] = quant;
        case 0xFF90: // SOT
          // SOT fields from the marker (T.800 A.4.2): Lsot @+2, Isot @+4,
          // Psot @+6. Reading Psot at +8 (off by two) only ever read "rest of
          // codestream" for single tile-part files - which is the right chunk
          // there - but on a multi-tile-part tile it swallowed every later
          // tile-part's SOT/SOD markers into the packet bitstream, desyncing
          // tier-2 into garbage coefficients (issue3371.pdf: 6 tile-parts).
          final tileIndex = view.getUint16(p + 4);
          var tileLength = view.getUint32(p + 6);
          if (tileLength == 0) tileLength = data.length - p;
          // the tile part runs from SOT to SOT+Psot; data follows SOD
          var q = p + 2 + length;
          if (view.getUint16(q) != 0xFF93) {
            throw const FormatException('expected SOD');
          }
          q += 2;
          final end = math.min(p + tileLength, data.length);
          (tileData[tileIndex] ??= []).add(Uint8List.sublistView(data, q, end));
          p = end;
          continue;
        default:
          break; // COM and friends: skip
      }
      p += 2 + length;
    }

    if (components.isEmpty) throw const FormatException('missing SIZ');
    for (final c in components) {
      if (c.depth > 16) throw const FormatException('depth > 16');
    }

    _reduce = _effectiveReduce();

    // decode every tile into the (possibly reduced) image component planes
    final outWidth = _ceilDivPow2(width, _reduce) - _ceilDivPow2(x0, _reduce);
    final outHeight = _ceilDivPow2(height, _reduce) - _ceilDivPow2(y0, _reduce);
    final tilesX = ((width - tileX0) / tileWidth).ceil();
    final tilesY = ((height - tileY0) / tileHeight).ceil();
    final singleTile = tilesX * tilesY == 1;
    final planes = List<Float32List?>.filled(components.length, null);
    for (var t = 0; t < tilesX * tilesY; t++) {
      final chunks = tileData[t];
      if (chunks == null) continue;
      _decodeTile(t, _concat(chunks), planes, outWidth, outHeight, singleTile);
    }

    // DC level shift, clamp, interleave to 8 bits
    final out = Uint8List(outWidth * outHeight * components.length);
    for (var c = 0; c < components.length; c++) {
      final depth = components[c].depth;
      final shift = components[c].signed ? 0 : 1 << (depth - 1);
      final scale = depth >= 8 ? depth - 8 : 0;
      final upscale = depth < 8 ? 8 - depth : 0;
      final plane = planes[c] ?? Float32List(outWidth * outHeight);
      final stride = components.length;
      if (scale == 0 && upscale == 0) {
        // 8-bit: clamp in floating point, then round the in-range value with
        // a truncating add. `round()` on a double is a slow general call, and
        // this loop runs once per sample of the image. Same result: anything
        // below 0.5 rounds to <= 0 and anything from 254.5 up to >= 255.
        final offset = shift + 0.5;
        for (var i = 0, o = c; i < plane.length; i++, o += stride) {
          final v = plane[i] + offset;
          out[o] = v < 1 ? 0 : (v >= 255 ? 255 : v.toInt());
        }
        continue;
      }
      for (var i = 0, o = c; i < plane.length; i++, o += stride) {
        var v = (plane[i] + shift).round();
        v = v >> scale << upscale;
        out[o] = v < 0 ? 0 : (v > 255 ? 255 : v);
      }
    }
    return JpxImage(outWidth, outHeight, components.length, out);
  }

  static Uint8List _concat(List<Uint8List> chunks) {
    if (chunks.length == 1) return chunks[0];
    final builder = BytesBuilder(copy: false);
    for (final chunk in chunks) {
      builder.add(chunk);
    }
    return builder.takeBytes();
  }

  void _readSiz(int p) {
    width = view.getUint32(p + 2);
    height = view.getUint32(p + 6);
    x0 = view.getUint32(p + 10);
    y0 = view.getUint32(p + 14);
    tileWidth = view.getUint32(p + 18);
    tileHeight = view.getUint32(p + 22);
    tileX0 = view.getUint32(p + 26);
    tileY0 = view.getUint32(p + 30);
    final count = view.getUint16(p + 34);
    for (var c = 0; c < count; c++) {
      final ssiz = data[p + 36 + c * 3];
      final dx = data[p + 37 + c * 3];
      final dy = data[p + 38 + c * 3];
      if (dx != 1 || dy != 1) {
        throw const FormatException('component subsampling');
      }
      components.add(_Component((ssiz & 0x7F) + 1, ssiz & 0x80 != 0));
    }
  }

  void _readCod(int p, _CodingStyle style) {
    final scod = data[p];
    style.sop = scod & 2 != 0;
    style.eph = scod & 4 != 0;
    style.progression = data[p + 1];
    style.layers = view.getUint16(p + 2);
    style.mct = data[p + 4];
    _readCodingParameters(p + 5, style, scod);
  }

  void _readCodingParameters(int p, _CodingStyle style, int scod) {
    style.levels = data[p];
    style.cbWidthExp = (data[p + 1] & 0xF) + 2;
    style.cbHeightExp = (data[p + 2] & 0xF) + 2;
    style.cbStyle = data[p + 3];
    style.transform = data[p + 4];
    // Bit 1 (0x02) = reset the MQ context probabilities at each coding-pass
    // boundary (Table A.19); supported below. The remaining style bits
    // (arithmetic bypass, per-pass termination, vertically-causal contexts,
    // predictable termination, segmentation symbols) are not - reject them so
    // the image is skipped rather than mis-decoded.
    const supportedCbStyle = 0x02;
    if (style.cbStyle & ~supportedCbStyle != 0) {
      throw const FormatException('code-block style options');
    }
    if (scod & 1 != 0) {
      final widths = <int>[];
      final heights = <int>[];
      for (var r = 0; r <= style.levels; r++) {
        final pp = data[p + 5 + r];
        widths.add(pp & 0xF);
        heights.add(pp >> 4);
      }
      style.precinctWidths = widths;
      style.precinctHeights = heights;
    }
  }

  void _readQuant(int p, int length, _Quantization quant) {
    final sqcd = data[p];
    quant.style = sqcd & 0x1F;
    quant.guardBits = sqcd >> 5;
    final exponents = <int>[];
    final mantissas = <int>[];
    if (quant.style == 0) {
      for (var q = p + 1; q < p + length; q++) {
        exponents.add(data[q] >> 3);
        mantissas.add(0);
      }
    } else {
      quant.style = quant.style == 1 ? 1 : 2;
      for (var q = p + 1; q + 1 < p + length; q += 2) {
        final v = view.getUint16(q);
        exponents.add(v >> 11);
        mantissas.add(v & 0x7FF);
      }
    }
    quant.exponents = exponents;
    quant.mantissas = mantissas;
  }

  _CodingStyle _styleFor(int c) => codPerComponent[c] ?? cod;
  _Quantization _quantFor(int c) => qcdPerComponent[c] ?? qcd;

  /// Resolves [reduceLevels] against the codestream. A resolution skip is only
  /// applied when every component decomposes to the same number of levels, so
  /// the kept resolution index (and therefore the reduced plane dimensions) is
  /// uniform and the multiple-component transform stays dimension-aligned. The
  /// result is clamped to the shared level count. Non-uniform decompositions
  /// (rare in PDF JPX) fall back to a full decode.
  int _effectiveReduce() {
    if (reduceLevels <= 0 || components.isEmpty) return 0;
    final levels = _styleFor(0).levels;
    for (var c = 1; c < components.length; c++) {
      if (_styleFor(c).levels != levels) return 0;
    }
    return reduceLevels.clamp(0, levels);
  }

  // ---------- tile decoding ----------

  void _decodeTile(int index, Uint8List bitstream, List<Float32List?> planes,
      int outWidth, int outHeight, bool singleTile) {
    final tilesX = ((width - tileX0) / tileWidth).ceil();
    final tp = index % tilesX;
    final tq = index ~/ tilesX;
    final tx0 = math.max(tileX0 + tp * tileWidth, x0);
    final ty0 = math.max(tileY0 + tq * tileHeight, y0);
    final tx1 = math.min(tileX0 + (tp + 1) * tileWidth, width);
    final ty1 = math.min(tileY0 + (tq + 1) * tileHeight, height);

    final tileComponents = [
      for (var c = 0; c < components.length; c++)
        _TileComponent(tx0, ty0, tx1, ty1, _styleFor(c), _quantFor(c),
            components[c].depth),
    ];

    _decodePackets(bitstream, tileComponents);
    final reduce = _reduce;
    final workspace = _BitModelWorkspace();
    final results = [
      for (final tc in tileComponents) tc.reconstruct(reduce, workspace),
    ];

    // When a resolution skip is applied, reconstruct returns each tile
    // component at its kept resolution (2^reduce smaller); the plane geometry
    // below follows suit. reduce == 0 keeps the finest resolution, so w/h and
    // the offsets collapse to the original full-size arithmetic.
    final keptRes = tileComponents[0].resolutions[
        (tileComponents[0].style.levels - reduce)
            .clamp(0, tileComponents[0].style.levels)];
    final w = keptRes.x1 - keptRes.x0;
    final h = keptRes.y1 - keptRes.y0;
    if (cod.mct == 1 && results.length >= 3) {
      final a = results[0], b = results[1], c = results[2];
      final count = w * h;
      if (tileComponents[0].style.transform == 1) {
        for (var i = 0; i < count; i++) {
          final y = a[i], cb = b[i], cr = c[i];
          final g = y - ((cb + cr) * 0.25).floorToDouble();
          a[i] = cr + g; // red
          b[i] = g;
          c[i] = cb + g; // blue
        }
      } else {
        for (var i = 0; i < count; i++) {
          final y = a[i], cb = b[i], cr = c[i];
          a[i] = y + 1.402 * cr;
          b[i] = y - 0.344136 * cb - 0.714136 * cr;
          c[i] = y + 1.772 * cb;
        }
      }
    }

    final canvasX0 = _ceilDivPow2(x0, reduce);
    final canvasY0 = _ceilDivPow2(y0, reduce);
    for (var c = 0; c < results.length; c++) {
      final res = tileComponents[c].resolutions[
          (tileComponents[c].style.levels - reduce)
              .clamp(0, tileComponents[c].style.levels)];
      if (singleTile &&
          res.x0 == canvasX0 &&
          res.y0 == canvasY0 &&
          w == outWidth &&
          h == outHeight &&
          results[c].length == outWidth * outHeight) {
        // Zero-copy handoff for the common single-tile full-canvas case.
        planes[c] = results[c];
        continue;
      }
      final plane = planes[c] ??= Float32List(outWidth * outHeight);
      final rowOffset = (res.y0 - canvasY0) * outWidth + (res.x0 - canvasX0);
      for (var yy = 0; yy < h; yy++) {
        plane.setRange(rowOffset + yy * outWidth, rowOffset + yy * outWidth + w,
            results[c], yy * w);
      }
    }
  }

  void _decodePackets(Uint8List bitstream, List<_TileComponent> tcs) {
    final reader = _PacketReader(bitstream, sop: cod.sop, eph: cod.eph);
    final layers = cod.layers;
    final maxLevels = tcs.fold(0, (m, tc) => math.max(m, tc.style.levels));

    void packet(int c, int r, int p, int layer) {
      final tc = tcs[c];
      if (r > tc.style.levels) return;
      final resolution = tc.resolutions[r];
      if (p >= resolution.precinctCount) return;
      reader.readPacket(resolution, p, layer);
    }

    switch (cod.progression) {
      case 0: // LRCP
        for (var l = 0; l < layers; l++) {
          for (var r = 0; r <= maxLevels; r++) {
            for (var c = 0; c < tcs.length; c++) {
              final count = r <= tcs[c].style.levels
                  ? tcs[c].resolutions[r].precinctCount
                  : 0;
              for (var p = 0; p < count; p++) {
                packet(c, r, p, l);
              }
            }
          }
        }
      case 1: // RLCP
        for (var r = 0; r <= maxLevels; r++) {
          for (var l = 0; l < layers; l++) {
            for (var c = 0; c < tcs.length; c++) {
              final count = r <= tcs[c].style.levels
                  ? tcs[c].resolutions[r].precinctCount
                  : 0;
              for (var p = 0; p < count; p++) {
                packet(c, r, p, l);
              }
            }
          }
        }
      case 2: // RPCL
        for (var r = 0; r <= maxLevels; r++) {
          final count = tcs.fold(
              0,
              (m, tc) => math.max(m,
                  r <= tc.style.levels ? tc.resolutions[r].precinctCount : 0));
          for (var p = 0; p < count; p++) {
            for (var c = 0; c < tcs.length; c++) {
              for (var l = 0; l < layers; l++) {
                packet(c, r, p, l);
              }
            }
          }
        }
      default:
        throw const FormatException('unsupported progression order');
    }
  }
}

// ---------------------------------------------------------------------
// tile component: geometry, packets, tier-1, reconstruction
// ---------------------------------------------------------------------

class _TileComponent {
  _TileComponent(this.tcx0, this.tcy0, this.tcx1, this.tcy1, this.style,
      this.quant, this.depth) {
    for (var r = 0; r <= style.levels; r++) {
      resolutions.add(_Resolution(this, r));
    }
  }

  final int tcx0, tcy0, tcx1, tcy1;
  final _CodingStyle style;
  final _Quantization quant;
  final int depth;
  final resolutions = <_Resolution>[];

  /// Tier-1 decodes each band's code-blocks on demand, dequantizes, and runs
  /// the inverse wavelet. Returns the tile-component samples (still centered
  /// around zero - the DC shift happens later).
  Float32List reconstruct([int reduce = 0, _BitModelWorkspace? workspace]) {
    // Keep resolutions r0..keptR; the finest [reduce] levels are skipped
    // entirely — neither their code blocks (tier-1 MQ decode) nor their
    // inverse-wavelet synthesis step run. keptR == levels (reduce 0) restores
    // the full decode.
    final keptR = (style.levels - reduce).clamp(0, style.levels);
    final ws = workspace ?? _BitModelWorkspace();

    final reversible = style.transform == 1;
    // start with the r0 LL band and synthesize upwards
    var current = resolutions[0].bands[0].dequantize(this, reversible, ws);
    var x0 = resolutions[0].x0, y0 = resolutions[0].y0;
    var x1 = resolutions[0].x1, y1 = resolutions[0].y1;
    for (var r = 1; r <= keptR; r++) {
      final resolution = resolutions[r];
      current = _inverseDwt(
        ll: current,
        llX0: x0,
        llY0: y0,
        llX1: x1,
        llY1: y1,
        hl: resolution.bands[0].dequantize(this, reversible, ws),
        lh: resolution.bands[1].dequantize(this, reversible, ws),
        hh: resolution.bands[2].dequantize(this, reversible, ws),
        bands: resolution.bands,
        x0: resolution.x0,
        y0: resolution.y0,
        x1: resolution.x1,
        y1: resolution.y1,
        reversible: reversible,
      );
      x0 = resolution.x0;
      y0 = resolution.y0;
      x1 = resolution.x1;
      y1 = resolution.y1;
    }
    return current;
  }
}

class _Resolution {
  _Resolution(_TileComponent tc, this.r) {
    final shift = tc.style.levels - r;
    x0 = _ceilDiv(tc.tcx0, 1 << shift);
    y0 = _ceilDiv(tc.tcy0, 1 << shift);
    x1 = _ceilDiv(tc.tcx1, 1 << shift);
    y1 = _ceilDiv(tc.tcy1, 1 << shift);

    final ppx = tc.style.precinctWidth(r);
    final ppy = tc.style.precinctHeight(r);
    precinctsX = x1 > x0 ? _ceilDiv(x1, 1 << ppx) - (x0 >> ppx) : 0;
    precinctsY = y1 > y0 ? _ceilDiv(y1, 1 << ppy) - (y0 >> ppy) : 0;

    if (r == 0) {
      bands.add(_Band(this, tc, 0, 0, 0, shift));
    } else {
      bands.add(_Band(this, tc, 1, 0, 1, shift)); // HL
      bands.add(_Band(this, tc, 0, 1, 1, shift)); // LH
      bands.add(_Band(this, tc, 1, 1, 2, shift)); // HH
    }
  }

  final int r;
  late final int x0, y0, x1, y1;
  late final int precinctsX, precinctsY;
  final bands = <_Band>[];

  int get precinctCount => math.max(precinctsX * precinctsY, 0);
}

class _Band {
  _Band(this.resolution, _TileComponent tc, int xob, int yob, this.gain,
      int shift) {
    // quantization parameters for this band (T.800 E.1)
    final r = resolution.r;
    family = r == 0 ? 0 : (xob == 1 && yob == 0 ? 1 : (xob == 1 ? 2 : 0));
    final subbandIndex = r == 0
        ? 0
        : (r - 1) * 3 + (family == 1 ? 0 : (family == 0 ? 1 : 2)) + 1;
    final quant = tc.quant;
    final int eps;
    final int mu;
    if (quant.style == 1) {
      eps = quant.exponents[0] - (tc.style.levels - r);
      mu = quant.mantissas[0];
    } else {
      final i = math.min(subbandIndex, quant.exponents.length - 1);
      eps = quant.exponents[i];
      mu = quant.mantissas[i];
    }
    mb = quant.guardBits + eps - 1;
    delta = tc.style.transform == 1
        ? 1.0
        : math.pow(2, tc.depth + gain - eps).toDouble() * (1 + mu / 2048);
    _buildGeometry(tc, xob, yob, shift);
  }

  void _buildGeometry(_TileComponent tc, int xob, int yob, int shift) {
    // band rectangle (T.800 B.5); for r=0 the band equals the resolution
    final r = resolution.r;
    if (r == 0) {
      x0 = resolution.x0;
      y0 = resolution.y0;
      x1 = resolution.x1;
      y1 = resolution.y1;
    } else {
      final denominator = 1 << (shift + 1);
      final half = 1 << shift;
      x0 = _ceilDiv(tc.tcx0 - half * xob, denominator);
      y0 = _ceilDiv(tc.tcy0 - half * yob, denominator);
      x1 = _ceilDiv(tc.tcx1 - half * xob, denominator);
      y1 = _ceilDiv(tc.tcy1 - half * yob, denominator);
    }

    // code-block grid; blocks are also bounded by precincts, which at
    // the default size (2^15) never split them
    final ppx = tc.style.precinctWidth(r) - (r == 0 ? 0 : 1);
    final ppy = tc.style.precinctHeight(r) - (r == 0 ? 0 : 1);
    final cbw = math.min(tc.style.cbWidthExp, ppx);
    final cbh = math.min(tc.style.cbHeightExp, ppy);
    cbWidthExp = cbw;
    cbHeightExp = cbh;

    if (x1 <= x0 || y1 <= y0) return;
    final gx0 = x0 >> cbw, gx1 = _ceilDiv(x1, 1 << cbw);
    final gy0 = y0 >> cbh, gy1 = _ceilDiv(y1, 1 << cbh);
    for (var gy = gy0; gy < gy1; gy++) {
      for (var gx = gx0; gx < gx1; gx++) {
        final bx0 = math.max(gx << cbw, x0);
        final by0 = math.max(gy << cbh, y0);
        final bx1 = math.min((gx + 1) << cbw, x1);
        final by1 = math.min((gy + 1) << cbh, y1);
        blocks.add(_CodeBlock(bx0, by0, bx1, by1));
      }
    }
    // assign blocks to precincts by position (raster order per precinct)
    final precinctWidth = 1 << (tc.style.precinctWidth(r) - (r == 0 ? 0 : 1));
    final precinctHeight = 1 << (tc.style.precinctHeight(r) - (r == 0 ? 0 : 1));
    final precinctTotal = resolution.precinctCount;
    final pxBase = x0 ~/ precinctWidth;
    final pyBase = y0 ~/ precinctHeight;
    final pxStride = math.max(resolution.precinctsX, 1);
    final grouped =
        List<List<_CodeBlock>>.generate(precinctTotal, (_) => <_CodeBlock>[]);
    for (final block in blocks) {
      final px = (block.x0 ~/ precinctWidth) - pxBase;
      final py = (block.y0 ~/ precinctHeight) - pyBase;
      final p = py * pxStride + px;
      block.precinct = p;
      if (p >= 0 && p < precinctTotal) {
        grouped[p].add(block);
      }
    }
    _blocksByPrecinct = grouped;
    precinctOrigins = Int32List(precinctTotal * 2);
    inclusionTrees = List.generate(precinctTotal, (p) {
      final list = grouped[p];
      var w = 0, h = 0;
      if (list.isNotEmpty) {
        var minX = list[0].x0 >> cbw;
        var maxX = minX;
        var minY = list[0].y0 >> cbh;
        var maxY = minY;
        for (var i = 1; i < list.length; i++) {
          final bx = list[i].x0 >> cbw;
          final by = list[i].y0 >> cbh;
          if (bx < minX) minX = bx;
          if (bx > maxX) maxX = bx;
          if (by < minY) minY = by;
          if (by > maxY) maxY = by;
        }
        precinctOrigins[p * 2] = minX;
        precinctOrigins[p * 2 + 1] = minY;
        w = maxX - minX + 1;
        h = maxY - minY + 1;
      }
      return (_TagTree(w, h), _TagTree(w, h));
    });
  }

  final _Resolution resolution;
  final int gain;
  late final int family; // 0: LL/LH, 1: HL, 2: HH (context tables)
  late final int mb; // magnitude bit-planes
  late final double delta; // quantization step (1.0 when reversible)
  late final int x0, y0, x1, y1;
  late int cbWidthExp, cbHeightExp;
  final blocks = <_CodeBlock>[];
  List<List<_CodeBlock>> _blocksByPrecinct = const [];
  Int32List precinctOrigins = Int32List(0);
  List<(_TagTree, _TagTree)> inclusionTrees = const [];

  List<_CodeBlock> blocksOf(int precinct) =>
      precinct >= 0 && precinct < _blocksByPrecinct.length
          ? _blocksByPrecinct[precinct]
          : const [];
}

int _ceilDiv(int a, int b) => (a / b).ceil();

/// `ceil(a / 2^s)` for non-negative [a] with integer shifts (T.800 ceildivpow2)
/// — avoids the floating divide in [_ceilDiv] on the resolution-skip hot path
/// and stays exact for the large dimensions a reduced JPX can carry.
int _ceilDivPow2(int a, int s) => (a + ((1 << s) - 1)) >> s;

// ---------------------------------------------------------------------
// packets
// ---------------------------------------------------------------------

class _CodeBlock {
  _CodeBlock(this.x0, this.y0, this.x1, this.y1);

  final int x0, y0, x1, y1;
  int precinct = 0;

  bool included = false;
  int zeroBitPlanes = 0;
  int lBlock = 3;
  int passCount = 0;
  final segments = <Uint8List>[];

  int get width => x1 - x0;
  int get height => y1 - y0;

  /// Decodes this code-block's bit-planes into [workspace]. Returns false
  /// when the block has no coded data (all coefficients are zero).
  bool decodeInto(
      _BitModelWorkspace workspace, int mb, int family, int cbStyle) {
    final planes = mb - zeroBitPlanes;
    if (segments.isEmpty || width <= 0 || height <= 0 || planes <= 0) {
      return false;
    }
    final data = _JpxParser._concat(segments);
    workspace.prepare(width * height);
    final model =
        _BitModel(width, height, planes, family, MqDecoder(data), workspace)
          ..resetOnPass = cbStyle & 0x02 != 0;
    model.decodePasses(passCount);
    return true;
  }
}

/// Reads packet headers (with bit stuffing, SOP/EPH markers) and slices
/// out the code-block contributions.
class _PacketReader {
  _PacketReader(this.data, {required this.sop, required this.eph});

  final Uint8List data;
  final bool sop;
  final bool eph;
  int _p = 0;
  int _buffer = 0;
  int _bits = 0;

  int _readBit() {
    if (_bits == 0) {
      if (_p >= data.length) return 0;
      final previous = _p > 0 ? data[_p - 1] : 0;
      _buffer = data[_p++];
      _bits = previous == 0xFF ? 7 : 8;
    }
    _bits--;
    return (_buffer >> _bits) & 1;
  }

  int _readBits(int count) {
    var v = 0;
    for (var i = 0; i < count; i++) {
      v = (v << 1) | _readBit();
    }
    return v;
  }

  void _alignToByte() {
    _bits = 0;
    // a stuffed 0xFF consumes the following 0 bit with the next byte
    if (_p > 0 && _p < data.length && data[_p - 1] == 0xFF) {
      _p++;
    }
  }

  void readPacket(_Resolution resolution, int precinct, int layer) {
    if (sop &&
        _p + 6 <= data.length &&
        data[_p] == 0xFF &&
        data[_p + 1] == 0x91) {
      _p += 6;
    }
    final contributions = <(_CodeBlock, int)>[];
    final nonEmpty = _readBit();
    if (nonEmpty == 1) {
      for (var bandIndex = 0;
          bandIndex < resolution.bands.length;
          bandIndex++) {
        final band = resolution.bands[bandIndex];
        if (band.x1 <= band.x0 || band.y1 <= band.y0) continue;
        final blocks = band.blocksOf(precinct);
        if (blocks.isEmpty) continue;
        final (inclusionTree, zeroTree) = band.inclusionTrees[precinct];
        final originX = band.precinctOrigins[precinct * 2];
        final originY = band.precinctOrigins[precinct * 2 + 1];
        for (final block in blocks) {
          final i = (block.x0 >> band.cbWidthExp) - originX;
          final j = (block.y0 >> band.cbHeightExp) - originY;
          bool includedNow;
          if (!block.included) {
            includedNow = inclusionTree.decode(this, i, j, layer + 1);
          } else {
            includedNow = _readBit() == 1;
          }
          if (!includedNow) continue;
          if (!block.included) {
            block.included = true;
            block.zeroBitPlanes = zeroTree.decodeValue(this, i, j);
          }
          final passes = _readPassCount();
          var lBlock = block.lBlock;
          while (_readBit() == 1) {
            lBlock++;
          }
          block.lBlock = lBlock;
          final lengthBits = lBlock + (math.log(passes) / math.ln2).floor();
          final length = _readBits(lengthBits);
          block.passCount += passes;
          contributions.add((block, length));
        }
      }
    }
    _alignToByte();
    if (eph &&
        _p + 2 <= data.length &&
        data[_p] == 0xFF &&
        data[_p + 1] == 0x92) {
      _p += 2;
    }
    for (final (block, length) in contributions) {
      final end = math.min(_p + length, data.length);
      block.segments.add(Uint8List.sublistView(data, _p, end));
      _p = end;
    }
  }

  int _readPassCount() {
    if (_readBit() == 0) return 1;
    if (_readBit() == 0) return 2;
    final two = _readBits(2);
    if (two < 3) return 3 + two;
    final five = _readBits(5);
    if (five < 31) return 6 + five;
    return 37 + _readBits(7);
  }
}

/// Tag tree (T.800 B.10.2).
class _TagTree {
  _TagTree(int width, int height) {
    var w = math.max(width, 1);
    var h = math.max(height, 1);
    while (true) {
      _widths.add(w);
      _values.add(Int32List(w * h));
      _known.add(Uint8List(w * h));
      if (w == 1 && h == 1) break;
      w = _ceilDiv(w, 2);
      h = _ceilDiv(h, 2);
    }
  }

  final _widths = <int>[];
  final _values = <Int32List>[];
  final _known = <Uint8List>[];

  /// Returns whether the value at (i, j) is < [threshold], consuming
  /// exactly the bits the encoder emitted for this query.
  bool decode(_PacketReader reader, int i, int j, int threshold) {
    final levels = _values.length;
    var low = 0;
    for (var level = levels - 1; level >= 0; level--) {
      final x = i >> level;
      final y = j >> level;
      final index = y * _widths[level] + x;
      if (_values[level][index] < low) _values[level][index] = low;
      while (_known[level][index] == 0 && _values[level][index] < threshold) {
        if (reader._readBit() == 1) {
          _known[level][index] = 1;
        } else {
          _values[level][index]++;
        }
      }
      if (_known[level][index] == 0) return false;
      low = _values[level][index];
    }
    return _values[0][j * _widths[0] + i] < threshold;
  }

  /// Fully resolves the value at (i, j) (used for zero bit-planes).
  int decodeValue(_PacketReader reader, int i, int j) {
    var threshold = 1;
    while (!decode(reader, i, j, threshold)) {
      threshold++;
    }
    return _values[0][j * _widths[0] + i];
  }
}

// ---------------------------------------------------------------------
// tier-1: EBCOT bit-plane decoding
// ---------------------------------------------------------------------

/// Zero-coding context (0-8) per band family (0: LL/LH, 1: HL, 2: HH),
/// indexed by a coefficient's packed neighbour byte (see
/// [_BitModel._neighbors]). The packed value peaks at 0x4A (h 2, v 2, d 4),
/// so 128 entries cover every reachable state.
final List<Uint8List> _zcTables = [
  for (var family = 0; family < 3; family++)
    Uint8List.fromList([
      for (var packed = 0; packed < 128; packed++)
        _zcContextOf(family, packed & 3, (packed >> 2) & 3, (packed >> 4) & 7),
    ]),
];

/// Zero-coding context lookup (T.800 Table D.1): significant neighbours
/// (h, v, d) -> context, per band family.
int _zcContextOf(int family, int h, int v, int d) {
  if (family == 1) {
    // HL: horizontal and vertical swap roles
    final t = h;
    h = v;
    v = t;
  }
  if (family == 2) {
    // HH: diagonal-dominated table
    if (d >= 3) return 8;
    if (d == 2) return h + v > 0 ? 7 : 6;
    if (d == 1) return h + v >= 2 ? 5 : (h + v == 1 ? 4 : 3);
    return h + v >= 2 ? 2 : (h + v == 1 ? 1 : 0);
  }
  if (h == 2) return 8;
  if (h == 1) {
    if (v >= 1) return 7;
    return d >= 1 ? 6 : 5;
  }
  if (v == 2) return 4;
  if (v == 1) return 3;
  if (d >= 2) return 2;
  return d == 1 ? 1 : 0;
}

/// Reusable scratch buffers for Tier-1 code-block decoding across a tile,
/// eliminating per-code-block array allocations and peak coefficient memory.
class _BitModelWorkspace {
  Int32List magnitudes = Int32List(0);
  Int8List lowPlanes = Int8List(0);

  /// Packed per-coefficient state:
  /// - bits 0..6 (`0x007F`): neighbour significance counts (h:0-1, v:2-3, d:4-6)
  /// - bit 7 (`0x0080`): significant
  /// - bit 8 (`0x0100`): sign (1 = negative)
  /// - bit 9 (`0x0200`): refined
  /// - bit 10 (`0x0400`): visited in current significance pass
  Uint16List flags = Uint16List(0);

  final Int8List mps = Int8List(19);
  final Uint8List index = Uint8List(19);

  void prepare(int size) {
    if (magnitudes.length < size) {
      magnitudes = Int32List(size);
      lowPlanes = Int8List(size);
      flags = Uint16List(size);
    } else {
      magnitudes.fillRange(0, size, 0);
      lowPlanes.fillRange(0, size, 0);
      flags.fillRange(0, size, 0);
    }
    resetContexts();
  }

  void resetContexts() {
    mps.fillRange(0, 19, 0);
    index.fillRange(0, 19, 0);
    index[0] = 4; // first ZC context
    index[17] = 3; // run-length
    index[18] = 46; // uniform
  }
}

class _BitModel {
  _BitModel(this.width, this.height, this.planes, this.family, this.decoder,
      this._workspace)
      : magnitudes = _workspace.magnitudes,
        lowPlanes = _workspace.lowPlanes,
        _flags = _workspace.flags,
        _mps = _workspace.mps,
        _index = _workspace.index,
        _zc = _zcTables[family];

  final int width, height, planes;
  final int family;
  final MqDecoder decoder;
  final _BitModelWorkspace _workspace;
  final Int32List magnitudes;
  final Int8List lowPlanes;
  final Uint16List _flags;

  /// This band family's row of [_zcTables], hoisted out of the hot path.
  final Uint8List _zc;
  final Int8List _mps;
  final Uint8List _index;
  int planesDecoded = 0;

  /// Code-block style bit 1 (0x02): reset the MQ context states to their
  /// initial values at the start of every coding pass (Table A.19).
  bool resetOnPass = false;

  /// Sign coding: context 9–13 plus an XOR bit, from the H/V neighbor
  /// significance/sign contributions, packed as `context | xorBit << 8`.
  int _scContext(int x, int y, int index) {
    var h = 0;
    var v = 0;
    final flags = _flags;
    if (x > 0) {
      final f = flags[index - 1];
      if ((f & 0x80) != 0) h += (f & 0x100) == 0 ? 1 : -1;
    }
    if (x + 1 < width) {
      final f = flags[index + 1];
      if ((f & 0x80) != 0) h += (f & 0x100) == 0 ? 1 : -1;
    }
    if (y > 0) {
      final f = flags[index - width];
      if ((f & 0x80) != 0) v += (f & 0x100) == 0 ? 1 : -1;
    }
    if (y + 1 < height) {
      final f = flags[index + width];
      if ((f & 0x80) != 0) v += (f & 0x100) == 0 ? 1 : -1;
    }
    h = h < -1 ? -1 : (h > 1 ? 1 : h);
    v = v < -1 ? -1 : (v > 1 ? 1 : v);
    return _signContexts[(h + 1) * 3 + v + 1];
  }

  /// [_scContext]'s table (T.800 Table D.3), indexed `(h + 1) * 3 + v + 1`
  /// for clamped contributions h, v in -1..1: the context, plus the XOR bit
  /// at bit 8.
  static const _signContexts = [
    13 | 1 << 8, 12 | 1 << 8, 11 | 1 << 8, // h = -1
    10 | 1 << 8, 9, 10, // h = 0
    11, 12, 13, // h = 1
  ];

  /// Decodes the sign of the coefficient at ([x], [y]) that just became
  /// significant in [plane], and records it.
  void _decodeSign(int x, int y, int index, int bit, int plane) {
    final sc = _scContext(x, y, index);
    final sign = decoder.decode(_mps, _index, sc & 0xFF) ^ (sc >> 8);
    _markSignificant(x, y, index, sign);
    magnitudes[index] = bit;
    lowPlanes[index] = plane;
  }

  /// Marks the coefficient at ([x], [y]) significant (with [sign]) and bumps
  /// its eight neighbours' counts in bits 0..6 of [_flags]. A coefficient
  /// becomes significant at most once per code block, so counts peak at 0x4A
  /// and never overflow into bit 7 (`0x80`).
  void _markSignificant(int x, int y, int index, int sign) {
    final flags = _flags;
    flags[index] |= 0x80 | (sign << 8);
    final left = x > 0;
    final right = x + 1 < width;
    if (y > 0) {
      final i = index - width;
      if (left) flags[i - 1] += 0x10;
      if (right) flags[i + 1] += 0x10;
      flags[i] += 0x04;
    }
    if (y + 1 < height) {
      final i = index + width;
      if (left) flags[i - 1] += 0x10;
      if (right) flags[i + 1] += 0x10;
      flags[i] += 0x04;
    }
    if (left) flags[index - 1] += 0x01;
    if (right) flags[index + 1] += 0x01;
  }

  void decodePasses(int passCount) {
    var plane = planes - 1;
    var pass = 0;
    // the first pass is always a cleanup pass on the top plane
    var passType = 2;
    while (pass < passCount && plane >= 0) {
      // Reset the context states (but not the arithmetic decoder register) at
      // each coding-pass boundary when the reset flag is set. The first reset
      // matches the constructor's initial state, so it is a harmless no-op.
      if (resetOnPass) _workspace.resetContexts();
      switch (passType) {
        case 0:
          _significancePass(plane);
        case 1:
          _refinementPass(plane);
        case 2:
          _cleanupPass(plane);
      }
      pass++;
      if (passType == 2) {
        plane--;
        passType = 0;
      } else {
        passType++;
      }
    }
    planesDecoded = plane + 1;
  }

  void _significancePass(int plane) {
    final bit = 1 << plane;
    final flags = _flags;
    final zc = _zc;
    final mps = _mps;
    final idx = _index;
    final w = width;
    for (var y0 = 0; y0 < height; y0 += 4) {
      final y1 = y0 + 4 < height ? y0 + 4 : height;
      for (var x = 0; x < w; x++) {
        for (var y = y0, index = y0 * w + x; y < y1; y++, index += w) {
          final f = flags[index];
          if ((f & 0x80) != 0) continue;
          final n = f & 0x7F;
          if (n == 0) continue;
          flags[index] = f | 0x400; // visited
          if (decoder.decode(mps, idx, zc[n]) == 1) {
            _decodeSign(x, y, index, bit, plane);
          }
        }
      }
    }
  }

  void _refinementPass(int plane) {
    final bit = 1 << plane;
    final flags = _flags;
    final mps = _mps;
    final idx = _index;
    final w = width;
    for (var y0 = 0; y0 < height; y0 += 4) {
      final y1 = y0 + 4 < height ? y0 + 4 : height;
      for (var x = 0; x < w; x++) {
        for (var y = y0, index = y0 * w + x; y < y1; y++, index += w) {
          final f = flags[index];
          if ((f & 0x480) != 0x80) continue; // need significant && !visited
          int context;
          if ((f & 0x200) == 0) {
            context = (f & 0x7F) != 0 ? 15 : 14;
            flags[index] = f | 0x200; // refined
          } else {
            context = 16;
          }
          final d = decoder.decode(mps, idx, context);
          if (d == 1) magnitudes[index] |= bit;
          lowPlanes[index] = plane;
        }
      }
    }
  }

  void _cleanupPass(int plane) {
    final bit = 1 << plane;
    final flags = _flags;
    final zc = _zc;
    final mps = _mps;
    final idx = _index;
    final w = width;
    for (var y0 = 0; y0 < height; y0 += 4) {
      final columnHeight = height - y0 < 4 ? height - y0 : 4;
      final y1 = y0 + columnHeight;
      for (var x = 0; x < w; x++) {
        var y = y0;
        final top = y0 * w + x;
        // run-length mode: the whole 4-column is insignificant with no
        // significant neighbors and nothing visited (sign & refined are also
        // 0 for insignificant coefficients, so flags[i] == 0 checks all three).
        if (columnHeight == 4 &&
            (flags[top] |
                    flags[top + w] |
                    flags[top + 2 * w] |
                    flags[top + 3 * w]) ==
                0) {
          if (decoder.decode(mps, idx, 17) == 0) {
            continue; // all four stay insignificant (and none was visited)
          }
          final position = (decoder.decode(mps, idx, 18) << 1) |
              decoder.decode(mps, idx, 18);
          y = y0 + position;
          // the coefficient at `position` is significant by definition
          _decodeSign(x, y, y * w + x, bit, plane);
          y++;
        }
        for (var index = y * w + x; y < y1; y++, index += w) {
          final f = flags[index];
          if ((f & 0x480) != 0) continue; // significant || visited
          if (decoder.decode(mps, idx, zc[f & 0x7F]) == 1) {
            _decodeSign(x, y, index, bit, plane);
          }
        }
        for (var k = 0, ci = top; k < columnHeight; k++, ci += w) {
          flags[ci] &= 0xFBFF; // clear visited bit (0x400)
        }
      }
    }
  }
}

// ---------------------------------------------------------------------
// dequantization and inverse wavelet
// ---------------------------------------------------------------------

extension on _Band {
  /// Tier-1 decodes and dequantizes every code-block of this band into a
  /// single band-sized float buffer using reusable [workspace].
  Float32List dequantize(
      _TileComponent tc, bool reversible, _BitModelWorkspace workspace) {
    final w = x1 - x0, h = y1 - y0;
    final out = Float32List(math.max(w * h, 0));
    if (w <= 0 || h <= 0) return out;

    final cbStyle = tc.style.cbStyle;
    final scale = delta;
    for (final block in blocks) {
      if (!block.decodeInto(workspace, mb, family, cbStyle)) continue;
      final mags = workspace.magnitudes;
      final flags = workspace.flags;
      final lows = workspace.lowPlanes;
      final bw = block.width;
      final bh = block.height;
      final bxOff = block.x0 - x0;
      final byOff = block.y0 - y0;
      for (var by = 0; by < bh; by++) {
        final row = (byOff + by) * w + bxOff;
        final bRow = by * bw;
        for (var bx = 0; bx < bw; bx++) {
          final i = bRow + bx;
          final magnitude = mags[i];
          if (magnitude == 0) continue;
          // add the mid-point of this coefficient's undecoded tail
          var value = magnitude.toDouble();
          final low = lows[i];
          if (low > 0) value += 1 << (low - 1);
          if ((flags[i] & 0x100) != 0) value = -value;
          out[row + bx] = reversible ? value : value * scale;
        }
      }
    }
    return out;
  }
}

Float32List _inverseDwt({
  required Float32List ll,
  required int llX0,
  required int llY0,
  required int llX1,
  required int llY1,
  required Float32List hl,
  required Float32List lh,
  required Float32List hh,
  required List<_Band> bands,
  required int x0,
  required int y0,
  required int x1,
  required int y1,
  required bool reversible,
}) {
  final w = x1 - x0, h = y1 - y0;
  final out = Float32List(w * h);

  // 2D interleave (T.800 F.3.2): LL at (even, even), HL at (odd, even),
  // LH at (even, odd), HH at (odd, odd) in the resolution grid
  final hlBand = bands[0], lhBand = bands[1], hhBand = bands[2];
  void scatter(Float32List source, int sx0, int sy0, int sx1, int sy1,
      int parityX, int parityY) {
    final sw = sx1 - sx0;
    // the source columns whose target column 2*sx + parityX - x0 is in [0, w)
    var first = sx0;
    while (first < sx1 && 2 * first + parityX - x0 < 0) {
      first++;
    }
    var end = sx1;
    while (end > first && 2 * (end - 1) + parityX - x0 >= w) {
      end--;
    }
    for (var sy = sy0; sy < sy1; sy++) {
      final ty = 2 * sy + parityY - y0;
      if (ty < 0 || ty >= h) continue;
      var t = ty * w + 2 * first + parityX - x0;
      var s = (sy - sy0) * sw + (first - sx0);
      for (var sx = first; sx < end; sx++, t += 2, s++) {
        out[t] = source[s];
      }
    }
  }

  scatter(ll, llX0, llY0, llX1, llY1, 0, 0);
  scatter(hl, hlBand.x0, hlBand.y0, hlBand.x1, hlBand.y1, 1, 0);
  scatter(lh, lhBand.x0, lhBand.y0, lhBand.x1, lhBand.y1, 0, 1);
  scatter(hh, hhBand.x0, hhBand.y0, hhBand.x1, hhBand.y1, 1, 1);

  // horizontal then vertical 1D synthesis
  _synthesizeRows(out, w, h, x0, reversible);
  _synthesizeColumns(out, w, h, y0, reversible);
  return out;
}

/// The horizontal pass of [_inverseDwt]: in-place 1D inverse wavelet along
/// every row of the row-major [w]x[h] plane [out], whose first column sits
/// at global index [x0] (parity decides low/high classification).
///
/// Symmetric boundary handling mirrors index -1 to 1 and w to w - 2, which
/// preserves parity, so each lifting step only reads samples of the
/// *opposite* parity to the ones it writes and runs in place. The plane is
/// indexed directly: a per-row view plus closure calls made this pass several
/// times slower than the arithmetic.
void _synthesizeRows(Float32List out, int w, int h, int x0, bool reversible) {
  if (w == 1) {
    // a single column at odd parity is pure high-pass
    if (x0.isOdd) {
      for (var y = 0; y < h; y++) {
        out[y] = reversible ? out[y] / 2 : out[y] * 0.5;
      }
    }
    return;
  }
  final evenStart = x0.isEven ? 0 : 1;
  final oddStart = 1 - evenStart;
  for (var y = 0; y < h; y++) {
    final t = y * w;
    if (reversible) {
      _liftRow53Low(out, t, w, evenStart);
      _liftRow53High(out, t, w, oddStart);
      continue;
    }
    for (var i = t + evenStart; i < t + w; i += 2) {
      out[i] *= _k97;
    }
    for (var i = t + oddStart; i < t + w; i += 2) {
      out[i] /= _k97;
    }
    _liftRow(out, t, w, _delta97, evenStart);
    _liftRow(out, t, w, _gamma97, oddStart);
    _liftRow(out, t, w, _beta97, evenStart);
    _liftRow(out, t, w, _alpha97, oddStart);
  }
}

/// One 9/7 lifting step along the [w]-sample row at [t] of [out], over the
/// samples of parity [start]. The two edge samples read their mirrored
/// neighbour (-1 -> 1, w -> w - 2); the interior loop needs no edge test.
void _liftRow(Float32List out, int t, int w, double coefficient, int start) {
  final last = w - 1;
  var i = start;
  if (i == 0) {
    out[t] -= coefficient * (out[t + 1] + out[t + 1]);
    i = 2;
  }
  final interiorEnd = t + last;
  var k = t + i;
  for (; k < interiorEnd; k += 2) {
    out[k] -= coefficient * (out[k - 1] + out[k + 1]);
  }
  if (k == interiorEnd) {
    out[k] -= coefficient * (out[k - 1] + out[t + w - 2]);
  }
}

/// Even (low-pass) 5/3 lifting step along a row without per-row closures.
void _liftRow53Low(Float32List out, int t, int w, int start) {
  final last = w - 1;
  var i = start;
  if (i == 0) {
    out[t] -= ((out[t + 1] + out[t + 1] + 2) * 0.25).floorToDouble();
    i = 2;
  }
  final interiorEnd = t + last;
  var k = t + i;
  for (; k < interiorEnd; k += 2) {
    out[k] -= ((out[k - 1] + out[k + 1] + 2) * 0.25).floorToDouble();
  }
  if (k == interiorEnd) {
    out[k] -= ((out[k - 1] + out[t + w - 2] + 2) * 0.25).floorToDouble();
  }
}

/// Odd (high-pass) 5/3 lifting step along a row without per-row closures.
void _liftRow53High(Float32List out, int t, int w, int start) {
  final last = w - 1;
  var i = start;
  if (i == 0) {
    out[t] += ((out[t + 1] + out[t + 1]) * 0.5).floorToDouble();
    i = 2;
  }
  final interiorEnd = t + last;
  var k = t + i;
  for (; k < interiorEnd; k += 2) {
    out[k] += ((out[k - 1] + out[k + 1]) * 0.5).floorToDouble();
  }
  if (k == interiorEnd) {
    out[k] += ((out[k - 1] + out[t + w - 2]) * 0.5).floorToDouble();
  }
}

/// The vertical pass of [_inverseDwt]: the same 1D synthesis as
/// [_synthesizeRows] down every column of the row-major [w]x[h] plane [out]
/// at once. Each lifting step walks whole
/// rows - row `i` updated from rows `i - 1` and `i + 1` - so memory is read
/// in order instead of one strided column at a time (gathering each column
/// into a scratch buffer and back was most of a large image's decode). Every
/// sample sees the same float operations in the same order as the column
/// form did, so the result is bit-identical.
void _synthesizeColumns(
    Float32List out, int w, int h, int y0, bool reversible) {
  if (h == 1) {
    // a single row at odd parity is pure high-pass
    if (y0.isOdd) {
      for (var x = 0; x < w; x++) {
        out[x] = reversible ? out[x] * 0.5 : out[x] * 0.5;
      }
    }
    return;
  }
  final evenStart = y0.isEven ? 0 : 1;
  final oddStart = 1 - evenStart;
  final last = h - 1;
  if (reversible) {
    for (var i = evenStart; i < h; i += 2) {
      final a = i == 0 ? w : (i - 1) * w;
      final b = i == last ? (h - 2) * w : (i + 1) * w;
      final t = i * w;
      for (var x = 0; x < w; x++) {
        out[t + x] -= ((out[a + x] + out[b + x] + 2) * 0.25).floorToDouble();
      }
    }
    for (var i = oddStart; i < h; i += 2) {
      final a = i == 0 ? w : (i - 1) * w;
      final b = i == last ? (h - 2) * w : (i + 1) * w;
      final t = i * w;
      for (var x = 0; x < w; x++) {
        out[t + x] += ((out[a + x] + out[b + x]) * 0.5).floorToDouble();
      }
    }
    return;
  }
  for (var i = evenStart; i < h; i += 2) {
    final t = i * w;
    for (var x = 0; x < w; x++) {
      out[t + x] *= _k97;
    }
  }
  for (var i = oddStart; i < h; i += 2) {
    final t = i * w;
    for (var x = 0; x < w; x++) {
      out[t + x] /= _k97;
    }
  }
  _liftCol97(out, w, h, _delta97, evenStart);
  _liftCol97(out, w, h, _gamma97, oddStart);
  _liftCol97(out, w, h, _beta97, evenStart);
  _liftCol97(out, w, h, _alpha97, oddStart);
}

void _liftCol97(Float32List out, int w, int h, double coefficient, int start) {
  final last = h - 1;
  for (var i = start; i < h; i += 2) {
    final a = i == 0 ? w : (i - 1) * w;
    final b = i == last ? (h - 2) * w : (i + 1) * w;
    final t = i * w;
    for (var x = 0; x < w; x++) {
      out[t + x] -= coefficient * (out[a + x] + out[b + x]);
    }
  }
}

// 9/7 lifting constants (T.800 F.4.8.2).
const _k97 = 1.230174104914;
const _alpha97 = -1.586134342059924;
const _beta97 = -0.052980118572961;
const _gamma97 = 0.882911075530934;
const _delta97 = 0.443506852043971;
