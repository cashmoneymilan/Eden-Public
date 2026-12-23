import Foundation
import Security
import Network
#if canImport(AuthenticationServices)
import AuthenticationServices
#endif

// Production implementations of the seams declared in SyncSupport.swift.

nonisolated struct KeychainSessionVault: SessionStoring {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.milan.life.proto.live-session",
         kSecAttrAccount as String: "session"]
    }

    func load() -> Data? {
        var q = Self.query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        return SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess ? result as? Data : nil
    }

    func save(_ data: Data) throws {
        let status = SecItemUpdate(Self.query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecSuccess { return }
        guard status == errSecItemNotFound else { throw EntryError.invalid("Keychain could not update the session.") }
        var q = Self.query
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        guard SecItemAdd(q as CFDictionary, nil) == errSecSuccess else {
            throw EntryError.invalid("Keychain could not save the session.")
        }
    }

    func clear() { SecItemDelete(Self.query as CFDictionary) }
}

private nonisolated final class NoRedirect: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

nonisolated struct URLSessionTransport: HTTPTransport {
    private let session: URLSession

    init(timeout: TimeInterval = 90) {
        let c = URLSessionConfiguration.ephemeral
        c.httpShouldSetCookies = false
        c.httpCookieStorage = nil
        c.urlCache = nil
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.timeoutIntervalForRequest = timeout
        c.waitsForConnectivity = false
        session = URLSession(configuration: c, delegate: NoRedirect(), delegateQueue: nil)
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw EntryError.invalid("Invalid service response.") }
        return (data, http)
    }
}

nonisolated struct AppleIDCredentialChecker: AppleCredentialChecking {
    func state(forUserID subject: String) async -> AppleCredentialState {
        #if canImport(AuthenticationServices)
        do {
            switch try await ASAuthorizationAppleIDProvider().credentialState(forUserID: subject) {
            case .authorized: return .authorized
            case .revoked: return .revoked
            case .notFound: return .notFound
            case .transferred: return .transferred
            @unknown default: return .unknown
            }
        } catch {
            return .unknown
        }
        #else
        return .unknown
        #endif
    }
}

@MainActor final class PathConnectivityMonitor: ConnectivityMonitoring {
    private var monitor: NWPathMonitor?

    nonisolated init() {}

    func start(_ onChange: @escaping @MainActor (Bool) -> Void) {
        stop()
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { path in
            let online = path.status == .satisfied
            Task { @MainActor in onChange(online) }
        }
        monitor.start(queue: DispatchQueue(label: "life.connectivity"))
        self.monitor = monitor
    }

    func stop() {
        monitor?.cancel()
        monitor = nil
    }
}
