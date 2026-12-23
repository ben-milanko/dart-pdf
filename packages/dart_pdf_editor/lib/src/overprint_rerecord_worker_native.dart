import 'dart:isolate';
import 'dart:typed_data';

import 'overprint_rerecord_worker.dart';

Future<Uint8List?> recordOverprintPageOffThread(
  Uint8List bytes,
  PdfOverprintRerecordRequest request,
) {
  final source = TransferableTypedData.fromList([bytes]);
  return Isolate.run(
    () => recordOverprintPage(source.materialize().asUint8List(), request),
    debugName: 'PDF overprint re-record',
  );
}
