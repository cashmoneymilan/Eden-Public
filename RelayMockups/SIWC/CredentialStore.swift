// Ported from life-rebuild/health-finance HealthPanel/SIWC for the Life prototype. Keep in sync by hand.
import Foundation
import Security

/// Everything persisted for one ChatGPT account registration (one issued client id).
/// Stored as a single Keychain item so updates (e.g. refresh-token rotation) are atomic.
nonisolated public struct CredentialRecord: Codable, Sendable, Equatable {
    public var clientId: String
    public var sub: String
    public var email: String?
    public var idToken: String
    public var accessToken: String
    public var refreshToken: String?
    public var accessTokenExpiresAt: Date
    public var earliestRefreshAt: Date?
    public var scopes: [String]
    public var updatedAt: Date

    public var planUsageEnabled: Bool { scopes.contains(SIWCConfig.planUsageScope) }
}

/// Non-secret pointer that lets a later sign-in reuse the issued client id.
nonisolated public struct Registration: Codable, Sendable, Equatable {
    public var clientId: String
    public var sub: String
    public var email: String?
}

/// Low-level secure item storage (Keychain in production, in-memory in tests).
nonisolated public protocol SecureItemStore: Sendable {
    func read(_ account: String) throws(SIWCError) -> Data?
    func write(_ data: Data, for account: String) throws(SIWCError)
    func delete(_ account: String) throws(SIWCError)
}

/// Generic-password Keychain items, accessible after first unlock, this device only.
nonisolated public struct KeychainItemStore: SecureItemStore {
    public let service: String

    public init(service: String) { self.service = service }

    private func base(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account,
         kSecUseDataProtectionKeychain as String: true]
    }

    public func read(_ account: String) throws(SIWCError) -> Data? {
        var q = base(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw .keychain(status) }
        return out as? Data
    }

    public func write(_ data: Data, for account: String) throws(SIWCError) {
        let attrs: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        var status = SecItemUpdate(base(account) as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound {
            var add = base(account)
            add.merge(attrs) { $1 }
            status = SecItemAdd(add as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw .keychain(status) }
    }

    public func delete(_ account: String) throws(SIWCError) {
        let status = SecItemDelete(base(account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw .keychain(status) }
    }
}

nonisolated public final class InMemoryItemStore: SecureItemStore, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String: Data] = [:]
    public init() {}
    public func read(_ account: String) throws(SIWCError) -> Data? { lock.withLock { items[account] } }
    public func write(_ data: Data, for account: String) throws(SIWCError) { lock.withLock { items[account] = data } }
    public func delete(_ account: String) throws(SIWCError) { lock.withLock { _ = items.removeValue(forKey: account) } }
}

/// Typed credential storage on top of a `SecureItemStore`.
nonisolated public struct CredentialStore: Sendable {
    public let items: SecureItemStore

    public init(items: SecureItemStore) { self.items = items }

    private static let hostIdKey = "host-id"
    private static let activeKey = "active-client-id"
    private static let registrationKey = "last-registration"
    private static func recordKey(_ clientId: String) -> String { "record.\(clientId)" }

    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        return e
    }()
    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return d
    }()

    /// Stable per-install agent host id, `urn:uuid:<uuidv4>`. Created on first use.
    public func hostId() throws(SIWCError) -> String {
        if let d = try items.read(Self.hostIdKey), let s = String(data: d, encoding: .utf8), !s.isEmpty { return s }
        let id = "urn:uuid:" + UUID().uuidString.lowercased()
        try items.write(Data(id.utf8), for: Self.hostIdKey)
        return id
    }

    public func hasHostId() -> Bool { ((try? items.read(Self.hostIdKey)) ?? nil) != nil }

    public func record(clientId: String) throws(SIWCError) -> CredentialRecord? {
        guard let d = try items.read(Self.recordKey(clientId)) else { return nil }
        do { return try decoder.decode(CredentialRecord.self, from: d) }
        catch { throw .decoding("stored credential record") }
    }

    public func save(_ record: CredentialRecord) throws(SIWCError) {
        let data: Data
        do { data = try encoder.encode(record) } catch { throw .decoding("encode record") }
        try items.write(data, for: Self.recordKey(record.clientId))
    }

    public func deleteRecord(clientId: String) throws(SIWCError) {
        try items.delete(Self.recordKey(clientId))
    }

    public func activeClientId() throws(SIWCError) -> String? {
        try items.read(Self.activeKey).flatMap { String(data: $0, encoding: .utf8) }
    }

    public func setActiveClientId(_ id: String?) throws(SIWCError) {
        if let id { try items.write(Data(id.utf8), for: Self.activeKey) } else { try items.delete(Self.activeKey) }
    }

    public func activeRecord() throws(SIWCError) -> CredentialRecord? {
        guard let id = try activeClientId() else { return nil }
        return try record(clientId: id)
    }

    public func lastRegistration() throws(SIWCError) -> Registration? {
        guard let d = try items.read(Self.registrationKey) else { return nil }
        return try? decoder.decode(Registration.self, from: d)
    }

    public func saveRegistration(_ r: Registration?) throws(SIWCError) {
        guard let r else { try items.delete(Self.registrationKey); return }
        guard let d = try? encoder.encode(r) else { throw .decoding("encode registration") }
        try items.write(d, for: Self.registrationKey)
    }
}
