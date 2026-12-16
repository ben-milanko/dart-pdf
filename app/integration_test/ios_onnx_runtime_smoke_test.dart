import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

typedef _GetApiNative = Pointer<Void> Function(Uint32);
typedef _GetVersionNative = Pointer<Uint8> Function();

// These are the first two fields of Microsoft's stable OrtApiBase C ABI.
final class _OrtApiBase extends Struct {
  external Pointer<NativeFunction<_GetApiNative>> getApi;
  external Pointer<NativeFunction<_GetVersionNative>> getVersionString;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('iOS exports the pinned ONNX runtime and OCR C ABI', (_) async {
    final getApiBase = DynamicLibrary.process().lookupFunction<
        Pointer<_OrtApiBase> Function(),
        Pointer<_OrtApiBase> Function()>('OrtGetApiBase');
    final base = getApiBase();
    expect(base, isNot(nullptr));
    final getVersion =
        base.ref.getVersionString.asFunction<Pointer<Uint8> Function()>();
    final version = getVersion();
    expect(version, isNot(nullptr));
    final bytes = <int>[];
    for (var i = 0; i < 32 && version[i] != 0; i++) {
      bytes.add(version[i]);
    }
    expect(String.fromCharCodes(bytes), '1.15.1');

    // The existing Dart FFI plugin requests API version 14.
    final getApi = base.ref.getApi.asFunction<Pointer<Void> Function(int)>();
    expect(getApi(14), isNot(nullptr));
  }, skip: !Platform.isIOS);
}
