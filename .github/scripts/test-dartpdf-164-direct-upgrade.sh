#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C
app=dev.milanko.dartpdf
old="$RUNNER_TEMP/dartpdf-1611-published.apk"
new="$RUNNER_TEMP/dartpdf-164-upgrade.apk"
check_sha() { printf '%s  %s\n' "$1" "$2" | sha256sum -c; }
check_sha 30211dc7815dc28579e9ed2314092a4c1f5a3f62d2b9997309ac1c911a371c0b "$old"
check_sha f7b6147c44042b86c498259ae0f8706123cdae0cc793afa07ed41113cf92e8f6 "$new"
adb devices | awk '$1 ~ /^emulator-[0-9]+$/ && $2 == "device" {n++} ($2=="device" || $2=="unauthorized") {all++} END {exit !(n==1 && all==1)}'
export ANDROID_SERIAL=$(adb devices | awk '$1 ~ /^emulator-[0-9]+$/ && $2=="device" {print $1}')
test -n "$ANDROID_SERIAL"
test "$(adb shell getprop sys.boot_completed | tr -d '\r')" = 1
adb shell svc wifi disable
adb shell svc data disable
if adb shell pm path "$app" >/dev/null 2>&1; then
  echo 'The isolated emulator is not clean.' >&2
  exit 1
fi
adb install "$old"
pkg() { adb shell dumpsys package "$app" | tr -d '\r'; }
launch() {
  local component out dump
  component=$(adb shell cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.LAUNCHER "$app" | tr -d '\r' | tail -n 1)
  [[ "$component" =~ ^dev\.milanko\.dartpdf/[a-zA-Z0-9._]+$ ]]
  out=$(adb shell am start -W -n "$component" | tr -d '\r')
  grep -Eq '^Status: ok$' <<< "$out"
  sleep 12
  adb shell pidof "$app" | grep -q '[0-9]'
  dump=$(adb shell dumpsys activity activities | tr -d '\r')
  grep -Eq '(mResumedActivity:|topResumedActivity=).*dev\.milanko\.dartpdf/' <<< "$dump"
}
before=$(pkg)
grep -Eq 'versionCode=55([[:space:]]|$)' <<< "$before"
grep -Eq 'versionName=16\.1\.1$' <<< "$before"
uid=$(sed -nE 's/^[[:space:]]*(userId|appId)=([0-9]+).*$/\2/p' <<< "$before" | head -n1)
first=$(sed -n 's/^[[:space:]]*firstInstallTime=//p' <<< "$before" | head -n1)
test -n "$uid" && test -n "$first"
launch
adb shell am force-stop "$app"
adb install -r "$new"
after=$(pkg)
grep -Eq 'versionCode=59([[:space:]]|$)' <<< "$after"
grep -Eq 'versionName=16\.4\.0$' <<< "$after"
test "$(sed -nE 's/^[[:space:]]*(userId|appId)=([0-9]+).*$/\2/p' <<< "$after" | head -n1)" = "$uid"
test "$(sed -n 's/^[[:space:]]*firstInstallTime=//p' <<< "$after" | head -n1)" = "$first"
launch
printf '%s\n' 'Verified clean install and launch of DartPDF 16.1.1+55, in-place update, and foreground launch of exact DartPDF 16.4.0+59. Package dev.milanko.dartpdf, same Android UID and first-install timestamp.' | tee -a "$GITHUB_STEP_SUMMARY"
