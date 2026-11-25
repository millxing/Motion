# Decisions

Use a separate local Git repository for Motion. The parent directory contains two planning documents and has no Git history.

The primary action is to choose a video in the menu, then select Open in the system file picker. Pause and Resume sit directly in the menu. Disable playback controls until a video loads. Keep the current video when another import fails. Use a native menu with system colors and a labeled template symbol. A diagnostic window uses the same video session.

Test a mouse-transparent window one level above the system desktop and below the Finder icon level. The desired ordering is an assumption until checked on the running system. Do not change the wallpaper preference.

Library uses a searchable thumbnail grid, a display assignment menu in its inspector and a separate editor sheet. The editor holds a draft until Apply. Settings groups persistent preferences by task. Both the editor and wallpaper use VideoCanvas to calculate framing. Generated thumbnails are still images to avoid opening a decoder per grid item.

Use the owner-approved com.robschoen.motion identifier for development and distribution. The release build uses a Developer ID Application certificate and hardened runtime. The owner identified the Voice Studio release setup as the source for the existing notarization profile.

Assumption: the initial license permits personal use by the owner and invited recipients. It grants no public redistribution rights.
