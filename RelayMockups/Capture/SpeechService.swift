import Foundation
import Speech
import AVFoundation
import Observation

/// On-device speech for hold-to-talk. Live partial words, permissions, and a plain reason when it can't listen
/// (the UI then offers typing). Nothing leaves the phone when on-device recognition is available.
@Observable
final class SpeechService {
    enum Problem: Equatable {
        case micDenied, speechDenied, unavailable(String)
        var message: String {
            switch self {
            case .micDenied: return "Microphone access is off for this app. Type it instead, or turn it on in Settings."
            case .speechDenied: return "Speech recognition is off for this app. Type it instead, or turn it on in Settings."
            case .unavailable(let why): return why
            }
        }
    }

    private(set) var isListening = false
    /// Best transcription so far (settled + the word being recognised).
    private(set) var transcript = ""
    /// Rough input level 0…1 for the waveform.
    private(set) var level: Double = 0
    private(set) var problem: Problem?
    private(set) var onDevice = false

    private var engine: SpeechEngine?
    private var finalWaiters: [CheckedContinuation<Void, Never>] = []
    private var gotFinal = false

    /// Asks for microphone and speech permission (first time only). Returns false with `problem` set if either is denied.
    func ensurePermissions() async -> Bool {
        let speech = await SpeechEngine.requestSpeechAuthorization()
        guard speech == .authorized else { problem = .speechDenied; return false }
        let mic = await SpeechEngine.requestMicPermission()
        guard mic else { problem = .micDenied; return false }
        return true
    }

    /// Starts listening. Returns false (with `problem` set) if it can't. `conversation` keeps the audio session in
    /// voice-chat mode (echo cancellation, speaker on) so replies can be spoken between turns without re-arming it.
    func start(conversation: Bool = false) async -> Bool {
        problem = nil
        transcript = ""
        gotFinal = false
        guard await ensurePermissions() else { return false }
        let e = SpeechEngine()
        do {
            try e.start(
                conversation: conversation,
                onText: { [weak self] text, isFinal in
                    Task { @MainActor in self?.receive(text, isFinal: isFinal) }
                },
                onLevel: { [weak self] lv in
                    Task { @MainActor in self?.level = lv }
                },
                onError: { [weak self] in
                    Task { @MainActor in self?.markFinal() }
                })
            engine = e
            onDevice = e.onDevice
            isListening = true
            return true
        } catch {
            problem = .unavailable((error as? SpeechEngine.Failure)?.message ?? "Listening isn't available right now. Type it instead.")
            return false
        }
    }

    /// Stops listening and waits briefly for the final words. Returns the transcript.
    func finish() async -> String {
        guard let e = engine else { return transcript }
        e.endAudio()
        if !gotFinal {
            // Wait for the recogniser's final result, or 0.9 s, whichever comes first.
            let timeout = Task { try? await Task.sleep(for: .milliseconds(900)); self.markFinal() }
            await withCheckedContinuation { c in
                if gotFinal { c.resume() } else { finalWaiters.append(c) }
            }
            timeout.cancel()
        }
        e.cancel()
        engine = nil
        isListening = false
        level = 0
        return transcript.trimmingCharacters(in: .whitespaces)
    }

    func cancel() {
        engine?.cancel()
        engine = nil
        isListening = false
        level = 0
        markFinal()
    }

    private func receive(_ text: String, isFinal: Bool) {
        transcript = text
        if isFinal { markFinal() }
    }

    private func markFinal() {
        gotFinal = true
        let w = finalWaiters; finalWaiters = []
        w.forEach { $0.resume() }
    }
}

/// The audio engine and recogniser, off the main actor (the tap runs on the audio thread).
nonisolated final class SpeechEngine: @unchecked Sendable {
    struct Failure: Error { var message: String }

    private let audio = AVAudioEngine()
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private(set) var onDevice = false

    static func requestSpeechAuthorization() async -> SFSpeechRecognizerAuthorizationStatus {
        let current = SFSpeechRecognizer.authorizationStatus()
        if current != .notDetermined { return current }
        return await withCheckedContinuation { c in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) }
        }
    }

    static func requestMicPermission() async -> Bool {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: return true
        case .denied: return false
        default: return await AVAudioApplication.requestRecordPermission()
        }
    }

    private var conversation = false

    func start(conversation: Bool = false,
               onText: @escaping @Sendable (String, Bool) -> Void,
               onLevel: @escaping @Sendable (Double) -> Void,
               onError: @escaping @Sendable () -> Void) throws {
        guard let recognizer, recognizer.isAvailable else {
            throw Failure(message: "Speech recognition isn't available on this device right now. Type it instead.")
        }
        let session = AVAudioSession.sharedInstance()
        do {
            self.conversation = conversation
            if conversation {
                try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetoothHFP, .duckOthers])
            } else {
                try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            }
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            throw Failure(message: "The microphone is busy. Type it instead.")
        }
        let input = audio.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else {
            throw Failure(message: "No microphone input here. Type it instead.")
        }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true; onDevice = true }
        req.taskHint = .dictation
        request = req

        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            req.append(buffer)
            if let ch = buffer.floatChannelData?[0] {
                let n = Int(buffer.frameLength)
                var sum: Float = 0
                for i in stride(from: 0, to: n, by: 4) { sum += ch[i] * ch[i] }
                let rms = sqrt(sum / Float(max(1, n / 4)))
                onLevel(Double(min(1, rms * 12)))
            }
        }
        audio.prepare()
        do { try audio.start() } catch {
            input.removeTap(onBus: 0)
            throw Failure(message: "Couldn't start the microphone. Type it instead.")
        }
        task = recognizer.recognitionTask(with: req) { result, error in
            if let result { onText(result.bestTranscription.formattedString, result.isFinal) }
            if error != nil { onError() }
        }
    }

    func endAudio() {
        if audio.isRunning {
            audio.stop()
            audio.inputNode.removeTap(onBus: 0)
        }
        request?.endAudio()
    }

    func cancel() {
        endAudio()
        task?.cancel()
        task = nil
        request = nil
        // Voice mode keeps the session up between turns (it speaks next); it deactivates when the conversation ends.
        if !conversation { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    }
}
