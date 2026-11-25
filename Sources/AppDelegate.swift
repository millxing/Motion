import AppKit
import UniformTypeIdentifiers

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let menu = NSMenu()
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
        status?.button?.image = NSImage(systemSymbolName: "play.rectangle", accessibilityDescription: "Motion")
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
            menu.addItem(withTitle: title, action: nil, keyEquivalent: "").isEnabled = false
        }
        for reason in coordinator.reasons.sorted() {
            menu.addItem(withTitle: "Paused · " + reason, action: nil, keyEquivalent: "").isEnabled = false
        }
        add("Choose Video…", #selector(choose), "o")
        add(ids.contains { coordinator.assignments[$0]?.paused == true } ? "Resume" : "Pause", #selector(togglePause), "p", enabled: hasVideo)
        add(saved?.muted == false ? "Mute" : "Unmute", #selector(toggleMute), "m", enabled: coordinator.sessions[first] != nil)
        menu.addItem(.separator())
        add(coordinator.testDisplay == first ? "Show on Desktop" : "Show in Test Window", #selector(toggleWindow), "", enabled: !allDisplays && hasVideo)
        menu.addItem(.separator())
        add("Quit Motion", #selector(quit), "q")
    }

    private func add(_ title: String, _ action: Selector, _ key: String, enabled: Bool = true) {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
        item.target = self
        item.isEnabled = enabled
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

    @objc private func togglePause() {
        coordinator.setPaused(!targets.contains { coordinator.assignments[$0]?.paused == true }, ids: targets)
    }

    @objc private func toggleMute() {
        if let id = targets.first { coordinator.setMuted(coordinator.assignments[id]?.muted == false, id: id) }
    }

    @objc private func toggleWindow() {
        if let id = targets.first { coordinator.togglePresentation(id: id) }
    }

    @objc private func quit() { NSApp.terminate(nil) }

    func applicationWillTerminate(_ notification: Notification) {
        coordinator.stop()
    }
}
