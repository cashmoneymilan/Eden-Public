// Ported from life-rebuild/health-finance HealthPanel/SIWC for the Life prototype. Keep in sync by hand.
import Foundation

/// Builds the authorize URL.
///
/// First registration: `client_id=dynamic_agent_client` + `agent_name_hint`.
/// Reauthorization: the issued `oaiapp_...` client id, no `agent_name_hint`,
/// optionally `id_token_hint` / `login_hint`.
nonisolated public struct AuthorizeRequest: Sendable, Equatable {
    public var clientId: String
    public var agentNameHint: String?
    public var extAgentHostId: String
    public var redirectURI: String
    public var scope: String
    public var resource: String
    public var state: String
    public var nonce: String
    public var codeChallenge: String
    public var idTokenHint: String?
    public var loginHint: String?

    public init(clientId: String, agentNameHint: String?, extAgentHostId: String, redirectURI: String,
                scope: String, resource: String, state: String, nonce: String, codeChallenge: String,
                idTokenHint: String? = nil, loginHint: String? = nil) {
        self.clientId = clientId
        self.agentNameHint = agentNameHint
        self.extAgentHostId = extAgentHostId
        self.redirectURI = redirectURI
        self.scope = scope
        self.resource = resource
        self.state = state
        self.nonce = nonce
        self.codeChallenge = codeChallenge
        self.idTokenHint = idTokenHint
        self.loginHint = loginHint
    }

    public var queryPairs: [(String, String)] {
        var p: [(String, String)] = [("client_id", clientId)]
        if let agentNameHint { p.append(("agent_name_hint", agentNameHint)) }
        p.append(("ext_agent_host_id", extAgentHostId))
        if let idTokenHint { p.append(("id_token_hint", idTokenHint)) }
        if let loginHint { p.append(("login_hint", loginHint)) }
        p += [
            ("response_type", "code"),
            ("redirect_uri", redirectURI),
            ("scope", scope),
            ("resource", resource),
            ("state", state),
            ("nonce", nonce),
            ("code_challenge_method", PKCE.method),
            ("code_challenge", codeChallenge),
        ]
        return p
    }

    public func url(endpoint: URL) -> URL {
        var s = endpoint.absoluteString
        s += (s.contains("?") ? "&" : "?") + FormEncoding.encode(queryPairs)
        return URL(string: s)!
    }
}

/// Query parameters delivered to the loopback callback.
nonisolated public struct CallbackParams: Sendable, Equatable {
    public var code: String?
    public var state: String?
    /// Issued client id (`oaiapp_...`), present on new registrations.
    public var clientId: String?
    public var scope: String?
    public var error: String?
    public var errorDescription: String?

    public init(code: String? = nil, state: String? = nil, clientId: String? = nil, scope: String? = nil,
                error: String? = nil, errorDescription: String? = nil) {
        self.code = code
        self.state = state
        self.clientId = clientId
        self.scope = scope
        self.error = error
        self.errorDescription = errorDescription
    }

    /// Parses an HTTP request target such as `/auth/callback?code=...&state=...`.
    /// Returns nil when the path does not match.
    public static func parse(requestTarget: String, expectedPath: String) -> CallbackParams? {
        let parts = requestTarget.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        guard let path = parts.first, String(path) == expectedPath else { return nil }
        let q = parts.count > 1 ? FormEncoding.decode(String(parts[1])) : [:]
        return CallbackParams(code: q["code"], state: q["state"], clientId: q["client_id"], scope: q["scope"],
                              error: q["error"], errorDescription: q["error_description"])
    }

    /// Validates state first (also for error callbacks), then error, then code.
    public func validated(expectedState: String) throws(SIWCError) -> CallbackParams {
        guard let state, constantTimeEquals(state, expectedState) else { throw .stateMismatch }
        if let error { throw .authorizationDenied(error: error, description: errorDescription) }
        guard let code, !code.isEmpty else { throw .missingAuthorizationCode }
        return self
    }
}

nonisolated func constantTimeEquals(_ a: String, _ b: String) -> Bool {
    let x = Array(a.utf8), y = Array(b.utf8)
    guard x.count == y.count else { return false }
    var diff: UInt8 = 0
    for i in 0..<x.count { diff |= x[i] ^ y[i] }
    return diff == 0
}
