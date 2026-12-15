import 'package:pdf_document/pdf_document.dart';
import 'package:pdf_graphics/pdf_graphics.dart';
import 'package:test/test.dart';

PdfPath _rect(double l, double b, double r, double t, {bool close = true}) =>
    PdfPath([
      PdfMoveTo(l, b),
      PdfLineTo(r, b),
      PdfLineTo(r, t),
      PdfLineTo(l, t),
      if (close) const PdfClosePath(),
    ]);

void main() {
  group('pdfPathAxisAlignedRect', () {
    test('recognizes closed, unclosed, and 5-vertex axis-aligned rects', () {
      expect(pdfPathAxisAlignedRect(_rect(10, 20, 100, 200)),
          const PdfRect(10, 20, 100, 200));
      expect(pdfPathAxisAlignedRect(_rect(10, 20, 100, 200, close: false)),
          const PdfRect(10, 20, 100, 200));
      const fivePoint = PdfPath([
        PdfMoveTo(0, 0),
        PdfLineTo(50, 0),
        PdfLineTo(50, 40),
        PdfLineTo(0, 40),
        PdfLineTo(0, 0),
      ]);
      expect(pdfPathAxisAlignedRect(fivePoint), const PdfRect(0, 0, 50, 40));
    });

    test('rejects skewed, rotated, bowtie, and multi-subpath paths', () {
      const jittered = PdfPath([
        PdfMoveTo(0.00003, 100),
        PdfLineTo(200, 100),
        PdfLineTo(200, 0.001),
        PdfLineTo(0.00006, 0.001),
      ]);
      expect(pdfPathAxisAlignedRect(jittered), isNull);

      const bowtie = PdfPath([
        PdfMoveTo(0, 0),
        PdfLineTo(10, 10),
        PdfLineTo(10, 0),
        PdfLineTo(0, 10),
        PdfClosePath(),
      ]);
      expect(pdfPathAxisAlignedRect(bowtie), isNull);

      const twoRects = PdfPath([
        PdfMoveTo(0, 0),
        PdfLineTo(10, 0),
        PdfLineTo(10, 10),
        PdfLineTo(0, 10),
        PdfClosePath(),
        PdfMoveTo(20, 0),
        PdfLineTo(30, 0),
        PdfLineTo(30, 10),
        PdfLineTo(20, 10),
        PdfClosePath(),
      ]);
      expect(pdfPathAxisAlignedRect(twoRects), isNull);
    });
  });

  group('pdfPathInscribedQuad', () {
    test('returns exact inscribed box for jittered near-rectangular quad', () {
      const jittered = PdfPath([
        PdfMoveTo(0.00003, 2383.92),
        PdfLineTo(3370.32, 2383.92),
        PdfLineTo(3370.32, 0.00097),
        PdfLineTo(0.00006, 0.00073),
      ]);
      final inner = pdfPathInscribedQuad(jittered);
      expect(inner, isNotNull);
      expect(inner!.left, 0.00006);
      expect(inner.bottom, 0.00097);
      expect(inner.right, 3370.32);
      expect(inner.top, 2383.92);
    });

    test('returns tight inscribed box for a convex trapezoid', () {
      const trapezoid = PdfPath([
        PdfMoveTo(0, 0),
        PdfLineTo(100, 0),
        PdfLineTo(90, 80),
        PdfLineTo(10, 80),
        PdfClosePath(),
      ]);
      expect(pdfPathInscribedQuad(trapezoid), const PdfRect(10, 0, 90, 80));
    });

    test('rejects bowtie, concave, triangular, and curved paths', () {
      const bowtie = PdfPath([
        PdfMoveTo(0, 0),
        PdfLineTo(100, 100),
        PdfLineTo(100, 0),
        PdfLineTo(0, 100),
      ]);
      expect(pdfPathInscribedQuad(bowtie), isNull);

      const concave = PdfPath([
        PdfMoveTo(0, 0),
        PdfLineTo(100, 0),
        PdfLineTo(20, 20),
        PdfLineTo(0, 100),
      ]);
      expect(pdfPathInscribedQuad(concave), isNull);

      const triangle = PdfPath([
        PdfMoveTo(0, 0),
        PdfLineTo(100, 0),
        PdfLineTo(50, 100),
        PdfClosePath(),
      ]);
      expect(pdfPathInscribedQuad(triangle), isNull);

      const curved = PdfPath([
        PdfMoveTo(0, 0),
        PdfLineTo(100, 0),
        PdfCubicTo(100, 50, 100, 50, 100, 100),
        PdfLineTo(0, 100),
        PdfClosePath(),
      ]);
      expect(pdfPathInscribedQuad(curved), isNull);
    });
  });

  group('ClipCompactingPdfDevice / compactRedundantClips', () {
    test('elides enclosing rect and jittered-quad clips with their scopes', () {
      const jitteredPage = PdfPath([
        PdfMoveTo(0.00003, 1000),
        PdfLineTo(1000, 1000),
        PdfLineTo(1000, 0.00097),
        PdfLineTo(0.00006, 0.00073),
      ]);
      final commands = <PdfRenderCommand>[
        const PdfSaveCommand(),
        PdfClipPathCommand(_rect(0, 0, 1000, 1000), PdfFillRule.evenOdd),
        PdfFillPathCommand(
            _rect(100, 100, 200, 200), PdfColor.black, PdfFillRule.nonzero, 1),
        const PdfRestoreCommand(),
        const PdfSaveCommand(),
        const PdfClipPathCommand(jitteredPage, PdfFillRule.evenOdd),
        PdfStrokePathCommand(_rect(100, 100, 200, 200), PdfColor.black,
            const PdfStroke(width: 1), 1),
        const PdfRestoreCommand(),
      ];

      final compacted = compactRedundantClips(commands);
      expect(compacted.map((c) => c.runtimeType).toList(), [
        PdfFillPathCommand,
        PdfStrokePathCommand,
      ]);
    });

    test('keeps clips that intersect or come within AA pad of painted bounds',
        () {
      final commands = <PdfRenderCommand>[
        const PdfSaveCommand(),
        PdfClipPathCommand(_rect(0, 0, 100, 100), PdfFillRule.nonzero),
        // Within 2pt pad of right edge (99 + 2 > 100).
        PdfFillPathCommand(
            _rect(10, 10, 99, 50), PdfColor.black, PdfFillRule.nonzero, 1),
        const PdfRestoreCommand(),
      ];

      final compacted = compactRedundantClips(commands);
      expect(compacted.map((c) => c.runtimeType).toList(), [
        PdfSaveCommand,
        PdfClipPathCommand,
        PdfFillPathCommand,
        PdfRestoreCommand,
      ]);
    });

    test('keeps clip when wide stroke miter extends past clip edge', () {
      final commands = <PdfRenderCommand>[
        const PdfSaveCommand(),
        PdfClipPathCommand(_rect(0, 0, 100, 100), PdfFillRule.nonzero),
        // Centerline is 5pt inside, but miter stroke width=4 miterLimit=10 expands by 20pt.
        PdfStrokePathCommand(_rect(5, 5, 95, 95), PdfColor.black,
            const PdfStroke(width: 4, join: 0, miterLimit: 10), 1),
        const PdfRestoreCommand(),
      ];

      final compacted = compactRedundantClips(commands);
      expect(compacted.whereType<PdfClipPathCommand>(), hasLength(1));
    });

    test('keeps disjoint clips so clipped-away paint stays invisible', () {
      final commands = <PdfRenderCommand>[
        const PdfSaveCommand(),
        PdfClipPathCommand(_rect(0, 0, 50, 50), PdfFillRule.nonzero),
        PdfClipPathCommand(_rect(60, 0, 100, 50), PdfFillRule.nonzero),
        PdfFillPathCommand(
            _rect(10, 10, 20, 20), PdfColor.black, PdfFillRule.nonzero, 1),
        const PdfRestoreCommand(),
      ];

      final compacted = compactRedundantClips(commands);
      expect(compacted.whereType<PdfClipPathCommand>(), hasLength(2));
    });

    test('keeps non-quad clips and preserves transparency groups & soft masks',
        () {
      const triangle = PdfPath([
        PdfMoveTo(0, 0),
        PdfLineTo(100, 0),
        PdfLineTo(50, 100),
        PdfClosePath(),
      ]);
      final commands = <PdfRenderCommand>[
        const PdfSaveCommand(),
        const PdfClipPathCommand(triangle, PdfFillRule.nonzero),
        PdfFillPathCommand(
            _rect(40, 20, 60, 40), PdfColor.black, PdfFillRule.nonzero, 1),
        const PdfRestoreCommand(),
        const PdfSaveCommand(),
        PdfClipPathCommand(_rect(0, 0, 1000, 1000), PdfFillRule.nonzero),
        const PdfBeginGroupCommand(0.5),
        const PdfSaveCommand(),
        PdfClipPathCommand(_rect(0, 0, 1000, 1000), PdfFillRule.nonzero),
        PdfFillPathCommand(
            _rect(100, 100, 200, 200), PdfColor.black, PdfFillRule.nonzero, 1),
        const PdfRestoreCommand(),
        const PdfEndGroupCommand(),
        const PdfRestoreCommand(),
      ];

      final compacted = compactRedundantClips(commands);
      // Triangle clip kept; outer clip before beginGroup flushed; inner
      // redundant clip inside the group elided!
      expect(compacted.whereType<PdfClipPathCommand>(), hasLength(2));
      expect(compacted.whereType<PdfBeginGroupCommand>(), hasLength(1));
      expect(compacted.whereType<PdfEndGroupCommand>(), hasLength(1));
    });

    test('elides page-edge clips whose boundary lies outside cropBox', () {
      const cropBox = PdfRect(0, 0, 1000, 1000);
      final commands = <PdfRenderCommand>[
        const PdfSaveCommand(),
        // Left edge at -1e-7 <= cropBox.left; border stroke starts at x=-0.5.
        PdfClipPathCommand(
            _rect(-1e-7, 0.001, 1000.001, 1000.001), PdfFillRule.evenOdd),
        PdfStrokePathCommand(
          _rect(-0.5, 20, 950, 950),
          PdfColor.black,
          const PdfStroke(width: 1),
          1,
        ),
        const PdfRestoreCommand(),
        // A clip whose right edge sits INSIDE cropBox must stay when painted
        // geometry crosses it.
        const PdfSaveCommand(),
        PdfClipPathCommand(_rect(-10, 0, 500, 1000), PdfFillRule.evenOdd),
        PdfStrokePathCommand(
          _rect(100, 100, 600, 200),
          PdfColor.black,
          const PdfStroke(width: 1),
          1,
        ),
        const PdfRestoreCommand(),
      ];

      final compacted = compactRedundantClips(commands, cropBox: cropBox);
      expect(compacted.whereType<PdfClipPathCommand>(), hasLength(1));
      expect(compacted.whereType<PdfStrokePathCommand>(), hasLength(2));
    });

    test('preserves optional interface set when wrapping target devices', () {
      final recorder = RecordingPdfDevice();
      final wrapped = ClipCompactingPdfDevice.wrap(recorder);
      expect(wrapped, isA<PdfTiledCellSink>());
      expect(wrapped, isA<PdfTransparencyGroupDevice>());
    });
  });
}
