import SwiftUI
import SwiftData

/// The playlist's name, its Play button and its settings. Changes apply at once, also while it plays.
struct PlaylistHeader: View {
    @Bindable var playlist: Playlist
    let coordinator: DisplayCoordinator
    let targets: [String]
    let targetName: String
    let count: Int
    @Binding var renaming: Bool
    let addVideos: () -> Void
    @FocusState private var nameFocused: Bool
    @State private var choosingInterval = false
    @State private var editingName = false

    private var isPlaying: Bool { !targets.isEmpty && targets.allSatisfy { coordinator.playlist($0)?.id == playlist.id } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                // A text field only during a rename, so it does not take focus when the window opens.
                if editingName {
                    TextField("Playlist name", text: $playlist.name)
                        .textFieldStyle(.plain).font(.title2.bold()).focused($nameFocused)
                        .onSubmit { nameFocused = false }
                        .onAppear { nameFocused = true }
                } else {
                    Text(playlist.name).font(.title2.bold()).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle()).onTapGesture(count: 2) { editingName = true }
                        .help("Double-click to rename")
                }
                Text(count == 1 ? "1 video" : "\(count) videos").foregroundStyle(.secondary).fixedSize()
                Button("Add Videos…", action: addVideos)
                if isPlaying {
                    Button("Stop Playlist", systemImage: "stop.fill") { coordinator.stopPlaylists(targets) }
                        .help("Stop changing videos on \(targetName). The current video keeps playing.")
                } else {
                    Button("Play on \(targetName)", systemImage: "play.fill") { coordinator.play(playlist.plan, ids: targets) }
                        .buttonStyle(.borderedProminent).disabled(count == 0 || targets.isEmpty)
                        .help(count == 0 ? "Add a video to this playlist first." : "Start this playlist on \(targetName).")
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { settings }
                VStack(alignment: .leading, spacing: 8) { settings }
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .onAppear(perform: startRenaming)
        .onChange(of: renaming, startRenaming)
        .onChange(of: nameFocused) {
            guard !nameFocused else { return }
            editingName = false
            if playlist.name.trimmingCharacters(in: .whitespaces).isEmpty { playlist.name = "Untitled Playlist" }
        }
    }

    private func startRenaming() {
        guard renaming else { return }
        renaming = false
        editingName = true
    }

    @ViewBuilder private var settings: some View {
        Picker("Order", selection: $playlist.shuffle) {
            Text("In Order").tag(false)
            Text("Shuffle").tag(true)
        }.pickerStyle(.segmented).labelsHidden().fixedSize()
        Picker("Change video", selection: interval) {
            Text("After it plays once").tag(IntervalChoice.once)
            Divider()
            ForEach(IntervalChoice.seconds(including: playlist.interval), id: \.self) { seconds in
                Text("Every " + IntervalChoice.label(seconds)).tag(IntervalChoice.every(seconds))
            }
            Divider()
            Text("Custom…").tag(IntervalChoice.custom)
        }
        .fixedSize()
        .help("Motion counts only the time that a video plays. A short video repeats until it is time to change.")
        .popover(isPresented: $choosingInterval, arrowEdge: .bottom) {
            CustomInterval(seconds: playlist.interval) { seconds in
                playlist.interval = seconds
                playlist.usesInterval = true
            }
        }
        Picker("Fade", selection: $playlist.fade) {
            Text("Off").tag(0.0)
            ForEach([0.5, 1, 2, 3, 5], id: \.self) { seconds in
                Text(seconds == 1 ? "1 second" : "\(seconds.formatted()) seconds").tag(seconds)
            }
        }
        .fixedSize()
        .help("The time to fade out to black, and again to fade in. Motion shortens the fade for very short videos.")
    }

    private var interval: Binding<IntervalChoice> {
        Binding {
            playlist.usesInterval ? .every(playlist.interval) : .once
        } set: { choice in
            switch choice {
            case .once: playlist.usesInterval = false
            case .every(let seconds):
                playlist.interval = seconds
                playlist.usesInterval = true
            case .custom: choosingInterval = true
            }
        }
    }
}

enum IntervalChoice: Hashable {
    case once, every(Double), custom

    static func seconds(including current: Double) -> [Double] {
        Set([30, 60, 120, 300, 600, 900, 1800, 3600, 7200, 14400, current]).sorted()
    }

    static func label(_ seconds: Double) -> String {
        let (value, unit) = seconds.truncatingRemainder(dividingBy: 3600) == 0 ? (seconds / 3600, "hour")
            : seconds.truncatingRemainder(dividingBy: 60) == 0 ? (seconds / 60, "minute") : (seconds, "second")
        return "\(value.formatted()) \(unit)" + (value == 1 ? "" : "s")
    }
}

private struct CustomInterval: View {
    let apply: (Double) -> Void
    @State private var value: Double
    @State private var unit: Double
    @Environment(\.dismiss) private var dismiss
    private static let limits = 5.0...86400

    init(seconds: Double, apply: @escaping (Double) -> Void) {
        self.apply = apply
        let unit = seconds.truncatingRemainder(dividingBy: 3600) == 0 ? 3600.0 : seconds.truncatingRemainder(dividingBy: 60) == 0 ? 60 : 1
        _unit = State(initialValue: unit)
        _value = State(initialValue: seconds / unit)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Change video every")
                TextField("Time", value: $value, format: .number).frame(width: 60).multilineTextAlignment(.trailing)
                Picker("Unit", selection: $unit) {
                    Text("seconds").tag(1.0)
                    Text("minutes").tag(60.0)
                    Text("hours").tag(3600.0)
                }.labelsHidden().fixedSize()
            }
            HStack {
                Text("From 5 seconds to 24 hours").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Set") {
                    apply((value * unit).rounded())
                    dismiss()
                }.keyboardShortcut(.defaultAction).disabled(!Self.limits.contains(value * unit))
            }
        }.padding()
    }
}

/// Picks Library videos that are not in the playlist yet.
struct AddVideosSheet: View {
    let playlist: Playlist
    let library: [Media]
    @State private var selection: Set<UUID> = []
    @State private var search = ""
    @Environment(\.dismiss) private var dismiss

    private var available: [Media] {
        let used = Set(playlist.videos)
        return library.filter { !used.contains($0.id) }
    }

    var body: some View {
        let shown = available.filter { $0.matches(search) }
        VStack(alignment: .leading, spacing: 12) {
            Text("Add Videos to “\(playlist.name)”").font(.headline)
            TextField("Search", text: $search, prompt: Text("Search names or tags")).textFieldStyle(.roundedBorder)
            List(shown, selection: $selection) { VideoRow(media: $0) }
                .overlay {
                    if shown.isEmpty {
                        ContentUnavailableView(available.isEmpty ? "No More Videos" : "No Matching Videos", systemImage: "film",
                                               description: Text(available.isEmpty ? "This playlist has every video in the Library." : "Change the search."))
                    }
                }
            HStack {
                Button("Select All") { selection.formUnion(shown.map(\.id)) }.disabled(shown.isEmpty)
                Text("Command-click to select more than one.").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(selection.count == 1 ? "Add 1 Video" : "Add \(selection.count) Videos") {
                    playlist.add(available.map(\.id).filter(selection.contains))
                    dismiss()
                }.keyboardShortcut(.defaultAction).disabled(selection.isEmpty)
            }
        }
        .padding(20).frame(width: 640, height: 480)
    }
}

/// What each display shows, with its playback controls.
struct NowPlayingBar: View {
    let coordinator: DisplayCoordinator
    let library: [Media]

    var body: some View {
        let rows = coordinator.displayNames.filter { coordinator.assignments[$0.id] != nil }
        if !rows.isEmpty {
            VStack(spacing: 0) {
                Divider()
                VStack(spacing: 8) {
                    ForEach(rows, id: \.id) { row in
                        if let assignment = coordinator.assignments[row.id] { display(row.id, row.name, assignment) }
                    }
                }.padding(.horizontal, 20).padding(.vertical, 8)
            }.background(.bar)
        }
    }

    private func display(_ id: String, _ name: String, _ assignment: Assignment) -> some View {
        let playlist = coordinator.playlist(id)
        let video = library.first { $0.id == assignment.videoID }?.name ?? assignment.name
        let canStep = (playlist?.videos.count ?? 0) > 1
        return HStack(spacing: 12) {
            Text(name).fontWeight(.semibold).fixedSize()
            VStack(alignment: .leading, spacing: 2) {
                Text(video).lineLimit(3).textSelection(.enabled)
                Text(status(id, assignment, playlist)).font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            HStack(spacing: 8) {
                if playlist != nil {
                    Button("Previous Video", systemImage: "backward.fill") { coordinator.stepPlaylists([id], by: -1) }
                        .help("Play the previous video on \(name)").disabled(!canStep)
                }
                Button(assignment.paused ? "Resume" : "Pause", systemImage: assignment.paused ? "play.fill" : "pause.fill") {
                    coordinator.setPaused(!assignment.paused, ids: [id])
                }.help(assignment.paused ? "Resume \(name)" : "Pause \(name)")
                if playlist != nil {
                    Button("Next Video", systemImage: "forward.fill") { coordinator.stepPlaylists([id], by: 1) }
                        .help("Play the next video on \(name)").disabled(!canStep)
                    Button("Stop Playlist", systemImage: "stop.fill") { coordinator.stopPlaylists([id]) }
                        .help("Stop the playlist on \(name). The current video keeps playing.")
                }
            }.labelStyle(.iconOnly).buttonStyle(.borderless)
        }
    }

    private func status(_ id: String, _ assignment: Assignment, _ playlist: PlaylistPlan?) -> String {
        if let error = coordinator.errors[id] { return error }
        var parts: [String] = []
        if assignment.showsSystemWallpaper == true { parts.append("Hidden. The system wallpaper is visible.") }
        else if assignment.paused { parts.append("Paused") }
        else if let reason = coordinator.reasons.sorted().first { parts.append("Paused · " + reason) }
        if let playlist {
            parts.append(playlist.name)
            if playlist.videos.count > 1 {
                parts.append(playlist.shuffle ? "Shuffled" : "In order")
                parts.append(playlist.interval.map { "Changes every " + IntervalChoice.label($0) } ?? "Each video plays once")
            }
        } else { parts.append("Repeats this video") }
        return parts.joined(separator: " · ")
    }
}
