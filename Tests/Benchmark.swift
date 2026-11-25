import AppKit
import AVFoundation
import Darwin

@main
struct Benchmark {
    @MainActor static func main() async throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let url = URL(fileURLWithPath: CommandLine.arguments[1])
        let clock = ContinuousClock()
        let start = clock.now
        var treatment = Treatment()
        if CommandLine.arguments.contains("--effects") { treatment.saturation = 0.65; treatment.blur = 3 }
        let screens = CommandLine.arguments.contains("--both") ? NSScreen.screens : Array(NSScreen.screens.prefix(1))
        var sessions: [Playback] = []
        var windows: [Presentation] = []
        defer { windows.forEach { $0.close() }; sessions.forEach { $0.stop() } }
        for screen in screens {
            let session = try await Playback(url: url, treatment: treatment)
            windows.append(Presentation(screen: screen, playback: session, testWindow: false))
            sessions.append(session)
            session.player.play()
        }
        while !windows.allSatisfy({ $0.layer.isReadyForDisplay }) {
            guard start.duration(to: clock.now) < .seconds(20) else { throw CocoaError(.executableRuntimeMismatch) }
            try await Task.sleep(for: .milliseconds(10))
        }
        let ready = start.duration(to: clock.now).components
        let latency = Double(ready.seconds) + Double(ready.attoseconds) / 1e18
        func cpu() -> Double {
            var usage = rusage()
            getrusage(RUSAGE_SELF, &usage)
            return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec)/1e6
        }
        for state in ["playing","paused"] {
            if state == "paused" { sessions.forEach { $0.player.pause() } }
            try await Task.sleep(for: .milliseconds(400))
            let initial = cpu()
            let a = ProcessInfo.processInfo.systemUptime
            try await Task.sleep(for: .seconds(3))
            let percent = 100 * (cpu() - initial) / (ProcessInfo.processInfo.systemUptime - a)
            var usage = rusage()
            getrusage(RUSAGE_SELF, &usage)
            print([url.lastPathComponent, String(screens.count), treatment.usesFilters ? "on" : "off", state,
                   String(format: "%.2f", percent), String(format: "%.1f", Double(usage.ru_maxrss)/1048576),
                   String(format: "%.0f", latency*1000), String(sessions.map { $0.looper.loopCount }.reduce(0,+))].joined(separator: ","))
        }
    }
}
