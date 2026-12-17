import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct LibraryView: View {
    private enum Page: Hashable, RawRepresentable {
        case all, favorites, playlist(UUID)

        init?(rawValue: String) {
            switch rawValue {
            case "all": self = .all
            case "favorites": self = .favorites
            default:
                guard let id = UUID(uuidString: rawValue) else { return nil }
                self = .playlist(id)
            }
        }
        var rawValue: String {
            switch self {
            case .all: "all"
            case .favorites: "favorites"
            case .playlist(let id): id.uuidString
            }
        }
    }

    @Environment(\.modelContext) private var context
    @Query(sort: [SortDescriptor(\Media.name, comparator: .localizedStandard)]) private var library: [Media]
    @Query(sort: [SortDescriptor(\Playlist.name, comparator: .localizedStandard)]) private var playlists: [Playlist]
    let coordinator: DisplayCoordinator
    @AppStorage("libraryPage") private var page: Page = .all
    @State private var search = ""
    @State private var selection: Set<UUID> = []
    @State private var editor: Media?
    @State private var error = ""
    @State private var busy = false
    @State private var removing: Set<UUID> = []
    @State private var deleting: Playlist?
    @State private var addingTo: Playlist?
    @State private var renaming = false
    @State private var sortByDuration = false
    @AppStorage("managedImports") private var managed = false
    @AppStorage("libraryInspector") private var showInspector = true
    /// A display ID. Empty means all displays.
    @AppStorage("libraryPlayTarget") private var playTarget = ""

    private var playlist: Playlist? {
        guard case .playlist(let id) = page else { return nil }
        return playlists.first { $0.id == id }
    }
    private var shown: [Media] {
        if let playlist {
            let byID = Dictionary(uniqueKeysWithValues: library.map { ($0.id, $0) })
            return playlist.videos.compactMap { byID[$0] }.filter { $0.matches(search) }
        }
        let items = library.filter { (page != .favorites || $0.favorite) && $0.matches(search) }
        return sortByDuration ? items.sorted { $0.duration < $1.duration } : items
    }
    private var targets: [String] {
        let ids = coordinator.screens.map(\.id)
        return ids.contains(playTarget) ? [playTarget] : ids
    }
    private var targetName: String {
        let names = coordinator.displayNames
        return names.first { $0.id == playTarget }?.name ?? (names.count > 1 ? "All Displays" : "Display 1")
    }

    var body: some View {
        NavigationSplitView {
            sidebar.navigationSplitViewColumnWidth(min: 170, ideal: 210, max: 320)
        } detail: {
            VStack(spacing: 0) {
                if let playlist {
                    PlaylistHeader(playlist: playlist, coordinator: coordinator, targets: targets, targetName: targetName,
                                   count: playlist.videos.count, renaming: $renaming) { addingTo = playlist }
                        .id(playlist.id)
                    Divider()
                }
                videoList
                NowPlayingBar(coordinator: coordinator, library: library)
            }
            .inspector(isPresented: $showInspector) {
                inspector.inspectorColumnWidth(min: 240, ideal: 280, max: 400)
            }
        }
        .navigationTitle(playlist?.name ?? (page == .favorites ? "Favorites" : "All Videos"))
        .searchable(text: $search, prompt: "Search names or tags")
        .toolbar { toolbar }
        .onChange(of: page) { selection.removeAll() }
        .onAppear { if case .playlist = page, playlist == nil { page = .all } }
        .onChange(of: playlists.map(\.plan)) { _, plans in
            for plan in plans { coordinator.updatePlaylist(plan) }
            save()
        }
        .sheet(item: $editor) { media in
            Editor(media: media) { treatment, displayID in
                media.preset = try JSONEncoder().encode(treatment)
                try context.save()
                let url = try media.url()
                for (id, assignment) in coordinator.assignments where id == displayID && sameSource(assignment, url) {
                    coordinator.load(url, id: id, treatment: treatment, videoID: media.id, keepingPlaylist: true)
                }
            }
        }
        .sheet(item: $addingTo) { AddVideosSheet(playlist: $0, library: library) }
        .alert(removing.count == 1 ? "Remove 1 video from the Library?" : "Remove \(removing.count) videos from the Library?",
               isPresented: Binding(get: { !removing.isEmpty }, set: { if !$0 { removing = [] } })) {
            Button("Cancel", role: .cancel) {}
            Button("Remove", role: .destructive) { [removing] in remove(removing) }
        } message: { Text("Motion also removes them from every playlist and moves its managed copies to the Trash. Original videos stay in place.") }
        .alert("Delete the playlist “\(deleting?.name ?? "")”?",
               isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { playlist in
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) { delete(playlist) }
        } message: { _ in Text("The videos stay in the Library.") }
        .alert("Library", isPresented: Binding(get: { !error.isEmpty }, set: { if !$0 { error = "" } })) {
            Button("OK") { error = "" }
        } message: { Text(error) }
        .frame(minWidth: 940, minHeight: 480)
    }

    // MARK: Sidebar

    private var sidebar: some View {
        List(selection: Binding<Page?>(get: { page }, set: { if let new = $0 { page = new } })) {
            Section("Library") {
                Label("All Videos", systemImage: "film.stack").badge(library.count).tag(Page.all)
                Label("Favorites", systemImage: "star").badge(library.filter(\.favorite).count).tag(Page.favorites)
            }
            Section("Playlists") {
                ForEach(playlists) { playlist in
                    let playing = !coordinator.displays(playing: playlist.id).isEmpty
                    Label(playlist.name, systemImage: playing ? "play.display" : "play.square.stack")
                        .badge(playlist.videos.count).tag(Page.playlist(playlist.id)).help(playlist.name)
                        .contextMenu { playlistMenu(playlist) }
                        .dropDestination(for: URL.self) { urls, _ in add(urls, to: playlist); return true }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button("New Playlist", systemImage: "plus") { newPlaylist() }
                .buttonStyle(.borderless).frame(maxWidth: .infinity, alignment: .leading).padding(12)
        }
    }

    @ViewBuilder private func playlistMenu(_ playlist: Playlist) -> some View {
        Menu("Play on") { displayButtons { coordinator.play(playlist.plan, ids: $0) } }.disabled(playlist.videos.isEmpty)
        let playing = coordinator.displays(playing: playlist.id)
        if !playing.isEmpty { Button("Stop Playlist") { coordinator.stopPlaylists(playing) } }
        Divider()
        Button("Add Videos…") { addingTo = playlist }
        Button("Rename") { page = .playlist(playlist.id); renaming = true }
        Button("Duplicate") { duplicate(playlist) }
        Divider()
        Button("Delete Playlist…") { deleting = playlist }
    }

    // MARK: Videos

    private var videoList: some View {
        let names = Dictionary(uniqueKeysWithValues: coordinator.displayNames.map { ($0.id, $0.name) })
        let onDisplays = Dictionary(grouping: coordinator.assignments.filter { $0.value.videoID != nil && names[$0.key] != nil },
                                    by: { $0.value.videoID! }).mapValues { $0.compactMap { names[$0.key] }.sorted() }
        return List(selection: $selection) {
            if let playlist {
                ForEach(shown) { media in
                    VideoRow(media: media, position: (playlist.videos.firstIndex(of: media.id) ?? 0) + 1, displays: onDisplays[media.id] ?? [])
                }
                .onMove(perform: search.isEmpty ? { move($0, to: $1, in: playlist) } : nil)
            } else {
                ForEach(shown) { media in
                    VideoRow(media: media, displays: onDisplays[media.id] ?? [])
                        .draggable((try? media.url()) ?? MediaFiles.folder.appending(path: media.id.uuidString))
                }
            }
        }
        .contextMenu(forSelectionType: UUID.self) { ids in
            if !ids.isEmpty { videoMenu(ids) }
        } primaryAction: { ids in
            if let id = ids.first { play(id, on: targets) }
        }
        .onDeleteCommand { deleteSelection() }
        .dropDestination(for: URL.self) { urls, _ in add(urls, to: playlist); return true }
        .overlay { if shown.isEmpty { emptyState } }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var emptyState: some View {
        if !search.isEmpty {
            ContentUnavailableView.search(text: search)
        } else if let playlist {
            ContentUnavailableView {
                Label("Empty Playlist", systemImage: "play.square.stack")
            } description: { Text("Add videos from the Library, or drop video files here.") } actions: {
                Button("Add Videos…") { addingTo = playlist }
            }
        } else if page == .favorites {
            ContentUnavailableView("No Favorites", systemImage: "star", description: Text("Right-click a video and choose Add to Favorites."))
        } else {
            ContentUnavailableView {
                Label("No Videos", systemImage: "film")
            } description: { Text("Drop videos here, or import them.") } actions: {
                Button("Import Videos…", action: pickFiles)
            }
        }
    }

    @ViewBuilder private func videoMenu(_ ids: Set<UUID>) -> some View {
        // Keep the list order, so a new playlist has the same order as the screen.
        let videos = shown.filter { ids.contains($0.id) }
        if videos.count == 1, let media = videos.first {
            Menu(playlist == nil ? "Play on" : "Play Playlist from Here on") { displayButtons { play(media.id, on: $0) } }
            Button("Edit Wallpaper…") { editor = media }
            Button("Show in Finder") { reveal(media) }
            Divider()
        }
        Menu("Add to Playlist") {
            ForEach(playlists) { target in Button(target.name) { target.add(videos.map(\.id)) } }
            if !playlists.isEmpty { Divider() }
            Button("New Playlist") { newPlaylist(videos.map(\.id)) }
        }
        let allFavorite = videos.allSatisfy(\.favorite)
        Button(allFavorite ? "Remove from Favorites" : "Add to Favorites") { for media in videos { media.favorite = !allFavorite } }
        Divider()
        if let playlist {
            if search.isEmpty, videos.count == 1, let index = playlist.videos.firstIndex(of: videos[0].id) {
                Button("Move Up") { playlist.videos.swapAt(index, index - 1) }.disabled(index == 0)
                Button("Move Down") { playlist.videos.swapAt(index, index + 1) }.disabled(index == playlist.videos.count - 1)
            }
            Button("Remove from Playlist") { playlist.videos.removeAll(where: ids.contains) }
        }
        Button("Remove from Library…") { removing = ids }
    }

    @ViewBuilder private func displayButtons(_ action: @escaping ([String]) -> Void) -> some View {
        ForEach(Array(coordinator.screens.enumerated()), id: \.element.id) { index, entry in
            Button("Display \(index + 1) · \(entry.screen.localizedName)") { action([entry.id]) }
        }
        if coordinator.screens.count > 1 { Button("All Displays") { action(coordinator.screens.map(\.id)) } }
    }

    @ViewBuilder private var inspector: some View {
        if selection.count == 1, let media = library.first(where: { selection.contains($0.id) }) {
            VideoInspector(media: media, playlists: playlists, targetName: targetName,
                           play: { play(media.id, on: targets) }, edit: { editor = media },
                           showInFinder: { reveal(media) }, relink: { relink(media) })
                .id(media.id)
        } else {
            ContentUnavailableView(selection.isEmpty ? "No Video Selected" : "\(selection.count) Videos Selected", systemImage: "film",
                                   description: Text(selection.isEmpty ? "Select a video to see its details." : "Right-click the videos to add them to a playlist."))
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup {
            if busy { ProgressView().controlSize(.small) }
            Button("Import Videos", systemImage: "plus", action: pickFiles)
                .help(playlist == nil ? "Import videos into the Library" : "Import videos into the Library and this playlist").disabled(busy)
            Menu("Sort", systemImage: "arrow.up.arrow.down") {
                Picker("Sort", selection: $sortByDuration) {
                    Text("Name").tag(false)
                    Text("Length").tag(true)
                }.pickerStyle(.inline)
            }
            .help(playlist == nil ? "Sort the videos" : "Drag the videos to change the order of a playlist").disabled(playlist != nil)
            if coordinator.screens.count > 1 {
                Menu {
                    Picker("Play on", selection: $playTarget) {
                        ForEach(Array(coordinator.screens.enumerated()), id: \.element.id) { index, entry in
                            Text("Display \(index + 1) · \(entry.screen.localizedName)").tag(entry.id)
                        }
                        Text("All Displays").tag("")
                    }.pickerStyle(.inline)
                } label: { Label(targetName, systemImage: "display.2").labelStyle(.titleAndIcon) }
                .help("Choose where Play and double-click show a video")
            }
        }
        ToolbarItem {
            Button("Inspector", systemImage: "sidebar.trailing") { showInspector.toggle() }.help("Show or hide the video details")
        }
    }

    // MARK: Actions

    private func save() {
        do { try context.save() } catch { self.error = error.localizedDescription }
    }

    private func sameSource(_ assignment: Assignment, _ url: URL) -> Bool {
        var stale = false
        return (try? URL(resolvingBookmarkData: assignment.bookmark, options: .withoutUI, relativeTo: nil, bookmarkDataIsStale: &stale))?.standardizedFileURL == url.standardizedFileURL
    }

    /// In a playlist, starts the playlist at this video. Elsewhere, repeats this video.
    private func play(_ id: UUID, on displays: [String]) {
        if let playlist { coordinator.play(playlist.plan, ids: displays, startingAt: id); return }
        guard let media = library.first(where: { $0.id == id }) else { return }
        do {
            let url = try media.url()
            for display in displays { coordinator.load(url, id: display, treatment: media.treatment, videoID: media.id) }
        } catch { self.error = "Motion can’t find this video. Select it and choose Relink File in the inspector." }
    }

    private func newPlaylist(_ videos: [UUID] = []) {
        let playlist = Playlist(name: Playlist.unusedName("New Playlist", in: context), videos: videos)
        context.insert(playlist)
        save()
        search = ""
        page = .playlist(playlist.id)
        renaming = true
    }

    private func duplicate(_ original: Playlist) {
        let copy = Playlist(name: Playlist.unusedName(original.name + " Copy", in: context), videos: original.videos)
        copy.shuffle = original.shuffle
        copy.usesInterval = original.usesInterval
        copy.interval = original.interval
        copy.fade = original.fade
        context.insert(copy)
        save()
        page = .playlist(copy.id)
    }

    private func delete(_ playlist: Playlist) {
        coordinator.stopPlaylists(coordinator.displays(playing: playlist.id))
        if page == .playlist(playlist.id) { page = .all }
        context.delete(playlist)
        save()
    }

    private func move(_ source: IndexSet, to destination: Int, in playlist: Playlist) {
        // The rows hide IDs without a Library entry. Move the visible IDs only.
        var videos = shown.map(\.id)
        videos.move(fromOffsets: source, toOffset: destination)
        playlist.videos = videos
    }

    private func deleteSelection() {
        guard !selection.isEmpty else { return }
        if let playlist {
            playlist.videos.removeAll(where: selection.contains)
            selection.removeAll()
        } else { removing = selection }
    }

    private func reveal(_ media: Media) {
        do { NSWorkspace.shared.activateFileViewerSelecting([try media.url()]) } catch { self.error = error.localizedDescription }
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
        if panel.runModal() == .OK { add(panel.urls, to: playlist) }
    }

    /// Imports files that are new, then adds all of them to the playlist. Library rows also arrive here as files.
    private func add(_ urls: [URL], to playlist: Playlist?) {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            var failures: [String] = []
            var ids: [UUID] = []
            for url in urls {
                let file = url.standardizedFileURL
                if let known = library.first(where: { (try? $0.url())?.standardizedFileURL == file }) {
                    // Dragging one row of a selection moves the whole selection.
                    let group = selection.contains(known.id) ? shown.map(\.id).filter(selection.contains) : [known.id]
                    ids += group.isEmpty ? [known.id] : group
                    continue
                }
                do { ids.append(try await MediaFiles.importVideo(url, managed: managed, context: context).id) }
                catch { failures.append(url.lastPathComponent + " · " + error.localizedDescription) }
            }
            playlist?.add(ids)
            if playlist == nil || playlist?.id == self.playlist?.id { selection = Set(ids) }
            error = failures.joined(separator: "\n")
        }
    }

    private func remove(_ ids: Set<UUID>) {
        do {
            for media in library where ids.contains(media.id) {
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
            for playlist in playlists where playlist.videos.contains(where: ids.contains) {
                playlist.videos.removeAll(where: ids.contains)
            }
            try context.save()
            selection.subtract(ids)
        } catch { self.error = error.localizedDescription }
    }
}
