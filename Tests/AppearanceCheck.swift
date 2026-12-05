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
        let sample = try await MediaFiles.importVideo(url, managed: false, context: container.mainContext)
        let second = try await MediaFiles.importVideo(url, managed: false, context: container.mainContext)
        second.name = "Second video"
        defer {
            for media in [sample, second] { try? FileManager.default.removeItem(at: MediaFiles.thumbnail(media.id)) }
        }
        let out = URL(fileURLWithPath: CommandLine.arguments[2])
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        for dark in [false, true] {
            let mode = dark ? "dark" : "light"
            let views: [(String, AnyView, NSSize)] = [
                ("library", AnyView(LibraryView(coordinator: coordinator).modelContainer(container)), NSSize(width: 920, height: 580)),
                ("editor", AnyView(Editor(media: sample, apply: { _, _ in })), NSSize(width: 550, height: 740)),
                ("settings", AnyView(SettingsView(coordinator: coordinator)), NSSize(width: 510, height: 360))
            ]
            for (name, view, size) in views {
                let host = NSHostingController(rootView: view.environment(\.colorScheme, dark ? .dark : .light))
                let window = NSWindow(contentViewController: host)
                window.isReleasedWhenClosed = false
                window.title = name
                window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                window.setContentSize(size)
                window.setFrameOrigin(NSPoint(x: -30000, y: 0))
                window.orderBack(nil)
                try await Task.sleep(for: .milliseconds(550))
                print(name, mode, "toolbar items:", window.toolbar?.items.count ?? 0, "window size:", window.frame.size)
                let content = host.view
                content.layoutSubtreeIfNeeded()
                guard let bitmap = content.bitmapImageRepForCachingDisplay(in: content.bounds) else { throw CocoaError(.fileWriteUnknown) }
                content.cacheDisplay(in: content.bounds, to: bitmap)
                guard let png = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
                try png.write(to: out.appending(path: name + "-" + mode + ".png"))
                window.close()
            }
        }
    }
}
