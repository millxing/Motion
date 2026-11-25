#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
Scripts/build.sh
app="build/Build/Products/${CONFIGURATION:-Debug}/Motion.app"
codesign --verify --strict "$app"
test "$(/usr/libexec/PlistBuddy -c 'Print :LSUIElement' "$app/Contents/Info.plist")" = true
Scripts/fixture.sh
