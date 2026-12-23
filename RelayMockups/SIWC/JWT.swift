// Ported from life-rebuild/health-finance HealthPanel/SIWC for the Life prototype. Keep in sync by hand.
import Foundation

/// Minimal compact-JWS parser.
nonisolated public struct JWT: Sendable {
    public let raw: String
    public let header: [String: String]
    public let payloadData: Data
    public let signingInput: Data
    public let signature: Data

    public init(_ raw: String) throws(SIWCError) {
        let parts = raw.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { throw .idTokenInvalid("not a compact JWS") }
        guard let h = Base64URL.decode(String(parts[0])),
              let p = Base64URL.decode(String(parts[1])),
              let s = Base64URL.decode(String(parts[2])) else { throw .idTokenInvalid("bad base64url") }
        guard let hObj = (try? JSONSerialization.jsonObject(with: h)) as? [String: Any] else {
            throw .idTokenInvalid("bad header")
        }
        guard (try? JSONSerialization.jsonObject(with: p)) is [String: Any] else { throw .idTokenInvalid("bad payload") }
        self.raw = raw
        self.header = hObj.compactMapValues { $0 as? String }
        self.payloadData = p
        self.signingInput = Data("\(parts[0]).\(parts[1])".utf8)
        self.signature = s
    }

    public var alg: String? { header["alg"] }
    public var kid: String? { header["kid"] }

    public var payload: [String: Any] {
        (try? JSONSerialization.jsonObject(with: payloadData)) as? [String: Any] ?? [:]
    }
}

nonisolated public struct IDTokenClaims: Sendable, Equatable {
    public var iss: String
    public var sub: String
    public var aud: [String]
    public var exp: Date
    public var iat: Date?
    public var nonce: String?
    public var email: String?

    public init(payload: [String: Any]) throws(SIWCError) {
        guard let iss = payload["iss"] as? String else { throw .idTokenInvalid("missing iss") }
        guard let sub = payload["sub"] as? String, !sub.isEmpty else { throw .idTokenInvalid("missing sub") }
        guard let exp = (payload["exp"] as? NSNumber)?.doubleValue else { throw .idTokenInvalid("missing exp") }
        if let a = payload["aud"] as? String { aud = [a] }
        else if let a = payload["aud"] as? [String] { aud = a }
        else { throw .idTokenInvalid("missing aud") }
        self.iss = iss
        self.sub = sub
        self.exp = Date(timeIntervalSince1970: exp)
        self.iat = (payload["iat"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
        self.nonce = payload["nonce"] as? String
        self.email = payload["email"] as? String
    }
}

/// Claim checks for the ID token (signature is verified separately by `JWKSet`).
nonisolated public struct IDTokenClaimValidator: Sendable {
    public var allowedIssuers: Set<String>
    public var clientId: String
    /// nil = skip nonce check (e.g. ID token returned by a refresh grant).
    public var nonce: String?
    public var now: Date
    public var leeway: TimeInterval

    public init(allowedIssuers: Set<String>, clientId: String, nonce: String?, now: Date = Date(), leeway: TimeInterval = 120) {
        self.allowedIssuers = allowedIssuers
        self.clientId = clientId
        self.nonce = nonce
        self.now = now
        self.leeway = leeway
    }

    public func validate(_ jwt: JWT) throws(SIWCError) -> IDTokenClaims {
        guard jwt.alg == "RS256" else { throw .idTokenInvalid("unexpected alg \(jwt.alg ?? "none")") }
        let c = try IDTokenClaims(payload: jwt.payload)
        guard allowedIssuers.contains(c.iss) else { throw .idTokenInvalid("issuer mismatch") }
        guard c.aud.contains(clientId) else { throw .idTokenInvalid("audience mismatch") }
        if let azp = jwt.payload["azp"] as? String, c.aud.count > 1, azp != clientId {
            throw .idTokenInvalid("azp mismatch")
        }
        guard c.exp.addingTimeInterval(leeway) > now else { throw .idTokenInvalid("expired") }
        if let nonce {
            guard let got = c.nonce, constantTimeEquals(got, nonce) else { throw .idTokenInvalid("nonce mismatch") }
        }
        return c
    }
}
