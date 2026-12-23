import 'dart:typed_data';

import 'overprint_rerecord_worker.dart';

Future<Uint8List?> recordOverprintPageOffThread(
  Uint8List bytes,
  PdfOverprintRerecordRequest request,
) async =>
    recordOverprintPage(bytes, request);
