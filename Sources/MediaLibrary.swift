import SwiftData
import AVFoundation
import AppKit
import ImageIO
import UniformTypeIdentifiers

@Model final class Media {
    @Attribute(.unique) var id: UUID
    var name: String
    var bookmark: Data
    var managed: Bool
    var favorite = false
    var tags = ""
    var collection = ""
    var duration: Double
    var width: Int
    var height: Int
    var fps: Double
    var codec: String
    var preset: Data?

    init(id: UUID, name: String, bookmark: Data, managed: Bool, duration: Double, width: Int, height: Int, fps: Double, codec: String) {
        self.id = id
        self.name = name
        self.bookmark = bookmark
        self.managed = managed
        self.duration = duration
        self.width = width
        self.height = height
        self.fps = fps
        self.codec = codec
    }

    func url() throws -> URL {
        var stale = false
        let url = try URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting], relativeTo: nil, bookmarkDataIsStale: &stale)
        if stale { bookmark = try url.bookmarkData() }
        return url
    }

    var treatment: Treatment { preset.flatMap { try? JSONDecoder().decode(Treatment.self, from: $0) } ?? Treatment() }
}

enum LibrarySchema: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] { [Media.self] }
}

enum MediaFiles {
    static var folder: URL { URL.applicationSupportDirectory.appending(path: "Motion/Media") }
    static var cache: URL { URL.cachesDirectory.appending(path: "Motion/Thumbnails") }
    static func thumbnail(_ id: UUID) -> URL { cache.appending(path: id.uuidString + ".jpg") }

    static func makeThumbnail(_ url: URL, id: UUID) async throws {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 360, height: 240)
        let image = try await generator.image(at: .zero).image
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        let bytes = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(bytes, UTType.jpeg.identifier as CFString, 1, nil) else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
        try (bytes as Data).write(to: thumbnail(id), options: .atomic)
    }

    @MainActor static func importVideo(_ source: URL, managed: Bool, context: ModelContext) async throws -> Media {
        let id = UUID()
        let asset = AVURLAsset(url: source)
        guard try await asset.load(.isPlayable), let track = try await asset.loadTracks(withMediaType: .video).first else { throw CocoaError(.fileReadCorruptFile) }
        let duration = try await asset.load(.duration).seconds
        _ = try Treatment().range(duration: duration)
        let size = try await track.load(.naturalSize).applying(track.load(.preferredTransform))
        let fps = try await track.load(.nominalFrameRate)
        let format = try await track.load(.formatDescriptions).first
        let code = format.map { CMFormatDescriptionGetMediaSubType($0) } ?? 0
        let codec = String(bytes: [24,16,8,0].map { UInt8(truncatingIfNeeded: code >> $0) }, encoding: .ascii) ?? "Unknown"
        var url = source
        if managed {
            url = folder.appending(path: id.uuidString).appendingPathExtension(source.pathExtension)
            let target = url
            try await Task.detached(priority: .utility) {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try FileManager.default.copyItem(at: source, to: target)
            }.value
        }
        do {
            let media = try Media(id: id, name: source.deletingPathExtension().lastPathComponent, bookmark: url.bookmarkData(), managed: managed, duration: duration, width: Int(abs(size.width)), height: Int(abs(size.height)), fps: Double(fps), codec: codec)
            context.insert(media)
            do { try context.save() } catch { context.delete(media); throw error }
            return media
        } catch {
            if managed { try? FileManager.default.removeItem(at: url) }
            throw error
        }
    }
}
