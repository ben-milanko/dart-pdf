# 2026-12-02 - Secure stores move to `dart_pdf_editor_secure_storage`

Issue #1340: `dart_pdf_editor` depended on `flutter_secure_storage`, so every
app that used it got `flutter_secure_storage_linux`, whose CMake does
`pkg_check_modules(LIBSECRET REQUIRED libsecret-1>=0.18.4)` and whose plugin
links `libsecret-1.so.0`. A Linux app that only showed `PdfViewer` needed the
libsecret headers to build and libsecret at run time (in a Flatpak/Snap, from
the runtime), for a feature it never used. The only users were
`SecureIdentityStore` and `SecureFormSecretStore`, which nothing in the package
constructs - the host passes them in.

## Shape

Same move as the editor assets (#459, 2026-07-22-optional-editor-assets-package):
a native plugin is linked into every app that depends on its package, so the
only way to make it opt-in is to keep it out of the always-depended-on package.

- `packages/dart_pdf_editor_secure_storage` (0.1.0, versioned on its own like
  `dart_pdf_tabs`) holds `SecureIdentityStore` and `SecureFormSecretStore`,
  unchanged - same constructors, key prefixes and index layout, so existing
  keychain entries still load. Depends on `dart_pdf_editor` (one-way),
  `pdf_document` (for `PdfSigningIdentity`) and `flutter_secure_storage`.
- `dart_pdf_editor` keeps `PdfIdentityStore`, `PdfFormSecretStore`,
  `InMemoryIdentityStore`, `InMemoryFormSecretStore` and
  `pdfFormSecretDocumentId`, and no longer lists `flutter_secure_storage`.
  Breaking for anyone who constructed a `Secure*Store`: add the companion and
  its import. Changelog entry under `## Unreleased`.
- The app and the example depend on the companion; the
  `SecureFormSecretStore` round-trip test moved there, joined by a
  `SecureIdentityStore` round trip and a shared-keychain no-collision check.

## Verified

A fresh `flutter create --platforms linux` app depending only on
`dart_pdf_editor` (path overrides) and showing a `PdfViewer`, on a host with
`libgtk-3-dev` but no libsecret or jsoncpp:

- before: `flutter build linux` fails at CMake, `libsecret-1>=0.18.4` not found;
- after: builds; the bundle's plugins are `liburl_launcher_linux_plugin.so`
  and `libdartjni.so`, and `ldd` finds no libsecret in any of them or the
  binary.

## Guard

CI's `print-plugin-registration` linux job builds exactly such a fresh host
(`tool/test_print_plugin.sh`: `dart_pdf_editor` + `dart_pdf_printing`). It
installed `libsecret-1-dev libjsoncpp-dev` "because dart_pdf_editor includes
secure storage"; both are gone now (the printing plugin links GTK only), so a
dependency that brings libsecret back into the core package fails that job at
CMake. The app's own Linux jobs, storeflight, Flatpak and Snap keep libsecret
because the app still uses the secure stores.

## Releasing

Added to `tool/release.sh`, `release-pub-tags.yml`, `publish-pub.yml`,
`doc/releasing.md` and `doc/RELEASING-packages.md`; CI runs its tests. Like
`dart_pdf_tabs`, its first publish has to be manual (pub.dev's Admin page only
exists after that), and it has to publish together with the `dart_pdf_editor`
release that drops the classes - against 16.3.0 its exports would clash with
the editor's own `Secure*Store`s. The lockstep check will move its
`dart_pdf_editor` floor to that release.
