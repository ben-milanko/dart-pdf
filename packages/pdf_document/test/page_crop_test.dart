import 'package:pdf_cos/pdf_cos.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';
import 'package:test/test.dart';

void main() {
  test('tightens only the visible box and keeps vector bytes and markups', () {
    final setup =
        PdfEditor(PdfDocument.open(buildMultiPagePdf(2, rotation: 90)))
          ..addStamp(0, const PdfRect(80, 170, 200, 230), 'CORRELATION COPY');
    final source = PdfDocument.open(setup.save());
    source.page(0).dict['CropBox'] = CosArray([
      CosInteger(30),
      CosInteger(40),
      CosInteger(500),
      CosInteger(690),
    ]);
    final original = source.page(0);
    final originalBytes = original.contentBytes();
    final originalAnnotation = original.annotations.single;
    const expected = PdfRect(30, 150, 480, 600);

    final editor = PdfEditor(source)
      ..cropPagesToBounds({0: const PdfRect(0, 150, 480, 600)});
    final output = PdfDocument.open(editor.save());
    final cropped = output.page(0);
    expect(cropped.mediaBox, original.mediaBox);
    expect(cropped.cropBox, expected);
    expect(cropped.rotation, 90);
    expect(cropped.contentBytes(), orderedEquals(originalBytes));
    expect(cropped.annotations.single.rect, originalAnnotation.rect);
    expect(cropped.annotations.single.contents, 'CORRELATION COPY');
    expect(output.page(1).cropBox, source.page(1).cropBox);
    expect(editor.impact.contentPages, {0});
    expect(editor.impact.annotationPages, isEmpty);
  });

  test('non-overlapping and full bounds are no-ops', () {
    final source = PdfDocument.open(buildMultiPagePdf(2));
    final editor = PdfEditor(source)
      ..cropPagesToBounds({
        0: const PdfRect(800, 800, 1000, 1000),
        1: const PdfRect(-100, -100, 1000, 1000),
      });
    expect(editor.hasChanges, isFalse);
  });

  test('rejects a bad selection before any page mutation', () {
    final editor = PdfEditor(PdfDocument.open(buildMultiPagePdf(2)));
    expect(
      () => editor.cropPagesToBounds({
        0: const PdfRect(40, 40, 200, 200),
        1: const PdfRect(20, 20, double.nan, 40),
      }),
      throwsArgumentError,
    );
    expect(editor.hasChanges, isFalse);
  });
}
