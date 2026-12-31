#!/usr/bin/env bash
#
# Capture native device screenshots of the DartPDF app and the example
# app on iOS, macOS, and Android, then frame each onto a gradient marketing
# canvas at the exact App Store / Play Store dimensions. Boots each requested
# device once, drives the self-driving screenshot entry of each target through
# its showcase states, fires the platform's native screenshot tool per state,
# and composes the result. Output:
#
#   doc/screenshots/<target>/<platform>/NN-name.png   raw device captures
#   doc/marketing/<target>/<platform>/NN-name.png     framed store shots
#
# Usage:
#   tool/screenshots.sh [targets...] [platforms...] [compose]
#
#   targets    : app | example          (default: both)
#   platforms  : ios | macos | android  (default: all three)
#                ipad (13" iPad Pro, 2064x2752; opt-in only)
#                ios-duo-outer | ios-duo-inner | duo (= both; opt-in only)
#                iPhone Duo's two App Store screenshot slots: the outer
#                display closed (1398x2034) and the inner display open
#                (2853x2007). simctl has no pose command, so the run pauses
#                for you to press Closed / Open in the simulator's Device Hub
#                (or set DUO_POSE_READY=1 to skip the pause when the pose is
#                already right). A capture at any other size is discarded.
#   compose    : re-frame existing raw captures only (no device boot/capture)
#   (tokens may be given in any order, e.g. `screenshots.sh app macos`)
#
# Env overrides:
#   FLUTTER        flutter binary (default: fvm flutter, else flutter)
#   IOS_DEVICE     simulator name or UDID (default: "iPhone 17 Pro Max")
#   IPAD_DEVICE    simulator name       (default: "iPad Pro 13-inch")
#   DUO_DEVICE     iPhone Duo simulator name or UDID (default: "iPhone Duo";
#                  needs Xcode 27.1+ and its iOS 27.1 runtime)
#   ANDROID_AVD    AVD name             (default: first `emulator -list-avds`)
#   KEEP_BOOTED    1 to leave sims/emulators running afterwards
#
# Requires: Xcode + simulators (ios), Android SDK + an AVD (android), the
# macOS desktop build toolchain (macos). On the first macOS run, grant the
# terminal Automation/Accessibility access when prompted (used to crop the
# capture to the app window).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../../.." && pwd)"
OUT_ROOT="$REPO_ROOT/doc/screenshots"   # raw device/window captures
MKT_ROOT="$REPO_ROOT/doc/marketing"     # framed gradient marketing shots

# Prefer fvm so the pinned Flutter version matches the repo's .fvmrc.
# DART_CMD runs the host orchestrator; it must come from the same SDK.
if [[ -n "${FLUTTER:-}" ]]; then
  FLUTTER_CMD=($FLUTTER)
  DART_CMD=("${FLUTTER%flutter}dart")        # sibling dart next to flutter
elif command -v fvm >/dev/null 2>&1; then
  FLUTTER_CMD=(fvm flutter)
  DART_CMD=(fvm dart)
else
  FLUTTER_CMD=(flutter)
  DART_CMD=(dart)
fi

IOS_DEVICE="${IOS_DEVICE:-iPhone 17 Pro Max}"
IPAD_DEVICE="${IPAD_DEVICE:-iPad Pro 13-inch}"
DUO_DEVICE="${DUO_DEVICE:-iPhone Duo}"

log() { printf '\033[1;34m[screenshots]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[screenshots]\033[0m %s\n' "$*" >&2; }

# ----------------------------------------------------------- targets ----
# Each target: <dir> <run-entry> <macOS process name>.
target_dir() { case "$1" in
  app) echo "$REPO_ROOT/app" ;;
  example) echo "$REPO_ROOT/packages/dart_pdf_editor/example" ;;
esac; }
target_entry() { case "$1" in
  app) echo "tool/screenshots_main.dart" ;;
  example) echo "lib/screenshots_main.dart" ;;
esac; }
target_proc() { case "$1" in
  app) echo "DartPDF" ;;
  example) echo "pdf_viewer_example" ;;
esac; }

# ------------------------------------------------------- arg parsing ----
TARGETS=()
PLATFORMS=()
MODE=capture   # `compose` re-frames existing raw shots without touching devices
for tok in "$@"; do
  case "$tok" in
    app|example) TARGETS+=("$tok") ;;
    ios|ipad|macos|android|ios-duo-outer|ios-duo-inner) PLATFORMS+=("$tok") ;;
    duo) PLATFORMS+=(ios-duo-outer ios-duo-inner) ;;
    compose) MODE=compose ;;
    *) warn "ignoring unknown token '$tok'" ;;
  esac
done
[[ ${#TARGETS[@]} -eq 0 ]] && TARGETS=(app example)
[[ ${#PLATFORMS[@]} -eq 0 ]] && PLATFORMS=(ios macos android)

# capture <target> <flutter-device-id> <SHOT_PLATFORM> <SHOT_DEVICE> \
#         [<out-dir> <simctl-display> <expected-sizes>]
capture() {
  local target="$1" device_id="$2" shot_platform="$3" shot_device="$4"
  local shot_dir="${5:-$3}" ios_display="${6:-}" expect_sizes="${7:-}"
  local dir entry proc out
  dir="$(target_dir "$target")"
  entry="$(target_entry "$target")"
  proc="$(target_proc "$target")"
  out="$OUT_ROOT/$target"
  log "[$target] driving $shot_platform on '$device_id' → doc/screenshots/$target/$shot_dir/"
  if [[ "$target" == app && "$shot_platform" == macos && "${SHOT_MAC_SURFACE:-0}" == 1 ]]; then
    ( cd "$dir" &&
      "${FLUTTER_CMD[@]}" build macos --debug --no-pub -t "$entry" &&
      "${DART_CMD[@]}" tool/capture_macos_screenshots.dart "$out/$shot_dir" )
    return
  fi
  # Path unique to this build, so the macOS crop targets our running instance
  # by pid even if an installed copy of the same-named app is also open.
  local app_hint="$dir/build/macos/Build/Products"
  ( cd "$dir" &&
    FLUTTER="${FLUTTER_CMD[*]}" \
    SHOT_PLATFORM="$shot_platform" SHOT_DEVICE="$shot_device" \
    SHOT_PLATFORM_DIR="$shot_dir" SHOT_IOS_DISPLAY="$ios_display" \
    SHOT_EXPECT_SIZES="$expect_sizes" \
    FLUTTER_DEVICE="$device_id" SHOT_ENTRY="$entry" \
    SHOT_MAC_PROCESS="$proc" SHOT_MAC_APP_HINT="$app_hint" SHOT_OUT="$out" \
      "${DART_CMD[@]}" run "$SCRIPT_DIR/capture_screenshots.dart" )
}

# --------------------------------------------------- marketing compose ----
# Store-ready canvas per platform (orientation + exact required pixel size):
#   macos    landscape 1440x900   (Mac App Store; sized to a 1x window capture
#                                  so the frame stays crisp. The app's merged-
#                                  thread window can't be enlarged via AX and the
#                                  capture machine may be non-Retina, so a larger
#                                  canvas would only upscale. 2560x1600 /
#                                  2880x1800 are also valid given a Retina shot.)
#   ios      portrait  1320x2868  (App Store 6.9" display)
#   ipad     portrait  2064x2752  (App Store 13" iPad display)
#   android  portrait  1320x2640  (Play phone; 2:1, within Play's limits)
#   ios-duo-outer portrait  1398x2034 (iPhone Duo outer display, closed)
#   ios-duo-inner landscape 2853x2007 (iPhone Duo inner display, open - the
#                                      simulator presents it landscape)
platform_geom() { case "$1" in
  macos)   echo "landscape 1440 900" ;;
  ios)     echo "portrait 1320 2868" ;;
  ipad)    echo "portrait 2064 2752" ;;
  android) echo "portrait 1320 2640" ;;
  ios-duo-outer) echo "portrait 1398 2034" ;;
  ios-duo-inner) echo "landscape 2853 2007" ;;
esac; }

# iPhone Duo display per screenshot slot: simctl display, Device Hub pose,
# and the App Store sizes a raw capture must already be.
duo_display() { case "$1" in
  ios-duo-outer) echo "primary Closed 1398x2034,2034x1398" ;;
  ios-duo-inner) echo "primary-1 Open 2853x2007,2007x2853" ;;
esac; }

# compose <target> <platform> - frames the raw captures onto the gradient
# marketing canvas. Skipped when SKIP_COMPOSE=1 or rsvg-convert is missing.
#
# LOCALES (space-separated app-locale codes, e.g. "en de ja ar") renders one
# localized set per locale, pulling headline/subtitle from
# doc/screenshots/captions/<locale>.json (English fallback per key). The default
# ("en") writes the English shots straight into doc/marketing/<target>/<platform>/;
# any other locale gets its own <locale>/ subfolder so the store upload can map
# each folder to a store listing language.
compose() {
  local target="$1" platform="$2"
  [[ "${SKIP_COMPOSE:-0}" == "1" ]] && return 0
  command -v rsvg-convert >/dev/null 2>&1 || {
    warn "rsvg-convert not found; skipping marketing compose (brew install librsvg)"; return 0; }
  local raw="$OUT_ROOT/$target/$platform"
  [[ -d "$raw" ]] || { warn "no raw shots at $raw; skipping compose"; return 0; }
  read -r orient w h <<<"$(platform_geom "$platform")"
  # The app's Mac captures are 2x (capture_macos_screenshots.dart), so frame
  # them on the Mac App Store's largest canvas. The example's stay at 1x.
  [[ "$target" == app && "$platform" == macos ]] && { w=2880; h=1800; }
  local locale
  for locale in ${LOCALES:-en}; do
    local out="$MKT_ROOT/$target/$platform"
    [[ "$locale" != "en" ]] && out="$out/$locale"
    log "[$target] composing $platform marketing [$locale] ($orient ${w}x${h}) → ${out#$REPO_ROOT/}/"
    "${DART_CMD[@]}" run "$SCRIPT_DIR/compose_marketing.dart" \
      --in "$raw" --out "$out" \
      --orientation "$orient" --width "$w" --height "$h" \
      --target "$target" --locale "$locale"
  done
}

# Compose-only mode: re-frame whatever raw shots exist, no device boots.
# Handy for iterating on captions/gradient. (`screenshots.sh compose example`)
if [[ "$MODE" == "compose" ]]; then
  for platform in "${PLATFORMS[@]}"; do
    for t in "${TARGETS[@]}"; do compose "$t" "$platform"; done
  done
  log "done. marketing under $MKT_ROOT/"
  exit 0
fi

# Resolve workspace deps once (covers the app's example dev-dependency).
( cd "$REPO_ROOT" && "${FLUTTER_CMD[@]}" pub get >/dev/null )

# ------------------------------------------------ device boot per OS ----
# Each returns "<flutter-device-id>\t<shot-device>" on stdout, or empty to
# skip. KEEP_BOOTED leaves devices up; otherwise they're shut down at the
# end of the run.
IOS_UDID="" IPAD_UDID="" DUO_UDID="" ANDROID_SERIAL="" ANDROID_STARTED=0

boot_ios() {
  command -v xcrun >/dev/null || { warn "xcrun not found; skipping iOS"; return 1; }
  local list; list="$(xcrun simctl list devices available)"
  IOS_UDID="$(grep -F "$IOS_DEVICE" <<<"$list" | head -1 \
    | grep -oE '[0-9A-F-]{36}' | head -1 || true)"
  # CI runner images rotate device names; fall back to any 6.9" Pro Max, then
  # any iPhone, so the run still produces a portrait capture.
  if [[ -z "$IOS_UDID" ]]; then
    IOS_UDID="$(grep -iE 'iPhone .*Pro Max' <<<"$list" | head -1 \
      | grep -oE '[0-9A-F-]{36}' | head -1 || true)"
    [[ -n "$IOS_UDID" ]] && warn "'$IOS_DEVICE' unavailable; using a Pro Max simulator instead"
  fi
  if [[ -z "$IOS_UDID" ]]; then
    IOS_UDID="$(grep -iE 'iPhone' <<<"$list" | head -1 \
      | grep -oE '[0-9A-F-]{36}' | head -1 || true)"
    [[ -n "$IOS_UDID" ]] && warn "no Pro Max simulator; using the first available iPhone"
  fi
  [[ -z "$IOS_UDID" ]] && { warn "no available iPhone simulator; skipping iOS"; return 1; }
  log "booting iOS simulator $IOS_DEVICE ($IOS_UDID)"
  xcrun simctl boot "$IOS_UDID" 2>/dev/null || true
  open -a Simulator
  xcrun simctl bootstatus "$IOS_UDID" -b || true
  return 0
}

boot_ipad() {
  command -v xcrun >/dev/null || { warn "xcrun not found; skipping iPad"; return 1; }
  IPAD_UDID="$(xcrun simctl list devices available | grep -F "$IPAD_DEVICE" \
    | head -1 | grep -oE '[0-9A-F-]{36}' | head -1 || true)"
  [[ -z "$IPAD_UDID" ]] && { warn "no '$IPAD_DEVICE' simulator; skipping iPad"; return 1; }
  log "booting iPad simulator $IPAD_DEVICE ($IPAD_UDID)"
  xcrun simctl boot "$IPAD_UDID" 2>/dev/null || true
  open -a Simulator
  xcrun simctl bootstatus "$IPAD_UDID" -b || true
  return 0
}

boot_duo() {
  [[ -n "$DUO_UDID" ]] && return 0
  command -v xcrun >/dev/null || { warn "xcrun not found; skipping iPhone Duo"; return 1; }
  DUO_UDID="$(xcrun simctl list devices available | grep -F "$DUO_DEVICE" \
    | head -1 | grep -oE '[0-9A-F-]{36}' | head -1 || true)"
  [[ -z "$DUO_UDID" ]] && {
    warn "no '$DUO_DEVICE' simulator (needs Xcode 27.1+ with the iOS 27.1 runtime); skipping"
    return 1; }
  log "booting iPhone Duo simulator $DUO_DEVICE ($DUO_UDID)"
  xcrun simctl boot "$DUO_UDID" 2>/dev/null || true
  open -a Simulator
  xcrun simctl bootstatus "$DUO_UDID" -b || true
  # Xcode notes: Duo screenshots can be black for a few minutes after boot.
  return 0
}

# duo_pose <pose> - simctl cannot fold the device, so ask for the pose.
duo_pose() {
  [[ "${DUO_POSE_READY:-0}" == "1" ]] && return 0
  if [[ -t 0 ]]; then
    read -r -p "Set the iPhone Duo simulator to '$1' in Device Hub, then press Enter... " _
  else
    warn "not interactive: assuming the iPhone Duo is already '$1' (size check still applies)"
  fi
}

ANDROID_ADB=""
boot_android() {
  local sdk="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-$HOME/Library/Android/sdk}}"
  local emu="$sdk/emulator/emulator"
  ANDROID_ADB="$(command -v adb || echo "$sdk/platform-tools/adb")"
  [[ -x "$emu" && -x "$ANDROID_ADB" ]] || { warn "Android SDK/emulator not found; skipping android"; return 1; }
  local avd="${ANDROID_AVD:-}"
  [[ -z "$avd" ]] && avd="$("$emu" -list-avds | head -1 || true)"
  [[ -z "$avd" ]] && { warn "no AVD found; skipping android"; return 1; }
  ANDROID_SERIAL="$("$ANDROID_ADB" devices | awk '/^emulator-/{print $1; exit}')"
  if [[ -z "$ANDROID_SERIAL" ]]; then
    log "booting Android emulator $avd"
    "$emu" -avd "$avd" -no-snapshot-save -no-boot-anim -gpu auto >/tmp/dart_pdf_emulator.log 2>&1 &
    ANDROID_STARTED=1
    "$ANDROID_ADB" wait-for-device
    until [[ "$("$ANDROID_ADB" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" == "1" ]]; do
      sleep 2
    done
    ANDROID_SERIAL="$("$ANDROID_ADB" devices | awk '/^emulator-/{print $1; exit}')"
  else
    log "reusing running emulator $ANDROID_SERIAL"
  fi
  return 0
}

cleanup() {
  [[ "${KEEP_BOOTED:-0}" == "1" ]] && return
  [[ -n "$IOS_UDID" ]] && xcrun simctl shutdown "$IOS_UDID" 2>/dev/null || true
  [[ -n "$IPAD_UDID" ]] && xcrun simctl shutdown "$IPAD_UDID" 2>/dev/null || true
  [[ -n "$DUO_UDID" ]] && xcrun simctl shutdown "$DUO_UDID" 2>/dev/null || true
  [[ "$ANDROID_STARTED" == "1" && -n "$ANDROID_SERIAL" ]] && \
    "$ANDROID_ADB" -s "$ANDROID_SERIAL" emu kill 2>/dev/null || true
}
trap cleanup EXIT

# ---------------------------------------------------------- run loop ----
for platform in "${PLATFORMS[@]}"; do
  case "$platform" in
    macos)
      [[ "$(uname)" == "Darwin" ]] || { warn "not macOS; skipping macos"; continue; }
      for t in "${TARGETS[@]}"; do capture "$t" macos macos ""; compose "$t" macos; done
      ;;
    ios)
      boot_ios || continue
      for t in "${TARGETS[@]}"; do capture "$t" "$IOS_UDID" ios "$IOS_UDID"; compose "$t" ios; done
      ;;
    ipad)
      boot_ipad || continue
      for t in "${TARGETS[@]}"; do capture "$t" "$IPAD_UDID" ios "$IPAD_UDID" ipad; compose "$t" ipad; done
      ;;
    ios-duo-outer|ios-duo-inner)
      boot_duo || continue
      read -r duo_disp duo_pose_name duo_sizes <<<"$(duo_display "$platform")"
      duo_pose "$duo_pose_name"
      for t in "${TARGETS[@]}"; do
        capture "$t" "$DUO_UDID" ios "$DUO_UDID" "$platform" "$duo_disp" "$duo_sizes"
        compose "$t" "$platform"
      done
      ;;
    android)
      boot_android || continue
      for t in "${TARGETS[@]}"; do capture "$t" "$ANDROID_SERIAL" android "$ANDROID_SERIAL"; compose "$t" android; done
      ;;
  esac
done

log "done. raw under $OUT_ROOT/ - marketing under $MKT_ROOT/"
