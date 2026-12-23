import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<int> _alphaAt(ui.Picture picture, ui.Offset point) async {
  final image = await PdfPageRenderer.rasterizeRegion(
    picture,
    ui.Rect.fromCenter(center: point, width: 1, height: 1),
    2,
  );
  try {
    final bytes = (await image.toByteData())!;
    return bytes.getUint8(3);
  } finally {
    image.dispose();
  }
}

Future<Uint8List> _rgbaRegion(
  ui.Picture picture,
  ui.Rect region,
) async {
  final image = await PdfPageRenderer.rasterizeRegion(picture, region, 2);
  try {
    final bytes = (await image.toByteData())!;
    return Uint8List.fromList(bytes.buffer.asUint8List());
  } finally {
    image.dispose();
  }
}

ui.Picture _combine(Iterable<ui.Picture> pictures) {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  for (final picture in pictures) {
    canvas.drawPicture(picture);
  }
  return recorder.endRecording();
}

void _disposeAll(Iterable<ui.Picture> pictures) {
  for (final picture in pictures) {
    picture.dispose();
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('an appearance without images is drawn without yielding', () {
    // The viewer batches cold markups against a per-frame budget. On the web
    // an await hands the event loop to the engine's raster, so awaiting a
    // markup that has nothing to decode cost it one whole frame each.
    final editing = PdfEditingController(buildMultiPagePdf(1));
    addTearDown(editing.dispose);
    editing.addRectangle(0, const PdfRect(100, 100, 200, 200));
    final page = editing.document.page(0);

    final rendered = PdfPageRenderer.renderAnnotationPicturesEager(
        page, page.annotations.single);

    expect(rendered, isA<List<ui.Picture>>());
    _disposeAll(rendered as List<ui.Picture>);
  });

  test('an appearance with an image still waits for its decode', () async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(const ui.Color(0xFF336699), ui.BlendMode.src);
    final picture = recorder.endRecording();
    final image = await picture.toImage(4, 4);
    final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    image.dispose();
    picture.dispose();
    final document = PdfDocument.open(buildMultiPagePdf(1));
    final editor = PdfEditor(document)
      ..addImageStamp(
        0,
        const PdfRect(100, 100, 200, 200),
        PdfEmbeddableImage.decode(png.buffer.asUint8List()),
      );
    final page = PdfDocument.open(editor.save()).page(0);

    final rendered = PdfPageRenderer.renderAnnotationPicturesEager(
        page, page.annotations.single);

    expect(rendered, isA<Future<List<ui.Picture>>>());
    final pictures = await rendered;
    expect(pictures, hasLength(1));
    _disposeAll(pictures);
  });

  test('fragmented selected lines keep one #875 clipped picture per line',
      () async {
    final editing = PdfEditingController(
      buildTextLinesPdf(
        const ['First highlighted line', 'Second highlighted line'],
        size: 12,
      ),
    );
    addTearDown(editing.dispose);
    editing.addMarkup(PdfMarkupKind.highlight, const {
      0: [
        PdfRect(36, 716, 90, 732),
        PdfRect(100, 716, 180, 732),
        PdfRect(36, 692, 100, 708),
        PdfRect(110, 692, 205, 708),
      ],
    });

    final page = editing.document.page(0);
    final annotation = page.annotations.single;
    expect(annotation.behavior.markupQuads, const [
      PdfRect(36, 716, 180, 732),
      PdfRect(36, 692, 205, 708),
    ]);
    final pictures = await PdfPageRenderer.renderAnnotationPictures(
      page,
      annotation,
    );
    addTearDown(() => _disposeAll(pictures));

    expect(pictures, hasLength(2));

    // Annotation pictures use rotated page-raster space (y down). For a
    // 792-point page these are the centres of the first quad, second quad,
    // and the vertical gap between them.
    const first = ui.Offset(80, 68);
    const second = ui.Offset(80, 92);
    const gap = ui.Offset(80, 80);

    expect(await _alphaAt(pictures[0], first), greaterThan(0));
    expect(await _alphaAt(pictures[0], second), 0);
    expect(await _alphaAt(pictures[0], gap), 0);

    expect(await _alphaAt(pictures[1], first), 0);
    expect(await _alphaAt(pictures[1], second), greaterThan(0));
    expect(await _alphaAt(pictures[1], gap), 0);

    final legacy = await PdfPageRenderer.renderAnnotationPicture(
      page,
      annotation,
    );
    final combined = _combine(pictures);
    addTearDown(legacy!.dispose);
    addTearDown(combined.dispose);
    const union = ui.Rect.fromLTRB(34, 58, 207, 102);
    expect(
      await _rgbaRegion(combined, union),
      await _rgbaRegion(legacy, union),
      reason: 'splitting must not alter colour, alpha, or Multiply pixels',
    );
  });

  test('a single-quad Highlight keeps the one-picture path', () async {
    final editing = PdfEditingController(buildTextLinesPdf(const ['One line']));
    addTearDown(editing.dispose);
    editing.apply(
      (editor) => editor.addHighlight(
        0,
        const [PdfRect(36, 716, 120, 732)],
        opacity: 1,
      ),
    );

    final page = editing.document.page(0);
    final pictures = await PdfPageRenderer.renderAnnotationPictures(
      page,
      page.annotations.single,
    );
    addTearDown(() => _disposeAll(pictures));

    expect(pictures, hasLength(1));
  });

  test('overlapping Highlight quads keep one compositing pass', () async {
    final editing = PdfEditingController(buildTextLinesPdf(const ['Overlap']));
    addTearDown(editing.dispose);
    editing.apply(
      (editor) => editor.addHighlight(
        0,
        const [
          PdfRect(36, 716, 140, 732),
          PdfRect(100, 716, 205, 732),
        ],
        opacity: 0.5,
      ),
    );

    final page = editing.document.page(0);
    final annotation = page.annotations.single;
    final pictures = await PdfPageRenderer.renderAnnotationPictures(
      page,
      annotation,
    );
    addTearDown(() => _disposeAll(pictures));
    expect(pictures, hasLength(1),
        reason: 'replaying the complete appearance per overlapping clip '
            'would darken their intersection repeatedly');

    final legacy = await PdfPageRenderer.renderAnnotationPicture(
      page,
      annotation,
    );
    addTearDown(legacy!.dispose);
    const union = ui.Rect.fromLTRB(34, 58, 207, 80);
    expect(
      await _rgbaRegion(pictures.single, union),
      await _rgbaRegion(legacy, union),
      reason: 'overlap must preserve the legacy single-pass pixels',
    );
  });

  test('long Highlights keep bounded single-picture rendering', () async {
    final editing = PdfEditingController(
      buildTextLinesPdf(List.generate(9, (i) => 'Highlighted line $i')),
    );
    addTearDown(editing.dispose);
    editing.apply(
      (editor) => editor.addHighlight(
        0,
        [
          for (var i = 0; i < 9; i++)
            PdfRect(36, 716.0 - i * 20, 180, 732.0 - i * 20),
        ],
        opacity: 1,
      ),
    );

    final page = editing.document.page(0);
    final pictures = await PdfPageRenderer.renderAnnotationPictures(
      page,
      page.annotations.single,
    );
    addTearDown(() => _disposeAll(pictures));

    expect(pictures, hasLength(1),
        reason: 'nine full appearance replays would already do 81 quad '
            'draws; long lists must use one bounded replay');
  });

  test('multi-quad non-Highlight markup keeps the one-picture path', () async {
    final editing = PdfEditingController(buildTextLinesPdf(const ['A', 'B']));
    addTearDown(editing.dispose);
    editing.apply(
      (editor) => editor.addUnderline(
        0,
        const [
          PdfRect(36, 716, 80, 732),
          PdfRect(36, 692, 80, 708),
        ],
      ),
    );

    final page = editing.document.page(0);
    final pictures = await PdfPageRenderer.renderAnnotationPictures(
      page,
      page.annotations.single,
    );
    addTearDown(() => _disposeAll(pictures));

    expect(pictures, hasLength(1));
  });
}
