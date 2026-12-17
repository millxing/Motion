# Progress

M0 passed. Built on arm64 macOS 27.2.1 (26B131), Xcode 27.0 (27A266a), SDK 27.0. Xcode was already installed. No dependencies installed. The deployment target is macOS 26. See architecture.md for the source audit.

M1 passed its desktop gate on the M4 Max with two 3440 × 1440 displays. On the primary display Window Server listed Finder at −2147483603, Motion at −2147483622, and WindowManager background at −2147483624. Ableton Live was frontmost. The owner confirmed visible motion behind icons, icon selection, continued motion while using another app and restoration after Quit. The built bundle has LSUIElement enabled and starts with accessory activation policy.

Scripts/test.sh built Motion, verified its signature and agent flag, generated a two-second H.264/AAC clip, decoded to an AVPlayerLayer, observed two loops and checked mute, pause, resume and rejection of a missing file. Scripts/inspect.swift sampled window order. The release scripts passed shell syntax checks only. Signing and notarization are pending.

M2 implementation uses Core Graphics display UUIDs and restores bookmarked assignments. The integration test passed on two physical displays with separate identities, identical monitor model names and one negative display origin. It restored both sessions and a manual pause after coordinator restart, combined simulated sleep events and verified exclusive audio. The owner subsequently confirmed the signed app passed physical unplug/reconnect, sleep/wake and switching Spaces with a fullscreen app. No fullscreen coverage heuristic is enabled.

M3 and M4 code adds a SwiftData library, managed and referenced imports, cached thumbnails, collections, search, a shared preview/desktop canvas, trim, crop, effects, speed and volume. The integration test reopened a disk store and checked metadata, thumbnails, saved treatments, filtered playback, trim rejection and the original SHA-256 after removal. Both display and media integration tests passed. Appearance snapshots of Library, Editor and Settings were generated with Scripts/appearance.sh. These view-level captures omit the window toolbar and live video layer.

## Personal release candidate 0.1 (1)

Application source revision 5e98543. Distribution identifier com.robschoen.motion. The owner approved this identifier. Used the existing notarization profile referenced by Voice Studio. The working package is dist/Motion-0.1.dmg (260806 bytes). SHA-256: 2a51a9950589f4636e134acb6deadfe1fcc122bd002a8671f1fa14d6deb70e1c.

| Gate | Result |
| --- | --- |
| M0 and M1 | Passed on the development Mac. |
| M2 | Two-display assignment, retained manual pause, single audible session and restored bookmarks passed. The owner passed the M2 hardware checks with two assigned displays and one paused. No unexpected window, focus or pause-state change was reported. Separate lock/unlock and user-switch checks remain open. |
| M3 | File import, metadata, cache, disk-store reopen, saved edits, missing-file rejection and original preservation passed in integration tests. Interactive relink and accessibility checks remain open. |
| M4 | Shared preview framing, decoded SDR dimming, trimmed filtered loops and original-only profiles exercised. Short process measurements cover 1080p to 8K. PQ-tagged Main 10, portrait and variable-frame-rate files decoded. Calibrated HDR appearance and long desktop runs remain open. |
| M5 | Signed archive exported. Apple accepted the app and final DMG separately. Both tickets stapled and validated. Mounted app passed strict signing checks and Gatekeeper. The standalone app passed syspolicy_check distribution. A copied quarantined DMG passed Gatekeeper on the development Mac. A recipient-device install remains pending. |
| M6 and M7 | Planned. |
| M8 | Optional and deferred. |

The library, editor, settings, desktop and policy implementation are under Sources. Scripts contains build, test, fixture, inspection, benchmarking and release commands. Tests contains playback, display, storage, render, appearance and repeated-replacement checks. The distribution image and checksum are excluded from Git.

Final checks included CONFIGURATION=Release Scripts/test.sh, Scripts/appearance.sh, Scripts/extra-fixtures.sh, Scripts/benchmark.sh, the 150-cycle stress check, Scripts/package.sh with a configured profile, Scripts/notarize.sh and Scripts/verify.sh. The first extracted-app assessment found a missing standalone staple. Packaging now submits the app before the disk image. The repeated assessment passed.

Remaining release work is the manual matrix in verification.md. The package is suitable for personal testing. Friend-release acceptance still depends on the open hardware and visual checks. Additional limitations include original-only profiles, no general window-coverage pause detection, no fallback poster for a missing asset, and no measured decoder-energy or dropped-frame figures.

## Motion 0.1.1 (2) — menu bar video framing

Video Framing applies Fit Entire Video or Fill Screen to the selected display or all active displays. It centers the video at 1× zoom and updates the existing player layer while preserving playback position and pause state. Motion saves the choice with each display assignment.

The Release test suite passed. With a 16:9 fixture, the render test measured 440-pixel side bars on a 3440 × 1440 canvas and 152-pixel top and bottom bars on a 1280 × 1024 canvas. The two-display integration test changed the paused display to Fit, checked that the second display kept Fill, and restored the first display's Fit selection after restart.

## Motion 0.1.2 (3) — switch to the system wallpaper

The menu offers Show System Wallpaper or Show Motion Wallpaper for the selected display or all assigned displays. Showing the system wallpaper closes Motion’s window and pauses the video. Switching back reuses the loaded player. The assignment records the choice so a hidden wallpaper stays hidden on restart. Choosing a new video explicitly shows that video.

The Release suite passed. The two-display test checked the number of visible desktop windows after hiding one and then both, verified that wake kept the desktop hidden, checked playback position and manual pause, resumed a playing display independently and restored hidden assignments without launching players.

## Motion 0.1.3 (4) — restart selected wallpapers together

The menu restarts visible assigned videos at their individual trim points using a shared AVPlayer host-clock time. It clears manual and timed pauses for those videos. System suspension still applies. Hidden wallpapers stay hidden.

The Release test suite passed. On two displays, the integration test deliberately offset the playheads before restarting them. It checked that elapsed playback times agreed within one 30 fps frame. A separate run with trim starts of 0 and 0.4 seconds also passed. These checks sample player time, not monitor scanout or long-term drift.

## Motion 0.1.4 (5) — app identity and menu cleanup

Settings displays the bundle version, build number and website on every tab. The last menu item opens the same website. The Settings command hides its menu image. Removed explicit keyboard shortcuts from the status menu, library import and editor actions. The asset catalog contains the owner's color application icon and monochrome menu bar artwork.

The release suite passed. The menu check inspected the native menu and its submenus, the Settings image preference, website placement and the packaged icons. The installed application reported version 0.1.4, build 5.

## Motion 0.2.0 (6) — playlists, timed changes, fades and a new Library

Added saved playlists with an order, shuffle, change interval and fade. The Library has a full-name list, a playlist header, an inspector and a Now Playing bar. The menu has a Play Playlist submenu and names each display. Playlists continue after a relaunch. Collections change into playlists on the first launch.

Scripts/test.sh passed on two displays. The new playlist check measured a 3 s interval, a pause during the countdown and during the fade, a 2 s video that plays once, a cut, edits during playback and a relaunch. Scripts/interaction.sh passed for click, Command-click, double-click, row drag and Delete. The upgrade and the menu commands passed against a copy of the owner's library in an isolated home folder.

Not checked by hand: dropping Finder files or Library rows on a sidebar playlist, VoiceOver, and the fade in a long run.
