#!/bin/bash
set -eu
dmg="${1:?Supply the stapled DMG path}"
(cd "$(dirname "$dmg")" && shasum -a 256 -c "$(basename "$dmg").sha256")
xcrun stapler validate "$dmg"
mount=$(mktemp -d)
trap 'if mount | grep -Fq " on $mount ("; then hdiutil detach "$mount"; fi; rmdir "$mount"' EXIT
hdiutil attach -nobrowse -readonly -mountpoint "$mount" "$dmg"
codesign --verify --deep --strict --verbose=2 "$mount/Motion.app"
spctl --assess --type execute --verbose=4 "$mount/Motion.app"
