import AppKit
import AVFoundation

@main
struct DisplayCheck {
    @MainActor static func main() async throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let suite = "motion.test." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let coordinator = DisplayCoordinator(defaults: defaults)
        coordinator.start()
        let ids = coordinator.screens.map(\.id)
        precondition(!ids.isEmpty && Set(ids).count == ids.count)
        let url = URL(fileURLWithPath: CommandLine.arguments[1])
        for id in ids { coordinator.load(url, id: id) }
        try await waitForSessions(coordinator, ids.count)
        coordinator.setPaused(true, ids: [ids[0]])
        let session = coordinator.sessions[ids[0]]
        coordinator.setFraming("Fit", ids: [ids[0]])
        precondition(coordinator.sessions[ids[0]] === session && session?.player.rate == 0)
        precondition(session?.treatment.scale == "Fit")
        if ids.count > 1 { precondition(coordinator.sessions[ids[1]]?.treatment.scale == "Fill") }
        let events = NSWorkspace.shared.notificationCenter
        events.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
        events.post(name: NSWorkspace.willSleepNotification, object: nil)
        events.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
        precondition(coordinator.sessions.values.allSatisfy { $0.player.rate == 0 })
        events.post(name: NSWorkspace.didWakeNotification, object: nil)
        precondition(coordinator.sessions[ids[0]]?.player.rate == 0)
        func visibleDesktops() -> Int {
            app.windows.filter { $0 is DesktopWindow && $0.isVisible }.count
        }
        coordinator.showSystemWallpaper(true, ids: [ids[0]])
        precondition(visibleDesktops() == ids.count - 1)
        events.post(name: NSWorkspace.didWakeNotification, object: nil)
        precondition(visibleDesktops() == ids.count - 1 && session?.player.rate == 0)
        let position = session?.player.currentTime()
        coordinator.showSystemWallpaper(false, ids: [ids[0]])
        precondition(visibleDesktops() == ids.count && session?.player.currentTime() == position)
        precondition(session?.player.rate == 0 && coordinator.sessions[ids[0]] === session)
        coordinator.showSystemWallpaper(true, ids: ids)
        precondition(visibleDesktops() == 0)
        precondition(coordinator.sessions.values.allSatisfy { $0.player.rate == 0 })
        if let other = ids.dropFirst().first {
            coordinator.setPaused(false, ids: [other])
            precondition(coordinator.sessions[other]?.player.rate == 0)
            coordinator.showSystemWallpaper(false, ids: [other])
            precondition(visibleDesktops() == 1)
            if coordinator.reasons.isEmpty { precondition(coordinator.sessions[other]?.player.rate == 1) }
            coordinator.showSystemWallpaper(true, ids: [other])
        }
        coordinator.stop()
        precondition(coordinator.sessions.isEmpty)
        let restored = DisplayCoordinator(defaults: defaults)
        restored.start()
        defer { restored.stop() }
        precondition(restored.sessions.isEmpty && ids.allSatisfy { restored.assignments[$0]?.showsSystemWallpaper == true })
        restored.showSystemWallpaper(false, ids: ids)
        try await waitForSessions(restored, ids.count)
        precondition(restored.sessions[ids[0]]?.treatment.scale == "Fit")
        precondition(restored.assignments[ids[0]]?.paused == true)
        precondition(restored.sessions[ids[0]]?.player.rate == 0)
        if ids.count > 1 {
            restored.setMuted(false, id: ids[0])
            restored.setMuted(false, id: ids[1])
            precondition(restored.sessions[ids[0]]?.player.isMuted == true)
            precondition(restored.sessions[ids[1]]?.player.isMuted == false)
        }
        print("Passed: assigned and restored", ids.count, "displays, retained manual pause, composed sleep reasons and released sessions.")
    }

    @MainActor static func waitForSessions(_ coordinator: DisplayCoordinator, _ count: Int) async throws {
        for _ in 0..<100 {
            if coordinator.sessions.count == count { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw CocoaError(.executableRuntimeMismatch)
    }
}
