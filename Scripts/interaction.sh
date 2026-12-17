#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
Scripts/fixture.sh
xcrun swiftc -swift-version 6 -parse-as-library Sources/{Displays,Editor,LibraryView,MediaLibrary,PlaylistViews,SettingsView,Treatment,VideoViews,Wallpaper}.swift Tests/InteractionCheck.swift -o build/InteractionCheck
build/InteractionCheck build/fixtures/moving-bars.mp4
