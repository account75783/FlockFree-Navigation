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

export ANDROID_AVD_HOME="$HOME/.android/avd"
mkdir -p "$ANDROID_AVD_HOME"
yes | sdkmanager --licenses >/dev/null 2>&1 || true
sdkmanager "emulator" "platform-tools" "$IMG" 2>&1 | tail -n 4
echo no | avdmanager create avd -n shots -k "$IMG" -d pixel_7 --force 2>&1 | tail -n 6
ls -la "$ANDROID_AVD_HOME" || true
{ echo "hw.ramSize=4096"; echo "disk.dataPartition.size=6G"; echo "hw.keyboard=yes"; } >> "$ANDROID_AVD_HOME/shots.avd/config.ini"

stamp() { echo "[$(date -u +%H:%M:%S)] $*"; }
ls -l /dev/kvm || true
emulator -accel-check || true
stamp "starting the emulator"
emulator -avd shots -no-window -gpu swiftshader_indirect -noaudio -no-boot-anim -no-snapshot \
  -camera-back none -camera-front none > "$OUT/emulator.log" 2>&1 &
EMU_PID=$!
booted=0
for i in $(seq 1 150); do
  if ! kill -0 "$EMU_PID" 2>/dev/null; then stamp "the emulator process ended"; break; fi
  if [ "$(timeout 10 adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ]; then booted=1; break; fi
  sleep 4
done
if [ "$booted" != 1 ]; then
  stamp "the emulator did not boot"; tail -n 60 "$OUT/emulator.log"; exit 1
fi
stamp "booted: Android $(adb shell getprop ro.build.version.release | tr -d '\r') (API $(adb shell getprop ro.build.version.sdk | tr -d '\r'))"
adb shell settings put global window_animation_scale 0
adb shell settings put global transition_animation_scale 0
adb shell settings put global animator_duration_scale 0
adb shell settings put system accelerometer_rotation 0
# the launcher of the emulator is slow without a graphics card; its
# "isn't responding" message would cover every screenshot
adb shell settings put global hide_error_dialogs 1
adb shell input keyevent 82 || true

APK="$(find apk -name '*.apk' | head -n 1)"
stamp "installing $APK"
timeout 900 adb install -r -g "$APK" | tail -n 1
stamp "installed"
export PKG="$(adb shell pm list packages | tr -d '\r' | sed -n 's/^package:\(com\.yetiwurks\.flockfree.*\)$/\1/p' | head -n 1)"
echo "package: $PKG"

N=0
shot() { timeout 60 adb exec-out screencap -p > "$OUT/$1.png" || true; }
dump() {
  # uiautomator needs an idle screen and the map never is; the view hierarchy
  # of the top activity is always available
  timeout 30 adb shell rm -f /sdcard/ui.xml >/dev/null 2>&1 || true
  timeout 25 adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1 || true
  timeout 30 adb exec-out cat /sdcard/ui.xml > "$OUT/$1.xml" 2>/dev/null || true
  timeout 40 adb shell dumpsys activity top > "$OUT/$1.vh.txt" 2>/dev/null || true
  timeout 20 adb shell dumpsys window | grep -E 'mCurrentFocus|mFocusedApp' | head -n 2 || true
}
# closes a system "isn't responding" message if one is up
clear_anr() {
  local i xy
  for i in 1 2 3; do
    timeout 20 adb shell dumpsys window 2>/dev/null | grep -q 'Application Not Responding' || return 0
    timeout 25 adb shell uiautomator dump /sdcard/anr.xml >/dev/null 2>&1 || true
    timeout 30 adb exec-out cat /sdcard/anr.xml > "$OUT/anr.xml" 2>/dev/null || true
    xy="$(python3 "$HERE/ui.py" find "$OUT/anr.xml" "Wait" 2>/dev/null)" || xy="540 1316"
    echo "  (closing a system 'not responding' message at $xy)"
    timeout 30 adb shell input tap $xy; sleep 3
  done
}
# snap NAME: numbered screenshot + what is on screen + overlapping elements
snap() {
  clear_anr
  N=$((N + 1)); local name; name="$(printf '%02d-%s' "$N" "$1")"
  shot "$name"; dump "$name"
  stamp "=== $name"
  python3 "$HERE/ui.py" texts "$OUT/$name.xml" 2>/dev/null | tee "$OUT/$name.txt"
  python3 "$HERE/vh.py" "$OUT/$name.vh.txt" --list | tee -a "$OUT/$name.txt"
  LAST="$OUT/$name.xml"; LASTVH="$OUT/$name.vh.txt"
}
# quick NAME: the same without the slow accessibility dump
quick() {
  clear_anr
  N=$((N + 1)); local name; name="$(printf '%02d-%s' "$N" "$1")"
  shot "$name"
  timeout 40 adb shell dumpsys activity top > "$OUT/$name.vh.txt" 2>/dev/null || true
  stamp "=== $name"
  python3 "$HERE/vh.py" "$OUT/$name.vh.txt" --list | tee "$OUT/$name.txt"
  LASTVH="$OUT/$name.vh.txt"
}
# tap_id ID: taps the middle of the view with this id, from the last dump
tap_id() {
  local xy; xy="$(python3 "$HERE/vh.py" "$LASTVH" --center "$1")" || { echo "  (not shown: $1)"; return 1; }
  echo "  tap $1 at $xy"; timeout 30 adb shell input tap $xy; sleep "${TAP_WAIT:-3}"
}
# tap_text TEXT...: taps the first element on the last dump that matches
tap_text() {
  local xy; xy="$(python3 "$HERE/ui.py" find "$LAST" "$@")" || { echo "  (not on screen: $*)"; return 1; }
  echo "  tap '$*' at $xy"; timeout 30 adb shell input tap $xy; sleep "${TAP_WAIT:-3}"
}
tap() { timeout 30 adb shell input tap "$1" "$2"; sleep "${TAP_WAIT:-3}"; }
# alive: says so (and starts the app again) if the app is no longer on screen
alive() {
  if timeout 20 adb shell dumpsys window 2>/dev/null | grep -E 'mCurrentFocus' | grep -q "$PKG"; then return 0; fi
  stamp "*** THE APP IS NO LONGER ON SCREEN ($1)"
  timeout 30 adb logcat -d -t 400 2>/dev/null | grep -E 'Fatal signal|Abort message|FATAL EXCEPTION|ANR in' | head -n 5
  timeout 60 adb shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
  sleep 25
  return 1
}
back() { timeout 30 adb shell input keyevent 4; sleep 2; }
rotate() {
  timeout 30 adb shell settings put system accelerometer_rotation 0
  timeout 30 adb shell settings put system user_rotation "$1"
  timeout 30 adb shell wm user-rotation lock "$1" >/dev/null 2>&1 || true
  sleep 5
  timeout 20 adb shell dumpsys window displays | grep -oE 'mCurrentRotation=[A-Z_0-9]+|cur=[0-9]+x[0-9]+' | sort -u | tr '\n' ' '; echo
}

set +e
. "$HERE/${STEPS:-steps.sh}"
set -e

timeout 120 adb logcat -d > "$OUT/logcat-all.txt" 2>/dev/null || true
grep -E "AndroidRuntime|has died|ANR in|Killing [0-9]+:$PKG|lowmemorykiller|Out of memory|Fatal signal|am_crash" "$OUT/logcat-all.txt" | grep -v "uiautomator\|boot image\|lock profiling\|RuntimeInit\|Shutting down VM" > "$OUT/deaths.txt" || true
grep -iE "Routing|RouteProvider|route calc|recalc|FlockFree|avoid|camera data" "$OUT/logcat-all.txt" | tail -n 3000 | cut -c1-300 > "$OUT/route.txt" || true
tail -n 6000 "$OUT/logcat-all.txt" > "$OUT/logcat.txt"; rm -f "$OUT/logcat-all.txt"
echo "--- the app's own crash record"; timeout 30 adb shell "tail -n 150 /data/media/0/Android/data/$PKG/files/exception.log" 2>/dev/null | tee "$OUT/exception.txt" | cut -c1-220 || true
echo "--- crash buffer"; timeout 30 adb logcat -d -b crash 2>/dev/null | cut -c1-220 | head -n 120 || true
echo "--- deaths"; grep -E "$PKG|flockfree|lowmemory|Out of memory|FATAL|Exception" "$OUT/deaths.txt" | cut -c1-220 | tail -n 40 || true
grep -nE 'FATAL EXCEPTION|AndroidRuntime|ANR in' "$OUT/logcat.txt" | head -n 20 || true
adb emu kill >/dev/null 2>&1 || true
ls -la "$OUT" | head -n 80
