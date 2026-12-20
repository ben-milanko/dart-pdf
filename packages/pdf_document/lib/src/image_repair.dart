part of 'editor.dart';

/// What was wrong with an image [PdfImageRepairing.repairDamagedImages]
/// rewrote.
enum PdfImageDamage {
  /// The compressed data breaks its own coding rules: a code the decoder
  /// cannot read, or a row whose runs overrun the image width.
  corrupt,

  /// The data ends before the image's /Height rows are complete.
  truncated,
}

/// One image [PdfImageRepairing.repairDamagedImages] rewrote.
class PdfRepairedImage {
  const PdfRepairedImage({
    required this.objectNumber,
    required this.width,
    required this.height,
    required this.filter,
    required this.damage,
    required this.pages,
  });

  /// The image XObject's object number; the repaired stream keeps it, so
  /// every resource dictionary that names the image now draws the repair.
  final int objectNumber;
  final int width;
  final int height;

  /// The codec whose data was damaged, e.g. `CCITTFaxDecode`.
  final String filter;
  final PdfImageDamage damage;

  /// Zero-based indices of the pages the image is drawn on - from the page's
  /// own content, a form XObject, a tiling pattern, a Type 3 glyph, or an
  /// annotation appearance.
  final List<int> pages;

  @override
  String toString() => 'PdfRepairedImage($objectNumber 0 R, '
      '${width}x$height $filter, ${damage.name}, pages $pages)';
}

/// Repairing images whose compressed data is damaged.
extension PdfImageRepairing on PdfEditor {
  /// Rewrites every image whose compressed data is damaged as a sound
  /// FlateDecode image of the pixels this library already shows for it.
  ///
  /// A damaged image usually looks fine on screen, because viewers draw
  /// what they can decode. Adobe's print path is stricter: one such image
  /// anywhere in the file makes Acrobat stop the whole job with "The
  /// document could not be printed". The case that motivated this was a
  /// markup tool's snapshot stamp whose CCITT fax data ran rows past the
  /// image width; it displayed everywhere and printed nowhere in Acrobat.
  ///
  /// Covered today: CCITTFaxDecode images (Group 3 and Group 4) with coding
  /// errors, rows that overrun /Columns, or fewer rows than /Height. The
  /// replacement carries the same width, height, bits, colour space,
  /// /Decode, /ImageMask, masks and every other entry; only the filter and
  /// its parameters change. The repaired pixels are the lenient decoder's
  /// reading (overruns clamped, missing rows filled with white), which is
  /// what this library has always drawn for the image.
  ///
  /// Scans the images reachable from each page: its resources, nested form
  /// XObjects, tiling patterns, Type 3 fonts, image masks, and annotation
  /// appearances. Inline images (`BI`...`EI`) are not covered. Healthy
  /// images are never touched: on a sound file this stages nothing and
  /// [hasChanges] stays as it was, so a host can run it before every export
  /// and only pay for an update when there was something to fix.
  ///
  /// Returns what was repaired, in object-number order.
  List<PdfRepairedImage> repairDamagedImages() {
    final scan = _DamagedImageScan(document.cos)..scanDocument(document);
    final repaired = <PdfRepairedImage>[];
    final touched = <int>{};
    final numbers = scan.damaged.keys.toList()..sort();
    for (final number in numbers) {
      final found = scan.damaged[number]!;
      _updater.replaceObject(number, found.replacement);
      document.cos.adoptObject(found.reference, found.replacement);
      final pages = scan.pagesOf[number]!.toList()..sort();
      touched.addAll(pages);
      repaired.add(PdfRepairedImage(
        objectNumber: number,
        width: found.width,
        height: found.height,
        filter: found.filter,
        damage: found.damage,
        pages: List.unmodifiable(pages),
      ));
    }
    if (touched.isNotEmpty) _markContent(touched);
    return repaired;
  }
}

class _DamagedImage {
  _DamagedImage({
    required this.reference,
    required this.replacement,
    required this.width,
    required this.height,
    required this.filter,
    required this.damage,
  });

  final CosReference reference;
  final CosStream replacement;
  final int width;
  final int height;
  final String filter;
  final PdfImageDamage damage;
}

/// Walks every image a page can draw and checks each one once.
class _DamagedImageScan {
  _DamagedImageScan(this.cos);

  final CosDocument cos;

  /// Damaged images by object number, with their prepared replacements.
  final Map<int, _DamagedImage> damaged = {};

  /// Pages each damaged image is reachable from.
  final Map<int, Set<int>> pagesOf = {};

  /// Every image already judged (healthy or not), by object number.
  final Set<int> _checked = {};

  /// Containers (resource dictionaries, forms, patterns, fonts) visited for
  /// the current page - reset per page so a form shared by several pages
  /// attributes its images to each of them, while cycles still terminate.
  Set<CosObject> _visited = HashSet.identity();
  int _page = 0;

  void scanDocument(PdfDocument document) {
    for (var i = 0; i < document.pageCount; i++) {
      _page = i;
      _visited = HashSet.identity();
      final page = document.page(i);
      _resources(page.resources);
      for (final annotation in page.annotations) {
        final ap = cos.resolve(annotation.dict['AP']);
        if (ap is! CosDictionary) continue;
        for (final key in const ['N', 'R', 'D']) {
          final appearance = cos.resolve(ap[key]);
          if (appearance is CosStream) {
            _form(appearance);
          } else if (appearance is CosDictionary) {
            for (final state in appearance.entries.values) {
              final stream = cos.resolve(state);
              if (stream is CosStream) _form(stream);
            }
          }
        }
      }
    }
  }

  void _resources(CosObject? object) {
    final resources = cos.resolve(object);
    if (resources is! CosDictionary || !_visited.add(resources)) return;

    final xObjects = cos.resolve(resources['XObject']);
    if (xObjects is CosDictionary) {
      for (final entry in xObjects.entries.values) {
        final xObject = cos.resolve(entry);
        if (xObject is! CosStream) continue;
        final subtype = cos.resolve(xObject.dictionary['Subtype']);
        if (subtype == const CosName('Image')) {
          _image(entry, xObject);
        } else if (subtype == const CosName('Form')) {
          _form(xObject);
        }
      }
    }

    final patterns = cos.resolve(resources['Pattern']);
    if (patterns is CosDictionary) {
      for (final entry in patterns.entries.values) {
        final pattern = cos.resolve(entry);
        // tiling patterns are streams with their own resources; shading
        // patterns draw no images
        if (pattern is CosStream) _form(pattern);
      }
    }

    final fonts = cos.resolve(resources['Font']);
    if (fonts is CosDictionary) {
      for (final entry in fonts.entries.values) {
        final font = cos.resolve(entry);
        if (font is CosDictionary &&
            cos.resolve(font['Subtype']) == const CosName('Type3')) {
          _resources(font['Resources']);
        }
      }
    }
  }

  void _form(CosStream form) {
    if (!_visited.add(form)) return;
    _resources(form.dictionary['Resources']);
  }

  void _image(CosObject entry, CosStream image) {
    // An image's own masks are images too, and can carry the same codecs.
    for (final key in const ['SMask', 'Mask']) {
      final maskEntry = image.dictionary[key];
      final mask = cos.resolve(maskEntry);
      if (mask is CosStream && maskEntry != null) _image(maskEntry, mask);
    }
    // XObjects are indirect by definition; a direct one has no object to
    // replace, so it is left alone.
    if (entry is! CosReference) return;
    final number = entry.objectNumber;
    if (_checked.add(number)) {
      final found = _check(entry, image);
      if (found != null) damaged[number] = found;
    }
    if (damaged.containsKey(number)) {
      (pagesOf[number] ??= {}).add(_page);
    }
  }

  _DamagedImage? _check(CosReference reference, CosStream image) {
    final dict = image.dictionary;
    final filters = _names(cos.resolve(dict['Filter']));
    if (filters.isEmpty) return null;
    final codec = filters.last;
    // Image codecs only appear last in a chain; this pass knows CCITT.
    if (codec != 'CCITTFaxDecode' && codec != 'CCF') return null;

    final width = _int(dict['Width']);
    final height = _int(dict['Height']);
    if (width == null || height == null || width <= 0 || height <= 0) {
      return null;
    }

    final Uint8List encoded;
    try {
      encoded = cos.decodeStreamData(image, stopBeforeFilter: codec);
    } on Object {
      return null; // an earlier stage we cannot undo: nothing to rebuild from
    }

    final params = _params(dict, filters.length - 1);
    int param(String key, int fallback) => _int(params?[key]) ?? fallback;
    bool flag(String key) =>
        cos.resolve(params?[key]) == const CosBoolean(true);

    final columns = param('Columns', 1728);
    if (columns <= 0) return null;
    final blackIs1 = flag('BlackIs1');
    final decoder = CcittDecoder(
      data: encoded,
      k: param('K', 0),
      columns: columns,
      // A consumer reads /Height rows; anything after them is never drawn,
      // so trailing junk past the last row is not damage.
      rows: height,
      blackIs1: blackIs1,
      byteAlign: flag('EncodedByteAlign'),
    );
    final Uint8List pixels;
    try {
      pixels = decoder.decode();
    } on Object {
      return null;
    }
    final PdfImageDamage damage;
    if (decoder.damaged) {
      damage = PdfImageDamage.corrupt;
    } else if (decoder.decodedRows < height) {
      damage = PdfImageDamage.truncated;
    } else {
      return null;
    }

    // The CCITT output *is* the image's sample data, row for row, so storing
    // it verbatim keeps /Decode, /ImageMask and /BlackIs1 polarity exactly as
    // they were. Pad (in the fill's white) if /Columns fell short of /Width.
    final needed = ((width + 7) >> 3) * height;
    var samples = pixels;
    if (samples.length < needed) {
      samples = Uint8List(needed)
        ..fillRange(0, needed, blackIs1 ? 0x00 : 0xFF)
        ..setRange(0, pixels.length, pixels);
    }
    final payload =
        Uint8List.fromList(const ZLibEncoder().encodeBytes(samples, level: 6));

    final rebuilt = CosDictionary();
    for (final MapEntry(:key, :value) in dict.entries.entries) {
      if (const {
        'Filter',
        'DecodeParms',
        'DP',
        'Length',
        'F',
        'FFilter',
        'FDecodeParms',
        'DL',
      }.contains(key)) {
        continue;
      }
      rebuilt[key] = value;
    }
    rebuilt['Filter'] = const CosName('FlateDecode');
    rebuilt['Length'] = CosInteger(payload.length);
    return _DamagedImage(
      reference: reference,
      replacement: CosStream(rebuilt, payload),
      width: width,
      height: height,
      filter: codec == 'CCF' ? 'CCITTFaxDecode' : codec,
      damage: damage,
    );
  }

  List<String> _names(CosObject? filter) {
    if (filter is CosName) return [filter.value];
    if (filter is CosArray) {
      return [
        for (final item in filter.items)
          if (cos.resolve(item) case CosName(:final value)) value,
      ];
    }
    return const [];
  }

  CosDictionary? _params(CosDictionary dict, int index) {
    final params = cos.resolve(dict['DecodeParms'] ?? dict['DP']);
    if (params is CosDictionary) return index == 0 ? params : null;
    if (params is CosArray && index < params.items.length) {
      final entry = cos.resolve(params.items[index]);
      return entry is CosDictionary ? entry : null;
    }
    return null;
  }

  int? _int(CosObject? value) => switch (cos.resolve(value)) {
        CosInteger(:final value) => value,
        CosReal(:final value) when value.isFinite => value.round(),
        _ => null,
      };
}
