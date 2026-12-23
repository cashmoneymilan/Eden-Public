import SwiftUI
import AVFoundation

nonisolated struct CoachVoiceOption: Identifiable, Decodable, Equatable, Sendable {
    let id: String
    let name: String
    let description: String
}

nonisolated struct CoachVoiceCatalog: Decodable, Sendable {
    let enabled: Bool
    let defaultVoiceID: String?
    let voices: [CoachVoiceOption]

    private enum CodingKeys: String, CodingKey {
        case enabled, voices
        case defaultVoiceID = "default_voice_id"
    }

    func selectedID(choice: String?) -> String? { choice ?? defaultVoiceID }
}

/// Uses Settings' existing Panel, Rule, typography and checkmark treatment.
struct CoachVoicePicker: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @State private var catalog: CoachVoiceCatalog?
    @State private var loading = true
    @State private var preview: CartesiaSpeech?
    @State private var previewTask: Task<Void, Never>?
    @State private var previewID: UUID?
    @State private var sampleUnavailable = false
    @State private var localPreview: KokoroSpeaker?

    static var caption: String {
        LocalVoice.isInstalled
            ? "Heart and Michael speak from your iPhone and work offline. Cartesia's voices need a connection. If a voice can't play, your iPhone's own voice takes over."
            : "Eden listens and speaks with Cartesia, like Relay. If it's unavailable, your iPhone's own voice takes over."
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                DetailHeader(title: "Eden's voice", subtitle: "Choose the voice you hear").appear()
                if LocalVoice.isInstalled {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeader(title: "On your iPhone", detail: "free, offline")
                        Panel(padding: 16) {
                            ForEach(Array(LocalVoice.allCases.enumerated()), id: \.element.id) { index, voice in
                                localRow(voice, selected: store.settings.coachVoiceID == voice.id)
                                if index < LocalVoice.allCases.count - 1 { Rule() }
                            }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 10) {
                    if LocalVoice.isInstalled { SectionHeader(title: "Cartesia", detail: "needs a connection") }
                    Panel(padding: 16) {
                        if loading {
                            HStack(spacing: 10) {
                                BrailleSpinner(size: 13)
                                Text("Loading voices…").font(typeScale.secondary).foregroundStyle(look.mute)
                            }
                            .padding(.vertical, 6)
                        } else if let catalog, catalog.enabled, !catalog.voices.isEmpty {
                            ForEach(Array(catalog.voices.enumerated()), id: \.element.id) { index, voice in
                                voiceRow(voice, selected: catalog.selectedID(choice: store.settings.coachVoiceID) == voice.id)
                                if index < catalog.voices.count - 1 { Rule() }
                            }
                        } else {
                            Text("Using your iPhone's voice").font(typeScale.body).foregroundStyle(look.ink)
                                .padding(.vertical, 9)
                        }
                    }
                    Text(Self.caption).font(typeScale.caption).foregroundStyle(look.faint).padding(.horizontal, 4)
                    if sampleUnavailable {
                        Text("Couldn't play the sample. Try again later.")
                            .font(typeScale.caption).foregroundStyle(look.faint).padding(.horizontal, 4)
                    }
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .background(SheetBackground().ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .onDisappear { stopPreview() }
    }

    private func localRow(_ voice: LocalVoice, selected: Bool) -> some View {
        row(name: voice.name, description: voice.description, selected: selected) {
            store.settings.coachVoiceID = voice.id
            playLocalSample(voice)
        }
    }

    private func voiceRow(_ voice: CoachVoiceOption, selected: Bool) -> some View {
        row(name: voice.name, description: voice.description, selected: selected) {
            store.settings.coachVoiceID = voice.id
            playSample(voice)
        }
    }

    private func row(name: String, description: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(typeScale.body).foregroundStyle(look.ink)
                    Text(description).font(typeScale.caption).foregroundStyle(look.mute)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                if selected {
                    Image(systemName: "checkmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(look.accentInk)
                }
            }
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityHint(description + " Tap to choose and hear a sample.")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func load() async {
        defer { loading = false }
        guard let live = store.live else { return }
        do {
            let (data, response) = try await live.voiceRequest("voices")
            guard !Task.isCancelled, response.statusCode == 200 else { return }
            catalog = try JSONDecoder().decode(CoachVoiceCatalog.self, from: data)
        } catch { catalog = nil }
    }

    private func playSample(_ voice: CoachVoiceOption) {
        stopPreview()
        sampleUnavailable = false
        let id = UUID()
        previewID = id
        previewTask = Task {
            guard let pass = await store.live?.cartesiaVoice.currentPass(timeout: 2),
                  !Task.isCancelled, previewID == id else {
                if !Task.isCancelled, previewID == id { sampleUnavailable = true }
                return
            }
            let speech = CartesiaSpeech()
            preview = speech
            speech.speak("Hi, this is \(voice.name).", pass: pass, voiceID: voice.id,
                         onUnauthorized: { store.live?.cartesiaVoice.invalidate() }, onProgress: { _ in }, onEnd: { outcome in
                guard previewID == id else { return }
                preview = nil
                sampleUnavailable = outcome == .failedBeforeAudio || outcome == .failedDuringAudio
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            })
        }
    }

    private func playLocalSample(_ voice: LocalVoice) {
        stopPreview()
        sampleUnavailable = false
        let id = UUID()
        previewID = id
        let speaker = KokoroSpeaker(voice: voice)
        localPreview = speaker
        speaker.enqueue("Hi, I'm \(voice.name). You got just under seven hours last night, so not bad.")
        previewTask = Task {
            await speaker.waitUntilDone { Task.isCancelled }
            guard !Task.isCancelled, previewID == id else { return }
            sampleUnavailable = speaker.failed
            localPreview = nil
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    private func stopPreview() {
        let wasPlaying = preview != nil || localPreview != nil
        localPreview?.stop(); localPreview = nil
        previewID = nil
        previewTask?.cancel(); previewTask = nil
        preview?.stop(); preview = nil
        if wasPlaying { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    }
}
