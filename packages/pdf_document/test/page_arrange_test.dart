import 'package:pdf_document/pdf_document.dart';
import 'package:test/test.dart';

import 'page_insert_test.dart' show labeledPdf, labelsOf, open;

void main() {
  group('PdfPageArrangement.sequence', () {
    List<int> seq(PdfPageArrangement a, int n) =>
        a.sequence([for (var i = 1; i <= n; i++) i]);

    test('reverse', () {
      expect(seq(PdfPageArrangement.reverse, 5), [5, 4, 3, 2, 1]);
    });

    test('interleave weaves the first half with the second', () {
      expect(seq(PdfPageArrangement.interleave, 6), [1, 4, 2, 5, 3, 6]);
      // an odd count gives the first half the extra page, which ends it
      expect(seq(PdfPageArrangement.interleave, 5), [1, 4, 2, 5, 3]);
    });

    test('interleaveReversed takes the second half last-to-first', () {
      expect(seq(PdfPageArrangement.interleaveReversed, 6), [1, 6, 2, 5, 3, 4]);
      expect(seq(PdfPageArrangement.interleaveReversed, 5), [1, 5, 2, 4, 3]);
    });

    test('separate pulls odd positions ahead of even ones', () {
      expect(seq(PdfPageArrangement.separate, 6), [1, 3, 5, 2, 4, 6]);
      expect(seq(PdfPageArrangement.separate, 5), [1, 3, 5, 2, 4]);
    });

    test('separate undoes interleave and reverse undoes itself', () {
      for (var n = 0; n <= 9; n++) {
        final pages = [for (var i = 0; i < n; i++) i];
        expect(
          PdfPageArrangement.separate
              .sequence(PdfPageArrangement.interleave.sequence(pages)),
          pages,
        );
        expect(
          PdfPageArrangement.reverse
              .sequence(PdfPageArrangement.reverse.sequence(pages)),
          pages,
        );
      }
    });

    test('changes() is exactly when the sequence moves something', () {
      for (final a in PdfPageArrangement.values) {
        for (var n = 0; n <= 6; n++) {
          final pages = [for (var i = 0; i < n; i++) i];
          expect(a.changes(n), a.sequence(pages).toString() != '$pages',
              reason: '$a over $n');
        }
      }
    });
  });

  group('PdfPageArrangement.order', () {
    test('only the chosen slots move, even when they are scattered', () {
      expect(
        PdfPageArrangement.reverse.order(8, [6, 1, 3]),
        [0, 6, 2, 3, 4, 5, 1, 7],
      );
      expect(
        PdfPageArrangement.interleave.order(7, [1, 2, 4, 5]),
        [0, 1, 4, 3, 2, 5, 6],
      );
    });

    test('duplicates are ignored; out-of-range indices throw', () {
      expect(PdfPageArrangement.reverse.order(3, [0, 2, 2]), [2, 1, 0]);
      expect(() => PdfPageArrangement.reverse.order(3, [3]), throwsRangeError);
      expect(() => PdfPageArrangement.reverse.order(3, [-1]), throwsRangeError);
    });
  });

  group('PdfEditor.arrangePages', () {
    test('rejoins a duplex job scanned on a single-sided feeder', () {
      // fronts F1..F3 then backs scanned after flipping the stack: B3 B2 B1
      final editor = PdfEditor(open(labeledPdf('P', 6)));
      expect(
        editor.arrangePages(
            [0, 1, 2, 3, 4, 5], PdfPageArrangement.interleaveReversed),
        isTrue,
      );
      expect(
          labelsOf(open(editor.save())), ['P1', 'P6', 'P2', 'P5', 'P3', 'P4']);
    });

    test('reverses a selection in place', () {
      final editor = PdfEditor(open(labeledPdf('P', 5)));
      editor.arrangePages([1, 2, 3], PdfPageArrangement.reverse);
      expect(labelsOf(open(editor.save())), ['P1', 'P4', 'P3', 'P2', 'P5']);
    });

    test('a no-op arrangement stages nothing', () {
      final editor = PdfEditor(open(labeledPdf('P', 4)));
      expect(editor.arrangePages([2], PdfPageArrangement.reverse), isFalse);
      expect(
          editor.arrangePages([0, 1], PdfPageArrangement.interleave), isFalse);
      expect(editor.hasChanges, isFalse);
    });
  });
}
