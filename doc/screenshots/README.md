# Device & marketing screenshots

Automated, native device screenshots of the **DartPDF app** (`app/`) and the
**example app** (`packages/dart_pdf_editor/example/`), framed onto a gradient
marketing canvas at the exact App Store / Play Store dimensions.

```
doc/screenshots/<target>/<platform>/NN-name.png   raw device / window captures
doc/marketing/<target>/<platform>/NN-name.png     framed store shots (gradient + text)
```

`<target>` is `app` or `example`; `<platform>` is `ios`, `macos`, or `android`.
The Windows-only CI path also produces `doc/screenshots/app/windows/`.

## Microsoft Store (Windows CI)

Run **Marketing screenshots** with `windows_only: true` and `source_ref` set
to the version being submitted (for example, `app-v4.5.0`). Apple and Android
jobs are skipped. The Windows runner builds that source ref with the current
screenshot harness, launches the real native app, and captures the same eight
scenes as the other platforms.

Download the `screenshots-windows` artifact and visually review every PNG
before replacing the Microsoft Store listing screenshots. These are unframed
captures of the running Windows app's render surface; do not reuse Apple/Android marketing images
for this listing. The artifact includes source/harness commits, version,
dimensions and checksums in `provenance.json`, plus app logs for diagnosis.

`app/tool/capture_windows_screenshots.ps1` waits for a ready file from each
settled scene, sizes the launched process's window, and requests a capture.
The app writes the PNG before advancing, so slow runners cannot skip scenes.
The script requests a 1440 × 900 window, but hosted runners can cap the client
area at about 1008 × 729 logical pixels. In Windows signal-directory mode the
harness lays out the app at 1440 × 1040 logical pixels and scales only the
preview to fit the window. The Windows Flutter engine captures the unscaled
boundary at 2× with `RenderRepaintBoundary.toImage`, producing a 2880 × 2080
PNG without a desktop grab or an OS title bar. The script checks the Store
minimum of 1366 × 768 pixels and rejects blank or duplicate frames.

The harness uses the app's native window bootstrap, localization delegates
and bundled fonts. It ignores pointer input so the resting cursor cannot
trigger hover controls. Raw Windows images can be uploaded directly, or composed
with the same branded headlines as the other
listings. The Microsoft Store versions in `doc/marketing/app/windows/` use
only these Windows captures, without a synthesized OS frame:

```sh
dart packages/dart_pdf_editor/example/tool/compose_marketing.dart \
  --in doc/screenshots/app/windows --out doc/marketing/app/windows \
  --orientation landscape --width 2560 --height 1600 --target app
```

Locally on Windows (PowerShell 7, from the repository root):

```powershell
flutter pub get
Push-Location app
flutter build windows --release -t tool/screenshots_main.dart
Pop-Location
./app/tool/capture_windows_screenshots.ps1
```

## How it works

1. Self-driving entry. Each target has a screenshot build that walks a
   fixed list of showcase scenes, holds each still, and prints a marker line:
   - `app/tool/screenshots_main.dart` (eight scenes: free, private, sign, fill,
     redact, merge, markup, dark). Each opens a made-up document from
     `app/tool/screenshots_documents.dart` and edits it through the app's own
     session, so the page shows what the app really draws. No name, address or
     number in them belongs to anyone.
   - `packages/dart_pdf_editor/example/lib/screenshots_main.dart`
     (document / graphics / annotations / markup / reader)

   Markers: `@@SHOT@@ <name>` (scene settled, grab it) and `@@SHOT_DONE@@`.

2. Host orchestrator. `tool/capture_screenshots.dart` runs the entry with
   `flutter run`, watches stdout for markers, and fires the platform's native
   screenshot tool per marker:
   - iOS: `xcrun simctl io <udid> screenshot`
   - Android: `adb exec-out screencap -p`
   - macOS window mode (example and local default): `screencapture -l <windowID>` grabs the window's own backing store.
     The window id comes from a tiny CoreGraphics helper (built at runtime) that
     finds the largest on-screen window of the app's pid. That is the pid we
     *launched*,
     parsed from the run output, so an installed copy of the same-named app is
     never grabbed instead. No Automation permission, occlusion-proof, and it
     works on a background window. (Falls back to a System Events bounds +
     `-R` region crop, then a full-display grab, if the helper is unavailable.)

   The Apple job sets `SHOT_MAC_SURFACE=1` for the standalone Mac app.
   `app/tool/capture_macos_screenshots.dart` starts the debug capture build,
   which creates a fresh temporary directory inside its sandbox and reports
   the path to the host. The two exchange ready, capture and captured files
   there as on Windows. The host verifies all eight PNGs before copying them
   to `doc/screenshots/app/macos/`. It rejects wrong dimensions, blank
   frames (fewer than 20 sampled colors) and duplicate SHA-256 hashes.

3. Marketing compose. `tool/compose_marketing.dart` drops each capture onto
   a brand-gradient canvas with a headline + subtitle, rounded corners, and a
   soft shadow, rendered to the exact store size with `rsvg-convert`. A line
   break in a headline applies to the portrait canvases only.

## Dimensions

| Platform | Orientation | Canvas      | Why |
|----------|-------------|-------------|-----|
| macOS    | landscape   | 2880 × 1800 | Mac App Store; framed from the 2880 × 2080 app surface. The example app is captured at 1× and stays at 1440 × 900 |
| iOS      | portrait    | 1320 × 2868 | App Store 6.9" display (iPhone 16/17 Pro Max) |
| iPad (`ipad`, opt-in) | portrait | 2064 × 2752 | App Store 13" iPad display |
| Android  | portrait    | 1320 × 2640 | Play phone screenshot (2:1, within Play's ≤2:1 limit) |
| iPhone Duo outer | portrait | 1398 × 2034 | App Store iPhone Duo, closed (see below) |
| iPhone Duo inner | landscape | 2853 × 2007 | App Store iPhone Duo, open (see below) |

The iPhone simulator captures natively at 1320 × 2868, already a valid 6.9"
App Store size. In surface mode the Mac app lays out at 1440 × 1040 logical
pixels and captures at 2× before scaling the preview to the host window. This
excludes the title bar and needs no Screen Recording or Automation permission.
Page scenes refit page 1 after the tools and panels settle on all platforms.

## iPhone Duo

iPhone Duo has two App Store screenshot slots, one per display, and a set for
one does not cover the other:

| Token           | Display              | Pose (Device Hub) | simctl `--display` | Size        |
|-----------------|----------------------|-------------------|--------------------|-------------|
| `ios-duo-outer` | outer, phone closed  | Closed            | `primary`          | 1398 × 2034 |
| `ios-duo-inner` | inner, phone open    | Open              | `primary-1`        | 2853 × 2007 |

`duo` runs both. They are opt-in (not in the default platform list) because
they need Xcode 27.1+ with the iOS 27.1 runtime, whose only device type is
`iPhone Duo` (override with `DUO_DEVICE`). `simctl` has no pose command, so
before each slot the script pauses for you to press Closed / Open in the
simulator's Device Hub; `DUO_POSE_READY=1` skips the pause. Every capture is
checked against the slot's sizes and discarded on a mismatch, so a shot of
the wrong display or pose never lands in `doc/screenshots/app/ios-duo-*`.
Duo screenshots can come out black for a few minutes after the simulator
boots (an Xcode 27.2 beta note); re-run if a shot is blank.

```sh
packages/dart_pdf_editor/example/tool/screenshots.sh app duo
```

The marketing canvases are the store sizes themselves: outer portrait
1398 × 2034, inner landscape 2853 × 2007 (Apple also accepts the turned
sizes).

## Running locally

```sh
# Everything (both targets, all platforms):
packages/dart_pdf_editor/example/tool/screenshots.sh

# A subset (tokens in any order):
packages/dart_pdf_editor/example/tool/screenshots.sh app macos
packages/dart_pdf_editor/example/tool/screenshots.sh example ios

# Re-frame existing raw captures only (fast caption/gradient iteration):
packages/dart_pdf_editor/example/tool/screenshots.sh compose example
```

To use the CI capture path locally with a configured Mac signing identity,
run `SHOT_MAC_SURFACE=1 packages/dart_pdf_editor/example/tool/screenshots.sh app macos`
from the repository root after resolving the workspace dependencies.

Useful env: `FLUTTER` (flutter binary; defaults to fvm then PATH),
`IOS_DEVICE` (default "iPhone 17 Pro Max", falls back to any Pro Max),
`ANDROID_AVD`, `KEEP_BOOTED=1` (leave sims/emulator up), `SKIP_COMPOSE=1`,
`SHOT_MAC_WINDOW` (window size to request before macOS capture, default
`1440x900`; only takes effect on apps whose windows are visible to Accessibility).

### Requirements

- **`rsvg-convert`** (`brew install librsvg`) for the marketing compose.
- **iOS**: Xcode + an installed iPhone simulator.
- **Android**: Android SDK + an AVD.
- **macOS**: the desktop build toolchain. Window mode
  (`screencapture -l`) needs **Screen Recording** permission for the terminal
  (granted once, like any screen capture) but **no** Automation permission, and
  it never raises the window. Captures run unobtrusively in the background. The
  optional window-resize step (and the `-R` fallback crop) do use Automation; if
  that's not granted, the window is simply captured at its default size.

## Editing the copy

The **English** headline + subtitle per scene live in one map, `_captions`, at
the top of `tool/compose_marketing.dart`, keyed `<target>/<basename>`. Those are
the source of truth. In the same file, `fitCaption` estimates the width of each
line by script and shrinks the headline and subtitle independently to fit the
capture margins before `_composeSvg` lays out the picture.

## Localized captions

Translations live in `doc/screenshots/captions/<locale>.json` (one file per app
locale, e.g. `de.json`, `ja.json`, `ar.json`), mirroring `en.json`'s keys. Each
entry overrides the English `headline`/`subtitle` for that scene; any key a
translation omits falls back to the English string, so a partial file is safe.

`compose_marketing.dart --locale <locale>` overlays the matching JSON. The
driver renders per-locale sets when `LOCALES` is set:

```sh
# English only (default) → doc/marketing/<target>/<platform>/
tool/screenshots.sh compose app

# Localized sets → English at the base path, each other locale in its own
# <locale>/ subfolder (doc/marketing/app/ios/de/, .../ja/, …)
LOCALES="en de ja ar zh" tool/screenshots.sh compose app
```

Same App Store Guideline 2.3.10 rule as the listings: `app/*` captions must not
name another platform, in any language. The store copy these mirror is under
`app/fastlane/metadata/` (see its README).

The framed app sets, localized ones included, are tracked. There are 160 images
per platform, so shrink them before committing (the difference is not visible, and
it more than halves the size):

```sh
find doc/marketing/app -name '*.png' -print0 |
  xargs -0 -P4 -n8 pngquant --quality 80-98 --speed 1 --ext .png --force --skip-if-larger
```

The workflow frames the locales named in its `locales` input.

The older 1284 × 2778 iPhone slot reuses the iPhone captures:

```sh
dart packages/dart_pdf_editor/example/tool/compose_marketing.dart \
  --in doc/screenshots/app/ios --out doc/marketing/app/ios-6.7 \
  --orientation portrait --width 1284 --height 2778 --target app
```

`doc/marketing/app/macos/01-welcome.png`, `02-editor.png` and `03-dark.png` are
from the previous set. Linux listings published before the new set link to them
on `main`, so delete them only once a release with the new AppStream file is out.

## CI

`.github/workflows/screenshots.yml` (manual `workflow_dispatch`) runs iOS + macOS
(plus iPad when `apple_platforms` includes `ipad`) on a macOS runner and Android on a KVM-accelerated Linux runner, uploading the
`doc/marketing` + `doc/screenshots` trees as artifacts. For a Mac-only run, select `targets=app`,
`apple_platforms=macos` and `apple_only=true`. The job signs the capture build
ad hoc on the runner and keeps the sandbox enabled.

When GitHub has no Apple silicon Mac free, set `apple_runner` to `macos-15-intel`
and ask for one platform per run. Each scene is then held for a minute, because
the simulators are slow, and only raw captures are uploaded: frame them with the
`compose` command above.
