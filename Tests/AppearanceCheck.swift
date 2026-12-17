import AppKit
import SwiftUI
import SwiftData

@main
struct AppearanceCheck {
    @MainActor static func main() async throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let schema = Schema(versionedSchema: LibrarySchema.self)
        let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
        let coordinator = DisplayCoordinator()
        let url = URL(fileURLWithPath: CommandLine.arguments[1])
        let names = ["Aurora-Cobalt-Sweep-Calm-0.25x-3440x1440-HDR-Loop-64s", "Aurora-Fluid-Cobalt-Calm-0.5x-Loop-3440x1440-HDR-64s",
                     "Aurora-Fluid-Cobalt-Calm-1x-Loop-3440x1440-HDR-64s", "Harbor lights"]
        var videos: [Media] = []
        for name in names {
            let media = try await MediaFiles.importVideo(url, managed: false, context: container.mainContext)
            media.name = name
            videos.append(media)
        }
        videos[1].favorite = true
        let sample = videos[0]
        let evening = Playlist(name: "Evening", videos: videos.map(\.id))
        let empty = Playlist(name: "Focus")
        container.mainContext.insert(evening)
        container.mainContext.insert(empty)
        try container.mainContext.save()
        defer {
            for media in videos { try? FileManager.default.removeItem(at: MediaFiles.thumbnail(media.id)) }
            UserDefaults.standard.removeObject(forKey: "libraryPage")
        }
        // Show the Now Playing bar. The playlist runs on the desktop during this check.
        coordinator.videoSource = { _ in (url, Treatment()) }
        coordinator.play(evening.plan, ids: Array(coordinator.screens.map(\.id).prefix(1)))
        coordinator.load(url, id: coordinator.screens.last!.id, videoID: videos[3].id, keepingPlaylist: true)
        defer { coordinator.stop() }
        func library(_ page: String) -> AnyView {
            UserDefaults.standard.set(page, forKey: "libraryPage")
            return AnyView(LibraryView(coordinator: coordinator).modelContainer(container))
        }
        let out = URL(fileURLWithPath: CommandLine.arguments[2])
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        for dark in [false, true] {
            let mode = dark ? "dark" : "light"
            let views: [(String, () -> AnyView, NSSize)] = [
                ("library", { library("all") }, NSSize(width: 1140, height: 660)),
                ("playlist", { library(evening.id.uuidString) }, NSSize(width: 1140, height: 660)),
                ("playlist-narrow", { library(evening.id.uuidString) }, NSSize(width: 940, height: 480)),
                ("playlist-empty", { library(empty.id.uuidString) }, NSSize(width: 1140, height: 660)),
                ("add-videos", { AnyView(AddVideosSheet(playlist: empty, library: videos)) }, NSSize(width: 640, height: 480)),
                ("inspector", { AnyView(VideoInspector(media: sample, playlists: [evening, empty], targetName: "All Displays",
                                                       play: {}, edit: {}, showInFinder: {}, relink: {})) }, NSSize(width: 280, height: 760)),
                ("editor", { AnyView(Editor(media: sample, apply: { _, _ in })) }, NSSize(width: 550, height: 740)),
                ("settings", { AnyView(SettingsView(coordinator: coordinator)) }, NSSize(width: 510, height: 360))
            ]
            for (name, view, size) in views {
                let host = NSHostingController(rootView: view().environment(\.colorScheme, dark ? .dark : .light))
                let window = NSWindow(contentViewController: host)
                window.isReleasedWhenClosed = false
                window.title = name
                window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                window.setContentSize(size)
                window.setFrameOrigin(NSPoint(x: -30000, y: 0))
                window.orderBack(nil)
                try await Task.sleep(for: .milliseconds(900))
                // Capture the frame view, so the toolbar is in the picture.
                guard let content = host.view.window?.contentView?.superview else { throw CocoaError(.fileWriteUnknown) }
                content.layoutSubtreeIfNeeded()
                guard let bitmap = content.bitmapImageRepForCachingDisplay(in: content.bounds) else { throw CocoaError(.fileWriteUnknown) }
                content.cacheDisplay(in: content.bounds, to: bitmap)
                guard let png = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
                try png.write(to: out.appending(path: name + "-" + mode + ".png"))
                if ProcessInfo.processInfo.environment["MOTION_WINDOW_CAPTURE"] != nil {
                    let capture = Process()
                    capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                    capture.arguments = ["-x", "-o", "-l", String(window.windowNumber), out.appending(path: name + "-window-" + mode + ".png").path]
                    try capture.run()
                    capture.waitUntilExit()
                }
                window.close()
            }
        }
    }
}
