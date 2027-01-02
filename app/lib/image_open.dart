import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:pdf_document/pdf_document.dart';

import 'camera_capture.dart';

/// Names select whole-file transport. Only the bytes select conversion.
bool isPictureName(String name) =>
    name.toLowerCase().endsWith('.png') ||
    name.toLowerCase().endsWith('.jpg') ||
    name.toLowerCase().endsWith('.jpeg');

bool isPicture(Uint8List bytes) =>
    bytes.length >= 2 && bytes[0] == 0xff && bytes[1] == 0xd8 ||
    bytes.length >= 4 && ByteData.sublistView(bytes).getUint32(0) == 0x89504e47;

/// Convert a picked image once, before a tab, insert or merge sees its bytes.
Future<Uint8List> pictureToPdf(Uint8List bytes) async {
  final upright = bytes[0] == 0xff ? await uprightJpeg(bytes) : bytes;
  return compute(_wrapPicture, upright, debugLabel: 'Open picture');
}

Uint8List _wrapPicture(Uint8List bytes) {
  final int width, height;
  if (bytes[0] == 0xff) {
    // The embedder passes JPEG through after reading just its dimensions.
    // Reject truncated payloads even when the frame header survived.
    var end = bytes.length - 1;
    while (end > 0 && (bytes[end] != 0xd9 || bytes[end - 1] != 0xff)) {
      end--;
    }
    if (end == 0) throw const FormatException();
    final info = readJpegInfo(bytes);
    width = info.width;
    height = info.height;
  } else {
    // PNG's first chunk is IHDR. Read only the dimensions here so the
    // embedder decodes and deflates the pixels just once.
    final header = ByteData.sublistView(bytes);
    width = header.getUint32(16);
    height = header.getUint32(20);
  }
  final dpi = 72.0 * math.max(1.0, math.max(width, height) / 842);
  return PdfImageDocument.fromImageBytes([bytes], dpi: dpi);
}
