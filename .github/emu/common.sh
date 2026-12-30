# Shared by the step files: the same start for every run.
timeout 30 adb root >/dev/null 2>&1; sleep 3; timeout 60 adb wait-for-device
adb shell wm size 1080x2316
adb logcat -G 16M 2>/dev/null || true
adb shell wm density 450
fix() { timeout 20 adb emu geo fix "$@" >/dev/null || true; }
NAV="flockfree.api://navigate?start_lat=38.9072&start_lon=-77.0369&start_name=Start&dest_lat=38.9365&dest_lon=-77.0730&dest_name=Finish&profile=car&force=true&location_permission=true"

launch() { timeout 60 adb shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; }
pid() { timeout 20 adb shell pidof "$PKG" | tr -d '\r'; }
api() { timeout 60 adb shell "am start -a android.intent.action.VIEW -d '$1' $PKG" >/dev/null 2>&1; }
why() { timeout 30 adb logcat -d -b crash 2>/dev/null | grep -E 'Abort message|libosmand.so.*\(|FATAL EXCEPTION|^.*E AndroidRuntime: [a-z.]+(Exception|Error)' | tail -n "${1:-2}" | cut -c1-230; }

# drive SECONDS [KNOTS]: north on 16th Street
LAT=389072
drive() {
  local i
  for i in $(seq 1 "$1"); do
    LAT=$((LAT + 3))
    fix -77.0365 "$(echo "$LAT" | sed -E 's/^([0-9]{2})([0-9]{4})$/\1.\2/')" 30 9 "${2:-40}"
    sleep 1
  done
}

# setpref PROFILE ('' = general settings) TYPE NAME VALUE, only while the app is stopped
setpref() {
  local f="/data/data/$PKG/shared_prefs/com.yetiwurks.flockfree.settings${1:+.$1}.xml"
  timeout 30 adb exec-out cat "$f" > prefs.xml 2>/dev/null
  python3 - "$2" "$3" "$4" <<'P'
import re, sys
kind, name, value = sys.argv[1:]
s = open('prefs.xml', encoding='utf-8', errors='replace').read()
if '<map' not in s:
    s = "<?xml version='1.0' encoding='utf-8' standalone='yes' ?>\n<map>\n</map>\n"
s = s.replace('<map />', '<map>\n</map>')
s = re.sub(r'\s*<(\w+) name="%s"(?:[^>]*/>|>[^<]*</\1>)' % re.escape(name), '', s)
new = '<string name="%s">%s</string>' % (name, value) if kind == 'string' else '<%s name="%s" value="%s" />' % (kind, name, value)
s = s.replace('</map>', '    %s\n</map>' % new)
open('prefs.xml', 'w', encoding='utf-8').write(s)
P
  adb push prefs.xml /data/local/tmp/prefs.xml >/dev/null
  adb shell "cat /data/local/tmp/prefs.xml > '$f'"      # keeps owner and label of the file
  local o; o="$(adb shell stat -c %u:%g "/data/data/$PKG" | tr -d '\r')"
  adb shell "chown $o '$f'; chmod 660 '$f'; restorecon '$f'" 2>/dev/null
}

first_start() {
  fix -77.0369 38.9072
  stamp "launching $PKG"
  launch; sleep 35
  tap 900 2182          # first start: "SKIP DOWNLOAD"
  sleep 8
  stamp "fetching the map of Washington DC"
  curl -sSL -o dc.zip "https://download.osmand.net/download?standard=yes&file=Us_district-of-columbia_northamerica_2.obf.zip" && unzip -o -q dc.zip -d dcmap
  local obf dir owner
  obf="$(find dcmap -name '*.obf' | head -n 1)"
  dir="/data/media/0/Android/data/$PKG/files"
  timeout 300 adb push "$obf" "$dir/Us_district-of-columbia_northamerica.obf" | tail -n 1
  owner="$(adb shell stat -c %u:%g "$dir" | tr -d '\r')"
  adb shell chown "$owner" "$dir/Us_district-of-columbia_northamerica.obf"
  adb shell am force-stop "$PKG"
  # ENGINE=v1: every later start uses "Version 1" of the map rendering engine
  if [ "${ENGINE:-}" = v1 ]; then setpref '' boolean use_opengl_render false; stamp "map rendering engine: Version 1"; fi
}

# for the tests of the map rendering engine
PREFS="/data/data/$PKG/shared_prefs/com.yetiwurks.flockfree.settings.xml"
engine() {  # what the settings file says, and which map view is on screen
  echo "  setting: $(timeout 30 adb exec-out cat "$PREFS" 2>/dev/null | grep -oE 'name="use_opengl_render" value="[a-z]+"' || echo 'use_opengl_render not stored (default)')"
  echo "  map views: $(grep -oE '(AtlasMapRendererView|OsmAndMapSurfaceView|OsmAndMapLayersView)\{[0-9a-f]+ [VIG]' "$LASTVH" 2>/dev/null | sed -E 's/\{[0-9a-f]+ / /' | tr '\n' ';')"
}
problems() {  # errors of the new engine's library that did not close the app
  timeout 60 adb logcat -d 2>/dev/null | grep -E 'UnsatisfiedLinkError|NoClassDefFoundError|ExceptionInInitializerError' | sed -E 's/^[0-9-]+ [0-9:.]+ +[0-9]+ +[0-9]+ //' | sort | uniq -c | head -n 6
}
