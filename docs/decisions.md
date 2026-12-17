# Decisions

Use a separate local Git repository for Motion. The parent directory contains two planning documents and has no Git history.

The primary action is to choose a video in the menu, then select Open in the system file picker. Pause and Resume sit directly in the menu. Disable playback controls until a video loads. Keep the current video when another import fails. Use a native menu with system colors and a labeled template symbol. A diagnostic window uses the same video session.

Test a mouse-transparent window one level above the system desktop and below the Finder icon level. The desired ordering is an assumption until checked on the running system. Do not change the wallpaper preference.

Library uses a searchable thumbnail grid, a display assignment menu in its inspector and a separate editor sheet. The editor holds a draft until Apply. Settings groups persistent preferences by task. Both the editor and wallpaper use VideoCanvas to calculate framing. Generated thumbnails are still images to avoid opening a decoder per grid item.

Use the owner-approved com.robschoen.motion identifier for development and distribution. The release build uses a Developer ID Application certificate and hardened runtime. The owner identified the Voice Studio release setup as the source for the existing notarization profile.

Assumption: the initial license permits personal use by the owner and invited recipients. It grants no public redistribution rights.

Playlists replace collections. A collection was one text field per video, so a video could be in only one, and the order could not change. `Playlist` stores the video IDs in order, plus shuffle, interval and fade. `PlaylistPlan` is the copy that playback uses, so Displays.swift does not depend on SwiftData.

The Library shows a list instead of a thumbnail grid. The file names are about 55 characters long and differ in the middle, so any truncation hides the difference. Names wrap and are never shortened in the list.

The interval counts playing time on the suspending clock. A video that plays once uses a boundary time observer on the player, which follows pauses, speed and restarts. The fade goes through black because the owner asked for a fade out and a fade in. An independent UI review suggested a crossfade as the default. The owner's request took priority.

A new video loads, and its first frame is ready, before the old video fades or closes. A pause during the fade out cancels the change and brings the old video back.

The menu bar icon is one bold "M" ribbon in a vector file. The earlier artwork had stacked frames and thin lines that blurred at 18 points. The app icon keeps the full artwork.
