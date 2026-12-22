import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:pdf_graphics/pdf_graphics.dart';

Uint8List _buildPdf(String content, {String mediaBox = '0 0 200 200'}) {
  final objects = <String>[
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [$mediaBox] /Contents 4 0 R '
        '/Resources << /Font << /F1 5 0 R >> >> >>',
    '<< /Length ${content.length} >>\nstream\n$content\nendstream',
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
  ];
  final buffer = StringBuffer('%PDF-1.4\n');
  final offsets = <int>[];
  for (var i = 0; i < objects.length; i++) {
    offsets.add(buffer.length);
    buffer.write('${i + 1} 0 obj\n${objects[i]}\nendobj\n');
  }
  final xref = buffer.length;
  buffer.write('xref\n0 ${objects.length + 1}\n0000000000 65535 f \n');
  for (final o in offsets) {
    buffer.write('${o.toString().padLeft(10, '0')} 00000 n \n');
  }
  buffer.write('trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\n'
      'startxref\n$xref\n%%EOF\n');
  return Uint8List.fromList(buffer.toString().codeUnits);
}

/// A page with enough strokes, clips and saved states that slices end inside
/// a saved, clipped group as well as between plain strokes.
PdfPage _densePage() {
  final content = StringBuffer();
  for (var i = 0; i < 1500; i++) {
    final x = 10 + (i % 50) * 11;
    final y = 10 + (i ~/ 50) * 25;
    content.write('q $x $y 9 18 re W n ${(i % 3) / 2} 0 0.6 RG 1.5 w '
        '${x - 4} $y m ${x + 14} ${y + 18} l S Q\n');
  }
  return PdfDocument.open(_buildPdf('$content', mediaBox: '0 0 600 800'))
      .page(0);
}

Future<List<int>> _pixels(PdfRetainedScene scene, ui.Picture picture) async {
  final size = scene.pageSize;
  final image = await picture.toImage(size.width.ceil(), size.height.ceil());
  final data = await image.toByteData();
  image.dispose();
  picture.dispose();
  return data!.buffer.asUint8List();
}

Future<PdfRetainedScene> _scene() async {
  final page = _densePage();
  final device = RecordingPdfDevice();
  PdfInterpreter(cos: page.document.cos, device: device).drawPage(page);
  return PdfRetainedScene.fromCommands(page, device.commands);
}

/// Runs [body] with every slice over budget after its first batch, so the
/// number of pauses does not depend on how fast the machine is.
Future<T> _alwaysOverBudget<T>(Future<T> Function() body) async {
  final previous = PdfRetainedScene.debugPacedReplaySlice;
  PdfRetainedScene.debugPacedReplaySlice = Duration.zero;
  try {
    return await body();
  } finally {
    PdfRetainedScene.debugPacedReplaySlice = previous;
  }
}

void main() {
  test('a paused replay paints what an uninterrupted one paints', () async {
    final scene = await _scene();
    addTearDown(scene.dispose);
    expect(scene.commands.length, greaterThan(2000));

    var turns = 0;
    final paced = await _alwaysOverBudget(() => scene.replayPaced(
        pixelRatio: 1,
        abandoned: () {
          turns++;
          return false;
        }));
    expect(turns, greaterThan(10), reason: 'the replay must have paused');
    expect(await _pixels(scene, paced!),
        await _pixels(scene, scene.replay(pixelRatio: 1)));
  });

  test('a replay nobody waits for stops at the next pause', () async {
    final scene = await _scene();
    addTearDown(scene.dispose);
    var asked = 0;
    final picture = await _alwaysOverBudget(() => scene.replayPaced(
        pixelRatio: 1,
        abandoned: () {
          asked++;
          return true;
        }));
    expect(picture, isNull);
    expect(asked, 1);
  });

  test('a scene disposed during a pause yields no picture', () async {
    final scene = await _scene();
    final pending = _alwaysOverBudget(() => scene.replayPaced(pixelRatio: 1));
    scene.dispose();
    expect(await pending, isNull);
  });
}
