import AppKit
import AVFoundation
import Observation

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
    /// The Library video on this display, when the video came from the Library.
    var videoID: UUID?
    /// The playlist to continue after a relaunch.
    var playlistID: UUID?
    var paused = false
    var muted = true
}

/// What playback needs to know about a saved playlist.
struct PlaylistPlan: Equatable {
    var id: UUID
    var name: String
    var videos: [UUID]
    var shuffle = false
    /// Seconds of playing time before the next video. Nil plays each video once.
    var interval: Double?
    /// Seconds for the fade out, and again for the fade in. Zero changes videos with a cut.
    var fade = 0.0
}

/// A playlist on one display. Each display keeps its own order and position.
struct RunningPlaylist {
    private(set) var plan: PlaylistPlan
    private(set) var order: [UUID]
    /// The position of the current video. When that video is not in the list, the next video is at `index + 1`.
    private(set) var index = -1
    /// False until the first video is on the display.
    private(set) var started = false
    /// Playing time of the current video, without the time since `resumedAt`.
    var played = Duration.zero
    var resumedAt: SuspendingClock.Instant?

    init(_ plan: PlaylistPlan, startingAt first: UUID? = nil) {
        self.plan = plan
        order = plan.shuffle ? plan.videos.shuffled() : plan.videos
        guard let first, let position = order.firstIndex(of: first) else { return }
        if plan.shuffle { order.swapAt(0, position) } else { index = position - 1 }
    }

    /// Continues a playlist whose current video is already assigned to the display.
    init(resuming plan: PlaylistPlan, current: UUID?) {
        self.init(plan, startingAt: current)
        started = true
        if let current, let position = order.firstIndex(of: current) { index = position }
    }

    func isCurrent(_ video: UUID?) -> Bool { video != nil && order.indices.contains(index) && order[index] == video }

    /// The order to use and the positions to try, nearest first. Skips the current video.
    func candidates(direction: Int, current: UUID?) -> (order: [UUID], positions: [Int]) {
        let count = order.count
        let onList = started && isCurrent(current)
        var next = order
        // A shuffled playlist gets a new order each time it passes its last video.
        if plan.shuffle, started, direction > 0, index == count - 1 { next = Self.reshuffled(order, after: order[index]) }
        let base = direction < 0 && !onList ? index + 1 : index
        let tries = onList ? count - 1 : count
        guard tries > 0 else { return (next, []) }
        return (next, (1...tries).map { ((base + direction * $0) % count + count) % count })
    }

    mutating func moved(to video: UUID, position: Int, order newOrder: [UUID], from old: PlaylistPlan) {
        started = true
        // An edit during the load already set a new order. Keep the edit.
        if plan.videos == old.videos && plan.shuffle == old.shuffle {
            order = newOrder
            index = position
        } else if let found = order.firstIndex(of: video) { index = found }
    }

    /// Applies an edit and keeps the place in the playlist.
    mutating func update(_ new: PlaylistPlan) {
        defer { plan = new }
        guard new.videos != plan.videos || new.shuffle != plan.shuffle else { return }
        let current = order.indices.contains(index) ? order[index] : nil
        let wanted = Set(new.videos)
        let keptBefore = order.prefix(max(0, index)).filter(wanted.contains).count
        if !new.shuffle { order = new.videos }
        else if plan.shuffle {
            let added = wanted.subtracting(order)
            order.removeAll { !wanted.contains($0) }
            let played = min(order.count, keptBefore + (current.map(wanted.contains) == true ? 1 : 0))
            for video in added { order.insert(video, at: Int.random(in: played...order.count)) }
        } else {
            order = new.videos.shuffled()
            if let current, let position = order.firstIndex(of: current) { order.swapAt(0, position) }
            index = current.map(wanted.contains) == true ? 0 : -1
            return
        }
        index = current.flatMap { order.firstIndex(of: $0) } ?? keptBefore - 1
    }

    /// A new random order that does not start with the video that just played.
    static func reshuffled(_ entries: [UUID], after last: UUID) -> [UUID] {
        var next = entries.shuffled()
        if next.count > 1, next[0] == last { next.swapAt(0, Int.random(in: 1..<next.count)) }
        return next
    }
}

@MainActor
@Observable
final class DisplayCoordinator: NSObject {
    private enum LoadMode { case restore, manual, playlist, automaticPlaylist }

    /// Finds the file and the saved treatment for a Library video. Nil when the video is gone.
    @ObservationIgnored var videoSource: @MainActor (UUID) throws -> (url: URL, treatment: Treatment)? = { _ in nil }

    @ObservationIgnored private let defaults: UserDefaults
    private(set) var assignments: [String: Assignment]
    private(set) var sessions: [String: Playback] = [:]
    @ObservationIgnored private var windows: [String: Presentation] = [:]
    @ObservationIgnored private var pauseTimers: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var changeTimers: [String: Task<Void, Never>] = [:]
    private var pending: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var loadModes: [String: LoadMode] = [:]
    private var playlists: [String: RunningPlaylist] = [:]
    private var screenChanges = 0
    private(set) var errors: [String: String] = [:]
    private(set) var reasons: Set<String> = []
    private(set) var testDisplay: String?
    var screens: [(id: String, screen: NSScreen)] {
        _ = screenChanges
        return NSScreen.screens.compactMap { screen in screen.motionID.map { ($0, screen) } }
    }

    /// "Display 1" and so on. Two monitors of the same model have the same system name.
    var displayNames: [(id: String, name: String)] {
        screens.enumerated().map { ($0.element.id, "Display \($0.offset + 1)") }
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
        case NSApplication.didChangeScreenParametersNotification: screenChanges += 1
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
              videoID: UUID? = nil, keepingPlaylist: Bool = false) {
        if !restoring && !keepingPlaylist { stopPlaylists([id]) }
        cancelLoad(id)
        errors[id] = nil
        loadModes[id] = restoring ? .restore : .manual
        pending[id] = Task {
            defer { if !Task.isCancelled { finishLoad(id) } }
            do {
                try await replacePlayback(url, id: id, treatment: treatment, videoID: videoID, mode: restoring ? .restore : .manual)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                errors[id] = "Couldn’t open " + url.lastPathComponent + ". Choose another video."
            }
        }
    }

    // MARK: Playlists

    func play(_ plan: PlaylistPlan, ids: [String], startingAt first: UUID? = nil) {
        guard !plan.videos.isEmpty else { return }
        for id in ids {
            endPlaylist(id)
            playlists[id] = RunningPlaylist(plan, startingAt: first)
            advancePlaylist(id, by: 1)
        }
    }

    /// Reconnects saved assignments to their playlists. Call before `start()`.
    func resumePlaylists(_ plan: (UUID) -> PlaylistPlan?) {
        for (id, assignment) in assignments {
            guard let playlistID = assignment.playlistID else { continue }
            if let plan = plan(playlistID), !plan.videos.isEmpty {
                playlists[id] = RunningPlaylist(resuming: plan, current: assignment.videoID)
            } else { assignments[id]?.playlistID = nil }
        }
    }

    /// Applies edits from the Library to each display that plays this playlist.
    func updatePlaylist(_ plan: PlaylistPlan) {
        for id in Array(playlists.keys) where playlists[id]?.plan.id == plan.id && playlists[id]?.plan != plan {
            if plan.videos.isEmpty { stopPlaylists([id]); continue }
            playlists[id]?.update(plan)
            scheduleChange(id)
        }
    }

    func playlist(_ id: String) -> PlaylistPlan? { playlists[id]?.plan }

    func displays(playing playlistID: UUID) -> [String] { playlists.filter { $0.value.plan.id == playlistID }.map(\.key) }

    func stepPlaylists(_ ids: [String], by direction: Int) {
        for id in ids where playlists[id] != nil { advancePlaylist(id, by: direction) }
    }

    /// Stops changing videos. The current video keeps looping.
    func stopPlaylists(_ ids: [String]) {
        for id in ids {
            endPlaylist(id)
            assignments[id]?.playlistID = nil
        }
        save()
    }

    private func endPlaylist(_ id: String) {
        playlists[id] = nil
        scheduleChange(id)
        if loadModes[id] == .playlist || loadModes[id] == .automaticPlaylist { cancelLoad(id) }
    }

    private func finishLoad(_ id: String) {
        pending[id] = nil
        loadModes[id] = nil
    }

    private func cancelLoad(_ id: String) {
        pending[id]?.cancel()
        finishLoad(id)
        showCurrent(id)
    }

    /// Brings the current video back when a change stops after the fade out.
    private func showCurrent(_ id: String) {
        guard let window = windows[id], window.layer.opacity < 1 else { return }
        window.fade(to: 1, seconds: 0.3)
        sessions[id]?.setVolume(assignments[id]?.volume ?? 1, over: 0.3)
    }

    private func canAdvancePlaylist(_ id: String) -> Bool {
        reasons.isEmpty && assignments[id]?.paused == false && assignments[id]?.showsSystemWallpaper != true
    }

    /// The fade never takes more than a third of the time that a video is visible.
    private func fadeSeconds(_ plan: PlaylistPlan, _ session: Playback) -> Double {
        min(plan.fade, (plan.interval ?? session.playSeconds) / 3)
    }

    /// Starts, stops or updates the wait for the next video. Only playing time counts.
    private func scheduleChange(_ id: String) {
        changeTimers.removeValue(forKey: id)?.cancel()
        sessions[id]?.onNearEnd(lead: 0, nil)
        guard var running = playlists[id] else { return }
        let now = SuspendingClock.now
        if let resumed = running.resumedAt { running.played += now - resumed }
        let playing = running.started && canAdvancePlaylist(id)
        running.resumedAt = playing ? now : nil
        playlists[id] = running
        guard playing, let session = sessions[id],
              !running.candidates(direction: 1, current: assignments[id]?.videoID).positions.isEmpty else { return }
        let fade = fadeSeconds(running.plan, session)
        if let interval = running.plan.interval {
            let wait = max(.zero, .seconds(interval - fade) - running.played)
            changeTimers[id] = Task {
                do { try await Task.sleep(for: wait, clock: .suspending) } catch { return }
                if pending[id] == nil { advancePlaylist(id, by: 1, automatic: true) }
            }
        } else {
            // Leave time to open the next file before the fade starts.
            session.onNearEnd(lead: fade + min(1, session.playSeconds / 4)) { [weak self, weak session] in
                guard let self, let session, self.sessions[id] === session,
                      self.pending[id] == nil, self.canAdvancePlaylist(id) else { return }
                self.advancePlaylist(id, by: 1, automatic: true)
            }
        }
    }

    private func advancePlaylist(_ id: String, by direction: Int, automatic: Bool = false) {
        guard let running = playlists[id] else { return }
        let (order, positions) = running.candidates(direction: direction, current: assignments[id]?.videoID)
        guard !positions.isEmpty else { return }
        pending[id]?.cancel()
        errors[id] = nil
        loadModes[id] = automatic ? .automaticPlaylist : .playlist
        pending[id] = Task {
            defer { if !Task.isCancelled { finishLoad(id) } }
            for position in positions {
                do {
                    try Task.checkCancellation()
                    guard let clip = try videoSource(order[position]) else { continue }
                    try await replacePlayback(clip.url, id: id, treatment: clip.treatment, videoID: order[position],
                                              mode: automatic ? .automaticPlaylist : .playlist)
                    playlists[id]?.moved(to: order[position], position: position, order: order, from: running.plan)
                    scheduleChange(id)
                    return
                } catch is CancellationError {
                    // A pause stopped this change. A cancelled task leaves the cleanup to its canceller.
                    if !Task.isCancelled { showCurrent(id) }
                    return
                } catch {
                    continue
                }
            }
            guard !Task.isCancelled else { return }
            errors[id] = "Couldn’t open the other playlist videos. Check their files in Library."
            showCurrent(id)
            if sessions[id] == nil { stopPlaylists([id]) } else if running.started {
                // Files on a disconnected disk can come back. Try again after the next wait.
                playlists[id]?.played = .zero
                playlists[id]?.resumedAt = nil
                scheduleChange(id)
            } else { stopPlaylists([id]) }
        }
    }

    /// Fades out the current video. Waits for the end of the video when each video plays once.
    private func leaveCurrent(_ id: String, mode: LoadMode) async throws {
        guard let plan = playlists[id]?.plan, let session = sessions[id], let window = windows[id] else { return }
        var fade = fadeSeconds(plan, session)
        if mode == .playlist { fade = min(fade, 1) }
        else if plan.interval == nil {
            let wait = session.secondsToEnd - fade
            // A large value means that the video already started its next pass.
            if wait > 0, wait < min(1, session.playSeconds / 4) + 0.1 { try await Task.sleep(for: .seconds(wait)) }
        }
        guard fade > 0 else { return }
        window.fade(to: 0, seconds: fade)
        session.setVolume(0, over: fade)
        try await Task.sleep(for: .seconds(fade))
    }

    private func replacePlayback(_ url: URL, id: String, treatment: Treatment, videoID: UUID?, mode: LoadMode) async throws {
        let bookmark = try url.bookmarkData()
        let chosen = mode == .restore ? assignments[id]?.treatment ?? Treatment() : treatment
        let session = try await Playback(url: url, treatment: chosen)
        let presentation: Presentation
        let fromPlaylist = mode == .playlist || mode == .automaticPlaylist
        do {
            guard let screen = screens.first(where: { $0.id == id })?.screen else { throw CancellationError() }
            // Keep the old video on the display until the first frame of the new one is ready.
            presentation = Presentation(screen: screen, playback: session, testWindow: testDisplay == id, hidden: true)
            try await presentation.waitForFirstFrame()
            if fromPlaylist { try await leaveCurrent(id, mode: mode) }
            try Task.checkCancellation()
            guard screens.contains(where: { $0.id == id }),
                  mode != .automaticPlaylist || canAdvancePlaylist(id) else { throw CancellationError() }
        } catch {
            session.stop()
            throw error
        }
        // Read the display settings again in case a control changed during the load.
        let current = assignments[id]
        var assignment = (mode == .restore ? current : nil) ?? Assignment(bookmark: bookmark, name: url.lastPathComponent)
        assignment.bookmark = bookmark
        assignment.treatment = chosen
        if mode != .restore { assignment.videoID = videoID }
        assignment.playlistID = playlists[id]?.plan.id
        if let current {
            assignment.paused = current.paused
            assignment.pauseUntil = current.pauseUntil
            assignment.volume = current.volume
            if mode != .manual { assignment.muted = current.muted }
        }
        let fade = fromPlaylist ? playlists[id].map { fadeSeconds($0.plan, session) } ?? 0 : 0
        if fade > 0 { presentation.setOpacity(0) }
        let oldWindow = windows[id]
        let oldSession = sessions[id]
        presentation.show()
        oldWindow?.close()
        oldSession?.stop()
        assignments[id] = assignment
        sessions[id] = session
        windows[id] = presentation
        playlists[id]?.played = .zero
        playlists[id]?.resumedAt = nil
        applyPolicy(id, session)
        if fade > 0 {
            presentation.fade(to: 1, seconds: fade)
            let volume = session.player.volume
            session.setVolume(0)
            session.setVolume(volume, over: fade)
        }
        save()
    }

    func showSystemWallpaper(_ show: Bool, ids: [String]) {
        for id in ids where assignments[id] != nil {
            assignments[id]?.showsSystemWallpaper = show
            if show {
                cancelLoad(id)
                if playlists[id]?.started == false { stopPlaylists([id]) }
                sessions[id]?.player.pause()
                scheduleChange(id)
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
            playlists[id]?.played = .zero
            playlists[id]?.resumedAt = nil
            scheduleChange(id)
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
        sessions[id]?.setVolume(volume)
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
        if loadModes[id] == .automaticPlaylist && !canAdvancePlaylist(id) { cancelLoad(id) }
        session.setVolume(assignment.volume ?? 1)
        if assignment.showsSystemWallpaper == true || assignment.paused || !reasons.isEmpty { session.player.pause() }
        else { session.player.playImmediately(atRate: Float(session.treatment.speed)) }
        scheduleChange(id)
    }

    private func save() {
        if let data = try? JSONEncoder().encode(assignments) { defaults.set(data, forKey: "assignments.v1") }
    }

    private func release(_ id: String) {
        pauseTimers.removeValue(forKey: id)?.cancel()
        cancelLoad(id)
        if playlists[id]?.started == false { playlists[id] = nil }
        windows.removeValue(forKey: id)?.close()
        sessions.removeValue(forKey: id)?.stop()
        scheduleChange(id)
        if testDisplay == id { testDisplay = nil }
    }

    func stop() {
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        // Keep the saved playlist assignments so the next launch can continue them.
        for id in Array(playlists.keys) { endPlaylist(id) }
        for id in Set(sessions.keys).union(pending.keys) { release(id) }
    }
}
