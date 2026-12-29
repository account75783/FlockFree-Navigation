# What the emulator run does. Sourced by run.sh; uses snap, quick, tap_text, tap_id, tap, back, rotate, stamp.

timeout 30 adb root >/dev/null 2>&1; sleep 3; timeout 60 adb wait-for-device
adb shell wm size 1080x2316
adb shell wm density 450
# Washington DC: a small map with dense streets
fix() { timeout 20 adb emu geo fix "$@" >/dev/null || true; }
fix -77.0369 38.9072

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
rotate 1
quick map-landscape
rotate 0

stamp "route planning"
timeout 60 adb shell "am start -a android.intent.action.VIEW -d 'google.navigation:q=38.9365,-77.0730' $PKG" | tail -n 1
sleep 25
snap plan-portrait
tap_text "Keep active" && { sleep 4; snap plan-portrait-2; }
rotate 1
quick plan-landscape
rotate 0
quick plan-portrait-again

stamp "starting navigation"
timeout 60 adb shell "am start -a android.intent.action.VIEW -d 'flockfree.api://navigate?start_lat=38.9072&start_lon=-77.0369&start_name=Start&dest_lat=38.9365&dest_lon=-77.0730&dest_name=Finish&profile=car&force=true&location_permission=true' $PKG" | tail -n 1
for i in 1 2 3 4 5 6; do quick "nav-start-$i"; done
snap nav-portrait
tap_text "Keep active" && { sleep 4; snap nav-portrait-2; }
sleep 10
quick nav-portrait-later
rotate 1
quick nav-landscape
sleep 6
quick nav-landscape-later
rotate 0
quick nav-portrait-again

stamp "driving north on 16th Street, too fast"
LAT=389072
for i in $(seq 1 14); do
  LAT=$((LAT + 3))
  fix -77.0365 "$(echo "$LAT" | sed -E 's/^([0-9]{2})([0-9]{4})$/\1.\2/')" 30 9 62
  sleep 1
done
quick nav-moving
for i in $(seq 1 6); do
  LAT=$((LAT + 3))
  fix -77.0365 "$(echo "$LAT" | sed -E 's/^([0-9]{2})([0-9]{4})$/\1.\2/')" 30 9 62
  sleep 1
done
quick nav-moving-2
rotate 1
quick nav-moving-landscape
rotate 0
tap 540 1100
sleep 2
quick nav-map-tapped
