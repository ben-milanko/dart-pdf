# Releasing DartPDF

> Releasing the pub.dev **packages** (not the app) is documented separately in
> [`doc/RELEASING-packages.md`](../doc/RELEASING-packages.md).

## Cutting a release in GitHub Actions

Start from a reviewed release commit on protected `main`. Keep that commit
current through publication. Use **Actions → Run workflow** on `main` for
each step. The version input is the exact `X.Y.Z` from
[`app/pubspec.yaml`](pubspec.yaml), without the `+build` suffix.

1. **Check the release inputs.** The release PR includes the version and
   build number, Linux AppStream entry and synchronized Flatpak assets,
   [store and App Store notes](release-notes/README.md), localized notes,
   and matching English Microsoft `releaseNotes`. Verify the normal PR
   checks and the existing **Deploy App Web** run on the release commit.
2. **Run [Storeflight release](../.github/workflows/storeflight.yml).**
   Choose profile `production`, destinations
   `apple,google_play,microsoft_store,snap`, until `review`, with deliveries,
   platforms and resume fields empty. Use `dry_run` first to validate access.
   Clear it for the actual run. Always specify destinations. Leaving both
   destinations and deliveries blank also selects legacy delivery jobs,
   including GitHub and Flatpak. Windows stops at upload. Keep its pending
   submission ID. Check the summary for each destination independently.
3. **Finish store submissions.** Wait for Storeflight to stop. Follow the
   [Windows steps](#microsoft-store-whats-new) below. For an Apple listing
   conflict only, use [the existing Apple draft](#submit-an-existing-apple-draft).
   A successful Apple submission needs no second run. Avoid repeating
   successful lanes when recovering a single destination.
4. **Run [Release app](../.github/workflows/release-app.yml)** with the version
   and `publish`. One run builds the desktop distributions, checks the
   embedded versions, creates `app-vX.Y.Z`, stages and verifies all six
   files and `SHA256SUMS`, publishes the release, and starts
   [Publish Flatpak repository](../.github/workflows/publish-flatpak.yml)
   on `main` for that exact version. There is no app-tag trigger.
5. **Verify delivery.** Check the public release for the Linux tarball and
   AppImage, macOS DMG, Windows installer, portable EXE and ZIP, and checksums.
   Check the separate Flatpak run through its public install smoke test.
   Storeflight handles Snap. Review the store receipts separately from
   desktop publication.

**Optional levels and recovery.** The default `check` builds and validates
without creating a tag, release or Flatpak run. `draft` creates the protected
tag and verified draft only. To promote it, dispatch `publish` at the same
commit. Use **Re-run failed jobs** after an interruption. A fresh dispatch
at the same commit also skips complete platforms and reuses uploads whose
digests match the draft manifest. Leave the hidden manifest in the notes.
A conflicting tag, digest, source commit or unexpected file stops the run.
If only Flatpak failed, rerun that workflow for the same version.

The tag job uses the existing `PUB_RELEASE_TAG_TOKEN` in isolation. Its
principal must be allowed to create `app-v*` under the release ruleset.
GitHub release writes and Flatpak dispatch use the workflow token. Store
workflows use the existing `storeflight-production` environment.

## Submit an existing Apple draft

Use [Submit Apple draft](../.github/workflows/submit-apple-draft.yml) only
when intentional edits differ from the live listing and the correct build is
already attached. Choose `ios` or `macos`, enter the version, select `check`
and leave confirmation empty. Review the selected build, processing state,
locale and field differences (including shared app information), missing
What's New, experiments, existing review items and blockers in the summary.
No listing copy is printed. Confirm the edits against the approved changes.

For that same platform and version, choose `submit` and enter the **entire**
`DARTPDF:…` value from the check. The workflow reads the draft again,
creates or reuses a review containing only that version, and rechecks before
[asking Apple for review](https://developer.apple.com/documentation/appstoreconnectapi/review-submissions).
Run a separate check per platform. If a submission is interrupted or the
draft changes, check again. Never submit a second review to recover a timeout.

Apple may disclose questions or agreement requirements only on a write.
There is no read-only guarantee of acceptance. Stop on a blocker. This path
cannot select a build, edit metadata, answer declarations, accept agreements,
cancel reviews or change pricing or availability.

## Enabling crash notes

Bring the server live, publish the [privacy policy](https://dart-pdf.com/privacy),
then verify these store disclosures before enabling capture.

- **Apple (iOS and Mac)** — Diagnostics > Crash Data. Select App Functionality.
  Mark the data as neither linked to identity nor used for tracking.
- **Google Play** — Data safety > App info and performance > Crash logs.
  Mark collected, not shared, not ephemeral, optional, encrypted in transit.
  Select App functionality as the purpose.
- **Microsoft** — Supply the privacy policy URL and answer Yes for personal
  information.

Only then set the GitHub Actions variable `CRASH_NOTES_URL` to the HTTPS
endpoint and cut a release. Leave it unset to build without capture. Changing
the variable affects future builds only.

Storeflight passes literal arguments to its Flutter provider. Keep the
`tool/storeflight/flutter-bin` PATH step when regenerating the workflow.
It adds `--dart-define=CRASH_NOTES_URL=…` to `flutter build ipa`, `macos`
and `appbundle` only when configured. For a local Storeflight release, set
`FLUTTER_ROOT` to the SDK and prepend that directory of wrappers to PATH.
The Snap and Flatpak commands read the variable directly. Keep matching
symbols for [offline frame lookup](../tool/README.md).

## Preserve the live store listing

The production `storeflight.yaml` uses schema 2 and
`release_listing_policy: preserve` for Apple and Google Play. Update Storeflight
before releasing; an older executable must reject this schema rather than
silently publish repository listing copy.

A normal binary release updates "What's New" but does not synchronize names,
subtitles, descriptions, keywords, promotional copy, screenshots or previews
from the repository. Apple promotional text is version-specific, so Storeflight
copies the latest live version's text separately for iOS and Mac when preparing
a new version, then reads it back before submitting. Retries preserve the target
draft's existing edits; if they conflict with the current live listing, submission
stops for deliberate reconciliation instead of overwriting either. Missing or
unverifiable live metadata stops submission;
there is no fallback to generic repository text.

The Apple `protect_product_page_tests` guard stops an iOS submission before any
store write when an unfinished native product-page test exists. It does not stop
tests, remove review items, or automatically restart them. Coordinate an urgent
release explicitly if the test must be interrupted. Release changes can still
affect measurement even when listing content is unchanged.

Keep version changes and release notes separate from intentional listing
updates. Use `storeflight metadata` only for a reviewed, deliberate metadata
change; check active tests first. For the first store release without a live
listing, use an explicitly reviewed `release_listing_policy: sync` bootstrap.

## Microsoft Store What's New

For every Windows application release, update
`release-notes/<version>-stores.txt` and
`packaging/msstore/listing/en-US.json` with the same version-matched text.
Storeflight stages the symbol-bearing `.msixupload` with `--noCommit`.
Keep the draft in the submission API throughout. Editing it in Partner Center
can [block API updates and certification](https://learn.microsoft.com/en-us/windows/uwp/monetize/manage-app-submissions).

Run [Submit Windows Store draft](../.github/workflows/submit-windows-store-draft.yml)
on protected `main` with the app version and staged submission ID. Run
`check` and review the packages and other changed fields. Expect the reserved
English title. The draft can show `DartPDF` until Microsoft processes the new
package. In that case, `submit` checks the reserved name in the staged package.
Stop on any other title. Run `save-notes` if needed.
Review the English description diff. Run `save-description` only if this release
should replace the live copy. A description mismatch does not block submission.
Run `check` again and confirm the English notes match before running `submit`.
Each write requires `DARTPDF:<version>.0:<submission_id>:<action>`.
See the [per-release steps](packaging/msstore/README.md#per-release-flow).
After publication, verify the submission, public name and notes. Package-only
and beta releases must not overwrite the public listing.

## Nightly desktop builds

`.github/workflows/nightly-desktop.yml` checks `main` each night and starts the
Windows and macOS runners only when the commit differs from the last
successfully published nightly. It updates the rolling `app-nightly`
prerelease with an unsigned per-user NSIS installer, a portable ZIP, an
ad-hoc-signed universal macOS DMG (`dartpdf-nightly-macos.dmg`, with the same
universal CLI/MCP sidecar and launch smoke test as the release build),
checksums, and the commits since the previous build. Both platforms must build
before the release moves, so every asset on it comes from one commit; a failure
on either is retried the next night.

Windows and macOS users opt in under **Settings → Updates → Nightly updates**.
The choice persists, participates in the normal startup update check/banner,
and uses the same download-and-installer hand-off as final GitHub releases (the
`.exe` runs, the `.dmg` mounts). CI stamps the source SHA into nightly and final
desktop binaries so an installed nightly is not offered again; dismissing one
nightly suppresses only that source commit, not the next rolling build. The
nightly DMG is not notarized, so the first launch of each new copy needs
right-click → **Open** (or removing the quarantine attribute).

Direct desktop downloads and store submissions are separate builds.
Storeflight handles mobile signing and store uploads. The desktop workflow
does not publish mobile binaries.

## Nightly web app

`.github/workflows/deploy-app-web-nightly.yml` rebuilds the web app from `main`
each night (`PDF_BUILD_CHANNEL=nightly`, dark blue icon, "DartPDF Nightly") and
deploys it to the `dartpdf-app-nightly` Firebase site at
<https://app-nightly.dart-pdf.com>. It skips the build when the site's
`build-commit.txt` already matches `main`; run it by hand (with **force** to
redeploy the same commit) for an off-cycle build. The nightly site is
`noindex`. Settings on the web shows **Try the nightly web app** on
app.dart-pdf.com and **Switch to the stable web app** on the nightly; each opens
the other site in a new tab. The two are separate origins, so recents,
settings, cached PDFs and unsaved-changes recovery are not shared.

One-time setup: `firebase hosting:sites:create dartpdf-app-nightly --project
dart-pdf-demo`, then add the custom domain `app-nightly.dart-pdf.com` to that
site in the Firebase console and create the DNS records it lists.

## In-app update checker

The app checks these Releases for a newer build (`app/lib/update.dart`,
surfaced in Settings → Updates and a startup banner). On **desktop** the
check is followed by a user-initiated *in-place update*
(`app/lib/update_installer.dart`): "Update now" downloads the matching
artifact in-app (with a progress dialog and a byte-size integrity check
against the release metadata) and then applies it. A **Linux AppImage** is a
single executable, so the new image is written next to the running one and
atomically renamed over it before the app relaunches. On **macOS and
Windows** — where swapping a running, unsigned bundle is fragile — the
artifact is downloaded and handed to the OS installer (the `.dmg` mounts, the
`.exe` runs). Anywhere without an in-app apply path (a Linux tarball install,
mobile, a release page with no matching artifact) falls back to the old
browser download. The apply and hand-off are still user-confirmed, not a
silent background swap. Stable app Releases must keep the
**`app-v<version>` tag** and the artifact file names CI produces
(`dartpdf-macos.dmg`, `dartpdf-windows-portable.exe` /
`dartpdf-windows-installer.exe` / `dartpdf-windows-x64.zip`,
`dartpdf-linux-x86_64.AppImage` /
`dartpdf-linux-x64.tar.gz`). Other tags, such as this
repo's pub-package releases, are ignored. The one exception is the exact
rolling tag `app-nightly`, recognized on Windows and macOS only after the user
enables nightly updates; it must provide the source markers and the
`dartpdf-nightly-windows-installer.exe`/ZIP and `dartpdf-nightly-macos.dmg`
assets documented above. Publish
stable draft Releases so the GitHub `/releases` API exposes them (drafts
aren't visible unauthenticated). Flatpak and Snap installations skip the
GitHub checker and update through their package repositories. The web build is
always served fresh, so it skips the check.

## What CI produces

| Platform | Artifact | Signed? |
|---|---|---|
| Android | Storeflight app bundle | Signed for Play |
| iOS | Storeflight IPA | Signed for the App Store |
| macOS | `…-macos.dmg` | Ad-hoc signed with `Runner/AdHoc.entitlements`; needs Developer ID signing + notarization for public distribution |
| Windows | `…-windows-installer.exe`, `…-windows-portable.exe`, `…-windows-x64.zip` | **No**, needs an Authenticode cert for non-Store distribution |
| Windows (Store) | `dartpdf-windows-store.msixupload` | Unsigned MSIX and native debug symbols. Microsoft re-signs the package |
| Linux | `…-linux-x64.tar.gz`, `…-linux-x86_64.AppImage` | Flatpak repository is GPG-signed; raw artifacts are unsigned |
| Web | Hosted app | n/a |

### Desktop CLI / MCP sidecar

Every macOS, Windows, and Linux native build compiles the VM-only
`packages/dart_pdf_cli/bin/dartpdf.dart` entrypoint into a self-contained target
executable. It uses the same architecture as the Flutter runner; a universal
macOS release compiles its arm64 and x64 slices on native GitHub runners and
merges them with `lipo` before codesigning. (A local macOS build contains the
host-native sidecar.) Mac App Store archives omit the optional sidecar because
the standalone Dart runtime imports a private dyld unwind SPI that App Store
validation rejects; the GUI and non-Store macOS distributions are unaffected.
The native project files otherwise place it in:

- macOS: `DartPDF.app/Contents/MacOS/dartpdf-cli` (the suffix avoids a
  case-insensitive collision with the `DartPDF` GUI executable; it is signed as
  nested code before the outer app bundle);
- Windows: `dartpdf.exe` beside `dart_pdf_editor_app.exe`;
- Linux: `dartpdf-cli` beside `dart_pdf_editor_app` (`dartpdf` remains the
  established GUI launcher in Linux packages).

Because the release packagers archive those native bundles, the sidecar also
travels in the DMG, Windows installer/portable/MSIX outputs, Linux tarball, and
AppImage. Linux store packages expose it as `/app/bin/dartpdf-cli` for Flatpak
and `dartpdf.cli` for Snap; the AUR package installs `/usr/bin/dartpdf-cli`.
The macOS and Windows installers deliberately do not alter `PATH`. See the CLI
package README for MCP registration commands.

## The credential boundary

The Android app ships through the maintainer's existing Google Play Console
account. No separate Play developer registration is needed.

**Upload key.** A dedicated DartPDF upload keystore has been generated at
`app/android/app/upload-keystore.jks` (RSA-2048, alias `upload`), referenced by
`app/android/key.properties`. Both are git-ignored; `build.gradle.kts` picks
them up automatically, so `flutter build appbundle --release` is Play-ready.
**Back up the keystore + password off-machine.** Losing them means resetting
the upload key via Play Console support. (Until the first Play upload registers
this cert, it is freely swappable.) Generate a replacement with:
`keytool -genkeypair -v -keystore upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload`.

**First release (Play Console UI):**
1. Create app → name **DartPDF**, type *App*, *Free*, default language.
2. Internal testing track → create release → upload `app-release.aab` → opt in
   to **Play App Signing** (Google holds the app signing key; our keystore is
   the *upload* key).
3. Complete the required declarations to roll out: **privacy policy URL** (host
   `app/PRIVACY.md`), **Data safety** (keep it in step with "When DartPDF
   connects to the internet" in that policy; Google ML Kit's scanner metrics
   and the optional email signing both need a decision there),
   content-rating questionnaire, target audience,
   ads = *no ads*, app access = *no login required*.

**Automated uploads (later releases).** A Google Cloud service account with
access to the app in Play Console (Users & permissions) can push later AABs to
the internal track through the `androidpublisher` API, for example with
`fastlane supply`. The first release must still be created in the
UI to clear the one-time declarations.

In CI, provide the keystore + `key.properties` via repository secrets and write
`key.properties` before the Android build (not wired by default; add it when
you're ready to ship signed AABs from CI rather than locally).

### iOS / macOS (App Store / notarized DMG)

DartPDF ships under an existing organization Apple Developer account. What that
means concretely:

- **App ID / Team.** In the Developer portal, register the bundle
  id `dev.milanko.dartpdf` as an explicit App ID under the team. Apple does
  **not** require the bundle id to match the organization's reverse-domain. An App ID is
  just a unique string owned by a team, so the existing id can stay. In Xcode,
  set **Signing → Team** to that team for the Runner
  target (iOS and macOS). Automatic signing then provisions against it.
- **Seller name.** With an *Organization* account, the App Store listing's
  developer/seller name shown to users is the organization, not an individual. (A Personal account would show the
  account holder's name.)
- **App Store Connect.** You need an **App Manager** (or Admin) role on App
  Store Connect to create the DartPDF app record and upload builds.
- **iOS:** open `app/ios/Runner.xcworkspace`, pick the team, archive in Xcode
  (or add Fastlane), then upload to App Store Connect / TestFlight.
- **macOS:** the build re-signs the `.app` and embedded native libraries
  consistently, and Release carries a library-validation exception so the
  ad-hoc hardened app can load the bundled ONNX Runtime dylib. This is only a
  local consistency signature, not Developer ID signing. For the
  **App Store**, archive with the team and submit via
  Xcode/Transporter. For a **notarized DMG** distributed outside the store, sign
  with the *Developer ID Application* cert
  (`codesign --deep --options runtime`), then `xcrun notarytool submit` with an
  App Store Connect API key (or Apple ID + app-specific password) and staple.
  The direct DMG workflow uses ad-hoc signing only.
- Add privacy-usage strings to `Info.plist` if you later use the camera/photos.

### Windows (Microsoft Store / signed installer)
- CI produces an unsigned per-user NSIS installer. It installs under
  `%LOCALAPPDATA%\Programs\DartPDF`, creates Start Menu shortcuts, registers
  uninstall metadata, and adds DartPDF to the PDF "Open with" list.
- For distribution **outside** the Store, sign that installer with an
  Authenticode code-signing certificate.
- **Microsoft Store** submissions use Storeflight or the manual fallback
  `.github/workflows/release-windows-store.yml`. Both package the unsigned
  MSIX and matching `.appxsym` in one `.msixupload`. The Microsoft Store
  Developer CLI v0.4.5 replaces all draft packages with this single x64
  upload. Both routes stop at a draft. Use the [draft workflow](#microsoft-store-whats-new)
  to verify the package, save the notes and request certification.

  The one-time account setup is *not* scriptable — the app must be created and
  its name reserved in Partner Center by hand, an Azure AD app has to be
  associated with the account, and the first submission's listing/age-rating
  must be completed in the UI (the same boundary as Play and the App Store
  above). Registration itself is free as of 2026. Configuration is four
  repository **variables** (the public MSIX identity values + Store ID) and four
  **secrets** (the Azure AD credentials); until they are set the workflow
  **skips** rather than fails.
  See [`packaging/msstore/README.md`](packaging/msstore/README.md).

### Linux
- The preferred distribution is the official GPG-signed Flatpak remote at
  <https://dartpdf-flatpak.web.app>. Users install it with
  `flatpak install --from https://dartpdf-flatpak.web.app/dartpdf.flatpakref`.
- `.github/workflows/publish-flatpak.yml` is dispatched by **Release app**
  after publication. It digest-verifies the Linux tarball, builds and signs the app
  commit and repository summary, installs and smoke-tests the signed package,
  then deploys the dedicated `dartpdf-flatpak` Firebase Hosting site.
- Snap Store is the secondary package-managed channel. Install it with
  `sudo snap install dartpdf`; its public listing is
  <https://snapcraft.io/dartpdf>.
- `.github/workflows/publish-snap.yml` digest-verifies the same Linux release
  asset, builds, lints, installs, and launches the strictly confined snap,
  uploads it to `stable`, then verifies a clean install from the Store. The
  repository secret `SNAPCRAFT_STORE_CREDENTIALS` must contain an exported
  credential scoped to the `dartpdf` snap, stable channel, and
  `package_push,package_release,package_update` ACLs. Rotate it with
  `snapcraft export-login` before it expires; packaging details live in
  [`packaging/snap/README.md`](packaging/snap/README.md).
- The private repository key lives in the Actions secret
  `FLATPAK_GPG_PRIVATE_KEY`. Its pinned fingerprint is
  `32E53D6314CF1F1448462E2319EFDD96AD44514D`; backup details are in
  [`../flatpak-hosting/README.md`](../flatpak-hosting/README.md). Do not rotate
  it casually: existing clients trust this key.
- AppImage and portable tarball artifacts remain available as fallbacks. The
  AppImage uses the in-app updater; Flatpak and Snap builds deliberately leave
  updates to their package managers.

### Web
- The CI zip is a static bundle. Host it anywhere; for the file-association
  ("open .pdf with the installed app") to work, serve over HTTPS so the PWA can
  install and the File Handling API is available.

## File associations

The receive side ships in the app (see Phase 2). OS registration is per
platform: macOS/iOS via the bundled Info.plist `CFBundleDocumentTypes`,
Android via the manifest intent-filters, web via `manifest.json`
`file_handlers`. Windows and Linux register the association at **install**
time: the NSIS installer writes the ProgID registry keys, the Store MSIX
declares it via `msix_config`'s `file_extension: .pdf`, and Linux ships it in
the `.desktop` file's `MimeType`.

Selecting many PDFs in Explorer: the NSIS installer's two verbs, the
ProgID's `open` and the `SystemFileAssociations\.pdf` "Combine with DartPDF"
(`--combine`), both set `MultiSelectModel=Player`. That raises Explorer's
limit for a legacy command-line verb from 15 selected files (the default
`Document` model, past which the verb is hidden) to 100. Explorer still
launches one process per file, and the single-instance runner forwards each
to the running window, which batches them (open-or-combine for Open,
straight to ordering for Combine). Going past 100 would take a COM verb. The
Store MSIX already has one for Combine (`windows/combine_menu`, an
`IExplorerCommand` that receives the whole selection and has no item limit);
its Open needs no change because Windows launches a packaged app once per
file past 15 files rather than hiding the verb.

Long paths: Explorer can hand any of these verbs a file past MAX_PATH as its
8.3 short alias, so `PdfArguments` in `windows/runner/main.cpp` expands every
path (Open or `--combine`) with `GetLongPathNameW` before it is opened or
forwarded. The MSIX combine handler reads `SIGDN_FILESYSPATH`, which is
already the long form, and splits a selection too long for one command line
across several launches.

### Document (file) icon

The branded page icon Finder / Explorer draw for an associated `.pdf` is
generated by `tool/gen_document_icon.py` (white sheet + folded corner + the
app-icon logo badged lower-right). Rerun it after any app-icon change; it
overwrites `macos/Runner/DocumentIcon.icns` and
`windows/runner/resources/document_icon.ico` in place.

- **macOS**: `macos/Runner/Info.plist`'s `CFBundleDocumentTypes` entry sets
  `CFBundleTypeIconFile = DocumentIcon`; the `.icns` is a Copy-Bundle-Resource
  in `Runner.xcodeproj`.
- **Windows**: `windows/runner/Runner.rc` embeds the `.ico` as resource id
  `102` (`IDI_DOC_ICON`), and the NSIS installer points the `DartPDF.pdf`
  ProgID `DefaultIcon` at `dart_pdf_editor_app.exe,-102`.

**Caveat:** the file's icon is drawn by whichever app is the user's *default*
handler for PDFs — our icon only appears once DartPDF is set as default.
Neither macOS nor Windows lets an app silently claim the default; the
installer/`Info.plist` only offers DartPDF as a handler (macOS
`LSHandlerRank = Alternate`; Windows `.pdf` `OpenWithProgids`).
