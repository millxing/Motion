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
        for (index, id) in ids.enumerated() {
            var treatment = Treatment()
            treatment.start = Double(index % 2) * 0.4
            treatment.end = treatment.start + 1.5
            coordinator.load(url, id: id, treatment: treatment)
        }
        try await waitForSessions(coordinator, ids.count)
        if coordinator.reasons.isEmpty {
            for _ in 0..<100 {
                if coordinator.restartTargets(ids).count == ids.count { break }
                try await Task.sleep(for: .milliseconds(50))
            }
            coordinator.setPaused(true, ids: ids, until: Date().addingTimeInterval(60))
            for (index, id) in ids.enumerated() {
                let offset = CMTime(seconds: 1 + Double(index % 2) * 0.4, preferredTimescale: 600)
                _ = await coordinator.sessions[id]?.player.seek(to: offset, toleranceBefore: .zero, toleranceAfter: .zero)
            }
            coordinator.restartAndPlay(ids)
            try await Task.sleep(for: .milliseconds(500))
            let times = ids.compactMap { id in
                coordinator.sessions[id].map { $0.player.currentTime().seconds - $0.treatment.start }
            }
            precondition(times.count == ids.count && times.allSatisfy { $0 > 0.05 && $0 < 0.8 })
            let spread = times.max()! - times.min()!
            precondition(spread < 1.0 / 30)
            precondition(ids.allSatisfy { coordinator.assignments[$0]?.paused == false && coordinator.assignments[$0]?.pauseUntil == nil })
            print("Restarted playheads on", ids.count, "displays; difference in milliseconds:", spread * 1000)
        }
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
        try await checkPlaylist(restored, id: ids[0], source: url)
    }

    @MainActor static func checkPlaylist(_ coordinator: DisplayCoordinator, id: String, source: URL) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = folder.appending(path: "first.mp4")
        let second = folder.appending(path: "second.mp4")
        try FileManager.default.copyItem(at: source, to: first)
        try FileManager.default.copyItem(at: source, to: second)

        let firstID = UUID(), missingID = UUID(), secondID = UUID()
        var trim = Treatment()
        trim.start = 0.2
        trim.end = 1.1
        trim.speed = 1.5
        let savedTrim = trim
        coordinator.setMuted(false, id: id)
        coordinator.setVolume(0.25, id: id)
        coordinator.videoSource = { entry in
            if entry == firstID { return (first, savedTrim) }
            if entry == secondID { return (second, Treatment()) }
            return (folder.appending(path: "missing.mp4"), Treatment())
        }
        coordinator.play(PlaylistPlan(id: UUID(), name: "Test", videos: [firstID, missingID, secondID]), ids: [id])
        func waitForVideo(_ url: URL) async throws {
            for _ in 0..<150 {
                if coordinator.assignments[id]?.name == url.lastPathComponent && !coordinator.isLoading(id) { return }
                try await Task.sleep(for: .milliseconds(25))
            }
            throw NSError(domain: "Playlist check", code: 1, userInfo: [NSLocalizedDescriptionKey:
                "Expected \(url.lastPathComponent), got \(coordinator.assignments[id]?.name ?? "no video")."])
        }

        try await waitForVideo(first)
        precondition(coordinator.sessions[id]?.treatment == savedTrim)
        try await Task.sleep(for: .milliseconds(750))
        precondition(coordinator.assignments[id]?.name == first.lastPathComponent)
        precondition(coordinator.sessions[id]?.player.rate == 0)

        coordinator.stepPlaylists([id], by: -1)
        try await waitForVideo(second)
        coordinator.stepPlaylists([id], by: 1)
        try await waitForVideo(first)
        guard coordinator.reasons.isEmpty else {
            throw NSError(domain: "Playlist check", code: 2, userInfo: [NSLocalizedDescriptionKey:
                "Automatic playback is paused by \(coordinator.reasons.sorted().joined(separator: ", "))."])
        }
        coordinator.setPaused(false, ids: [id])
        try await waitForVideo(second)
        precondition(coordinator.sessions[id]?.player.isMuted == false && coordinator.sessions[id]?.player.volume == 0.25)

        coordinator.showSystemWallpaper(true, ids: [id])
        try await Task.sleep(for: .milliseconds(2200))
        precondition(coordinator.assignments[id]?.name == second.lastPathComponent)
        coordinator.showSystemWallpaper(false, ids: [id])
        try await waitForVideo(first)
        let session = coordinator.sessions[id]
        coordinator.stopPlaylists([id])
        try await Task.sleep(for: .milliseconds(750))
        precondition(coordinator.playlist(id) == nil && coordinator.sessions[id] === session)
        print("Passed: playlist advances at the trim boundary, skips a missing file, wraps, respects pause and visibility, and keeps looping after Stop Playlist.")
    }

    @MainActor static func waitForSessions(_ coordinator: DisplayCoordinator, _ count: Int) async throws {
        for _ in 0..<100 {
            if coordinator.sessions.count == count { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw CocoaError(.executableRuntimeMismatch)
    }
}
