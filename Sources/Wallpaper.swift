import AppKit
import AVFoundation

@MainActor
final class Playback {
    let player = AVQueuePlayer()
    let looper: AVPlayerLooper

    init(url: URL) async throws {
        let asset = AVURLAsset(url: url)
        guard try await asset.load(.isPlayable),
              try await !asset.loadTracks(withMediaType: .video).isEmpty,
              try await asset.load(.duration).seconds > 0 else {
            throw CocoaError(.fileReadCorruptFile)
        }
        player.isMuted = true
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(asset: asset))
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
final class Presentation {
    let window: NSWindow
    let layer: AVPlayerLayer

    init(screen: NSScreen, playback: Playback, testWindow: Bool) {
        if testWindow {
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 405),
                              styleMask: [.titled, .resizable, .closable], backing: .buffered, defer: false)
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
        let view = NSView()
        layer = AVPlayerLayer(player: playback.player)
        layer.videoGravity = .resizeAspectFill
        view.layer = layer
        view.wantsLayer = true
        window.contentView = view
        window.orderFrontRegardless()
    }

    func close() {
        layer.player = nil
        window.close()
    }
}
