import AppKit
import SwiftUI
import SwiftData

/// Sends clicks, keys and a row drag to an off-screen Library window. The real pointer does not move.
@main
struct InteractionCheck {
    /// Lists handle clicks differently in an inactive app. This app reports that it is active, and stays in the background.
    final class ActiveApp: NSApplication {
        override var isActive: Bool { true }
        override var keyWindow: NSWindow? { windows.last { $0 is ActiveWindow && $0.isVisible } }
    }

    /// Accepts clicks although the app stays in the background.
    final class ActiveWindow: NSWindow {
        override var isKeyWindow: Bool { true }
        override var isMainWindow: Bool { true }
    }

    final class Drag: NSObject, NSDraggingInfo {
        let table: NSTableView, point: NSPoint, pasteboard: NSPasteboard
        init(_ table: NSTableView, _ point: NSPoint, _ pasteboard: NSPasteboard) { self.table = table; self.point = point; self.pasteboard = pasteboard }
        var draggingDestinationWindow: NSWindow? { table.window }
        var draggingSourceOperationMask: NSDragOperation { [.move, .copy, .generic] }
        var draggingLocation: NSPoint { point }
        var draggedImageLocation: NSPoint { point }
        nonisolated var draggedImage: NSImage? { nil }
        var draggingPasteboard: NSPasteboard { pasteboard }
        var draggingSource: Any? { table }
        var draggingSequenceNumber: Int { 1 }
        func slideDraggedImage(to screenPoint: NSPoint) {}
        var draggingFormation: NSDraggingFormation = .default
        var animatesToDestination = false
        var numberOfValidItemsForDrop = 1
        func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass],
                                    searchOptions: [NSPasteboard.ReadingOptionKey: Any], using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
        var springLoadingHighlight: NSSpringLoadingHighlight { .none }
        func resetSpringLoading() {}
    }

    @MainActor static func main() {
        let app = ActiveApp.shared
        app.setActivationPolicy(.accessory)
        setvbuf(stdout, nil, _IONBF, 0)
        Task {
            do { try await check(app) } catch { print("Failed:", error); exit(1) }
            exit(0)
        }
        app.run()
    }

    @MainActor static func check(_ app: NSApplication) async throws {
        let schema = Schema(versionedSchema: LibrarySchema.self)
        let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
        let url = URL(fileURLWithPath: CommandLine.arguments[1])
        var videos: [Media] = []
        for name in ["A", "B", "C", "D"] {
            let media = try await MediaFiles.importVideo(url, managed: false, context: container.mainContext)
            media.name = name
            videos.append(media)
        }
        let ids = videos.map(\.id)
        let playlist = Playlist(name: "Evening", videos: ids)
        container.mainContext.insert(playlist)
        try container.mainContext.save()
        let suite = "motion.test." + UUID().uuidString
        let coordinator = DisplayCoordinator(defaults: UserDefaults(suiteName: suite)!)
        coordinator.videoSource = { _ in (url, Treatment()) }
        defer {
            coordinator.stop()
            UserDefaults.standard.removePersistentDomain(forName: suite)
            UserDefaults.standard.removeObject(forKey: "libraryPage")
            for id in ids { try? FileManager.default.removeItem(at: MediaFiles.thumbnail(id)) }
        }
        let display = coordinator.screens[0].id

        func open(_ page: String) async throws -> (NSWindow, NSTableView) {
            UserDefaults.standard.set(page, forKey: "libraryPage")
            let host = NSHostingController(rootView: LibraryView(coordinator: coordinator).modelContainer(container))
            let window = ActiveWindow(contentViewController: host)
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 1140, height: 660))
            window.setFrameOrigin(NSPoint(x: -30000, y: 0))
            window.orderBack(nil)
            try await pause(900)
            func tables(_ view: NSView) -> [NSTableView] { (view as? NSTableView).map { [$0] } ?? view.subviews.flatMap(tables) }
            guard let table = tables(window.contentView!).first(where: { $0.numberOfRows == 4 && $0.bounds.width > 400 }) else { fatalError("No video list") }
            return (window, table)
        }
        func pause(_ ms: Int) async throws { try await Task.sleep(for: .milliseconds(ms)) }
        func click(_ window: NSWindow, _ table: NSTableView, _ row: Int, count: Int = 1, flags: NSEvent.ModifierFlags = []) async throws {
            let rect = table.rect(ofRow: row)
            let point = table.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil)
            for number in 1...count {
                func event(_ type: NSEvent.EventType) -> NSEvent {
                    NSEvent.mouseEvent(with: type, location: point, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                       windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: number, pressure: 1)!
                }
                // Use the normal event queue and a real press time. Lists ignore a press without a duration.
                app.postEvent(event(.leftMouseDown), atStart: false)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { app.postEvent(event(.leftMouseUp), atStart: false) }
                try await pause(140)
            }
            try await pause(400)
        }

        /// In a background app, standard lists ignore a single queued click on a row without `draggable`.
        /// Send the click to the table directly. A control test with a plain SwiftUI list showed the same limit.
        func clickDirectly(_ window: NSWindow, _ table: NSTableView, _ row: Int) async throws {
            let rect = table.rect(ofRow: row)
            func event(_ type: NSEvent.EventType) -> NSEvent {
                NSEvent.mouseEvent(with: type, location: table.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil), modifierFlags: [],
                                   timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                                   eventNumber: 0, clickCount: 1, pressure: 1)!
            }
            app.postEvent(event(.leftMouseUp), atStart: false)
            table.mouseDown(with: event(.leftMouseDown))
            try await pause(400)
        }

        var (window, table) = try await open("all")
        try await click(window, table, 1)
        precondition(table.selectedRowIndexes == [1], "A click selects a draggable row")
        try await click(window, table, 3, flags: .command)
        precondition(table.selectedRowIndexes == [1, 3], "Command-click extends the selection")
        try await click(window, table, 2, count: 2)
        try await pause(800)
        precondition(coordinator.assignments[display]?.videoID == ids[2], "Double-click plays a video")
        precondition(coordinator.playlist(display) == nil)
        print("Passed: click, Command-click and double-click in All Videos.")
        window.close()

        (window, table) = try await open(playlist.id.uuidString)
        try await click(window, table, 1, count: 2)
        // The change includes a fade out of one second.
        try await pause(2500)
        precondition(coordinator.playlist(display)?.id == playlist.id && coordinator.assignments[display]?.videoID == ids[1],
                     "Double-click starts the playlist at the video")

        // Drag row 0 below row 2 through the table's own drag and drop methods.
        let outline = table as! NSOutlineView
        let source = outline.dataSource!
        let item = outline.item(atRow: 0)!
        guard let writer = source.outlineView?(outline, pasteboardWriterForItem: item) else { fatalError("Rows cannot be dragged") }
        let pasteboard = NSPasteboard(name: .init(suite))
        pasteboard.clearContents()
        pasteboard.writeObjects([writer])
        let rect = outline.rect(ofRow: 3)
        let drag = Drag(outline, outline.convert(NSPoint(x: rect.midX, y: rect.minY), to: nil), pasteboard)
        let parent = outline.parent(forItem: item)
        let offset = outline.childIndex(forItem: item)
        // SwiftUI accepts a reorder only after a drag session starts.
        let dragged = NSDraggingItem(pasteboardWriter: writer)
        dragged.setDraggingFrame(NSRect(x: 0, y: 0, width: 10, height: 10), contents: nil)
        let start = NSEvent.mouseEvent(with: .leftMouseDragged, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                       context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        let session = outline.beginDraggingSession(with: [dragged], event: start, source: outline)
        source.outlineView?(outline, draggingSession: session, willBeginAt: .zero, forItems: [item])
        let operation = source.outlineView?(outline, validateDrop: drag, proposedItem: parent, proposedChildIndex: offset + 3) ?? []
        let accepted = source.outlineView?(outline, acceptDrop: drag, item: parent, childIndex: offset + 3) ?? false
        try await pause(400)
        let order = playlist.videos.map { id in videos.first { $0.id == id }!.name }
        precondition(operation == .move && accepted && order == ["B", "C", "A", "D"], "A drag changes the playlist order")
        pasteboard.releaseGlobally()

        try await clickDirectly(window, table, 3)
        precondition(table.selectedRowIndexes == [3], "A click selects a playlist row")
        let removed = playlist.videos[3]
        window.makeFirstResponder(table)
        let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                   windowNumber: window.windowNumber, context: nil, characters: "\u{7f}", charactersIgnoringModifiers: "\u{7f}", isARepeat: false, keyCode: 51)!
        window.sendEvent(key)
        try await pause(400)
        precondition(playlist.videos.count == 3 && !playlist.videos.contains(removed), "Delete removes the video from the playlist")
        precondition(coordinator.playlist(display)?.videos == playlist.videos, "An edit reaches the playing playlist")
        let remaining = try container.mainContext.fetchCount(FetchDescriptor<Media>())
        precondition(remaining == 4)
        print("Passed: double-click starts a playlist, a drag changes its order, Delete removes from the playlist only, and edits reach the display.")
        window.close()
    }
}
