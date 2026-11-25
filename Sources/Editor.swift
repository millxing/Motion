import SwiftUI
import AVFoundation

struct PreviewCanvas: NSViewRepresentable {
    let session: Playback
    var pixels: CGSize
    func makeNSView(context: Context) -> VideoCanvas { VideoCanvas(session) }
    func updateNSView(_ view: VideoCanvas, context: Context) { view.targetPixels = pixels }
}

struct Editor: View {
    let media: Media
    let apply: (Treatment, String?) throws -> Void
    @State private var displayID: String?
    private var display: NSScreen? { NSScreen.screens.first { $0.motionID == displayID } ?? NSScreen.screens.first }
    private var pixels: CGSize {
        guard let display else { return CGSize(width: 1920, height: 1080) }
        return CGSize(width: display.frame.width * display.backingScaleFactor, height: display.frame.height * display.backingScaleFactor)
    }
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Treatment
    @State private var preview: Playback?
    @State private var error = ""
    @State private var position = 0.0
    @State private var seeking = false

    init(media: Media, apply: @escaping (Treatment, String?) throws -> Void) {
        self.media = media
        self.apply = apply
        _displayID = State(initialValue: NSScreen.screens.first?.motionID)
        _draft = State(initialValue: media.treatment)
    }

    var body: some View {
        VStack(alignment: .leading) {
            Text(media.name).font(.title2)
            Picker("Preview display", selection: $displayID) {
                ForEach(Array(NSScreen.screens.enumerated()), id: \.offset) { i, screen in
                    Text("Display \(i+1) · \(screen.localizedName)").tag(screen.motionID)
                }
            }
            Group {
                if let preview { PreviewCanvas(session: preview, pixels: pixels).id(ObjectIdentifier(preview)) }
                else { Rectangle().fill(.black) }
            }.aspectRatio(pixels.width / pixels.height, contentMode: .fit).frame(maxHeight: 280)
            Slider(value: $position, in: 0...max(media.duration, 0.1), onEditingChanged: { editing in
                seeking = editing
                if !editing { preview?.player.seek(to: CMTime(seconds: position, preferredTimescale: 600)) }
            }).accessibilityLabel("Preview playhead")
            ScrollView {
                Form {
                    LabeledContent("Start (seconds)") { TextField("Start", value: $draft.start, format: .number) }
                    Slider(value: $draft.start, in: 0...max(0.001, (draft.end ?? media.duration) - min(0.1, media.duration))).accessibilityLabel("Trim start")
                    LabeledContent("End (seconds)") { TextField("End", value: Binding(get: { draft.end ?? media.duration }, set: { draft.end = $0 }), format: .number) }
                    Slider(value: Binding(get: { draft.end ?? media.duration }, set: { draft.end = $0 }),
                           in: min(media.duration - 0.001, max(0, draft.start) + 0.1)...media.duration).accessibilityLabel("Trim end")
                    Picker("Scale", selection: $draft.scale) { ForEach(["Fill","Fit","Stretch","Original"], id: \.self) { Text($0) } }
                    control("Zoom", $draft.zoom, 1...4)
                    control("Horizontal position", $draft.horizontal, -1...1)
                    control("Vertical position", $draft.vertical, -1...1)
                    control("Dim", $draft.dim, 0...1)
                    control("Brightness", $draft.brightness, -1...1)
                    control("Contrast", $draft.contrast, 0...2)
                    control("Saturation", $draft.saturation, 0...2)
                    control("Blur", $draft.blur, 0...20)
                    control("Speed", $draft.speed, 0.25...2)
                }.formStyle(.grouped)
            }
            if !error.isEmpty { Text(error).foregroundStyle(.red) }
            HStack {
                Button("Reset") { draft = Treatment() }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Apply") {
                    do {
                        _ = try draft.range(duration: media.duration)
                        try apply(draft, display?.motionID)
                        dismiss()
                    } catch { self.error = error.localizedDescription }
                }.keyboardShortcut(.defaultAction)
            }
        }
        .padding().frame(minWidth: 480, idealWidth: 560, minHeight: 540, idealHeight: 720)
        .task(id: draft) {
            do {
                try await Task.sleep(for: .milliseconds(180))
                let next = try await Playback(url: media.url(), treatment: draft)
                guard !Task.isCancelled else { next.stop(); return }
                preview?.stop()
                preview = next
                next.player.playImmediately(atRate: Float(draft.speed))
                error = ""
                while !Task.isCancelled {
                    if !seeking { position = max(0, next.player.currentTime().seconds) }
                    try await Task.sleep(for: .milliseconds(200))
                }
            } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
        }
        .onDisappear { preview?.stop(); preview = nil }
    }

    private func control(_ name: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        LabeledContent(name) {
            Slider(value: value, in: range).accessibilityLabel(name)
            Text(value.wrappedValue, format: .number.precision(.fractionLength(2))).monospacedDigit().frame(width: 40)
        }
    }
}
