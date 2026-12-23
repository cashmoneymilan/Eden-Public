import Foundation
import Observation

/// Runs one streamed Responses turn. The real one is `ChatGPTConnection`; DEBUG builds also have a clearly
/// labelled canned transport for screenshots (`DemoTransport`).
@MainActor
protocol ChatTransport: AnyObject {
    /// What the sheet shows under "Eden" ("ChatGPT · gpt-6-sol").
    var label: String { get }
    var model: String? { get }
    func runTurn(_ body: Data, onDelta: @escaping @MainActor (String) -> Void) async throws -> ResponseTurn
    /// Same turn, also reporting each function call as soon as its name and arguments are known (streaming skeletons).
    func runTurn(_ body: Data, onDelta: @escaping @MainActor (String) -> Void,
                 onToolCall: @escaping @MainActor (FunctionCallItem) -> Void) async throws -> ResponseTurn
}

extension ChatTransport {
    /// Transports without early tool-call events: the tool loop announces the calls once the turn returns.
    func runTurn(_ body: Data, onDelta: @escaping @MainActor (String) -> Void,
                 onToolCall: @escaping @MainActor (FunctionCallItem) -> Void) async throws -> ResponseTurn {
        try await runTurn(body, onDelta: onDelta)
    }
}

/// "Sign in with ChatGPT" for the prototype's Coach: the user's ChatGPT plan pays for Coach's model use.
/// Official SIWC flow (OAuth PKCE + state + nonce, loopback redirect, ID token verified against OpenAI's keys).
/// Tokens live only in this iPhone's Keychain under the prototype's own service, shared by Life A and B.
/// There is no API key and no pay-as-you-go fallback anywhere.
@MainActor @Observable
final class ChatGPTConnection: ChatTransport {
    static let config = SIWCConfig(agentNameHint: "Life Prototype",
                                   keychainService: "com.milan.life.proto.siwc",
                                   dummyCallbackScheme: "life-proto-siwc")
    private static let modelKey = "proto.chatgpt.model"
    private static let consentKey = "proto.chatgpt.planUsageConsent.v1"

    private(set) var account: SIWCAccount?
    private(set) var models: [SIWCModel] = []
    private(set) var busy = false
    private(set) var loadingModels = false
    /// A plain-language problem to show in Settings / Coach. Never contains tokens.
    private(set) var issue: String?
    var selectedModel: String? {
        didSet { UserDefaults.standard.set(selectedModel, forKey: Self.modelKey) }
    }
    /// the user agreed to the plan-usage explanation before the first sign-in.
    var consented: Bool {
        didSet { UserDefaults.standard.set(consented, forKey: Self.consentKey) }
    }
    @ObservationIgnored private let client: SIWCClient

    init() {
        client = SIWCClient(config: Self.config, presenter: WebAuthPresenter(dummyScheme: Self.config.dummyCallbackScheme))
        consented = UserDefaults.standard.bool(forKey: Self.consentKey)
        selectedModel = UserDefaults.standard.string(forKey: Self.modelKey)
        // Screenshot launches never touch the Keychain or the network.
        guard !LaunchArgs.has("--engine-demo") else { return }
        account = client.restoredAccount()
        // The active ChatEngine loads models only when it selects this transport.
    }

    /// Signed in and allowed to use plan usage.
    var isConnected: Bool { account?.planUsageEnabled == true }
    /// The model Coach uses: the one the user picked if the account still lists it, else the first listed.
    var model: String? {
        guard isConnected else { return nil }
        if let s = selectedModel, models.isEmpty || models.contains(where: { $0.slug == s }) { return s }
        return models.first?.slug
    }
    var modelName: String? {
        guard let m = model else { return nil }
        return models.first { $0.slug == m }?.displayName ?? m
    }
    var label: String { "ChatGPT" + (modelName.map { " · \($0)" } ?? "") }

    func connect() async {
        guard !busy, consented else { return }
        busy = true; issue = nil
        defer { busy = false }
        do {
            account = try await client.signIn().account
            await loadModels()
        } catch {
            account = client.restoredAccount()
            if error != .userCancelled { issue = Self.message(error) }
        }
    }

    func loadModels() async {
        loadingModels = true
        defer { loadingModels = false }
        do {
            let list = try await client.listModels()
            models = list
            if list.isEmpty { issue = "ChatGPT didn't list any models Life can use with this account." }
            else {
                if selectedModel == nil || !list.contains(where: { $0.slug == selectedModel }) { selectedModel = list.first?.slug }
                issue = nil
            }
            account = client.restoredAccount()
        } catch {
            account = client.restoredAccount()
            issue = Self.message(error)
        }
    }

    /// Revokes the refresh token, then deletes the stored credentials from the Keychain.
    func disconnect() async {
        busy = true
        defer { busy = false }
        let result = await client.signOut()
        account = nil
        models = []
        selectedModel = nil
        issue = result.revocationError.map { _ in "Disconnected on this iPhone. ChatGPT may still list Life Prototype under connected apps until you remove it there." }
    }

    func runTurn(_ body: Data, onDelta: @escaping @MainActor (String) -> Void) async throws -> ResponseTurn {
        try await runTurn(body, onDelta: onDelta, onToolCall: { _ in })
    }

    func runTurn(_ body: Data, onDelta: @escaping @MainActor (String) -> Void,
                 onToolCall: @escaping @MainActor (FunctionCallItem) -> Void) async throws -> ResponseTurn {
        do { return try await client.runTurn(body: body, onDelta: onDelta, onFunctionCall: onToolCall) }
        catch {
            switch error {
            case .invalidUser, .reauthenticationRequired, .notSignedIn, .planUsageScopeNotGranted: account = client.restoredAccount()
            default: break
            }
            throw error
        }
    }

    // MARK: Messages

    static let usageLimitMessage = "You've reached your ChatGPT plan's usage limit, so Eden can't answer right now. Check usage in ChatGPT's settings or try later. Nothing was charged and nothing was saved."

    /// Plain-language text for a sign-in or model error. Never includes tokens.
    static func message(_ error: SIWCError) -> String {
        switch error {
        case .userCancelled: return "Sign-in was cancelled."
        case .callbackTimeout: return "Sign-in took too long and was stopped. Try again."
        case .stateMismatch: return "The sign-in reply didn't match this attempt, so Life ignored it. Try again."
        case .authorizationDenied(let e, _): return "ChatGPT didn't allow the sign-in (\(e)). Try again."
        case .missingAuthorizationCode, .missingIssuedClientId: return "ChatGPT's sign-in reply was incomplete. Try again."
        case .loopbackUnavailable: return "Life couldn't start its sign-in listener on this iPhone. Close other apps that are signing in to ChatGPT and try again."
        case .presentationFailed: return "Couldn't open the ChatGPT sign-in page. Try again."
        case .idTokenInvalid: return "ChatGPT's sign-in reply failed a security check, so Life didn't use it."
        case .planUsageScopeNotGranted: return "ChatGPT didn't grant plan usage. Connect again and allow Life Prototype to use your plan."
        case .tokenEndpoint(let s, _, _): return "ChatGPT sign-in failed at the last step (\(s)). Try again."
        case .reauthenticationRequired, .notSignedIn, .invalidUser: return "ChatGPT needs you to sign in again. Open Settings → ChatGPT."
        case .usageLimitExceeded: return usageLimitMessage
        case .usageUnavailable: return "ChatGPT plan usage is unavailable right now. Try again later."
        case .userNotEligible: return "This ChatGPT account can't share its plan with apps like Life."
        case .unsupportedCapability: return "ChatGPT refused part of this request with plan usage."
        case .admissionDetail(let s, let d): return "ChatGPT rejected the request (\(s)): \(d.prefix(160))"
        case .api(let s, let c, let m): return "ChatGPT returned an error\(s.map { " (\($0))" } ?? "")\(c.map { ": \($0)" } ?? "")\(m.map { ". \($0.prefix(160))" } ?? "")."
        case .streamEndedWithoutCompletion: return "ChatGPT's answer was cut off. Try again."
        case .keychain(let s): return "Couldn't use the Keychain (\(s))."
        case .network: return "Couldn't reach ChatGPT. Check your connection and try again."
        case .decoding: return "ChatGPT sent something Life didn't understand. Try again."
        }
    }
}
