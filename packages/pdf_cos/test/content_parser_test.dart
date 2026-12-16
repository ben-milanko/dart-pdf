import 'dart:convert';
import 'dart:typed_data';

import 'package:pdf_cos/pdf_cos.dart';
import 'package:test/test.dart';

Uint8List ascii(String s) => Uint8List.fromList(s.codeUnits);

void main() {
  test('parses operators with their operands', () {
    final ops = ContentStreamParser.parse(
        ascii('q 1 0 0 1 50.5 50 cm BT /F1 12 Tf (Hello) Tj ET Q'));

    expect(
        ops.map((op) => op.operator), ['q', 'cm', 'BT', 'Tf', 'Tj', 'ET', 'Q']);

    final cm = ops[1];
    expect(cm.operands, hasLength(6));
    expect(cm.operands[4], const CosReal(50.5));

    final tf = ops[3];
    expect(tf.operands, [const CosName('F1'), const CosInteger(12)]);

    final tj = ops[4];
    expect(tj.operands.single, CosString.fromText('Hello'));
  });

  test('operators with quote and star names', () {
    final ops = ContentStreamParser.parse(ascii("T* (a) ' (b) Tj"));
    expect(ops.map((op) => op.operator), ['T*', "'", 'Tj']);
  });

  test('booleans and null are operands', () {
    final ops = ContentStreamParser.parse(ascii('true false null gs'));
    expect(ops.single.operator, 'gs');
    expect(ops.single.operands, hasLength(3));
  });

  test('array and dictionary operands', () {
    final ops = ContentStreamParser.parse(ascii('[(a) 120 (b)] TJ'));
    expect(ops.single.operator, 'TJ');
    final array = ops.single.operands.single as CosArray;
    expect(array.length, 3);
  });

  test('stray operators inside an array operand are dropped', () {
    // pdf.js operator-in-TJ-array.pdf: real-world generators emit
    // `[(a) 0.0 Tc -250.0 (b)] TJ`; a strict array parse aborted the page
    final ops = ContentStreamParser.parse(
        ascii('[(Grandes) 0.0 Tc -250.0 (Clienteles)] TJ 0.0 Tc'));
    expect(ops.map((op) => op.operator), ['TJ', 'Tc']);
    final array = ops[0].operands.single as CosArray;
    // the numbers stay (harmless TJ adjustments), the operator is gone
    expect(array.items, [
      isA<CosString>(),
      const CosReal(0),
      const CosReal(-250),
      isA<CosString>(),
    ]);
  });

  test('an unterminated array operand keeps what parsed', () {
    final ops = ContentStreamParser.parse(ascii('[(a) 1 2'));
    expect(ops, isEmpty); // no operator ever arrived - nothing to run
  });

  test('inline image becomes one BI operation', () {
    final ops = ContentStreamParser.parse(
        ascii('q BI /W 2 /H 1 /CS /G /BPC 8 ID \x00\xff EI Q'));
    expect(ops.map((op) => op.operator), ['q', 'BI', 'Q']);

    final bi = ops[1];
    final dict = bi.operands[0] as CosDictionary;
    expect(dict['W'], const CosInteger(2));
    expect(dict['H'], const CosInteger(1));
    final data = bi.operands[1] as CosString;
    expect(data.bytes, [0x00, 0xFF]);
  });

  test('junk operands before an inline image do not leak past it', () {
    final ops = ContentStreamParser.parse(
        ascii('123 BI /W 1 /H 1 /CS /G /BPC 8 ID \x7f EI Q'));
    expect(ops.map((op) => op.operator), ['BI', 'Q']);
    expect(ops.last.operands, isEmpty);
  });

  test('operationLimit returns a prefix on operation boundaries', () {
    final ops = ContentStreamParser.parse(
        ascii('q 1 0 0 1 50 50 cm BI /W 1 /H 1 /CS /G /BPC 8 ID \x7f EI Q'),
        operationLimit: 3);

    expect(ops.map((op) => op.operator), ['q', 'cm', 'BI']);
    final data = ops[2].operands[1] as CosString;
    expect(data.bytes, [0x7F]);
  });

  test('incremental cursor emits one operation at a time and honors its limit',
      () {
    final cursor = ContentStreamParser.cursor(
      ascii('q 1 0 0 1 50 50 cm (Hello) Tj Q'),
      operationLimit: 3,
    );

    expect(cursor.operationCount, 0);
    expect(cursor.isFinished, isFalse);
    expect(cursor.nextOperation()!.operator, 'q');
    expect(cursor.operationCount, 1);
    final matrix = cursor.nextOperation()!;
    expect(matrix.operator, 'cm');
    expect(matrix.operands, hasLength(6));
    final text = cursor.nextOperation()!;
    expect(text.operator, 'Tj');
    expect((text.operands.single as CosString).text, 'Hello');
    expect(cursor.isFinished, isTrue);
    expect(cursor.nextOperation(), isNull);
    expect(cursor.operationCount, 3);
  });

  test('nextOperator leaves number-only operands unboxed with their code', () {
    final cursor =
        ContentStreamParser.cursor(ascii('10 20.5 m q 1 0 0 1 5 -5 cm /F1 Tf'));

    expect(cursor.nextOperator(), 'm');
    expect(cursor.pendingIsNumeric, isTrue);
    expect(cursor.operatorCode, 0x6d);
    expect(cursor.numbers.sublist(0, cursor.numberCount), [10, 20.5]);

    expect(cursor.nextOperator(), 'q');
    expect((cursor.pendingIsNumeric, cursor.numberCount), (true, 0));
    expect(cursor.operatorCode, 0x71);

    expect(cursor.nextOperator(), 'cm');
    expect(cursor.operatorCode, 0x6d63);
    final cm = cursor.takeOperation();
    expect(cm.numberOperands, [1, 0, 0, 1, 5, -5]);
    expect(cm.operands, [
      const CosInteger(1),
      const CosInteger(0),
      const CosInteger(0),
      const CosInteger(1),
      const CosInteger(5),
      const CosInteger(-5),
    ]);

    expect(cursor.nextOperator(), 'Tf');
    expect(cursor.pendingIsNumeric, isFalse);
    expect(cursor.takeOperation().operands, [const CosName('F1')]);

    expect(cursor.nextOperator(), isNull);
    expect(cursor.operationCount, 4);
    expect(cursor.isFinished, isTrue);
  });

  test('braces and long keywords carry no operator code', () {
    final cursor = ContentStreamParser.cursor(
        ascii('0 0 m 50 50 { S } /P <<>> BDC 1 abcd EMC BI /W 1 /H 1 '
            '/CS /G /BPC 8 ID \x7f EI'));
    final seen = <(String, int, bool)>[];
    String? operator;
    while ((operator = cursor.nextOperator()) != null) {
      seen.add((operator!, cursor.operatorCode, cursor.pendingIsNumeric));
    }
    expect(seen, [
      ('m', 0x6d, true),
      ('{', -1, true),
      ('S', 0x53, true),
      ('}', -1, true),
      ('BDC', 0x434442, false),
      ('abcd', -1, true),
      ('EMC', 0x434d45, true),
      ('BI', 0x4942, false),
    ]);
  });

  test('operands stay exact through the unboxed operand buffer', () {
    final numbers = ContentStreamParser.parse(
            ascii('9007199254740993 -0 -0.0 .5 5. 123456789012345678 +3 '
                '-9007199254740993 1.25 m'))
        .single;
    final values = numbers.numberOperands!;
    expect(values, [
      9007199254740993,
      0,
      -0.0,
      0.5,
      5.0,
      123456789012345678,
      3,
      -9007199254740993,
      1.25,
    ]);
    expect([for (final v in values) v is int],
        [true, true, false, false, false, true, true, true, false]);
    expect((values[2] as double).isNegative, isTrue);
    expect(numbers.operands[0], const CosInteger(9007199254740993));
    expect(numbers.operands[2], const CosReal(-0.0));
    expect(numbers.operands[7], const CosInteger(-9007199254740993));

    // Numbers before the first non-number operand convert in order.
    final mixed = ContentStreamParser.parse(
            ascii('1 2.5 9007199254740993 /Name true 3 -0.0 xyz'))
        .single;
    expect(mixed.numberOperands, isNull);
    expect(mixed.operands, [
      const CosInteger(1),
      const CosReal(2.5),
      const CosInteger(9007199254740993),
      const CosName('Name'),
      const CosBoolean(true),
      const CosInteger(3),
      const CosReal(-0.0),
    ]);

    // An operator with more operands than the initial buffer holds.
    final many = ContentStreamParser.parse(
            ascii('${[for (var i = 0; i < 20; i++) '$i.5'].join(' ')} xx'))
        .single;
    expect(many.numberOperands, [for (var i = 0; i < 20; i++) i + 0.5]);
  });

  test('DCT inline image ignores EI-like bytes before JPEG EOI', () {
    final bytes = BytesBuilder()
      ..add(ascii('q BI /W 1 /H 1 /CS /RGB /BPC 8 /F /DCT ID\r\n'))
      ..add([0xFF, 0xD8, 0x20, 0x45, 0x49, 0x20, 0x00, 0xFF, 0xD9])
      ..add(ascii('\r\nEI Q'));
    final ops = ContentStreamParser.parse(bytes.takeBytes());
    expect(ops.map((op) => op.operator), ['q', 'BI', 'Q']);

    final data = ops[1].operands[1] as CosString;
    expect(data.bytes, [0xFF, 0xD8, 0x20, 0x45, 0x49, 0x20, 0x00, 0xFF, 0xD9]);
  });

  test('serializes regular content operations', () {
    final bytes = ContentStreamSerializer.serialize([
      ContentOperation('q', const []),
      ContentOperation('cm', const [
        CosInteger(1),
        CosInteger(0),
        CosInteger(0),
        CosInteger(1),
        CosInteger(50),
        CosInteger(50),
      ]),
      ContentOperation('Tf', const [CosName('F1'), CosInteger(12)]),
      ContentOperation('Tj', [CosString.fromText('Hi')]),
      ContentOperation('Q', const []),
    ]);

    expect(
        latin1.decode(bytes), 'q\n1 0 0 1 50 50 cm\n/F1 12 Tf\n(Hi) Tj\nQ\n');
  });

  test('incremental numeric operations stay primitive until COS access', () {
    final cursor = ContentStreamParser.cursor(ascii('1 2.5 3 m /F1 12 Tf'));
    final move = cursor.nextOperation()!;
    expect(move.operator, 'm');
    expect(move.numberOperands, <num>[1, 2.5, 3]);
    expect(move.operands, const <CosObject>[
      CosInteger(1),
      CosReal(2.5),
      CosInteger(3),
    ]);

    final font = cursor.nextOperation()!;
    expect(font.operator, 'Tf');
    expect(font.numberOperands, isNull,
        reason: 'mixed operands retain their general COS representation');
    expect(font.operands, const <CosObject>[CosName('F1'), CosInteger(12)]);
  });

  test('serializes inline image operations', () {
    final bytes = ContentStreamSerializer.serialize([
      ContentOperation('BI', [
        CosDictionary({
          'W': const CosInteger(2),
          'H': const CosInteger(1),
          'CS': const CosName('G'),
          'BPC': const CosInteger(8),
        }),
        CosString(Uint8List.fromList([0x00, 0xFF])),
      ]),
    ]);

    expect(bytes, ascii('BI /W 2 /H 1 /CS /G /BPC 8 ID\n\x00\xff\nEI\n'));
  });

  test('inline image keys are escaped and reals can keep every digit', () {
    final bytes = ContentStreamSerializer.serialize([
      ContentOperation('cm', const [
        CosReal(0.0000004), CosInteger(0), CosInteger(0), //
        CosReal(0.0000004), CosInteger(0), CosInteger(0),
      ]),
      ContentOperation('BI', [
        CosDictionary({
          'W': const CosInteger(1),
          'H': const CosInteger(1),
          'A B': const CosInteger(1),
        }),
        CosString(Uint8List.fromList([0x7f])),
      ]),
    ], preserveRealPrecision: true);
    final text = latin1.decode(bytes);
    // a key with a space can't break out into the content as an operator
    expect(text, contains('/A#20B 1'));
    final cm = ContentStreamParser.parse(bytes).first;
    expect((cm.operands.first as CosReal).value, closeTo(0.0000004, 1e-12));
  });

  test('deeply nested operands are a parse error, not a stack overflow', () {
    final deep = '${'[' * 100000}(x)${']' * 100000} TJ';
    expect(() => ContentStreamParser.parse(ascii(deep)),
        throwsA(isA<CosParseException>()));
    final dict = '/P ${'<< /A ' * 100000}1${' >>' * 100000} BDC EMC';
    expect(() => ContentStreamParser.parse(ascii(dict)),
        throwsA(isA<CosParseException>()));
  });

  test('ordinary nesting in operands still parses', () {
    final ops = ContentStreamParser.parse(
        ascii('/P << /A [1 [2 << /B [3] >>]] >> BDC [(a) -250 (b)] TJ EMC'));
    expect(ops.map((op) => op.operator), ['BDC', 'TJ', 'EMC']);
  });
}
