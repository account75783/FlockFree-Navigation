# The status bar strip, the strip at the bottom edge and the box around the turn cards:
# every way to reach a screen with and without widgets. Sourced by run.sh.
. "$HERE/common.sh"
first_start
launch; sleep 30
for i in $(seq 1 40); do adb logcat -d 2>/dev/null | grep -qE 'Replaced camera database|from network' && break; sleep 5; done; stamp "camera list stored"
round() {  # NAME: navigation upright, sideways, upright, then stopped
  api "$NAV"; sleep 20
  snap "$1-nav-first"; tap_text "Keep active" && sleep 3
  drive 6 50; quick "$1-nav"
  rotate 1; sleep 3; drive 3 50; quick "$1-nav-turned"
  rotate 0; sleep 3; drive 3 50; quick "$1-nav-turned-back"
  timeout 30 adb shell input swipe 540 1100 540 1100 900; sleep 4; quick "$1-nav-place-menu"
  back; sleep 4; drive 2 50; quick "$1-nav-menu-closed"
  timeout 60 adb shell "am start -n $PKG/net.osmand.plus.activities.MapActivity --es openSettings GLOBAL_SETTINGS" >/dev/null 2>&1; sleep 6; quick "$1-nav-settings"
  back; sleep 5; drive 2 50; quick "$1-nav-settings-closed"
  api "flockfree.api://stop_navigation"; sleep 6; quick "$1-stopped"
  rotate 1; sleep 4; quick "$1-map-turned"
  rotate 0; sleep 4; quick "$1-map-turned-back"
  alive "$1" && echo "RESULT   $1: ok" || echo "RESULT   $1: THE APP LEFT THE SCREEN"
}
tap_id map_my_location_button; sleep 6; quick map
stamp "1. day"; round day

stamp "2. with a map marker"
api "flockfree.api://add_map_marker?lat=38.9150&lon=-77.0300&name=Marker"; sleep 9; back; sleep 3
quick marker
api "$NAV"; sleep 20; drive 5 50; quick marker-nav
rotate 1; sleep 3; drive 3 50; quick marker-nav-turned
rotate 0; sleep 3; drive 3 50; quick marker-nav-turned-back
api "flockfree.api://stop_navigation"; sleep 6; quick marker-stopped
rotate 1; sleep 4; drive 4 30; quick marker-map-turned; drive 6 30; quick marker-map-turned-2
api "$NAV"; sleep 20; drive 3 50; quick marker-nav-sideways
api "flockfree.api://stop_navigation"; sleep 6; drive 3 30; quick marker-stopped-sideways
rotate 0; sleep 4
alive marker && echo "RESULT   marker: ok" || echo "RESULT   marker: THE APP LEFT THE SCREEN"

stamp "3. the map changes to night and back while navigating"
api "$NAV"; sleep 20; drive 4 50; quick live-day
mode() {
  adb forward tcp:8700 "jdwp:$(pid)" >/dev/null
  timeout 150 python3 "$HERE/debugger.py" net.osmand.plus.activities.MapActivity.getMapView \
    "eval this.settings.DAYNIGHT_MODE.set(net.osmand.plus.settings.enums.DayNightMode.$1)" | grep -E 'Breakpoint|= (true|false)$'
  sleep 3; drive 3 50
}
mode NIGHT; quick live-night
mode DAY; quick live-day-again
api "flockfree.api://stop_navigation"; sleep 5

stamp "4. night"
adb shell am force-stop "$PKG"
setpref car string daynight_mode NIGHT; setpref default string daynight_mode NIGHT; setpref "" string daynight_mode NIGHT
launch; sleep 35; quick night-map
round night
true
