import AppKit
import AVFoundation

@main
struct Soak {
    @MainActor static func main() async throws {
        let url = URL(fileURLWithPath: CommandLine.arguments[1])
        let iterations = Int(CommandLine.arguments[2]) ?? 60
        guard iterations > 0 else { throw CocoaError(.validationMissingMandatoryProperty) }
        for i in 1...iterations {
            var treatment = Treatment()
            if i.isMultiple(of: 2) { treatment.saturation = 0.8 }
            let session = try await Playback(url: url, treatment: treatment)
            let layer = AVPlayerLayer(player: session.player)
            session.player.play()
            for _ in 0..<50 {
                if layer.isReadyForDisplay { break }
                try await Task.sleep(for: .milliseconds(50))
            }
            precondition(layer.isReadyForDisplay)
            session.player.pause()
            session.player.play()
            try await Task.sleep(for: .milliseconds(300))
            session.stop()
            layer.player = nil
            if i.isMultiple(of: 10) {
                var info = mach_task_basic_info()
                var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info)/MemoryLayout<integer_t>.size)
                let status = withUnsafeMutablePointer(to: &info) {
                    $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                        task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
                    }
                }
                if status == KERN_SUCCESS { print(i, "cycles,", info.resident_size/1048576, "MiB resident") }
            }
        }
    }
}
