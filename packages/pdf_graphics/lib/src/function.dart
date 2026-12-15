import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdf_cos/pdf_cos.dart';

/// A PDF function (§7.10), one input except where shadings need more.
///
/// All four types are supported: 0 (sampled, with linear interpolation),
/// 2 (exponential), 3 (stitching), and 4 (PostScript calculator).
abstract class PdfFunction {
  const PdfFunction();

  List<double> evaluate(double x);

  /// Multi-input evaluation, for function-based (type 1) shadings whose
  /// functions map (x, y) and for multi-colorant DeviceN/Separation tint
  /// transforms. Sampled (type 0) and calculator (type 4) functions
  /// genuinely consume more than one input; the others fall back to the
  /// first.
  List<double> evaluateAt(List<double> inputs) =>
      evaluate(inputs.isEmpty ? 0.0 : inputs[0]);

  static PdfFunction? parse(CosDocument cos, CosObject? object) {
    final resolved = cos.resolve(object);
    if (resolved is CosNull) return null;
    // Doc-level parse cache (#534): functions are re-parsed per selection
    // (tint transforms, shadings, /TR transfers) and a type-0 parse decodes
    // its whole sample stream. Parsed functions are immutable; identity
    // keying makes invalidation free (edits build new COS objects).
    final hit = _parsed[resolved];
    if (hit != null) return hit;
    final function = _parse(cos, resolved);
    if (function != null) _parsed[resolved] = function;
    return function;
  }

  static final Expando<PdfFunction> _parsed = Expando();

  static PdfFunction? _parse(CosDocument cos, CosObject resolved) {
    if (resolved is CosArray) {
      // one single-output function per color component
      final parts = <PdfFunction>[];
      for (final item in resolved.items) {
        final part = parse(cos, item);
        if (part == null) return null;
        parts.add(part);
      }
      return _CombinedFunction(parts);
    }

    final CosDictionary dict;
    if (resolved is CosStream) {
      dict = resolved.dictionary;
    } else if (resolved is CosDictionary) {
      dict = resolved;
    } else {
      return null;
    }

    final domain = _numbers(cos, dict['Domain']);
    final x0 = domain.isNotEmpty ? domain[0] : 0.0;
    final x1 = domain.length > 1 ? domain[1] : 1.0;

    final type = cos.resolve(dict['FunctionType']);
    switch (type is CosInteger ? type.value : -1) {
      case 2:
        final c0 = _numbers(cos, dict['C0']);
        final c1 = _numbers(cos, dict['C1']);
        final n = _number(cos, dict['N'], 1);
        return _ExponentialFunction(
          x0,
          x1,
          c0.isEmpty ? const [0] : c0,
          c1.isEmpty ? const [1] : c1,
          n,
        );
      case 3:
        final functions = cos.resolve(dict['Functions']);
        if (functions is! CosArray) return null;
        final parts = <PdfFunction>[];
        for (final item in functions.items) {
          final part = parse(cos, item);
          if (part == null) return null;
          parts.add(part);
        }
        return _StitchingFunction(
          x0,
          x1,
          parts,
          _numbers(cos, dict['Bounds']),
          _numbers(cos, dict['Encode']),
        );
      case 0:
        if (resolved is! CosStream) return null;
        final size = _numbers(cos, dict['Size']);
        final range = _numbers(cos, dict['Range']);
        final bits = _number(cos, dict['BitsPerSample'], 8).toInt();
        if (size.isEmpty || range.isEmpty) return null;
        final Uint8List data;
        try {
          data = cos.decodeStreamData(resolved);
        } on Exception {
          return null;
        }
        final encode = _numbers(cos, dict['Encode']);
        final decode = _numbers(cos, dict['Decode']);
        return _SampledFunction(
          domain.isNotEmpty ? domain : [x0, x1],
          [for (final s in size) s.toInt()],
          data,
          bits,
          range,
          encode,
          decode,
        );
      case 4:
        if (resolved is! CosStream) return null;
        final range = _numbers(cos, dict['Range']);
        if (range.length < 2) return null;
        final Uint8List source;
        try {
          source = cos.decodeStreamData(resolved);
        } on Exception {
          return null;
        }
        final program =
            _PostScriptFunction.parseProgram(String.fromCharCodes(source));
        if (program == null) return null;
        return _PostScriptFunction(
            x0, x1, program, range, domain.length >= 2 ? domain : [x0, x1]);
      default:
        return null;
    }
  }

  static double _number(CosDocument cos, CosObject? object, double fallback) {
    final v = cos.resolve(object);
    if (v is CosInteger) return v.value.toDouble();
    if (v is CosReal) return v.value;
    return fallback;
  }

  static List<double> _numbers(CosDocument cos, CosObject? object) {
    final v = cos.resolve(object);
    if (v is! CosArray) return const [];
    return [
      for (final item in v.items)
        switch (cos.resolve(item)) {
          CosInteger(:final value) => value.toDouble(),
          CosReal(:final value) => value,
          _ => 0.0,
        },
    ];
  }
}

class _CombinedFunction extends PdfFunction {
  const _CombinedFunction(this.parts);

  final List<PdfFunction> parts;

  @override
  List<double> evaluate(double x) =>
      [for (final part in parts) ...part.evaluate(x)];

  @override
  List<double> evaluateAt(List<double> inputs) =>
      [for (final part in parts) ...part.evaluateAt(inputs)];
}

class _ExponentialFunction extends PdfFunction {
  _ExponentialFunction(this.x0, this.x1, this.c0, this.c1, this.n)
      : _invSpan = x1 == x0 ? 1.0 : 1.0 / (x1 - x0),
        _count = math.max(c0.length, c1.length);

  final double x0, x1;
  final List<double> c0, c1;
  final double n;
  final double _invSpan;
  final int _count;

  @override
  List<double> evaluate(double x) {
    final cx = x < x0 ? x0 : (x > x1 ? x1 : x);
    final t = (cx - x0) * _invSpan;
    final double tn;
    if (n == 1.0) {
      tn = t;
    } else if (n == 2.0) {
      tn = t * t;
    } else {
      tn = math.pow(t, n).toDouble();
    }
    return [
      for (var i = 0; i < _count; i++)
        _at(c0, i) + tn * (_at(c1, i) - _at(c0, i)),
    ];
  }

  static double _at(List<double> list, int i) => i < list.length ? list[i] : 0;
}

class _StitchingFunction extends PdfFunction {
  const _StitchingFunction(
      this.x0, this.x1, this.functions, this.bounds, this.encode);

  final double x0, x1;
  final List<PdfFunction> functions;
  final List<double> bounds;
  final List<double> encode;

  @override
  List<double> evaluate(double x) {
    final clamped = x < x0 ? x0 : (x > x1 ? x1 : x);
    var index = 0;
    final bLen = bounds.length;
    if (bLen > 8) {
      var lo = 0;
      var hi = bLen;
      while (lo < hi) {
        final mid = (lo + hi) >> 1;
        if (clamped >= bounds[mid]) {
          lo = mid + 1;
        } else {
          hi = mid;
        }
      }
      index = lo;
    } else {
      while (index < bLen && clamped >= bounds[index]) {
        index++;
      }
    }
    if (index >= functions.length) index = functions.length - 1;
    final low = index == 0 ? x0 : bounds[index - 1];
    final high = index < bLen ? bounds[index] : x1;
    final e0 = index * 2 < encode.length ? encode[index * 2] : 0.0;
    final e1 = index * 2 + 1 < encode.length ? encode[index * 2 + 1] : 1.0;
    final t =
        high == low ? e0 : e0 + (clamped - low) / (high - low) * (e1 - e0);
    return functions[index].evaluate(t);
  }
}

/// Type 0: a sampled function (§7.10.2). The sample grid has one axis per
/// input dimension (the first dimension varies fastest in the byte stream);
/// values in between grid points are multilinearly interpolated across the
/// 2^m surrounding samples. DeviceN/Separation tint transforms with more
/// than one colorant land here, so multi-input evaluation is required, not
/// just the single-input shading path.
class _SampledFunction extends PdfFunction {
  _SampledFunction(this.domain, this.size, this.data, this.bitsPerSample,
      this.range, this.encode, this.decode)
      : _inputs = size.length,
        _outputs = range.length ~/ 2,
        _invMax = 1.0 / math.max(1, (1 << bitsPerSample) - 1),
        _strides = Int32List(size.length),
        _lower = Int32List(size.length),
        _frac = Float64List(size.length),
        _accum = Float64List(range.length ~/ 2),
        _d0 = Float64List(size.length),
        _dMin = Float64List(size.length),
        _dMax = Float64List(size.length),
        _dInvSpan = Float64List(size.length),
        _e0 = Float64List(size.length),
        _eSpan = Float64List(size.length),
        _dec0 = Float64List(range.length ~/ 2),
        _decSpan = Float64List(range.length ~/ 2),
        _rMin = Float64List(range.length ~/ 2),
        _rMax = Float64List(range.length ~/ 2) {
    for (var i = 0; i < _inputs; i++) {
      _strides[i] = i == 0 ? 1 : _strides[i - 1] * size[i - 1];
      final d0 = i * 2 < domain.length ? domain[i * 2] : 0.0;
      final d1 = i * 2 + 1 < domain.length ? domain[i * 2 + 1] : 1.0;
      _d0[i] = d0;
      _dMin[i] = d0 < d1 ? d0 : d1;
      _dMax[i] = d0 > d1 ? d0 : d1;
      _dInvSpan[i] = d1 == d0 ? 0.0 : 1.0 / (d1 - d0);
      final e0 = i * 2 < encode.length ? encode[i * 2] : 0.0;
      final e1 = i * 2 + 1 < encode.length ? encode[i * 2 + 1] : size[i] - 1.0;
      _e0[i] = e0;
      _eSpan[i] = e1 - e0;
    }
    final src = decode.isNotEmpty ? decode : range;
    for (var j = 0; j < _outputs; j++) {
      final dec0 = j * 2 < src.length ? src[j * 2] : 0.0;
      final dec1 = j * 2 + 1 < src.length ? src[j * 2 + 1] : 1.0;
      _dec0[j] = dec0;
      _decSpan[j] = dec1 - dec0;
      final r0 = range[j * 2], r1 = range[j * 2 + 1];
      _rMin[j] = r0 < r1 ? r0 : r1;
      _rMax[j] = r0 > r1 ? r0 : r1;
    }
  }

  final List<double> domain;
  final List<int> size;
  final Uint8List data;
  final int bitsPerSample;
  final List<double> range;
  final List<double> encode;
  final List<double> decode;

  final int _inputs;
  final int _outputs;
  final double _invMax;
  final Int32List _strides;
  final Int32List _lower;
  final Float64List _frac;
  final Float64List _accum;
  final Float64List _d0;
  final Float64List _dMin;
  final Float64List _dMax;
  final Float64List _dInvSpan;
  final Float64List _e0;
  final Float64List _eSpan;
  final Float64List _dec0;
  final Float64List _decSpan;
  final Float64List _rMin;
  final Float64List _rMax;

  @override
  List<double> evaluate(double x) {
    final m = _inputs;
    final n = _outputs;
    if (m == 0 || n == 0) return const [0];
    if (m == 1) {
      // Dedicated 1D fast path (shadings & Separation tint transforms).
      final size0 = size[0];
      if (size0 <= 0) {
        return [for (var j = 0; j < n; j++) _decodeValue(0, j)];
      }
      var cx = x;
      if (cx < _dMin[0]) {
        cx = _dMin[0];
      } else if (cx > _dMax[0]) {
        cx = _dMax[0];
      }
      final t = (cx - _d0[0]) * _dInvSpan[0];
      var pos = _e0[0] + t * _eSpan[0];
      final maxPos = size0 - 1.0;
      if (pos < 0.0) {
        pos = 0.0;
      } else if (pos > maxPos) {
        pos = maxPos;
      }
      final lo = pos.floor();
      final hi = lo + 1 < size0 ? lo + 1 : size0 - 1;
      final f = pos - lo;
      final invF = 1.0 - f;
      final loBase = lo * n;
      final hiBase = hi * n;
      final out = List<double>.filled(n, 0.0);
      final invMax = _invMax;
      if (f == 0.0) {
        for (var j = 0; j < n; j++) {
          out[j] = _decodeValue(_sampleAt(loBase + j) * invMax, j);
        }
      } else {
        for (var j = 0; j < n; j++) {
          final norm =
              (_sampleAt(loBase + j) * invF + _sampleAt(hiBase + j) * f) *
                  invMax;
          out[j] = _decodeValue(norm, j);
        }
      }
      return out;
    }
    return evaluateAt([x]);
  }

  @override
  List<double> evaluateAt(List<double> inputs) {
    final m = _inputs;
    final n = _outputs;
    if (m == 0 || n == 0) return const [0];
    if (m == 1) return evaluate(inputs.isEmpty ? _d0[0] : inputs[0]);

    // Encode each input into sample-grid coordinates, split into an integer
    // lower corner and a fractional weight per dimension.
    final lower = _lower;
    final frac = _frac;
    for (var i = 0; i < m; i++) {
      final sizeI = size[i];
      if (sizeI <= 0) return [for (var j = 0; j < n; j++) _decodeValue(0, j)];
      var x = i < inputs.length ? inputs[i] : _d0[i];
      if (x < _dMin[i]) {
        x = _dMin[i];
      } else if (x > _dMax[i]) {
        x = _dMax[i];
      }
      final t = (x - _d0[i]) * _dInvSpan[i];
      var position = _e0[i] + t * _eSpan[i];
      final maxPos = sizeI - 1.0;
      if (position < 0.0) {
        position = 0.0;
      } else if (position > maxPos) {
        position = maxPos;
      }
      lower[i] = position.floor();
      frac[i] = position - lower[i];
    }

    final stride = _strides;
    final invMax = _invMax;
    final accum = _accum;
    accum.fillRange(0, n, 0.0);
    final corners = 1 << m;
    for (var corner = 0; corner < corners; corner++) {
      var weight = 1.0;
      var offset = 0;
      for (var i = 0; i < m; i++) {
        final upper = ((corner >> i) & 1) == 1;
        weight *= upper ? frac[i] : 1.0 - frac[i];
        final lo = lower[i];
        final coord = upper ? (lo + 1 < size[i] ? lo + 1 : size[i] - 1) : lo;
        offset += coord * stride[i];
      }
      if (weight == 0.0) continue;
      final base = offset * n;
      final scaledW = weight * invMax;
      for (var j = 0; j < n; j++) {
        accum[j] += scaledW * _sampleAt(base + j);
      }
    }

    final out = List<double>.filled(n, 0.0);
    for (var j = 0; j < n; j++) {
      out[j] = _decodeValue(accum[j], j);
    }
    return out;
  }

  double _decodeValue(double normalized, int output) {
    final value = _dec0[output] + normalized * _decSpan[output];
    final lo = _rMin[output];
    final hi = _rMax[output];
    return value < lo ? lo : (value > hi ? hi : value);
  }

  double _sampleAt(int sampleIndex) {
    // 8- and 16-bit samples - the overwhelmingly common encodings for tint
    // transforms and shading functions - are byte-aligned direct reads
    // (#534); odd widths keep the exact bit loop.
    if (bitsPerSample == 8) {
      return sampleIndex < data.length ? data[sampleIndex].toDouble() : 0;
    }
    if (bitsPerSample == 16) {
      final byte = sampleIndex * 2;
      if (byte + 1 >= data.length) return 0;
      return ((data[byte] << 8) | data[byte + 1]).toDouble();
    }
    final bitOffset = sampleIndex * bitsPerSample;
    var value = 0;
    for (var i = 0; i < bitsPerSample; i++) {
      final bit = bitOffset + i;
      final byte = bit >> 3;
      if (byte >= data.length) return 0;
      value = (value << 1) | ((data[byte] >> (7 - (bit & 7))) & 1);
    }
    return value.toDouble();
  }
}

enum _PsOp {
  add,
  sub,
  mul,
  div,
  idiv,
  mod,
  neg,
  abs,
  ceiling,
  floor,
  round,
  truncate,
  sqrt,
  sin,
  cos,
  atan,
  exp,
  ln,
  log,
  cvi,
  cvr,
  eq,
  ne,
  gt,
  ge,
  lt,
  le,
  and,
  or,
  xor,
  not,
  bitshift,
  psTrue,
  psFalse,
  pop,
  exch,
  dup,
  copy,
  psIndex,
  roll,
  psIf,
  psIfelse,
}

/// Type 4: a PostScript calculator program (§7.10.5). The program is
/// compiled once into [_PsOp] opcodes, [double] literals, and nested
/// procedure lists; numbers and booleans share one operand stack at
/// evaluation time. Angles for sin/cos/atan are in degrees.
class _PostScriptFunction extends PdfFunction {
  const _PostScriptFunction(
      this.x0, this.x1, this.program, this.range, this.domain);

  final double x0, x1;

  /// Compiled instructions: [double] literals, [_PsOp] opcodes, unknown
  /// [String] operator names (preserved so execution throws as before), and
  /// nested `List<Object>` procedure bodies for if/ifelse.
  final List<Object> program;
  final List<double> range;

  /// The full /Domain, pairs per input - multi-input shading functions
  /// clamp each input against its own pair.
  final List<double> domain;

  static const Map<String, _PsOp> _opByName = {
    'add': _PsOp.add,
    'sub': _PsOp.sub,
    'mul': _PsOp.mul,
    'div': _PsOp.div,
    'idiv': _PsOp.idiv,
    'mod': _PsOp.mod,
    'neg': _PsOp.neg,
    'abs': _PsOp.abs,
    'ceiling': _PsOp.ceiling,
    'floor': _PsOp.floor,
    'round': _PsOp.round,
    'truncate': _PsOp.truncate,
    'sqrt': _PsOp.sqrt,
    'sin': _PsOp.sin,
    'cos': _PsOp.cos,
    'atan': _PsOp.atan,
    'exp': _PsOp.exp,
    'ln': _PsOp.ln,
    'log': _PsOp.log,
    'cvi': _PsOp.cvi,
    'cvr': _PsOp.cvr,
    'eq': _PsOp.eq,
    'ne': _PsOp.ne,
    'gt': _PsOp.gt,
    'ge': _PsOp.ge,
    'lt': _PsOp.lt,
    'le': _PsOp.le,
    'and': _PsOp.and,
    'or': _PsOp.or,
    'xor': _PsOp.xor,
    'not': _PsOp.not,
    'bitshift': _PsOp.bitshift,
    'true': _PsOp.psTrue,
    'false': _PsOp.psFalse,
    'pop': _PsOp.pop,
    'exch': _PsOp.exch,
    'dup': _PsOp.dup,
    'copy': _PsOp.copy,
    'index': _PsOp.psIndex,
    'roll': _PsOp.roll,
    'if': _PsOp.psIf,
    'ifelse': _PsOp.psIfelse,
  };

  /// Parses the outermost `{ ... }` block. Returns null on malformed
  /// programs (unbalanced braces, missing body).
  static List<Object>? parseProgram(String source) {
    // % starts a comment that runs to the end of the line
    final stripped = source.replaceAll(RegExp(r'%[^\r\n]*'), ' ');
    final tokens = RegExp(r'[{}]|[^\s{}]+')
        .allMatches(stripped)
        .map((m) => m.group(0)!)
        .toList();
    var pos = 0;

    List<Object>? parseBlock() {
      if (pos >= tokens.length || tokens[pos] != '{') return null;
      pos++;
      final block = <Object>[];
      while (pos < tokens.length && tokens[pos] != '}') {
        if (tokens[pos] == '{') {
          final inner = parseBlock();
          if (inner == null) return null;
          block.add(inner);
        } else {
          final token = tokens[pos++];
          block.add(double.tryParse(token) ?? _opByName[token] ?? token);
        }
      }
      if (pos >= tokens.length) return null;
      pos++; // the closing brace
      return block;
    }

    while (pos < tokens.length && tokens[pos] != '{') {
      pos++;
    }
    return parseBlock();
  }

  @override
  List<double> evaluate(double x) => evaluateAt([x]);

  @override
  List<double> evaluateAt(List<double> inputs) {
    final outputs = range.length ~/ 2;
    final stack = <Object>[
      for (var i = 0; i < inputs.length; i++)
        domain.length >= (i + 1) * 2
            ? inputs[i].clamp(domain[i * 2], domain[i * 2 + 1])
            : inputs[i],
    ];
    try {
      _run(program, stack, 0);
    } catch (_) {
      // stack underflow / unknown operator: paint the bottom of the
      // range, not garbage
      return [for (var i = 0; i < outputs; i++) range[i * 2]];
    }
    final result = List<double>.filled(outputs, 0.0);
    for (var i = 0; i < outputs; i++) {
      final index = stack.length - outputs + i;
      final value = index >= 0 && index < stack.length ? stack[index] : 0.0;
      final number = switch (value) {
        bool b => b ? 1.0 : 0.0,
        num n => n.toDouble(),
        _ => 0.0,
      };
      final r0 = range[i * 2], r1 = range[i * 2 + 1];
      result[i] = number < r0 ? r0 : (number > r1 ? r1 : number);
    }
    return result;
  }

  static double _popNum(List<Object> stack) {
    final v = stack.removeLast();
    if (v is num) return v.toDouble();
    throw const FormatException('expected a number');
  }

  static int _popInt(List<Object> stack) => _popNum(stack).truncate();

  static bool _popBool(List<Object> stack) {
    final v = stack.removeLast();
    if (v is bool) return v;
    throw const FormatException('expected a boolean');
  }

  /// `and or xor not` work on booleans logically and integers bitwise.
  static Object _popLogical(List<Object> stack) {
    final v = stack.removeLast();
    if (v is bool || v is num) return v;
    throw const FormatException('expected a boolean or integer');
  }

  static void _reverseSlice(List<Object> list, int lo, int hi) {
    while (lo < hi) {
      final tmp = list[lo];
      list[lo++] = list[hi];
      list[hi--] = tmp;
    }
  }

  static void _run(List<Object> block, List<Object> stack, int depth) {
    if (depth > 100) {
      throw const FormatException('calculator recursion too deep');
    }
    final len = block.length;
    for (var i = 0; i < len; i++) {
      final token = block[i];
      if (token is double || token is List<Object>) {
        stack.add(token);
        continue;
      }
      if (token is! _PsOp) {
        throw FormatException('unknown calculator operator: $token');
      }
      switch (token) {
        case _PsOp.add:
          final b = _popNum(stack), a = _popNum(stack);
          stack.add(a + b);
        case _PsOp.sub:
          final b = _popNum(stack), a = _popNum(stack);
          stack.add(a - b);
        case _PsOp.mul:
          final b = _popNum(stack), a = _popNum(stack);
          stack.add(a * b);
        case _PsOp.div:
          final b = _popNum(stack), a = _popNum(stack);
          stack.add(b == 0 ? 0.0 : a / b);
        case _PsOp.idiv:
          final b = _popInt(stack), a = _popInt(stack);
          stack.add(b == 0 ? 0.0 : (a ~/ b).toDouble());
        case _PsOp.mod:
          final b = _popInt(stack), a = _popInt(stack);
          stack.add(b == 0 ? 0.0 : (a.remainder(b)).toDouble());
        case _PsOp.neg:
          stack.add(-_popNum(stack));
        case _PsOp.abs:
          stack.add(_popNum(stack).abs());
        case _PsOp.ceiling:
          stack.add(_popNum(stack).ceilToDouble());
        case _PsOp.floor:
          stack.add(_popNum(stack).floorToDouble());
        case _PsOp.round:
          stack.add(_popNum(stack).roundToDouble());
        case _PsOp.truncate:
          stack.add(_popNum(stack).truncateToDouble());
        case _PsOp.sqrt:
          stack.add(math.sqrt(math.max(0, _popNum(stack))));
        case _PsOp.sin:
          stack.add(math.sin(_popNum(stack) * (math.pi / 180)));
        case _PsOp.cos:
          stack.add(math.cos(_popNum(stack) * (math.pi / 180)));
        case _PsOp.atan:
          final den = _popNum(stack), num = _popNum(stack);
          var degrees = math.atan2(num, den) * (180 / math.pi);
          if (degrees < 0) degrees += 360;
          stack.add(degrees);
        case _PsOp.exp:
          final exponent = _popNum(stack), base = _popNum(stack);
          stack.add(math.pow(base, exponent).toDouble());
        case _PsOp.ln:
          stack.add(math.log(math.max(1e-300, _popNum(stack))));
        case _PsOp.log:
          stack.add(math.log(math.max(1e-300, _popNum(stack))) / math.ln10);
        case _PsOp.cvi:
          stack.add(_popNum(stack).truncateToDouble());
        case _PsOp.cvr:
          stack.add(_popNum(stack));
        case _PsOp.eq:
          final b = stack.removeLast(), a = stack.removeLast();
          stack.add(a == b);
        case _PsOp.ne:
          final b = stack.removeLast(), a = stack.removeLast();
          stack.add(a != b);
        case _PsOp.gt:
          final b = _popNum(stack), a = _popNum(stack);
          stack.add(a > b);
        case _PsOp.ge:
          final b = _popNum(stack), a = _popNum(stack);
          stack.add(a >= b);
        case _PsOp.lt:
          final b = _popNum(stack), a = _popNum(stack);
          stack.add(a < b);
        case _PsOp.le:
          final b = _popNum(stack), a = _popNum(stack);
          stack.add(a <= b);
        case _PsOp.and:
          final b = _popLogical(stack), a = _popLogical(stack);
          stack.add(a is bool && b is bool
              ? a && b
              : ((a as num).truncate() & (b as num).truncate()).toDouble());
        case _PsOp.or:
          final b = _popLogical(stack), a = _popLogical(stack);
          stack.add(a is bool && b is bool
              ? a || b
              : ((a as num).truncate() | (b as num).truncate()).toDouble());
        case _PsOp.xor:
          final b = _popLogical(stack), a = _popLogical(stack);
          stack.add(a is bool && b is bool
              ? a != b
              : ((a as num).truncate() ^ (b as num).truncate()).toDouble());
        case _PsOp.not:
          final a = _popLogical(stack);
          stack.add(a is bool ? !a : (~(a as num).truncate()).toDouble());
        case _PsOp.bitshift:
          final shift = _popInt(stack), value = _popInt(stack);
          stack.add((shift >= 0 ? value << shift : value >> -shift).toDouble());
        case _PsOp.psTrue:
          stack.add(true);
        case _PsOp.psFalse:
          stack.add(false);
        case _PsOp.pop:
          stack.removeLast();
        case _PsOp.exch:
          final b = stack.removeLast(), a = stack.removeLast();
          stack
            ..add(b)
            ..add(a);
        case _PsOp.dup:
          stack.add(stack.last);
        case _PsOp.copy:
          final n = _popInt(stack);
          if (n < 0 || n > stack.length) {
            throw const FormatException('copy out of range');
          }
          final start = stack.length - n;
          for (var k = 0; k < n; k++) {
            stack.add(stack[start + k]);
          }
        case _PsOp.psIndex:
          final n = _popInt(stack);
          if (n < 0 || n >= stack.length) {
            throw const FormatException('index out of range');
          }
          stack.add(stack[stack.length - 1 - n]);
        case _PsOp.roll:
          final j = _popInt(stack), n = _popInt(stack);
          if (n < 0 || n > stack.length) {
            throw const FormatException('roll out of range');
          }
          if (n > 0 && j != 0) {
            final shift = ((j % n) + n) % n;
            if (shift != 0) {
              final start = stack.length - n;
              final split = start + n - shift;
              _reverseSlice(stack, start, split - 1);
              _reverseSlice(stack, split, stack.length - 1);
              _reverseSlice(stack, start, stack.length - 1);
            }
          }
        case _PsOp.psIf:
          final proc = stack.removeLast();
          final condition = _popBool(stack);
          if (proc is! List<Object>) {
            throw const FormatException('if needs a procedure');
          }
          if (condition) _run(proc, stack, depth + 1);
        case _PsOp.psIfelse:
          final procElse = stack.removeLast();
          final procThen = stack.removeLast();
          final condition = _popBool(stack);
          if (procThen is! List<Object> || procElse is! List<Object>) {
            throw const FormatException('ifelse needs two procedures');
          }
          _run(condition ? procThen : procElse, stack, depth + 1);
      }
    }
  }
}
