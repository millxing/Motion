import AppKit
import AVFoundation

@MainActor
final class Playback {
    let player = AVQueuePlayer()
    let looper: AVPlayerLooper

    private(set) var treatment: Treatment
    let naturalSize: CGSize
    let formatLabel: String

    init(url: URL, treatment: Treatment = Treatment()) async throws {
        self.treatment = treatment
        let asset = AVURLAsset(url: url)
        guard try await asset.load(.isPlayable),
              let track = try await asset.loadTracks(withMediaType: .video).first,
              try await asset.load(.duration).seconds > 0 else {
            throw CocoaError(.fileReadCorruptFile)
        }
        player.isMuted = true
        let format = try await track.load(.formatDescriptions).first
        let code = format.map { CMFormatDescriptionGetMediaSubType($0) } ?? 0
        let codec = String(bytes: [24,16,8,0].map { UInt8(truncatingIfNeeded: code >> $0) }, encoding: .ascii) ?? "Unknown"
        let fps = try await track.load(.nominalFrameRate)
        formatLabel = String(format: "%@ · %.2f fps", codec, fps)
        let oriented = try await track.load(.naturalSize).applying(track.load(.preferredTransform))
        naturalSize = CGSize(width: abs(oriented.width), height: abs(oriented.height))
        let range = try await treatment.range(duration: asset.load(.duration).seconds)
        let item = AVPlayerItem(asset: asset)
        if treatment.usesFilters {
            item.videoComposition = try await AVVideoComposition.videoComposition(with: asset, applyingCIFiltersWithHandler: { request in
                request.finish(with: treatment.filtered(request.sourceImage), context: nil)
            })
        }
        looper = AVPlayerLooper(player: player, templateItem: item, timeRange: range)
    }

    func centerFrame(scale: String) {
        treatment.scale = scale
        treatment.zoom = 1
        treatment.horizontal = 0
        treatment.vertical = 0
    }

    func stop() {
        player.pause()
        looper.disableLooping()
        player.removeAllItems()
    }
}

final class DesktopWindow: NSWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

@MainActor
final class VideoCanvas: NSView {
    let video: AVPlayerLayer
    let session: Playback
    var targetPixels: CGSize? { didSet { needsLayout = true } }

    init(_ session: Playback) {
        self.session = session
        video = AVPlayerLayer(player: session.player)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.masksToBounds = true
        layer?.addSublayer(video)
        video.videoGravity = .resize
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        let t = session.treatment
        let size = session.naturalSize
        guard size.width > 0, size.height > 0 else { return }
        let sx = bounds.width / size.width
        let sy = bounds.height / size.height
        let original = targetPixels.map { bounds.width / max(1, $0.width) } ?? (1 / (window?.backingScaleFactor ?? 1))
        let factor = t.scale == "Original" ? original : t.scale == "Fit" ? min(sx, sy) : max(sx, sy)
        let width = (t.scale == "Stretch" ? bounds.width : size.width * factor) * t.zoom
        let height = (t.scale == "Stretch" ? bounds.height : size.height * factor) * t.zoom
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        video.frame = CGRect(x: (bounds.width - width)/2 + t.horizontal * abs(bounds.width - width)/2,
                             y: (bounds.height - height)/2 + t.vertical * abs(bounds.height - height)/2,
                             width: width, height: height)
        CATransaction.commit()
    }
}

@MainActor
final class Presentation {
    let window: NSWindow
    let layer: AVPlayerLayer

    init(screen: NSScreen, playback: Playback, testWindow: Bool) {
        if testWindow {
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 405),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
            window.title = "Motion Playback Test"
            window.center()
        } else {
            window = DesktopWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.level = .init(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
            window.ignoresMouseEvents = true
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            window.hasShadow = false
            window.setFrame(screen.frame, display: false)
        }
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        let view = VideoCanvas(playback)
        layer = view.video
        window.contentView = view
        window.orderFrontRegardless()
    }

    func close() {
        layer.player = nil
        window.close()
    }
}
