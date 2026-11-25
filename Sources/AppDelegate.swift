import AppKit
import UniformTypeIdentifiers

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let menu = NSMenu()
    private var status: NSStatusItem?
    private var playback: Playback?
    private var presentation: Presentation?
    private var videoName = "No Video Selected"
    private var loading: Task<Void, Never>?
    private var paused = false
    private var testWindow = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status?.button?.image = NSImage(systemSymbolName: "play.rectangle", accessibilityDescription: "Motion")
        status?.button?.toolTip = "Motion wallpaper controls"
        menu.delegate = self
        menu.autoenablesItems = false
        status?.menu = menu
        if let path = ProcessInfo.processInfo.environment["MOTION_TEST_CLIP"] {
            load(URL(fileURLWithPath: path))
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let state = loading != nil ? "Loading Video…" : videoName
        menu.addItem(withTitle: state, action: nil, keyEquivalent: "").isEnabled = false
        if let error = playback?.looper.error ?? playback?.player.currentItem?.error {
            menu.addItem(withTitle: error.localizedDescription, action: nil, keyEquivalent: "").isEnabled = false
        }
        add("Choose Video…", #selector(choose), "o")
        add(paused ? "Resume" : "Pause", #selector(togglePause), "p", enabled: playback != nil)
        add(playback?.player.isMuted == false ? "Mute" : "Unmute", #selector(toggleMute), "m", enabled: playback != nil)
        menu.addItem(.separator())
        add(testWindow ? "Show on Desktop" : "Show in Test Window", #selector(toggleWindow), "", enabled: playback != nil)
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
        if result == .OK, let url = panel.url { load(url) }
    }

    private func load(_ url: URL) {
        loading?.cancel()
        loading = Task {
            do {
                let next = try await Playback(url: url)
                guard !Task.isCancelled else { next.stop(); return }
                guard let screen = NSScreen.screens.first else {
                    next.stop()
                    throw CocoaError(.featureUnsupported)
                }
                presentation?.close()
                playback?.stop()
                playback = next
                videoName = url.lastPathComponent
                paused = false
                presentation = Presentation(screen: screen, playback: next, testWindow: testWindow)
                next.player.play()
            } catch {
                guard !Task.isCancelled else { return }
                let alert = NSAlert()
                alert.messageText = "Couldn’t play this video"
                alert.informativeText = error.localizedDescription
                alert.runModal()
            }
            loading = nil
        }
    }

    @objc private func togglePause() {
        guard let playback else { return }
        paused.toggle()
        if paused { playback.player.pause() } else { playback.player.play() }
    }

    @objc private func toggleMute() { playback?.player.isMuted.toggle() }

    @objc private func toggleWindow() {
        guard let playback, let screen = NSScreen.screens.first else { return }
        presentation?.close()
        testWindow.toggle()
        presentation = Presentation(screen: screen, playback: playback, testWindow: testWindow)
    }

    @objc private func quit() { NSApp.terminate(nil) }

    func applicationWillTerminate(_ notification: Notification) {
        loading?.cancel()
        presentation?.close()
        playback?.stop()
    }
}
