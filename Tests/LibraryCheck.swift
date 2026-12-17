import SwiftData
import AVFoundation
import CryptoKit
import AppKit

@main
struct LibraryCheck {
    @MainActor static func main() async throws {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "fixture.mp4")
        try FileManager.default.copyItem(at: URL(fileURLWithPath: CommandLine.arguments[1]), to: url)
        let digest = try SHA256.hash(data: Data(contentsOf: url))
        let schema = Schema(versionedSchema: LibrarySchema.self)
        let config = ModelConfiguration(schema: schema, url: directory.appending(path: "test.store"), cloudKitDatabase: .none)
        let first = try ModelContainer(for: schema, configurations: [config])
        let reference = try await MediaFiles.importVideo(url, managed: false, context: first.mainContext)
        let copy = try await MediaFiles.importVideo(url, managed: true, context: first.mainContext)
        let managedURL = try copy.url()
        defer { try? FileManager.default.removeItem(at: managedURL); try? FileManager.default.removeItem(at: MediaFiles.thumbnail(reference.id)) }
        precondition(managedURL != url && reference.width == 640 && reference.height == 360 && reference.codec == "avc1")
        try await MediaFiles.makeThumbnail(url, id: reference.id)
        precondition(NSImage(contentsOf: MediaFiles.thumbnail(reference.id)) != nil)
        var preset = Treatment()
        preset.start = 0.3
        preset.end = 1.2
        preset.dim = 0.3
        preset.saturation = 0.7
        reference.preset = try JSONEncoder().encode(preset)
        try first.mainContext.save()
        let second = try ModelContainer(for: schema, configurations: [config])
        let rows = try second.mainContext.fetch(FetchDescriptor<Media>())
        precondition(rows.count == 2 && rows.contains { $0.id == reference.id && $0.treatment == preset })
        let valid = try preset.range(duration: 2)
        precondition(abs(valid.duration.seconds - 0.9) < 0.001)
        var invalid = preset
        invalid.end = 0.2
        precondition((try? invalid.range(duration: 2)) == nil)
        let filtered = try await Playback(url: managedURL, treatment: preset)
        defer { filtered.stop() }
        let layer = AVPlayerLayer(player: filtered.player)
        filtered.player.play()
        for _ in 0..<100 {
            if layer.isReadyForDisplay && filtered.looper.loopCount >= 2 { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        precondition(layer.isReadyForDisplay && filtered.looper.loopCount >= 2)
        reference.collection = "Evening"
        copy.collection = "Evening"
        let existing = Playlist(name: "Evening")
        first.mainContext.insert(existing)
        try Playlist.migrateCollections(first.mainContext, shuffle: true)
        try Playlist.migrateCollections(first.mainContext, shuffle: true)
        let third = try ModelContainer(for: schema, configurations: [config])
        let saved = try third.mainContext.fetch(FetchDescriptor<Playlist>(sortBy: [SortDescriptor(\.name)]))
        precondition(saved.map(\.name) == ["Evening", "Evening 2"] && saved[0].videos.isEmpty)
        precondition(Set(saved[1].videos) == [reference.id, copy.id] && saved[1].shuffle)
        let migrated = try third.mainContext.fetch(FetchDescriptor<Media>())
        precondition(migrated.count == 2 && migrated.allSatisfy { $0.collection.isEmpty })
        saved[1].add([copy.id, reference.id])
        precondition(saved[1].videos.count == 2)
        first.mainContext.delete(reference)
        first.mainContext.delete(copy)
        try first.mainContext.save()
        let finalDigest = try SHA256.hash(data: Data(contentsOf: url))
        precondition(finalDigest == digest)
        print("Passed: metadata, managed copy, reference, JPEG cache, store reopen, saved treatment, rejected trim, filtered trimmed playback and original digest, collections changed to playlists once.")
    }
}
