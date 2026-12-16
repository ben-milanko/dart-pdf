/// Platform-keychain stores for `dart_pdf_editor`.
///
/// [SecureIdentityStore] keeps one-tap signing identities (their private
/// keys included) and [SecureFormSecretStore] keeps password-field values,
/// both through `flutter_secure_storage`. They live outside
/// `dart_pdf_editor` so an app that never signs or fills password fields does
/// not pull in `flutter_secure_storage` and its native backends - on Linux,
/// `libsecret` at build time and at run time.
///
/// Pass them where the editor takes a `PdfIdentityStore` or
/// `PdfFormSecretStore`:
///
/// ```dart
/// showCreateSigningIdentityDialog(context, store: SecureIdentityStore());
/// PdfEditingController(bytes, formSecretStore: SecureFormSecretStore());
/// ```
library;

export 'src/secure_form_secret_store.dart';
export 'src/secure_identity_store.dart';
