# The two states the big picture run did not catch. Sourced by run.sh.
. "$HERE/common.sh"
first_start
launch; sleep 40
tap_id map_my_location_button; sleep 5

stamp "a map marker"
api "flockfree.api://add_map_marker?lat=38.9150&lon=-77.0300&name=Marker"; sleep 9
quick marker-added
back; sleep 3
alive "after closing the marker's panel" || true
quick marker-first
tap_id map_my_location_button; sleep 6
quick marker
rotate 1; sleep 3; quick marker-turned
rotate 0; sleep 3; quick marker-turned-back

stamp "the faster-route prompt"
api "$NAV"; sleep 22
snap nav-first; tap_text "Keep active"; sleep 3
drive 6 40; quick nav
# only shown when the traffic server finds a faster route, so the debugger calls it
adb forward tcp:8700 "jdwp:$(pid)" >/dev/null
prompt() {
  ( echo "stop in net.osmand.plus.activities.MapActivity.updateFlockFreeHudControls(boolean)"
    for i in 1 2 3 4 5 6; do drive 1 40; done
    echo "clear net.osmand.plus.activities.MapActivity.updateFlockFreeHudControls(boolean)"; sleep 1
    echo "eval this.showFlockFreeFasterRoutePrompt(300, null)"; sleep 4
    echo "cont"; sleep 2; echo "resume"; sleep 2; echo "resume"; sleep 1; echo "quit"; sleep 1 ) \
    | timeout 60 jdb -connect com.sun.jdi.SocketAttach:hostname=localhost,port=8700 2>&1 | tail -n 9
}
prompt
timeout 60 adb exec-out screencap -p > "$OUT/prompt-0.png"; drive 1 40
quick prompt; quick prompt-later
rotate 1; sleep 4; drive 2 40; prompt
quick prompt-turned; quick prompt-turned-later
rotate 0
true
