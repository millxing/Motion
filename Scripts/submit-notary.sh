#!/bin/bash
set -eu
artifact="${1:?Supply a signed ZIP or DMG}"
profile="${NOTARY_PROFILE:?Set your notarytool keychain profile name}"
result=$(mktemp)
trap 'rm -f "$result"' EXIT
submission=0
xcrun notarytool submit "$artifact" --keychain-profile "$profile" --wait --output-format json > "$result" || submission=$?
if [[ $submission != 0 || "$(plutil -extract status raw "$result")" != Accepted ]]; then
    id=$(plutil -extract id raw "$result") && xcrun notarytool log "$id" --keychain-profile "$profile" "$artifact.notary-log.json"
    exit 1
fi
