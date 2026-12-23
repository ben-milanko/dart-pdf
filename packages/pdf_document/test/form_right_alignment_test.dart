import 'dart:convert';
import 'dart:io';

import 'package:pdf_cos/pdf_cos.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';
import 'package:test/test.dart';

/// Right alignment (/Q 2) places text; it says nothing about its reading
/// order. Left-to-right values must keep their order, whatever punctuation
/// separates their runs.
void main() {
  const rect = PdfRect(50, 400, 350, 480);
  const values = [
    'Q1-1',
    'N/A',
    'QA QA-009 C.1',
    '1.25',
    '-5.0 mm',
    '12/03/2026',
    '(A) B',
  ];

  PdfDocument reopen(PdfEditor editor) => PdfDocument.open(editor.save());

  (PdfEditor, PdfFormField) rightAlignedText({PdfEmbeddedFont? font}) {
    final editor = PdfEditor(PdfDocument.open(buildClassicPdf()));
    final field = editor.addTextField(0, 'f', rect);
    editor.setTextFieldStyle(field,
        font: font, fontSize: 12, align: PdfTextAlign.right);
    return (editor, field);
  }

  String streamText(PdfDocument doc, CosObject? stream) => latin1
      .decode(doc.cos.decodeStreamData(doc.cos.resolve(stream) as CosStream));

  String appearance(PdfDocument doc) {
    final field = PdfAcroForm.of(doc)!.fieldNamed('f')!;
    final ap = doc.cos.resolve(field.widgets.single['AP']) as CosDictionary;
    return streamText(doc, ap['N']);
  }

  /// The literal strings a content stream shows, unescaped.
  List<String> shown(String content) => [
        for (final m in RegExp(r'\(((?:\\.|[^\\)])*)\) Tj').allMatches(content))
          m[1]!.replaceAllMapped(RegExp(r'\\(.)'), (e) => e[1]!),
      ];

  for (final value in values) {
    test('"$value" keeps its order through save, reopen and flatten', () {
      final (editor, field) = rightAlignedText();
      editor.setTextValue(field, value);
      final saved = reopen(editor);
      final reread = PdfAcroForm.of(saved)!.fieldNamed('f')!;
      expect(reread.quadding, 2);
      expect(reread.value, value);
      expect(shown(appearance(saved)), [value]);

      final flat = reopen(PdfEditor(saved)..flattenForm());
      expect(PdfAcroForm.of(flat)?.fields ?? const [], isEmpty);
      final resources =
          flat.cos.resolve(flat.page(0).dict['Resources']) as CosDictionary;
      final xobjects = flat.cos.resolve(resources['XObject']) as CosDictionary;
      expect([
        for (final form in xobjects.entries.values)
          ...shown(streamText(flat, form)),
      ], [
        value
      ]);
    });
  }

  test('right alignment still hugs the right edge', () {
    final (editor, field) = rightAlignedText();
    editor.setTextValue(field, 'Q1-1');
    final right = _firstX(appearance(reopen(editor)));
    editor.setTextFieldStyle(field, align: PdfTextAlign.left);
    final left = _firstX(appearance(reopen(editor)));
    expect(right, greaterThan(left + 200));
  });

  test('every wrapped line of a multiline field keeps its order', () {
    final (editor, field) = rightAlignedText();
    const text = 'Cable tray QA-009 C.1 fixed at bracket Q1-1, checked '
        'against drawing D-12/3 rev 1.25';
    editor.setTextValue(field, text, multiline: true);
    final lines = shown(appearance(reopen(editor)));
    expect(lines.length, greaterThan(1));
    expect(lines.map((l) => l.trim()).join(' '), text);
  });

  test('a comb field fills its cells in order', () {
    final (editor, field) = rightAlignedText();
    field.dict['MaxLen'] = const CosInteger(6);
    field.dict['Ff'] = const CosInteger(PdfFormField.combFlag);
    editor.setTextValue(field, 'Q1-1');
    expect(shown(appearance(reopen(editor))), ['Q', '1', '-', '1']);
  });

  test('a combo box keeps the order of its value', () {
    final editor = PdfEditor(PdfDocument.open(buildClassicPdf()));
    final field = editor
        .addComboBoxField(0, 'f', rect, const [('na', 'N/A'), ('q', 'Q1-1')]);
    field.dict['Q'] = const CosInteger(2);
    editor.setChoiceValue(field, 'na');
    expect(shown(appearance(reopen(editor))), ['N/A']);
  });

  test('a list box keeps the order of every row', () {
    final editor = PdfEditor(PdfDocument.open(buildClassicPdf()));
    final field = editor
        .addListBoxField(0, 'f', rect, const [('na', 'N/A'), ('q', 'Q1-1')]);
    field.dict['Q'] = const CosInteger(2);
    editor.setChoiceValue(field, 'na');
    expect(shown(appearance(reopen(editor))), ['N/A', 'Q1-1']);
  });

  test('an explicit RTL direction is still honoured', () {
    final (editor, field) = rightAlignedText();
    editor.setTextValue(field, 'abc 123 def',
        textDirection: PdfTextDirection.rtl);
    expect(shown(appearance(reopen(editor))), ['def 123 abc']);
  });

  test('RTL text is still detected and laid out in visual order', () {
    final font = PdfEmbeddedFont.parse(
        File('test/fonts/DejaVuSans.ttf').readAsBytesSync());
    const arabic = '\u0627\u0628 12';
    for (final rune in arabic.runes) {
      expect(font.glyphForRune(rune), isNot(0));
    }
    String draw(PdfTextDirection direction) {
      final (editor, field) = rightAlignedText(font: font);
      editor.setTextValue(field, arabic, textDirection: direction);
      return appearance(reopen(editor));
    }

    expect(draw(PdfTextDirection.auto), draw(PdfTextDirection.rtl));
    expect(draw(PdfTextDirection.auto), isNot(draw(PdfTextDirection.ltr)));
  });
}

double _firstX(String content) => double.parse(
    RegExp(r'(-?[\d.]+) -?[\d.]+ Td').firstMatch(content)!.group(1)!);
