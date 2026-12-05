import AppKit
import AVFoundation

extension NSScreen {
    var motionID: String? {
        guard let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }
}

struct Assignment: Codable, Equatable {
    var bookmark: Data
    var name: String
    var treatment: Treatment?
    var volume: Float?
    var pauseUntil: Date?
    var showsSystemWallpaper: Bool?
    var paused = false
    var muted = true
}

@MainActor
final class DisplayCoordinator: NSObject {
    private struct Playlist {
        let name: String
        let entries: [UUID]
        let resolve: @MainActor (UUID) throws -> (url: URL, treatment: Treatment)?
        var index: Int?
    }

    private enum LoadMode { case restore, manual, playlist, automaticPlaylist }

    private let defaults: UserDefaults
    private(set) var assignments: [String: Assignment]
    private(set) var sessions: [String: Playback] = [:]
    private var windows: [String: Presentation] = [:]
    private var pauseTimers: [String: Task<Void, Never>] = [:]
    private var pending: [String: Task<Void, Never>] = [:]
    private var playlists: [String: Playlist] = [:]
    private var playlistLoads: Set<String> = []
    private var loopObservers: [String: NSKeyValueObservation] = [:]
    private(set) var errors: [String: String] = [:]
    private(set) var reasons: Set<String> = []
    private(set) var testDisplay: String?
    var screens: [(id: String, screen: NSScreen)] {
        NSScreen.screens.compactMap { screen in screen.motionID.map { ($0, screen) } }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        assignments = defaults.object(forKey: "restoreOnLaunch") as? Bool == false ? [:] : defaults.data(forKey: "assignments.v1").flatMap {
            try? JSONDecoder().decode([String: Assignment].self, from: $0)
        } ?? [:]
        super.init()
    }

    func start() {
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
                     NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            workspace.addObserver(self, selector: #selector(event(_:)), name: name, object: nil)
        }
        let center = NotificationCenter.default
        for name in [NSApplication.didChangeScreenParametersNotification, .NSProcessInfoPowerStateDidChange,
                     ProcessInfo.thermalStateDidChangeNotification] {
            center.addObserver(self, selector: #selector(event(_:)), name: name, object: nil)
        }
        updatePower()
        reconcile()
    }

    @objc private func event(_ note: Notification) {
        switch note.name {
        case NSWorkspace.willSleepNotification: reasons.insert("System asleep")
        case NSWorkspace.didWakeNotification: reasons.remove("System asleep")
        case NSWorkspace.screensDidSleepNotification: reasons.insert("Displays asleep")
        case NSWorkspace.screensDidWakeNotification: reasons.remove("Displays asleep")
        case NSWorkspace.sessionDidResignActiveNotification: reasons.insert("Session inactive")
        case NSWorkspace.sessionDidBecomeActiveNotification: reasons.remove("Session inactive")
        default: break
        }
        updatePower()
        reconcile()
    }

    func refreshPower() { updatePower(); reconcile() }

    private func updatePower() {
        if defaults.object(forKey: "pauseLowPower") as? Bool != false && ProcessInfo.processInfo.isLowPowerModeEnabled { reasons.insert("Low Power Mode") }
        else { reasons.remove("Low Power Mode") }
        switch ProcessInfo.processInfo.thermalState {
        case .serious, .critical: reasons.insert("Thermal pressure")
        case .nominal: reasons.remove("Thermal pressure")
        default: break
        }
    }

    func reconcile() {
        let active = Set(screens.map(\.id))
        for id in Set(sessions.keys).union(pending.keys).subtracting(active) { release(id) }
        for (id, screen) in screens {
            scheduleResume(id)
            guard let saved = assignments[id] else { continue }
            if saved.showsSystemWallpaper == true { continue }
            if let session = sessions[id] {
                if windows[id] == nil {
                    windows[id] = Presentation(screen: screen, playback: session, testWindow: false)
                }
                if testDisplay != id { windows[id]?.window.setFrame(screen.frame, display: true) }
                applyPolicy(id, session)
            } else if pending[id] == nil {
                do {
                    var stale = false
                    let url = try URL(resolvingBookmarkData: saved.bookmark, options: [.withoutUI, .withoutMounting],
                                      relativeTo: nil, bookmarkDataIsStale: &stale)
                    load(url, id: id, restoring: true)
                } catch { errors[id] = "File unavailable. Choose the video again." }
            }
        }
    }

    func load(_ url: URL, id: String, restoring: Bool = false, treatment: Treatment = Treatment(),
              keepingPlaylist: Bool = false) {
        if !restoring && !keepingPlaylist { stopPlaylists([id]) }
        cancelLoad(id)
        errors[id] = nil
        pending[id] = Task {
            defer { if !Task.isCancelled { pending[id] = nil } }
            do {
                try await replacePlayback(url, id: id, treatment: treatment, mode: restoring ? .restore : .manual)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                errors[id] = "Couldn’t open " + url.lastPathComponent + ". Choose another video."
            }
        }
    }

    func playPlaylist(_ entries: [UUID], name: String, ids: [String],
                      resolve: @escaping @MainActor (UUID) throws -> (url: URL, treatment: Treatment)?) {
        guard entries.count > 1 else { return }
        stopPlaylists(ids)
        for id in ids {
            playlists[id] = Playlist(name: name, entries: entries, resolve: resolve)
            advancePlaylist(id, by: 1)
        }
    }

    func playlistName(_ id: String) -> String? { playlists[id]?.name }

    func stepPlaylists(_ ids: [String], by direction: Int) {
        for id in ids where playlists[id] != nil { advancePlaylist(id, by: direction) }
    }

    func stopPlaylists(_ ids: [String]) {
        for id in ids {
            playlists[id] = nil
            loopObservers[id] = nil
            if playlistLoads.contains(id) { cancelLoad(id) }
        }
    }

    private func cancelLoad(_ id: String) {
        pending.removeValue(forKey: id)?.cancel()
        playlistLoads.remove(id)
    }

    private func canAdvancePlaylist(_ id: String) -> Bool {
        reasons.isEmpty && assignments[id]?.paused == false && assignments[id]?.showsSystemWallpaper != true
    }

    private func observePlaylistLoop(_ id: String, session: Playback) {
        guard playlists[id] != nil else { return }
        loopObservers[id] = session.looper.observe(\.loopCount, options: [.old, .new]) { @Sendable [weak self, weak session] _, change in
            guard let old = change.oldValue, let new = change.newValue, new > old else { return }
            Task { @MainActor in
                guard let self, let session, self.sessions[id] === session,
                      self.pending[id] == nil, self.canAdvancePlaylist(id) else { return }
                self.advancePlaylist(id, by: 1, automatic: true)
            }
        }
    }

    private func advancePlaylist(_ id: String, by direction: Int, automatic: Bool = false) {
        guard let playlist = playlists[id] else { return }
        cancelLoad(id)
        errors[id] = nil
        playlistLoads.insert(id)
        pending[id] = Task {
            defer {
                if !Task.isCancelled {
                    pending[id] = nil
                    playlistLoads.remove(id)
                }
            }
            let count = playlist.entries.count
            var index = playlist.index ?? (direction > 0 ? count - 1 : 0)
            let attempts = playlist.index == nil ? count : count - 1
            for _ in 0..<attempts {
                index = (index + direction + count) % count
                do {
                    try Task.checkCancellation()
                    guard let clip = try playlist.resolve(playlist.entries[index]) else { continue }
                    try await replacePlayback(clip.url, id: id, treatment: clip.treatment,
                                              mode: automatic ? .automaticPlaylist : .playlist)
                    playlists[id]?.index = index
                    return
                } catch is CancellationError {
                    return
                } catch {
                    continue
                }
            }
            guard !Task.isCancelled else { return }
            playlists[id] = nil
            loopObservers[id] = nil
            errors[id] = "No other playlist videos could be opened. Check their files in Library."
        }
    }

    private func replacePlayback(_ url: URL, id: String, treatment: Treatment, mode: LoadMode) async throws {
        let bookmark = try url.bookmarkData()
        let previous = assignments[id]
        let chosen = mode == .restore ? previous?.treatment ?? Treatment() : treatment
        let session = try await Playback(url: url, treatment: chosen)
        guard !Task.isCancelled, let screen = screens.first(where: { $0.id == id })?.screen,
              mode != .automaticPlaylist || canAdvancePlaylist(id) else {
            session.stop()
            throw CancellationError()
        }
        loopObservers[id] = nil
        windows[id]?.close()
        sessions[id]?.stop()
        // Read the display settings again in case a control changed during the load.
        let current = assignments[id]
        var assignment = (mode == .restore ? current : nil) ?? Assignment(bookmark: bookmark, name: url.lastPathComponent)
        assignment.bookmark = bookmark
        assignment.treatment = chosen
        if let current {
            assignment.paused = current.paused
            assignment.pauseUntil = current.pauseUntil
            assignment.volume = current.volume
            if mode != .manual { assignment.muted = current.muted }
        }
        assignments[id] = assignment
        sessions[id] = session
        windows[id] = Presentation(screen: screen, playback: session, testWindow: testDisplay == id)
        observePlaylistLoop(id, session: session)
        applyPolicy(id, session)
        save()
    }

    func showSystemWallpaper(_ show: Bool, ids: [String]) {
        for id in ids where assignments[id] != nil {
            assignments[id]?.showsSystemWallpaper = show
            if show {
                cancelLoad(id)
                if playlists[id]?.index == nil { stopPlaylists([id]) }
                sessions[id]?.player.pause()
                windows.removeValue(forKey: id)?.close()
                if testDisplay == id { testDisplay = nil }
            }
        }
        save()
        reconcile()
    }

    func restartTargets(_ ids: [String]) -> [String] {
        let visible = ids.filter { assignments[$0] != nil && assignments[$0]?.showsSystemWallpaper != true }
        guard reasons.isEmpty, !ids.contains(where: isLoading),
              visible.allSatisfy({ sessions[$0]?.player.currentItem?.status == .readyToPlay }) else { return [] }
        return visible
    }

    func restartAndPlay(_ ids: [String]) {
        let targets = restartTargets(ids)
        guard !targets.isEmpty else { return }
        // Anchor every playhead to the same host-clock instant, including clips with a trim start.
        let startTime = CMClockGetTime(CMClockGetHostTimeClock()) + CMTime(value: 1, timescale: 4)
        for id in targets {
            guard let session = sessions[id] else { continue }
            assignments[id]?.paused = false
            assignments[id]?.pauseUntil = nil
            scheduleResume(id)
            session.player.automaticallyWaitsToMinimizeStalling = false
            session.player.setRate(Float(session.treatment.speed),
                                   time: CMTime(seconds: session.treatment.start, preferredTimescale: 60000),
                                   atHostTime: startTime)
        }
        save()
    }

    func setPaused(_ paused: Bool, ids: [String], until: Date? = nil) {
        for id in ids {
            assignments[id]?.paused = paused
            assignments[id]?.pauseUntil = paused ? until : nil
            scheduleResume(id)
            if let session = sessions[id] { applyPolicy(id, session) }
        }
        save()
    }

    private func scheduleResume(_ id: String) {
        pauseTimers.removeValue(forKey: id)?.cancel()
        guard let end = assignments[id]?.pauseUntil else { return }
        let delay = end.timeIntervalSinceNow
        if delay <= 0 { setPaused(false, ids: [id]); return }
        pauseTimers[id] = Task {
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            if assignments[id]?.pauseUntil == end { setPaused(false, ids: [id]) }
        }
    }

    func setMuted(_ muted: Bool, id: String) {
        for key in Array(assignments.keys) where key == id || !muted {
            assignments[key]?.muted = key == id ? muted : true
            if let session = sessions[key] { applyPolicy(key, session) }
        }
        save()
    }

    func setFraming(_ scale: String, ids: [String]) {
        for id in ids {
            guard let session = sessions[id], pending[id] == nil else { continue }
            session.centerFrame(scale: scale)
            assignments[id]?.treatment = session.treatment
            windows[id]?.window.contentView?.needsLayout = true
        }
        save()
    }

    func setVolume(_ volume: Float, id: String) {
        assignments[id]?.volume = volume
        sessions[id]?.player.volume = volume
        save()
    }

    func togglePresentation(id: String) {
        guard assignments[id]?.showsSystemWallpaper != true else { return }
        let previous = testDisplay
        testDisplay = previous == id ? nil : id
        for (key, screen) in screens where key == previous || key == testDisplay {
            guard let session = sessions[key] else { continue }
            windows[key]?.close()
            windows[key] = Presentation(screen: screen, playback: session, testWindow: key == testDisplay)
        }
    }

    func isLoading(_ id: String) -> Bool { pending[id] != nil }

    private func applyPolicy(_ id: String, _ session: Playback) {
        guard let assignment = assignments[id] else { return }
        session.player.isMuted = assignment.muted
        session.player.volume = assignment.volume ?? 1
        if assignment.showsSystemWallpaper == true || assignment.paused || !reasons.isEmpty { session.player.pause() }
        else { session.player.playImmediately(atRate: Float(session.treatment.speed)) }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(assignments) { defaults.set(data, forKey: "assignments.v1") }
    }

    private func release(_ id: String) {
        pauseTimers.removeValue(forKey: id)?.cancel()
        cancelLoad(id)
        loopObservers[id] = nil
        if playlists[id]?.index == nil { playlists[id] = nil }
        windows.removeValue(forKey: id)?.close()
        sessions.removeValue(forKey: id)?.stop()
        if testDisplay == id { testDisplay = nil }
    }

    func stop() {
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        stopPlaylists(Array(playlists.keys))
        for id in Set(sessions.keys).union(pending.keys) { release(id) }
    }
}
