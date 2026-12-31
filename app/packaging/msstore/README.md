# Microsoft Store packaging for DartPDF

## Listing copy

[`listing/en-US.json`](listing/en-US.json) is the reviewable English listing
copy for Partner Center: product name, short/full descriptions, product
features, search keywords, and the current release notes. It follows the
shared App Store/Google Play feature descriptions, with Windows-specific short
copy and file-opening details.
See [`../../store-listing.md`](../../store-listing.md) for the shared source and
the title-reservation step. This JSON is source material for the listing editor;
it is not a Partner Center CSV import file.

The English listing uses the reserved product name, descriptions, eleven
features, seven search phrases, and per-release notes. Update `releaseNotes`
from the matching `app/release-notes/<version>-stores.txt` before preparing a
listing submission. The trailer, poster, captions, hero artwork, and
top-of-listing playback selection are unchanged. Check the current published
fields before preparing an update; MSIX package publishing does not apply this
JSON automatically.

The sting trailer and upload artwork are in
[`doc/marketing/motion/`](../../../doc/marketing/motion/README.md).

Builds the Store MSIX and pushes it into a Partner Center submission. Packaging and draft upload use the CLI. Listing verification and certification use Partner Center:

| Step | Tool | Script |
|---|---|---|
| Build the MSIX | [`msix`](https://pub.dev/packages/msix) pub package (`dart run msix:create --store`) | [`build-msix.ps1`](build-msix.ps1) |
| Upload the submission | [Microsoft Store Developer CLI](https://learn.microsoft.com/windows/apps/publish/msstore-dev-cli/overview) (`msstore publish`) | [`publish-msix.ps1`](publish-msix.ps1) |

CI wiring is [`.github/workflows/release-windows-store.yml`](../../../.github/workflows/release-windows-store.yml).
`.github/workflows/ci.yml`'s `windows-store-scripts` job parse-checks the
PowerShell, checks the `msix_config` block and exercises the archive layout
with dummy files on Linux. Run the offline test from the repository root with
`pwsh -NoProfile -File app/packaging/msstore/test-package-symbols.ps1`.

Both scripts are **Windows-only** at run time: `msix` shells out to the
`makeappx.exe`/`makepri.exe` it bundles (no Windows SDK needed), and `msstore` is
a Windows binary here. Everything else about the scripts is portable.

## Native crash symbols

The manual **Release Windows Store** workflow keeps three files in the
`windows-store-msix` artifact under the same layout as `app/build/windows/msstore/`:

- `dartpdf-windows-store.msix` is the unsigned installable package.
- `dartpdf-windows-store.appxsym` is a flat ZIP of Release linker PDBs and
  `flutter_windows.dll.pdb` from the building SDK's
  `bin/cache/artifacts/engine/windows-x64-release/` directory.
- `upload/dartpdf-windows-store.msixupload` is a ZIP containing just the two
  files above at its root. Use this file to stage the draft.

CMake writes linker PDBs to `build/windows/x64/symbols/Release` outside the
runner bundle shared by the installer, portable zip and nightly zip.
Packaging requires the runner, printing plugin, Explorer handler and engine
symbols and includes other plugins' linker PDBs from the same build directory.
It rejects any PDB inside the MSIX. Use a clean build when changing plugins.
These symbols cover native stacks only. Keep them with the matching build.

In msstore CLI v0.3.9 the [Flutter publisher](https://github.com/microsoft/msstore-cli/blob/v0.3.9/MSStore.CLI/ProjectConfigurators/FlutterProjectConfigurator.cs)
searches for all `.msix` files recursively. Passing the upload path explicitly
selects the [single-file publisher](https://github.com/microsoft/msstore-cli/blob/v0.3.9/MSStore.CLI/ProjectConfigurators/MSIXProjectPublisher.cs).
Its input directory contains only the `.msixupload`.

**Storeflight still stages the plain MSIX.** Its publisher is external to
this repository. The workflow's artifact globs do not establish which file
it would submit. The Windows command passes `-PlainMsix` to build the
`.appxsym` beside the package without generating a second candidate.
The Storeflight artifact globs do not retain the standalone `.appxsym`.

## What is *not* scriptable

Creating the app is a one-time manual job. **You cannot reserve an app name or
create the app through the API** — Microsoft's own docs say you must create it in
Partner Center first, after which the API can manage its submissions. Same shape
as the Play/App Store boundary in [`app/RELEASING.md`](../../RELEASING.md).

## One-time setup checklist

Do this once, in order — steps 4-5 need the values that 2-3 mint, and step 7
needs a package already uploaded by step 6. Partner Center is at
<https://partner.microsoft.com/dashboard>.

- [ ] **1. Register a developer account.** Free as of 2026 for both individual and
      company accounts (the old $19/$99 fees were dropped). An *organization*
      account shows the org as the seller name, as on the other stores.
- [ ] **2. Reserve the app name `DartPDF`.** This is the step the API cannot do,
      and it mints the identity values the MSIX must carry.
- [ ] **3. Register an Azure AD application, associate it with the Partner Center
      account** (*Account settings → User management → Azure AD applications*),
      and register a certificate credential on it. The **association** is the
      part that is easy to miss: without it the credentials authenticate fine
      but see no products, which reads like a permissions bug.
- [ ] **4. Set the 4 repository variables** (*Settings → Secrets and variables →
      Actions → Variables*). Values and dashboard paths: table below.
- [ ] **5. Set the 5 repository secrets** (same page, *Secrets* tab).
- [ ] **6. Dry-run the pipeline.** Actions → *Release Windows Store* → Run
      workflow (draft only). This builds the MSIX and uploads it as a
      draft — the first end-to-end proof, since `makeappx`/`makepri` and Store
      authentication cannot be tested off Windows. Check the
      `windows-store-msix` artifact exists and the run didn't skip (a skip means
      a value from 4-5 is missing; the log's `::notice::` names which). On a
      brand-new product, Microsoft Store Developer CLI v0.3.9 can report a
      successful `--noCommit` upload without attaching that first package in
      the Partner Center UI. If *Packages* is still incomplete, download the
      artifact and upload the `.msixupload` there once. After that bootstrap, the CLI
      updates the registered submission on later releases.
- [ ] **7. Complete the first submission in the UI.** Listing description,
      screenshots, category, privacy policy URL (host `app/PRIVACY.md`, as Play
      does) and the age-rating questionnaire. Screenshots and age rating are not
      CLI-drivable.
- [ ] **8. Submit for certification** and confirm it passes.
- [ ] **9. Confirm the automated draft path** on the next release. Verify the
      exact package and release notes before requesting certification.

## Configuration: 4 variables + 5 secrets

All nine are set in *Settings → Secrets and variables → Actions*, but on
**different tabs**. The workflow **skips (does not fail)** while any is missing,
so an unconfigured account cannot turn an `app-v*` tag red; its `::notice::` says
which are missing and which tab each belongs on.

**Repository *variables*** — public by construction, so masking them would only
make the logs harder to read. The first three are embedded in the shipped MSIX
manifest (unzip any Store package and you can read them); the Store ID is in the
app's public Store URL.

| Variable | Where to find it |
|---|---|
| `MSSTORE_IDENTITY_NAME` | Product → Product identity → `Package/Identity/Name` |
| `MSSTORE_PUBLISHER` | Product → Product identity → `Package/Properties/Publisher` (a `CN=…` string) |
| `MSSTORE_PUBLISHER_DISPLAY_NAME` | Product → Product identity → `Package/Properties/PublisherDisplayName` |
| `MSSTORE_PRODUCT_ID` | Product → Product identity → **Store ID** |

**Repository *secrets*** — the base64 PFX and its password are credentials. The
three IDs are identifiers, kept masked as defence in depth so leaked certificate
material isn't accompanied by everything needed to use it.

| Secret | Where to find it |
|---|---|
| `MSSTORE_CERTIFICATE_BASE64` | Base64 of a password-protected PFX whose public certificate is registered on the associated Azure AD app |
| `MSSTORE_CERTIFICATE_PASSWORD` | The PFX password |
| `MSSTORE_TENANT_ID` | Account settings → User management → Azure AD applications |
| `MSSTORE_CLIENT_ID` | The associated Azure AD app registration |
| `MSSTORE_SELLER_ID` | Account settings → Account details → **Seller ID** |

**This repo is public, so Actions logs are world-readable.** GitHub masks
registered secret values, but the scripts don't rely on that: they never echo a
credential. `build-msix.ps1` prints the three package identity values, which is the
whole reason they are variables rather than secrets. Keep that split if you add
logging. The workflow lists the three artifact paths explicitly, so the
credential file `msstore reconfigure` writes cannot be picked up.

The identity values are deliberately **not** in `app/pubspec.yaml`: a checked-in
placeholder identity builds a package the Store silently refuses, so
`build-msix.ps1` requires them from the environment and names the exact dashboard
path in its error.

## Per-release flow

The active Storeflight Windows lane and the legacy manual fallback validate
the version-specific notes and stage the MSIX as a draft only. In Partner
Center, verify the exact package version and save and reopen the matching
**What's new in this version** before requesting certification. Recheck the
notes on the published submission. Never rerun the package upload just to
change notes: Microsoft's CLI can replace an existing draft.

## Gotchas

- **Submissions must be unsigned.** The Store re-signs with the publisher's
  certificate, so a package we signed is rejected. `store: true` in `msix_config`
  makes `msix` skip signing; `build-msix.ps1` asserts the output is unsigned
  rather than trusting that.
- **The version's revision field must be `0`** and the whole version must be
  *higher than the last published one*. `build-msix.ps1` takes `X.Y.Z` and
  appends `.0`; the pubspec build number goes to Flutter as `--build-number`, not
  into the MSIX version. Bumping only the build number therefore produces a
  version the Store rejects as a duplicate — bump `X.Y.Z`.
- **The MSIX bundles the VC runtime.** The msix 3.18 package copies matching
  runtime DLLs via `copyVCLibsFiles`. No manual copy step is needed.
- **`.pdf` association** is declared by `msix_config`'s `file_extension`, which
  is what registers DartPDF as a PDF handler at install time. The NSIS installer
  does the same thing through the registry. Neither can make DartPDF the
  *default* handler — see RELEASING.md's "File associations".
- **"Combine with DartPDF" is a shell extension here.** A packaged app can't
  write the registry verb the NSIS installer adds, so `msix_config`'s
  `context_menu` registers `windows/combine_menu` (an `IExplorerCommand` DLL
  hosted in a COM surrogate) for `.pdf`. `flutter build windows` builds it at
  `build/windows/x64/combine_menu/dartpdf_combine_menu.dll`, and `msix:create`
  fails if it is missing. Its clsid in `pubspec.yaml` must match
  `combine_menu.cpp`.
- **The msstore CLI is framework-dependent** (`net9.0`), so a .NET 9 runtime must
  be present; the workflow installs it with `actions/setup-dotnet`. The CLI
  archive is pinned by version *and* SHA-256 in `publish-msix.ps1`, the way
  `release-app.yml` pins `appimagetool`.
- **Telemetry** is turned off (`msstore settings --enableTelemetry false`) before
  any authenticated call.

## Store MSIX vs. the existing Windows artifacts

`release-app.yml`'s `windows` job keeps producing the unsigned portable zip, the
self-extracting exe, and the NSIS installer — those feed the in-app update
checker (`app/lib/update_installer.dart`), which reads GitHub Releases and knows
those exact file names. The Store MSIX is an additional distribution channel and
deliberately lands in a separate workflow so a Partner Center outage or a
credential problem cannot fail the artifact build a release depends on.

Store-installed builds update through the Store, so the in-app updater is
redundant there; it is harmless because it only offers a download.
