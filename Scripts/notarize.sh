#!/bin/bash
set -eu
dmg="${1:?Supply the signed-app DMG path}"
"$(dirname "$0")/submit-notary.sh" "$dmg"
xcrun stapler staple "$dmg"
xcrun stapler validate "$dmg"
(cd "$(dirname "$dmg")" && shasum -a 256 "$(basename "$dmg")" > "$(basename "$dmg").sha256")
