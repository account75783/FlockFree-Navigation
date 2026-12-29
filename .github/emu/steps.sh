# What the emulator run does. Sourced by run.sh; uses snap, quick, tap_text, tap_id, tap, back, rotate, alive, stamp.

timeout 30 adb root >/dev/null 2>&1; sleep 3; timeout 60 adb wait-for-device
adb shell wm size 1080x2316
adb shell wm density 450
# Washington DC: a small map with dense streets
fix() { timeout 20 adb emu geo fix "$@" >/dev/null || true; }
fix -77.0369 38.9072
NAV="flockfree.api://navigate?start_lat=38.9072&start_lon=-77.0369&start_name=Start&dest_lat=38.9365&dest_lon=-77.0730&dest_name=Finish&profile=car&force=true&location_permission=true"

stamp "launching $PKG"
timeout 60 adb shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
sleep 35
# first start: "SKIP DOWNLOAD" at the bottom right
tap 900 2182
sleep 8

# an offline map, put where the app keeps its maps
stamp "fetching the map of Washington DC"
curl -sSL -o dc.zip "https://download.osmand.net/download?standard=yes&file=Us_district-of-columbia_northamerica_2.obf.zip" && unzip -o -q dc.zip -d dcmap
OBF="$(find dcmap -name '*.obf' | head -n 1)"
DIR="/data/media/0/Android/data/$PKG/files"
if [ -n "$OBF" ]; then
  timeout 300 adb push "$OBF" "$DIR/Us_district-of-columbia_northamerica.obf" | tail -n 1
  OWNER="$(adb shell stat -c %u:%g "$DIR" | tr -d '\r')"
  adb shell chown "$OWNER" "$DIR/Us_district-of-columbia_northamerica.obf"
  adb shell restorecon "$DIR/Us_district-of-columbia_northamerica.obf" >/dev/null 2>&1 || true
fi

stamp "restarting the app with the map"
adb shell am force-stop "$PKG"
timeout 60 adb shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
sleep 40
quick map-first
tap_id map_my_location_button
sleep 8
quick map-portrait

stamp "route planning"
timeout 60 adb shell "am start -a android.intent.action.VIEW -d 'google.navigation:q=38.9365,-77.0730' $PKG" | tail -n 1
sleep 25
snap plan-first
tap_text "Keep active" && sleep 6
quick plan-portrait
tap 78 198
quick plan-collapsed
tap 540 420
quick plan-map-tapped
back
quick plan-after-back
alive "after back in route planning"

stamp "starting navigation"
timeout 60 adb shell "am start -a android.intent.action.VIEW -d '$NAV' $PKG" | tail -n 1
sleep 14
snap nav-first
tap_text "Keep active" && sleep 6
quick nav-portrait
tap 540 1100
quick nav-tapped
tap_id button_tappable_area
quick nav-menu
back
quick nav-after-menu
alive "after the route menu in navigation"

stamp "driving north on 16th Street, too fast"
LAT=389072
drive() {
  local i
  for i in $(seq 1 "$1"); do
    LAT=$((LAT + 3))
    fix -77.0365 "$(echo "$LAT" | sed -E 's/^([0-9]{2})([0-9]{4})$/\1.\2/')" 30 9 62
    sleep 1
  done
}
drive 14
quick nav-moving
drive 6
quick nav-moving-2
timeout 30 adb shell input swipe 540 900 540 900 900
sleep 3
quick nav-long-press
back
alive "after a long press in navigation"

stamp "landscape"
rotate 1
alive "after turning to landscape in navigation" || { timeout 60 adb shell "am start -a android.intent.action.VIEW -d '$NAV' $PKG" | tail -n 1; sleep 20; }
quick nav-landscape
sleep 6
quick nav-landscape-later
timeout 60 adb shell "am start -a android.intent.action.VIEW -d 'flockfree.api://stop_navigation' $PKG" | tail -n 1
sleep 6
quick map-landscape
sleep 5
quick map-landscape-later
rotate 0
alive "after turning back to portrait"
quick map-portrait-again
