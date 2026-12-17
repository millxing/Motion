#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
Scripts/build.sh
app="build/Build/Products/${CONFIGURATION:-Debug}/Motion.app"
codesign --verify --strict "$app"
test "$(/usr/libexec/PlistBuddy -c 'Print :LSUIElement' "$app/Contents/Info.plist")" = true
Scripts/fixture.sh
xcrun swiftc -swift-version 6 -parse-as-library Sources/Treatment.swift Sources/Wallpaper.swift Tests/PlaybackCheck.swift -o build/PlaybackCheck
build/PlaybackCheck build/fixtures/moving-bars.mp4
xcrun swiftc -swift-version 6 -parse-as-library Sources/Treatment.swift Sources/Wallpaper.swift Sources/Displays.swift Tests/DisplayCheck.swift -o build/DisplayCheck
build/DisplayCheck build/fixtures/moving-bars.mp4
xcrun swiftc -swift-version 6 -parse-as-library Sources/Treatment.swift Sources/Wallpaper.swift Sources/Displays.swift Tests/PlaylistCheck.swift -o build/PlaylistCheck
build/PlaylistCheck build/fixtures/moving-bars.mp4
xcrun swiftc -swift-version 6 -parse-as-library Sources/{Displays,MediaLibrary,Treatment,Wallpaper}.swift Tests/LibraryCheck.swift -o build/LibraryCheck
build/LibraryCheck build/fixtures/moving-bars.mp4
xcrun swiftc -swift-version 6 -parse-as-library Sources/{Treatment,Wallpaper}.swift Tests/RenderCheck.swift -o build/RenderCheck
build/RenderCheck build/fixtures/moving-bars.mp4
