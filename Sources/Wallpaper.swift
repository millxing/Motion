import AppKit
import AVFoundation

@MainActor
final class Playback {
    let player = AVQueuePlayer()
    let looper: AVPlayerLooper

    private(set) var treatment: Treatment
    let naturalSize: CGSize
    let formatLabel: String
    private let range: CMTimeRange
    private var endObserver: Any?
    private var volumeFade: Task<Void, Never>?

    /// Seconds that one pass through the trimmed video takes at its saved speed.
    var playSeconds: Double { range.duration.seconds / treatment.speed }
    /// Seconds of playback left in the current pass.
    var secondsToEnd: Double { (range.end - player.currentTime()).seconds / treatment.speed }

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
        range = try await treatment.range(duration: asset.load(.duration).seconds)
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

    /// Calls the handler in each pass, `lead` seconds before the trimmed video ends. Nil removes it.
    func onNearEnd(lead: Double, _ handler: (@MainActor () -> Void)?) {
        if let endObserver { player.removeTimeObserver(endObserver) }
        endObserver = nil
        guard let handler else { return }
        let earliest = range.start + CMTime(seconds: 0.01, preferredTimescale: 60000)
        let time = max(earliest, range.end - CMTime(seconds: lead * treatment.speed, preferredTimescale: 60000))
        endObserver = player.addBoundaryTimeObserver(forTimes: [NSValue(time: time)], queue: .main) {
            MainActor.assumeIsolated { handler() }
        }
    }

    func setVolume(_ volume: Float, over seconds: Double = 0) {
        volumeFade?.cancel()
        guard seconds > 0, !player.isMuted else { player.volume = volume; return }
        let start = player.volume
        let steps = max(1, Int(seconds * 30))
        volumeFade = Task { [player] in
            for step in 1...steps {
                do { try await Task.sleep(for: .seconds(seconds / Double(steps))) } catch { return }
                player.volume = start + (volume - start) * Float(step) / Float(steps)
            }
        }
    }

    func stop() {
        onNearEnd(lead: 0, nil)
        volumeFade?.cancel()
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

    /// A hidden presentation stays off screen until `show()`, so its first frame can load.
    init(screen: NSScreen, playback: Playback, testWindow: Bool, hidden: Bool = false) {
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
        if !hidden { show() }
    }

    func show() { window.orderFrontRegardless() }

    /// Waits for the first frame. Gives up after two seconds so a slow file cannot block playback.
    func waitForFirstFrame() async throws {
        for _ in 0..<100 {
            if layer.isReadyForDisplay { return }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    /// Fades the video to or from the black window behind it.
    func fade(to opacity: Float, seconds: Double) {
        let start = layer.presentation()?.opacity ?? layer.opacity
        setOpacity(opacity)
        guard seconds > 0 else { layer.removeAnimation(forKey: "fade"); return }
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = start
        animation.toValue = opacity
        animation.duration = seconds
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(animation, forKey: "fade")
    }

    func setOpacity(_ opacity: Float) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.opacity = opacity
        CATransaction.commit()
    }

    func close() {
        layer.player = nil
        window.close()
    }
}
