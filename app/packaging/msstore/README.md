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

The CLI stages the Windows package. The submission API handles listing
verification, release notes and certification.

| Step | Tool | Script |
|---|---|---|
| Build the MSIX | [`msix`](https://pub.dev/packages/msix) pub package (`msix:build` then `msix:pack --store`) | [`build-msix.ps1`](build-msix.ps1) |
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

Storeflight and the manual workflow both pass the `.msixupload` directly to
`msstore publish` v0.4.5 with `--noCommit` and `--replacePackages`. By default
the CLI replaces only packages with the same extension, which would leave
an earlier `.msix` in the draft. DartPDF ships one x64 package, so both
routes replace the entire package list. Storeflight enables this through
`microsoft_store.replace_packages`.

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
- [ ] **6. Build the first package.** Run `build-msix.ps1` with the registered
      package identity and upload the resulting `.msixupload` in Partner Center
      as part of the first manual submission. Start API staging after that
      submission is published.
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

Do not run Submit Windows Store draft while a Storeflight run with
`microsoft_store` is active. The draft workflow checks for overlapping jobs
at startup, but the workflows use separate concurrency groups.

1. Stage `dartpdf-windows-store.msixupload` once through Storeflight or the
   manual fallback. Keep the pending submission ID. The package may be absent
   from Partner Center. **Do not edit the API draft there.** Microsoft
   [warns that portal edits can prevent further API writes](https://learn.microsoft.com/en-us/windows/uwp/monetize/manage-app-submissions).
2. Run [Submit Windows Store draft](../../../.github/workflows/submit-windows-store-draft.yml)
   on protected `main`. Use the same `version` (X.Y.Z from the app pubspec) and
   `submission_id` throughout. Start with `check` and leave `confirm` blank.
   Review the package rows, listing languages, image counts by type and
   status, and other changed fields. The read-only ZIP check compares its
   entries with the package and all pending image paths across languages
   and platform overrides. An unreadable or mismatched ZIP is reported in
   the summary even when the check job succeeds.
3. Require `en-us title matches True`. Microsoft
   [selects the package name for a matching language](https://learn.microsoft.com/en-us/windows/apps/publish/publish-your-app/add-and-edit-store-listing-info#product-name).
   The [package DisplayName](https://learn.microsoft.com/en-us/windows/msix/desktop/desktop-to-uwp-manual-conversion)
   must use the reserved [productName](listing/en-US.json). The Start menu
   uses the separate `uap:VisualElements` name. If the title differs, stop
   and verify the package and reservation before certification. A listing
   PUT alone cannot establish that the package uses the reserved name.
4. Run `save-notes` with `confirm` set to
   `DARTPDF:<version>.0:<submission_id>:save-notes`. This saves the English
   What's New text and reads back the draft to verify the change.
5. To apply the reviewed English description diff, run `save-description`
   with `DARTPDF:<version>.0:<submission_id>:save-description`. Otherwise skip it.
6. Optionally run `save-pictures` with
   `DARTPDF:<version>.0:<submission_id>:save-pictures`. This replaces only
   English desktop screenshots, in filename order, from
   [the Windows PNGs](../../../doc/marketing/app/windows) on protected
   `main`. Supply 1–10 [desktop screenshots](https://learn.microsoft.com/windows/apps/publish/publish-your-app/msix/screenshots-and-images)
   up to 50 MB each. The workflow accepts 1366 × 768 through 3840 × 2160
   or portrait equivalents.

   The workflow needs read and write access to the draft blob. It stops
   before writing if the ZIP cannot be read or verified (1 GiB limit on
   both archive and expanded data). It keeps the package at the ZIP root,
   adds images under `en-us/`, and verifies SHA-256 hashes after upload
   before saving the listing. If the listing PUT fails, the package is
   still present. Run `check`, then retry `save-pictures` with the same
   files and draft. Matching extra pictures are reused, even if `check`
   reports a mismatch because the listing still lacks them.
7. Run `check` again. Verify the package replacement, matching title and notes, and
   expected image counts. When any image is pending upload, `submit`
   requires a readable ZIP matching the draft. Package-only submissions
   continue to work without blob read access.
8. Run `submit` with `DARTPDF:<version>.0:<submission_id>:submit`. Review
   the reported status and any errors. If the result is unclear, check the
   [submission status](https://learn.microsoft.com/en-us/windows/uwp/monetize/get-status-for-an-app-submission)
   before considering another attempt. Verify the notes after publication.

Never rerun Storeflight to change the listing. It can replace the draft.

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
  `build/windows/x64/combine_menu/dartpdf_combine_menu.dll`, and `msix:build`
  fails if it is missing. Its clsid in `pubspec.yaml` must match
  `combine_menu.cpp`.
- **The msstore CLI v0.4.5 executable is self-contained.** The manual workflow
  pins the archive by version and SHA-256 in `publish-msix.ps1`.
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
