# The map changes to night and back while navigating: does the app survive, and if not, why?
# Sourced by run.sh.
. "$HERE/common.sh"
EXC="/data/media/0/Android/data/$PKG/files/exception.log"
first_start
setpref car string daynight_mode APP_THEME; setpref default string daynight_mode APP_THEME; setpref "" string daynight_mode APP_THEME
launch; sleep 30
for i in $(seq 1 40); do adb logcat -d 2>/dev/null | grep -qE 'Replaced camera database|from network' && break; sleep 5; done; stamp "camera list stored"
tap_id map_my_location_button; sleep 6; quick map
declare -A TRIES DIED
report() {  # WHAT PID_BEFORE
  local now; now="$(pid)"; TRIES[$1]=$((${TRIES[$1]:-0} + 1))
  if [ -n "$2" ] && [ "$2" = "$now" ]; then stamp "$1 ${TRIES[$1]}: ok"; return 0; fi
  DIED[$1]=$((${DIED[$1]:-0} + 1)); stamp "$1 ${TRIES[$1]}: THE APP DIED (process $2, now ${now:-none})"
  timeout 30 adb logcat -d -b crash 2>/dev/null | cut -c1-240 | tail -n 70
  echo "--- exception.log"; timeout 30 adb shell "tail -n 60 $EXC" 2>/dev/null | cut -c1-240
  adb logcat -b crash -c 2>/dev/null || true
  adb shell am force-stop "$PKG"; launch; sleep 25; back; navigate; return 1
}
navigate() { api "$NAV"; sleep 20; snap "nav"; tap_text "Keep active" && sleep 3; drive 5 50; }
echo "--- exception.log at the start"; timeout 30 adb shell "tail -n 40 $EXC" 2>/dev/null | cut -c1-240
adb logcat -b crash -c 2>/dev/null || true
both() {
  local i p
  for i in 1 2 3 4; do
    p="$(pid)"; adb shell cmd uimode night yes >/dev/null; sleep 4; drive 3 50; [ "$i" = 1 ] && quick "$1-system-night"; report "$1, phone changes to dark" "$p"
    p="$(pid)"; adb shell cmd uimode night no >/dev/null; sleep 4; drive 3 50; [ "$i" = 1 ] && quick "$1-system-day"; report "$1, phone changes to light" "$p"
  done
  for i in 1 2 3; do for m in NIGHT DAY; do
    p="$(pid)"; adb forward tcp:8700 "jdwp:$p" >/dev/null
    timeout 150 python3 "$HERE/debugger.py" net.osmand.plus.activities.MapActivity.getMapView \
      "eval this.settings.DAYNIGHT_MODE.set(net.osmand.plus.settings.enums.DayNightMode.$m)" | grep -E 'Breakpoint|= (true|false)$'
    sleep 3; drive 3 50; [ "$i" = 1 ] && quick "$1-debugger-$m"; report "$1, debugger sets $m" "$p"
  done; done
}
navigate; both upright
rotate 1; sleep 4; both sideways; rotate 0
echo; echo "RESULT for $(basename "$APK")"
for k in "${!TRIES[@]}"; do echo "RESULT   $k: died ${DIED[$k]:-0} of ${TRIES[$k]} times"; done | sort
true
