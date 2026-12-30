import 'dart:typed_data';

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:material_ui/material_ui.dart';

import 'file_io.dart';
import 'l10n/app_l10n.dart';

/// A document to compare: its current bytes and the name it is known by.
typedef ComparedDocument = ({String title, Uint8List bytes});

/// Asks what to compare the document being read with: one of the [open]
/// documents, or a file. With nothing else open it goes straight to the file
/// picker. Null when the reader backs out.
Future<ComparedDocument?> chooseComparedDocument(
    BuildContext context, List<ComparedDocument> open) async {
  final label = appL10n(context).fileTypePdf;
  if (open.isNotEmpty) {
    final chosen = await showPdfDialog<Object>(
      context: context,
      builder: (context) => _CompareWithDialog(open: open),
    );
    if (chosen == null) return null;
    if (chosen is ComparedDocument) return chosen;
  }
  final file = await pickPdf(label);
  return file == null ? null : (title: file.name, bytes: file.bytes);
}

class _CompareWithDialog extends StatelessWidget {
  const _CompareWithDialog({required this.open});

  final List<ComparedDocument> open;

  @override
  Widget build(BuildContext context) {
    final l10n = appL10n(context);
    return SimpleDialog(
      key: const ValueKey('compare-with-dialog'),
      title: Text(l10n.editorMenuCompareWith),
      children: [
        for (final (i, document) in open.indexed)
          ListTile(
            key: ValueKey('compare-with-open-$i'),
            contentPadding: const EdgeInsets.symmetric(horizontal: 24),
            leading: const PdfIcon(Icons.description_outlined),
            title: Text(document.title,
                maxLines: 2, overflow: TextOverflow.ellipsis),
            onTap: () => Navigator.of(context).pop(document),
          ),
        const Divider(),
        ListTile(
          key: const ValueKey('compare-with-file'),
          contentPadding: const EdgeInsets.symmetric(horizontal: 24),
          leading: const PdfIcon(Icons.folder_open_outlined),
          title: Text(l10n.imageSourceChooseFile),
          onTap: () => Navigator.of(context).pop(true),
        ),
      ],
    );
  }
}

/// Which of two documents is the older, and how to show them first.
class ComparisonSetup {
  ComparisonSetup._(this.before, this.after, this.overlay);

  /// Opens both, so a file that is not a PDF fails here and not in the tab.
  ///
  /// The documents' own dates decide which is the older. Without dates that
  /// differ, [current] - the one being read - is taken to be the newer: the
  /// usual question is what changed in the revision that just arrived.
  factory ComparisonSetup.of(ComparedDocument current, ComparedDocument other) {
    final mine = PdfDocument.open(current.bytes);
    final theirs = PdfDocument.open(other.bytes);
    if (theirs.pageCount == 0) throw const FormatException('no pages');
    var newer = true;
    // A replot gets a new creation date. The modification date comes second,
    // since adding a note to an old drawing changes it too.
    for (final key in const ['CreationDate', 'ModDate']) {
      final a = parsePdfDate(mine.info[key]),
          b = parsePdfDate(theirs.info[key]);
      if (a == null || b == null || a == b) continue;
      newer = a.isAfter(b);
      break;
    }
    // Sheets of A3 and over are drawings, which are read on top of each other.
    final paper = mine.page(0).cropBox;
    final large = paper.width > 1100 || paper.height > 1100;
    return ComparisonSetup._(
        newer ? other : current, newer ? current : other, large);
  }

  final ComparedDocument before;
  final ComparedDocument after;

  /// Whether the overlay is the better first view.
  final bool overlay;
}

final _pdfDate = RegExp(r"^D?:?(\d{4})(\d{2})?(\d{2})?(\d{2})?(\d{2})?(\d{2})?"
    r"(?:([+\-Z])(\d{2})?'?(\d{2})?)?");

/// The time in a PDF date string such as `D:20260131093000+10'00'`, or null.
@visibleForTesting
DateTime? parsePdfDate(String? value) {
  final m = value == null ? null : _pdfDate.firstMatch(value.trim());
  if (m == null) return null;
  int part(int i, [int otherwise = 0]) => int.parse(m[i] ?? '$otherwise');
  final time =
      DateTime.utc(part(1), part(2, 1), part(3, 1), part(4), part(5), part(6));
  final offset = Duration(hours: part(8), minutes: part(9));
  return switch (m[7]) {
    '+' => time.subtract(offset),
    '-' => time.add(offset),
    _ => time,
  };
}
