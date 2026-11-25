# Architecture

AppKit owns the status menu and desktop window. AVFoundation decodes local files. A normal test window can host the same player layer to isolate window-order faults. The primary display is the first screen in the AppKit screen list.

## Reference audit

- [layton-brewer/LiveWall at cae5c748](https://github.com/layton-brewer/LiveWall/tree/cae5c748032a5f03a3c81f63d7dc7b54851a1587). License metadata MIT. Desktop level and mouse transparency. Screen changes trigger reconciliation.
- [Narcissus-tazetta/LiveWallpaper at 9a510d7d](https://github.com/Narcissus-tazetta/LiveWallpaper/tree/9a510d7d14860e2fb80da7705d4f5c970add293e). License metadata MIT. Playback code discusses queue copies and explicit looper teardown.
- [ritulsingh/WallFlow at b0946f51](https://github.com/ritulsingh/WallFlow/tree/b0946f519e9b8143e223ba3a9dceeca454f206a8). License metadata MIT. Desktop manager and playback environment observe display changes.
- [brendanrong/livewall at dec43c45](https://github.com/brendanrong/livewall/tree/dec43c45c54cc9e733a2fe6f2b456ab2383e1756). License metadata absent. Desktop level and mouse transparency.
- [XanderSchmitz/LiveWall at d95eb949](https://github.com/XanderSchmitz/LiveWall/tree/d95eb949b6a42a948ccfebe4bb05c437c1e5d311). PolyForm Noncommercial 1.0.0. The engine retains its looper. The diagnostics panel ignores mouse events.
- [kageroumado/phosphene at d106a836](https://github.com/kageroumado/phosphene/tree/d106a8360933f6ed9f3bdd06a5a0feb58cefc8a2). License metadata MIT. Experimental integration reference. No baseline implementation reused.

Implementation is original. No reference code or media was included. Apple API references: [looping](https://developer.apple.com/documentation/avfoundation/avplayerlooper) and [mouse transparency](https://developer.apple.com/documentation/appkit/nswindow/ignoresmouseevents).

The coordinator owns players, loopers, presentation windows and pending loads per Core Graphics display UUID. A versioned UserDefaults payload keeps reference bookmarks, pause state, volume and applied treatments. SwiftData schema 1.0 stores library entries and their saved treatment. Managed media lives under Application Support/Motion/Media. Generated JPEGs live in Caches/Motion/Thumbnails. The build requests no sandbox entitlements.

SwiftUI hosts Library, Editor and Settings in AppKit windows. An AVPlayerLayer in VideoCanvas draws both the editor preview and desktop playback. Core Image filters run in an AVVideoComposition only when the treatment requests color, dimming or blur. A full custom frame renderer has no measured justification in this build.
