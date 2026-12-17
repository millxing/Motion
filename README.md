# Motion

[Download the latest signed and notarized installer](https://github.com/millxing/Motion/releases/latest) for Apple silicon Macs running macOS 26 or later.

Motion plays a local video behind Finder icons. Open Motion, click the **Motion icon** in the menu bar, select a display, then choose **Choose Video…**. Playback starts muted. To sync two videos, select **All Displays**, reopen the menu and choose **Restart and Play Together**. Each visible video restarts at its trim point on the same clock. This also resumes manually paused videos. Use equal loop lengths and playback speeds if you want the videos to repeat together. Motion synchronizes the restart once. Choose **Video Framing → Fit Entire Video** to center the full picture with black bars. Choose **Fill Screen** to crop it to the display. Both commands reset zoom and pan for the selected display assignments. Choose **Show System Wallpaper** in the menu to reveal the macOS wallpaper on the selected display or all assigned displays. Choose **Show Motion Wallpaper** to bring the video back. The video pauses while hidden and keeps its position while the session stays loaded. Motion remembers the wallpaper choice across launches when restoration is enabled. **Quit Motion** also reveals the system wallpaper.

## Install and use

Open the signed Motion DMG. Drag Motion into Applications and open it. The first launch shows a menu bar item. Choose a display by number and name. Display 1 is the primary display. Choose **All Displays** to assign a file to every connected display. The copies play independently. Choose one display and **Unmute** to enable audio there. Pause, Resume, Pause For, and Volume are in the menu.

Open **Library** to import or drop videos. The list shows each name in full. Select a video to see its details in the inspector. There you can edit the name, the tags and the playlists, play the video, or open **Edit Wallpaper**. Double-click a video to play it. The display menu in the toolbar sets where Play and double-click show a video. Right-click a video for more commands. **Edit Wallpaper** previews trim, framing, speed and color controls. Apply saves the treatment and updates the chosen preview display when it uses that file. Cancel discards the draft. The bar at the bottom of the Library shows what each display plays. In the Motion menu, **Show in Test Window** moves the selected session to a normal window for troubleshooting. **Show on Desktop** moves it back.

### Playlists

Click **New Playlist** in the Library sidebar and type a name. Click **Add Videos…**, or drag videos from **All Videos** or Finder onto the playlist in the sidebar. A video can be in more than one playlist. Drag the rows to change the order. Press Delete to remove a video from the playlist. The video stays in the Library.

Each playlist has its own settings. Changes apply immediately, also while the playlist plays.

- **In Order** or **Shuffle**. Shuffle plays every video once before it makes a new order. Each display gets its own order.
- **Change video** sets how long each video stays. A short video repeats until the time is up. A longer video stops when the time is up. Only playing time counts, so a pause or sleep does not use it up. Choose **Custom…** for a time from 5 seconds to 24 hours. Choose **After it plays once** to ignore the time.
- **Fade** sets the time to fade out to black, and again to fade in. Choose **Off** for a direct change. Motion shortens the fade when a video is visible for less than three times the fade. The **Next** and **Previous** commands limit the fade out to one second.

Click **Play** in the playlist, or choose **Play Playlist** in the Motion menu. Double-click a video in a playlist to start there. Each display advances independently. **Stop Playlist** leaves the current video looping. Motion continues the playlist after a relaunch when restoration is enabled. It skips files that it cannot open.

Motion 0.2 replaces Collections with playlists. The first launch changes each collection into a playlist with the same name.

Settings controls launch at login, restoration, managed imports and Low Power Mode. Referenced library entries leave files in their original location. Managed import copies files into Motion’s Application Support folder. The Remove confirmation covers the library entry and its managed copy. Motion sends the managed copy to Trash. Quick selection from the menu references a video directly and does not add a library entry.

Motion asks AVFoundation to check the actual video track. Verified samples include H.264, HEVC and ProRes. The file picker accepts movie types such as MOV, MP4 and M4V. The test machine runs macOS 27.2.1 on Apple silicon. The minimum build target is macOS 26. The package contains only arm64 code.

## Build and verification

Use Xcode with the macOS 26 or later SDK. The installed ffmpeg executable generates test fixtures. The app itself has no ffmpeg dependency.

```sh
Scripts/build.sh
open build/Build/Products/Debug/Motion.app
Scripts/test.sh
Scripts/appearance.sh
Scripts/interaction.sh
Scripts/benchmark.sh
swift Scripts/inspect.swift
```

The tests briefly place a moving pattern on connected displays. The interaction check sends clicks, keys and a row drag to an off-screen Library window. The benchmark creates temporary videos under build/bench and tests one or two desktops. It takes about a minute. Set CONFIGURATION=Release for an optimized build. Pass Xcode overrides such as ARCHS=arm64 or MACOSX_DEPLOYMENT_TARGET=26.0 to build.sh. The local build uses ad hoc signing. Open Motion.xcodeproj to build or debug in Xcode.

## Package for direct distribution

Use the Apple team associated with the installed Developer ID Application certificate. Set DEVELOPMENT_TEAM to its team ID and MOTION_BUNDLE_ID to com.robschoen.motion. Set NOTARY_PROFILE before running Scripts/package.sh to staple the app inside the DMG. Run Scripts/package.sh. It creates a new archive, exports the signed app, and produces a signed disk image with an Applications link. Set NOTARY_PROFILE to the name of a configured notarytool Keychain profile.

```sh
export NOTARY_PROFILE=your-profile
Scripts/package.sh
Scripts/notarize.sh path/to/Motion.dmg
Scripts/verify.sh path/to/Motion.dmg
```

The notarization script staples the ticket before writing the SHA-256. The verification script validates that checksum, the ticket, the mounted app signature and Gatekeeper’s execution assessment. No signing secrets belong in this project. Each package run creates a separate directory under build/releases. No upload to a public hosting service occurs.

## Project records

See [architecture](docs/architecture.md), [decisions](docs/decisions.md), [milestone status](docs/progress.md), [performance](docs/performance.md), and [manual checks and troubleshooting](docs/verification.md).
