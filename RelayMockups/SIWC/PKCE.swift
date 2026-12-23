// Ported from life-rebuild/health-finance HealthPanel/SIWC for the Life prototype. Keep in sync by hand.
import CryptoKit
import Foundation

/// RFC 7636 PKCE pair using S256.
nonisolated public struct PKCE: Sendable, Equatable {
    public static let method = "S256"
    public let verifier: String
    public let challenge: String

    public init() {
        self.init(verifier: Base64URL.encode(SecureRandom.bytes(32)))
    }

    public init(verifier: String) {
        self.verifier = verifier
        self.challenge = PKCE.challenge(for: verifier)
    }

    public static func challenge(for verifier: String) -> String {
        Base64URL.encode(Data(SHA256.hash(data: Data(verifier.utf8))))
    }
}
