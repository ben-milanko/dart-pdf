import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:pdf_cos/pdf_cos.dart';

import 'devtools.dart';

typedef ScanCleanup = Future<void> Function();

/// A successful capture. Cleanup is optional and indexed by capture order.
class ScannedDocument {
  ScannedDocument(this.bytes, [this.pictures = const {}]);

  final Uint8List bytes;
  final Map<int, ScanCleanup> pictures;
}

// Undo followed by another insert can reuse object numbers. Only accept
// those numbers while the inserted revision is still in the byte history.
class _Capture {
  _Capture(this.start, Uint8List bytes)
      : end = bytes.length,
        digest = start == null
            ? null
            : sha256.convert(Uint8List.sublistView(bytes, start));

  final int? start;
  final int end;
  final Digest? digest;
  final pages = <CosReference, ScanCleanup>{};

  bool retainedIn(Uint8List bytes) =>
      start == null ||
      (bytes.length >= end &&
          sha256.convert(Uint8List.sublistView(bytes, start!, end)) == digest);
}

/// Owned by a single tab. No paths go into the PDF or the recovery mirror.
class PendingScans {
  final _captures = <_Capture>[];

  void attach(PdfEditingController session, ScannedDocument scan,
      {int first = 0, int? insertStart}) {
    if (scan.pictures.isEmpty) return;
    try {
      final capture = _Capture(insertStart, session.bytes);
      final doc = session.document;
      for (final entry in scan.pictures.entries) {
        final ref = doc.cos.referenceTo(doc.page(first + entry.key).dict);
        if (ref != null) capture.pages[ref] = entry.value;
      }
      _captures.add(capture);
    } catch (e) {
      _log(e);
    }
  }

  /// Resolve before the save dialog. Edits while the sheet is up belong to a
  /// later revision. Removal, reordering and undo all change page indices.
  ScanCleanup? forSave(PdfEditingController session) {
    if (_captures.isEmpty) return null;
    try {
      final doc = session.document;
      final retained = {
        for (final page in doc.pages) doc.cos.referenceTo(page.dict)
      };
      final pending = [
        for (final capture in _captures)
          if (capture.retainedIn(session.bytes))
            for (final entry in capture.pages.entries)
              if (retained.contains(entry.key)) (capture, entry),
      ];
      return () async {
        for (final (capture, entry) in pending) {
          try {
            await entry.value();
            capture.pages.remove(entry.key);
            if (capture.pages.isEmpty) _captures.remove(capture);
          } catch (e) {
            _log(e);
          }
        }
      };
    } catch (e) {
      _log(e);
      return null;
    }
  }

  void _log(Object error) => AppDevTools.instance
      .addLog('Scan picture cleanup failed: $error', level: DevLogLevel.error);
}
