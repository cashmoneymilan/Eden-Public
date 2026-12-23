// Ported from life-rebuild/health-finance HealthPanel/SIWC for the Life prototype. Keep in sync by hand.
import Foundation

/// Thin HTTP helper that maps transport failures to `SIWCError.network`.
nonisolated public struct HTTPClient: Sendable {
    public let session: URLSession

    public init(session: URLSession = .shared) { self.session = session }

    public func send(_ request: URLRequest) async throws(SIWCError) -> (Data, HTTPURLResponse) {
        do {
            let (data, resp) = try await session.data(for: request)
            guard let http = resp as? HTTPURLResponse else { throw SIWCError.network("non-HTTP response") }
            return (data, http)
        } catch let e as SIWCError {
            throw e
        } catch {
            throw .network(error.localizedDescription)
        }
    }
}

nonisolated public struct OpenIDDiscovery: Codable, Sendable {
    public var issuer: String
    public var jwks_uri: String
    public var revocation_endpoint: String?
    public var token_endpoint: String?
    public var authorization_endpoint: String?
}

/// Caches the OIDC discovery document and JWKS; refetches JWKS once on unknown `kid`.
public actor OpenIDProvider {
    private let config: SIWCConfig
    private let http: HTTPClient
    private var discoveryCache: OpenIDDiscovery?
    private var jwksCache: JWKSet?

    public init(config: SIWCConfig, http: HTTPClient) {
        self.config = config
        self.http = http
    }

    public func discovery() async throws(SIWCError) -> OpenIDDiscovery {
        if let discoveryCache { return discoveryCache }
        var req = URLRequest(url: config.discoveryURL)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, resp) = try await http.send(req)
        guard resp.statusCode == 200 else { throw .api(status: resp.statusCode, code: "discovery", message: nil) }
        guard let d = try? JSONDecoder().decode(OpenIDDiscovery.self, from: data) else { throw .decoding("discovery") }
        discoveryCache = d
        return d
    }

    private func fetchJWKS() async throws(SIWCError) -> JWKSet {
        let d = try await discovery()
        guard let url = URL(string: d.jwks_uri) else { throw .decoding("jwks_uri") }
        let (data, resp) = try await http.send(URLRequest(url: url))
        guard resp.statusCode == 200 else { throw .api(status: resp.statusCode, code: "jwks", message: nil) }
        guard let set = try? JSONDecoder().decode(JWKSet.self, from: data) else { throw .decoding("jwks") }
        jwksCache = set
        return set
    }

    /// Verifies signature + claims of an ID token.
    public func verifyIDToken(_ raw: String, clientId: String, nonce: String?) async throws(SIWCError) -> IDTokenClaims {
        let jwt = try JWT(raw)
        var set: JWKSet
        if let cached = jwksCache, cached.hasKey(kid: jwt.kid) { set = cached } else { set = try await fetchJWKS() }
        do {
            try set.verifySignature(of: jwt)
        } catch {
            // Key rotation: refetch once.
            set = try await fetchJWKS()
            try set.verifySignature(of: jwt)
        }
        let d = try await discovery()
        let validator = IDTokenClaimValidator(allowedIssuers: [config.issuer, d.issuer], clientId: clientId, nonce: nonce)
        return try validator.validate(jwt)
    }
}
