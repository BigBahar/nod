#!/usr/bin/env bash
# Nod for the Mac. Usage: ./build.sh build | test | look FOLDER | install
#   build     make build/Nod.app
#   test      build, then the tests: no iPhone, no real sudo password, nothing outside a temporary folder
#   look      after test: draw the windows with made-up requests into FOLDER
#   install   build, and put it into ~/Applications
# Example: ./build.sh install
set -euo pipefail
cd "$(dirname "$0")"
app=build/Nod.app
if [ -z "${DEVELOPER_DIR:-}" ] && [ -d /Applications/Xcode.app ]; then export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer; fi
swift=(xcrun swiftc -swift-version 6 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault -j2 -O -wmo -parse-as-library)
own=(-target "$(uname -m)-apple-macos15.0")
build() {
  rm -rf "$app" build/icon.iconset; mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" build/icon.iconset
  for a in ${NOD_ARCHS:-$(uname -m)}; do "${swift[@]}" -target "$a-apple-macos15.0" -o "build/Nod-$a" shared/*.swift mac/*.swift; done
  lipo -create build/Nod-* -output "$app/Contents/MacOS/Nod"; rm build/Nod-*
  for s in 16 32 128 256 512; do sips -z $s $s mac/icon.png --out "build/icon.iconset/icon_${s}x$s.png" >/dev/null; d=$((s * 2)); sips -z $d $d mac/icon.png --out "build/icon.iconset/icon_${s}x$s@2x.png" >/dev/null; done
  iconutil -c icns -o "$app/Contents/Resources/Nod.icns" build/icon.iconset
  cp mac/Info.plist "$app/Contents/Info.plist"
  plutil -replace CFBundleShortVersionString -string "$(cat VERSION)" "$app/Contents/Info.plist"
  plutil -replace CFBundleVersion -string "$(date -u +%y%m%d%H%M)" "$app/Contents/Info.plist"  # the time, so a later build is always newer
  # The hardened runtime keeps other programs from looking into Nod while it holds a password.
  codesign --force --sign "${NOD_IDENTITY:--}" --options runtime "$app" 2>/dev/null; codesign --verify --strict "$app"
}
case "${1:-}" in
  build) build; echo "$app";;
  test)
    build; key="$(cd build && xcrun swift ../release-key.swift test.key)"  # a key that is only for the tests
    rm -rf build/test; mkdir -p build/test; ditto "$app" build/test/Nod.app; "${swift[@]}" "${own[@]}" -D TESTING -o build/test/Nod.app/Contents/MacOS/Nod shared/*.swift mac/*.swift test/look.swift
    "${swift[@]}" "${own[@]}" -o build/phone test/phone.swift shared/Wire.swift; python3 -I test/test.py "$PWD/build/test/Nod.app" "$PWD/build/phone" "$key";;
  look) mkdir -p "${2:?Give a folder}"; NOD_HOME="$(mktemp -d)" NOD_SUDO=/usr/bin/false build/test/Nod.app/Contents/MacOS/Nod look "$2";;
  install) build; mkdir -p ~/Applications; rm -rf ~/Applications/Nod.app; ditto "$app" ~/Applications/Nod.app; echo "Installed: ~/Applications/Nod.app. Open it, or: ~/Applications/Nod.app/Contents/MacOS/Nod --help";;
  *) sed -n '2,7p' "$0" | cut -c3-; [ "${1:-}" = --help ] || exit 64;;
esac
