import 'dart:math' as math;
import 'dart:typed_data';

/// A synthetic four-sheet drawing set with a review's worth of markups, for
/// everything that lists, filters or exports markups.
///
/// The sheets are A3 landscape at 1:100, labelled `A-101` to `A-104`. The
/// last has no markups. Between them they carry every shape a markups list
/// has to read:
///
/// * clouds, callouts, text boxes, notes, highlights, stamps, ink and lines;
/// * length, area and count measurements, and one with a written value;
/// * five authors, one with an accent and one writing right to left, and
///   markups with no author, date or colour at all;
/// * review states, replies, a group, a locked markup, a multi-line comment
///   (`\r` breaks, commas, quotes) and one that starts like a formula;
/// * a link and a pop-up, which are not markups.
///
/// Everything is made up. The bytes are the same on every run.
Uint8List buildMarkedUpDrawing() {
  final pdf = _Builder();
  final sheets = [
    _plan('A-101', 'GROUND FLOOR PLAN', 0),
    _plan('A-102', 'LEVEL 1 PLAN', 1),
    _plan('A-103', 'LEVEL 2 PLAN', 2),
    _plan('A-104', 'ROOF PLAN', 3),
  ];
  for (final sheet in sheets) {
    pdf.page(1190, 842, sheet);
  }
  _reviewSheet1(pdf);
  _reviewSheet2(pdf);
  _reviewSheet3(pdf);
  return pdf.build(labelPrefix: 'A-', labelStart: 101);
}

/// [count] markups spread over [pages] blank sheets, for measuring lists of
/// thousands. Types, authors, colours, dates and states cycle, a fifth carry
/// a review state and a fifth a reply.
Uint8List buildManyMarkupsPdf(int count, {int pages = 100}) {
  final pdf = _Builder();
  for (var i = 0; i < pages; i++) {
    pdf.page(1190, 842, '');
  }
  const authors = ['Priya Nair', 'Tom Okafor', 'Zoë Müller', 'Site team'];
  const colors = [0xD32F2F, 0x1565C0, 0x2E7D32, 0xF9A825, 0x6A1B9A];
  for (var i = 0; i < count; i++) {
    final page = i % pages;
    final n = i ~/ pages;
    final x = 40.0 + (n % 16) * 68, y = 60.0 + (n ~/ 16) * 44 % 720;
    final box = _Box(x, y, x + 54, y + 30);
    final parent = pdf.annotation(page,
        subtype: switch (i % 4) { 0 => 'Square', 1 => 'Polygon', _ => 'Line' },
        box: box,
        color: colors[i % 5],
        author: authors[i % 4],
        subject: i.isEven ? 'Coordination' : 'Site query',
        contents: 'Item $i: check clearance to grid ${i % 12}',
        created: _date(i % 90),
        extra: switch (i % 4) {
          1 => '/BE << /S /C /I 1 >> /Vertices ${box.corners}',
          2 => '/L ${box.diagonal} /Measure $_measure',
          3 => '/L ${box.diagonal}',
          _ => '',
        },
        draw: 'S');
    if (i % 5 == 0) {
      pdf.state(page, parent, i % 10 == 0 ? 'Accepted' : 'Completed',
          author: 'Tom Okafor', at: _date(i % 90 + 1));
    } else if (i % 5 == 1) {
      pdf.reply(page, parent, 'Noted, will update.',
          author: 'Site team', at: _date(i % 90 + 1));
    }
  }
  return pdf.build();
}

const _red = 0xD32F2F;
const _blue = 0x1565C0;
const _green = 0x2E7D32;
const _amber = 0xF9A825;
const _purple = 0x6A1B9A;

void _reviewSheet1(_Builder pdf) {
  const page = 0;
  final cloud = pdf.cloud(page, const _Box(196, 540, 330, 672),
      color: _red,
      author: 'Priya Nair',
      subject: 'Coordination',
      contents: 'Door D04 clashes with the riser.\r'
          'Options:\r'
          '1. Swing it the other way\r'
          '2. Move the riser 300 mm, "if" services agree',
      created: _date(0));
  pdf
    ..reply(page, cloud, 'Swing it. Services will not move.',
        author: 'Tom Okafor', at: _date(1))
    ..reply(page, cloud, 'Agreed, updating in the next issue.',
        author: 'Priya Nair', at: _date(2))
    ..state(page, cloud, 'Accepted', author: 'Tom Okafor', at: _date(2));

  final callout = pdf.textBox(page, const _Box(540, 716, 744, 760),
      text: ['Confirm slab set-down', 'at the shower, 40 mm?'],
      color: _blue,
      author: 'Tom Okafor',
      subject: 'RFI 014',
      created: _date(3),
      leader: const [560, 640, 600, 700, 620, 716]);
  pdf.state(page, callout, 'Completed', author: 'Priya Nair', at: _date(6));

  pdf
    ..measureLine(page, 150, 156, 900, 156,
        color: _purple, author: 'Site team', created: _date(4))
    ..measureLine(page, 126, 180, 126, 700,
        color: _purple, author: 'Site team', created: _date(4))
    ..measureArea(page, const _Box(420, 440, 640, 700),
        color: _green,
        author: 'Site team',
        subject: 'Floor finish',
        created: _date(4))
    ..highlight(page, const _Box(690, 566, 812, 584),
        author: 'Zoë Müller',
        contents: 'Room name differs from the schedule',
        created: _date(5))
    ..stamp(page, const _Box(956, 706, 1146, 746), 'FOR REVIEW',
        author: 'Zoë Müller', created: _date(0));
  for (var i = 0; i < 4; i++) {
    pdf.count(page, 466.0 + i * 44, 330,
        author: 'Site team', created: _date(4));
  }
  pdf.annotation(page,
      subtype: 'Link',
      box: const _Box(980, 60, 1120, 76),
      extra: '/A << /S /URI /URI (https://example.com/) >>');
}

void _reviewSheet2(_Builder pdf) {
  const page = 1;
  final beam = pdf.cloud(page, const _Box(400, 392, 664, 486),
      color: _red,
      author: 'Zoë Müller',
      subject: 'Structure',
      contents: 'Beam B12 is missing here.',
      created: _date(7));
  pdf.state(page, beam, 'Rejected', author: 'Tom Okafor', at: _date(9));
  final box = pdf.square(page, const _Box(700, 210, 880, 330),
      color: _amber,
      author: 'Tom Okafor',
      subject: 'Services',
      contents: 'Keep this zone clear for the duct drop.',
      created: _date(8));
  // a grouped pair: the arrow points at the box and moves with it
  pdf
    ..arrow(page, 620, 180, 698, 240,
        color: _amber, author: 'Tom Okafor', created: _date(8), group: box)
    ..note(page, 250, 640,
        color: _amber,
        author: 'שירה כהן',
        contents: 'נא לאשר את רוחב הדלת',
        created: _date(8))
    ..arrow(page, 330, 250, 250, 210,
        color: _red,
        author: 'Priya Nair',
        contents: '=HYPERLINK("https://example.com","click me")',
        created: _date(10))
    ..measureLine(page, 420, 520, 640, 520,
        color: _purple, author: 'Site team', created: _date(9), written: 'TYP.')
    ..measureArea(page, const _Box(150, 180, 400, 420),
        color: _green,
        author: 'Site team',
        subject: 'Floor finish',
        created: _date(9))
    ..stamp(page, const _Box(956, 706, 1146, 746), 'APPROVED',
        author: 'Tom Okafor', created: _date(12), locked: true);
}

void _reviewSheet3(_Builder pdf) {
  const page = 2;
  final stair = pdf.cloud(page, const _Box(668, 440, 900, 700),
      color: _blue,
      author: 'Priya Nair',
      subject: 'Coordination',
      contents: 'Stair needs a second handrail.',
      created: _date(11));
  pdf
    ..state(page, stair, 'Cancelled', author: 'Priya Nair', at: _date(12))
    ..textBox(page, const _Box(170, 200, 372, 232),
        text: ['Hold until Rev C'],
        color: _red,
        author: 'Tom Okafor',
        created: _date(12))
    ..ink(page, color: _red, contents: 'Not to scale')
    ..note(page, 520, 300,
        color: _green,
        author: 'Zoë Müller',
        contents: 'Check with the façade contractor',
        created: _date(13))
    ..measureLine(page, 420, 380, 660, 380,
        color: _purple, author: 'Site team', created: _date(13));
}

DateTime _date(int day) =>
    DateTime.utc(2026, 11, 3 + day, 1 + day * 5 % 8, day * 17 % 60);

/// 1:100 at 72 points to the inch: a point is 35.28 mm on site.
const _metresPerPoint = 0.0352778;
const _measure = '<< /Type /Measure /Subtype /RL /R (1:100) '
    '/X [<< /Type /NumberFormat /U (m) /C $_metresPerPoint /D 100 >>] '
    '/D [<< /Type /NumberFormat /U (m) /C 1 /D 100 >>] '
    '/A [<< /Type /NumberFormat /U <FEFF006D00B2> /C 1 /D 100 >>] >>';

class _Box {
  const _Box(this.left, this.bottom, this.right, this.top);
  final double left, bottom, right, top;

  String get rect => '[$left $bottom $right $top]';
  String get corners => '[$left $bottom $right $bottom $right $top $left $top]';
  String get diagonal => '[$left $bottom $right $top]';
  _Box grow(double by) => _Box(left - by, bottom - by, right + by, top + by);
}

/// Numbers the objects and works out the offsets.
class _Builder {
  final List<String> _objects = ['', '', _font, _boldFont];
  final List<(int width, int height, int contents)> _pages = [];
  final Map<int, List<int>> _annots = {};

  static const _font = '<< /Type /Font /Subtype /Type1 '
      '/BaseFont /Helvetica /Encoding /WinAnsiEncoding >>';
  static const _boldFont = '<< /Type /Font /Subtype /Type1 '
      '/BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>';
  static const _fonts = '/Resources << /Font << /F1 3 0 R /F2 4 0 R >> >>';

  int _add(String body) {
    _objects.add(body);
    return _objects.length;
  }

  int _stream(String dict, String content) =>
      _add('<< $dict /Length ${content.length} >>\n'
          'stream\n$content\nendstream');

  void page(int width, int height, String content) =>
      _pages.add((width, height, _stream('', content)));

  /// Adds an annotation. [draw] is its appearance in page space; colour and
  /// a 1.5 point line are set up for it. Null leaves it with none.
  int annotation(
    int page, {
    required String subtype,
    required _Box box,
    int? color,
    String? author,
    String? subject,
    String? contents,
    DateTime? created,
    String extra = '',
    String? draw,
    int flags = 4,
    int? group,
  }) {
    var entries = '/Type /Annot /Subtype /$subtype /Rect ${box.rect} '
        '/F $flags /NM (m${_objects.length + 1}) ';
    if (color != null) entries += '/C [${_rgb(color)}] ';
    if (author != null) entries += '/T ${_text(author)} ';
    if (subject != null) entries += '/Subj ${_text(subject)} ';
    if (contents != null) entries += '/Contents ${_text(contents)} ';
    if (created != null) {
      final date = _pdfDate(created);
      entries += '/CreationDate ($date) /M ($date) ';
    }
    if (group != null) entries += '/IRT $group 0 R /RT /Group ';
    if (draw != null) {
      final paint = color == null ? '' : '${_rgb(color)} RG ';
      final path = draw == 'S'
          ? '${box.left} ${box.bottom} ${box.right - box.left} '
              '${box.top - box.bottom} re S'
          : draw;
      final form = _stream(
          '/Type /XObject /Subtype /Form /BBox ${box.rect} $_fonts',
          '${paint}1.5 w $path');
      entries += '/AP << /N $form 0 R >> ';
    }
    final number = _add('<< $entries$extra >>');
    (_annots[page] ??= []).add(number);
    return number;
  }

  void reply(int page, int parent, String text,
          {required String author, required DateTime at}) =>
      annotation(page,
          subtype: 'Text',
          box: const _Box(0, 0, 20, 20),
          author: author,
          contents: text,
          created: at,
          extra: '/IRT $parent 0 R /RT /R');

  void state(int page, int parent, String state,
          {required String author, required DateTime at}) =>
      annotation(page,
          subtype: 'Text',
          box: const _Box(0, 0, 20, 20),
          author: author,
          contents: '',
          created: at,
          extra: '/IRT $parent 0 R /RT /R '
              '/State ($state) /StateModel (Review)');

  int cloud(int page, _Box box,
      {required int color,
      required String author,
      required String subject,
      required String contents,
      required DateTime created}) {
    final path = StringBuffer('${box.left} ${box.bottom} m ');
    void edge(double x1, double y1, double x2, double y2) {
      final length = math.sqrt(math.pow(x2 - x1, 2) + math.pow(y2 - y1, 2));
      final puffs = (length / 15).round();
      final dx = (x2 - x1) / puffs, dy = (y2 - y1) / puffs;
      // the outside of a counter-clockwise ring is to its right
      final ox = dy * 0.75, oy = -dx * 0.75;
      for (var i = 0; i < puffs; i++) {
        final x = x1 + dx * i, y = y1 + dy * i;
        path.write('${_n(x + ox)} ${_n(y + oy)} '
            '${_n(x + dx + ox)} ${_n(y + dy + oy)} '
            '${_n(x + dx)} ${_n(y + dy)} c ');
      }
    }

    edge(box.left, box.bottom, box.right, box.bottom);
    edge(box.right, box.bottom, box.right, box.top);
    edge(box.right, box.top, box.left, box.top);
    edge(box.left, box.top, box.left, box.bottom);
    final cloud = annotation(page,
        subtype: 'Polygon',
        box: box.grow(12),
        color: color,
        author: author,
        subject: subject,
        contents: contents,
        created: created,
        extra: '/BE << /S /C /I 1 >> /Vertices ${box.corners}',
        draw: '${path}h S');
    // its pop-up window, which is not a markup of its own
    annotation(page,
        subtype: 'Popup',
        box: const _Box(1000, 600, 1180, 700),
        extra: '/Parent $cloud 0 R');
    return cloud;
  }

  int square(int page, _Box box,
          {required int color,
          required String author,
          required String subject,
          required String contents,
          required DateTime created}) =>
      annotation(page,
          subtype: 'Square',
          box: box,
          color: color,
          author: author,
          subject: subject,
          contents: contents,
          created: created,
          draw: '${box.left + 1} ${box.bottom + 1} '
              '${box.right - box.left - 2} ${box.top - box.bottom - 2} re S');

  int textBox(int page, _Box box,
      {required List<String> text,
      required int color,
      required String author,
      required DateTime created,
      String? subject,
      List<double>? leader}) {
    final draw = StringBuffer()
      ..write('1 1 1 rg ${box.left + 1} ${box.bottom + 1} '
          '${box.right - box.left - 2} ${box.top - box.bottom - 2} re B '
          '${_rgb(color)} rg ');
    for (final (i, line) in text.indexed) {
      draw.write('BT /F1 14 Tf ${box.left + 10} ${box.top - 19 - i * 18} Td '
          '($line) Tj ET ');
    }
    var bounds = box;
    if (leader != null) {
      final [x1, y1, x2, y2, x3, y3] = leader;
      draw.write('$x1 $y1 m $x2 $y2 l $x3 $y3 l S '
          '$x1 $y1 m ${x1 + 3} ${y1 + 11} l ${x1 + 11} ${y1 + 5} l h f ');
      bounds = _Box(math.min(box.left, x1), math.min(box.bottom, y1 - 1),
          box.right, box.top);
    }
    return annotation(page,
        subtype: 'FreeText',
        box: bounds,
        author: author,
        subject: subject,
        contents: text.join('\r'),
        created: created,
        extra: '/DA (/Helv 14 Tf ${_rgb(color)} rg ${_rgb(color)} RG) '
            '${leader == null ? '' : '/IT /FreeTextCallout '
                '/CL [${leader.join(' ')}] '}',
        draw: '${_rgb(color)} RG $draw');
  }

  void measureLine(int page, double x1, double y1, double x2, double y2,
      {required int color,
      required String author,
      required DateTime created,
      String? written}) {
    final horizontal = y1 == y2;
    final length = (horizontal ? x2 - x1 : y2 - y1) * _metresPerPoint;
    final caption = written ?? '${length.toStringAsFixed(2)} m';
    final mx = (x1 + x2) / 2, my = (y1 + y2) / 2;
    final matrix = horizontal
        ? '1 0 0 1 ${mx - 20} ${my + 4}'
        : '0 1 -1 0 ${mx - 4} ${my - 20}';
    final tick = horizontal
        ? '$x1 ${y1 - 5} m $x1 ${y1 + 5} l $x2 ${y1 - 5} m $x2 ${y1 + 5} l'
        : '${x1 - 5} $y1 m ${x1 + 5} $y1 l ${x1 - 5} $y2 m ${x1 + 5} $y2 l';
    annotation(page,
        subtype: 'Line',
        box: _Box(x1 - 18, y1 - 8, x2 + 8, y2 + 18),
        color: color,
        author: author,
        contents: caption,
        created: created,
        extra: '/L [$x1 $y1 $x2 $y2] /Measure $_measure '
            '${written == null ? '' : '/Takeoff << /K /distance '
                '/Value ${_text(written)} >>'}',
        draw: '$x1 $y1 m $x2 $y2 l $tick S ${_rgb(color)} rg '
            'BT /F2 11 Tf $matrix Tm ($caption) Tj ET');
  }

  void measureArea(int page, _Box box,
      {required int color,
      required String author,
      required String subject,
      required DateTime created}) {
    final area = (box.right - box.left) *
        (box.top - box.bottom) *
        _metresPerPoint *
        _metresPerPoint;
    final caption = '${area.toStringAsFixed(2)} m²';
    annotation(page,
        subtype: 'Polygon',
        box: box,
        color: color,
        author: author,
        subject: subject,
        contents: caption,
        created: created,
        extra: '/Vertices ${box.corners} /Measure $_measure',
        draw: '${_rgb(color)} RG '
            '${box.left + 1} ${box.bottom + 1} '
            '${box.right - box.left - 2} ${box.top - box.bottom - 2} re S '
            '${_rgb(color)} rg BT /F2 13 Tf '
            '${(box.left + box.right) / 2 - 24} ${box.bottom + 12} Td '
            '(${caption.replaceAll('²', '\\262')}) Tj ET');
  }

  void count(int page, double x, double y,
          {required String author, required DateTime created}) =>
      annotation(page,
          subtype: 'Stamp',
          box: _Box(x, y, x + 18, y + 18),
          color: _green,
          author: author,
          subject: 'Downlight',
          created: created,
          extra: '/Name /Check',
          draw: '3 w ${x + 3} ${y + 9} m ${x + 7} ${y + 4} l '
              '${x + 15} ${y + 15} l S');

  void highlight(int page, _Box box,
          {required String author,
          required String contents,
          required DateTime created}) =>
      annotation(page,
          subtype: 'Highlight',
          box: box,
          color: 0xFFD100,
          author: author,
          contents: contents,
          created: created,
          extra: '/QuadPoints [${box.left} ${box.top} ${box.right} ${box.top} '
              '${box.left} ${box.bottom} ${box.right} ${box.bottom}]',
          draw: '1 0.82 0 rg ${box.left} ${box.bottom} '
              '${box.right - box.left} 4 re f');

  void stamp(int page, _Box box, String caption,
          {required String author,
          required DateTime created,
          bool locked = false}) =>
      annotation(page,
          subtype: 'Stamp',
          box: box,
          author: author,
          contents: caption,
          created: created,
          flags: locked ? 4 | 128 | 512 : 4,
          draw: '0.75 0.19 0.19 RG 0.75 0.19 0.19 rg 2 w '
              '${box.left + 2} ${box.bottom + 2} '
              '${box.right - box.left - 4} ${box.top - box.bottom - 4} re S '
              'BT /F2 20 Tf ${box.left + 22} ${box.bottom + 13} Td '
              '($caption) Tj ET');

  void note(int page, double x, double y,
          {required int color,
          required String author,
          required String contents,
          required DateTime created}) =>
      annotation(page,
          subtype: 'Text',
          box: _Box(x, y, x + 22, y + 22),
          color: color,
          author: author,
          contents: contents,
          created: created,
          extra: '/Name /Comment',
          draw: '${_rgb(color)} rg 0.2 0.2 0.2 RG 1 w '
              '${x + 1} ${y + 1} 20 20 re B '
              '${x + 5} ${y + 14} m ${x + 17} ${y + 14} l '
              '${x + 5} ${y + 9} m ${x + 17} ${y + 9} l S');

  void arrow(int page, double x1, double y1, double x2, double y2,
      {required int color,
      required String author,
      required DateTime created,
      String? contents,
      int? group}) {
    final length = math.sqrt(math.pow(x2 - x1, 2) + math.pow(y2 - y1, 2));
    final ux = (x2 - x1) / length, uy = (y2 - y1) / length;
    final bx = x2 - ux * 13, by = y2 - uy * 13;
    annotation(page,
        subtype: 'Line',
        box: _Box(math.min(x1, x2), math.min(y1, y2), math.max(x1, x2),
                math.max(y1, y2))
            .grow(6),
        color: color,
        author: author,
        contents: contents,
        created: created,
        group: group,
        extra: '/L [$x1 $y1 $x2 $y2] /LE [/None /ClosedArrow]',
        draw: '2 w $x1 $y1 m ${_n(bx)} ${_n(by)} l S ${_rgb(color)} rg '
            '$x2 $y2 m ${_n(bx - uy * 5)} ${_n(by + ux * 5)} l '
            '${_n(bx + uy * 5)} ${_n(by - ux * 5)} l h f');
  }

  /// A hand-drawn loop with no author and no dates.
  void ink(int page, {required int color, required String contents}) {
    final points = [
      for (var i = 0; i <= 40; i++)
        (
          500 + 70 * math.cos(i / 40 * 2 * math.pi) + i % 3,
          240 + 26 * math.sin(i / 40 * 2 * math.pi) + i % 2,
        ),
    ];
    final path = [
      for (final (i, (x, y)) in points.indexed)
        '${_n(x)} ${_n(y)} ${i == 0 ? 'm' : 'l'}',
    ].join(' ');
    annotation(page,
        subtype: 'Ink',
        box: const _Box(424, 208, 580, 274),
        color: color,
        contents: contents,
        extra: '/InkList [[${[
          for (final (x, y) in points) '${_n(x)} ${_n(y)}'
        ].join(' ')}]]',
        draw: '2 w $path S');
  }

  Uint8List build({String? labelPrefix, int labelStart = 1}) {
    final kids = <int>[];
    for (final (i, (width, height, contents)) in _pages.indexed) {
      final annots = _annots[i];
      kids.add(_add('<< /Type /Page /Parent 2 0 R '
          '/MediaBox [0 0 $width $height] $_fonts /Contents $contents 0 R '
          '${annots == null ? '' : '/Annots [${[
              for (final a in annots) '$a 0 R'
            ].join(' ')}]'} >>'));
    }
    _objects[0] = '<< /Type /Catalog /Pages 2 0 R '
        '${labelPrefix == null ? '' : '/PageLabels << /Nums [0 << /S /D '
            '/P ($labelPrefix) /St $labelStart >>] >> '}>>';
    _objects[1] = '<< /Type /Pages /Count ${kids.length} '
        '/Kids [${[for (final k in kids) '$k 0 R'].join(' ')}] >>';
    final out = StringBuffer('%PDF-1.7\n');
    final offsets = <int>[];
    for (final (i, body) in _objects.indexed) {
      offsets.add(out.length);
      out.write('${i + 1} 0 obj\n$body\nendobj\n');
    }
    final xref = out.length;
    out.write('xref\n0 ${_objects.length + 1}\n0000000000 65535 f \n');
    for (final offset in offsets) {
      out.write('${offset.toString().padLeft(10, '0')} 00000 n \n');
    }
    out.write('trailer\n<< /Size ${_objects.length + 1} /Root 1 0 R >>\n'
        'startxref\n$xref\n%%EOF\n');
    return Uint8List.fromList(out.toString().codeUnits);
  }
}

String _n(double v) => v.toStringAsFixed(1);

String _rgb(int color) => [
      for (final shift in [16, 8, 0])
        ((color >> shift & 0xFF) / 255).toStringAsFixed(3),
    ].join(' ');

/// A PDF text string as UTF-16 hex, so any script survives.
String _text(String value) =>
    '<FEFF${value.codeUnits.map((u) => u.toRadixString(16).padLeft(4, '0')).join()}>';

String _pdfDate(DateTime t) {
  String two(int v) => v.toString().padLeft(2, '0');
  return 'D:${t.year}${two(t.month)}${two(t.day)}'
      '${two(t.hour)}${two(t.minute)}${two(t.second)}Z';
}

/// A floor plan: walls, doors, columns on a grid, room names, dimensions
/// and a title block. [variant] moves the inner walls.
String _plan(String number, String title, int variant) {
  final out = StringBuffer('0.15 G 0.15 g ');
  void rect(double x, double y, double w, double h, {double width = 1}) =>
      out.write('$width w $x $y $w $h re S ');
  void line(double x1, double y1, double x2, double y2, {double width = 1}) =>
      out.write('$width w $x1 $y1 m $x2 $y2 l S ');
  void text(double x, double y, double size, String s, {bool bold = false}) =>
      out.write('BT /${bold ? 'F2' : 'F1'} $size Tf $x $y Td ($s) Tj ET ');

  rect(24, 24, 1142, 794, width: 2);
  // the shell, drawn as a double line
  rect(150, 180, 750, 520, width: 3);
  rect(158, 188, 734, 504);
  // grid lines with bubbles
  out.write('0.6 G [12 4 2 4] 0 d ');
  for (var i = 0; i < 6; i++) {
    line(150.0 + i * 150, 120, 150.0 + i * 150, 740, width: 0.5);
  }
  for (var i = 0; i < 4; i++) {
    line(90, 180.0 + i * 173.3, 940, 180.0 + i * 173.3, width: 0.5);
  }
  out.write('[] 0 d 0.15 G ');
  for (var i = 0; i < 6; i++) {
    text(146.0 + i * 150, 104, 12, '${i + 1}', bold: true);
    for (var j = 0; j < 4; j++) {
      out.write('${144 + i * 150} ${(174 + j * 173.3).toStringAsFixed(1)} '
          '12 12 re f ');
    }
  }
  for (var j = 0; j < 4; j++) {
    text(70, 176.0 + j * 173.3, 12, 'ABCD'[j], bold: true);
  }
  // inner walls
  final wall = 400.0 + variant * 10;
  line(wall, 180, wall, 700, width: 4);
  line(660, 180, 660, 700, width: 4);
  line(150, 430, wall, 430, width: 4);
  line(660, 430, 900, 430, width: 4);
  line(wall, 360, 660, 360, width: 4);
  // doors: a leaf and its swing
  for (final (x, y) in [(300.0, 430.0), (520.0, 360.0), (760.0, 430.0)]) {
    out.write('1 G 6 w $x $y m ${x + 40} $y l S 0.15 G ');
    line(x, y, x, y + 40);
    out.write('$x ${y + 40} m ${x + 22} ${y + 40} ${x + 40} ${y + 22} '
        '${x + 40} $y c S ');
  }
  for (final (x, y, name) in [
    (230.0, 570.0, 'MEETING 1'),
    (230.0, 300.0, 'STORE'),
    (490.0, 600.0, 'OPEN OFFICE'),
    (500.0, 270.0, 'LOBBY'),
    (694.0, 570.0, 'PLANT ROOM'),
    (730.0, 270.0, 'KITCHEN'),
  ]) {
    text(x, y, 16, name, bold: true);
    text(x, y - 16, 10, 'FFL +0.${variant}00');
  }
  // stair
  for (var i = 0; i < 10; i++) {
    line(690.0 + i * 16, 600, 690.0 + i * 16, 680);
  }
  // title block
  rect(948, 40, 204, 240, width: 1.5);
  for (final y in [90.0, 140.0, 190.0, 240.0]) {
    line(948, y, 1152, y);
  }
  text(960, 254, 13, 'SAMPLE BUILDING', bold: true);
  text(960, 210, 11, title);
  text(960, 160, 11, 'SCALE 1:100 @ A3');
  text(960, 110, 11, 'REV B   FOR REVIEW');
  text(960, 56, 22, number, bold: true);
  return out.toString();
}
