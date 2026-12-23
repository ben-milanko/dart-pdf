import 'dart:io';
import 'dart:typed_data';

/// Reads the private copy at [path] whole, then deletes it, whether or not the
/// read worked.
Future<Uint8List> takePrivateCopy(String path) async {
  final file = File(path);
  try {
    return await file.readAsBytes();
  } finally {
    try {
      await file.delete();
    } on FileSystemException {
      // The runner clears leftovers the next time it makes a copy.
    }
  }
}
