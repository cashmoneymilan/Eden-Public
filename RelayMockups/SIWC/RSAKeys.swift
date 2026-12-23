// Ported from life-rebuild/health-finance HealthPanel/SIWC for the Life prototype. Keep in sync by hand.
import Foundation
import Security

/// DER helpers for PKCS#1 RSAPublicKey: SEQUENCE { INTEGER modulus, INTEGER publicExponent }.
nonisolated public enum DER {
    public static func length(_ n: Int) -> [UInt8] {
        if n < 0x80 { return [UInt8(n)] }
        var bytes: [UInt8] = []
        var v = n
        while v > 0 { bytes.insert(UInt8(v & 0xff), at: 0); v >>= 8 }
        return [0x80 | UInt8(bytes.count)] + bytes
    }

    /// Unsigned big-endian magnitude → DER INTEGER (minimal, with 0x00 pad if high bit set).
    public static func integer(_ magnitude: Data) -> Data {
        var b = Array(magnitude.drop(while: { $0 == 0 }))
        if b.isEmpty { b = [0] }
        if b[0] & 0x80 != 0 { b.insert(0, at: 0) }
        return Data([0x02] + length(b.count) + b)
    }

    public static func rsaPublicKey(modulus: Data, exponent: Data) -> Data {
        let body = integer(modulus) + integer(exponent)
        return Data([0x30] + length(body.count)) + body
    }

    /// Parses PKCS#1 RSAPublicKey DER → (modulus, exponent) without leading zero padding.
    public static func parseRSAPublicKey(_ der: Data) throws(SIWCError) -> (modulus: Data, exponent: Data) {
        var r = Reader(bytes: Array(der))
        guard r.next() == 0x30 else { throw .decoding("DER: expected SEQUENCE") }
        _ = try r.readLength()
        let n = try r.readInteger()
        let e = try r.readInteger()
        return (n, e)
    }

    struct Reader {
        let bytes: [UInt8]
        var i = 0
        mutating func next() -> UInt8? {
            guard i < bytes.count else { return nil }
            defer { i += 1 }
            return bytes[i]
        }
        mutating func readLength() throws(SIWCError) -> Int {
            guard let first = next() else { throw .decoding("DER: truncated") }
            if first < 0x80 { return Int(first) }
            let count = Int(first & 0x7f)
            guard count > 0, count <= 4 else { throw .decoding("DER: bad length") }
            var v = 0
            for _ in 0..<count {
                guard let b = next() else { throw .decoding("DER: truncated") }
                v = (v << 8) | Int(b)
            }
            return v
        }
        mutating func readInteger() throws(SIWCError) -> Data {
            guard next() == 0x02 else { throw .decoding("DER: expected INTEGER") }
            let len = try readLength()
            guard i + len <= bytes.count else { throw .decoding("DER: truncated") }
            let v = Data(bytes[i..<(i + len)]).drop(while: { $0 == 0 })
            i += len
            return Data(v)
        }
    }
}

/// RSA JSON Web Key (only the fields we need).
nonisolated public struct JWK: Codable, Sendable, Equatable {
    public var kty: String
    public var kid: String?
    public var alg: String?
    public var use: String?
    public var n: String?
    public var e: String?

    public init(kty: String = "RSA", kid: String?, alg: String? = "RS256", use: String? = "sig", n: String, e: String) {
        self.kty = kty
        self.kid = kid
        self.alg = alg
        self.use = use
        self.n = n
        self.e = e
    }

    public func rsaPublicKeyDER() throws(SIWCError) -> Data {
        guard kty == "RSA", let n, let e,
              let nd = Base64URL.decode(n), let ed = Base64URL.decode(e), !nd.isEmpty, !ed.isEmpty else {
            throw .idTokenInvalid("JWK is not a usable RSA key")
        }
        return DER.rsaPublicKey(modulus: nd, exponent: ed)
    }

    public func secKey() throws(SIWCError) -> SecKey {
        let der = try rsaPublicKeyDER()
        let modulusBits = (Base64URL.decode(n ?? "")?.drop(while: { $0 == 0 }).count ?? 0) * 8
        let attrs: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass as String: kSecAttrKeyClassPublic,
            kSecAttrKeySizeInBits as String: modulusBits,
        ]
        var err: Unmanaged<CFError>?
        guard let key = SecKeyCreateWithData(der as CFData, attrs as CFDictionary, &err) else {
            throw .idTokenInvalid("SecKeyCreateWithData failed: \(err?.takeRetainedValue().localizedDescription ?? "?")")
        }
        return key
    }
}

nonisolated public enum RS256 {
    public static func verify(signingInput: Data, signature: Data, key: SecKey) -> Bool {
        var err: Unmanaged<CFError>?
        return SecKeyVerifySignature(key, .rsaSignatureMessagePKCS1v15SHA256,
                                     signingInput as CFData, signature as CFData, &err)
    }
}

nonisolated public struct JWKSet: Codable, Sendable {
    public var keys: [JWK]

    public init(keys: [JWK]) { self.keys = keys }

    /// Verifies the JWT signature with the key matching `kid` (or any RS key if no kid).
    public func verifySignature(of jwt: JWT) throws(SIWCError) {
        guard jwt.alg == "RS256" else { throw .idTokenInvalid("unexpected alg \(jwt.alg ?? "none")") }
        let candidates = keys.filter { $0.kty == "RSA" && (jwt.kid == nil || $0.kid == jwt.kid) && ($0.use == nil || $0.use == "sig") }
        guard !candidates.isEmpty else { throw .idTokenInvalid("no matching JWK for kid") }
        for jwk in candidates {
            if let key = try? jwk.secKey(), RS256.verify(signingInput: jwt.signingInput, signature: jwt.signature, key: key) {
                return
            }
        }
        throw .idTokenInvalid("signature verification failed")
    }

    public func hasKey(kid: String?) -> Bool {
        keys.contains { kid == nil || $0.kid == kid }
    }
}
