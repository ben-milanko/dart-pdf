import 'package:pdf_cos/pdf_cos.dart';
import 'package:pdf_document/src/content_run_rewriter.dart';
import 'package:pdf_document/src/content_writer.dart';
import 'package:test/test.dart';

/// A content-stream number (§7.3.3): an optional sign, digits and at most
/// one period. No exponent, no NaN, no Infinity.
final _numberSyntax = RegExp(r'^[+-]?(\d+\.?\d*|\.\d+)$');

void main() {
  group('ContentWriter.fmt', () {
    test('ordinary values keep the existing spelling', () {
      expect(ContentWriter.fmt(0), '0');
      expect(ContentWriter.fmt(12), '12');
      expect(ContentWriter.fmt(-3), '-3');
      expect(ContentWriter.fmt(1.5), '1.5');
      expect(ContentWriter.fmt(0.12345), '0.123');
      expect(ContentWriter.fmt(1.0004), '1');
      expect(ContentWriter.fmt(2.5e9), '2500000000.0');
      expect(ContentWriter.fmt(0.1234567, 6), '0.123457');
      expect(ContentWriter.fmt(0.10004, 4), '0.1');
    });

    test('NaN writes as 0', () {
      expect(ContentWriter.fmt(double.nan), '0');
      expect(ContentWriter.fmt(double.nan, 6), '0');
    });

    test('+Infinity clamps to the conservative real limit', () {
      expect(ContentWriter.fmt(double.infinity), '32767');
      expect(double.parse(ContentWriter.fmt(double.infinity)),
          CosSerializer.infinityLimit);
    });

    test('-Infinity clamps to the negative limit', () {
      expect(ContentWriter.fmt(double.negativeInfinity), '-32767');
    });

    test('-0.0 and values that round to zero write as unsigned 0', () {
      expect(ContentWriter.fmt(-0.0), '0');
      expect(ContentWriter.fmt(-0.0001), '0');
      expect(ContentWriter.fmt(-0.0000001, 6), '0');
      expect(ContentWriter.fmt(-5.0001), '-5');
    });

    test('huge finite values are not clamped and never use exponents', () {
      expect(ContentWriter.fmt(50000.25), '50000.25');
      expect(ContentWriter.fmt(1e21), '1000000000000000000000.0');
      expect(ContentWriter.fmt(-1e22), '-10000000000000000000000.0');
    });

    test('every spelling is valid number syntax', () {
      for (final value in [
        double.nan,
        double.infinity,
        double.negativeInfinity,
        -0.0,
        -0.0001,
        1e-7,
        1e21,
        -1e300,
      ]) {
        expect(ContentWriter.fmt(value), matches(_numberSyntax),
            reason: '$value');
        expect(ContentWriter.fmt(value, 6), matches(_numberSyntax),
            reason: '$value (6 places)');
        final ops = ContentStreamParser.parse(
            (ContentWriter()..op('w', [value])).takeBytes());
        expect(ops.single.operands.single,
            anyOf(isA<CosInteger>(), isA<CosReal>()),
            reason: '$value reparses');
      }
    });

    test('operators built from a degenerate scale stay parseable', () {
      // A zero-size rect divided into a scale: 0/0 and 1/0.
      const width = 0.0;
      final writer = ContentWriter()
        ..op('cm', [1 / width, 0, 0, 0 / width, -1 / width, 0])
        ..op('re', [0, 0, double.nan, double.infinity]);
      final text = String.fromCharCodes(writer.takeBytes());
      expect(text, '32767 0 0 0 -32767 0 cm\n0 0 0 32767 re\n');
      final ops = ContentStreamParser.parse(writer.takeBytes());
      expect(ops.map((o) => o.operator), ['cm', 're']);
      for (final op in ops) {
        for (final operand in op.operands) {
          expect(operand, anyOf(isA<CosInteger>(), isA<CosReal>()));
        }
      }
    });
  });

  group('numberObject', () {
    test('non-finite values become finite COS numbers instead of throwing', () {
      expect(numberObject(double.nan), isA<CosInteger>());
      expect((numberObject(double.nan) as CosInteger).value, 0);
      expect((numberObject(double.infinity) as CosInteger).value, 32767);
      expect(
          (numberObject(double.negativeInfinity) as CosInteger).value, -32767);
      expect((numberObject(-0.0) as CosInteger).value, 0);
    });
  });
}
