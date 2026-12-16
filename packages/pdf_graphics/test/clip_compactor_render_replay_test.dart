import 'dart:typed_data';

import 'package:pdf_cos/pdf_cos.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:pdf_graphics/pdf_graphics.dart';
import 'package:test/test.dart';

const _bounds = PdfRect(0, 0, 100, 100);
const _box = PdfPath([
  PdfMoveTo(0, 0),
  PdfLineTo(100, 0),
  PdfLineTo(100, 100),
  PdfLineTo(0, 100),
  PdfClosePath(),
]);
const _clip = PdfClipPathCommand(_box, PdfFillRule.nonzero);

List<PdfRenderCommand> _scoped(PdfRenderCommand paint) => [
      const PdfSaveCommand(),
      _clip,
      paint,
      const PdfRestoreCommand(),
    ];

void _expectReplay(PdfRenderCommand paint, {required bool keepClip}) {
  final result = compactRedundantClips(_scoped(paint));
  expect(result.map((command) => command.runtimeType), [
    if (keepClip) ...[PdfSaveCommand, PdfClipPathCommand],
    paint.runtimeType,
    if (keepClip) PdfRestoreCommand,
  ]);
  final replayed = result[keepClip ? 2 : 0];
  if (paint is PdfDrawTextCommand) {
    expect((replayed as PdfDrawTextCommand).run, same(paint.run));
  } else if (paint is PdfDrawImageCommand) {
    expect((replayed as PdfDrawImageCommand).request, same(paint.request));
  } else if (paint is PdfDrawTiledCellCommand) {
    expect(replayed, same(paint));
  }
}

void main() {
  test('keeps a clip for transformed glyphs or their stroke crossing it', () {
    const outline = PdfPath([
      PdfMoveTo(0, 0),
      PdfCubicTo(-0.2, 0.4, 0.4, 1.2, 0.9, 0.8),
      PdfLineTo(0.6, -0.1),
      PdfClosePath(),
    ]);
    PdfDrawTextCommand text(PdfMatrix transform, {double? stroke}) =>
        PdfDrawTextCommand(
          PdfTextRun(
            text: ' A',
            transform: transform,
            color: PdfColor.black,
            width: 1.2,
            glyphs: const [
              PdfGlyphPlacement(offset: 0),
              PdfGlyphPlacement(offset: 0.3, offsetY: 0.2, outline: outline),
            ],
            strokeColor: stroke == null ? null : PdfColor.black,
            strokeWidth: stroke ?? 0,
          ),
        );

    final inside = text(const PdfMatrix(10, 2, -3, 12, 40, 40));
    _expectReplay(inside, keepClip: false);

    final crossing = text(const PdfMatrix(10, 2, -3, 12, 96, 40));
    _expectReplay(crossing, keepClip: true);

    final stroked = text(const PdfMatrix(10, 2, -3, 12, 83, 40), stroke: 6);
    _expectReplay(stroked, keepClip: true);
  });

  test('uses fallback text bounds while retaining invisible text commands', () {
    const nearEdge = PdfDrawTextCommand(
      PdfTextRun(
        text: 'A',
        transform: PdfMatrix(10, 0, 0, 10, 96, 40),
        color: PdfColor.black,
        width: 1,
      ),
    );
    const invisible = PdfDrawTextCommand(
      PdfTextRun(
        text: 'searchable text',
        transform: PdfMatrix(10, 0, 0, 10, 96, 40),
        color: PdfColor.black,
        width: 14,
        invisible: true,
      ),
    );
    _expectReplay(nearEdge, keepClip: true);
    _expectReplay(invisible, keepClip: false);
  });

  test('checks every corner of a skewed or reflected image', () {
    final stream = CosStream(CosDictionary(), Uint8List(0));
    PdfDrawImageCommand image(PdfMatrix transform) => PdfDrawImageCommand(
          PdfImageRequest(stream: stream, transform: transform),
        );

    final inside = image(const PdfMatrix(-20, 5, 8, 20, 55, 40));
    _expectReplay(inside, keepClip: false);

    // Only the transformed top-right corner goes outside the clip.
    final crossing = image(const PdfMatrix(15, 0, 12, 20, 77, 40));
    _expectReplay(crossing, keepClip: true);
  });

  test('compacts a soft mask separately and keeps following clip state', () {
    const paint = PdfFillPathCommand(
      PdfPath([
        PdfMoveTo(20, 20),
        PdfLineTo(60, 20),
        PdfLineTo(40, 60),
        PdfClosePath(),
      ]),
      PdfColor.black,
      PdfFillRule.nonzero,
      1,
    );
    final mask = PdfEndSoftMaskedCommand(
      luminosity: true,
      backdrop: _bounds,
      maskCommands: _scoped(paint),
      backdropLuminance: 0.25,
      transferScale: 0.8,
      transferOffset: 0.1,
    );
    final result = compactRedundantClips([
      const PdfSaveCommand(),
      _clip,
      const PdfBeginSoftMaskedCommand(),
      paint,
      mask,
      paint,
      const PdfRestoreCommand(),
    ]);
    expect(result.map((command) => command.runtimeType), [
      PdfSaveCommand,
      PdfClipPathCommand,
      PdfBeginSoftMaskedCommand,
      PdfFillPathCommand,
      PdfEndSoftMaskedCommand,
      PdfFillPathCommand,
      PdfRestoreCommand,
    ]);
    final replayedMask = result[4] as PdfEndSoftMaskedCommand;
    final maskPaint = replayedMask.maskCommands.single as PdfFillPathCommand;
    expect(maskPaint.path, same(paint.path));
    expect(maskPaint.alpha, paint.alpha);
    expect(replayedMask.backdrop, _bounds);
    expect(replayedMask.luminosity, isTrue);
    expect(replayedMask.backdropLuminance, 0.25);
    expect(replayedMask.transferScale, 0.8);
    expect(replayedMask.transferOffset, 0.1);
  });

  test('keeps clips before tiled paints and isolated transparency groups', () {
    final tiled = PdfDrawTiledCellCommand(
      const [],
      Float64List.fromList([20]),
      Float64List.fromList([20]),
    );
    _expectReplay(tiled, keepClip: true);

    final result = compactRedundantClips([
      const PdfSaveCommand(),
      _clip,
      const PdfBeginGroupCommand(
        0.6,
        isolated: true,
        knockout: true,
        bounds: _bounds,
      ),
      const PdfEndGroupCommand(),
      const PdfRestoreCommand(),
    ]);
    expect(result.map((command) => command.runtimeType), [
      PdfSaveCommand,
      PdfClipPathCommand,
      PdfBeginGroupCommand,
      PdfEndGroupCommand,
      PdfRestoreCommand,
    ]);
    final group = result[2] as PdfBeginGroupCommand;
    expect(group.isolated, isTrue);
    expect(group.knockout, isTrue);
    expect(group.bounds, _bounds);
  });
}
