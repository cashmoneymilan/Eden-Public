import AVFoundation
import Foundation
import Observation
import os

// Ported from Delphi: short-lived passes, Ink turns, and streamed Sonic PCM with word timestamps.
// Only status codes, byte counts and timings reach DEBUG logs. Passes are memory-only.
nonisolated private func voiceLog(_ event: StaticString, status: Int = 0, bytes: Int = 0, since: Date = Date()) {
    #if DEBUG
    let elapsed = Int(Date().timeIntervalSince(since) * 1000)
    Logger(subsystem: "Life", category: "voice").debug("\(event.description, privacy: .public) status=\(status) bytes=\(bytes) ms=\(elapsed)")
    #endif
}

nonisolated struct CartesiaPass: Decodable, Sendable, Equatable {
    let token: String
    let expires: Date
    let voiceID: String
    let ttsModel: String
    let sttModel: String
    let version: String

    init(token: String, expires: Date, voiceID: String, ttsModel: String, sttModel: String, version: String) {
        self.token = token; self.expires = expires; self.voiceID = voiceID
        self.ttsModel = ttsModel; self.sttModel = sttModel; self.version = version
    }

    private enum CodingKeys: String, CodingKey {
        case token, enabled
        case expires = "expires_at", voiceID = "voice_id", ttsModel = "tts_model"
        case sttModel = "stt_model", version = "cartesia_version"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard try c.decode(Bool.self, forKey: .enabled) else {
            throw DecodingError.dataCorruptedError(forKey: .enabled, in: c, debugDescription: "Voice is disabled")
        }
        token = try c.decode(String.self, forKey: .token)
        voiceID = try c.decode(String.self, forKey: .voiceID)
        ttsModel = try c.decode(String.self, forKey: .ttsModel)
        sttModel = try c.decode(String.self, forKey: .sttModel)
        version = try c.decode(String.self, forKey: .version)
        let raw = try c.decode(String.self, forKey: .expires)
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let fractional = iso.date(from: raw)
        iso.formatOptions = [.withInternetDateTime]
        guard let date = fractional ?? iso.date(from: raw), !token.isEmpty, !voiceID.isEmpty,
              !ttsModel.isEmpty, !sttModel.isEmpty, !version.isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .expires, in: c, debugDescription: "Invalid voice pass")
        }
        expires = date
    }

    func isFresh(at now: Date = Date()) -> Bool { expires.timeIntervalSince(now) > 60 }
}

@MainActor protocol CartesiaPassProviding: AnyObject {
    func currentPass(timeout seconds: Double) async -> CartesiaPass?
    func invalidate()
}

@MainActor final class CartesiaVoice: CartesiaPassProviding {
    private let request: () async throws -> (Data, HTTPURLResponse)
    private let available: () -> Bool
    private let now: () -> Date
    private var pass: CartesiaPass?
    private var quietUntil = Date.distantPast
    private var inflight: Task<CartesiaPass?, Never>?
    private var generation = 0
    private(set) var serverEnabled: Bool?

    init(server: LiveStore?) {
        request = { [weak server] in
            guard let server else { throw ServiceFailure(status: 503, message: "Voice unavailable") }
            return try await server.voiceRequest("token")
        }
        available = { [weak server] in
            guard let server else { return false }
            return server.signedIn && !server.needsSignIn && !server.visualAudit
        }
        now = { Date() }
    }

    /// Injection keeps cache/timeout tests offline, through the same fetch path as production.
    init(request: @escaping () async throws -> (Data, HTTPURLResponse), now: @escaping () -> Date = { Date() }) {
        self.request = request; self.now = now; self.available = { true }
    }

    func currentPass(timeout seconds: Double = 2) async -> CartesiaPass? {
        guard !Task.isCancelled else { return nil }
        guard available() else { invalidate(); return nil }
        if let pass, pass.isFresh(at: now()) { return pass }
        guard now() >= quietUntil else { return nil }
        let requestedGeneration = generation
        let task: Task<CartesiaPass?, Never>
        if let inflight { task = inflight }
        else {
            let stamp = generation
            task = Task { await self.fetch(generation: stamp) }
            inflight = task
        }
        // As in Delphi, a slow fetch may finish and warm the cache for the next turn.
        let result = await Self.race(task, seconds: seconds)
        guard available(), generation == requestedGeneration, !Task.isCancelled else { return nil }
        return result
    }

    func invalidate() {
        generation += 1
        pass = nil
        inflight?.cancel(); inflight = nil
    }

    private func fetch(generation stamp: Int) async -> CartesiaPass? {
        defer { if generation == stamp { inflight = nil } }
        let started = Date()
        do {
            let (data, response) = try await request()
            guard generation == stamp, !Task.isCancelled else { return nil }
            switch response.statusCode {
            case 200:
                let decoded = try JSONDecoder().decode(CartesiaPass.self, from: data)
                guard decoded.isFresh(at: now()) else { return nil }
                pass = decoded; serverEnabled = true
                voiceLog("pass received", status: 200, since: started)
                return decoded
            case 503:
                serverEnabled = false
                quietUntil = now().addingTimeInterval(600)
            default:
                quietUntil = now().addingTimeInterval(response.statusCode == 429 ? 300 : 60)
            }
            voiceLog("pass unavailable", status: response.statusCode, since: started)
        } catch {
            guard generation == stamp, !Task.isCancelled else { return nil }
            quietUntil = now().addingTimeInterval(20)
            voiceLog("pass failed", status: (error as NSError).code, since: started)
        }
        return nil
    }

    private static func race(_ task: Task<CartesiaPass?, Never>, seconds: Double) async -> CartesiaPass? {
        let waiter = PassWaiter()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { c in
                waiter.install(c)
                Task { waiter.resolve(await task.value) }
                Task {
                    try? await Task.sleep(for: .seconds(max(0, seconds)))
                    waiter.resolve(nil)
                }
            }
        } onCancel: { waiter.resolve(nil) }
    }

    nonisolated static func listeningURL(pass: CartesiaPass) -> URL? {
        let turns = pass.sttModel.hasPrefix("ink-2") || pass.sttModel == "ink-preview"
        return socketURL(path: turns ? "/stt/turns/websocket" : "/stt/websocket", pass: pass, query: [
            URLQueryItem(name: "model", value: pass.sttModel),
            URLQueryItem(name: "encoding", value: "pcm_s16le"),
            URLQueryItem(name: "sample_rate", value: "16000"),
            URLQueryItem(name: "language", value: "en"),
        ])
    }

    nonisolated static func socketURL(path: String, pass: CartesiaPass, query: [URLQueryItem]) -> URL? {
        var c = URLComponents(string: "wss://api.cartesia.ai")
        c?.path = path
        c?.queryItems = query + [URLQueryItem(name: "cartesia_version", value: pass.version),
                                 URLQueryItem(name: "access_token", value: pass.token)]
        return c?.url
    }

    nonisolated static let socketSession: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 30
        c.waitsForConnectivity = false
        return URLSession(configuration: c)
    }()
}

/// A timeout/cancellation can win even before the continuation is installed.
nonisolated private final class PassWaiter: Sendable {
    private struct State {
        var resolved = false
        var result: CartesiaPass?
        var continuation: CheckedContinuation<CartesiaPass?, Never>?
    }
    private let state = OSAllocatedUnfairLock(initialState: State())
    func install(_ c: CheckedContinuation<CartesiaPass?, Never>) {
        state.withLock {
            if $0.resolved { c.resume(returning: $0.result) }
            else { $0.continuation = c }
        }
    }
    func resolve(_ result: CartesiaPass?) {
        state.withLock {
            guard !$0.resolved else { return }
            $0.resolved = true; $0.result = result
            $0.continuation?.resume(returning: result); $0.continuation = nil
        }
    }
}

// MARK: Speech to text

/// One streaming recognition session on Cartesia (Ink-2 with turn detection, or Ink-Whisper). Fed from the dictation
/// audio tap; reports the transcript so far. Thread-safe: `feed` runs on the audio thread, everything else on main.
nonisolated final class CartesiaListener: @unchecked Sendable {
    enum Event: Sendable {
        /// Words settled so far (all turns) and the newest still-forming part.
        case transcript(committed: String, tail: String)
        /// Cartesia thinks the turn ended (true), or that he kept talking (false).
        case endOfTurn(Bool)
        /// The socket failed; `heardAnything` says whether any words arrived first.
        case failed(status: Int, heardAnything: Bool)
        case connected
    }

    static let sampleRate: Double = 16_000
    private let lock = NSLock()
    private let task: URLSessionWebSocketTask
    private let turns: Bool
    private let onEvent: @Sendable (Event) -> Void
    private let target = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: CartesiaListener.sampleRate, channels: 1, interleaved: true)!
    private var converter: AVAudioConverter?
    private var converterFrom: AVAudioFormat?
    private var pending = Data()
    private var closed = false
    private var lastFailureStatus: Int?
    var failureStatus: Int? { lock.withLock { lastFailureStatus } }
    // Transcript state (receive loop).
    private var committedTurns: [String] = []
    private var current = ""
    private var heard = false
    private var finished: CheckedContinuation<Void, Never>?
    private(set) var bytesSent = 0
    private let started = Date()

    init?(pass: CartesiaPass, onEvent: @escaping @Sendable (Event) -> Void) {
        let turns = pass.sttModel.hasPrefix("ink-2") || pass.sttModel == "ink-preview"
        guard let url = CartesiaVoice.listeningURL(pass: pass) else { return nil }
        self.turns = turns
        self.onEvent = onEvent
        task = CartesiaVoice.socketSession.webSocketTask(with: url)
        task.maximumMessageSize = 1 << 20
    }

    func start() {
        voiceLog("stt connecting")
        task.resume()
        receive()
    }

    /// Audio thread: convert to 16 kHz mono PCM16 and send in ~100 ms chunks.
    func feed(_ buffer: AVAudioPCMBuffer) {
        guard !lock.withLock({ closed }), let data = convert(buffer) else { return }
        let chunk: Data? = lock.withLock {
            guard !closed else { return nil }
            pending.append(data)
            guard pending.count >= 3_200 else { return nil }
            defer { pending.removeAll(keepingCapacity: true) }
            bytesSent += pending.count
            return pending
        }
        if let chunk { send(.data(chunk)) }
    }

    /// Flushes and waits (up to `seconds`) for the last words. Returns the final transcript.
    func finish(seconds: Double = 1.6) async -> String {
        let rest: Data = lock.withLock {
            defer { pending.removeAll() }
            return pending
        }
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            let alreadyDone = lock.withLock { () -> Bool in
                if closed { return true }
                finished = c
                return false
            }
            if alreadyDone { c.resume(); return }
            if !rest.isEmpty { send(.data(rest)) }
            send(.string(turns ? #"{"type":"close"}"# : "finalize"))
            DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { [weak self] in self?.resumeFinish() }
        }
        let text = lock.withLock { (committedTurns + [current]).filter { !$0.isEmpty }.joined(separator: " ") }
        cancel()
        voiceLog("stt finished", bytes: lock.withLock { bytesSent }, since: started)
        return Self.tidy(text)
    }

    func cancel() {
        lock.withLock { closed = true }
        task.cancel(with: .normalClosure, reason: nil)
        resumeFinish()
    }

    private func resumeFinish() {
        let c: CheckedContinuation<Void, Never>? = lock.withLock { defer { finished = nil }; return finished }
        c?.resume()
    }

    private func send(_ m: URLSessionWebSocketTask.Message) {
        task.send(m) { [weak self] error in
            guard let self, let error else { return }
            let wasClosed = self.lock.withLock { self.closed }
            if !wasClosed { self.fail(self.status(error)) }
        }
    }

    private func receive() {
        task.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let error):
                let wasClosed = self.lock.withLock { self.closed }
                if !wasClosed { self.fail(self.status(error)) }
                self.resumeFinish()
            case .success(let message):
                if case .string(let s) = message { self.handle(s) }
                if !self.lock.withLock({ self.closed }) { self.receive() }
            }
        }
    }

    private func handle(_ s: String) {
        guard let json = try? JSONSerialization.jsonObject(with: Data(s.utf8)) as? [String: Any],
              let type = json["type"] as? String else { return }
        switch type {
        case "connected":
            voiceLog("stt connected", since: started)
            onEvent(.connected)
        case "turn.start", "turn.update":
            update(current: json["transcript"] as? String ?? "")
            if type == "turn.update" { onEvent(.endOfTurn(false)) }
        case "turn.eager_end":
            update(current: json["transcript"] as? String ?? "")
        case "turn.resume":
            onEvent(.endOfTurn(false))
        case "turn.end":
            let text = (json["transcript"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            lock.withLock {
                if !text.isEmpty { committedTurns.append(text) }
                current = ""
            }
            publish()
            onEvent(.endOfTurn(true))
        case "transcript":
            // Ink-Whisper: final chunks are deltas to append; a non-final one is the segment in progress.
            let text = json["text"] as? String ?? ""
            if json["is_final"] as? Bool == true {
                lock.withLock {
                    let t = text.trimmingCharacters(in: .whitespaces)
                    if !t.isEmpty { committedTurns.append(t) }
                    current = ""
                }
                publish()
            } else {
                update(current: text)
            }
        case "flush_done", "done":
            resumeFinish()
        case "error":
            fail(json["status_code"] as? Int ?? Int(json["error_code"] as? String ?? "") ?? 0)
        default:
            break
        }
    }

    private func update(current text: String) {
        lock.withLock { current = text.trimmingCharacters(in: .whitespaces) }
        publish()
    }

    private func publish() {
        let (all, heardNow) = lock.withLock { () -> (String, Bool) in
            let all = (committedTurns + [current]).filter { !$0.isEmpty }.joined(separator: " ")
            if !all.isEmpty { heard = true }
            return (all, heard)
        }
        guard heardNow else { return }
        // Ink only emits words it's confident about; the newest word is the "still arriving" tail.
        let text = Self.tidy(all)
        if let r = text.range(of: " ", options: .backwards) {
            onEvent(.transcript(committed: String(text[..<r.lowerBound]), tail: String(text[r.upperBound...])))
        } else {
            onEvent(.transcript(committed: "", tail: text))
        }
    }

    private func status(_ error: Error) -> Int {
        (task.response as? HTTPURLResponse)?.statusCode == 401 ? 401 : (error as NSError).code
    }

    private func fail(_ status: Int) {
        let (already, heardAnything) = lock.withLock { () -> (Bool, Bool) in
            defer { if !closed { lastFailureStatus = status }; closed = true }
            return (closed, heard)
        }
        guard !already else { return }
        voiceLog("stt failed", status: status, bytes: lock.withLock { bytesSent }, since: started)
        task.cancel(with: .goingAway, reason: nil)
        onEvent(.failed(status: status, heardAnything: heardAnything))
        resumeFinish()
    }

    private func convert(_ buffer: AVAudioPCMBuffer) -> Data? {
        if converterFrom != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: target)
            converterFrom = buffer.format
        }
        guard let converter else { return nil }
        let ratio = target.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up) + 32)
        guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return nil }
        var supplied = false
        var error: NSError?
        let status = converter.convert(to: out, error: &error) { _, inputStatus in
            if supplied { inputStatus.pointee = .noDataNow; return nil }
            supplied = true
            inputStatus.pointee = .haveData
            return buffer
        }
        guard status != .error, out.frameLength > 0, let ch = out.int16ChannelData else { return nil }
        return Data(bytes: ch[0], count: Int(out.frameLength) * 2)
    }

    static func tidy(_ s: String) -> String {
        s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

// MARK: Text to speech

/// Speaks one chunk with Cartesia Sonic. Word completion timestamps locate the unspoken tail on failure.
@MainActor
final class CartesiaSpeech {
    enum Outcome: Equatable { case finished, cancelled, failedBeforeAudio, failedDuringAudio }

    private let sampleRate: Double = 24_000
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format: AVAudioFormat
    private var socket: URLSessionWebSocketTask?
    private var text = ""
    /// Word completion times (s) and where each word ends in `text` (UTF-16).
    private var wordEnds: [(Double, Int)] = []
    private var searchFrom = 0
    private var scheduled = 0
    private var played = 0
    private var bufferedFrames: AVAudioFramePosition = 0
    private var started = false
    private var generationDone = false
    private var ended = false
    private var progressTask: Task<Void, Never>?
    private var watchdog: Task<Void, Never>?
    private let t0 = Date()
    private var onProgress: (Int) -> Void = { _ in }
    private var onEnd: (Outcome) -> Void = { _ in }
    private var onUnauthorized: () -> Void = {}
    private var lastMessage = Date()

    init() {
        format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 24_000, channels: 1, interleaved: false)!
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
    }

    /// The caller supplies the Settings choice (or a preview ID); nil uses the server's default.
    func speak(_ text: String, pass: CartesiaPass, voiceID: String? = nil, onUnauthorized: @escaping () -> Void, onProgress: @escaping (Int) -> Void, onEnd: @escaping (Outcome) -> Void) {
        self.text = text
        self.onProgress = onProgress
        self.onEnd = onEnd
        self.onUnauthorized = onUnauthorized
        guard let url = CartesiaVoice.socketURL(path: "/tts/websocket", pass: pass, query: []) else { end(.failedBeforeAudio); return }
        let socket = CartesiaVoice.socketSession.webSocketTask(with: url)
        socket.maximumMessageSize = 4 << 20
        self.socket = socket
        socket.resume()
        let request = Self.request(text: text, pass: pass, voiceID: voiceID)
        guard let body = try? JSONSerialization.data(withJSONObject: request), let json = String(data: body, encoding: .utf8) else {
            end(.failedBeforeAudio); return
        }
        voiceLog("tts start")
        socket.send(.string(json)) { [weak self] error in
            guard let error else { return }
            let code = (error as NSError).code
            Task { @MainActor in self?.socketFailed(code) }
        }
        receive()
        // No audio within 4 s: give up so Apple's voice can say it instead.
        watchdog = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                guard let self, !self.ended else { return }
                if (!self.started && Date().timeIntervalSince(self.t0) >= 4)
                    || (!self.generationDone && Date().timeIntervalSince(self.lastMessage) >= 8) {
                    self.fail(-1001)
                    return
                }
            }
        }
    }

    static func request(text: String, pass: CartesiaPass, voiceID: String?) -> [String: Any] {
        [
            "model_id": pass.ttsModel,
            "transcript": text,
            "voice": ["id": voiceID ?? pass.voiceID],
            "language": "en",
            "context_id": UUID().uuidString,
            "output_format": ["container": "raw", "encoding": "pcm_f32le", "sample_rate": 24_000],
            "add_timestamps": true,
            "continue": false,
        ]
    }

    func stop() {
        guard !ended else { return }
        end(.cancelled)
    }

    private func receive() {
        socket?.receive { [weak self] result in
            Task { @MainActor in
                guard let self, !self.ended, !self.generationDone else { return }
                switch result {
                case .failure(let error):
                    self.socketFailed((error as NSError).code)
                case .success(let message):
                    self.lastMessage = Date()
                    if case .string(let s) = message { self.handle(s) }
                    if !self.ended && !self.generationDone { self.receive() }
                }
            }
        }
    }

    private func handle(_ s: String) {
        guard let json = try? JSONSerialization.jsonObject(with: Data(s.utf8)) as? [String: Any],
              let type = json["type"] as? String else { return }
        switch type {
        case "chunk":
            if let b64 = json["data"] as? String, let data = Data(base64Encoded: b64) { schedule(data) }
            if json["done"] as? Bool == true { generationFinished() }
        case "timestamps":
            if let w = json["word_timestamps"] as? [String: Any], let words = w["words"] as? [String],
               let ends = w["end"] as? [Double] {
                for (word, end) in zip(words, ends) { addWord(word, end: end) }
            }
        case "done":
            generationFinished()
        case "error":
            let status = json["status_code"] as? Int ?? Int(json["error_code"] as? String ?? "") ?? 0
            if status == 401 { onUnauthorized() }
            fail(status)
        default:
            break
        }
    }

    private func addWord(_ word: String, end: Double) {
        let ns = text as NSString
        let r = ns.range(of: word, options: [.caseInsensitive], range: NSRange(location: searchFrom, length: ns.length - searchFrom))
        guard r.location != NSNotFound else { return }
        searchFrom = r.location + r.length
        wordEnds.append((end, searchFrom))
    }

    private func schedule(_ data: Data) {
        let frames = data.count / 4
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)) else { return }
        buffer.frameLength = AVAudioFrameCount(frames)
        data.withUnsafeBytes { raw in
            if let src = raw.baseAddress, let dst = buffer.floatChannelData?[0] { memcpy(dst, src, frames * 4) }
        }
        scheduled += 1
        bufferedFrames += AVAudioFramePosition(frames)
        player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in self?.bufferPlayed() }
        }
        // Start once ~0.25 s is buffered, so a slow network doesn't stutter the first words.
        if !started, Double(bufferedFrames) / sampleRate >= 0.25 { startPlayback() }
    }

    private func startPlayback() {
        guard !started, !ended else { return }
        #if os(iOS)
        do {
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try audio.setActive(true)
        } catch {
            fail((error as NSError).code)
            return
        }
        #endif
        do {
            try engine.start()
        } catch {
            fail((error as NSError).code)
            return
        }
        started = true
        player.play()
        voiceLog("tts first audio", since: t0)
        progressTask = Task { [weak self] in
            while let self, !self.ended, !Task.isCancelled {
                self.reportProgress()
                try? await Task.sleep(for: .milliseconds(60))
            }
        }
    }

    private func reportProgress() {
        guard let node = player.lastRenderTime, let t = player.playerTime(forNodeTime: node) else { return }
        let seconds = Double(t.sampleTime) / t.sampleRate
        if let last = wordEnds.last(where: { $0.0 <= seconds }) { onProgress(last.1) }
    }

    private func generationFinished() {
        guard !generationDone else { return }
        generationDone = true
        // The server may close as soon as generation ends, while queued audio is still playing.
        socket?.cancel(with: .normalClosure, reason: nil)
        socket = nil
        if !started {
            if scheduled == 0 { fail(0); return }
            startPlayback()
        }
        checkDone()
    }

    private func bufferPlayed() {
        played += 1
        checkDone()
    }

    private func checkDone() {
        guard generationDone, started, played >= scheduled, !ended else { return }
        voiceLog("tts finished", since: t0)
        onProgress((text as NSString).length)
        end(.finished)
    }

    private func socketFailed(_ code: Int) {
        if (socket?.response as? HTTPURLResponse)?.statusCode == 401 { onUnauthorized() }
        fail(code)
    }

    private func fail(_ code: Int) {
        guard !ended else { return }
        voiceLog("tts failed", status: code)
        reportProgress()
        end(started ? .failedDuringAudio : .failedBeforeAudio)
    }

    private func end(_ outcome: Outcome) {
        guard !ended else { return }
        ended = true
        watchdog?.cancel()
        progressTask?.cancel()
        socket?.cancel(with: .normalClosure, reason: nil)
        socket = nil
        player.stop()
        engine.stop()
        onEnd(outcome)
    }
}

/// Voice mode's microphone only; hold-to-talk's SpeechService remains Apple's path.
@MainActor @Observable final class CartesiaInput {
    private(set) var transcript = ""
    private(set) var level: Double = 0
    private(set) var endedTurn = false
    private(set) var failed = false
    @ObservationIgnored private var listener: CartesiaListener?
    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var watchdog: Task<Void, Never>?
    @ObservationIgnored private var connected = false
    @ObservationIgnored private var receivedAudio = false
    @ObservationIgnored private var active = false
    @ObservationIgnored private var firstEnergy: Date?
    @ObservationIgnored private let provider: any CartesiaPassProviding

    init(provider: any CartesiaPassProviding) { self.provider = provider }

    func start(pass: CartesiaPass) async -> Bool {
        guard await SpeechEngine.requestMicPermission(), !Task.isCancelled else { return false }
        guard let listener = CartesiaListener(pass: pass, onEvent: { [weak self] event in
            Task { @MainActor in self?.receive(event) }
        }) else { return false }
        self.listener = listener
        active = true
        let engine = AVAudioEngine()
        do {
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetoothHFP, .duckOthers])
            try audio.setActive(true, options: .notifyOthersOnDeactivation)
            let input = engine.inputNode
            var format = input.outputFormat(forBus: 0)
            if format.channelCount == 0 || format.sampleRate == 0 { format = input.inputFormat(forBus: 0) }
            guard format.channelCount > 0, format.sampleRate > 0 else { cancel(); return false }
            input.installTap(onBus: 0, bufferSize: 1024, format: format, block: Self.tap(listener) { [weak self] level in
                Task { @MainActor in
                    guard let self, self.active else { return }
                    self.level = level; self.receivedAudio = true
                    if level > 0.12, self.firstEnergy == nil { self.firstEnergy = Date() }
                }
            })
            self.engine = engine
            listener.start()
            engine.prepare()
            try engine.start()
            watchdog = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
                guard let self, self.active else { return }
                if !self.connected || !self.receivedAudio { self.failed = true; return }
                // A connected socket that never transcribes speech must also fall back.
                while self.active && !Task.isCancelled {
                    if let first = self.firstEnergy, self.transcript.isEmpty, Date().timeIntervalSince(first) >= 5 {
                        self.failed = true; return
                    }
                    do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                }
            }
            return true
        } catch {
            voiceLog("microphone failed", status: (error as NSError).code)
            cancel()
            return false
        }
    }

    private func receive(_ event: CartesiaListener.Event) {
        guard active else { return }
        switch event {
        case .connected: connected = true
        case .transcript(let committed, let tail):
            transcript = [committed, tail].filter { !$0.isEmpty }.joined(separator: " ")
        case .endOfTurn(let ended): endedTurn = ended
        case .failed(let status, _):
            if status == 401 { provider.invalidate() }
            failed = true
        }
    }

    func finish() async -> String {
        stopMicrophone()
        let finishing = listener
        let text = await finishing?.finish() ?? transcript
        // A final flush can fail before its main-actor event is delivered. Handle it before cleanup.
        if let status = finishing?.failureStatus {
            if !failed, status == 401 { provider.invalidate() }
            failed = true
        }
        cancel()
        return text.isEmpty ? transcript : text
    }

    func cancel() {
        active = false
        stopMicrophone()
        listener?.cancel(); listener = nil
    }

    private func stopMicrophone() {
        watchdog?.cancel(); watchdog = nil
        if let engine {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        engine = nil; level = 0
    }

    /// Construct the tap off the main actor, as in Delphi; it runs on the audio thread.
    nonisolated private static func tap(_ listener: CartesiaListener, onLevel: @escaping @Sendable (Double) -> Void) -> AVAudioNodeTapBlock {
        { buffer, _ in
            listener.feed(buffer)
            guard let ch = buffer.floatChannelData?[0] else { return }
            let n = Int(buffer.frameLength)
            var sum: Float = 0
            for i in stride(from: 0, to: n, by: 4) { sum += ch[i] * ch[i] }
            onLevel(Double(min(1, sqrt(sum / Float(max(1, n / 4))) * 12)))
        }
    }
}

/// Serial speech queue: replies can keep streaming into the chat while Sonic plays their first sentences.
@MainActor final class VoiceReplySpeaker {
    private let provider: any CartesiaPassProviding
    private let voiceID: () -> String?
    private let apple = VoiceSpeaker()
    private var sonic: CartesiaSpeech?
    private var kokoro: KokoroSpeaker?
    private var local: LocalVoice?
    private var queue: [String] = []
    private var worker: Task<Void, Never>?
    private var generation = 0
    private var pass: CartesiaPass?
    private var selectedBackend = false
    private var appleOnly = false

    init(provider: any CartesiaPassProviding, voiceID: @escaping () -> String?) {
        self.provider = provider; self.voiceID = voiceID
    }

    func beginReply(appleOnly: Bool = false) {
        stop()
        pass = nil; local = nil
        // A voice on the iPhone needs no network, so a failed Cartesia listen doesn't hand the reply to Apple's voice.
        let onPhone = LocalVoice(id: voiceID()) != nil && LocalVoice.isInstalled
        selectedBackend = appleOnly && !onPhone; self.appleOnly = appleOnly && !onPhone
    }

    func enqueue(_ text: String) {
        queue.append(text)
        guard worker == nil else { return }
        let stamp = generation
        worker = Task {
            defer { if generation == stamp { worker = nil } }
            if !selectedBackend, let chosen = LocalVoice(id: voiceID()), LocalVoice.isInstalled {
                // A voice on the iPhone: no pass needed, Cartesia stays out of it.
                local = chosen
                selectedBackend = true
            }
            if !selectedBackend {
                pass = await provider.currentPass(timeout: 2)
                guard !Task.isCancelled, generation == stamp else { return }
                selectedBackend = true
                appleOnly = pass == nil
            }
            while !queue.isEmpty && !Task.isCancelled && generation == stamp {
                let text = queue.removeFirst()
                if !appleOnly, let local {
                    let speaker = kokoro ?? KokoroSpeaker(voice: local)
                    kokoro = speaker
                    speaker.voice = local
                    speaker.enqueue(text)
                    // Keep taking new sentences while it plays, so the next one generates under the current.
                    while queue.isEmpty && !speaker.isDone && !speaker.failed {
                        guard !Task.isCancelled, generation == stamp else { return }
                        try? await Task.sleep(for: .milliseconds(80))
                    }
                    guard !Task.isCancelled, generation == stamp else { return }
                    if speaker.failed {
                        appleOnly = true
                        for rest in speaker.takeUnspoken() + queue { apple.enqueue(rest) }
                        queue.removeAll()
                    } else { continue }
                } else if !appleOnly, let pass {
                    let speech = CartesiaSpeech()
                    sonic = speech
                    var spoken = 0
                    let outcome = await withCheckedContinuation { c in
                        speech.speak(text, pass: pass, voiceID: voiceID(), onUnauthorized: { [provider] in provider.invalidate() },
                                     onProgress: { spoken = $0 }, onEnd: { c.resume(returning: $0) })
                    }
                    guard !Task.isCancelled, generation == stamp else { return }
                    sonic = nil
                    switch outcome {
                    case .finished: continue
                    case .cancelled: return
                    case .failedBeforeAudio:
                        appleOnly = true
                        apple.enqueue(text)
                    case .failedDuringAudio:
                        appleOnly = true
                        let remaining = Self.remainingText(text, spokenUTF16: spoken)
                        if !remaining.isEmpty { apple.enqueue(remaining) }
                    }
                } else { apple.enqueue(text) }
                // stop() already stopped this generation's audio. A cancelled old worker must never
                // stop a new utterance after the user has resumed the conversation.
                while !apple.isDone {
                    guard !Task.isCancelled, generation == stamp else { return }
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
        }
    }

    /// Timestamps use UTF-16 offsets. With no timestamps, repeat the current chunk rather than omit unheard words.
    static func remainingText(_ text: String, spokenUTF16: Int) -> String {
        let ns = text as NSString
        return ns.substring(from: min(max(0, spokenUTF16), ns.length)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func waitUntilDone(orStop stop: @escaping () -> Bool) async {
        let stamp = generation
        while worker != nil && generation == stamp {
            if stop() || Task.isCancelled { self.stop(); return }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    func stop() {
        generation += 1
        worker?.cancel(); worker = nil
        queue.removeAll()
        sonic?.stop(); sonic = nil
        kokoro?.stop(); kokoro = nil
        apple.stop()
    }
}
