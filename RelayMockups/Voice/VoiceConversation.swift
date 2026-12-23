import Foundation
import AVFoundation
import Observation

/// Hands-free voice conversation with Coach, like ChatGPT's voice mode: listen on the phone, notice when you've
/// stopped talking, send the words to the same chat (your ChatGPT sign-in, no extra API), read the answer aloud
/// sentence by sentence as it streams, then listen again. Tap the orb to interrupt or to talk now.
/// Cartesia listens and speaks when available; Apple's speech is the automatic fallback.
@MainActor @Observable
final class VoiceConversation {
    enum Phase: Equatable { case starting, listening, thinking, speaking, paused, failed(String) }

    private(set) var phase: Phase = .starting
    /// What you're saying now (live), then what you said last.
    private(set) var heard = ""
    /// What Coach is saying in this turn (the part spoken so far plus what's queued).
    private(set) var reply = ""
    var level: Double { cartesiaInput?.level ?? speech.level }

    @ObservationIgnored private let speech = SpeechService()
    @ObservationIgnored private let voice: VoiceReplySpeaker
    @ObservationIgnored private let passProvider: any CartesiaPassProviding
    private var cartesiaInput: CartesiaInput?
    @ObservationIgnored private unowned let store: AppStore
    @ObservationIgnored private let day: DayKey
    @ObservationIgnored private var opening: String?
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var interrupted = false

    /// Silence after the last new word that ends your turn.
    nonisolated static let endOfTurn: Duration = .milliseconds(1300)
    /// Nothing said for this long: pause instead of keeping the mic open.
    nonisolated static let idleTimeout: Duration = .seconds(45)

    init(store: AppStore, day: DayKey, opening: String? = nil, passProvider: (any CartesiaPassProviding)? = nil) {
        self.store = store
        self.day = day
        self.opening = opening
        let provider = passProvider ?? store.live?.cartesiaVoice ?? CartesiaVoice(server: nil)
        self.passProvider = provider
        self.voice = VoiceReplySpeaker(provider: provider, voiceID: { [weak store] in store?.settings.coachVoiceID })
    }

    func begin() {
        guard loop == nil else { return }
        if LocalVoice(id: store.settings.coachVoiceID) != nil { KokoroEngine.shared.prewarm() }
        loop = Task { await run() }
    }

    func end() {
        loop?.cancel(); loop = nil
        speech.cancel()
        cartesiaInput?.cancel(); cartesiaInput = nil
        voice.stop()
        KokoroEngine.shared.unload()
        if store.chat.busy { store.chat.stop() }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Orb tap: stop Coach talking and listen; or wake from paused; or end your turn now.
    func tapOrb() {
        switch phase {
        case .speaking, .thinking:
            interrupted = true
            voice.stop()
            if store.chat.busy { store.chat.stop() }
        case .paused, .failed:
            loop?.cancel(); loop = nil
            begin()
        case .listening:
            endTurnNow = true
        case .starting: break
        }
    }

    func pause() {
        loop?.cancel(); loop = nil
        speech.cancel()
        cartesiaInput?.cancel(); cartesiaInput = nil
        voice.stop()
        phase = .paused
    }

    @ObservationIgnored private var endTurnNow = false
    @ObservationIgnored private var appleReply = false

    enum ListeningBackend: Equatable { case apple, cartesia(CartesiaPass) }

    /// The actual selection used by listen(), injectable without microphone access in tests.
    func listeningBackend() async -> ListeningBackend {
        // An on-iPhone voice keeps the whole conversation on the phone: Apple's speech recognition listens too.
        if LocalVoice(id: store.settings.coachVoiceID) != nil, LocalVoice.isInstalled { return .apple }
        if let pass = await passProvider.currentPass(timeout: 2) { return .cartesia(pass) }
        return .apple
    }

    private func run() async {
        if let opening {
            while store.chat.busy && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(100)) }
            guard !Task.isCancelled else { return }
            self.opening = nil // Resume never repeats the opening or sends it a second time.
            await converse(opening, hidden: true)
        }
        while !Task.isCancelled {
            guard let said = await listen() else { return }
            if Task.isCancelled { return }
            if let answer = VoiceText.proposalAnswer(said), let pending = pendingProposal() {
                heard = said
                if answer { store.chat.approve(pending) } else { store.chat.decline(pending) }
                let proposal = store.chat.current?.messages.flatMap(\.blocks).compactMap(\.proposal).first { $0.id == pending }
                await say(answer ? (proposal?.result ?? "Review the approval in the conversation.") : "Okay, I won't.")
                continue
            }
            heard = said
            await converse(said)
        }
    }

    /// Listens until you pause after speaking. nil when cancelled, failed or idle (phase says which).
    private func listen() async -> String? {
        phase = .starting
        interrupted = false
        endTurnNow = false
        appleReply = false
        if case .cartesia(let pass) = await listeningBackend() {
            guard !Task.isCancelled else { return nil }
            let input = CartesiaInput(provider: passProvider)
            cartesiaInput = input
            if await input.start(pass: pass) {
                let said = await listenWithCartesia(input)
                input.cancel()
                if cartesiaInput === input { cartesiaInput = nil }
                if let said { return said }
                if Task.isCancelled || phase == .paused { return nil }
                // A failed socket before any words: start the existing Apple path below.
            } else {
                input.cancel()
                if cartesiaInput === input { cartesiaInput = nil }
            }
        }
        guard !Task.isCancelled else { return nil }
        guard await speech.start(conversation: true) else {
            phase = .failed(speech.problem?.message ?? "Listening isn't available right now.")
            return nil
        }
        guard !Task.isCancelled else { speech.cancel(); return nil }
        phase = .listening
        heard = ""
        let clock = ContinuousClock()
        let opened = clock.now
        var last = ""
        var changed = clock.now
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(120))
            let now = speech.transcript.trimmingCharacters(in: .whitespaces)
            if now != last { last = now; changed = clock.now; heard = now }
            if !last.isEmpty && (endTurnNow || clock.now - changed >= Self.endOfTurn) { break }
            if last.isEmpty && clock.now - opened >= Self.idleTimeout {
                speech.cancel()
                phase = .paused
                return nil
            }
        }
        if Task.isCancelled { speech.cancel(); return nil }
        let text = await speech.finish()
        return text.isEmpty ? last : text
    }

    private func listenWithCartesia(_ input: CartesiaInput) async -> String? {
        phase = .listening
        heard = ""
        let clock = ContinuousClock()
        let opened = clock.now
        var changed = clock.now
        var last = ""
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(120))
            let now = input.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            if now != last { last = now; changed = clock.now; heard = now }
            // Like Delphi, preserve words received before a failure instead of throwing away the turn.
            if input.failed { appleReply = true; return last.isEmpty ? nil : last }
            if !last.isEmpty && (input.endedTurn || endTurnNow || clock.now - changed >= Self.endOfTurn) { break }
            if last.isEmpty && clock.now - opened >= Self.idleTimeout {
                phase = .paused
                return nil
            }
        }
        guard !Task.isCancelled else { return nil }
        let text = await input.finish()
        if input.failed { appleReply = true }
        return text.isEmpty ? last : text
    }

    /// Sends your words to Coach and speaks the reply as it streams in.
    private func converse(_ said: String, hidden: Bool = false) async {
        voice.beginReply(appleOnly: appleReply)
        phase = .thinking
        reply = ""
        store.chat.ltOpenDay(day)
        let before = store.chat.current?.messages.last?.id
        if hidden { store.chat.mode = .freshStart; store.chat.startHidden(said) }
        else { store.chat.send(said) }
        var spoken = 0
        var replyID: UUID?
        while !Task.isCancelled && !interrupted {
            try? await Task.sleep(for: .milliseconds(150))
            if replyID == nil, let last = store.chat.current?.messages.last, last.role == .assistant, !last.hidden, last.id != before { replyID = last.id }
            guard let id = replyID, let message = store.chat.current?.messages.first(where: { $0.id == id && !$0.hidden }) else {
                if !store.chat.busy { break } else { continue }
            }
            let done = !store.chat.busy
            let text = VoiceText.speakable(message.text)
            let ready = done ? text.count : VoiceText.lastSentenceEnd(in: text, from: spoken)
            if ready > spoken {
                let start = text.index(text.startIndex, offsetBy: spoken), end = text.index(text.startIndex, offsetBy: ready)
                let chunk = String(text[start..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
                spoken = ready
                reply = String(text[..<end])
                if !chunk.isEmpty { phase = .speaking; voice.enqueue(chunk) }
            }
            if done {
                if let note = VoiceText.screenNote(message) { phase = .speaking; voice.enqueue(note); reply += " " + note }
                if message.status == .error, let e = message.error { phase = .speaking; voice.enqueue(e); reply = e }
                break
            }
        }
        await voice.waitUntilDone { [weak self] in self?.interrupted == true || Task.isCancelled }
    }

    private func say(_ text: String) async {
        voice.beginReply(appleOnly: appleReply)
        phase = .speaking
        reply = text
        voice.enqueue(text)
        await voice.waitUntilDone { [weak self] in self?.interrupted == true || Task.isCancelled }
    }

    private func pendingProposal() -> UUID? {
        guard let last = store.chat.ltMessages(on: day).last(where: { $0.role == .assistant }) else { return nil }
        return last.blocks.compactMap { $0.proposal }.last { $0.status == .pending }?.id
    }
}

/// The iPhone's own voice (the best installed English one), one utterance per sentence.
@MainActor
final class VoiceSpeaker: NSObject, AVSpeechSynthesizerDelegate {
    private let synth = AVSpeechSynthesizer()
    private var queued = 0
    private let voice: AVSpeechSynthesisVoice? = {
        let english = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == "en-US" || $0.language == "en-CA" }
        return english.first { $0.quality == .premium } ?? english.first { $0.quality == .enhanced }
            ?? AVSpeechSynthesisVoice(language: "en-US")
    }()

    override init() {
        super.init()
        synth.delegate = self
        synth.usesApplicationAudioSession = true
    }

    func enqueue(_ text: String) {
        let u = AVSpeechUtterance(string: text)
        u.voice = voice
        u.rate = AVSpeechUtteranceDefaultSpeechRate * 1.04
        u.postUtteranceDelay = 0.05
        queued += 1
        synth.speak(u)
    }

    func stop() {
        synth.stopSpeaking(at: .immediate)
        queued = 0
    }

    var isDone: Bool { queued <= 0 && !synth.isSpeaking }

    func waitUntilDone(orStop stop: @escaping () -> Bool) async {
        while !isDone {
            if stop() { self.stop(); return }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.queued = max(0, self.queued - 1) }
    }
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.queued = max(0, self.queued - 1) }
    }
}

/// Turning chat text into something worth hearing.
enum VoiceText {
    /// Markdown and symbols read badly aloud: drop emphasis, headings, bullets, links and code marks.
    nonisolated static func speakable(_ text: String) -> String {
        var s = text
        s = s.replacingOccurrences(of: #"\[([^\]]+)\]\([^)]+\)"#, with: "$1", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(?m)^\s{0,3}#{1,6}\s*"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(?m)^\s*([-*•]|\d+[.)])\s+"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"[*_`]{1,3}"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "→", with: " to ")
        s = s.replacingOccurrences(of: "≈", with: "about ")
        s = s.replacingOccurrences(of: #"\n{2,}"#, with: "\n", options: .regularExpression)
        return s
    }

    /// End of the last complete sentence after `from` (character offset), or `from` when none is complete yet.
    nonisolated static func lastSentenceEnd(in text: String, from: Int) -> Int {
        let chars = Array(text)
        var end = from
        var i = max(from, 0)
        while i < chars.count {
            let c = chars[i]
            let next = i + 1 < chars.count ? chars[i + 1] : nil
            if (c == "." || c == "!" || c == "?" || c == "\n"), let n = next, n == " " || n == "\n" {
                // "1.5" or "e.g." mid-number aren't sentence ends; a space or newline after the mark is.
                end = i + 1
            }
            i += 1
        }
        return end
    }

    /// Spoken yes / no to a waiting proposal. nil when it's something else.
    nonisolated static func proposalAnswer(_ said: String) -> Bool? {
        let s = said.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        let yes = ["yes", "yeah", "yep", "approve", "approve it", "do it", "go ahead", "sure", "ok", "okay", "yes please", "sounds good"]
        let no = ["no", "nope", "not now", "don't", "dont", "cancel", "no thanks", "skip it", "decline"]
        if yes.contains(s) { return true }
        if no.contains(s) { return false }
        return nil
    }

    /// When the answer has things to look at or approve, say so once at the end.
    @MainActor static func screenNote(_ message: ChatMessage) -> String? {
        let pending = message.blocks.contains { $0.proposal?.status == .pending && $0.proposal?.autoSave != true }
        if pending { return "It needs your OK. Say yes, or approve it on screen." }
        let visual = message.blocks.contains { $0.proposal == nil }
        return visual ? "I've put it on screen too." : nil
    }
}
