#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
Scripts/fixture.sh
xcrun swiftc -swift-version 6 -parse-as-library Sources/{Displays,Editor,LibraryView,MediaLibrary,SettingsView,Treatment,Wallpaper}.swift Tests/AppearanceCheck.swift -o build/AppearanceCheck
build/AppearanceCheck build/fixtures/moving-bars.mp4 build/appearance
