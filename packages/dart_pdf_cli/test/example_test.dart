import 'package:dart_pdf_cli/dart_pdf_cli.dart';
import 'package:test/test.dart';

import '../example/main.dart';

void main() {
  test("the example's document is readable through the service", () {
    final document = const DartPdfService().open(samplePdf());
    expect(document.inspect()['pageCount'], 1);
    expect('${document.extractText()}', contains('Meeting notes'));
  });
}
