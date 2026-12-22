import 'dart:convert';
import 'dart:typed_data';

import 'package:pdf_cos/pdf_cos.dart';
import 'package:test/test.dart';

void main() {
  const source = 'q 1 0 0 1 10.5 -3 cm\n'
      '/F1 12 Tf\n'
      '[(a\\(b) -12.25 <00FF>] TJ\n'
      '/P <</MCID 3 /N /A#20B>> BDC\n'
      'BI /W 2 /H 1 /BPC 8 /CS /G ID ab\nEI\n'
      'Q\n';

  test('one writer gives the bytes of one call per operation', () {
    final operations = [
      // More than one staging buffer's worth.
      for (var i = 0; i < 400; i++)
        ...ContentStreamParser.parse(latin1.encode(source)),
    ];
    final each = BytesBuilder();
    for (final operation in operations) {
      ContentStreamSerializer.writeOperation(operation, each);
    }
    final shared = BytesBuilder();
    final writer = ContentOperationWriter(shared);
    operations.forEach(writer.write);
    writer.flush();

    final expected = each.takeBytes();
    expect(expected.length, greaterThan(3 * 8192));
    expect(shared.takeBytes(), expected);
    expect(ContentStreamSerializer.serialize(operations), expected);
    expect(ContentStreamParser.parse(expected), hasLength(operations.length));
  });

  test('raw lines keep their place between operations', () {
    final out = BytesBuilder();
    ContentOperationWriter(out)
      ..writeLine('q 1 0 0 1 5 5 cm')
      ..write(ContentOperation('f', const []))
      ..writeLine('Q')
      ..flush();
    expect(latin1.decode(out.takeBytes()), 'q 1 0 0 1 5 5 cm\nf\nQ\n');
  });

  test('a string longer than the buffer survives', () {
    final operation = ContentOperation(
        'Tj', [CosString(Uint8List(20000)..fillRange(0, 20000, 65))]);
    final out = BytesBuilder();
    ContentStreamSerializer.writeOperation(operation, out);
    expect(latin1.decode(out.takeBytes()), '(${'A' * 20000}) Tj\n');
  });
}
