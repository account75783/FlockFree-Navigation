# Turns the screen again and again and counts how often the app dies.
# Sourced by run.sh; uses quick, tap, rotate, stamp.

timeout 30 adb root >/dev/null 2>&1; sleep 3; timeout 60 adb wait-for-device
adb shell wm size 1080x2316
adb shell wm density 450
fix() { timeout 20 adb emu geo fix "$@" >/dev/null || true; }
fix -77.0369 38.9072
NAV="flockfree.api://navigate?start_lat=38.9072&start_lon=-77.0369&start_name=Start&dest_lat=38.9365&dest_lon=-77.0730&dest_name=Finish&profile=car&force=true&location_permission=true"

launch() { timeout 60 adb shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; }
pid() { timeout 20 adb shell pidof "$PKG" | tr -d '\r'; }
nav() { timeout 60 adb shell "am start -a android.intent.action.VIEW -d '$NAV' $PKG" >/dev/null 2>&1; sleep 20; }
why() { timeout 30 adb logcat -d -b crash 2>/dev/null | grep -E 'Abort message|libosmand.so.*\(|FATAL EXCEPTION|^.*E AndroidRuntime: [a-z.]+(Exception|Error)' | tail -n "${1:-2}" | cut -c1-230; }

LAT=389072
drive() {
  local i
  for i in $(seq 1 "$1"); do
    LAT=$((LAT + 3))
    fix -77.0365 "$(echo "$LAT" | sed -E 's/^([0-9]{2})([0-9]{4})$/\1.\2/')" 30 9 40
    sleep 1
  done
}

# turn DIRECTION WHERE: turns the screen and says whether the app survived
declare -A TURNS CRASHES
turn() {
  local before after; before="$(pid)"
  rotate "$1" >/dev/null; sleep 3
  after="$(pid)"
  TURNS[$2]=$((${TURNS[$2]:-0} + 1))
  if [ -n "$before" ] && [ "$before" = "$after" ]; then
    stamp "turn ${TURNS[$2]}, $2: ok"; return 0
  fi
  CRASHES[$2]=$((${CRASHES[$2]:-0} + 1))
  stamp "turn ${TURNS[$2]}, $2: THE APP DIED (process $before, now ${after:-none})"
  why 3
  launch; sleep 25
  return 1
}

stamp "launching $PKG"
launch; sleep 35
tap 900 2182          # first start: "SKIP DOWNLOAD"
sleep 8
stamp "fetching the map of Washington DC"
curl -sSL -o dc.zip "https://download.osmand.net/download?standard=yes&file=Us_district-of-columbia_northamerica_2.obf.zip" && unzip -o -q dc.zip -d dcmap
OBF="$(find dcmap -name '*.obf' | head -n 1)"
DIR="/data/media/0/Android/data/$PKG/files"
timeout 300 adb push "$OBF" "$DIR/Us_district-of-columbia_northamerica.obf" | tail -n 1
OWNER="$(adb shell stat -c %u:%g "$DIR" | tr -d '\r')"
adb shell chown "$OWNER" "$DIR/Us_district-of-columbia_northamerica.obf"
adb shell am force-stop "$PKG"; launch; sleep 40
adb logcat -b crash -c 2>/dev/null || true
quick start

stamp "1. turning the phone on the map"
for i in 1 2 3; do turn 1 map; turn 0 map; done

stamp "2. turning the phone during navigation"
nav; quick navigating
for i in 1 2 3 4 5; do
  drive 4; turn 1 navigation || nav
  drive 4; turn 0 navigation || nav
done
quick after-navigation

stamp "3. the old map renderer switched on in the settings"
adb shell am force-stop "$PKG"; rotate 0 >/dev/null
P="/data/data/$PKG/shared_prefs/com.yetiwurks.flockfree.settings.xml"
timeout 30 adb exec-out cat "$P" > prefs.xml
python3 - <<'P'
import re
s = open('prefs.xml', encoding='utf-8').read()
s = re.sub(r'\s*<boolean name="use_opengl_render"[^>]*/>', '', s)
s = s.replace('</map>', '    <boolean name="use_opengl_render" value="false" />\n</map>')
open('prefs.xml', 'w', encoding='utf-8').write(s)
P
adb push prefs.xml /data/local/tmp/prefs.xml >/dev/null
adb shell "cat /data/local/tmp/prefs.xml > $P"        # keeps owner and label of the file
for i in 1 2 3; do
  adb shell am force-stop "$PKG"; launch; sleep 12; a="$(pid)"; sleep 18; b="$(pid)"
  TURNS[old renderer]=$((${TURNS[old renderer]:-0} + 1))
  if [ -n "$a" ] && [ "$a" = "$b" ]; then stamp "start $i with the old renderer: ok"; quick "old-renderer-$i"
  else CRASHES[old renderer]=$((${CRASHES[old renderer]:-0} + 1)); stamp "start $i with the old renderer: THE APP DIED (process ${a:-none}, now ${b:-none})"; why 3; quick "old-renderer-$i"; fi
done

echo
echo "RESULT for $(basename "$APK")"
for k in map navigation "old renderer"; do echo "RESULT   $k: died ${CRASHES[$k]:-0} of ${TURNS[$k]:-0} times"; done
echo "RESULT   crash records of the system:"
timeout 30 adb logcat -d -b crash 2>/dev/null | grep -E 'Abort message|FATAL EXCEPTION' | sed -E 's/^.*(Abort message|FATAL EXCEPTION)/\1/' | sort | uniq -c
