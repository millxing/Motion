#!/bin/bash
set -eu
dmg="${1:?Supply the stapled DMG path}"
(cd "$(dirname "$dmg")" && shasum -a 256 -c "$(basename "$dmg").sha256")
xcrun stapler validate "$dmg"
mount=$(mktemp -d)
mounted=false
cleanup() {
    if "$mounted"; then hdiutil detach "$mount" || return; fi
    rmdir "$mount"
}
trap cleanup EXIT
hdiutil attach -nobrowse -readonly -mountpoint "$mount" "$dmg"
mounted=true
xcrun stapler validate "$mount/Motion.app"
codesign --verify --deep --strict --verbose=2 "$mount/Motion.app"
spctl --assess --type execute --verbose=4 "$mount/Motion.app"
