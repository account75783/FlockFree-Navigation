# Repeats what led to a crash message: a marker, turning, navigation again, then night and day.
# Sourced by run.sh.
. "$HERE/common.sh"
EXC="/data/media/0/Android/data/$PKG/files/exception.log"
first_start
setpref car string daynight_mode APP_THEME; setpref default string daynight_mode APP_THEME; setpref "" string daynight_mode APP_THEME
launch; sleep 30
for i in $(seq 1 40); do adb logcat -d 2>/dev/null | grep -qE 'Replaced camera database|from network' && break; sleep 5; done; stamp "camera list stored"
tap_id map_my_location_button; sleep 6; quick map
declare -A TRIES DIED
size() { timeout 20 adb shell "stat -c %s $EXC 2>/dev/null || echo 0" | tr -d '\r'; }
LASTSIZE="$(size)"; P="$(pid)"
adb logcat -b crash -c 2>/dev/null || true
report() {  # WHAT: is it still the same process, and is there a new crash record?
  local now s; now="$(pid)"; s="$(size)"; TRIES[$1]=$((${TRIES[$1]:-0} + 1))
  if [ -n "$P" ] && [ "$P" = "$now" ] && [ "$s" = "$LASTSIZE" ]; then return 0; fi
  DIED[$1]=$((${DIED[$1]:-0} + 1)); stamp "$1 ${TRIES[$1]}: THE APP DIED (process $P, now ${now:-none}, record $LASTSIZE -> $s bytes)"
  timeout 30 adb logcat -d -b crash 2>/dev/null | cut -c1-240 | tail -n 45
  echo "--- exception.log"; [ "$s" -gt "$LASTSIZE" ] && timeout 30 adb shell "tail -c $((s - LASTSIZE)) $EXC" 2>/dev/null | head -n 60 | cut -c1-240
  echo "--- system"; timeout 30 adb logcat -d -t 6000 2>/dev/null | grep -E "has died|am_proc_died|ANR in|Killing .*$PKG|Force stopping $PKG" | tail -n 5 | cut -c1-220
  adb logcat -b crash -c 2>/dev/null || true
  adb shell am force-stop "$PKG"; launch; sleep 25; quick died; back; LASTSIZE="$(size)"; P="$(pid)"; return 1
}
api "flockfree.api://add_map_marker?lat=38.9150&lon=-77.0300&name=Marker"; sleep 9; back; sleep 3
api "$NAV"; sleep 20; snap nav; tap_text "Keep active" && sleep 3
for r in 1 2 3 4 5; do
  stamp "round $r"
  [ "$r" = 1 ] || { api "$NAV"; sleep 15; }
  drive 3 50; report "navigation starts"
  rotate 1; sleep 3; drive 3 50; report "turned"
  rotate 0; sleep 3; drive 3 50; report "turned back"
  api "flockfree.api://stop_navigation"; sleep 5; report "navigation stopped"
  api "$NAV"; sleep 18; drive 3 50; report "navigation starts"
  for i in 1 2 3; do
    adb shell cmd uimode night yes >/dev/null; sleep 3; drive 2 50; report "phone changes to dark"
    adb shell cmd uimode night no >/dev/null; sleep 3; drive 2 50; report "phone changes to light"
  done
  for m in NIGHT DAY; do
    adb forward tcp:8700 "jdwp:$(pid)" >/dev/null
    timeout 150 python3 "$HERE/debugger.py" net.osmand.plus.activities.MapActivity.getMapView \
      "eval this.settings.DAYNIGHT_MODE.set(net.osmand.plus.settings.enums.DayNightMode.$m)" 2>/dev/null | grep -E 'Exception|= (true|false)$'
    sleep 3; drive 3 50; report "debugger sets $m"
  done
  adb forward tcp:8700 "jdwp:$(pid)" >/dev/null
  timeout 150 python3 "$HERE/debugger.py" net.osmand.plus.activities.MapActivity.getMapView \
    "eval this.settings.DAYNIGHT_MODE.set(net.osmand.plus.settings.enums.DayNightMode.APP_THEME)" 2>/dev/null | grep -E 'Exception|= (true|false)$'
  sleep 3; report "debugger sets APP_THEME"
  api "flockfree.api://stop_navigation"; sleep 5; report "navigation stopped"
done
quick end
echo; echo "RESULT for $(basename "$APK")"
for k in "${!TRIES[@]}"; do echo "RESULT   $k: died ${DIED[$k]:-0} of ${TRIES[$k]} times"; done | sort
true
