#!/usr/bin/env bash
# A release of the Mac app on GitHub, for whoever holds the release key. Usage: ./release.sh prepare | publish
#   prepare   test, build for both kinds of Mac, sign, and put the files into build/release
#   publish   put them on GitHub as the release of the version in VERSION
# The key is in ~/.config/nod/release.key (NOD_KEY). Its public half is in mac/Info.plist. Example: ./release.sh prepare && ./release.sh publish
set -euo pipefail
cd "$(dirname "$0")"
key="${NOD_KEY:-$HOME/.config/nod/release.key}" out=build/release version="$(cat VERSION)"
sign() { (cd build && xcrun swift ../release-key.swift "$key" "$@"); }
case "${1:-}" in
  prepare)
    [ -f "$key" ] || { echo "There is no key at $key. Make one: swift release-key.swift $key" >&2; exit 1; }
    ./build.sh test; NOD_ARCHS="arm64 x86_64" ./build.sh build
    [ "$(sign)" = "$(plutil -extract NodSigner raw build/Nod.app/Contents/Info.plist)" ] || { echo "NodSigner in mac/Info.plist is not the public half of $key." >&2; exit 1; }
    rm -rf "$out"; mkdir -p "$out"; ditto -c -k --keepParent --norsrc build/Nod.app "$out/Nod.zip"
    printf '{"version":"%s","build":%s,"sha256":"%s"}' "$version" "$(plutil -extract CFBundleVersion raw build/Nod.app/Contents/Info.plist)" "$(shasum -a 256 "$out/Nod.zip" | cut -d' ' -f1)" > "$out/version.json"
    sign "$PWD/$out/version.json" | base64 -d > "$out/version.json.sig"; [ "$(stat -f %z "$out/version.json.sig")" = 64 ]
    ls -l "$out";;
  publish)
    grep -q "\"version\":\"$version\"" "$out/version.json" || { echo "First: ./release.sh prepare" >&2; exit 1; }
    [ -z "$(git status --porcelain)" ] && git fetch -q && [ "$(git rev-parse HEAD)" = "$(git rev-parse '@{u}')" ] || { echo "Commit and push first: a release belongs to code that everybody can see." >&2; exit 1; }
    gh release create "v$version" "$out/Nod.zip" "$out/version.json" "$out/version.json.sig" --target "$(git rev-parse HEAD)" --title "Nod $version" --notes "${NOD_NOTES:-Nod $version for the Mac. New here? See the README: build it from the source with ./build.sh install.}";;
  *) sed -n '2,5p' "$0" | cut -c3-; [ "${1:-}" = --help ] || exit 64;;
esac
