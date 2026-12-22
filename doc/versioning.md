# Versioning policy

> **Draft.** Two rules differ from releases up to 16.6.0: new localization
> strings and new enum values each used to force a major version, and 16.4.0
> moved two classes to another package in a minor one.

What a version number promises for the packages published from this repository.
The release steps are in [RELEASING-packages.md](RELEASING-packages.md).

## Two groups

- **Core packages** share one version and are released together: `pdf_cos`,
  `pdf_document`, `pdf_graphics`, `dart_pdf_editor`, `dart_pdf_editor_assets`,
  `pdf_ocr_ondevice`, `pdf_ocr_vlm` and `pdf_test_fixtures`. Upgrade them
  together. A core package can get a new version with no changes of its own.
- **Companion packages** have their own versions, currently `0.x`:
  `dart_pdf_cli`, `dart_pdf_printing`, `dart_pdf_optimizer`, `dart_pdf_tabs`,
  `dart_pdf_editor_secure_storage` and `dart_pdf_editor_flutter_gpu`.

The DartPDF app has its own release cycle. Its version says nothing about the
packages.

## What each number means

Core packages follow [semantic versioning](https://semver.org):

| Release | Can contain |
|---|---|
| Major (`17.0.0`) | Changes that can stop your code compiling, or change a documented default. |
| Minor (`16.7.0`) | New features, deprecations, and a higher minimum Flutter or Dart version. |
| Patch (`16.6.1`) | Bug fixes, performance work and documentation. |

For companion packages below `1.0.0`, a breaking change raises the second
number (`0.2.0`) and everything else raises the third. This matches how `^`
constraints work in pub, so `^0.1.0` never picks up a breaking change.

## What counts as breaking

The public API is everything exported by a library directly under a package's
`lib/`. These are breaking:

- removing or renaming a public name, or changing its type or required
  parameters
- adding a member to a class or interface that hosts are meant to implement
- moving an API to another package
- changing a documented default

These are not breaking:

- anything under `lib/src/` that is not exported
- how pages look, and the exact bytes written. Both change as bugs are fixed;
  compare meaning, not bytes, in your tests
- new strings in the supplied localizations. A localizations class of your own
  will need them, and the migration guide lists them
- new values in an enum such as `PdfEditTool`. Give your switches a default
- anything documented as experimental, or named `debug…`

## Deprecation and migration

- Where possible, an API is marked `@Deprecated`, with its replacement named,
  for at least one minor release before a major release removes it.
- Every major release has a `doc/MIGRATING-X.0.0.md` guide, linked from the
  changelog. Smaller releases get one when an upgrade needs action.
- Breaking changes are marked **BREAKING** in the changelog.

## Support

Fixes go into the latest release. Older major versions are not patched.
