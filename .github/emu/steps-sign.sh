# The warning sign beside the marker bar, with the phone sideways. Sourced by run.sh.
. "$HERE/common.sh"
first_start
launch; sleep 40
for i in $(seq 1 40); do adb logcat -d 2>/dev/null | grep -q 'Replaced camera database' && break; sleep 5; done; stamp "camera list stored"
api "$NAV"; sleep 20
snap nav-first; tap_text "Keep active"; sleep 3
drive 4 40
# the app has a simulated drive, but its switches are not kept on disk, so the debugger sets them
for try in 1 2 3; do
  adb forward tcp:8700 "jdwp:$(pid)" >/dev/null
  timeout 150 python3 "$HERE/debugger.py" net.osmand.plus.activities.MapActivity.getMapView \
    'set this.settings.simulateNavigation = true' 'set this.settings.simulateNavigationMode = "const_mode"' \
    "set this.settings.simulateNavigationSpeed = ${SIM_SPEED:-40}" 'print this.settings.simulateNavigation' && break
  echo "  (try $try did not work)"; sleep 5
done
drive 1 40
api "flockfree.api://stop_navigation"; sleep 5

api "flockfree.api://add_map_marker?lat=38.9150&lon=-77.0300&name=Marker"; sleep 9
back; sleep 3
alive "after closing the marker's panel" || true
HW="flockfree.api://navigate?start_lat=38.8815&start_lon=-77.0285&start_name=Start&dest_lat=38.9185&dest_lon=-76.9340&dest_name=Finish&profile=car&force=true&location_permission=true"
stamp "a drive on highways with a map marker, sideways"
rotate 1; sleep 3
api "$HW"; sleep 8
for i in $(seq -w 1 40); do quick "sign-$i"; done
rotate 0
true
