# What the emulator run does. Sourced by run.sh; uses snap, tap_text, tap, back, rotate, stamp.

timeout 30 adb root >/dev/null 2>&1; sleep 3; timeout 60 adb wait-for-device
adb shell wm size 1080x2316
adb shell wm density 450
# Washington DC: a small map with dense streets
timeout 20 adb emu geo fix -77.0369 38.9072 || true

stamp "launching $PKG"
timeout 60 adb shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
sleep 35
snap launch
tap_text "Wait" && snap after-wait

# first start: "SKIP DOWNLOAD" at the bottom right
tap 900 2182
sleep 10
snap after-skip

# an offline map, put where the app keeps its maps
stamp "fetching the map of Washington DC"
curl -sSL -o dc.zip "https://download.osmand.net/download?standard=yes&file=Us_district-of-columbia_northamerica_2.obf.zip" && unzip -o -q dc.zip -d dcmap && ls -l dcmap
OBF="$(find dcmap -name '*.obf' | head -n 1)"
DIR="/data/media/0/Android/data/$PKG/files"
if [ -n "$OBF" ]; then
  adb shell ls -la "$DIR" | head -n 20
  timeout 300 adb push "$OBF" "$DIR/Us_district-of-columbia_northamerica.obf" | tail -n 1
  OWNER="$(adb shell stat -c %u:%g "$DIR" | tr -d '\r')"
  adb shell chown "$OWNER" "$DIR/Us_district-of-columbia_northamerica.obf"
  adb shell restorecon "$DIR/Us_district-of-columbia_northamerica.obf" || true
  adb shell ls -la "$DIR" | head -n 20
fi

stamp "restarting the app with the map"
adb shell am force-stop "$PKG"
timeout 60 adb shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
sleep 40
snap map-portrait
sleep 10
snap map-portrait-later

rotate 1
sleep 6
snap map-landscape
rotate 0
sleep 6

stamp "starting navigation"
timeout 60 adb shell "am start -a android.intent.action.VIEW -d 'flockfree.api://navigate?start_lat=38.9072&start_lon=-77.0369&start_name=Start&dest_lat=38.9365&dest_lon=-77.0730&dest_name=Finish&profile=car&force=true&location_permission=true' $PKG" | tail -n 2
sleep 30
snap nav-portrait
sleep 15
snap nav-portrait-later
rotate 1
sleep 8
snap nav-landscape
rotate 0
sleep 6
snap nav-portrait-again
