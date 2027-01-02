import 'dart:typed_data';

import 'objects.dart';
import 'serializer.dart';

/// Writes the file-tail framing shared by the from-scratch [CosDocumentBuilder]
/// and the incremental [CosIncrementalUpdater]: the classic cross-reference
/// table (entry encoding plus consecutive-run subsections), the `trailer`
/// dictionary, and the `startxref`/`%%EOF` epilogue.
///
/// From-scratch output is just the incremental case with an empty prefix, a
/// free-list head, and no `/Prev` - so both writers emit the same bytes here.
class CosXrefTableWriter {
  CosXrefTableWriter(this._out)
      : _serializer = CosSerializer(_out, buffered: true);

  final BytesBuilder _out;
  final CosSerializer _serializer;

  static final Uint8List _freeHeadRow =
      Uint8List.fromList('0000000000 65535 f \n'.codeUnits);

  /// Groups sorted object numbers into runs of consecutive numbers, one
  /// cross-reference subsection each. Shared with the xref-stream writer.
  static List<List<int>> runsOf(List<int> sorted) {
    final runs = <List<int>>[];
    for (final number in sorted) {
      if (runs.isEmpty || runs.last.last != number - 1) {
        runs.add([number]);
      } else {
        runs.last.add(number);
      }
    }
    return runs;
  }

  /// Writes `xref` and one subsection per consecutive run of [offsets]. Each
  /// in-use entry is encoded as `NNNNNNNNNN GGGGG n ` (byte offset padded to
  /// ten digits, generation from [generationOf] padded to five). When
  /// [includeFreeHead] is set the object-0 free-list head
  /// (`0000000000 65535 f `) leads the table - required for a from-scratch
  /// file, omitted for an incremental update whose object 0 is already on file.
  void writeTable(
    Map<int, int> offsets,
    int Function(int) generationOf, {
    bool includeFreeHead = false,
  }) {
    final numbers = offsets.keys.toList()..sort();
    if (includeFreeHead) numbers.insert(0, 0);
    _writeText('xref\n');
    for (final run in runsOf(numbers)) {
      _writeText('${run.first} ${run.length}\n');
      final rows = Uint8List(run.length * 20);
      var pos = 0;
      var flushedThrough = 0;
      for (var i = 0; i < run.length; i++) {
        final number = run[i];
        if (includeFreeHead && number == 0) {
          rows.setRange(pos, pos + 20, _freeHeadRow);
          pos += 20;
        } else {
          final offset = offsets[number]!;
          final generation = generationOf(number);
          if (offset >= 0 &&
              offset <= 9999999999 &&
              generation >= 0 &&
              generation <= 99999) {
            _writePaddedDigits(rows, pos + 10, 10, offset);
            rows[pos + 10] = 0x20;
            _writePaddedDigits(rows, pos + 16, 5, generation);
            rows[pos + 16] = 0x20;
            rows[pos + 17] = 0x6E; // n
            rows[pos + 18] = 0x20;
            rows[pos + 19] = 0x0A; // \n
            pos += 20;
          } else {
            if (pos > flushedThrough) {
              _out.add(Uint8List.sublistView(rows, flushedThrough, pos));
            }
            final offsetText = offset.toString().padLeft(10, '0');
            final genText = generation.toString().padLeft(5, '0');
            _writeText('$offsetText $genText n \n');
            flushedThrough = pos;
          }
        }
      }
      if (pos > flushedThrough) {
        _out.add(flushedThrough == 0 && pos == rows.length
            ? rows
            : Uint8List.sublistView(rows, flushedThrough, pos));
      }
    }
  }

  static void _writePaddedDigits(Uint8List buf, int end, int width, int value) {
    var v = value;
    for (var i = end - 1; i >= end - width; i--) {
      buf[i] = 0x30 + (v % 10);
      v ~/= 10;
    }
  }

  /// Writes `trailer` followed by the [trailer] dictionary and a newline. Kept
  /// separate from [writeTable] so the builder can hash the emitted table bytes
  /// into `/ID` before the trailer is composed.
  void writeTrailer(CosDictionary trailer) {
    _serializer
      ..writeText('trailer\n')
      ..writeObject(trailer)
      ..writeByte(0x0A)
      ..flush();
  }

  /// Writes the `startxref`/`%%EOF` epilogue pointing at [xrefOffset] (the
  /// cross-reference offset relative to the `%PDF-` header).
  void writeEpilogue(int xrefOffset) {
    _writeText('startxref\n$xrefOffset\n%%EOF\n');
  }

  void _writeText(String text) => _out.add(text.codeUnits);
}
