// ignore_for_file: avoid_print

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dart_pdf_cli/dart_pdf_cli.dart';
import 'package:pdf_document/pdf_document.dart';

/// The `dartpdf` commands as a Dart API.
///
///     dart run example/main.dart [file.pdf]
///
/// The same output from a shell, after `dart pub global activate dart_pdf_cli`:
///
///     dartpdf inspect file.pdf
///     dartpdf text file.pdf --pages 1-3
void main(List<String> arguments) {
  final bytes =
      arguments.isEmpty ? samplePdf() : File(arguments.first).readAsBytesSync();
  final document = const DartPdfService().open(bytes);

  const json = JsonEncoder.withIndent('  ');
  print(json.convert(document.inspect()));
  print(json.convert(document.extractText(pages: '1')));
}

/// A one-page PDF to work on; a real app would open a file.
Uint8List samplePdf() {
  final editor = PdfEditor(PdfDocument.open(PdfBlankDocument.create()));
  editor.stampPage(0, (page) {
    page.text('Meeting notes', x: 72, y: 720, size: 24);
    page.text('Extracted by dart_pdf_cli.', x: 72, y: 688, size: 12);
  });
  return editor.save();
}
