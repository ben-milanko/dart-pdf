// PNG requires one continuous zlib stream across all IDAT chunks.
export 'export_zlib_stub.dart'
    if (dart.library.io) 'export_zlib_io.dart'
    if (dart.library.js_interop) 'export_zlib_web.dart';
