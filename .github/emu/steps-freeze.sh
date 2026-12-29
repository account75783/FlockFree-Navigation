# The start of steps-sign.sh, where the app froze in three of five runs, on a fresh
# installation each time. Keeps the stacks of all threads. Sourced by run.sh.
. "$HERE/common.sh"
stacks() {
  local f; f="$(adb shell 'ls -t /data/anr 2>/dev/null | head -n 1' | tr -d '\r')"
  [ -n "$f" ] || { echo "  (no trace)"; return; }
  adb exec-out cat "/data/anr/$f" > "$OUT/freeze-$1.txt" 2>/dev/null
  echo "--- main thread"; awk '/^"main"/{on=1} on{print} on&&/^$/{exit}' "$OUT/freeze-$1.txt" | head -n 60
  echo "--- threads that hold or wait for a lock"; grep -nE '^"|waiting to lock|held by|- locked' "$OUT/freeze-$1.txt" | grep -B1 -E 'waiting to lock|held by' | head -n 40
}
for round in 1 2 3; do
  stamp "=== round $round"
  if [ "$round" != 1 ]; then timeout 200 adb uninstall "$PKG" | tail -n 1; timeout 900 adb install -r -g "$APK" | tail -n 1; fi
  adb shell 'rm -f /data/anr/*' ; adb logcat -c
  LAT=389072
  first_start
  launch; sleep 40
  api "$NAV"; sleep 20
  snap "round-$round-nav"; tap_text "Keep active"; sleep 3
  drive 4 40
  adb forward tcp:8700 "jdwp:$(pid)" >/dev/null
  timeout 150 python3 "$HERE/debugger.py" net.osmand.plus.activities.MapActivity.getMapView \
    'set this.settings.simulateNavigation = true' 'set this.settings.simulateNavigationMode = "const_mode"' \
    'set this.settings.simulateNavigationSpeed = 40' 'print this.settings.simulateNavigation' | grep -E 'Breakpoint|= true$'
  drive 1 40
  api "flockfree.api://stop_navigation"; sleep 5
  api "flockfree.api://add_map_marker?lat=38.9150&lon=-77.0300&name=Marker"; sleep 9
  back; sleep 12
  if timeout 20 adb logcat -d 2>/dev/null | grep -q "ANR in $PKG"; then stamp "RESULT round $round: FROZE"; stacks "$round"; else stamp "RESULT round $round: ok"; fi
  adb logcat -d -t 5000 > "$OUT/logcat-$round.txt" 2>/dev/null
done
true
