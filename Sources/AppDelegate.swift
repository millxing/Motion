import AppKit
import UniformTypeIdentifiers
import SwiftUI
import SwiftData

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let menu = NSMenu()
    private var libraryWindow: NSWindow?
    private var settingsWindow: NSWindow?
    private var container: ModelContainer?
    private func mediaStore() throws -> ModelContainer {
        if let container { return container }
        let store = try ModelContainer(for: Schema(versionedSchema: LibrarySchema.self))
        container = store
        return store
    }

    private var status: NSStatusItem?
    private let coordinator = DisplayCoordinator()
    private var selection: String?
    private var allDisplays = false
    private var targets: [String] {
        let online = coordinator.screens.map(\.id)
        if allDisplays { return online }
        if let selection, online.contains(selection) { return [selection] }
        return Array(online.prefix(1))
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status?.button?.image = NSImage(named: "StatusIcon")
        status?.button?.setAccessibilityLabel("Motion")
        status?.button?.toolTip = "Motion wallpaper controls"
        menu.delegate = self
        menu.autoenablesItems = false
        status?.menu = menu
        coordinator.start()
        if let path = ProcessInfo.processInfo.environment["MOTION_TEST_CLIP"] {
            for id in targets { coordinator.load(URL(fileURLWithPath: path), id: id) }
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let displays = NSMenu()
        let choices = coordinator.screens
        for (i, entry) in choices.enumerated() {
            let item = displays.addItem(withTitle: "Display \(i + 1) · \(entry.screen.localizedName)", action: #selector(selectDisplay(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = entry.id
            item.state = !allDisplays && targets.contains(entry.id) ? .on : .off
        }
        let all = displays.addItem(withTitle: "All Displays", action: #selector(selectDisplay(_:)), keyEquivalent: "")
        all.target = self
        all.state = allDisplays ? .on : .off
        let chooser = menu.addItem(withTitle: allDisplays ? "All Displays" : displays.items.first(where: { $0.state == .on })?.title ?? "Display", action: nil, keyEquivalent: "")
        chooser.submenu = displays
        let ids = targets
        let first = ids.first ?? ""
        let saved = coordinator.assignments[first]
        let hasVideo = ids.contains { coordinator.sessions[$0] != nil }
        for id in ids {
            let title = coordinator.isLoading(id) ? "Loading Video…" : coordinator.errors[id] ?? coordinator.assignments[id]?.name ?? "No Video Selected"
            let item = menu.addItem(withTitle: title, action: nil, keyEquivalent: "")
            item.isEnabled = false
            if let playlist = coordinator.playlistName(id) {
                menu.addItem(withTitle: "Playlist: \(playlist)", action: nil, keyEquivalent: "").isEnabled = false
            }
            if let session = coordinator.sessions[id] {
                let size = session.naturalSize
                menu.addItem(withTitle: "\(Int(size.width)) × \(Int(size.height)) · " + session.formatLabel + (session.player.rate == 0 ? " · Paused" : " · Playing"), action: nil, keyEquivalent: "").isEnabled = false
                if let error = session.looper.error ?? session.player.currentItem?.error {
                    menu.addItem(withTitle: error.localizedDescription, action: nil, keyEquivalent: "").isEnabled = false
                }
            }
        }
        for reason in coordinator.reasons.sorted() {
            menu.addItem(withTitle: "Paused · " + reason, action: nil, keyEquivalent: "").isEnabled = false
        }
        let assigned = ids.compactMap { coordinator.assignments[$0] }
        let useMotion = assigned.contains { $0.showsSystemWallpaper == true }
        add(useMotion ? "Show Motion Wallpaper" : "Show System Wallpaper",
            #selector(toggleWallpaper), enabled: !assigned.isEmpty)
        add("Choose Video…", #selector(choose))
        add(ids.contains { coordinator.assignments[$0]?.paused == true } ? "Resume" : "Pause", #selector(togglePause), enabled: hasVideo)
        add(allDisplays ? "Restart and Play Together" : "Restart and Play",
            #selector(restart), enabled: !coordinator.restartTargets(ids).isEmpty)
        let framing = NSMenu()
        let treatments = ids.compactMap { coordinator.sessions[$0]?.treatment }
        for (scale, title) in [("Fit", "Fit Entire Video"), ("Fill", "Fill Screen")] {
            let item = framing.addItem(withTitle: title, action: #selector(setFraming(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = scale
            let matches = treatments.filter { $0.scale == scale && $0.zoom == 1 && $0.horizontal == 0 && $0.vertical == 0 }.count
            if matches > 0 { item.state = matches == treatments.count ? .on : .mixed }
        }
        let frameItem = menu.addItem(withTitle: "Video Framing", action: nil, keyEquivalent: "")
        frameItem.submenu = framing
        frameItem.isEnabled = hasVideo && !ids.contains(where: coordinator.isLoading)
        let timed = NSMenu()
        for minutes in [5, 15, 60] {
            let item = timed.addItem(withTitle: "\(minutes) Minutes", action: #selector(timedPause(_:)), keyEquivalent: "")
            item.target = self
            item.tag = minutes
        }
        let pauseFor = menu.addItem(withTitle: "Pause For", action: nil, keyEquivalent: "")
        pauseFor.submenu = timed
        pauseFor.isEnabled = hasVideo
        let hasPlaylist = ids.contains { coordinator.playlistName($0) != nil }
        add(hasPlaylist ? "Previous Playlist Video" : "Previous Library Video", #selector(previousVideo))
        add(hasPlaylist ? "Next Playlist Video" : "Next Library Video", #selector(nextVideo))
        if hasPlaylist { add("Stop Playlist", #selector(stopPlaylist)) }
        add(saved?.muted == false ? "Mute" : "Unmute", #selector(toggleMute), enabled: coordinator.sessions[first] != nil)
        menu.addItem(.separator())
        add(coordinator.testDisplay == first ? "Show on Desktop" : "Show in Test Window", #selector(toggleWindow), enabled: !allDisplays && hasVideo && saved?.showsSystemWallpaper != true)
        add("Library…", #selector(openLibrary))
        let settings = add("Settings…", #selector(openSettings))
        if #available(macOS 27, *) { settings.preferredImageVisibility = .hidden }
        let volume = NSMenu()
        for percent in [0, 25, 50, 75, 100] {
            let item = volume.addItem(withTitle: "\(percent)%", action: #selector(setVolume(_:)), keyEquivalent: "")
            item.target = self
            item.tag = percent
            item.state = Float(percent)/100 == (saved?.volume ?? 1) ? .on : .off
        }
        let volumeItem = menu.addItem(withTitle: "Volume", action: nil, keyEquivalent: "")
        volumeItem.submenu = volume
        volumeItem.isEnabled = hasVideo
        menu.addItem(.separator())
        add("Quit Motion", #selector(quit))
        menu.addItem(.separator())
        add(MotionInfo.website.host()!, #selector(openWebsite))
    }

    @discardableResult
    private func add(_ title: String, _ action: Selector, enabled: Bool = true) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        item.target = self
        item.isEnabled = enabled
        return item
    }

    @objc private func choose() {
        let previous = NSWorkspace.shared.frontmostApplication
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.movie, .video]
        panel.allowsMultipleSelection = false
        NSApp.activate()
        let result = panel.runModal()
        if NSApp.isActive, previous?.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            previous?.activate()
        }
        if result == .OK, let url = panel.url { for id in targets { coordinator.load(url, id: id) } }
    }

    @objc private func selectDisplay(_ sender: NSMenuItem) {
        selection = sender.representedObject as? String
        allDisplays = selection == nil
    }

    @objc private func toggleWallpaper() {
        let showSystem = !targets.contains { coordinator.assignments[$0]?.showsSystemWallpaper == true }
        coordinator.showSystemWallpaper(showSystem, ids: targets)
    }

    @objc private func restart() { coordinator.restartAndPlay(targets) }

    @objc private func togglePause() {
        coordinator.setPaused(!targets.contains { coordinator.assignments[$0]?.paused == true }, ids: targets)
    }

    @objc private func toggleMute() {
        if let id = targets.first { coordinator.setMuted(coordinator.assignments[id]?.muted == false, id: id) }
    }

    @objc private func toggleWindow() {
        if let id = targets.first { coordinator.togglePresentation(id: id) }
    }

    @objc private func timedPause(_ sender: NSMenuItem) {
        coordinator.setPaused(true, ids: targets, until: Date().addingTimeInterval(Double(sender.tag) * 60))
    }

    @objc private func previousVideo() { step(-1) }
    @objc private func nextVideo() { step(1) }
    @objc private func stopPlaylist() { coordinator.stopPlaylists(targets) }

    private func step(_ direction: Int) {
        let ids = targets
        if ids.contains(where: { coordinator.playlistName($0) != nil }) {
            coordinator.stepPlaylists(ids, by: direction)
            return
        }
        do {
            let media = try mediaStore().mainContext.fetch(FetchDescriptor<Media>(sortBy: [SortDescriptor(\.name)]))
            guard !media.isEmpty else { openLibrary(); return }
            let name = ids.first.flatMap { coordinator.assignments[$0]?.name }
            let current = media.firstIndex { (try? $0.url().lastPathComponent) == name }
            let index = current.map { ($0 + direction + media.count) % media.count } ?? (direction > 0 ? 0 : media.count - 1)
            let url = try media[index].url()
            for id in ids { coordinator.load(url, id: id, treatment: media[index].treatment) }
        } catch { NSAlert(error: error).runModal() }
    }

    @objc private func setFraming(_ sender: NSMenuItem) {
        if let scale = sender.representedObject as? String { coordinator.setFraming(scale, ids: targets) }
    }

    @objc private func setVolume(_ sender: NSMenuItem) {
        if let id = targets.first { coordinator.setVolume(Float(sender.tag)/100, id: id) }
    }

    private func window<Content: View>(_ title: String, _ size: NSSize, _ view: Content) -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = title
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.setContentSize(size)
        window.isReleasedWhenClosed = false
        window.center()
        window.setFrameAutosaveName("Motion " + title)
        return window
    }

    @objc private func openLibrary() {
        do {
            if libraryWindow == nil {
                let store = try mediaStore()
                libraryWindow = window("Library", NSSize(width: 920, height: 580), LibraryView(coordinator: coordinator).modelContainer(store))
            }
            NSApp.activate()
            libraryWindow?.makeKeyAndOrderFront(nil)
        } catch { NSAlert(error: error).runModal() }
    }

    @objc private func openSettings() {
        if settingsWindow == nil { settingsWindow = window("Settings", NSSize(width: 520, height: 370), SettingsView(coordinator: coordinator)) }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func openWebsite() { NSWorkspace.shared.open(MotionInfo.website) }

    @objc private func quit() { NSApp.terminate(nil) }

    func applicationWillTerminate(_ notification: Notification) {
        coordinator.stop()
    }
}
