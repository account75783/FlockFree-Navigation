#!/usr/bin/env bash
# Boots an Android emulator on the GitHub runner, installs the debug APK and
# runs steps.sh, which takes screenshots and dumps of what is on screen.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
OUT="$PWD/out"; mkdir -p "$OUT"
API="${EMU_API:-35}"
IMG="system-images;android-${API};google_apis;x86_64"
SDK="${ANDROID_HOME:-$ANDROID_SDK_ROOT}"
TOOLS="$SDK/cmdline-tools/latest/bin"
export PATH="$SDK/platform-tools:$SDK/emulator:$TOOLS:$PATH"

yes | sdkmanager --licenses >/dev/null 2>&1 || true
sdkmanager "emulator" "platform-tools" "$IMG" >/dev/null
echo no | avdmanager create avd -n shots -k "$IMG" -d pixel_7 --force >/dev/null
{ echo "hw.ramSize=4096"; echo "disk.dataPartition.size=6G"; echo "hw.keyboard=yes"; } >> "$HOME/.android/avd/shots.avd/config.ini"

emulator -avd shots -no-window -gpu swiftshader_indirect -noaudio -no-boot-anim -no-snapshot \
  -camera-back none -camera-front none > "$OUT/emulator.log" 2>&1 &
adb wait-for-device
for i in $(seq 1 180); do
  [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ] && break
  sleep 2
done
echo "booted after ~$((i * 2)) s: Android $(adb shell getprop ro.build.version.release | tr -d '\r') (API $(adb shell getprop ro.build.version.sdk | tr -d '\r'))"
adb shell settings put global window_animation_scale 0
adb shell settings put global transition_animation_scale 0
adb shell settings put global animator_duration_scale 0
adb shell settings put system accelerometer_rotation 0
adb shell input keyevent 82 || true

APK="$(find apk -name '*.apk' | head -n 1)"
echo "installing $APK"
adb install -r -g "$APK" | tail -n 1
export PKG="$(adb shell pm list packages | tr -d '\r' | sed -n 's/^package:\(com\.yetiwurks\.flockfree.*\)$/\1/p' | head -n 1)"
echo "package: $PKG"

N=0
shot() { adb exec-out screencap -p > "$OUT/$1.png" || true; }
dump() {
  adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1 || true
  adb exec-out cat /sdcard/ui.xml > "$OUT/$1.xml" 2>/dev/null || true
}
# snap NAME: numbered screenshot + what is on screen + overlapping elements
snap() {
  N=$((N + 1)); local name; name="$(printf '%02d-%s' "$N" "$1")"
  shot "$name"; dump "$name"
  echo "=== $name"
  python3 "$HERE/ui.py" texts "$OUT/$name.xml" | tee "$OUT/$name.txt"
  python3 "$HERE/ui.py" overlaps "$OUT/$name.xml" | tee -a "$OUT/$name.txt"
  LAST="$OUT/$name.xml"
}
# tap_text TEXT...: taps the first element on the last dump that matches
tap_text() {
  local xy; xy="$(python3 "$HERE/ui.py" find "$LAST" "$@")" || { echo "  (not on screen: $*)"; return 1; }
  echo "  tap '$*' at $xy"; adb shell input tap $xy; sleep "${TAP_WAIT:-3}"
}
tap() { adb shell input tap "$1" "$2"; sleep "${TAP_WAIT:-3}"; }
back() { adb shell input keyevent 4; sleep 2; }
rotate() { adb shell settings put system user_rotation "$1"; sleep 4; }

set +e
. "$HERE/steps.sh"
set -e

adb logcat -d -t 4000 > "$OUT/logcat.txt" 2>/dev/null || true
grep -nE 'FATAL EXCEPTION|AndroidRuntime|ANR in' "$OUT/logcat.txt" | head -n 20 || true
adb emu kill >/dev/null 2>&1 || true
ls -la "$OUT" | head -n 80
