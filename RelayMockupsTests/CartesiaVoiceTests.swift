import Foundation
import Testing
@testable import RelayMockups

@MainActor struct CartesiaVoiceTests {
    private let now = Date(timeIntervalSince1970: 1_791_763_200)

    private func pass() -> CartesiaPass {
        CartesiaPass(token: "test +/&? token", expires: now.addingTimeInterval(600), voiceID: "daniel",
                     ttsModel: "sonic-3.6-2026-08-27", sttModel: "ink-2", version: "2025-04-16")
    }

    private func body(expires: Date? = nil) throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "enabled": true, "token": pass().token,
            "expires_at": ISO8601DateFormatter().string(from: expires ?? pass().expires),
            "voice_id": "daniel", "tts_model": "sonic-3.6-2026-08-27", "stt_model": "ink-2",
            "cartesia_version": "2025-04-16",
        ])
    }

    private func response(_ status: Int = 200) -> HTTPURLResponse {
        HTTPURLResponse(url: URL(string: "https://example.invalid/api/voice/token")!, statusCode: status,
                        httpVersion: nil, headerFields: nil)!
    }

    @Test func decodesServerPassAndRefreshBoundary() throws {
        let decoded = try JSONDecoder().decode(CartesiaPass.self, from: body())
        #expect(decoded == pass())
        #expect(decoded.isFresh(at: decoded.expires.addingTimeInterval(-61)))
        #expect(!decoded.isFresh(at: decoded.expires.addingTimeInterval(-60)))
        #expect(!decoded.isFresh(at: decoded.expires))
        var json = try #require(JSONSerialization.jsonObject(with: body()) as? [String: Any])
        json["expires_at"] = "2026-10-11T00:10:00.123Z"
        let fractional = try JSONDecoder().decode(CartesiaPass.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(fractional.expires.timeIntervalSince1970 > 0)
        json["expires_at"] = "bad date"
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(CartesiaPass.self, from: JSONSerialization.data(withJSONObject: json))
        }
    }

    @Test func cacheReusesPassUntilSixtySecondsBeforeExpiry() async throws {
        var instant = now
        var requests = 0
        let provider = CartesiaVoice(request: {
            requests += 1
            return (try body(expires: instant.addingTimeInterval(600)), response())
        }, now: { instant })
        let first = await provider.currentPass(timeout: 2)
        #expect(first == pass())
        instant = now.addingTimeInterval(539)
        #expect(await provider.currentPass(timeout: 2) == first)
        #expect(requests == 1)
        instant = now.addingTimeInterval(540)
        let refreshed = await provider.currentPass(timeout: 2)
        #expect(refreshed?.expires == instant.addingTimeInterval(600))
        #expect(requests == 2)
        provider.invalidate()
        _ = await provider.currentPass(timeout: 2)
        #expect(requests == 3)
    }

    @Test func disabledReturnsNilAndConversationUsesApple() async {
        var requests = 0
        let provider = CartesiaVoice(request: {
            requests += 1
            return (Data(#"{"error":"voice_disabled"}"#.utf8), response(503))
        }, now: { now })
        let store = AppStore(usesLiveData: false, persists: false)
        let conversation = VoiceConversation(store: store, day: "2026-10-11", passProvider: provider)
        #expect(await conversation.listeningBackend() == .apple)
        #expect(provider.serverEnabled == false)
        #expect(await provider.currentPass(timeout: 2) == nil)
        #expect(requests == 1)
    }

    @Test func unavailableAndRateLimitedPassesFallBackWithoutRetryStorm() async {
        for status in [429, 502] {
            var requests = 0
            let provider = CartesiaVoice(request: {
                requests += 1
                return (Data(), response(status))
            }, now: { now })
            #expect(await provider.currentPass(timeout: 2) == nil)
            #expect(await provider.currentPass(timeout: 2) == nil)
            #expect(requests == 1)
        }
    }

    @Test func slowPassTimesOutButWarmsNextTurn() async throws {
        let gate = PassGate()
        var requests = 0
        let provider = CartesiaVoice(request: {
            requests += 1
            await gate.wait()
            return (try body(), response())
        }, now: { now })
        #expect(await provider.currentPass(timeout: 0.01) == nil)
        #expect(requests == 1)
        gate.release()
        #expect(await provider.currentPass(timeout: 2) == pass())
        #expect(requests == 1)
    }

    @Test func turnsSocketContainsWireParametersAndEscapesToken() throws {
        let url = try #require(CartesiaVoice.listeningURL(pass: pass()))
        let c = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        let query = Dictionary(uniqueKeysWithValues: (c.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        #expect(c.scheme == "wss" && c.host == "api.cartesia.ai")
        #expect(c.path == "/stt/turns/websocket")
        #expect(query == ["model": "ink-2", "encoding": "pcm_s16le", "sample_rate": "16000", "language": "en",
                          "cartesia_version": pass().version, "access_token": pass().token])
    }

    @Test func invalidationDiscardsAnInflightPass() async throws {
        let gate = PassGate()
        var requests = 0
        let provider = CartesiaVoice(request: {
            requests += 1
            await gate.wait()
            return (try body(), response())
        }, now: { now })
        #expect(await provider.currentPass(timeout: 0.01) == nil)
        provider.invalidate()
        gate.release()
        #expect(await provider.currentPass(timeout: 2) == pass())
        #expect(requests == 2)
    }

    @Test func sonicRequestUsesServerModelAndSettingsChoice() throws {
        for choice: String? in [nil, "cathy", "gemma", "henry"] {
            let request = CartesiaSpeech.request(text: "Hi Milan.", pass: pass(), voiceID: choice)
            let encoded = try JSONSerialization.data(withJSONObject: request)
            let json = try JSONDecoder().decode(JSONValue.self, from: encoded)
            #expect(json["model_id"].string == "sonic-3.6-2026-08-27")
            #expect(json["voice"]["id"].string == (choice ?? "daniel"))
            #expect(json["language"].string == "en")
            #expect(json["output_format"] == .object(["container": .string("raw"), "encoding": .string("pcm_f32le"),
                                                      "sample_rate": .number(24_000)]))
            #expect(json["add_timestamps"] == .bool(true))
            #expect(json["continue"] == .bool(false))
            #expect(!json["context_id"].string.isEmpty)
        }
    }

    @Test func pickerChoicePersistsAndNilFollowsServerDefault() throws {
        let suite = "cartesia-tests-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let catalog = try JSONDecoder().decode(CoachVoiceCatalog.self, from: Data(#"{"enabled":true,"default_voice_id":"daniel","voices":[{"id":"daniel","name":"Daniel","description":"Default voice"},{"id":"cathy","name":"Cathy","description":"Voice sample"}]}"#.utf8))
        let settings = SettingsModel(defaults: defaults)
        #expect(settings.coachVoiceID == nil)
        #expect(catalog.selectedID(choice: settings.coachVoiceID) == "daniel")
        settings.coachVoiceID = "cathy"
        let reloaded = SettingsModel(defaults: defaults)
        #expect(defaults.string(forKey: "coachVoiceID") == "cathy")
        #expect(catalog.selectedID(choice: reloaded.coachVoiceID) == "cathy")
        let request = CartesiaSpeech.request(text: "Hi Milan, this is Cathy.", pass: pass(), voiceID: reloaded.coachVoiceID)
        #expect((request["voice"] as? [String: String])?["id"] == "cathy")
        reloaded.coachVoiceID = nil
        #expect(SettingsModel(defaults: defaults).coachVoiceID == nil)
        #expect(catalog.selectedID(choice: nil) == "daniel")
        let disabled = try JSONDecoder().decode(CoachVoiceCatalog.self, from: Data(#"{"enabled":false,"default_voice_id":null,"voices":[]}"#.utf8))
        #expect(!disabled.enabled && disabled.voices.isEmpty)
    }

    @Test func conversationSelectsInjectedProviderWithoutNetworking() async {
        let fake = FakePassProvider(pass: pass())
        let store = AppStore(usesLiveData: false, persists: false)
        let conversation = VoiceConversation(store: store, day: "2026-10-11", passProvider: fake)
        #expect(await conversation.listeningBackend() == .cartesia(pass()))
        #expect(fake.timeouts == [2])
        fake.pass = nil
        #expect(await conversation.listeningBackend() == .apple)
        #expect(fake.timeouts == [2, 2])
    }

    @Test func interruptedStreamKeepsUnspokenWords() {
        let text = "Hi Milan. Here is the rest."
        #expect(VoiceReplySpeaker.remainingText(text, spokenUTF16: ("Hi Milan." as NSString).length) == "Here is the rest.")
        #expect(VoiceReplySpeaker.remainingText(text, spokenUTF16: 0) == text)
        #expect(VoiceReplySpeaker.remainingText(text, spokenUTF16: (text as NSString).length).isEmpty)
    }

    @Test func tokenUsesNativeOwnerSessionAndCSRFWithoutQueuing() async throws {
        let transport = VoiceRecordingTransport()
        let directory = FileManager.default.temporaryDirectory.appending(path: "cartesia-live-" + UUID().uuidString)
        let live = LiveStore(transport: transport, vault: VoiceTestVault(), connectivity: nil,
                             cacheDirectory: directory, legacyCacheFile: nil, observeLifecycle: false)
        _ = try await live.voiceRequest("token")
        _ = try await live.voiceRequest("voices")
        _ = try await live.voiceRequest("config")
        let requests = await transport.requests
        #expect(requests.map { $0.url?.path } == ["/api/voice/token", "/api/voice/voices", "/api/voice/config"])
        #expect(requests.map(\.httpMethod) == ["POST", "GET", "GET"])
        #expect(requests[0].httpBody == Data("{}".utf8))
        #expect(requests.allSatisfy { $0.value(forHTTPHeaderField: "Cookie") == "nutrition_session=test-session" })
        #expect(requests.allSatisfy { $0.value(forHTTPHeaderField: "x-csrf-token") == "test-csrf" })
        #expect(live.queueItems.isEmpty)
    }
}

@MainActor private final class FakePassProvider: CartesiaPassProviding {
    var pass: CartesiaPass?
    var timeouts: [Double] = []
    init(pass: CartesiaPass?) { self.pass = pass }
    func currentPass(timeout seconds: Double) async -> CartesiaPass? { timeouts.append(seconds); return pass }
    func invalidate() { pass = nil }
}

@MainActor private final class PassGate {
    private var continuation: CheckedContinuation<Void, Never>?
    private var released = false
    func wait() async {
        if released { return }
        await withCheckedContinuation { continuation = $0 }
    }
    func release() { released = true; continuation?.resume(); continuation = nil }
}

private actor VoiceRecordingTransport: HTTPTransport {
    var requests: [URLRequest] = []
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        return (Data(), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}

nonisolated private struct VoiceTestVault: SessionStoring {
    func load() -> Data? { try? JSONEncoder().encode(ServiceSession(cookie: "test-session", csrf: "test-csrf", account: "test")) }
    func save(_ data: Data) throws {}
    func clear() {}
}
