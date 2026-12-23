// Ported from life-rebuild/health-finance HealthPanel/SIWC for the Life prototype. Keep in sync by hand.
import Foundation

/// Form bodies for the token and revocation endpoints (no client secret).
nonisolated public enum TokenRequests {
    public static func authorizationCodeFields(clientId: String, code: String, codeVerifier: String,
                                               redirectURI: String, resource: String) -> [(String, String)] {
        [("grant_type", "authorization_code"),
         ("client_id", clientId),
         ("code", code),
         ("code_verifier", codeVerifier),
         ("redirect_uri", redirectURI),
         ("resource", resource)]
    }

    public static func refreshFields(clientId: String, refreshToken: String, resource: String) -> [(String, String)] {
        [("grant_type", "refresh_token"),
         ("client_id", clientId),
         ("refresh_token", refreshToken),
         ("resource", resource)]
    }

    public static func revocationFields(clientId: String, refreshToken: String) -> [(String, String)] {
        [("token", refreshToken),
         ("token_type_hint", "refresh_token"),
         ("client_id", clientId)]
    }

    public static func formRequest(url: URL, fields: [(String, String)]) -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.httpBody = Data(FormEncoding.encode(fields).utf8)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        return req
    }
}

nonisolated public struct TokenResponse: Sendable, Equatable {
    public var accessToken: String
    public var refreshToken: String?
    public var idToken: String?
    public var tokenType: String?
    public var expiresIn: TimeInterval?
    public var scope: String?
    public var earliestRefreshAt: Date?

    public var scopes: [String]? { scope.map { $0.split(separator: " ").map(String.init) } }

    public static func decode(_ data: Data, now: Date = Date()) throws(SIWCError) -> TokenResponse {
        guard let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let access = o["access_token"] as? String, !access.isEmpty else {
            throw .decoding("token response missing access_token")
        }
        return TokenResponse(
            accessToken: access,
            refreshToken: o["refresh_token"] as? String,
            idToken: o["id_token"] as? String,
            tokenType: o["token_type"] as? String,
            expiresIn: (o["expires_in"] as? NSNumber)?.doubleValue,
            scope: o["scope"] as? String,
            earliestRefreshAt: parseDate(o["earliest_refresh_at"], now: now))
    }

    static func parseDate(_ v: Any?, now: Date) -> Date? {
        if let n = v as? NSNumber {
            let d = n.doubleValue
            // Heuristic: absolute epoch seconds vs. relative seconds.
            return d > 1_000_000_000 ? Date(timeIntervalSince1970: d) : now.addingTimeInterval(d)
        }
        if let s = v as? String {
            if let d = Double(s) { return parseDate(NSNumber(value: d), now: now) }
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let d = f.date(from: s) { return d }
            f.formatOptions = [.withInternetDateTime]
            return f.date(from: s)
        }
        return nil
    }
}

/// OAuth error body: `{"error":"invalid_grant","error_description":"..."}` or nested object.
nonisolated public struct OAuthErrorBody: Sendable, Equatable {
    public var error: String?
    public var description: String?

    public static func decode(_ data: Data) -> OAuthErrorBody {
        guard let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return OAuthErrorBody(error: nil, description: String(data: data.prefix(200), encoding: .utf8))
        }
        if let e = o["error"] as? String {
            return OAuthErrorBody(error: e, description: o["error_description"] as? String)
        }
        if let e = o["error"] as? [String: Any] {
            return OAuthErrorBody(error: (e["code"] as? String) ?? (e["type"] as? String), description: e["message"] as? String)
        }
        return OAuthErrorBody(error: o["code"] as? String, description: (o["detail"] as? String) ?? (o["message"] as? String))
    }

    /// Terminal refresh failures: the refresh token is unusable; run the full OAuth flow again.
    public var isTerminalRefreshFailure: Bool {
        ["invalid_grant", "refresh_token_expired", "refresh_token_reused", "refresh_token_invalidated", "invalid_client"].contains(error ?? "")
    }
}
