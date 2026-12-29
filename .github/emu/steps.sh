# What the emulator run does. Sourced by run.sh; uses snap, tap_text, tap, back, rotate.

adb shell wm size 1080x2316
adb shell wm density 450
timeout 20 adb emu geo fix -93.2349 45.1608 || true

stamp "launching $PKG"
timeout 60 adb shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
sleep 40
snap launch

# whatever the first start asks: take the harmless answer, look again
for i in 1 2 3 4 5 6 7 8; do
  tap_text "Skip" "SKIP" "Got it" "GOT IT" "Later" "Not now" "Close" "CLOSE" "OK" "Allow" "While using the app" "Continue" "Dismiss" || break
  snap "after-tap-$i"
done

sleep 10
snap map-portrait
rotate 1
snap map-landscape
rotate 0
