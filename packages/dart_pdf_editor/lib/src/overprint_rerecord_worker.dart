/// Re-records one page with a denser overprint colorant grid, off the UI
/// isolate where the platform has isolates and inline on the web.
library;

import 'dart:typed_data';

import 'package:pdf_document/pdf_document.dart';
import 'package:pdf_graphics/pdf_graphics.dart';

import 'overprint_rerecord_worker_native.dart'
    if (dart.library.js_interop) 'overprint_rerecord_worker_stub.dart'
    as platform;

/// What [recordOverprintPage] records: a page of a whole, unencrypted revision
/// and the options its scene was first recorded with.
typedef PdfOverprintRerecordRequest = ({
  List<int>? populatedRanges,
  int pageIndex,
  int maxDimension,
  bool annotations,
  Set<String> hiddenSubtypes,
  double? decodeRatio,
});

/// The serialized commands of the requested page of [bytes], or null when the
/// page is gone or its commands cannot be serialized.
Future<Uint8List?> recordOverprintPageOffThread(
  Uint8List bytes,
  PdfOverprintRerecordRequest request,
) =>
    platform.recordOverprintPageOffThread(bytes, request);

/// The synchronous page walk behind [recordOverprintPageOffThread].
Uint8List? recordOverprintPage(
  Uint8List bytes,
  PdfOverprintRerecordRequest request,
) {
  final document =
      PdfDocument.open(bytes, populatedRanges: request.populatedRanges);
  if (request.pageIndex >= document.pageCount) return null;
  final page = document.page(request.pageIndex);
  final recorder = RecordingPdfDevice();
  final interpreter = PdfInterpreter(
    cos: document.cos,
    device: ClipCompactingPdfDevice.wrap(recorder, cropBox: page.cropBox),
    overprintMaxDimension: request.maxDimension,
  )..drawPageContent(page, page.contentBytes());
  if (request.annotations) {
    interpreter.drawAnnotations(page, skipSubtypes: request.hiddenSubtypes);
  }
  return serializeCommands(
    recorder.commands,
    cos: document.cos,
    decodeImages: true,
    maxImagePixelRatio: request.decodeRatio,
    pageRasterPixels: pdfPageRasterPixels(page.cropBox, request.decodeRatio),
  );
}
