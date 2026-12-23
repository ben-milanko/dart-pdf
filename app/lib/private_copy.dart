// Reads (and removes) the private copy the Android runner makes of a shared or
// picked file. A conditional export keeps `file_io.dart` compiling on the web,
// which has no filesystem and never makes one.
export 'private_copy_stub.dart' if (dart.library.io) 'private_copy_io.dart';
