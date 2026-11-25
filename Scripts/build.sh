#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
exec xcodebuild -quiet -project Motion.xcodeproj -scheme Motion -configuration "${CONFIGURATION:-Debug}" -derivedDataPath build -destination 'platform=macOS' build "$@"
