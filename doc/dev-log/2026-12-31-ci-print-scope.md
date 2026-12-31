# CI: run the print jobs only for printing changes

The three `Print plugin` jobs still ran on most PRs after
[2026-12-22-ci-gpu-print-scope.md](2026-12-22-ci-gpu-print-scope.md), because
their scope included every package the printing plugin depends on.

- `tool/test_print_plugin.sh` creates a new Flutter app, adds the plugin and
  runs `native_registration_test.dart`, which imports only Flutter and
  `material_ui` and calls the native channel. The Dart code of
  `dart_pdf_editor`, `pdf_graphics`, `pdf_document` and `pdf_cos` is not
  compiled into it, so a change there cannot fail it.
- The `print` scope is now `packages/dart_pdf_printing/`, the pubspecs of those
  four packages, the test script, the unzip helper and `ci.yml` (which holds the
  job and its Flutter version).
- The four pubspecs stay because the Linux job is the only one that builds a
  host without libsecret; see
  [2026-12-02-optional-secure-storage.md](2026-12-02-optional-secure-storage.md).
  The new app resolves on its own, so `pubspec.lock` and other members'
  pubspecs do not reach it.
- The editor's shaders are bundled into that app too, but `preview-app-web.yml`
  already builds the DartPDF app on all three desktops for any editor change.
- The `test` job still runs the printing package's Dart tests on every PR, and
  the `linux` job its portable C++ tests, so an editor API change that breaks
  printing is caught there. Pushes to `main` and `deploy` still run the print
  jobs.
- The GPU scope is unchanged.

Of the last 40 merges, the old rule ran the print jobs for 24 and this one runs
them for 7.
