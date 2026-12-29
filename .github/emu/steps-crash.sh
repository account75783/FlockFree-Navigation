# Does the things that use the old map renderer and counts how often the app dies.
# Sourced by run.sh.
. "$HERE/common.sh"
nav() { api "$NAV"; sleep 20; }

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

first_start
launch; sleep 40
adb logcat -b crash -c 2>/dev/null || true
quick start

stamp "1. opening the screen to add a favorite"
for i in 1 2 3; do
  rotate 0 >/dev/null
  timeout 30 adb shell input swipe 540 1000 540 1000 900; sleep 4
  quick "favorite-$i-menu"
  before="$(pid)"
  tap_id context_menu_fav_view || tap 138 2030
  sleep 7
  after="$(pid)"
  TURNS[add favorite]=$((${TURNS[add favorite]:-0} + 1))
  quick "favorite-$i-editor"
  if [ -n "$before" ] && [ "$before" = "$after" ]; then
    stamp "favorite $i: ok"; back; back; back; launch; sleep 5
  else
    CRASHES[add favorite]=$((${CRASHES[add favorite]:-0} + 1))
    stamp "favorite $i: THE APP DIED (process $before, now ${after:-none})"; why 3; launch; sleep 25
  fi
done

stamp "2. turning the phone on the map"
for i in 1 2 3 4; do turn 1 map; turn 0 map; done

stamp "3. turning the phone during navigation"
nav; snap navigating; tap_text "Keep active"
for i in $(seq 1 "${NAV_TURNS:-8}"); do
  drive 2; turn 1 navigation || nav
  drive 2; turn 0 navigation || nav
done
quick after-navigation

echo
echo "RESULT for $(basename "$APK")"
for k in "add favorite" map navigation; do echo "RESULT   $k: died ${CRASHES[$k]:-0} of ${TURNS[$k]:-0} times"; done
echo "RESULT   crash records of the system:"
timeout 30 adb logcat -d -b crash 2>/dev/null | grep -E 'Abort message|FATAL EXCEPTION' | sed -E 's/^.*(Abort message|FATAL EXCEPTION)/\1/' | sort | uniq -c
