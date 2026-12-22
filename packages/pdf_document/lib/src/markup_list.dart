import 'dart:typed_data';

import 'annotation.dart';
import 'annotation_groups.dart';
import 'comments.dart';
import 'csv.dart';
import 'document.dart';
import 'measure.dart';
import 'page.dart';
import 'page_labels.dart';
import 'takeoff.dart';

/// One row of a markups list: a markup on a page with everything a reviewer
/// sorts, filters or exports it by, read out as plain values.
///
/// A row holds no reference to the document, so a list built from one
/// revision stays usable (and cacheable per page) after the next.
///
/// What is a row, and what is not:
///
/// * links, form fields, popups and the other non-markup subtypes are not;
/// * replies and review states are not. They belong to the markup they
///   answer: [replyCount] and [status];
/// * a group (`/RT /Group`) is one row, for its lead markup. See [slots].
class PdfMarkup {
  PdfMarkup._({
    required this.pageIndex,
    required this.slot,
    required this.slots,
    required this.name,
    required this.objectNumber,
    required this.type,
    required this.subject,
    required this.author,
    required this.created,
    required this.modified,
    required this.status,
    required this.color,
    required this.comment,
    required this.measurement,
    required this.isLocked,
    required this.replyCount,
    required this.canSetStatus,
    required String searchText,
  }) : _searchText = searchText;

  /// The zero-based page the markup is on.
  final int pageIndex;

  /// The markup's position in [PdfPage.annotations]: the lead one of a
  /// group.
  final int slot;

  /// Every position this row stands for: just [slot], or all the members of
  /// the group.
  ///
  /// The lead is the member the others point at with /IRT. A value the lead
  /// does not carry (a comment, an author) comes from the first member that
  /// does, and measurements of the same kind and unit add up.
  final List<int> slots;

  /// Its /NM, when it has one.
  final String? name;

  /// The number of its PDF object, or null for one written inline in its
  /// page. Unlike [slot] it stays the same while other markups come and go.
  final int? objectNumber;

  /// What kind of markup this is, as a stable key: the /Subtype, or one of
  /// the finer kinds a reviewer tells apart ([callout], [cloud],
  /// [measurementType]).
  final String type;

  /// The /Subj heading, or null when absent or blank.
  final String? subject;

  /// The /T author, or null when absent or blank.
  final String? author;

  /// The /CreationDate, or null.
  final DateTime? created;

  /// The /M modification date, or null.
  final DateTime? modified;

  /// The newest review state set on the markup's thread, or
  /// [PdfReviewState.none].
  final PdfReviewState status;

  /// The colour the markup shows as, as 0xRRGGBB, or null when it declares
  /// none (most stamps). For a text box this is its border, else its text.
  final int? color;

  /// The /Contents text with line breaks as `\n`, or an empty string.
  final String comment;

  /// The measured value, or null when the markup measures nothing.
  final PdfMarkupMeasurement? measurement;

  /// Whether the file marks it locked or read-only.
  final bool isLocked;

  /// How many replies its thread has.
  final int replyCount;

  /// Whether a review state can be recorded on it. False for an annotation
  /// written inline in its page, which a reply has no way to point at.
  final bool canSetStatus;

  /// The text a search looks in, lower case.
  final String _searchText;

  /// Whether this row stands for several grouped markups.
  bool get isGroup => slots.length > 1;

  /// Whether [index] on [page] is this row's markup or a group member.
  bool covers(int page, int index) =>
      page == pageIndex && slots.contains(index);

  /// The [type] of a text box with a leader line.
  static const callout = 'Callout';

  /// The [type] of a revision cloud.
  static const cloud = 'Cloud';

  /// The [type] of a [kind] measurement.
  static String measurementType(PdfMeasurementKind kind) =>
      'Measure.${kind.name}';

  /// The measurement kind [type] names, or null for any other type.
  static PdfMeasurementKind? measurementKindOf(String type) {
    for (final kind in PdfMeasurementKind.values) {
      if (measurementType(kind) == type) return kind;
    }
    return null;
  }

  /// The subtypes that are not markups (§12.5.6.2, Table 171), so never
  /// rows.
  static const _notMarkups = {
    '',
    'Link',
    'Popup',
    'Widget',
    'Screen',
    'Movie',
    'PrinterMark',
    'TrapNet',
    'Watermark',
    '3D',
    'RichMedia',
  };

  /// The rows of one page, in /Annots order.
  static List<PdfMarkup> onPage(PdfPage page, int pageIndex) {
    final annotations = page.annotations;
    if (annotations.every((a) => _notMarkups.contains(a.subtype))) {
      return const [];
    }
    final document = page.document;
    // A reply whose parent is gone is the root of its own thread, so it
    // still gets a row rather than vanishing from the register.
    final threads = <Object, PdfCommentThread>{
      for (final thread
          in PdfCommentThread.forAnnotations(document, annotations))
        thread.root.annotation.dict: thread,
    };
    final groups = PdfAnnotationGroups.ofPage(page);
    final rows = <PdfMarkup>[];
    final seen = <int>{};
    for (var i = 0; i < annotations.length; i++) {
      if (_notMarkups.contains(annotations[i].subtype)) continue;
      if (!threads.containsKey(annotations[i].dict)) continue;
      if (seen.contains(i)) continue;
      final slots = [
        for (final slot in groups.slotsFor(i))
          if (!_notMarkups.contains(annotations[slot].subtype)) slot,
      ];
      seen.addAll(slots);
      final lead = slots.firstWhere(
          (slot) => annotations[slot].replyType != 'Group',
          orElse: () => i);
      rows.add(_row(pageIndex, lead, slots, annotations, threads));
    }
    return rows;
  }

  /// Every row in [document], page by page. An editor that keeps a list up
  /// to date should cache [onPage] per page instead.
  static List<PdfMarkup> of(PdfDocument document) {
    final pages = document.pages;
    return [
      for (var i = 0; i < pages.length; i++) ...onPage(pages[i], i),
    ];
  }

  static PdfMarkup _row(int pageIndex, int lead, List<int> slots,
      List<PdfAnnotation> annotations, Map<Object, PdfCommentThread> threads) {
    final members = [
      annotations[lead],
      for (final slot in slots)
        if (slot != lead) annotations[slot],
    ];
    T? first<T>(T? Function(PdfAnnotation) read) {
      for (final member in members) {
        final value = read(member);
        if (value != null) return value;
      }
      return null;
    }

    var replies = 0;
    PdfReviewStateEntry? state;
    final search = StringBuffer();
    for (final member in members) {
      final thread = threads[member.dict];
      if (thread == null) continue;
      replies += thread.replyCount;
      for (final comment in thread.comments) {
        search
          ..write(comment.text)
          ..write('\n');
      }
      final entry = thread.state;
      if (entry == null) continue;
      if (state == null ||
          (entry.at != null &&
              (state.at == null || entry.at!.isAfter(state.at!)))) {
        state = entry;
      }
    }
    final annotation = members.first;
    final reference = annotation.document.cos.referenceTo(annotation.dict);
    final subject = first((a) => _text(a.subject));
    final author = first((a) => _text(a.author));
    final measurement = PdfMarkupMeasurement._of(members);
    search
      ..write(subject ?? '')
      ..write('\n')
      ..write(author ?? '')
      ..write('\n')
      ..write(measurement?.text ?? '');
    return PdfMarkup._(
      pageIndex: pageIndex,
      slot: lead,
      slots: List.unmodifiable(slots),
      name: annotation.name,
      objectNumber: reference?.objectNumber,
      type: _typeOf(annotation),
      subject: subject,
      author: author,
      created: annotation.creationDate,
      modified: annotation.modificationDate,
      status: state?.state ?? PdfReviewState.none,
      color: first(_colorOf),
      comment: _lines(first((a) => _text(a.contents)) ?? ''),
      measurement: measurement,
      isLocked: members.any((a) => a.isLocked || a.isReadOnly),
      replyCount: replies,
      canSetStatus: reference != null,
      searchText: search.toString().toLowerCase(),
    );
  }

  static String _typeOf(PdfAnnotation annotation) {
    final kind = annotation.measurementKind;
    if (kind != null) return measurementType(kind);
    if (annotation.isCallout) return callout;
    if (annotation.hasCloudyBorder &&
        const {'Square', 'Circle', 'Polygon'}.contains(annotation.subtype)) {
      return cloud;
    }
    return annotation.subtype;
  }

  static int? _colorOf(PdfAnnotation annotation) {
    if (annotation.subtype != 'FreeText') return annotation.color;
    // /C is a text box's fill, so it says nothing about how it reads
    final style = annotation.freeTextStyle;
    return style == null
        ? annotation.color
        : (style.borderColor ?? style.color);
  }

  static String? _text(String? value) {
    final text = value?.trim();
    return text == null || text.isEmpty ? null : text;
  }

  static String _lines(String text) =>
      text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
}

/// What a markup measures: the number and its unit apart, so a spreadsheet
/// can add them up, and the text the drawing shows.
class PdfMarkupMeasurement {
  const PdfMarkupMeasurement({
    required this.kind,
    required this.value,
    required this.unit,
    required this.text,
  });

  final PdfMeasurementKind kind;

  /// The number, or null when the user wrote a value with none in it
  /// (`TYP.`).
  final double? value;

  /// The unit (`m`, `m²`, `°`), empty for a count.
  final String unit;

  /// The value as the drawing shows it.
  final String text;

  static PdfMarkupMeasurement? _of(List<PdfAnnotation> members) {
    PdfAnnotation? source;
    PdfMeasurementResult? first;
    PdfTakeoffGroup? total;
    for (final member in members) {
      final result = member.measurementResult;
      if (result == null) continue;
      if (first == null) {
        source = member;
        first = result;
      } else if (result.kind != first.kind || result.unit != first.unit) {
        continue; // a length and an area do not add up; the lead one stands
      }
      total ??= PdfTakeoffGroup(label: '', kind: first.kind, unit: first.unit);
      total
        ..total += result.value
        ..count += result.count;
    }
    if (first == null) return null;
    if (total!.count > 1) {
      return PdfMarkupMeasurement(
        kind: first.kind,
        value: total.total,
        unit: first.unit,
        text: total.formattedTotal(source!.measure),
      );
    }
    final number =
        first.isCustom ? pdfParseMeasurementValue(first.text).$1 : first.value;
    return PdfMarkupMeasurement(
      kind: first.kind,
      value: number,
      unit: number == null ? '' : first.unit,
      text: first.text,
    );
  }

  /// What the value measures (count, length, area, volume, angle), for
  /// sorting lengths among lengths.
  int get _dimension => switch (kind) {
        PdfMeasurementKind.count => 0,
        PdfMeasurementKind.distance ||
        PdfMeasurementKind.perimeter ||
        PdfMeasurementKind.arc =>
          1,
        PdfMeasurementKind.area || PdfMeasurementKind.areaCutout => 2,
        PdfMeasurementKind.volume => 3,
        PdfMeasurementKind.angle || PdfMeasurementKind.slope => 4,
      };

  /// The value in metres (squared, cubed), so 900 mm sorts below 1 m. An
  /// unknown unit keeps its number.
  double get _comparable {
    final base = unit
        .toLowerCase()
        .replaceAll(RegExp(r'[²³23.\s]'), '')
        .replaceFirst(RegExp('^(sq|cu)'), '');
    final metres = switch (base) {
      'mm' => 0.001,
      'cm' => 0.01,
      'm' => 1.0,
      'km' => 1000.0,
      'in' || '"' => 0.0254,
      'ft' || "'" => 0.3048,
      'yd' => 0.9144,
      'mi' => 1609.344,
      _ => 1.0,
    };
    var factor = 1.0;
    final power = _dimension >= 1 && _dimension <= 3 ? _dimension : 0;
    for (var i = 0; i < power; i++) {
      factor *= metres;
    }
    return value! * factor;
  }

  /// Orders by what is measured, then by size. Both need a
  /// [value].
  static int _compare(PdfMarkupMeasurement a, PdfMarkupMeasurement b) {
    final byKind = a._dimension.compareTo(b._dimension);
    return byKind != 0 ? byKind : a._comparable.compareTo(b._comparable);
  }
}

/// The columns of a markups list.
enum PdfMarkupColumn {
  type,
  subject,
  page,
  pageLabel,
  comment,
  author,
  status,
  measurement,
  color,
  replies,
  locked,
  created,
  modified,
}

/// Which markups to show. Each axis matches any of its values, an empty one
/// matches everything, and the axes narrow each other.
class PdfMarkupFilter {
  const PdfMarkupFilter({
    this.query = '',
    this.types = const {},
    this.authors = const {},
    this.statuses = const {},
    this.pages = const {},
    this.colors = const {},
  });

  /// Words to find, in any order and any case, in the comment, subject,
  /// author, measurement, replies and the type and status names.
  final String query;

  /// [PdfMarkup.type]s to keep.
  final Set<String> types;

  /// Authors to keep; null keeps the markups with none.
  final Set<String?> authors;

  final Set<PdfReviewState> statuses;

  /// Zero-based page indices to keep.
  final Set<int> pages;

  /// 0xRRGGBB colours to keep; null keeps the markups with none.
  final Set<int?> colors;

  /// Whether a value filter is on (the [query] aside).
  bool get hasValues =>
      types.isNotEmpty ||
      authors.isNotEmpty ||
      statuses.isNotEmpty ||
      pages.isNotEmpty ||
      colors.isNotEmpty;

  /// Whether this keeps everything.
  bool get isEmpty => !hasValues && query.trim().isEmpty;

  PdfMarkupFilter copyWith({
    String? query,
    Set<String>? types,
    Set<String?>? authors,
    Set<PdfReviewState>? statuses,
    Set<int>? pages,
    Set<int?>? colors,
  }) =>
      PdfMarkupFilter(
        query: query ?? this.query,
        types: types ?? this.types,
        authors: authors ?? this.authors,
        statuses: statuses ?? this.statuses,
        pages: pages ?? this.pages,
        colors: colors ?? this.colors,
      );

  /// The rows of [markups] this keeps, in order. [names] supplies the
  /// visible type and status names the [query] also looks in.
  List<PdfMarkup> apply(Iterable<PdfMarkup> markups,
      {PdfMarkupNames names = const PdfMarkupNames()}) {
    final words = query
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .toList();
    final namesByType = <String, String>{};
    bool matches(PdfMarkup markup) {
      if (types.isNotEmpty && !types.contains(markup.type)) return false;
      if (authors.isNotEmpty && !authors.contains(markup.author)) return false;
      if (statuses.isNotEmpty && !statuses.contains(markup.status)) {
        return false;
      }
      if (pages.isNotEmpty && !pages.contains(markup.pageIndex)) return false;
      if (colors.isNotEmpty && !colors.contains(markup.color)) return false;
      if (words.isEmpty) return true;
      final type =
          namesByType[markup.type] ??= names.type(markup.type).toLowerCase();
      final status = names.status(markup.status).toLowerCase();
      return words.every((word) =>
          markup._searchText.contains(word) ||
          type.contains(word) ||
          status.contains(word));
    }

    return [
      for (final markup in markups)
        if (matches(markup)) markup,
    ];
  }
}

/// The visible names of a markups list's coded values. The defaults are the
/// PDF names; an app passes its own language.
class PdfMarkupNames {
  const PdfMarkupNames({
    this.type = _same,
    this.status = _statusName,
    this.column = _columnName,
    this.valueColumn = 'Value',
    this.unitColumn = 'Unit',
  });

  final String Function(String type) type;

  /// A state's name, or an empty string for [PdfReviewState.none].
  final String Function(PdfReviewState status) status;

  final String Function(PdfMarkupColumn column) column;

  /// The headings of the two numeric columns a measurement exports as.
  final String valueColumn;
  final String unitColumn;

  static String _same(String value) => value;
  static String _statusName(PdfReviewState status) =>
      status == PdfReviewState.none ? '' : status.pdfName;
  static String _columnName(PdfMarkupColumn column) => column.name;
}

/// The order of a markups list.
class PdfMarkupSort {
  const PdfMarkupSort(this.column, {this.ascending = true});

  final PdfMarkupColumn column;
  final bool ascending;

  /// The order after [column]'s heading is chosen: reversed when it already
  /// sorts the list, else ascending.
  PdfMarkupSort toggled(PdfMarkupColumn column) =>
      PdfMarkupSort(column, ascending: column != this.column || !ascending);

  /// [markups] sorted. Numbers and dates compare as such, text ignores case
  /// and reads digits as numbers (`Detail 2` before `Detail 10`), rows with
  /// nothing in the column go last whichever way it runs, and ties stay in
  /// document order.
  List<PdfMarkup> apply(Iterable<PdfMarkup> markups,
      {PdfMarkupNames names = const PdfMarkupNames(),
      PdfPageLabels labels = const PdfPageLabels([])}) {
    final typeNames = <String, String>{};
    Object? key(PdfMarkup m) => switch (column) {
          PdfMarkupColumn.type =>
            _TextKey(typeNames[m.type] ??= names.type(m.type)),
          PdfMarkupColumn.subject => _TextKey.of(m.subject),
          PdfMarkupColumn.page => m.pageIndex,
          PdfMarkupColumn.pageLabel => _TextKey(labels.labelFor(m.pageIndex)),
          PdfMarkupColumn.comment => _TextKey.of(m.comment),
          PdfMarkupColumn.author => _TextKey.of(m.author),
          PdfMarkupColumn.status =>
            m.status == PdfReviewState.none ? null : m.status.index,
          PdfMarkupColumn.measurement =>
            m.measurement?.value == null ? null : m.measurement,
          PdfMarkupColumn.color => m.color == null ? null : _hueKey(m.color!),
          PdfMarkupColumn.replies => m.replyCount == 0 ? null : m.replyCount,
          PdfMarkupColumn.locked => m.isLocked ? 0 : null,
          PdfMarkupColumn.created => m.created,
          PdfMarkupColumn.modified => m.modified,
        };
    final keyed = [
      for (final (i, markup) in markups.indexed) (i, key(markup), markup),
    ];
    int compare(Object a, Object b) => switch (a) {
          num() => a.compareTo(b as num),
          DateTime() => a.compareTo(b as DateTime),
          PdfMarkupMeasurement() =>
            PdfMarkupMeasurement._compare(a, b as PdfMarkupMeasurement),
          _ => (a as _TextKey).compareTo(b as _TextKey),
        };
    keyed.sort((a, b) {
      final (ia, ka, ma) = a;
      final (ib, kb, mb) = b;
      if (ka == null || kb == null) {
        if (ka != null) return -1;
        if (kb != null) return 1;
      } else {
        final order = compare(ka, kb);
        if (order != 0) return ascending ? order : -order;
      }
      final byPage = ma.pageIndex.compareTo(mb.pageIndex);
      return byPage != 0 ? byPage : ia.compareTo(ib);
    });
    return [for (final (_, _, markup) in keyed) markup];
  }

  /// Colours in hue order with the greys first, so like sits by like.
  static double _hueKey(int rgb) {
    final r = (rgb >> 16) & 0xFF, g = (rgb >> 8) & 0xFF, b = rgb & 0xFF;
    final max = [r, g, b].reduce((x, y) => x > y ? x : y);
    final min = [r, g, b].reduce((x, y) => x < y ? x : y);
    final chroma = max - min;
    if (chroma < 12) return -1000.0 + max;
    final hue = max == r
        ? ((g - b) / chroma) % 6
        : max == g
            ? (b - r) / chroma + 2
            : (r - g) / chroma + 4;
    // whole hue steps first, then dark to light inside one
    return (hue * 10).roundToDouble() * 1000 + max;
  }
}

/// Text split into words and numbers, compared piece by piece.
class _TextKey implements Comparable<_TextKey> {
  _TextKey(String text)
      : parts = [
          for (final match in _pieces.allMatches(text.trim().toLowerCase()))
            // a longer run of digits than an int holds compares as text
            int.tryParse(match[0]!) ?? match[0]!,
        ];

  static _TextKey? of(String? text) =>
      text == null || text.trim().isEmpty ? null : _TextKey(text);

  static final RegExp _pieces = RegExp(r'\d{1,15}|\D+');

  final List<Object> parts;

  @override
  int compareTo(_TextKey other) {
    final count =
        parts.length < other.parts.length ? parts.length : other.parts.length;
    for (var i = 0; i < count; i++) {
      final a = parts[i], b = other.parts[i];
      final order = switch ((a, b)) {
        (final int a, final int b) => a.compareTo(b),
        (int(), _) => -1,
        (_, int()) => 1,
        _ => (a as String).compareTo(b as String),
      };
      if (order != 0) return order;
    }
    return parts.length.compareTo(other.parts.length);
  }
}

/// [markups] as a CSV file ([pdfEncodeCsv]), one row each in the given
/// order, with a heading row and the given [columns].
///
/// A measurement takes three columns: the text on the drawing, then the
/// number and its unit apart.
Uint8List pdfMarkupsCsv(
  Iterable<PdfMarkup> markups, {
  required List<PdfMarkupColumn> columns,
  PdfMarkupNames names = const PdfMarkupNames(),
  PdfPageLabels labels = const PdfPageLabels([]),
}) =>
    pdfEncodeCsv([
      [
        for (final column in columns) ...[
          names.column(column),
          if (column == PdfMarkupColumn.measurement) ...[
            names.valueColumn,
            names.unitColumn,
          ],
        ],
      ],
      for (final markup in markups)
        [
          for (final column in columns)
            ...switch (column) {
              PdfMarkupColumn.type => [names.type(markup.type)],
              PdfMarkupColumn.subject => [markup.subject],
              PdfMarkupColumn.page => [markup.pageIndex + 1],
              PdfMarkupColumn.pageLabel => [labels.labelFor(markup.pageIndex)],
              PdfMarkupColumn.comment => [markup.comment],
              PdfMarkupColumn.author => [markup.author],
              PdfMarkupColumn.status => [names.status(markup.status)],
              PdfMarkupColumn.measurement => [
                  markup.measurement?.text,
                  markup.measurement?.value,
                  markup.measurement?.unit,
                ],
              PdfMarkupColumn.color => [
                  if (markup.color case final color?)
                    pdfMarkupColorCode(color)
                  else
                    null,
                ],
              PdfMarkupColumn.replies => [markup.replyCount],
              PdfMarkupColumn.locked => [markup.isLocked],
              PdfMarkupColumn.created => [markup.created],
              PdfMarkupColumn.modified => [markup.modified],
            },
        ],
    ]);

/// A 0xRRGGBB colour as `#RRGGBB`.
String pdfMarkupColorCode(int rgb) =>
    '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
