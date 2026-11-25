#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
: "${DEVELOPMENT_TEAM:?Set the Apple team ID}" "${MOTION_BUNDLE_ID:?Set the distribution bundle identifier}"
mkdir -p build/releases
out=$(mktemp -d "$PWD/build/releases/package.XXXXXXXX")
archive="$out/Motion.xcarchive"
xcodebuild -quiet -project Motion.xcodeproj -scheme Motion -configuration Release -destination 'generic/platform=macOS' -archivePath "$archive" archive DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM" PRODUCT_BUNDLE_IDENTIFIER="$MOTION_BUNDLE_ID" CODE_SIGN_IDENTITY="Developer ID Application" CODE_SIGN_STYLE=Manual OTHER_CODE_SIGN_FLAGS=--timestamp ENABLE_HARDENED_RUNTIME=YES
plist="$out/export.plist"
plutil -create xml1 "$plist"
plutil -insert method -string developer-id "$plist"
plutil -insert teamID -string "$DEVELOPMENT_TEAM" "$plist"
plutil -insert signingStyle -string manual "$plist"
plutil -insert signingCertificate -string 'Developer ID Application' "$plist"
xcodebuild -quiet -exportArchive -archivePath "$archive" -exportPath "$out/export" -exportOptionsPlist "$plist"
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    ditto -c -k --keepParent "$out/export/Motion.app" "$out/Motion.zip"
    Scripts/submit-notary.sh "$out/Motion.zip"
    xcrun stapler staple "$out/export/Motion.app"
    xcrun stapler validate "$out/export/Motion.app"
fi
mkdir "$out/image"
ditto "$out/export/Motion.app" "$out/image/Motion.app"
codesign --verify --deep --strict "$out/image/Motion.app"
ln -s /Applications "$out/image/Applications"
hdiutil create -quiet -volname Motion -srcfolder "$out/image" -format UDZO "$out/Motion.dmg"
identity=$(codesign -dvv "$out/image/Motion.app" 2>&1 | sed -n 's/^Authority=\(Developer ID Application:.*\)/\1/p' | head -1)
test -n "$identity"
codesign --force --timestamp --sign "$identity" "$out/Motion.dmg"
echo "$out/Motion.dmg"
