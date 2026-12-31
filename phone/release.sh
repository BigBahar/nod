#!/usr/bin/env bash
# The iPhone app as an .ipa, and its updates from an HTTPS address of your own. Usage: phone/release.sh ipa | publish
#   ipa       build phone/../build/ipa/Nod-unsigned.ipa
#   publish   build, sign, and publish it with an install page. Needs three values, from the environment or ~/.config/nod/phone.env:
#     NOD_UPDATES   the address where the files will be, for example https://box.example.ts.net/nod/
#     NOD_SIGN      a command that signs: it gets the unsigned .ipa as $1 and the place for the signed one as $2
#     NOD_PUBLISH   a command that copies the folder $1 to that address
# The app looks at NOD_UPDATES by itself and offers a newer build. Example: phone/release.sh publish
set -euo pipefail
cd "$(dirname "$0")/.."
if [ -f ~/.config/nod/phone.env ]; then set -a; . ~/.config/nod/phone.env; set +a; fi
if [ -z "${DEVELOPER_DIR:-}" ] && [ -d /Applications/Xcode.app ]; then export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer; fi
out="$PWD/build/ipa" version="$(cat VERSION)" build="$(date -u +%y%m%d%H%M)"
ipa() {
  rm -rf "$out"; mkdir -p "$out/Payload"
  xcodebuild -project phone/Nod.xcodeproj -scheme Nod -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath build/dd -jobs 2 \
    CODE_SIGNING_ALLOWED=NO MARKETING_VERSION="$version" CURRENT_PROJECT_VERSION="$build" NOD_UPDATES="${NOD_UPDATES:-}" build > build/phone.log 2>&1 || { grep -E "error|FAILED" build/phone.log >&2; exit 1; }
  ditto build/dd/Build/Products/Release-iphoneos/Nod.app "$out/Payload/Nod.app"; (cd "$out" && zip -qry Nod-unsigned.ipa Payload && rm -rf Payload)
}
case "${1:-}" in
  ipa) ipa; echo "$out/Nod-unsigned.ipa";;
  publish)
    : "${NOD_UPDATES:?}" "${NOD_SIGN:?}" "${NOD_PUBLISH:?}"; ipa; mkdir "$out/site"
    sh -c "$NOD_SIGN" sh "$out/Nod-unsigned.ipa" "$out/site/Nod-$build.ipa"
    python3 -I phone/page.py "$out/site" "$NOD_UPDATES" "$version" "$build"
    sh -c "$NOD_PUBLISH" sh "$out/site"; echo "Nod $version is ready: $NOD_UPDATES";;
  *) sed -n '2,8p' "$0" | cut -c3-; [ "${1:-}" = --help ] || exit 64;;
esac
