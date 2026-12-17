import AppKit
import AVFoundation

/// Checks the playlist order, the timed change, the fade, live edits and the relaunch.
@main
struct PlaylistCheck {
    @MainActor static func main() async throws {
        checkOrder()
        try await checkPlayback(URL(fileURLWithPath: CommandLine.arguments[1]))
    }

    static func checkOrder() {
        let ids = (0..<5).map { _ in UUID() }
        var plan = PlaylistPlan(id: UUID(), name: "Order", videos: ids)
        func step(_ list: inout RunningPlaylist, _ direction: Int, from current: UUID?) -> UUID {
            let (order, positions) = list.candidates(direction: direction, current: current)
            list.moved(to: order[positions[0]], position: positions[0], order: order, from: list.plan)
            return order[positions[0]]
        }
        var list = RunningPlaylist(plan)
        var current: UUID?
        for expected in ids + [ids[0]] { current = step(&list, 1, from: current); precondition(current == expected) }
        current = step(&list, -1, from: current)
        precondition(current == ids[4])

        list = RunningPlaylist(plan, startingAt: ids[2])
        current = step(&list, 1, from: nil)
        precondition(current == ids[2])
        // Remove the current video: the list continues with its neighbors.
        plan.videos = [ids[0], ids[1], ids[3], ids[4]]
        var forward = list
        forward.update(plan)
        var backward = forward
        precondition(step(&forward, 1, from: current) == ids[3] && step(&backward, -1, from: current) == ids[1])
        // Reorder around the current video.
        plan.videos = [ids[2], ids[4], ids[0]]
        list.update(plan)
        precondition(step(&list, 1, from: current) == ids[4])

        plan.videos = ids
        plan.shuffle = true
        for _ in 0..<200 {
            var list = RunningPlaylist(plan, startingAt: ids[3])
            var current = step(&list, 1, from: nil)
            precondition(current == ids[3])
            for _ in 0..<3 {
                var seen: Set = [current]
                while seen.count < 5 {
                    let next = step(&list, 1, from: current)
                    precondition(seen.insert(next).inserted)
                    current = next
                }
                let next = step(&list, 1, from: current)
                precondition(next != current)
                current = next
            }
            // Each video plays once between edits, also when a video is added.
            list = RunningPlaylist(plan)
            current = step(&list, 1, from: nil)
            var seen: Set = [current]
            let added = UUID()
            var edited = plan
            edited.videos.append(added)
            list.update(edited)
            while seen.count < 6 { current = step(&list, 1, from: current); precondition(seen.insert(current).inserted) }
        }
        let one = PlaylistPlan(id: UUID(), name: "One", videos: [ids[0]])
        var single = RunningPlaylist(one)
        precondition(step(&single, 1, from: nil) == ids[0] && single.candidates(direction: 1, current: ids[0]).positions.isEmpty)
        print("Passed: order, wrap, start position, shuffle without repeats, edits and a one-video playlist.")
    }

    @MainActor static func checkPlayback(_ source: URL) async throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let suite = "motion.test." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let ids = (0..<3).map { _ in UUID() }
        var plan = PlaylistPlan(id: UUID(), name: "Timed", videos: ids, interval: 3, fade: 0.6)
        let coordinator = DisplayCoordinator(defaults: defaults)
        coordinator.videoSource = { _ in (source, Treatment()) }
        coordinator.start()
        let id = coordinator.screens[0].id
        guard coordinator.reasons.isEmpty else { throw CocoaError(.executableRuntimeMismatch) }
        let clock = ContinuousClock()

        func opacity() -> Float {
            let canvas = app.windows.last { $0 is DesktopWindow && $0.isVisible }?.contentView as? VideoCanvas
            return canvas?.video.presentation()?.opacity ?? canvas?.video.opacity ?? -1
        }
        /// Returns when the video appears, and the lowest opacity on the way.
        func wait(for video: UUID, limit: Double = 6) async throws -> Float {
            let end = clock.now + .seconds(limit)
            var lowest: Float = 1
            while clock.now < end {
                lowest = min(lowest, opacity())
                if coordinator.assignments[id]?.videoID == video { return lowest }
                try await Task.sleep(for: .milliseconds(15))
            }
            throw NSError(domain: "Playlist check", code: 1, userInfo: [NSLocalizedDescriptionKey: "The next video did not start."])
        }

        coordinator.play(plan, ids: [id])
        _ = try await wait(for: ids[0])
        var start = clock.now
        var lowest = try await wait(for: ids[1])
        var seconds = (clock.now - start) / .seconds(1)
        print("Interval of 3 s changed after", seconds, "s; lowest opacity", lowest)
        precondition(abs(seconds - 3) < 0.5 && lowest < 0.1)
        precondition(app.windows.filter { $0 is DesktopWindow && $0.isVisible }.count == 1)
        try await Task.sleep(for: .milliseconds(900))
        precondition(opacity() > 0.99)

        // A pause stops the countdown. The video stays visible.
        coordinator.setPaused(true, ids: [id])
        try await Task.sleep(for: .milliseconds(3500))
        precondition(coordinator.assignments[id]?.videoID == ids[1] && opacity() > 0.99)
        start = clock.now
        coordinator.setPaused(false, ids: [id])
        _ = try await wait(for: ids[2])
        seconds = (clock.now - start) / .seconds(1)
        print("After a pause, the rest of the interval took", seconds, "s")
        precondition(seconds > 1.4 && seconds < 2.7)

        // A pause in the middle of the fade out brings the video back.
        while opacity() < 0.99 { try await Task.sleep(for: .milliseconds(10)) }
        while opacity() > 0.6 { try await Task.sleep(for: .milliseconds(5)) }
        precondition(coordinator.assignments[id]?.videoID == ids[2])
        coordinator.setPaused(true, ids: [id])
        try await Task.sleep(for: .milliseconds(600))
        precondition(opacity() > 0.99 && coordinator.assignments[id]?.videoID == ids[2] && !coordinator.isLoading(id))
        coordinator.setPaused(false, ids: [id])
        _ = try await wait(for: ids[0], limit: 2)

        // Play each two-second video once, and fade before its end.
        plan.interval = nil
        coordinator.updatePlaylist(plan)
        coordinator.stepPlaylists([id], by: 1)
        _ = try await wait(for: ids[1])
        start = clock.now
        lowest = try await wait(for: ids[2])
        seconds = (clock.now - start) / .seconds(1)
        print("A 2 s video that plays once changed after", seconds, "s; lowest opacity", lowest)
        precondition(abs(seconds - 2) < 0.4 && lowest < 0.1)

        // Without a fade, the old video stays until the new one is ready.
        plan.fade = 0
        plan.interval = 60
        coordinator.updatePlaylist(plan)
        while opacity() < 0.99 { try await Task.sleep(for: .milliseconds(10)) }
        coordinator.stepPlaylists([id], by: 1)
        lowest = try await wait(for: ids[0])
        precondition(lowest > 0.99)

        // An edit removes the current video. It stays until the next change.
        plan.videos = [ids[1], ids[2]]
        coordinator.updatePlaylist(plan)
        precondition(coordinator.assignments[id]?.videoID == ids[0])
        coordinator.stepPlaylists([id], by: 1)
        _ = try await wait(for: ids[1])
        coordinator.stop()

        // A relaunch continues the same playlist at the same video.
        plan.interval = 2
        let restored = DisplayCoordinator(defaults: defaults)
        restored.videoSource = { _ in (source, Treatment()) }
        restored.resumePlaylists { $0 == plan.id ? plan : nil }
        restored.start()
        defer { restored.stop() }
        precondition(restored.playlist(id) == plan && restored.assignments[id]?.videoID == ids[1])
        try await Task.sleep(for: .milliseconds(3200))
        precondition(restored.assignments[id]?.videoID == ids[2])
        restored.updatePlaylist(PlaylistPlan(id: plan.id, name: "Timed", videos: []))
        precondition(restored.playlist(id) == nil && restored.assignments[id]?.playlistID == nil && restored.sessions[id] != nil)
        print("Passed: timed change, pause, fade, play once, cut, live edits, relaunch and an emptied playlist.")
    }
}
