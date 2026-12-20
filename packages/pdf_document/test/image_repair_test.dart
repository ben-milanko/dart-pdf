import 'dart:typed_data';

import 'package:pdf_cos/pdf_cos.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:test/test.dart';

// Hand-encoded Group 4 (K -1) data, 8 columns, black = 0 bits.
//
// Two rows of WWBBBBWW: row 1 is H + white 2 (0111) + black 4 (011), then
// V0 to the edge; row 2 repeats it with three V0s off row 1.
//   001 0111 011 1 | 1 1 1  ->  00101110 111111(00)
const _healthy = [0x2E, 0xFC];
const _healthyPixels = [0xC3, 0xC3];

// One row whose only code is VR3 off the right edge: a1 lands three pixels
// past /Columns - the overflow Adobe's print path refuses.
const _overflowing = [0x06];

// Declares three rows but carries only the two healthy ones.
const _short = _healthy;

CosStream _ccittImage(List<int> data,
        {int width = 8,
        int height = 2,
        Map<String, CosObject> extra = const {}}) =>
    CosStream(
      CosDictionary({
        'Type': const CosName('XObject'),
        'Subtype': const CosName('Image'),
        'Width': CosInteger(width),
        'Height': CosInteger(height),
        'BitsPerComponent': const CosInteger(1),
        'ColorSpace': const CosName('DeviceGray'),
        'Filter': const CosName('CCITTFaxDecode'),
        'DecodeParms': CosDictionary({
          'K': const CosInteger(-1),
          'Columns': CosInteger(width),
        }),
        'Length': CosInteger(data.length),
        ...extra,
      }),
      Uint8List.fromList(data),
    );

/// A document whose page [i] draws the images [pageImages][i] (by name
/// `Im<n>`), plus optional stamp annotations drawing [stampImages] through
/// a nested form.
Uint8List _document({
  required List<List<CosReference Function(CosDocumentBuilder)>> pageImages,
  List<CosReference Function(CosDocumentBuilder)> stampImages = const [],
}) {
  final builder = CosDocumentBuilder();
  final kids = <CosReference>[];
  final pageDicts = <CosDictionary>[];
  for (final images in pageImages) {
    final xObjects = CosDictionary();
    final content = StringBuffer();
    for (var n = 0; n < images.length; n++) {
      xObjects['Im$n'] = images[n](builder);
      content.write('q 100 0 0 100 ${10 + n * 110} 10 cm /Im$n Do Q\n');
    }
    final bytes = Uint8List.fromList(content.toString().codeUnits);
    final contents = builder.add(
        CosStream(CosDictionary({'Length': CosInteger(bytes.length)}), bytes));
    final page = CosDictionary({
      'Type': const CosName('Page'),
      'MediaBox': CosArray(const [
        CosInteger(0),
        CosInteger(0),
        CosInteger(612),
        CosInteger(792),
      ]),
      'Resources': CosDictionary({'XObject': xObjects}),
      'Contents': contents,
    });
    pageDicts.add(page);
    kids.add(builder.add(page));
  }
  if (stampImages.isNotEmpty) {
    final annots = CosArray([]);
    for (final image in stampImages) {
      final innerBytes =
          Uint8List.fromList('q 50 0 0 50 0 0 cm /Im Do Q'.codeUnits);
      final inner = builder.add(CosStream(
        CosDictionary({
          'Type': const CosName('XObject'),
          'Subtype': const CosName('Form'),
          'BBox': CosArray(const [
            CosInteger(0),
            CosInteger(0),
            CosInteger(50),
            CosInteger(50),
          ]),
          'Resources': CosDictionary({
            'XObject': CosDictionary({'Im': image(builder)}),
          }),
          'Length': CosInteger(innerBytes.length),
        }),
        innerBytes,
      ));
      final apBytes = Uint8List.fromList('/Fm Do'.codeUnits);
      final appearance = builder.add(CosStream(
        CosDictionary({
          'Type': const CosName('XObject'),
          'Subtype': const CosName('Form'),
          'BBox': CosArray(const [
            CosInteger(0),
            CosInteger(0),
            CosInteger(50),
            CosInteger(50),
          ]),
          'Resources': CosDictionary({
            'XObject': CosDictionary({'Fm': inner}),
          }),
          'Length': CosInteger(apBytes.length),
        }),
        apBytes,
      ));
      annots.items.add(builder.add(CosDictionary({
        'Type': const CosName('Annot'),
        'Subtype': const CosName('Stamp'),
        'Rect': CosArray(const [
          CosInteger(300),
          CosInteger(300),
          CosInteger(350),
          CosInteger(350),
        ]),
        'F': const CosInteger(4),
        'AP': CosDictionary({'N': appearance}),
      })));
    }
    pageDicts.last['Annots'] = annots;
  }
  final pagesRef = builder.add(CosDictionary({
    'Type': const CosName('Pages'),
    'Kids': CosArray(kids),
    'Count': CosInteger(kids.length),
  }));
  for (final page in pageDicts) {
    page['Parent'] = pagesRef;
  }
  final catalog = builder.add(
      CosDictionary({'Type': const CosName('Catalog'), 'Pages': pagesRef}));
  return builder.build(root: catalog);
}

CosReference Function(CosDocumentBuilder) _add(CosStream stream) =>
    (builder) => builder.add(stream);

CosStream _xObject(PdfDocument doc, int page, String name) {
  final resources = doc.page(page).resources;
  final xObjects = doc.cos.resolve(resources['XObject']) as CosDictionary;
  return doc.cos.resolve(xObjects[name]) as CosStream;
}

void main() {
  test('the hand-encoded fixtures decode as described', () {
    final healthy = CcittDecoder(
        data: Uint8List.fromList(_healthy), k: -1, columns: 8, rows: 2);
    expect(healthy.decode(), _healthyPixels);
    expect(healthy.damaged, isFalse);

    final overflowing = CcittDecoder(
        data: Uint8List.fromList(_overflowing), k: -1, columns: 8, rows: 1);
    overflowing.decode();
    expect(overflowing.damaged, isTrue);
  });

  test('a sound file stages no changes', () {
    final bytes = _document(pageImages: [
      [_add(_ccittImage(_healthy))],
    ]);
    final editor = PdfEditor(PdfDocument.open(bytes));
    expect(editor.repairDamagedImages(), isEmpty);
    expect(editor.hasChanges, isFalse);
  });

  test('an image whose rows overrun its width is rewritten as Flate', () {
    final bytes = _document(pageImages: [
      [
        _add(_ccittImage(_healthy)),
        _add(_ccittImage(_overflowing, height: 1, extra: {
          'Decode': CosArray(const [CosInteger(1), CosInteger(0)]),
          'Interpolate': const CosBoolean(true),
        })),
      ],
    ]);
    final editor = PdfEditor(PdfDocument.open(bytes));
    final original = _xObject(editor.document, 0, 'Im1');
    final originalNumber =
        editor.document.cos.referenceTo(original)!.objectNumber;

    final repaired = editor.repairDamagedImages();
    expect(repaired, hasLength(1));
    expect(repaired.single.objectNumber, originalNumber);
    expect(repaired.single.damage, PdfImageDamage.corrupt);
    expect(repaired.single.filter, 'CCITTFaxDecode');
    expect((repaired.single.width, repaired.single.height), (8, 1));
    expect(repaired.single.pages, [0]);

    final reopened = PdfDocument.open(editor.save());
    final fixed = _xObject(reopened, 0, 'Im1');
    final dict = fixed.dictionary;
    expect(dict['Filter'], const CosName('FlateDecode'));
    expect(dict['DecodeParms'], isNull);
    // every other entry rides along unchanged
    expect(dict['Width'], const CosInteger(8));
    expect(dict['Height'], const CosInteger(1));
    expect(dict['BitsPerComponent'], const CosInteger(1));
    expect(dict['ColorSpace'], const CosName('DeviceGray'));
    expect(dict['Interpolate'], const CosBoolean(true));
    expect((dict['Decode'] as CosArray).items,
        const [CosInteger(1), CosInteger(0)]);
    // the pixels are the ones the lenient decoder always showed
    expect(reopened.cos.decodeStreamData(fixed), [0xFF]);

    // the healthy neighbour is untouched
    final neighbour = _xObject(reopened, 0, 'Im0');
    expect(neighbour.dictionary['Filter'], const CosName('CCITTFaxDecode'));
    expect(neighbour.rawBytes, _healthy);
  });

  test('a short image keeps its rows and fills the rest with white', () {
    final bytes = _document(pageImages: [
      [_add(_ccittImage(_short, height: 3))],
    ]);
    final editor = PdfEditor(PdfDocument.open(bytes));
    final repaired = editor.repairDamagedImages();
    expect(repaired.single.damage, PdfImageDamage.truncated);

    final reopened = PdfDocument.open(editor.save());
    expect(reopened.cos.decodeStreamData(_xObject(reopened, 0, 'Im0')),
        [..._healthyPixels, 0xFF]);
  });

  test('/BlackIs1 polarity survives: samples are stored as decoded', () {
    final image = _ccittImage(_short, height: 3);
    (image.dictionary['DecodeParms'] as CosDictionary)['BlackIs1'] =
        const CosBoolean(true);
    final editor = PdfEditor(PdfDocument.open(_document(pageImages: [
      [_add(image)],
    ])));
    editor.repairDamagedImages();
    final reopened = PdfDocument.open(editor.save());
    // black is 1 bits and the missing row is white (0 bits)
    expect(reopened.cos.decodeStreamData(_xObject(reopened, 0, 'Im0')),
        [0x3C, 0x3C, 0x00]);
  });

  test('an image shared by pages is repaired once and credited to each', () {
    final shared = _ccittImage(_overflowing, height: 1);
    CosReference? ref;
    CosReference once(CosDocumentBuilder b) => ref ??= b.add(shared);
    final editor = PdfEditor(PdfDocument.open(_document(pageImages: [
      [once],
      [],
      [once],
    ])));
    final repaired = editor.repairDamagedImages();
    expect(repaired, hasLength(1));
    expect(repaired.single.pages, [0, 2]);
  });

  test('images in annotation appearances and nested forms are found', () {
    final editor = PdfEditor(PdfDocument.open(_document(
      pageImages: [
        [],
        [_add(_ccittImage(_healthy))],
      ],
      stampImages: [_add(_ccittImage(_overflowing, height: 1))],
    )));
    final repaired = editor.repairDamagedImages();
    expect(repaired.single.pages, [1]);

    final reopened = PdfDocument.open(editor.save());
    final stamp = reopened.page(1).annotations.single;
    final outer = stamp.normalAppearance!;
    final inner = reopened.cos.resolve(
        (reopened.cos.resolve(outer.dictionary['Resources'])
            as CosDictionary)['XObject']) as CosDictionary;
    final form = reopened.cos.resolve(inner['Fm']) as CosStream;
    final image = reopened.cos.resolve((reopened.cos.resolve(
        (reopened.cos.resolve(form.dictionary['Resources'])
            as CosDictionary)['XObject']) as CosDictionary)['Im']) as CosStream;
    expect(image.dictionary['Filter'], const CosName('FlateDecode'));
  });

  test('a damaged soft mask is repaired along with its image', () {
    final mask = _ccittImage(_overflowing, height: 1);
    CosReference withMask(CosDocumentBuilder b) =>
        b.add(_ccittImage(_healthy, extra: {'SMask': b.add(mask)}));
    final editor = PdfEditor(PdfDocument.open(_document(pageImages: [
      [withMask],
    ])));
    final repaired = editor.repairDamagedImages();
    expect(repaired, hasLength(1), reason: 'only the mask is damaged');
    expect((repaired.single.width, repaired.single.height), (8, 1));
  });

  test('a second pass finds nothing left to repair', () {
    final editor = PdfEditor(PdfDocument.open(_document(pageImages: [
      [_add(_ccittImage(_overflowing, height: 1))],
    ])));
    expect(editor.repairDamagedImages(), hasLength(1));
    final again = PdfEditor(PdfDocument.open(editor.save()));
    expect(again.repairDamagedImages(), isEmpty);
  });
}
