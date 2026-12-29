# Pictures of every state of the map screen. Sourced by run.sh.
. "$HERE/common.sh"
first_start
launch; sleep 40

stamp "main map"
quick map-first
tap_id map_my_location_button; sleep 8
quick map
rotate 1; quick map-turned; sleep 6; quick map-turned-later
rotate 0; quick map-turned-back
alive "main map"

stamp "adding a favorite"
timeout 30 adb shell input swipe 540 1000 540 1000 900; sleep 4
quick context-menu
tap 138 2030; sleep 7
quick favorite-editor
back; back; back; launch; sleep 6
alive "after the favorite editor"

stamp "route planning"
api "google.navigation:q=38.9365,-77.0730"; sleep 25
snap plan-first
tap_text "Keep active" && sleep 5
quick plan
tap 78 198; quick plan-collapsed
sleep 6; quick plan-collapsed-later
rotate 1; quick plan-turned; sleep 5; quick plan-turned-later
rotate 0; sleep 4; quick plan-turned-back

navigation() {  # NAME: navigation in both directions
  api "$NAV"
  for i in 1 2 3 4 5 6; do quick "$1-start-$i"; done
  sleep 6
  quick "$1"
  sleep 2
  drive 14 62; quick "$1-moving"
  drive 4 62; quick "$1-moving-2"
  rotate 1; sleep 3; quick "$1-turned"
  drive 6 62; quick "$1-turned-moving"
  drive 4 62; quick "$1-turned-moving-2"
  rotate 0; sleep 3; quick "$1-turned-back"
  alive "$1"
}
stamp "navigation by day"
navigation nav

stamp "the faster-route prompt"
# only shown when the traffic server finds a faster route, so the debugger calls it
cat > prompt.jdb <<'J'
stop in net.osmand.plus.activities.MapActivity.updateFlockFreeHudControls(boolean)
J
adb forward tcp:8700 "jdwp:$(pid)" >/dev/null
( cat prompt.jdb; for i in 1 2 3 4 5 6 7 8; do fix -77.0365 38.9200 30 9 40; sleep 1; done
  echo "eval this.showFlockFreeFasterRoutePrompt(300, null)"; sleep 5
  echo "clear net.osmand.plus.activities.MapActivity.updateFlockFreeHudControls(boolean)"; sleep 1
  echo "cont"; sleep 2; echo "quit" ) | timeout 60 jdb -connect com.sun.jdi.SocketAttach:hostname=localhost,port=8700 2>&1 | tail -n 12
drive 2 40; quick prompt
drive 2 40; quick prompt-later

stamp "navigation at night"
api "flockfree.api://stop_navigation"; sleep 5
adb shell am force-stop "$PKG"; sleep 2
setpref car string daynight_mode NIGHT; setpref default string daynight_mode NIGHT; setpref "" string daynight_mode NIGHT
LAT=389072; fix -77.0369 38.9072
launch; sleep 30
quick night-map
navigation night

stamp "navigation with a larger font"
api "flockfree.api://stop_navigation"; sleep 4
adb shell settings put system font_scale 1.3; sleep 8
LAT=389072; fix -77.0369 38.9072
alive "after changing the font size"
navigation bigfont
adb shell settings put system font_scale 1.0

stamp "a map marker, by day"
api "flockfree.api://stop_navigation"; sleep 4
adb shell am force-stop "$PKG"; sleep 2
setpref car string daynight_mode DAY; setpref default string daynight_mode DAY; setpref "" string daynight_mode DAY
LAT=389072; fix -77.0369 38.9072
launch; sleep 30
api "flockfree.api://add_map_marker?lat=38.9150&lon=-77.0300&name=Marker"; sleep 6
back; sleep 2; alive "after adding a marker"
adb shell am force-stop "$PKG"; launch; sleep 25
tap_id map_my_location_button; sleep 6
quick marker
rotate 1; sleep 2; quick marker-turned
rotate 0; sleep 2
api "$NAV"; sleep 22; quick marker-nav
true
