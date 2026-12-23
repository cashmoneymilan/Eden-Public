import AVFoundation
import Foundation
import os
#if canImport(KokoroSwift)
import KokoroSwift
import MLX

#endif

/// Coach voices that run on the iPhone itself (Kokoro, Apache-licensed). Settings stores them in `coachVoiceID`
/// as "kokoro.<voice>", next to Cartesia's IDs. The model files live in `Voice/KokoroModel/` (git-ignored;
/// `scripts/fetch-kokoro.sh` downloads them). Without them, or on the simulator, the iPhone's own voice speaks.
nonisolated enum LocalVoice: String, CaseIterable, Sendable, Identifiable {
    case heart = "af_heart"
    case michael = "am_michael"

    static let prefix = "kokoro."
    var id: String { Self.prefix + rawValue }
    var name: String { self == .heart ? "Heart" : "Michael" }
    var description: String {
        self == .heart ? "Warm, American. Runs on your iPhone, works offline." : "Steady, American. Runs on your iPhone, works offline."
    }

    init?(id: String?) {
        guard let id, id.hasPrefix(Self.prefix), let v = LocalVoice(rawValue: String(id.dropFirst(Self.prefix.count))) else { return nil }
        self = v
    }

    /// The model is in the app and this device can run it (MLX needs a real GPU, so never the simulator).
    static var isInstalled: Bool {
        #if targetEnvironment(simulator) || !canImport(KokoroSwift)
        return false
        #else
        return Bundle.main.url(forResource: "kokoro-v1_0", withExtension: "safetensors") != nil
            && Bundle.main.url(forResource: "coach-voices", withExtension: "npz") != nil
        #endif
    }
}

nonisolated enum KokoroError: Error { case notInstalled, failed }

/// Owns the Kokoro model. Every call runs on one serial queue: the model isn't thread-safe, and one
/// generation at a time keeps memory flat. Loads on first use (a second or two), stays warm until `unload()`.
nonisolated final class KokoroEngine: @unchecked Sendable {
    static let shared = KokoroEngine()
    static let sampleRate = 24_000.0
    private let queue = DispatchQueue(label: "life.kokoro", qos: .userInitiated)
    #if canImport(KokoroSwift)
    private var tts: KokoroTTS?
    private var voices: [String: MLXArray] = [:]
    #endif

    /// Load ahead of the first reply, e.g. when voice mode opens.
    func prewarm() {
        guard LocalVoice.isInstalled else { return }
        queue.async { _ = self.loadIfNeeded() }
    }

    func unload() {
        queue.async {
            #if canImport(KokoroSwift)
            self.tts = nil
            self.voices = [:]
            #endif
        }
    }

    func synthesize(_ text: String, voice: LocalVoice) async throws -> [Float] {
        guard LocalVoice.isInstalled else { throw KokoroError.notInstalled }
        return try await withCheckedThrowingContinuation { c in
            queue.async { c.resume(with: Result { try self.generate(text, voice: voice) }) }
        }
    }

    private func loadIfNeeded() -> Bool {
        #if canImport(KokoroSwift)
        if tts != nil { return true }
        guard let model = Bundle.main.url(forResource: "kokoro-v1_0", withExtension: "safetensors"),
              let pack = Bundle.main.url(forResource: "coach-voices", withExtension: "npz") else { return false }
        let start = Date()
        voices = KokoroTTS.loadVoices(from: pack) ?? [:]
        tts = KokoroTTS(modelPath: model, g2p: .misaki)
        #if DEBUG
        Logger(subsystem: "Life", category: "voice").debug("kokoro loaded ms=\(Int(Date().timeIntervalSince(start) * 1000))")
        #endif
        return true
        #else
        return false
        #endif
    }

    private func generate(_ text: String, voice: LocalVoice) throws -> [Float] {
        #if canImport(KokoroSwift)
        guard loadIfNeeded(), let tts, let style = voices[voice.rawValue + ".npy"] ?? voices[voice.rawValue] else {
            throw KokoroError.notInstalled
        }
        let (samples, _) = try tts.generateAudio(voice: style, language: .enUS, text: text, speed: 1.0)
        guard !samples.isEmpty else { throw KokoroError.failed }
        return samples
        #else
        throw KokoroError.notInstalled
        #endif
    }

    /// Kokoro takes up to ~510 phonemes per pass; keep each piece to a sentence or a clause.
    static func pieces(_ text: String, limit: Int = 220) -> [String] {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return [] }
        guard t.count > limit else { return [t] }
        var out: [String] = []
        var current = ""
        for word in t.split(separator: " ", omittingEmptySubsequences: true) {
            let w = String(word)
            if !current.isEmpty, current.count + 1 + w.count > limit {
                out.append(current); current = w
            } else {
                current = current.isEmpty ? w : current + " " + w
            }
            // Prefer breaking after a clause once the piece is a decent length.
            if current.count > limit / 2, let last = w.last, ",;:.!?".contains(last) {
                out.append(current); current = ""
            }
        }
        if !current.isEmpty { out.append(current) }
        return out
    }
}

/// Speaks queued text with a Kokoro voice. The next piece generates while the current one plays.
/// Same shape as `VoiceSpeaker` (enqueue / stop / isDone); on failure, `takeUnspoken()` hands back
/// what wasn't heard so the iPhone's voice can finish it.
@MainActor
final class KokoroSpeaker {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: KokoroEngine.sampleRate, channels: 1, interleaved: false)!
    private var pending: [String] = []
    private var generating: Task<Void, Never>?
    private var scheduled = 0
    private var played = 0
    private var started = false
    private var generation = 0
    private var unspoken: [String] = []
    private(set) var failed = false
    var voice: LocalVoice

    init(voice: LocalVoice) {
        self.voice = voice
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
    }

    var isDone: Bool { pending.isEmpty && generating == nil && played >= scheduled }

    func enqueue(_ text: String) {
        guard !failed else { unspoken.append(text); return }
        pending.append(contentsOf: KokoroEngine.pieces(text))
        pump()
    }

    func takeUnspoken() -> [String] {
        defer { unspoken = [] }
        return unspoken
    }

    func stop() {
        generation += 1
        generating?.cancel(); generating = nil
        pending.removeAll()
        player.stop()
        engine.stop()
        started = false
        scheduled = 0; played = 0
    }

    func waitUntilDone(orStop stop: @escaping () -> Bool) async {
        while !isDone {
            if stop() { self.stop(); return }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    private func pump() {
        guard generating == nil, !pending.isEmpty else { return }
        let piece = pending.removeFirst()
        let stamp = generation
        let voice = voice
        generating = Task {
            let result: [Float]?
            do { result = try await KokoroEngine.shared.synthesize(piece, voice: voice) } catch { result = nil }
            guard generation == stamp, !Task.isCancelled else { return }
            generating = nil
            if let result, play(result) {
                pump()
            } else {
                failed = true
                unspoken = [piece] + pending
                pending.removeAll()
            }
        }
    }

    private func play(_ samples: [Float]) -> Bool {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)) else { return false }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { src in
            if let base = src.baseAddress, let dst = buffer.floatChannelData?[0] { memcpy(dst, base, samples.count * 4) }
        }
        if !started {
            #if os(iOS)
            do {
                let audio = AVAudioSession.sharedInstance()
                try audio.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
                try audio.setActive(true)
            } catch { return false }
            #endif
            do { try engine.start() } catch { return false }
            started = true
        }
        scheduled += 1
        let stamp = generation
        player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.generation == stamp else { return }
                self.played += 1
            }
        }
        if !player.isPlaying { player.play() }
        return true
    }
}
