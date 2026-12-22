# Changelog

## Unreleased

- Add an example that signs with an identity kept in the platform keychain.

## 0.1.0

- Initial release. `SecureIdentityStore` (signing identities) and
  `SecureFormSecretStore` (password-field values) moved here from
  `dart_pdf_editor`, so the editor package no longer depends on
  `flutter_secure_storage`. The classes and their constructors are unchanged.
