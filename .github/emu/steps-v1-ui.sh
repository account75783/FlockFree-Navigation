# Changes the map rendering engine in the settings, as a user would, and starts the
# app again after each change. Sourced by run.sh.
. "$HERE/common.sh"
choose() {  # NAME ID: OsmAnd settings > Map rendering engine > the entry with this id, then back to the map
  timeout 60 adb shell "am start -n $PKG/net.osmand.plus.activities.MapActivity --es openSettings GLOBAL_SETTINGS" >/dev/null 2>&1; sleep 7
  snap "$1-settings"
  tap_text "Map rendering engine" || { stamp "could not open the dialog"; return 1; }
  sleep 2; snap "$1-dialog"
  tap_text "$2" || { stamp "could not choose $2"; return 1; }
  sleep 15
  snap "$1-chosen"
  back; sleep 4
  quick "$1-map"; engine
}
starts() {  # NAME: three starts, and how many of them died
  local i a b died=0
  for i in 1 2 3; do
    adb shell am force-stop "$PKG"; adb logcat -b crash -c 2>/dev/null || true
    launch; sleep 12; a="$(pid)"; sleep 18; b="$(pid)"
    if [ -n "$a" ] && [ "$a" = "$b" ]; then stamp "start $i, $1: ok"
    else died=$((died + 1)); stamp "start $i, $1: THE APP DIED (process ${a:-none}, now ${b:-none})"; why 3; fi
    quick "start-$i"; engine
  done
  echo "RESULT   starts with $1: died $died of 3 times"
  return "$died"
}

first_start
launch; sleep 30
for i in $(seq 1 40); do adb logcat -d 2>/dev/null | grep -qE 'Replaced camera database|from network' && break; sleep 5; done; stamp "camera list stored"
tap_id map_my_location_button; sleep 8
quick v2-map; engine
echo "RESULT for $(basename "$APK")"

stamp "1. Version 1 chosen in the settings"
choose to-v1 legacy_rendering
alive "after choosing Version 1" && echo "RESULT   choosing Version 1 while the app runs: ok" || echo "RESULT   choosing Version 1 while the app runs: THE APP LEFT THE SCREEN"
tap_id map_my_location_button; sleep 8; quick v1-map; engine

stamp "2. starting again with Version 1"
if starts "Version 1"; then
  tap_id map_my_location_button; sleep 8; quick v1-map-after-start; engine

  stamp "3. Version 2 chosen in the settings"
  choose to-v2 opengl_rendering
  alive "after choosing Version 2" && echo "RESULT   choosing Version 2 while the app runs: ok" || echo "RESULT   choosing Version 2 while the app runs: THE APP LEFT THE SCREEN"
  tap_id map_my_location_button; sleep 8; quick v2-map-chosen; engine

  stamp "4. starting again with Version 2"
  starts "Version 2"
  tap_id map_my_location_button; sleep 8; quick v2-map-after-start; engine
fi

stamp "5. the adb command that switches a stuck app back to Version 2 without clearing its data"
adb shell am force-stop "$PKG"
setpref '' boolean use_opengl_render false
engine | head -n 1
adb shell "run-as $PKG sed -i -E 's/(use_opengl_render. value=.)false/\1true/' shared_prefs/com.yetiwurks.flockfree.settings.xml"; echo "  exit code of the command: $?"
engine | head -n 1
launch; sleep 12; a="$(pid)"; sleep 18; b="$(pid)"
quick rescued; engine
if [ -n "$a" ] && [ "$a" = "$b" ] && timeout 30 adb exec-out cat "$PREFS" | grep -q 'name="use_opengl_render" value="true"'; then echo "RESULT   rescue command: ok"; else echo "RESULT   rescue command: DID NOT WORK"; fi

echo "RESULT   errors of the new engine's library in the log:"
problems
true
