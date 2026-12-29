# The same states on a small phone: 720 x 1280 at 320 dpi, 360 x 640 dp. Sourced by run.sh.
. "$HERE/common.sh"
first_start
adb shell wm size 720x1280
adb shell wm density 320
sleep 3
launch; sleep 40
quick map-first
tap_id map_my_location_button; sleep 8
quick map
rotate 1; sleep 3; quick map-turned
rotate 0; sleep 2
alive "main map"

stamp "route planning"
api "google.navigation:q=38.9365,-77.0730"; sleep 25
snap plan-first
tap_text "Keep active" && sleep 5
quick plan
back; sleep 3; quick plan-collapsed
rotate 1; sleep 4; quick plan-turned
rotate 0; sleep 4; quick plan-turned-back
alive "route planning"

stamp "navigation"
api "$NAV"; sleep 18
quick nav
drive 14 62; quick nav-moving
drive 4 62; quick nav-moving-2
rotate 1; sleep 3; quick nav-turned
drive 6 62; quick nav-turned-moving
drive 4 62; quick nav-turned-moving-2
rotate 0; sleep 3; quick nav-turned-back
alive "navigation"

stamp "a map marker"
api "flockfree.api://stop_navigation"; sleep 5
LAT=389072; fix -77.0369 38.9072; sleep 3
api "flockfree.api://add_map_marker?lat=38.9150&lon=-77.0300&name=Marker"; sleep 9
back; sleep 3
alive "after closing the marker's panel" || true
tap_id map_my_location_button; sleep 6
quick marker
rotate 1; sleep 3; quick marker-turned
rotate 0; sleep 3
api "$NAV"; sleep 22
quick marker-nav
drive 6 40; quick marker-nav-moving
rotate 1; sleep 3; drive 4 40; quick marker-nav-turned
drive 4 40; quick marker-nav-turned-2
rotate 0
true
