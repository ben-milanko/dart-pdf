// PdfInterpreter.coalesceHairlineStrokes: consecutive opaque `0 w` strokes
// reach the device as one path, in order, and anything that could change how
// they composite keeps them apart.
import 'dart:typed_data';

import 'package:pdf_cos/pdf_cos.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:pdf_graphics/pdf_graphics.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';
import 'package:test/test.dart';

final _resources = CosDictionary({
  'ExtGState': CosDictionary({
    'Half': CosDictionary({'CA': const CosReal(0.5)}),
    'Multiply': CosDictionary({'BM': const CosName('Multiply')}),
    'Overprint': CosDictionary({'OP': const CosBoolean(true)}),
  }),
});

List<PdfRenderCommand> _record(String content) {
  final doc = CosDocument.open(buildClassicPdf());
  final device = RecordingPdfDevice();
  PdfInterpreter(cos: doc, device: device).run(
    ContentStreamParser.parse(Uint8List.fromList(content.codeUnits)),
    _resources,
  );
  return device.commands;
}

/// `count` vertical one-pixel-run strokes, each its own `m l S`.
String _runs(int count, {double x0 = 0}) => [
      for (var i = 0; i < count; i++)
        '${x0 + i * 1.5} ${i % 7} m ${x0 + i * 1.5} ${10 + i % 5} l S',
    ].join('\n');

/// Every subpath of [commands]' strokes as (moveX, moveY, lineX, lineY).
List<List<double>> _segments(Iterable<PdfRenderCommand> commands) {
  final out = <List<double>>[];
  for (final c in commands.whereType<PdfStrokePathCommand>()) {
    final cursor = c.path.cursor();
    var start = <double>[];
    while (cursor.moveNext()) {
      switch (cursor.verb) {
        case PdfPathVerb.moveTo:
          start = [cursor.x1, cursor.y1];
        case PdfPathVerb.lineTo:
          out.add([...start, cursor.x1, cursor.y1]);
        default:
          fail('unexpected ${cursor.verb}');
      }
    }
  }
  return out;
}

String _kinds(List<PdfRenderCommand> commands) => commands
    .map((c) => switch (c) {
          PdfStrokePathCommand() => 'S${c.path.segmentCount ~/ 2}',
          PdfFillPathCommand() => 'f',
          PdfSaveCommand() => 'q',
          PdfRestoreCommand() => 'Q',
          PdfClipPathCommand() => 'W',
          PdfSetBlendModeCommand() => 'BM',
          _ => c.runtimeType.toString(),
        })
    .join(' ');

void main() {
  tearDown(() => PdfInterpreter.coalesceHairlineStrokes = true);

  test('a run of hairline strokes reaches the device as one path', () {
    final commands = _record('0 w 0 0 1 RG\n${_runs(50)}');
    final stroke = commands.single as PdfStrokePathCommand;
    expect(stroke.stroke.width, 0);
    expect(stroke.alpha, 1);
    expect(stroke.color, const PdfColor(0, 0, 1));

    PdfInterpreter.coalesceHairlineStrokes = false;
    final separate = _record('0 w 0 0 1 RG\n${_runs(50)}');
    expect(separate, hasLength(50));
    // The same subpaths in the same order.
    expect(_segments(commands), _segments(separate));
  });

  test('colour, width and cap state may change inside a run', () {
    // Re-stating the same paint keeps one run; a new colour starts another.
    final commands = _record('0 w 0 G\n${_runs(3)}\n0 G 0 w 0 J\n${_runs(3)}\n'
        '1 0 0 RG\n${_runs(3)}\n0 J 2 w 0 w\n${_runs(2)}');
    expect(_kinds(commands), 'S6 S5');
    expect((commands.last as PdfStrokePathCommand).color,
        const PdfColor(1, 0, 0));
    // A different cap is a different hairline style.
    expect(_kinds(_record('0 w\n${_runs(3)}\n1 J\n${_runs(3)}')), 'S3 S3');
  });

  test('anything that reaches the device ends the run, in order', () {
    expect(_kinds(_record('0 w\n${_runs(3)}\nq\n${_runs(2)}\nQ\n${_runs(2)}')),
        'S3 q S2 Q S2');
    expect(_kinds(_record('0 w\n${_runs(3)}\n0 0 5 5 re f\n${_runs(2)}')),
        'S3 f S2');
    expect(
        _kinds(_record(
            '0 w\n${_runs(3)}\nq 0 0 50 50 re W n\n${_runs(2)}\nQ ${_runs(1)}')),
        'S3 q W S2 Q S1');
  });

  test('strokes that would composite differently stay separate', () {
    for (final (label, prefix) in [
      ('a real width', '0.5 w'),
      ('stroke alpha', '0 w /Half gs'),
      ('a blend mode', '0 w /Multiply gs'),
      ('overprint', '0 w /Overprint gs'),
      ('a dash', '0 w [2 1] 0 d'),
    ]) {
      final strokes =
          _record('$prefix\n${_runs(4)}').whereType<PdfStrokePathCommand>();
      expect(strokes, hasLength(4), reason: label);
    }
    // `W S` clips with the stroked path: never part of a run.
    expect(_kinds(_record('0 w\n${_runs(2)}\n0 0 m 5 5 l W S\n${_runs(2)}')),
        'S2 S1 W S2');
  });

  test('a run is capped so each merged path stays a local band', () {
    final commands = _record('0 w\n${_runs(5000)}');
    expect(commands.length, greaterThan(1));
    for (final c in commands.cast<PdfStrokePathCommand>()) {
      expect(c.path.segmentCount, lessThanOrEqualTo(4096));
    }
    PdfInterpreter.coalesceHairlineStrokes = false;
    expect(_segments(commands), _segments(_record('0 w\n${_runs(5000)}')));
  });

  test('a run closes at the end of a form XObject, before its restore', () {
    final doc = CosDocument.open(buildClassicPdf());
    final form = CosStream(
        CosDictionary({
          'Type': const CosName('XObject'),
          'Subtype': const CosName('Form'),
          'BBox': CosArray(const [
            CosInteger(0),
            CosInteger(0),
            CosInteger(500),
            CosInteger(500)
          ]),
        }),
        Uint8List.fromList('0 w\n${_runs(3)}'.codeUnits));
    final device = RecordingPdfDevice();
    PdfInterpreter(cos: doc, device: device).run(
      ContentStreamParser.parse(
          Uint8List.fromList('0 w\n${_runs(2)}\n/Fm Do\n${_runs(2)}'.codeUnits)),
      CosDictionary({
        'XObject': CosDictionary({'Fm': form}),
      }),
    );
    final kinds = _kinds(device.commands);
    expect(kinds, startsWith('S2 q'));
    expect(kinds, endsWith('S3 Q S2'));
  });

  test('a chunked page walk records the same runs as one walk', () async {
    final doc = PdfDocument.open(buildClassicPdf());
    final page = doc.page(0);
    final content =
        Uint8List.fromList('0 w\n${_runs(40)}\n1 0 0 RG\n${_runs(9)}'.codeUnits);
    final whole = RecordingPdfDevice();
    PdfInterpreter(cos: doc.cos, device: whole).drawPageContent(page, content);
    final chunked = RecordingPdfDevice();
    final walk = PdfInterpreter(cos: doc.cos, device: chunked)
        .beginPageContent(page, content);
    while (!await walk.advance(operations: 7)) {}
    expect(_kinds(chunked.commands), _kinds(whole.commands));
    expect(_segments(chunked.commands), _segments(whole.commands));
    expect(_kinds(whole.commands), contains('S40 S9'));
  });
}
