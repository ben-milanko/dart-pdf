import 'scanned_document.dart';

/// The web build (and any platform without `dart:io`) has no device document
/// scanner, so the "Scan to new document" / "Insert scan" menu entries are
/// hidden.
bool get documentScanSupported => false;

/// No scanner on this platform - always null.
Future<ScannedDocument?> scanDocumentToPdf() async => null;
