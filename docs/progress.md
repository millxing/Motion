# Progress

M0 passed. Built on arm64 macOS 27.2.1 (26B131), Xcode 27.0 (27A266a), SDK 27.0. Xcode was already installed. No dependencies installed. The deployment target is macOS 26. See architecture.md for the source audit.

M1 passed its desktop gate on the M4 Max with two 3440 × 1440 displays. On the primary display Window Server listed Finder at −2147483603, Motion at −2147483622, and WindowManager background at −2147483624. Ableton Live was frontmost. The owner confirmed visible motion behind icons, icon selection, continued motion while using another app and restoration after Quit. The built bundle has LSUIElement enabled and starts with accessory activation policy.

Scripts/test.sh built Motion, verified its signature and agent flag, generated a two-second H.264/AAC clip, decoded to an AVPlayerLayer, observed two loops and checked mute, pause, resume and rejection of a missing file. Scripts/inspect.swift sampled window order. The release scripts passed shell syntax checks only. Signing and notarization are pending.

M2 implementation uses Core Graphics display UUIDs and restores bookmarked assignments. The integration test passed on two physical displays with separate identities, identical monitor model names and one negative display origin. It restored both sessions and a manual pause after coordinator restart, combined simulated sleep events and verified exclusive audio. Physical disconnect, real sleep/wake, lock, Spaces and fullscreen still require manual tests. No fullscreen coverage heuristic is enabled.

M3 and M4 code adds a SwiftData library, managed and referenced imports, cached thumbnails, collections, search, a shared preview/desktop canvas, trim, crop, effects, speed and volume. The integration test reopened a disk store and checked metadata, thumbnails, saved treatments, filtered playback, trim rejection and the original SHA-256 after removal. Both display and media integration tests passed. Appearance snapshots of Library, Editor and Settings were generated with Scripts/appearance.sh. These view-level captures omit the window toolbar and live video layer.
