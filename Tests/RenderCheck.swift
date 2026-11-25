import AppKit
import AVFoundation
import CoreImage

@main
struct RenderCheck {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        let url = URL(fileURLWithPath: CommandLine.arguments[1])
        var treatment = Treatment()
        treatment.dim = 0.5
        treatment.scale = "Fit"
        let playback = try await Playback(url: url, treatment: treatment)
        defer { playback.stop() }

        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        let time = CMTime(value: 9, timescale: 30)
        generator.requestedTimeToleranceAfter = .zero
        generator.requestedTimeToleranceBefore = .zero
        let original = try await generator.image(at: time).image
        guard let composition = playback.player.currentItem?.videoComposition else { throw CocoaError(.featureUnsupported) }
        generator.videoComposition = composition
        let edited = try await generator.image(at: time).image
        let context = CIContext()
        func mean(_ frame: CGImage) -> Int {
            let source = CIImage(cgImage: frame)
            let avg = source.applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: source.extent)])
            var bytes = [UInt8](repeating: 0, count: 4)
            context.render(avg, toBitmap: &bytes, rowBytes: 4, bounds: CGRect(x: 0,y: 0,width: 1,height: 1), format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
            return bytes.prefix(3).reduce(0) { $0 + Int($1) }
        }
        let before = mean(original), after = mean(edited)
        precondition(after > 0 && after < before)
        let preview = VideoCanvas(playback)
        let desktop = VideoCanvas(playback)
        preview.frame = CGRect(x: 0, y: 0, width: 430, height: 180)
        desktop.frame = CGRect(x: 0, y: 0, width: 3440, height: 1440)
        preview.targetPixels = desktop.frame.size
        preview.layout()
        desktop.layout()
        let scaled = preview.video.frame.applying(CGAffineTransform(scaleX: 8, y: 8))
        precondition(scaled == desktop.video.frame)
        precondition(desktop.video.frame == CGRect(x: 440, y: 0, width: 2560, height: 1440))
        desktop.frame.size = CGSize(width: 1280, height: 1024)
        desktop.layout()
        precondition(desktop.video.frame == CGRect(x: 0, y: 152, width: 1280, height: 720))
        print("Passed: decoded SDR frame dimmed from", before, "to", after, "aggregate RGB. Preview framing matches 3440 × 1440 output.")
    }
}
