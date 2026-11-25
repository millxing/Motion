import AppKit
import AVFoundation

struct CheckFailure: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

@main
struct PlaybackCheck {
    @MainActor
    static func main() async throws {
        let url = URL(fileURLWithPath: CommandLine.arguments[1])
        let session = try await Playback(url: url)
        defer { session.stop() }
        guard session.player.isMuted else { throw CheckFailure("A new clip must start muted") }

        let layer = AVPlayerLayer(player: session.player)
        session.player.play()
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(15))
        while clock.now < deadline && (session.looper.loopCount < 2 || !layer.isReadyForDisplay) {
            try await Task.sleep(for: .milliseconds(100))
        }
        guard session.looper.loopCount >= 2, layer.isReadyForDisplay else {
            throw CheckFailure("The video did not render and repeat twice")
        }
        session.player.pause()
        let position = session.player.currentTime().seconds
        try await Task.sleep(for: .milliseconds(300))
        guard abs(session.player.currentTime().seconds - position) < 0.04 else {
            throw CheckFailure("The playhead moved while paused")
        }
        session.player.play()
        try await Task.sleep(for: .milliseconds(300))
        guard abs(session.player.currentTime().seconds - position) > 0.04 else {
            throw CheckFailure("The playhead did not resume")
        }

        let missing = url.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
        do {
            _ = try await Playback(url: missing)
        } catch {
            print("Passed: ready for display, two loops, default mute, pause, resume and missing-file handling.")
            return
        }
        throw CheckFailure("Accepted a missing file")
    }
}
