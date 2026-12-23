// Ported from life-rebuild/health-finance HealthPanel/SIWC for the Life prototype. Keep in sync by hand.
import Foundation

/// Non-secret summary of the signed-in account.
nonisolated public struct SIWCAccount: Sendable, Equatable {
    public var clientId: String
    public var sub: String
    public var email: String?
    public var scopes: [String]
    public var accessTokenExpiresAt: Date
    public var planUsageEnabled: Bool

    init(_ r: CredentialRecord) {
        clientId = r.clientId
        sub = r.sub
        email = r.email
        scopes = r.scopes
        accessTokenExpiresAt = r.accessTokenExpiresAt
        planUsageEnabled = r.planUsageEnabled
    }
}

nonisolated public struct SignInResult: Sendable {
    public var account: SIWCAccount
    /// True when the issued client id from a previous registration was reused.
    public var reusedRegistration: Bool
    public var loopbackPort: UInt16
}

nonisolated public struct SignOutResult: Sendable {
    /// nil when no revocation endpoint was advertised or there was nothing to revoke.
    public var revocationHTTPStatus: Int?
    public var revocationError: String?
}

nonisolated public struct ResponseResult: Sendable {
    public var text: String
    public var responseId: String?
}

/// High-level façade: sign-in, restore, refresh, models, responses, sign-out.
@MainActor
public final class SIWCClient {
    public let config: SIWCConfig
    public let store: CredentialStore
    private let http: HTTPClient
    private let oidc: OpenIDProvider
    private let tokens: TokenManager
    private let presenter: BrowserPresenting
    private var signInInProgress = false

    public init(config: SIWCConfig, presenter: BrowserPresenting,
                store: CredentialStore? = nil, session: URLSession = .shared) {
        self.config = config
        self.presenter = presenter
        self.store = store ?? CredentialStore(items: KeychainItemStore(service: config.keychainService))
        self.http = HTTPClient(session: session)
        self.oidc = OpenIDProvider(config: config, http: http)
        self.tokens = TokenManager(config: config, store: self.store, http: http, oidc: oidc)
    }

    /// Account restored from the Keychain (no network).
    public func restoredAccount() -> SIWCAccount? {
        (try? store.activeRecord()).flatMap { $0 }.map(SIWCAccount.init)
    }

    // MARK: Sign-in

    /// Runs the full browser flow. With `newAccount == false` the issued client id of
    /// the last registration is reused (no `agent_name_hint`).
    public func signIn(newAccount: Bool = false) async throws(SIWCError) -> SignInResult {
        guard !signInInProgress else { throw .presentationFailed }
        signInInProgress = true
        defer { signInInProgress = false }

        let hostId = try store.hostId()
        let registration = newAccount ? nil : try store.lastRegistration()
        var previous: CredentialRecord?
        if let registration { previous = try store.record(clientId: registration.clientId) }

        let state = SecureRandom.token()
        let nonce = SecureRandom.token()
        let pkce = PKCE()
        let server = LoopbackServer(expectedState: state, callbackPath: config.callbackPath)
        let port = try await server.start(preferredPort: config.preferredPort)
        defer { server.stop() }
        let redirectURI = config.redirectURI(port: port)

        let request = AuthorizeRequest(
            clientId: registration?.clientId ?? SIWCConfig.dynamicClientId,
            agentNameHint: registration == nil ? config.agentNameHint : nil,
            extAgentHostId: hostId,
            redirectURI: redirectURI,
            scope: config.scopeString,
            resource: config.resource,
            state: state,
            nonce: nonce,
            codeChallenge: pkce.challenge,
            idTokenHint: previous?.idToken,
            loginHint: previous == nil ? registration?.email : nil)

        try presenter.present(url: request.url(endpoint: config.authorizeEndpoint)) {
            server.cancel(.userCancelled)
        }
        let timeout = Task { [config] in
            try? await Task.sleep(for: .seconds(config.callbackTimeout))
            if !Task.isCancelled { server.cancel(.callbackTimeout) }
        }
        let callback: CallbackParams
        do {
            callback = try await server.waitForCallback()
        } catch {
            timeout.cancel()
            presenter.dismiss()
            throw error
        }
        timeout.cancel()
        presenter.dismiss()

        guard let code = callback.code else { throw .missingAuthorizationCode }
        guard let clientId = callback.clientId ?? registration?.clientId else { throw .missingIssuedClientId }

        let req = TokenRequests.formRequest(
            url: config.tokenEndpoint,
            fields: TokenRequests.authorizationCodeFields(clientId: clientId, code: code, codeVerifier: pkce.verifier,
                                                          redirectURI: redirectURI, resource: config.resource))
        let (data, resp) = try await http.send(req)
        guard resp.statusCode == 200 else {
            let b = OAuthErrorBody.decode(data)
            throw .tokenEndpoint(status: resp.statusCode, error: b.error, description: b.description)
        }
        let now = Date()
        let t = try TokenResponse.decode(data, now: now)
        guard let idToken = t.idToken else { throw .idTokenInvalid("missing id_token") }
        let claims = try await oidc.verifyIDToken(idToken, clientId: clientId, nonce: nonce)

        let scopes = t.scopes ?? callback.scope.map { $0.split(separator: " ").map(String.init) } ?? []
        let record = CredentialRecord(
            clientId: clientId, sub: claims.sub, email: claims.email, idToken: idToken,
            accessToken: t.accessToken, refreshToken: t.refreshToken,
            accessTokenExpiresAt: now.addingTimeInterval(t.expiresIn ?? 3600),
            earliestRefreshAt: t.earliestRefreshAt, scopes: scopes, updatedAt: now)
        try store.save(record)
        try store.setActiveClientId(clientId)
        try store.saveRegistration(Registration(clientId: clientId, sub: claims.sub, email: claims.email))

        guard record.planUsageEnabled else { throw .planUsageScopeNotGranted(granted: scopes) }
        return SignInResult(account: SIWCAccount(record), reusedRegistration: registration != nil, loopbackPort: port)
    }

    // MARK: Tokens

    /// Forces a refresh-token grant (rotation) for the active account.
    public func refreshNow() async throws(SIWCError) -> SIWCAccount {
        guard let id = try store.activeClientId() else { throw .notSignedIn }
        return SIWCAccount(try await tokens.refresh(clientId: id))
    }

    private func planToken() async throws(SIWCError) -> String {
        let (token, record) = try await tokens.validAccessToken()
        guard record.planUsageEnabled else { throw .planUsageScopeNotGranted(granted: record.scopes) }
        return token
    }

    /// Runs `op`; on `invalidUser` / 401 refreshes once and retries.
    private func withAuthRetry<T>(_ op: (String) async throws(SIWCError) -> T) async throws(SIWCError) -> T {
        let token = try await planToken()
        do {
            return try await op(token)
        } catch {
            switch error {
            case .invalidUser, .api(status: 401, _, _), .admissionDetail(status: 401, _):
                _ = try await refreshNow()
                return try await op(try await planToken())
            default:
                throw error
            }
        }
    }

    // MARK: Inference

    public func listModels() async throws(SIWCError) -> [SIWCModel] {
        let client = ModelsClient(config: config, http: http)
        return try await withAuthRetry { token throws(SIWCError) in try await client.list(accessToken: token) }
    }

    /// Streams a single-turn prompt. `onDelta` receives `response.output_text.delta` text.
    public func send(prompt: String, model: String, instructions: String? = nil,
                     onDelta: @escaping @MainActor (String) -> Void) async throws(SIWCError) -> ResponseResult {
        let client = ResponsesClient(config: config, session: http.session)
        return try await withAuthRetry { token throws(SIWCError) in
            var text = ""
            var id: String?
            do {
                for try await ev in client.stream(accessToken: token, model: model, prompt: prompt, instructions: instructions) {
                    switch ev {
                    case .textDelta(let d): text += d; onDelta(d)
                    case .completed(let rid): id = rid
                    default: break
                    }
                }
            } catch let e as SIWCError {
                throw e
            } catch {
                throw .network(error.localizedDescription)
            }
            return ResponseResult(text: text, responseId: id)
        }
    }

    /// Streams a full Responses request body (built with `ResponsesRequest`). Every event is
    /// passed to `onEvent`; throws typed errors. Refreshes once on 401 / invalid user
    /// (only safe before any event was delivered, which is when those errors occur).
    public func streamResponse(body: Data,
                               onEvent: @escaping @MainActor (ResponseStreamEvent) -> Void) async throws(SIWCError) {
        let client = ResponsesClient(config: config, session: http.session)
        try await withAuthRetry { token throws(SIWCError) in
            do {
                for try await ev in client.stream(accessToken: token, bodyData: body) { onEvent(ev) }
            } catch let e as SIWCError {
                throw e
            } catch is CancellationError {
                throw .network("cancelled")
            } catch {
                throw .network(error.localizedDescription)
            }
        }
    }

    /// Runs one Responses turn and returns the accumulated text / function calls / output items.
    /// `onFunctionCall` fires as soon as each function call item finishes streaming, before the turn completes.
    public func runTurn(body: Data, onDelta: @escaping @MainActor (String) -> Void = { _ in },
                        onFunctionCall: @escaping @MainActor (FunctionCallItem) -> Void = { _ in }) async throws(SIWCError) -> ResponseTurn {
        var acc = ResponseTurn()
        try await streamResponse(body: body) { ev in
            let calls = acc.functionCalls.count
            acc.consume(ev)
            if case .textDelta(let d) = ev { onDelta(d) }
            if acc.functionCalls.count > calls, let call = acc.functionCalls.last { onFunctionCall(call) }
        }
        return acc
    }

    // MARK: Sign-out

    /// Revokes the refresh token (documented `revocation_endpoint`), then deletes local
    /// credentials. Keeps the non-secret registration unless `forgetRegistration`.
    public func signOut(forgetRegistration: Bool = false) async -> SignOutResult {
        var result = SignOutResult()
        let record = (try? store.activeRecord()) ?? nil
        if let record, let rt = record.refreshToken {
            do {
                let d = try await oidc.discovery()
                if let ep = d.revocation_endpoint.flatMap(URL.init(string:)) {
                    let req = TokenRequests.formRequest(url: ep, fields: TokenRequests.revocationFields(clientId: record.clientId, refreshToken: rt))
                    let (data, resp) = try await http.send(req)
                    result.revocationHTTPStatus = resp.statusCode
                    if resp.statusCode != 200 { result.revocationError = OAuthErrorBody.decode(data).error ?? "http_\(resp.statusCode)" }
                } else {
                    result.revocationError = "no_revocation_endpoint"
                }
            } catch {
                result.revocationError = error.code
            }
        }
        if let record { try? store.deleteRecord(clientId: record.clientId) }
        try? store.setActiveClientId(nil)
        if forgetRegistration { try? store.saveRegistration(nil) }
        return result
    }
}
