# "Version 1" of the map rendering engine (the old renderer draws the whole map):
# does the app start, and do the main screens work? Sourced by run.sh.
. "$HERE/common.sh"
PREFS="/data/data/$PKG/shared_prefs/com.yetiwurks.flockfree.settings.xml"
engine() {  # what the settings file says, and which map view is on screen
  echo "  setting: $(timeout 30 adb exec-out cat "$PREFS" 2>/dev/null | grep -oE 'name="use_opengl_render" value="[a-z]+"' || echo 'use_opengl_render not stored (default)')"
  echo "  map views: $(grep -oE '(AtlasMapRendererView|OsmAndMapSurfaceView|OsmAndMapLayersView)\{[0-9a-f]+ [VIG]' "$LASTVH" 2>/dev/null | sed -E 's/\{[0-9a-f]+ / /' | tr '\n' ';')"
}
problems() {  # errors of the new engine's library that did not close the app
  timeout 60 adb logcat -d 2>/dev/null | grep -E 'UnsatisfiedLinkError|NoClassDefFoundError|ExceptionInInitializerError' | sed -E 's/^[0-9-]+ [0-9:.]+ +[0-9]+ +[0-9]+ //' | sort | uniq -c | head -n 6
}

first_start
stamp "0. a start with the new engine (Version 2), for comparison"
launch; sleep 30
for i in $(seq 1 40); do adb logcat -d 2>/dev/null | grep -qE 'Replaced camera database|from network' && break; sleep 5; done; stamp "camera list stored"
tap_id map_my_location_button; sleep 8
quick v2-map; engine

stamp "1. starting with Version 1"
adb shell am force-stop "$PKG"
setpref '' boolean use_opengl_render false
STARTS=0; DIED=0
for i in 1 2 3; do
  adb shell am force-stop "$PKG"; adb logcat -b crash -c 2>/dev/null || true
  launch; sleep 12; a="$(pid)"; sleep 18; b="$(pid)"
  STARTS=$((STARTS + 1))
  if [ -n "$a" ] && [ "$a" = "$b" ]; then stamp "start $i with Version 1: ok"
  else DIED=$((DIED + 1)); stamp "start $i with Version 1: THE APP DIED (process ${a:-none}, now ${b:-none})"; why 3; fi
  quick "v1-start-$i"; engine
done
echo "RESULT for $(basename "$APK")"
echo "RESULT   start with Version 1: died $DIED of $STARTS times"

if [ "$DIED" = 0 ]; then
  stamp "2. the map"
  tap_id map_my_location_button; sleep 10
  quick v1-map; engine
  rotate 1; sleep 4; quick v1-map-turned
  rotate 0; sleep 4
  alive "map" && echo "RESULT   map: ok" || echo "RESULT   map: THE APP LEFT THE SCREEN"

  stamp "3. route planning"
  api "google.navigation:q=38.9365,-77.0730"; sleep 25
  snap v1-plan-first
  tap_text "Keep active" && sleep 5
  quick v1-plan
  back; sleep 3; quick v1-plan-collapsed
  alive "route planning" && echo "RESULT   route planning: ok" || echo "RESULT   route planning: THE APP LEFT THE SCREEN"

  stamp "4. navigation"
  api "$NAV"; sleep 18
  quick v1-nav
  drive 14 62; quick v1-nav-moving
  drive 4 62; quick v1-nav-moving-2
  rotate 1; sleep 3; drive 4 62; quick v1-nav-turned
  rotate 0; sleep 3; drive 2 62; quick v1-nav-turned-back
  alive "navigation" && echo "RESULT   navigation: ok" || echo "RESULT   navigation: THE APP LEFT THE SCREEN"

  stamp "5. the screen to add a favorite"
  api "flockfree.api://stop_navigation"; sleep 5
  timeout 30 adb shell input swipe 540 1000 540 1000 900; sleep 4
  quick v1-context-menu
  tap_id context_menu_fav_view || tap 138 2030
  sleep 7
  quick v1-favorite-editor
  alive "favorite" && echo "RESULT   favorite: ok" || echo "RESULT   favorite: THE APP LEFT THE SCREEN"
  back; back; back; launch; sleep 5

  stamp "6. a map marker"
  api "flockfree.api://add_map_marker?lat=38.9150&lon=-77.0300&name=Marker"; sleep 9
  back; sleep 3
  tap_id map_my_location_button; sleep 6
  quick v1-marker
  alive "marker" && echo "RESULT   marker: ok" || echo "RESULT   marker: THE APP LEFT THE SCREEN"

  stamp "7. back to Version 2"
  adb shell am force-stop "$PKG"
  setpref '' boolean use_opengl_render true
  launch; sleep 12; a="$(pid)"; sleep 18; b="$(pid)"
  quick v2-again; engine
  if [ -n "$a" ] && [ "$a" = "$b" ]; then echo "RESULT   back to Version 2: ok"; else echo "RESULT   back to Version 2: THE APP DIED"; why 3; fi
fi
echo "RESULT   errors of the new engine's library in the log:"
problems
true
