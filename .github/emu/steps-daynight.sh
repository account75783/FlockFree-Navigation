# The phone changes between dark and light while the app is open, without a debugger. Sourced by run.sh.
. "$HERE/common.sh"
first_start
setpref car string daynight_mode APP_THEME; setpref default string daynight_mode APP_THEME; setpref "" string daynight_mode APP_THEME
launch; sleep 30
for i in $(seq 1 40); do adb logcat -d 2>/dev/null | grep -qE 'Replaced camera database|from network' && break; sleep 5; done; stamp "camera list stored"
tap_id map_my_location_button; sleep 6; quick map
P="$(pid)"; TRIES=0; DIED=0
switch() {  # yes/no [NAME]
  adb shell cmd uimode night "$1" >/dev/null; sleep 4; drive 3 50; [ -n "${2:-}" ] && quick "$2"
  TRIES=$((TRIES + 1)); local now; now="$(pid)"; [ "$P" = "$now" ] || { DIED=$((DIED + 1)); stamp "THE APP DIED (process $P, now $now)"; P="$now"; }
}
switch yes map-dark; switch no map-light
api "$NAV"; sleep 20; snap nav; tap_text "Keep active" && sleep 3; drive 5 50
switch yes nav-dark; switch no nav-light
for i in $(seq 1 12); do switch yes; switch no; done
quick nav-light-after-24
rotate 1; sleep 4; switch yes nav-sideways-dark; switch no nav-sideways-light
for i in $(seq 1 12); do switch yes; switch no; done
rotate 0; sleep 4; drive 3 50; quick nav-light-turned-back
switch yes nav-dark-turned-back
api "flockfree.api://stop_navigation"; sleep 6; quick map-dark-stopped
switch no map-light-stopped
echo "RESULT   phone changes between dark and light: died $DIED of $TRIES times"
true
