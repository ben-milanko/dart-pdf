import 'dart:math' as math;
import 'dart:typed_data';

import 'color.dart';
import 'function.dart';
import 'matrix.dart';

/// One mesh vertex in page space.
class PdfMeshVertex {
  const PdfMeshVertex(this.x, this.y, this.color);

  final double x;
  final double y;
  final PdfColor color;
}

/// A triangle mesh with per-vertex colors - the decoded form of mesh
/// shadings (types 4–7). Patch meshes arrive pre-subdivided; devices only
/// ever see Gouraud triangles.
class PdfMesh {
  const PdfMesh(this.vertices, this.triangles);

  final List<PdfMeshVertex> vertices;

  /// Vertex indices, three per triangle.
  final List<int> triangles;

  PdfColor get averageColor {
    var r = 0.0, g = 0.0, b = 0.0;
    for (final v in vertices) {
      r += v.color.red;
      g += v.color.green;
      b += v.color.blue;
    }
    final n = vertices.isEmpty ? 1 : vertices.length;
    return PdfColor(r / n, g / n, b / n);
  }
}

/// Decodes the bit-packed vertex/patch data of mesh shadings.
class PdfMeshParser {
  PdfMeshParser({
    required Uint8List data,
    required this.shadingType,
    required this.bitsPerCoordinate,
    required this.bitsPerComponent,
    required this.bitsPerFlag,
    required this.decode,
    required this.components,
    required this.verticesPerRow,
    required this.function,
    required this.toColor,
    required this.transform,
  }) : _reader = _BitReader(data);

  final int shadingType;
  final int bitsPerCoordinate;
  final int bitsPerComponent;
  final int bitsPerFlag;
  final List<double> decode;
  final int components;
  final int verticesPerRow;
  final PdfFunction? function;

  /// Maps the vertices' colour values, in the shading's own colour space, to
  /// sRGB - the shading's [PdfColorSpace.toSrgb], so Separation/DeviceN/
  /// ICCBased/CIE mesh shadings convert the same way axial and radial ones
  /// do.
  final PdfColor Function(List<double>) toColor;
  final PdfMatrix transform;
  final _BitReader _reader;

  final List<PdfMeshVertex> _vertices = [];
  final List<int> _triangles = [];

  /// How many color values each vertex/corner carries in the stream.
  int get _valueCount => function != null ? 1 : components;

  PdfMesh? parse() {
    try {
      switch (shadingType) {
        case 4:
          _parseFreeForm();
        case 5:
          _parseLattice();
        case 6:
        case 7:
          _parsePatches(tensor: shadingType == 7);
        default:
          return null;
      }
    } on _OutOfData {
      // truncated stream: keep what decoded so far (lenient on input)
    }
    if (_triangles.isEmpty) return null;
    return PdfMesh(_vertices, _triangles);
  }

  // ---------- shared decoding ----------

  double _decodeValue(int raw, int bits, int decodeIndex) {
    final max = bits >= 32 ? 0xFFFFFFFF : (1 << bits) - 1;
    final d0 = decodeIndex * 2 < decode.length ? decode[decodeIndex * 2] : 0.0;
    final d1 =
        decodeIndex * 2 + 1 < decode.length ? decode[decodeIndex * 2 + 1] : 1.0;
    return d0 + raw / max * (d1 - d0);
  }

  (double, double) _readPoint() {
    final x =
        _decodeValue(_reader.read(bitsPerCoordinate), bitsPerCoordinate, 0);
    final y =
        _decodeValue(_reader.read(bitsPerCoordinate), bitsPerCoordinate, 1);
    return (transform.transformX(x, y), transform.transformY(x, y));
  }

  PdfColor _readColor() {
    final values = <double>[
      for (var i = 0; i < _valueCount; i++)
        _decodeValue(_reader.read(bitsPerComponent), bitsPerComponent, 2 + i),
    ];
    final fn = function;
    if (fn != null) {
      return toColor(fn.evaluate(values[0]));
    }
    return toColor(values);
  }

  PdfMeshVertex _readVertex() {
    final (x, y) = _readPoint();
    return PdfMeshVertex(x, y, _readColor());
  }

  int _addVertex(PdfMeshVertex v) {
    _vertices.add(v);
    return _vertices.length - 1;
  }

  void _emit(int a, int b, int c) {
    _triangles
      ..add(a)
      ..add(b)
      ..add(c);
  }

  // ---------- type 4: free-form Gouraud triangles ----------

  void _parseFreeForm() {
    int? va, vb, vc;
    while (_reader.canRead(bitsPerFlag)) {
      final flag = _reader.read(bitsPerFlag);
      if (flag == 0) {
        final a = _addVertex(_readVertex());
        _reader.read(bitsPerFlag); // flags of the 2nd and 3rd vertices
        final b = _addVertex(_readVertex());
        _reader.read(bitsPerFlag);
        final c = _addVertex(_readVertex());
        _emit(a, b, c);
        va = a;
        vb = b;
        vc = c;
      } else if (vb != null && vc != null) {
        final d = _addVertex(_readVertex());
        if (flag == 1) {
          _emit(vb, vc, d);
          va = vb;
        } else {
          _emit(va!, vc, d);
        }
        vb = vc;
        vc = d;
      } else {
        return; // continuation flag with no triangle to continue
      }
    }
  }

  // ---------- type 5: lattice-form Gouraud triangles ----------

  void _parseLattice() {
    if (verticesPerRow < 2) return;
    List<int>? previousRow;
    while (_reader.canRead(verticesPerRow *
        (2 * bitsPerCoordinate + _valueCount * bitsPerComponent))) {
      final row = [
        for (var i = 0; i < verticesPerRow; i++) _addVertex(_readVertex()),
      ];
      if (previousRow != null) {
        for (var i = 0; i + 1 < verticesPerRow; i++) {
          _emit(previousRow[i], previousRow[i + 1], row[i]);
          _emit(previousRow[i + 1], row[i + 1], row[i]);
        }
      }
      previousRow = row;
    }
  }

  // ---------- types 6 and 7: Coons / tensor patch meshes ----------

  /// How finely each patch subdivides (per axis).
  static const int _patchDivisions = 8;

  void _parsePatches({required bool tensor}) {
    List<List<(double, double)>>? previous;
    List<PdfColor>? previousColors;

    while (_reader.canRead(bitsPerFlag)) {
      final flag = _reader.read(bitsPerFlag);

      // grid[i][j]: i is the s (row) direction, j the t (column) direction
      final grid = List.generate(4, (_) => List.filled(4, (0.0, 0.0)));
      final colors = List<PdfColor>.filled(4, PdfColor.black);

      var firstBoundaryIndex = 0;
      if (flag != 0) {
        if (previous == null || previousColors == null) return;
        // the shared edge becomes the new patch's first row p11..p14
        final (edge, c) = switch (flag) {
          1 => (
              [previous[0][3], previous[1][3], previous[2][3], previous[3][3]],
              [previousColors[1], previousColors[2]]
            ),
          2 => (
              [previous[3][3], previous[3][2], previous[3][1], previous[3][0]],
              [previousColors[2], previousColors[3]]
            ),
          _ => (
              [previous[3][0], previous[2][0], previous[1][0], previous[0][0]],
              [previousColors[3], previousColors[0]]
            ),
        };
        for (var j = 0; j < 4; j++) {
          grid[0][j] = edge[j];
        }
        colors[0] = c[0];
        colors[1] = c[1];
        firstBoundaryIndex = 4;
      }

      // boundary points in spec order: p11 p12 p13 p14 / p24 p34 p44 /
      // p43 p42 p41 / p31 p21
      const boundary = [
        (0, 0), (0, 1), (0, 2), (0, 3), //
        (1, 3), (2, 3), (3, 3), //
        (3, 2), (3, 1), (3, 0), //
        (2, 0), (1, 0),
      ];
      for (var k = firstBoundaryIndex; k < 12; k++) {
        final (i, j) = boundary[k];
        grid[i][j] = _readPoint();
      }
      if (tensor) {
        // interior points: p22 p23 p33 p32
        grid[1][1] = _readPoint();
        grid[1][2] = _readPoint();
        grid[2][2] = _readPoint();
        grid[2][1] = _readPoint();
      } else {
        _fillCoonsInterior(grid);
      }
      for (var k = flag == 0 ? 0 : 2; k < 4; k++) {
        colors[k] = _readColor();
      }

      _tessellatePatch(grid, colors);
      previous = grid;
      previousColors = colors;
    }
  }

  /// Computes a Coons patch's interior control points from its boundary
  /// (§8.7.4.5.7) so both patch types evaluate as tensor surfaces.
  static void _fillCoonsInterior(List<List<(double, double)>> p) {
    const inv9 = 1.0 / 9.0;
    final p00 = p[0][0], p01 = p[0][1], p02 = p[0][2], p03 = p[0][3];
    final p10 = p[1][0], p13 = p[1][3];
    final p20 = p[2][0], p23 = p[2][3];
    final p30 = p[3][0], p31 = p[3][1], p32 = p[3][2], p33 = p[3][3];
    p[1][1] = (
      (-4 * p00.$1 +
              6 * (p01.$1 + p10.$1) -
              2 * (p03.$1 + p30.$1) +
              3 * (p31.$1 + p13.$1) -
              p33.$1) *
          inv9,
      (-4 * p00.$2 +
              6 * (p01.$2 + p10.$2) -
              2 * (p03.$2 + p30.$2) +
              3 * (p31.$2 + p13.$2) -
              p33.$2) *
          inv9,
    );
    p[1][2] = (
      (-4 * p03.$1 +
              6 * (p02.$1 + p13.$1) -
              2 * (p00.$1 + p33.$1) +
              3 * (p32.$1 + p10.$1) -
              p30.$1) *
          inv9,
      (-4 * p03.$2 +
              6 * (p02.$2 + p13.$2) -
              2 * (p00.$2 + p33.$2) +
              3 * (p32.$2 + p10.$2) -
              p30.$2) *
          inv9,
    );
    p[2][1] = (
      (-4 * p30.$1 +
              6 * (p31.$1 + p20.$1) -
              2 * (p33.$1 + p00.$1) +
              3 * (p01.$1 + p23.$1) -
              p03.$1) *
          inv9,
      (-4 * p30.$2 +
              6 * (p31.$2 + p20.$2) -
              2 * (p33.$2 + p00.$2) +
              3 * (p01.$2 + p23.$2) -
              p03.$2) *
          inv9,
    );
    p[2][2] = (
      (-4 * p33.$1 +
              6 * (p32.$1 + p23.$1) -
              2 * (p30.$1 + p03.$1) +
              3 * (p02.$1 + p20.$1) -
              p00.$1) *
          inv9,
      (-4 * p33.$2 +
              6 * (p32.$2 + p23.$2) -
              2 * (p30.$2 + p03.$2) +
              3 * (p02.$2 + p20.$2) -
              p00.$2) *
          inv9,
    );
  }

  /// Chooses a per-patch subdivision count (#536, PDFium's adaptive
  /// Coons/tensor tessellation): a patch small on the page or nearly flat in
  /// colour needs far fewer than [_patchDivisions] cells, and a 1000-patch
  /// mesh otherwise always emits 128k triangles. Driven by the larger of two
  /// metrics so a big patch never under-tessellates its geometry even when
  /// its corners share a colour:
  ///  - screen size: the max page-space span of the four corners, one cell
  ///    per [_patchTargetEdge] units;
  ///  - colour delta: the max per-channel corner-colour difference, scaled so
  ///    a full-range transition still asks for the full division count
  ///    (PDFium's 4/255 corner-delta threshold is the floor below which a
  ///    patch reads as flat).
  /// Clamped to `[1, _patchDivisions]` - 8 stays the ceiling.
  static const double _patchTargetEdge = 12; // page units per cell
  static const double _flatColorDelta = 4 / 255;

  int _divisionsFor(List<List<(double, double)>> grid, List<PdfColor> colors) {
    // Four corners of the bicubic grid.
    final corners = [grid[0][0], grid[0][3], grid[3][3], grid[3][0]];
    var span = 0.0;
    for (var i = 0; i < 4; i++) {
      for (var j = i + 1; j < 4; j++) {
        final dx = corners[i].$1 - corners[j].$1;
        final dy = corners[i].$2 - corners[j].$2;
        final d = dx * dx + dy * dy;
        if (d > span) span = d;
      }
    }
    final sizeDiv = (math.sqrt(span) / _patchTargetEdge).ceil();

    var colorDelta = 0.0;
    for (var i = 0; i < 4; i++) {
      for (var j = i + 1; j < 4; j++) {
        final d = math.max(
            (colors[i].red - colors[j].red).abs(),
            math.max((colors[i].green - colors[j].green).abs(),
                (colors[i].blue - colors[j].blue).abs()));
        if (d > colorDelta) colorDelta = d;
      }
    }
    // Below the flat threshold the colour contributes nothing; above it, ramp
    // linearly to the full division count at a full-range transition.
    final colorDiv = colorDelta <= _flatColorDelta
        ? 0
        : (colorDelta * _patchDivisions).ceil();

    final n = math.max(sizeDiv, colorDiv);
    return n < 1 ? 1 : (n > _patchDivisions ? _patchDivisions : n);
  }

  /// Evaluates the bicubic Bézier surface on a regular grid using separated
  /// tensor-product evaluation (contracting s once per row, then evaluating
  /// the resulting 4-point cubic along t) and emits triangles with bilinearly
  /// interpolated corner colors.
  void _tessellatePatch(
      List<List<(double, double)>> grid, List<PdfColor> colors) {
    final n = _divisionsFor(grid, colors);
    final base = _vertices.length;
    final c0 = colors[0], c1 = colors[1], c2 = colors[2], c3 = colors[3];
    final invN = 1.0 / n;
    final g0 = grid[0], g1 = grid[1], g2 = grid[2], g3 = grid[3];
    for (var si = 0; si <= n; si++) {
      final s = si * invN;
      final sv = 1.0 - s;
      final bs0 = sv * sv * sv;
      final bs1 = 3.0 * s * sv * sv;
      final bs2 = 3.0 * s * s * sv;
      final bs3 = s * s * s;

      // Contract the 4x4 control grid along s into 4 curve control points.
      final cx0 =
          g0[0].$1 * bs0 + g1[0].$1 * bs1 + g2[0].$1 * bs2 + g3[0].$1 * bs3;
      final cy0 =
          g0[0].$2 * bs0 + g1[0].$2 * bs1 + g2[0].$2 * bs2 + g3[0].$2 * bs3;
      final cx1 =
          g0[1].$1 * bs0 + g1[1].$1 * bs1 + g2[1].$1 * bs2 + g3[1].$1 * bs3;
      final cy1 =
          g0[1].$2 * bs0 + g1[1].$2 * bs1 + g2[1].$2 * bs2 + g3[1].$2 * bs3;
      final cx2 =
          g0[2].$1 * bs0 + g1[2].$1 * bs1 + g2[2].$1 * bs2 + g3[2].$1 * bs3;
      final cy2 =
          g0[2].$2 * bs0 + g1[2].$2 * bs1 + g2[2].$2 * bs2 + g3[2].$2 * bs3;
      final cx3 =
          g0[3].$1 * bs0 + g1[3].$1 * bs1 + g2[3].$1 * bs2 + g3[3].$1 * bs3;
      final cy3 =
          g0[3].$2 * bs0 + g1[3].$2 * bs1 + g2[3].$2 * bs2 + g3[3].$2 * bs3;

      final rLeft = c0.red + (c3.red - c0.red) * s;
      final rRight = c1.red + (c2.red - c1.red) * s;
      final gLeft = c0.green + (c3.green - c0.green) * s;
      final gRight = c1.green + (c2.green - c1.green) * s;
      final bLeft = c0.blue + (c3.blue - c0.blue) * s;
      final bRight = c1.blue + (c2.blue - c1.blue) * s;

      for (var ti = 0; ti <= n; ti++) {
        final t = ti * invN;
        final tv = 1.0 - t;
        final bt0 = tv * tv * tv;
        final bt1 = 3.0 * t * tv * tv;
        final bt2 = 3.0 * t * t * tv;
        final bt3 = t * t * t;
        final x = cx0 * bt0 + cx1 * bt1 + cx2 * bt2 + cx3 * bt3;
        final y = cy0 * bt0 + cy1 * bt1 + cy2 * bt2 + cy3 * bt3;
        final color = PdfColor(
          rLeft + (rRight - rLeft) * t,
          gLeft + (gRight - gLeft) * t,
          bLeft + (bRight - bLeft) * t,
        );
        _vertices.add(PdfMeshVertex(x, y, color));
      }
    }
    for (var si = 0; si < n; si++) {
      for (var ti = 0; ti < n; ti++) {
        final a = base + si * (n + 1) + ti;
        final b = a + 1;
        final c = a + (n + 1);
        final d = c + 1;
        _emit(a, b, c);
        _emit(b, d, c);
      }
    }
  }
}

class _OutOfData implements Exception {
  const _OutOfData();
}

/// MSB-first bit reader over the mesh data stream.
class _BitReader {
  _BitReader(this.data);

  final Uint8List data;
  int _byte = 0;
  int _bit = 0;

  bool canRead(int bits) => (data.length - _byte) * 8 - _bit >= bits;

  int read(int bits) {
    // Byte-aligned fast paths (8/16/24/32 bits cover almost all PDF meshes).
    if (_bit == 0) {
      final p = _byte;
      if (bits == 8) {
        if (p >= data.length) throw const _OutOfData();
        _byte = p + 1;
        return data[p];
      }
      if (bits == 16) {
        if (p + 2 > data.length) throw const _OutOfData();
        _byte = p + 2;
        return (data[p] << 8) | data[p + 1];
      }
      if (bits == 24) {
        if (p + 3 > data.length) throw const _OutOfData();
        _byte = p + 3;
        return (data[p] << 16) | (data[p + 1] << 8) | data[p + 2];
      }
      if (bits == 32) {
        if (p + 4 > data.length) throw const _OutOfData();
        _byte = p + 4;
        // Multiply top byte to avoid signed 32-bit shift overflow on dart2js.
        return data[p] * 0x1000000 +
            ((data[p + 1] << 16) | (data[p + 2] << 8) | data[p + 3]);
      }
    }
    var value = 0;
    for (var i = 0; i < bits; i++) {
      if (_byte >= data.length) throw const _OutOfData();
      value = (value << 1) | ((data[_byte] >> (7 - _bit)) & 1);
      _bit++;
      if (_bit == 8) {
        _bit = 0;
        _byte++;
      }
    }
    return value;
  }
}
