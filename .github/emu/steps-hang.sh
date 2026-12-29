# The app twice stopped responding after the debugger had switched on the simulated
# drive. Repeats that, and keeps the stack of the main thread. Sourced by run.sh.
. "$HERE/common.sh"
first_start
launch; sleep 40
for i in $(seq 1 40); do adb logcat -d 2>/dev/null | grep -q 'from network' && break; sleep 5; done; stamp "camera list stored"
trace() {  # NAME: the stacks of the app's threads, without waiting for the system to notice
  local p; p="$(pid)"; [ -n "$p" ] || { echo "  (no process)"; return; }
  adb shell "ls -t /data/anr | head -n 1" >/dev/null
  adb shell kill -3 "$p"; sleep 3
  local f; f="$(adb shell 'ls -t /data/anr | head -n 1' | tr -d '\r')"
  adb exec-out cat "/data/anr/$f" > "$OUT/trace-$1.txt" 2>/dev/null
  awk '/^"main"/{on=1} on{print} on&&/^$/{exit}' "$OUT/trace-$1.txt" | head -n 45
}
responds() {  # does the main thread still answer?
  timeout 12 adb shell dumpsys activity top 2>/dev/null | grep -q 'View Hierarchy:'
}
for try in 1 2 3 4 5; do
  stamp "=== attempt $try"
  LAT=389072; fix -77.0369 38.9072
  api "$NAV"; sleep 20
  snap "try-$try-nav"; tap_text "Keep active"; sleep 2
  drive 4 40
  adb forward tcp:8700 "jdwp:$(pid)" >/dev/null
  timeout 150 python3 "$HERE/debugger.py" net.osmand.plus.activities.MapActivity.getMapView \
    ${HANG_CMDS:+"$HANG_CMDS"} 'set this.settings.simulateNavigation = true' 'set this.settings.simulateNavigationMode = "const_mode"' \
    'set this.settings.simulateNavigationSpeed = 40' 'print this.settings.simulateNavigation' | grep -E 'Breakpoint|= true$'
  drive 1 40
  responds && stamp "answers after the debugger" || { stamp "HANGS after the debugger"; trace "try-$try-a"; }
  api "flockfree.api://stop_navigation"; sleep 5
  responds && stamp "answers after stopping" || { stamp "HANGS after stopping"; trace "try-$try-b"; }
  api "flockfree.api://add_map_marker?lat=38.9150&lon=-77.0300&name=Marker"; sleep 9
  responds && stamp "answers after the marker" || { stamp "HANGS after the marker"; trace "try-$try-c"; }
  back; sleep 6
  responds && stamp "answers after back" || { stamp "HANGS after back"; trace "try-$try-d"; }
  adb shell am force-stop "$PKG"; sleep 2; launch; sleep 25
done
adb shell 'ls -la /data/anr' | tail -n 5
true
