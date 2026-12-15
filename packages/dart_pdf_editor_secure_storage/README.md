# dart_pdf_editor_secure_storage

Platform-keychain stores for
[`dart_pdf_editor`](https://pub.dev/packages/dart_pdf_editor), built on
[`flutter_secure_storage`](https://pub.dev/packages/flutter_secure_storage):

- `SecureIdentityStore` implements `PdfIdentityStore` and keeps one-tap
  signing identities, private keys included, in the Keychain (iOS/macOS),
  Keystore (Android), DPAPI (Windows) or Secret Service (Linux).
- `SecureFormSecretStore` implements `PdfFormSecretStore` and keeps
  password-field values, which ISO 32000 §12.7.4.3 says a reader must never
  write into the PDF, per document and per field.

## Why it is a separate package

`dart_pdf_editor` only defines the store interfaces and in-memory
implementations. The keychain backends live here so that an app that only
views PDFs does not ship `flutter_secure_storage`'s native plugins. On Linux,
`flutter_secure_storage_linux` needs the `libsecret-1` development headers to
build and links `libsecret-1.so.0` at run time (in a Flatpak or Snap, that
means the runtime must provide it). Without this package neither is needed.

## Usage

```sh
flutter pub add dart_pdf_editor dart_pdf_editor_secure_storage
```

```dart
import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:dart_pdf_editor_secure_storage/dart_pdf_editor_secure_storage.dart';

// Signing identities created from the "Create signing identity" dialog.
final identity = await showCreateSigningIdentityDialog(
  context,
  store: SecureIdentityStore(),
);

// Password-field values restored when the same document is reopened.
final controller = PdfEditingController(
  bytes,
  formSecretStore: SecureFormSecretStore(),
);
```

Both constructors take an optional `FlutterSecureStorage` (to pass platform
options) and a `keyPrefix` namespace, so their entries do not collide with
each other or with the app's own.

On the web, `flutter_secure_storage` keeps its key next to the data in browser
storage, so the values are not actually secret there. Use
`InMemoryFormSecretStore` (from `dart_pdf_editor`) on the web instead.

## Linux setup

Install the `libsecret` headers to build, for example on Debian/Ubuntu:

```sh
sudo apt-get install libsecret-1-dev
```

A sandboxed build needs access to the Secret Service, for example
`--talk-name=org.freedesktop.secrets` in a Flatpak manifest.
