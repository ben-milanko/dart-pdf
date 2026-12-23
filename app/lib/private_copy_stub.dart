import 'dart:typed_data';

/// Never reached: only the Android runner makes private copies.
Future<Uint8List> takePrivateCopy(String path) =>
    throw UnsupportedError('No filesystem on this platform');
