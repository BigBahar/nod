#!/usr/bin/env bash
# Tries the iPhone app in the simulator against the test build of the Mac app, with a made-up password. ./build.sh test makes that build.
#   test/phone.sh UDID start [yes|no]    pair a new installation; yes: Face ID starts by itself
#   test/phone.sh UDID nod ARGS…         the Mac's side, for example: nod run -- id
#   test/phone.sh UDID face yes|no       a face that fits, or one that does not
#   test/phone.sh UDID shot FILE.jpg
set -euo pipefail
cd "$(dirname "$0")/.."; u=$1 what=$2; shift 2; t=$PWD/build/try
mac() { NOD_HOME=$t/data NOD_SUDO=$t/sudo HOME=$t CFFIXED_USER_HOME=$t build/test/Nod.app/Contents/MacOS/Nod "$@"; }
case "$what" in
  start)
    pkill -f "test/Nod.app/Contents/MacOS/Nod pair" || true; rm -rf "$t/data"; mkdir -p "$t"
    printf '#!/bin/sh\nshift 5; IFS= read -r p; [ "$p" = "right words" ] || { echo "Sorry, try again." >&2; exit 1; }\nexec "$@"\n' > "$t/sudo"; chmod +x "$t/sudo"
    mac settings port 28793 >/dev/null 2>&1; mac pair > "$t/code" 2>&1 & sleep 1.5
    xcrun simctl terminate "$u" com.bigbahar.nod 2>/dev/null || true; xcrun simctl uninstall "$u" com.bigbahar.nod || true
    xcrun simctl install "$u" build/dd/Build/Products/Debug-iphonesimulator/Nod.app
    xcrun simctl spawn "$u" notifyutil -s com.apple.BiometricKit.enrollmentChanged 1 -p com.apple.BiometricKit.enrollmentChanged
    SIMCTL_CHILD_NOD_STARTS=${1:-yes} SIMCTL_CHILD_NOD_CODE=$(head -1 "$t/code") SIMCTL_CHILD_NOD_PASSWORD="right words" xcrun simctl launch --stderr="$t/app.txt" "$u" com.bigbahar.nod
    for _ in $(seq 60); do grep -q "^Paired" "$t/code" && break; grep -h "not paired\|not saved" "$t/app.txt" && break; sleep 0.5; done; tail -1 "$t/code" | cut -c1-24;;
  nod) mac "$@";;
  face) xcrun simctl spawn "$u" notifyutil -p com.apple.BiometricKit_Sim.pearl."$([ "$1" = yes ] && echo match || echo nomatch)";;
  shot) xcrun simctl io "$u" screenshot --type=jpeg "$1" 2>/dev/null; sips -Z 1100 "$1" >/dev/null;;
  *) sed -n '2,6p' "$0" | cut -c3-; exit 64;;
esac
