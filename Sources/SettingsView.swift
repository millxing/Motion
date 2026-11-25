import SwiftUI
import ServiceManagement

enum MotionInfo {
    static let website = URL(string: "https://entangledparticles.xyz/")!
    static var version: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "Development"
        guard let build = info?["CFBundleVersion"] as? String else { return version }
        return "\(version) (\(build))"
    }
}

struct SettingsView: View {
    let coordinator: DisplayCoordinator
    @AppStorage("managedImports") private var managed = false
    @AppStorage("restoreOnLaunch") private var restore = true
    @AppStorage("pauseLowPower") private var lowPower = true
    @AppStorage("qualityProfile") private var quality = "Balanced"
    @State private var login = SMAppService.mainApp.status == .enabled
    @State private var message = ""
    @State private var diagnostics = ""

    var body: some View {
        TabView {
            Form {
                Toggle("Open Motion at login", isOn: Binding(get: { login }, set: { enabled in
                    Task {
                        do {
                            if enabled { try SMAppService.mainApp.register() } else { try await SMAppService.mainApp.unregister() }
                            if SMAppService.mainApp.status == .requiresApproval { message = "Allow Motion in System Settings → Login Items." }
                        } catch { message = error.localizedDescription }
                        login = SMAppService.mainApp.status == .enabled
                    }
                }))
                Toggle("Restore wallpapers at launch", isOn: $restore)
                Toggle("Copy library imports into Motion", isOn: $managed)
            }.tabItem { Label("General", systemImage: "gearshape") }
            Form {
                Toggle("Pause in Low Power Mode", isOn: $lowPower).onChange(of: lowPower) { coordinator.refreshPower() }
                Picker("Playback quality", selection: $quality) {
                    ForEach(["Efficiency","Balanced","Maximum"], id: \.self) { Text($0) }
                }
                Text("Source: original video. No optimized versions are available.").foregroundStyle(.secondary)
            }.tabItem { Label("Playback", systemImage: "play.rectangle") }
            Form {
                Text(diagnostics).textSelection(.enabled)
                Button("Refresh") { refresh() }
                Button("Clear Thumbnail Cache") {
                    do {
                        if FileManager.default.fileExists(atPath: MediaFiles.cache.path) {
                            try FileManager.default.removeItem(at: MediaFiles.cache)
                        }
                        refresh()
                    } catch { message = error.localizedDescription }
                }
            }.tabItem { Label("Diagnostics", systemImage: "waveform.path.ecg") }
        }.formStyle(.grouped)
        .safeAreaInset(edge: .bottom) {
            HStack {
                Text("Motion \(MotionInfo.version)").foregroundStyle(.secondary)
                Spacer()
                Link(MotionInfo.website.host()!, destination: MotionInfo.website)
            }.font(.callout).padding(.top, 8)
        }
        .padding().frame(minWidth: 440, minHeight: 300)
        .onAppear { refresh() }
        .alert("Motion", isPresented: Binding(get: { !message.isEmpty }, set: { if !$0 { message = "" } })) {
            Button("OK") { message = "" }
        } message: { Text(message) }
    }

    private func refresh() {
        var rows = coordinator.screens.enumerated().map { i, entry in
            let session = coordinator.sessions[entry.id]
            let backend = session?.treatment.usesFilters == true ? "Core Image composition" : "AVPlayerLayer"
            return "Display \(i + 1) · \(entry.screen.localizedName) · \(Int(entry.screen.frame.width)) × \(Int(entry.screen.frame.height)) pt\n" +
            (session.map { "\($0.player.rate == 0 ? "Paused" : "Playing") · \(backend) · \($0.looper.loopCount) loops" } ?? "No active video")
        }
        let files = (try? FileManager.default.contentsOfDirectory(at: MediaFiles.cache, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        let bytes = files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        rows.append("Thumbnail cache · " + ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file))
        diagnostics = rows.joined(separator: "\n\n")
    }
}
