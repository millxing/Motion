#!/bin/bash
set -eu
dmg="${1:?Supply the signed-app DMG path}"
profile="${NOTARY_PROFILE:?Set your notarytool keychain profile name}"
result=$(mktemp)
trap 'rm -f "$result"' EXIT
submission=0
xcrun notarytool submit "$dmg" --keychain-profile "$profile" --wait --output-format json > "$result" || submission=$?
if [[ $submission != 0 || "$(plutil -extract status raw "$result")" != Accepted ]]; then
    id=$(plutil -extract id raw "$result") && xcrun notarytool log "$id" --keychain-profile "$profile" "$dmg.notary-log.json"
    exit 1
fi
xcrun stapler staple "$dmg"
xcrun stapler validate "$dmg"
(cd "$(dirname "$dmg")" && shasum -a 256 "$(basename "$dmg")" > "$(basename "$dmg").sha256")
