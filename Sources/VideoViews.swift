import SwiftUI
import SwiftData

extension Media {
    func matches(_ search: String) -> Bool {
        search.isEmpty || (name + " " + tags).localizedCaseInsensitiveContains(search)
    }

    var details: String {
        let length = Duration.seconds(duration).formatted(.time(pattern: duration < 3600 ? .minuteSecond : .hourMinuteSecond))
        return "\(length) · \(width) × \(height)"
    }
}

/// One video in a list. The name is never shortened. It wraps when the window is narrow.
struct VideoRow: View {
    let media: Media
    var position: Int?
    var displays: [String] = []
    @State private var missing = false

    var body: some View {
        HStack(spacing: 12) {
            if let position {
                Text("\(position)").monospacedDigit().foregroundStyle(.secondary).frame(width: 24, alignment: .trailing)
            }
            Thumbnail(media: media).frame(width: 96, height: 48)
            VStack(alignment: .leading, spacing: 4) {
                Text(media.name).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Text(media.details).foregroundStyle(.secondary)
                    ForEach(displays, id: \.self) { Label($0, systemImage: "play.display").foregroundStyle(.tint) }
                    if missing { Label("File not found", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                }.font(.callout)
            }
            Spacer(minLength: 0)
            if media.favorite { Image(systemName: "star.fill").foregroundStyle(.secondary).accessibilityLabel("Favorite") }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        .accessibilityElement(children: .combine)
        .task(id: media.bookmark) {
            let found = (try? media.url()).map { FileManager.default.fileExists(atPath: $0.path) } ?? false
            if missing == found { missing = !found }
        }
    }
}

struct Thumbnail: View {
    let media: Media
    @State private var image: NSImage?
    var body: some View {
        Rectangle().fill(.quaternary).overlay {
            if let image { Image(nsImage: image).resizable().scaledToFill() }
            else { Image(systemName: "film").foregroundStyle(.secondary) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .accessibilityHidden(true)
        .task(id: media.bookmark) {
            let path = MediaFiles.thumbnail(media.id)
            if !FileManager.default.fileExists(atPath: path.path), let url = try? media.url() {
                try? await MediaFiles.makeThumbnail(url, id: media.id)
            }
            image = NSImage(contentsOf: path)
        }
    }
}

/// Details and actions for one selected video.
struct VideoInspector: View {
    @Bindable var media: Media
    let playlists: [Playlist]
    let targetName: String
    let play: () -> Void
    let edit: () -> Void
    let showInFinder: () -> Void
    let relink: () -> Void

    var body: some View {
        Form {
            Section {
                Thumbnail(media: media).aspectRatio(CGFloat(max(1, media.width)) / CGFloat(max(1, media.height)), contentMode: .fit)
                TextField("Name", text: $media.name, axis: .vertical).labelsHidden().lineLimit(1...6)
                Button("Play on \(targetName)", systemImage: "play.fill", action: play)
                Button("Edit Wallpaper…", systemImage: "slider.horizontal.3", action: edit)
            }
            Section("Playlists") {
                if playlists.isEmpty { Text("No playlists yet").foregroundStyle(.secondary) }
                ForEach(playlists) { playlist in
                    Toggle(playlist.name, isOn: Binding {
                        playlist.videos.contains(media.id)
                    } set: { member in
                        if member { playlist.add([media.id]) } else { playlist.videos.removeAll { $0 == media.id } }
                    }).toggleStyle(.checkbox)
                }
            }
            Section("Details") {
                Toggle("Favorite", isOn: $media.favorite)
                TextField("Tags", text: $media.tags, axis: .vertical)
                LabeledContent("Length", value: Duration.seconds(media.duration).formatted(.time(pattern: .minuteSecond)))
                LabeledContent("Size", value: "\(media.width) × \(media.height)")
                LabeledContent("Format", value: "\(media.codec) · \(media.fps.formatted(.number.precision(.fractionLength(0...2)))) fps")
                LabeledContent("File", value: media.managed ? "Copy in Motion" : "Original location")
                Button("Show in Finder", action: showInFinder)
                if !media.managed { Button("Relink File…", action: relink) }
            }
        }.formStyle(.grouped)
    }
}
