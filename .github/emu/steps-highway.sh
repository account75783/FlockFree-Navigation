# A simulated drive on highways (ramps, lanes, road shields, exits), once upright
# and once sideways, with a picture every few seconds. Sourced by run.sh.
. "$HERE/common.sh"
first_start
launch; sleep 40
api "$NAV"; sleep 20
snap nav-first; tap_text "Keep active"; sleep 3
drive 4 40
# the app has a simulated drive, but its switches are not kept on disk, so the debugger sets them
simulate() {
  adb forward tcp:8700 "jdwp:$(pid)" >/dev/null
  ( echo "stop in net.osmand.plus.activities.MapActivity.getMapView"
    drive 3 40
    echo "clear net.osmand.plus.activities.MapActivity.getMapView"; sleep 1
    echo "set this.settings.simulateNavigation = true"; sleep 1
    echo "set this.settings.simulateNavigationMode = \"const_mode\""; sleep 1
    echo "set this.settings.simulateNavigationSpeed = ${1:-60}"; sleep 1
    echo "print this.settings.simulateNavigation"; sleep 1
    echo "print this.settings.simulateNavigationSpeed"; sleep 1
    echo "cont"; sleep 2; echo "resume"; sleep 2; echo "resume"; sleep 1; echo "quit"; sleep 1 ) \
    | timeout 60 jdb -connect com.sun.jdi.SocketAttach:hostname=localhost,port=8700 2>&1 | tee jdb.txt | tail -n 14
  grep -q 'simulateNavigation = true$' jdb.txt
}
for try in 1 2 3 4; do simulate "${SIM_SPEED:-60}" && break; echo "  (try $try did not work)"; sleep 5; done
drive 1 40
api "flockfree.api://stop_navigation"; sleep 5

HW="flockfree.api://navigate?start_lat=38.8815&start_lon=-77.0285&start_name=Start&dest_lat=38.9185&dest_lon=-76.9340&dest_name=Finish&profile=car&force=true&location_permission=true"
stamp "a drive on highways, upright"
api "$HW"; sleep 8
for i in $(seq -w 1 60); do quick "up-$i"; done
alive "highway upright"
api "flockfree.api://stop_navigation"; sleep 4
stamp "a drive on highways, sideways"
rotate 1; sleep 3
api "$HW"; sleep 8
for i in $(seq -w 1 60); do quick "side-$i"; done
alive "highway sideways"
rotate 0
true
