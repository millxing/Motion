import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct LibraryView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Media.name) private var library: [Media]
    let coordinator: DisplayCoordinator
    @State private var section: String? = "All Videos"
    @State private var search = ""
    @State private var selection: Set<UUID> = []
    @State private var editor: Media?
    @State private var error = ""
    @State private var busy = false
    @State private var confirmRemove = false
    @State private var sortByDuration = false
    @AppStorage("managedImports") private var managed = false

    private var filtered: [Media] {
        let items = library.filter {
            (section == "All Videos" || (section == "Favorites" && $0.favorite) || section == "collection/" + $0.collection) &&
            (search.isEmpty || ($0.name + " " + $0.tags).localizedCaseInsensitiveContains(search))
        }
        return sortByDuration ? items.sorted { $0.duration < $1.duration } : items
    }
    private var selected: [Media] { library.filter { selection.contains($0.id) } }

    var body: some View {
        NavigationSplitView {
            List(selection: $section) {
                Label("All Videos", systemImage: "film.stack").tag("All Videos")
                Label("Favorites", systemImage: "star").tag("Favorites")
                Section("Collections") {
                    ForEach(Set(library.map(\.collection).filter { !$0.isEmpty }).sorted(), id: \.self) { name in
                        Text(name).tag("collection/" + name)
                    }
                }
            }.navigationSplitViewColumnWidth(min: 135, ideal: 160)
        } detail: {
            HStack(spacing: 0) {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 148, maximum: 240))], alignment: .leading) {
                        ForEach(filtered) { media in
                            Button {
                                if NSEvent.modifierFlags.contains(.command) {
                                    if selection.remove(media.id) == nil { selection.insert(media.id) }
                                } else { selection = [media.id] }
                            } label: {
                                VStack(alignment: .leading) {
                                    Thumbnail(media: media)
                                    Text(media.name).lineLimit(1)
                                }.padding(6).frame(maxWidth: .infinity, alignment: .leading)
                                    .background(selection.contains(media.id) ? Color.accentColor.opacity(0.25) : Color.clear,
                                                in: RoundedRectangle(cornerRadius: 6))
                            }.buttonStyle(.plain).accessibilityLabel(media.name)
                        }
                    }.padding()
                }.overlay {
                    if filtered.isEmpty {
                        ContentUnavailableView(library.isEmpty ? "Import a Video" : "No Matching Videos", systemImage: "film",
                                               description: Text(library.isEmpty ? "Drop a video here or choose Import." : "Change the search or collection."))
                    }
                }
                if selected.count == 1, let media = selected.first {
                    Divider()
                    inspector(media).frame(width: 210)
                }
            }
        }
        .navigationTitle("Library")
        .searchable(text: $search, prompt: "Search names or tags")
        .toolbar {
            Button("Import", systemImage: "plus", action: pickFiles)
            Menu("Sort", systemImage: "arrow.up.arrow.down") {
                Picker("Sort", selection: $sortByDuration) {
                    Text("Name").tag(false)
                    Text("Duration").tag(true)
                }
            }
            Menu("Play Playlist") {
                ForEach(Array(coordinator.screens.enumerated()), id: \.element.id) { index, entry in
                    Button("Display \(index + 1) · \(entry.screen.localizedName)") { playPlaylist([entry.id]) }
                }
                Button("All Displays") { playPlaylist(coordinator.screens.map(\.id)) }
            }
            .disabled(filtered.count < 2 || coordinator.screens.isEmpty)
            .help("Play the videos shown in order. A playlist needs at least two videos.")
            Button("Remove", systemImage: "minus") { confirmRemove = true }.disabled(selected.isEmpty)
            if busy { ProgressView().controlSize(.small) }
        }
        .onChange(of: section) { selection.removeAll() }
        .dropDestination(for: URL.self) { urls, _ in add(urls); return true }
        .sheet(item: $editor) { media in
            Editor(media: media) { treatment, displayID in
                media.preset = try JSONEncoder().encode(treatment)
                try context.save()
                let url = try media.url()
                for (id, assignment) in coordinator.assignments where id == displayID && sameSource(assignment, url) {
                    coordinator.load(url, id: id, treatment: treatment, keepingPlaylist: true)
                }
            }
        }
        .alert("Remove selected videos?", isPresented: $confirmRemove) {
            Button("Cancel", role: .cancel) {}
            Button("Remove", role: .destructive, action: remove)
        } message: { Text("Motion removes library entries and their managed copies. Original videos stay in place.") }
        .alert("Library", isPresented: Binding(get: { !error.isEmpty }, set: { if !$0 { error = "" } })) {
            Button("OK") { error = "" }
        } message: { Text(error) }
        .frame(minWidth: 640, minHeight: 360)
    }

    private func sameSource(_ assignment: Assignment, _ url: URL) -> Bool {
        var stale = false
        return (try? URL(resolvingBookmarkData: assignment.bookmark, options: .withoutUI, relativeTo: nil, bookmarkDataIsStale: &stale))?.standardizedFileURL == url.standardizedFileURL
    }

    private func inspector(_ media: Media) -> some View {
        @Bindable var media = media
        return Form {
            TextField("Name", text: $media.name)
            Toggle("Favorite", isOn: $media.favorite)
            TextField("Tags", text: $media.tags)
            TextField("Collection", text: $media.collection)
            Text("\(media.width) × \(media.height) · \(media.codec)")
            Text("\(media.fps, specifier: "%.2f") fps · \(media.duration, specifier: "%.1f") s")
            Text(media.managed ? "Managed copy" : "Referenced file")
            Menu("Set Wallpaper") {
                ForEach(Array(coordinator.screens.enumerated()), id: \.element.id) { index, entry in
                    Button("Display \(index + 1) · \(entry.screen.localizedName)") { assign(media, [entry.id]) }
                }
                Button("All Displays") { assign(media, coordinator.screens.map(\.id)) }
            }
            Button("Edit Wallpaper…") { editor = media }
            Button("Show in Finder") {
                do { NSWorkspace.shared.activateFileViewerSelecting([try media.url()]) } catch { self.error = error.localizedDescription }
            }
            if !media.managed { Button("Relink File…") { relink(media) } }
        }.formStyle(.grouped)
    }

    private func assign(_ media: Media, _ ids: [String]) {
        do { let url = try media.url(); for id in ids { coordinator.load(url, id: id, treatment: media.treatment) } }
        catch { self.error = "Choose Relink File to locate this video." }
    }

    private func playPlaylist(_ ids: [String]) {
        let sectionName = section ?? "All Videos"
        let name = sectionName.hasPrefix("collection/") ? String(sectionName.dropFirst("collection/".count)) : sectionName
        let playlistName = search.isEmpty ? name : "\(name) · \(search)"
        coordinator.playPlaylist(filtered.map(\.id), name: playlistName, ids: ids) { [context] id in
            var request = FetchDescriptor<Media>(predicate: #Predicate { $0.id == id })
            request.fetchLimit = 1
            guard let media = try context.fetch(request).first else { return nil }
            return (try media.url(), media.treatment)
        }
    }

    private func relink(_ media: Media) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.movie, .video]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            do {
                let replacement = try await MediaFiles.importVideo(url, managed: false, context: context)
                media.bookmark = replacement.bookmark
                media.width = replacement.width
                media.height = replacement.height
                media.fps = replacement.fps
                media.codec = replacement.codec
                media.duration = replacement.duration
                if (try? media.treatment.range(duration: media.duration)) == nil { media.preset = nil }
                context.delete(replacement)
                try context.save()
                try await MediaFiles.makeThumbnail(url, id: media.id)
            } catch { self.error = error.localizedDescription }
        }
    }

    private func pickFiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.movie, .video]
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { add(panel.urls) }
    }

    private func add(_ urls: [URL]) {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            var failures: [String] = []
            for url in urls {
                do {
                    let media = try await MediaFiles.importVideo(url, managed: managed, context: context)
                    selection = [media.id]
                } catch { failures.append(url.lastPathComponent + " · " + error.localizedDescription) }
            }
            error = failures.joined(separator: "\n")
        }
    }

    private func remove() {
        do {
            for media in selected {
                // A bookmark can follow a moved file. Only trash copies inside Motion's media directory.
                if media.managed, let url = try? media.url(),
                   url.deletingLastPathComponent().standardizedFileURL == MediaFiles.folder.standardizedFileURL,
                   url.deletingPathExtension().lastPathComponent == media.id.uuidString,
                   FileManager.default.fileExists(atPath: url.path) {
                    try FileManager.default.trashItem(at: url, resultingItemURL: nil)
                }
                try? FileManager.default.removeItem(at: MediaFiles.thumbnail(media.id))
                context.delete(media)
            }
            try context.save()
            selection.removeAll()
        } catch { self.error = error.localizedDescription }
    }
}

struct Thumbnail: View {
    let media: Media
    @State private var image: NSImage?
    var body: some View {
        Rectangle().fill(.quaternary).aspectRatio(16/9, contentMode: .fit).overlay {
            if let image { Image(nsImage: image).resizable().scaledToFit() }
            else { Image(systemName: "film") }
        }.task(id: media.bookmark) {
            let path = MediaFiles.thumbnail(media.id)
            if !FileManager.default.fileExists(atPath: path.path), let url = try? media.url() {
                try? await MediaFiles.makeThumbnail(url, id: media.id)
            }
            image = NSImage(contentsOf: path)
        }
    }
}
