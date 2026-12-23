// Ported from life-rebuild/health-finance HealthPanel/SIWC for the Life prototype. Keep in sync by hand.
import Foundation

/// Owns access-token freshness. Refreshes are single-flight per client id, and the
/// rotated refresh token is persisted to the Keychain before the new access token is
/// handed to any caller.
public actor TokenManager {
    private let config: SIWCConfig
    private let store: CredentialStore
    private let http: HTTPClient
    private let oidc: OpenIDProvider
    private var inFlight: [String: Task<CredentialRecord, Error>] = [:]

    public init(config: SIWCConfig, store: CredentialStore, http: HTTPClient, oidc: OpenIDProvider) {
        self.config = config
        self.store = store
        self.http = http
        self.oidc = oidc
    }

    /// Returns a usable access token for the active account, refreshing if needed.
    public func validAccessToken() async throws(SIWCError) -> (token: String, record: CredentialRecord) {
        guard let record = try store.activeRecord() else { throw .notSignedIn }
        if record.accessTokenExpiresAt.timeIntervalSinceNow > config.refreshLeeway {
            return (record.accessToken, record)
        }
        let fresh = try await refresh(clientId: record.clientId)
        return (fresh.accessToken, fresh)
    }

    /// Refreshes now (joins an in-flight refresh if one is running).
    public func refresh(clientId: String) async throws(SIWCError) -> CredentialRecord {
        if let running = inFlight[clientId] { return try await Self.value(of: running) }
        let task = Task<CredentialRecord, Error> { try await self.performRefresh(clientId: clientId) }
        inFlight[clientId] = task
        defer { inFlight[clientId] = nil }
        return try await Self.value(of: task)
    }

    private static func value(of task: Task<CredentialRecord, Error>) async throws(SIWCError) -> CredentialRecord {
        do { return try await task.value }
        catch let e as SIWCError { throw e }
        catch { throw .network(error.localizedDescription) }
    }

    private func performRefresh(clientId: String) async throws(SIWCError) -> CredentialRecord {
        guard var record = try store.record(clientId: clientId) else { throw .notSignedIn }
        guard let refreshToken = record.refreshToken else {
            try discard(clientId)
            throw .reauthenticationRequired(reason: "no refresh token")
        }
        let req = TokenRequests.formRequest(
            url: config.tokenEndpoint,
            fields: TokenRequests.refreshFields(clientId: clientId, refreshToken: refreshToken, resource: config.resource))
        let (data, resp) = try await http.send(req)
        guard resp.statusCode == 200 else {
            let body = OAuthErrorBody.decode(data)
            if body.isTerminalRefreshFailure {
                try discard(clientId)
                throw .reauthenticationRequired(reason: body.error ?? "refresh rejected")
            }
            throw .tokenEndpoint(status: resp.statusCode, error: body.error, description: body.description)
        }
        let now = Date()
        let t = try TokenResponse.decode(data, now: now)
        if let idToken = t.idToken {
            // Refresh-issued ID tokens carry no fresh nonce; verify signature/iss/aud/exp.
            let claims = try await oidc.verifyIDToken(idToken, clientId: clientId, nonce: nil)
            guard claims.sub == record.sub else { throw .idTokenInvalid("subject changed on refresh") }
            record.idToken = idToken
            record.email = claims.email ?? record.email
        }
        record.accessToken = t.accessToken
        record.refreshToken = t.refreshToken ?? record.refreshToken   // rotation
        record.accessTokenExpiresAt = now.addingTimeInterval(t.expiresIn ?? 3600)
        record.earliestRefreshAt = t.earliestRefreshAt
        if let scopes = t.scopes { record.scopes = scopes }
        record.updatedAt = now
        try store.save(record)   // persist rotated refresh token before anyone uses the new access token
        return record
    }

    private func discard(_ clientId: String) throws(SIWCError) {
        try store.deleteRecord(clientId: clientId)
        if try store.activeClientId() == clientId { try store.setActiveClientId(nil) }
    }
}
