import 'package:dart_pdf_editor/src/pdf_page_view.dart';
import 'package:dart_pdf_editor/src/retained_scene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_graphics/pdf_graphics.dart';

void main() {
  const line = PdfPath([PdfMoveTo(0, 0), PdfLineTo(1000, 0)]);
  int count(PdfPath path, List<double> dashes, {int? stopAfter}) =>
      pdfCommandsPathSegmentCount([
        PdfStrokePathCommand(
            path, PdfColor.black, PdfStroke(width: 1, dashArray: dashes), 1),
      ], stopAfter: stopAfter);

  test('a dashed stroke counts the dashes it is painted as', () {
    expect(count(line, const []), 2);
    // 100 periods of one dash each: a move and a line per dash.
    expect(count(line, const [6, 4]), 2 + 200);
    expect(count(line, const [6, 1, 2, 1]), 2 + 400);
    // An odd array swaps dashes and gaps each pass: 1000/5 passes, half on.
    expect(count(line, const [5]), 2 + 200);
    // Curves and closing edges have length too.
    expect(
      count(
        const PdfPath([
          PdfMoveTo(0, 0),
          PdfCubicTo(0, 100, 100, 100, 100, 0),
          PdfClosePath(),
        ]),
        const [5, 5],
      ),
      3 + 80,
    );
  });

  test('degenerate dash arrays and lengths stay bounded', () {
    expect(count(line, const [0, 0]), 2);
    expect(count(line, const [double.infinity, 1]), 2);
    expect(
      count(const PdfPath([PdfMoveTo(0, 0), PdfLineTo(1e300, 0)]),
          const [1e-3, 1e-3]),
      greaterThan(1 << 29),
    );
  });

  test('a sheet of dashed grid lines is not a simple page', () {
    // 400 lines are 800 stored verbs, but 80,000 painted ones.
    final sheet = [
      for (var i = 0; i < 400; i++)
        const PdfStrokePathCommand(
            line, PdfColor.black, PdfStroke(width: 1, dashArray: [6, 4]), 1),
    ];
    const limit = 24000;
    expect(PdfPageView.directPicturePresentationMaxPathSegments, limit);
    expect(pdfCommandsPathSegmentCount(sheet, stopAfter: limit),
        greaterThan(limit));
  });
}
