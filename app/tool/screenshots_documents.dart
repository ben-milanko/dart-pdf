// The documents the store screenshots show: a lease, a condition report to
// merge with it, a tax form, a bank statement and a set of test results. They
// are ordinary paperwork a reader will recognise, but every person, business,
// address and number in them is made up. Building them in code also means the
// scenes know exactly where the signature line, the fields and the account
// numbers are.
//
// Coordinates are PDF points on a 612 x 792 page, origin bottom-left.

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdf_document/pdf_document.dart';

/// Where the scenes sign, redact and mark up.
abstract final class ShotLayout {
  /// The tenant's signature line on page 1 of the lease.
  static const leaseSignature = (x: 172.0, y: 134.0);
  static const leaseDate = PdfRect(330, 110, 540, 136);

  /// What gets redacted on the bank statement: the address, the account
  /// number, and two transactions someone else has no need to see.
  static const statementRedactions = [
    PdfRect(70, 606, 252, 623),
    PdfRect(70, 586, 208, 603),
    PdfRect(436, 606, 542, 623),
    PdfRect(136, 401, 330, 418),
    PdfRect(136, 317, 330, 334),
  ];
}

const _ink = '0.13 0.14 0.17';
const _soft = '0.42 0.45 0.5';
const _rule = '0.82 0.84 0.87';

String _n(num v) =>
    v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(2);

/// One page's drawing operators.
class _Page {
  final _ops = StringBuffer();

  void text(num x, num y, num size, String s,
      {bool bold = false, String color = _ink}) {
    final escaped =
        s.replaceAll(r'\', r'\\').replaceAll('(', r'\(').replaceAll(')', r'\)');
    _ops.write('q $color rg BT /${bold ? 'F2' : 'F1'} ${_n(size)} Tf '
        '${_n(x)} ${_n(y)} Td ($escaped) Tj ET Q\n');
  }

  void lines(num x, num y, num size, num leading, List<String> lines,
      {String color = _ink}) {
    for (var i = 0; i < lines.length; i++) {
      text(x, y - i * leading, size, lines[i], color: color);
    }
  }

  void fill(num x, num y, num w, num h, String color) =>
      _ops.write('q $color rg ${_n(x)} ${_n(y)} ${_n(w)} ${_n(h)} re f Q\n');

  void line(num x1, num y1, num x2, num y2,
          {String color = _rule, num width = 0.8}) =>
      _ops.write('q $color RG ${_n(width)} w '
          '${_n(x1)} ${_n(y1)} m ${_n(x2)} ${_n(y2)} l S Q\n');

  void raw(String ops) => _ops.write(ops);
}

/// A form field: a text box, or a check box when [check] is set.
class _Field {
  const _Field(this.name, this.rect, {this.check = false});
  final String name;
  final PdfRect rect;
  final bool check;
}

Uint8List _build(List<_Page> pages, {List<_Field> fields = const []}) {
  final objects = <String>[];
  int add(String body) {
    objects.add(body);
    return objects.length;
  }

  String stream(String dict, String content) =>
      '<< $dict /Length ${content.length} >>\nstream\n$content\nendstream';

  final f1 = add('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica '
      '/Encoding /WinAnsiEncoding >>');
  final f2 = add('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold '
      '/Encoding /WinAnsiEncoding >>');
  final zapf = add('<< /Type /Font /Subtype /Type1 /BaseFont /ZapfDingbats >>');
  final widgets = <int>[];
  for (final field in fields) {
    final r = field.rect;
    final w = _n(r.right - r.left), h = _n(r.top - r.bottom);
    final common = '/Type /Annot /Subtype /Widget /F 4 /T (${field.name}) '
        '/P @PG1@ 0 R '
        '/Rect [${_n(r.left)} ${_n(r.bottom)} ${_n(r.right)} ${_n(r.top)}]';
    const look = '/MK << /BC [0.62 0.7 0.82] /BG [0.94 0.96 1] >>';
    if (!field.check) {
      widgets.add(
          add('<< $common /FT /Tx /DA (/Helv 13 Tf 0.05 0.2 0.5 rg) $look >>'));
      continue;
    }
    final box = 'q 0.94 0.96 1 rg 0.62 0.7 0.82 RG 1 w '
        '0.5 0.5 ${_n(r.right - r.left - 1)} ${_n(r.top - r.bottom - 1)} re B Q';
    final form = '/Type /XObject /Subtype /Form /BBox [0 0 $w $h] '
        '/Resources << /Font << /ZaDb $zapf 0 R >> >>';
    final off = add(stream(form, box));
    final on = add(stream(form,
        '$box\nq 0.05 0.2 0.5 RG 2 w 1 J 1 j 4 8.5 m 7.2 5 l 13 12.5 l S Q'));
    widgets.add(add('<< $common /FT /Btn /V /Off /AS /Off '
        '/AP << /N << /Yes $on 0 R /Off $off 0 R >> >> '
        '/DA (/ZaDb 0 Tf 0.05 0.2 0.5 rg) '
        '/MK << /CA (4) /BC [0.62 0.7 0.82] /BG [0.94 0.96 1] >> >>'));
  }
  final annots = widgets.map((n) => '$n 0 R').join(' ');
  final numbers = <int>[];
  for (var i = 0; i < pages.length; i++) {
    final contents = add(stream('', pages[i]._ops.toString()));
    numbers.add(add('<< /Type /Page /Parent @PAGES@ 0 R '
        '/MediaBox [0 0 612 792] /Contents $contents 0 R '
        '/Resources << /Font << /F1 $f1 0 R /F2 $f2 0 R >> >> '
        '${i == 0 && widgets.isNotEmpty ? '/Annots [$annots]' : ''} >>'));
  }
  final tree = add('<< /Type /Pages /Count ${numbers.length} '
      '/Kids [${numbers.map((n) => '$n 0 R').join(' ')}] >>');
  final catalog = add('<< /Type /Catalog /Pages $tree 0 R '
      '${widgets.isEmpty ? '' : '/AcroForm << /Fields [$annots] '
          '/DA (/Helv 0 Tf 0 g) '
          '/DR << /Font << /Helv $f1 0 R /ZaDb $zapf 0 R >> >> >> '}>>');

  final out = StringBuffer('%PDF-1.7\n');
  final offsets = <int>[];
  for (var i = 0; i < objects.length; i++) {
    offsets.add(out.length);
    final body = objects[i]
        .replaceAll('@PAGES@', '$tree')
        .replaceAll('@PG1@', '${numbers.first}');
    out.write('${i + 1} 0 obj\n$body\nendobj\n');
  }
  final xref = out.length;
  out
    ..write('xref\n0 ${objects.length + 1}\n0000000000 65535 f \n')
    ..writeAll([
      for (final o in offsets) '${o.toString().padLeft(10, '0')} 00000 n \n'
    ])
    ..write('trailer\n<< /Size ${objects.length + 1} /Root $catalog 0 R >>\n')
    ..write('startxref\n$xref\n%%EOF\n');
  return latin1.encode(out.toString());
}

/// Two pages; the tenant signs at the foot of the first.
Uint8List buildLease() {
  const accent = '0.10 0.30 0.27';
  final first = _Page()
    ..fill(0, 780, 612, 12, accent)
    ..text(72, 722, 25, 'Residential lease', bold: true, color: accent)
    ..text(72, 699, 12.5, '14 Wattle Street, Unit 3, Harbour Bay',
        color: _soft);
  const terms = [
    ('Landlord', 'Rowan Fielding'),
    ('Tenant', 'Maya Chen'),
    ('Term', '12 months from 1 February 2027'),
    ('Rent', r'$1,850 a month, due on the 1st'),
    ('Deposit', r'$1,850, held until the lease ends'),
  ];
  for (var i = 0; i < terms.length; i++) {
    final y = 660.0 - i * 27;
    first
      ..text(72, y, 13, terms[i].$1, color: _soft)
      ..text(180, y, 13, terms[i].$2, bold: true)
      ..line(72, y - 9, 540, y - 9);
  }
  const clauses = [
    (
      '1. Use of the home',
      'The tenant will live in the home and keep it clean and in',
      'good order. No business may be run from the address.'
    ),
    (
      '2. Repairs',
      'The landlord will repair the building, plumbing and heating.',
      'The tenant will report any damage within three days.'
    ),
    (
      '3. Pets',
      'One cat or small dog is allowed. The tenant pays for any',
      'damage the animal causes.'
    ),
    (
      '4. Ending the lease',
      'Either side may end the lease after the first year with',
      '30 days written notice.'
    ),
  ];
  for (var i = 0; i < clauses.length; i++) {
    final y = 502.0 - i * 78;
    first
      ..text(72, y, 13.5, clauses[i].$1, bold: true)
      ..lines(72, y - 20, 13, 18, [clauses[i].$2, clauses[i].$3]);
  }
  first
    ..text(72, 184, 13.5, 'Signed by the tenant', bold: true)
    ..line(72, 106, 290, 106, color: _ink)
    ..text(72, 88, 11, 'Maya Chen', color: _soft)
    ..line(330, 106, 540, 106, color: _ink)
    ..text(330, 88, 11, 'Date', color: _soft)
    ..text(72, 46, 10, 'Page 1 of 2', color: _soft);

  final second = _Page()
    ..fill(0, 780, 612, 12, accent)
    ..text(72, 722, 21, 'Schedule of items', bold: true, color: accent)
    ..text(72, 699, 12.5, 'Left in the home for the tenant to use',
        color: _soft);
  const items = [
    ('Oven and cooktop', 'Kitchen', 'Good'),
    ('Fridge', 'Kitchen', 'New in 2025'),
    ('Washing machine', 'Laundry', 'Good'),
    ('Blinds', 'All rooms', 'One cord repaired'),
    ('Wardrobe', 'Bedroom', 'Good'),
    ('Keys', 'Front door, mailbox', 'Two sets'),
  ];
  second.fill(72, 654, 468, 26, '0.91 0.95 0.94');
  second
    ..text(84, 662, 12, 'Item', bold: true)
    ..text(250, 662, 12, 'Where', bold: true)
    ..text(404, 662, 12, 'Condition', bold: true);
  for (var i = 0; i < items.length; i++) {
    final y = 632.0 - i * 28;
    second
      ..text(84, y, 12.5, items[i].$1)
      ..text(250, y, 12.5, items[i].$2)
      ..text(404, y, 12.5, items[i].$3)
      ..line(72, y - 10, 540, y - 10);
  }
  second
    ..text(72, 430, 13.5, 'Contacts', bold: true)
    ..lines(72, 408, 13, 20, const [
      'Repairs: Harbour Bay Property Care, weekdays 8 am to 5 pm',
      'After hours: leave a message and we will call back',
    ])
    ..text(72, 46, 10, 'Page 2 of 2', color: _soft);
  return _build([first, second]);
}

/// The second file of the merge scene: a cover, a floor plan and two pages of
/// room notes. The floor plan is also the page that gets marked up.
Uint8List buildConditionReport() {
  const accent = _reportAccent;
  final cover = _Page()
    ..fill(0, 0, 612, 792, '0.98 0.95 0.91')
    ..fill(0, 470, 612, 322, accent)
    ..text(72, 610, 38, 'Condition', bold: true, color: '1 1 1')
    ..text(72, 566, 38, 'report', bold: true, color: '1 1 1')
    ..text(72, 520, 15, '14 Wattle Street, Unit 3', color: '1 1 1')
    ..text(72, 410, 14, 'Inspected', color: _soft)
    ..text(72, 388, 17, '18 January 2027', bold: true)
    ..text(72, 340, 14, 'Inspected by', color: _soft)
    ..text(72, 318, 17, 'Imani Okafor', bold: true);

  final plan = _floorPlanPage();

  return _build([
    cover,
    plan,
    _kitchenPage(),
    _roomsPage('Bedroom and bathroom', const [
      ('Carpet', 'Steam cleaned', 'Faint mark under window'),
      ('Wardrobe', 'Doors slide freely', 'Two shelves'),
      ('Shower', 'Seal replaced', 'No leaks'),
      ('Basin', 'Tap drips slowly', 'Repair booked'),
      ('Fan', 'Working', 'Tested'),
      ('Blinds', 'One cord repaired', 'Bedroom'),
    ]),
  ]);
}

const _reportAccent = '0.78 0.36 0.16';

_Page _roomsPage(String title, List<(String, String, String)> rows) {
  final page = _Page()
    ..text(72, 722, 23, title, bold: true, color: _reportAccent)
    ..fill(72, 676, 468, 26, '0.98 0.92 0.87')
    ..text(84, 684, 12, 'Item', bold: true)
    ..text(230, 684, 12, 'Notes', bold: true);
  for (var i = 0; i < rows.length; i++) {
    final y = 652.0 - i * 44;
    page
      ..text(84, y, 13, rows[i].$1, bold: true)
      ..text(230, y, 12.5, rows[i].$2)
      ..text(230, y - 16, 12.5, rows[i].$3, color: _soft)
      ..line(72, y - 26, 540, y - 26);
  }
  return page;
}

_Page _kitchenPage() => _roomsPage('Kitchen and living', const [
      ('Walls', 'Repainted in December 2026', 'No marks'),
      ('Benchtop', 'Light scratches near the sink', 'Photo 4'),
      ('Oven', 'Clean, all burners working', 'Tested'),
      ('Floor', 'Timber, small dent by the door', 'Photo 6'),
      ('Windows', 'Locks working', 'Two keys'),
      ('Lights', 'Six fittings, all working', 'Tested'),
      ('Smoke alarm', 'Battery replaced', '18 January 2027'),
    ]);

/// The floor plan on its own, for the markup scene.
Uint8List buildFloorPlan() => _build([_floorPlanPage(), _kitchenPage()]);

_Page _floorPlanPage() {
  final page = _Page()
    ..text(72, 722, 23, 'Floor plan', bold: true, color: '0.78 0.36 0.16')
    ..text(72, 699, 12.5, '14 Wattle Street, Unit 3. Not to scale.',
        color: _soft)
    // rooms
    ..fill(90, 420, 220, 220, '0.99 0.96 0.90')
    ..fill(310, 500, 212, 140, '0.93 0.96 0.99')
    ..fill(310, 420, 212, 80, '0.95 0.95 0.95')
    ..fill(90, 230, 262, 190, '0.95 0.98 0.93')
    ..fill(352, 230, 170, 190, '0.92 0.97 0.98')
    // outer and inner walls, with door openings left out
    ..raw('q 0.2 0.22 0.26 RG 6 w 2 J '
        '90 230 m 90 640 l 522 640 l 522 230 l 400 230 l S '
        '340 230 m 90 230 l S 4 w '
        '310 640 m 310 560 l S 310 520 m 310 420 l S '
        '310 500 m 420 500 l S 470 500 m 522 500 l S '
        '90 420 m 180 420 l S 230 420 m 400 420 l S 450 420 m 522 420 l S '
        '352 420 m 352 350 l S 352 300 m 352 230 l S Q\n')
    // door swings
    ..raw('q 0.55 0.58 0.63 RG 1 w '
        '340 230 m 340 290 l S 340 290 m 373 290 400 263 400 230 c S '
        '180 420 m 180 470 l S 180 470 m 208 470 230 448 230 420 c S Q\n')
    // kitchen bench, bath, bed
    ..raw('q 0.55 0.58 0.63 RG 1.2 w 1 1 1 rg '
        '330 606 176 26 re B 440 611 44 16 re B '
        '446 300 60 104 re B 456 312 40 80 re B '
        '110 262 104 130 re B 110 262 30 130 re B Q\n')
    ..text(164, 540, 15, 'Living', bold: true)
    ..text(164, 522, 11.5, '5.2 x 4.8 m', color: _soft)
    ..text(376, 566, 15, 'Kitchen', bold: true)
    ..text(376, 548, 11.5, '4.6 x 3.0 m', color: _soft)
    ..text(376, 454, 13, 'Laundry', bold: true)
    ..text(240, 330, 15, 'Bedroom', bold: true)
    ..text(240, 312, 11.5, '4.0 x 3.6 m', color: _soft)
    ..text(368, 260, 13, 'Bathroom', bold: true)
    ..text(72, 176, 13.5, 'Before moving in', bold: true)
    ..lines(72, 154, 13, 19, const [
      'Fix the dripping tap in the bathroom.',
      'Check the bedroom carpet once it has dried.',
      'Hand over two sets of keys.',
    ]);
  return page;
}

/// Field names of the tax form, in tab order, with what the scene types.
const taxFormAnswers = <(String, String)>[
  ('name', 'Maya Chen'),
  ('address', '14 Wattle Street, Unit 3, Harbour Bay'),
  ('occupation', 'Landscape designer'),
  ('wages', '58,400.00'),
  ('interest', '312.40'),
  ('expenses', '1,960.00'),
  ('donations', '250.00'),
];

/// Check boxes the scene ticks.
const taxFormTicks = ['resident', 'single'];

Uint8List buildTaxForm() {
  const accent = '0.12 0.25 0.48';
  final page = _Page()
    ..fill(0, 712, 612, 80, accent)
    ..text(48, 754, 23, 'Individual tax return', bold: true, color: '1 1 1')
    ..text(48, 731, 12.5, 'Year ended 31 December 2026', color: '0.85 0.9 1')
    ..text(474, 745, 21, 'Form 12', bold: true, color: '1 1 1');
  void heading(num y, String part, String title) => page
    ..fill(48, y - 7, 516, 26, '0.90 0.93 0.98')
    ..text(58, y, 13, part, bold: true, color: accent)
    ..text(112, y, 13, title, bold: true);
  final fields = <_Field>[];
  void row(num y, String label, String name,
      {num left = 190, num right = 564}) {
    page.text(58, y, 12.5, label);
    fields.add(_Field(
        name, PdfRect(left.toDouble(), y - 8.0, right.toDouble(), y + 17.0)));
  }

  void tick(num x, num y, String label, String name) {
    fields.add(_Field(name, PdfRect(x.toDouble(), y - 4.0, x + 17.0, y + 13.0),
        check: true));
    page.text(x + 25, y, 12.5, label);
  }

  heading(676, 'Part A', 'About you');
  row(640, 'Full name', 'name');
  row(605, 'Address', 'address');
  row(570, 'Occupation', 'occupation');
  tick(58, 535, 'Resident all year', 'resident');
  tick(216, 535, 'Single', 'single');
  tick(312, 535, 'Married', 'married');
  tick(418, 535, 'Dependants', 'dependants');
  heading(490, 'Part B', 'Income');
  row(454, 'Wages and salary', 'wages', left: 404);
  row(419, 'Bank interest', 'interest', left: 404);
  row(384, 'Other income', 'other', left: 404);
  heading(339, 'Part C', 'Deductions');
  row(303, 'Work expenses', 'expenses', left: 404);
  row(268, 'Donations', 'donations', left: 404);
  heading(223, 'Part D', 'Declaration');
  page
    ..lines(58, 192, 12.5, 18, const [
      'I declare that the information on this form is true and complete.',
      'I will keep my records for five years.',
    ])
    ..line(58, 112, 330, 112, color: _ink)
    ..text(58, 96, 10.5, 'Signature', color: _soft)
    ..line(384, 112, 564, 112, color: _ink)
    ..text(384, 96, 10.5, 'Date', color: _soft)
    ..text(48, 46, 10, 'Form 12, page 1 of 2', color: _soft);
  final help = _Page()
    ..text(48, 728, 21, 'How to fill in this form', bold: true, color: accent)
    ..lines(48, 694, 13, 20, const [
      'Part A: use the name and address on your identity documents.',
      'Part B: add up the year from your payslips and bank statements.',
      'Part C: claim only what you paid for yourself and can show',
      'a receipt for.',
      'Part D: sign and date the form before you send it.',
    ])
    ..text(48, 566, 15, 'Before you send it', bold: true, color: accent)
    ..lines(48, 540, 13, 20, const [
      'Check that each amount covers the full year.',
      'Keep a copy of the signed form for your records.',
    ])
    ..text(48, 46, 10, 'Form 12, page 2 of 2', color: _soft);
  return _build([page, help], fields: fields);
}

Uint8List buildBankStatement() {
  const accent = '0.05 0.36 0.45';
  final page = _Page()
    ..raw('q $accent rg 72 724 m 72 750 l 92 760 l 112 750 l 112 724 l f Q\n')
    ..text(124, 734, 21, 'Harbourline Bank', bold: true, color: accent)
    ..text(72, 676, 23, 'Account statement', bold: true)
    ..text(72, 653, 12.5, '1 to 30 November 2026', color: _soft)
    ..text(72, 630, 13, 'Maya Chen', bold: true)
    ..text(72, 611, 13, '14 Wattle Street, Unit 3')
    ..text(72, 591, 13, 'Harbour Bay 4017')
    ..text(340, 630, 12.5, 'Account type', color: _soft)
    ..text(438, 630, 13, 'Everyday')
    ..text(340, 611, 12.5, 'Account no.', color: _soft)
    ..text(438, 611, 13, '0184 2276 903')
    ..text(340, 591, 12.5, 'Balance', color: _soft)
    ..text(438, 591, 13, r'$4,218.65', bold: true)
    ..fill(60, 532, 492, 28, accent)
    ..text(72, 541, 12.5, 'Date', bold: true, color: '1 1 1')
    ..text(138, 541, 12.5, 'Details', bold: true, color: '1 1 1')
    ..text(366, 541, 12.5, 'Amount', bold: true, color: '1 1 1')
    ..text(462, 541, 12.5, 'Balance', bold: true, color: '1 1 1');
  const rows = [
    ('2 Nov', 'Salary, Greenline Gardens', '+2,433.30', '5,102.15'),
    ('3 Nov', 'Rent payment', '-1,850.00', '3,252.15'),
    ('5 Nov', 'Corner Grocer', '-86.40', '3,165.75'),
    ('9 Nov', 'Bayside Energy', '-124.10', '3,041.65'),
    ('12 Nov', 'Dr A. Marsh, clinic visit', '-95.00', '2,946.65'),
    ('16 Nov', 'Salary, Greenline Gardens', '+2,433.30', '5,379.95'),
    ('18 Nov', 'City Transit pass', '-62.00', '5,317.95'),
    ('21 Nov', 'Transfer to J. Chen', '-900.00', '4,417.95'),
    ('24 Nov', 'Harbour Bay Library', '-4.50', '4,413.45'),
    ('27 Nov', 'Corner Grocer', '-104.80', '4,308.65'),
    ('30 Nov', 'Phone plan', '-90.00', '4,218.65'),
  ];
  for (var i = 0; i < rows.length; i++) {
    final y = 518.0 - i * 28;
    if (i.isOdd) page.fill(60, y - 10, 492, 28, '0.95 0.97 0.98');
    page
      ..text(72, y, 12.5, rows[i].$1, color: _soft)
      ..text(138, y, 12.5, rows[i].$2)
      ..text(366, y, 12.5, rows[i].$3)
      ..text(462, y, 12.5, rows[i].$4);
  }
  page
    ..line(60, 220, 552, 220)
    ..text(72, 190, 13, 'Money in', color: _soft)
    ..text(72, 168, 16, r'$4,866.60', bold: true)
    ..text(230, 190, 13, 'Money out', color: _soft)
    ..text(230, 168, 16, r'$3,316.80', bold: true)
    ..text(388, 190, 13, 'Closing balance', color: _soft)
    ..text(388, 168, 16, r'$4,218.65', bold: true)
    ..text(72, 46, 10, 'Page 1 of 2', color: _soft);
  final notes = _Page()
    ..text(72, 728, 21, 'About your account', bold: true, color: accent)
    ..lines(72, 694, 13, 20, const [
      'Interest is worked out daily and paid on the last day of the',
      'month. There are no monthly fees on an Everyday account.',
    ])
    ..text(72, 624, 15, 'Something not right?', bold: true, color: accent)
    ..lines(72, 598, 13, 20, const [
      'Tell us within 60 days if you see a payment you did not make.',
      'We will look into it and write back to you.',
    ])
    ..text(72, 46, 10, 'Page 2 of 2', color: _soft);
  return _build([page, notes]);
}

/// A private document for the privacy scene.
Uint8List buildTestResults() {
  const accent = '0.32 0.24 0.55';
  final page = _Page()
    ..fill(0, 700, 612, 92, '0.94 0.92 0.98')
    ..text(72, 748, 22, 'Lakeview Clinic', bold: true, color: accent)
    ..text(72, 725, 12.5, 'Blood test results', color: _soft)
    ..text(72, 660, 13, 'Patient', color: _soft)
    ..text(160, 660, 13, 'Maya Chen', bold: true)
    ..text(72, 636, 13, 'Taken', color: _soft)
    ..text(160, 636, 13, '24 November 2026', bold: true)
    ..text(72, 612, 13, 'Doctor', color: _soft)
    ..text(160, 612, 13, 'Dr A. Marsh', bold: true)
    ..fill(60, 558, 492, 28, accent)
    ..text(72, 567, 12.5, 'Test', bold: true, color: '1 1 1')
    ..text(250, 567, 12.5, 'Result', bold: true, color: '1 1 1')
    ..text(384, 567, 12.5, 'Usual range', bold: true, color: '1 1 1');
  const rows = [
    ('Haemoglobin', '134 g/L', '120 to 160'),
    ('White cells', '6.1 billion/L', '4.0 to 11.0'),
    ('Platelets', '248 billion/L', '150 to 400'),
    ('Iron', '9 umol/L', '10 to 30'),
    ('Vitamin D', '61 nmol/L', 'Above 50'),
    ('Glucose', '4.9 mmol/L', '3.0 to 5.4'),
    ('Cholesterol', '4.4 mmol/L', 'Below 5.5'),
  ];
  for (var i = 0; i < rows.length; i++) {
    final y = 540.0 - i * 30;
    if (i.isOdd) page.fill(60, y - 11, 492, 30, '0.97 0.96 0.99');
    page
      ..text(72, y, 13, rows[i].$1)
      ..text(250, y, 13, rows[i].$2, bold: i == 3)
      ..text(384, y, 13, rows[i].$3, color: _soft);
  }
  page
    ..text(72, 292, 14, "Doctor's comment", bold: true)
    ..lines(72, 268, 13, 20, const [
      'Your iron is slightly below the usual range. Everything else',
      'is normal. Add more iron-rich food to your meals and repeat',
      'the test in three months.',
    ])
    ..text(72, 46, 10, 'Page 1 of 2', color: _soft);
  final about = _Page()
    ..fill(0, 780, 612, 12, accent)
    ..text(72, 728, 21, 'About these tests', bold: true, color: accent)
    ..lines(72, 694, 13, 20, const [
      'The usual range covers most healthy adults. A result just',
      'outside it is common and often settles by itself.',
    ])
    ..text(72, 624, 15, 'Next appointment', bold: true, color: accent)
    ..lines(72, 598, 13, 20, const [
      'Dr A. Marsh, 23 February 2027, 9:40 am',
      'Please do not eat for eight hours before the test.',
    ])
    ..text(72, 46, 10, 'Page 2 of 2', color: _soft);
  return _build([page, about]);
}

/// A cursive signature as two pen strokes, y down: joined loops of uneven
/// height for the letters, then an underline flourish.
List<List<(double, double)>> signatureStrokes() {
  const letters = [
    (34.0, 16.0), (11.0, 9.0), (8.0, 8.0), (20.0, 10.0), (8.0, 7.0), //
    (10.0, 9.0), (26.0, 11.0), (8.0, 8.0), (7.0, 10.0),
  ];
  final name = <(double, double)>[];
  var x = 16.0;
  for (final (height, width) in letters) {
    for (var k = 0; k <= 18; k++) {
      final t = k / 18 * 2 * math.pi;
      final y = height * (1 - math.cos(t)) / 2;
      name.add(
          (x + width * k / 18 - width * 0.45 * math.sin(t) + 0.3 * y, 40 - y));
    }
    x += width;
  }
  return [
    name,
    [
      for (var i = 0; i <= 26; i++)
        (x + 6 - i / 26 * (x - 4), 49 + math.sin(i / 26 * math.pi) * 4),
    ],
  ];
}
