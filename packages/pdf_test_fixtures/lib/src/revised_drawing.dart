import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdf_cos/pdf_cos.dart';

/// Which edition of the drawing [buildDrawingRevision] makes.
enum DrawingRevision {
  /// The first issue.
  a,

  /// The next one: a wall is moved, a store room is taken out, a lift is
  /// added, and a note and the revision table change.
  b,
}

/// Builds a synthetic floor plan in one of two revisions, for comparing
/// drawings: border, grid lines, walls, doors, stairs, hatching, dimensions,
/// notes and a title block on [width] by [height] points of paper.
///
/// [scale], [dx], [dy] and [turn] (degrees) replot the whole sheet a little
/// differently, as another printer setup would, moving it on the paper by
/// points with y up. [rotate] sets the page's /Rotate and lays the drawing
/// out so that it still reads upright. With [text] false the sheet has no
/// text at all. [sheets] pages are made; only [revisedSheets] of them differ
/// in revision B, and [insertedAt] adds a new sheet there.
Uint8List buildDrawingRevision(
  DrawingRevision revision, {
  double width = 1191,
  double height = 842,
  double scale = 1,
  double dx = 0,
  double dy = 0,
  double turn = 0,
  int rotate = 0,
  bool text = true,
  int sheets = 1,
  Set<int> revisedSheets = const {0},
  int? insertedAt,
  String? creationDate,
}) {
  final builder = CosDocumentBuilder();
  CosDictionary dict(Map<String, CosObject> entries) => CosDictionary(entries);
  final font = builder.add(dict({
    'Type': const CosName('Font'),
    'Subtype': const CosName('Type1'),
    'BaseFont': const CosName('Helvetica'),
  }));
  final pages = dict({'Type': const CosName('Pages')});
  final pagesRef = builder.add(pages);
  final kids = <CosObject>[];

  void addPage(String content) {
    final sideways = rotate == 90 || rotate == 270;
    final paperW = sideways ? height : width,
        paperH = sideways ? width : height;
    // the content is drawn upright on width x height, then turned to match
    // the way the viewer will turn it back
    final upright = switch (rotate) {
      90 => '0 1 -1 0 ${_n(paperW)} 0 cm',
      180 => '-1 0 0 -1 ${_n(paperW)} ${_n(paperH)} cm',
      270 => '0 -1 1 0 0 ${_n(paperH)} cm',
      _ => '1 0 0 1 0 0 cm',
    };
    final c = math.cos(turn * math.pi / 180) * scale;
    final s = math.sin(turn * math.pi / 180) * scale;
    final body = 'q\n$upright\n'
        '${_n(c)} ${_n(s)} ${_n(-s)} ${_n(c)} ${_n(dx)} ${_n(dy)} cm\n'
        // the drawing itself is always made at A3 size
        '${_n(width / 1191)} 0 0 ${_n(height / 842)} 0 0 cm\n'
        '$content\nQ\n';
    final bytes = Uint8List.fromList(body.codeUnits);
    final contents = builder
        .add(CosStream(dict({'Length': CosInteger(bytes.length)}), bytes));
    kids.add(builder.add(dict({
      'Type': const CosName('Page'),
      'Parent': pagesRef,
      'MediaBox': CosArray([
        const CosInteger(0),
        const CosInteger(0),
        CosReal(paperW),
        CosReal(paperH),
      ]),
      if (rotate != 0) 'Rotate': CosInteger(rotate),
      'Contents': contents,
      'Resources': dict({
        'Font': dict({'F1': font}),
      }),
    })));
  }

  for (var i = 0; i < sheets; i++) {
    if (insertedAt == i) {
      addPage(_sheet(number: 90, revised: true, text: text, roof: true));
    }
    addPage(_sheet(
      number: i + 1,
      revised: revision == DrawingRevision.b && revisedSheets.contains(i),
      text: text,
    ));
  }
  pages.entries['Kids'] = CosArray(kids);
  pages.entries['Count'] = CosInteger(kids.length);
  final root = builder.add(dict({
    'Type': const CosName('Catalog'),
    'Pages': pagesRef,
  }));
  final info = creationDate == null
      ? null
      : builder.add(dict({
          'CreationDate': CosString(Uint8List.fromList(creationDate.codeUnits)),
        }));
  return builder.build(root: root, info: info);
}

String _n(num v) {
  final s = v.toStringAsFixed(6);
  return s.contains('.')
      ? s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '')
      : s;
}

String _sheet({
  required int number,
  required bool revised,
  required bool text,
  bool roof = false,
}) {
  final out = StringBuffer();
  void op(String s) => out.writeln(s);
  void width(double w) => op('${_n(w)} w');
  void line(double x1, double y1, double x2, double y2) =>
      op('${_n(x1)} ${_n(y1)} m ${_n(x2)} ${_n(y2)} l S');
  void box(double x, double y, double w, double h) =>
      op('${_n(x)} ${_n(y)} ${_n(w)} ${_n(h)} re S');
  void circle(double x, double y, double r) {
    final k = r * 0.5523;
    op('${_n(x + r)} ${_n(y)} m '
        '${_n(x + r)} ${_n(y + k)} ${_n(x + k)} ${_n(y + r)} ${_n(x)} ${_n(y + r)} c '
        '${_n(x - k)} ${_n(y + r)} ${_n(x - r)} ${_n(y + k)} ${_n(x - r)} ${_n(y)} c '
        '${_n(x - r)} ${_n(y - k)} ${_n(x - k)} ${_n(y - r)} ${_n(x)} ${_n(y - r)} c '
        '${_n(x + k)} ${_n(y - r)} ${_n(x + r)} ${_n(y - k)} ${_n(x + r)} ${_n(y)} c S');
  }

  void label(double x, double y, String s, [double size = 7]) {
    if (!text) return;
    op('BT /F1 ${_n(size)} Tf ${_n(x)} ${_n(y)} Td ($s) Tj ET');
  }

  /// A wall: two faces and a hatch between them.
  void wall(double x1, double y1, double x2, double y2, [double t = 6]) {
    final along = x2 - x1 != 0;
    width(0.9);
    if (along) {
      box(x1, y1 - t / 2, x2 - x1, t);
      width(0.25);
      for (var x = x1 + 4; x < x2; x += 5) {
        line(x - 3, y1 - t / 2, x, y1 + t / 2);
      }
    } else {
      box(x1 - t / 2, y1, t, y2 - y1);
      width(0.25);
      for (var y = y1 + 4; y < y2; y += 5) {
        line(x1 - t / 2, y - 3, x1 + t / 2, y);
      }
    }
  }

  void door(double x, double y, double r) {
    width(0.35);
    line(x, y, x, y + r);
    final k = r * 0.5523;
    op('${_n(x)} ${_n(y + r)} m ${_n(x + k)} ${_n(y + r)} '
        '${_n(x + r)} ${_n(y + k)} ${_n(x + r)} ${_n(y)} c S');
  }

  // border with zone marks
  width(1.4);
  box(28, 28, 1135, 786);
  width(0.35);
  box(36, 36, 1119, 770);
  for (var i = 1; i < 8; i++) {
    final x = 28 + 1135 * i / 8;
    line(x, 28, x, 36);
    line(x, 806, x, 814);
    label(x - 74, 807.5, '$i', 5);
  }
  for (var i = 1; i < 6; i++) {
    final y = 28 + 786 * i / 6;
    line(28, y, 36, y);
    line(1155, y, 1163, y);
  }

  // building grid
  const gx = [110.0, 230.0, 350.0, 470.0, 590.0, 710.0, 830.0];
  const gy = [230.0, 340.0, 450.0, 560.0, 670.0];
  width(0.2);
  op('[12 3 2 3] 0 d');
  for (final x in gx) {
    line(x, 195, x, 715);
  }
  for (final y in gy) {
    line(75, y, 865, y);
  }
  op('[] 0 d');
  width(0.5);
  for (var i = 0; i < gx.length; i++) {
    circle(gx[i], 726, 10);
    label(gx[i] - 2.3, 723, '${i + 1}', 8);
  }
  for (var i = 0; i < gy.length; i++) {
    circle(64, gy[i], 10);
    label(61, gy[i] - 3, String.fromCharCode(65 + i), 8);
  }

  if (roof) {
    width(0.7);
    box(110, 230, 720, 440);
    for (var i = 0; i < 36; i++) {
      line(110 + i * 20, 230, 110 + i * 20, 670);
    }
    line(110, 450, 830, 450);
    label(400, 690, 'ROOF PLAN', 12);
    label(420, 460, 'RIDGE', 9);
  } else {
    // outside walls
    wall(110, 230, 830, 230, 9);
    wall(110, 670, 830, 670, 9);
    wall(110, 230, 110, 670, 9);
    wall(830, 230, 830, 670, 9);
    // rooms
    wall(110, 450, 470, 450);
    wall(350, 450, 350, 670);
    // the wall revision B moves
    final moved = revised ? 548.0 : 590.0;
    wall(moved, 450, moved, 670);
    wall(470, 230, 470, 450);
    wall(590, 450, 830, 450);
    door(150, 450, 26);
    door(375, 450, 26);
    door(620, 450, 26);
    door(200, 230, 30);
    label(180, 560, 'WAITING ROOM', 9);
    label(180, 549, '$number.01   42.6 m2', 6);
    label(420, 610, 'TICKET OFFICE', 9);
    label(420, 599, '$number.02', 6);
    label(690, 560, 'STAFF ROOM', 9);
    label(690, 549, '$number.03   26.4 m2', 6);
    label(240, 330, 'CONCOURSE', 9);
    label(240, 319, '$number.04   78.8 m2', 6);
    if (!revised) {
      // the store room it takes out
      wall(710, 230, 710, 340);
      wall(710, 340, 830, 340);
      door(740, 340, 22);
      label(752, 290, 'STORE', 8);
    }
    if (revised) {
      // the lift it adds
      width(0.9);
      box(500, 260, 56, 56);
      width(0.35);
      line(500, 260, 556, 316);
      line(500, 316, 556, 260);
      box(494, 254, 68, 68);
      label(516, 326, 'LIFT', 8);
    }
    // stairs
    width(0.35);
    box(610, 480, 60, 150);
    for (var y = 490.0; y < 630; y += 10) {
      line(610, y, 670, y);
    }
    line(640, 485, 640, 622);
    label(674, 486, 'UP', 6);
    // seats, a repeated symbol
    for (var i = 0; i < 9; i++) {
      box(130 + i * 22, 640, 14, 14);
      box(130 + i * 22, 640, 14, 4);
    }
    // platform edge
    width(0.6);
    line(75, 175, 865, 175);
    width(0.25);
    for (var x = 75.0; x < 865; x += 6) {
      line(x, 169, x + 4, 175);
    }
    label(420, 158, 'PLATFORM 1', 9);
    label(360, 750, 'GROUND FLOOR PLAN   LEVEL $number', 12);
  }

  // dimensions
  width(0.25);
  line(110, 700, 830, 700);
  for (var i = 0; i < gx.length; i++) {
    line(gx[i] - 3, 697, gx[i] + 3, 703);
    if (i > 0) label((gx[i - 1] + gx[i]) / 2 - 8, 702.5, '6000', 6);
  }

  // notes
  width(0.5);
  box(890, 230, 245, 560);
  label(900, 772, 'NOTES', 10);
  final notes = [
    '1. All dimensions are in millimetres.',
    '2. Do not scale from this drawing.',
    revised
        ? '3. Internal walls 90 mm steel stud, 60 minute fire rating.'
        : '3. Internal walls 90 mm timber stud.',
    '4. Refer to the structural drawings for footings.',
    '5. Floor levels are to Australian Height Datum.',
    '6. Confirm service locations before starting work.',
  ];
  for (var i = 0; i < notes.length; i++) {
    label(900, 752 - i * 14, notes[i], 7);
  }
  // legend swatches
  for (var i = 0; i < 5; i++) {
    final y = 610.0 - i * 26;
    width(0.5);
    box(900, y, 36, 16);
    width(0.2);
    for (var x = 0; x < 36; x += 3 + i) {
      line(900.0 + x, y, math.min(936, 908.0 + x), y + 16);
    }
    label(944, y + 5,
        const ['Brickwork', 'Concrete', 'Insulation', 'Paving', 'Glazing'][i]);
  }

  // title block
  width(0.9);
  box(890, 46, 245, 174);
  width(0.35);
  for (final y in const [82.0, 112.0, 142.0, 156.0, 170.0]) {
    line(890, y, 1135, y);
  }
  line(925, 142, 925, 220);
  line(1070, 46, 1070, 112);
  label(896, 175, 'REV', 6);
  label(930, 175, 'DESCRIPTION', 6);
  label(896, 160, 'A', 7);
  label(930, 160, 'First issue', 7);
  if (revised) {
    label(896, 146, 'B', 7);
    label(930, 146, 'Store removed, lift added, wall moved', 7);
  }
  label(896, 122, 'EXAMPLE STATION BUILDING', 11);
  label(896, 92, 'FLOOR PLANS', 9);
  label(896, 62, 'DRG-10${number.toString().padLeft(2, '0')}', 12);
  label(1080, 92, 'SCALE 1:100', 7);
  label(1080, 58, 'REV ${revised ? 'B' : 'A'}', 14);
  return out.toString();
}
