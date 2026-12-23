import Foundation
import StoreKit
import StoreKitTest
import Testing
@testable import RelayMockups

@MainActor struct PlusTests {
    @Test func decodesServerStatusesAndExpiresAtTheServerDeadline() throws {
        let apple = try JSONDecoder().decode(PlusStatus.self, from: PlusTransport.active)
        #expect(apple.plus && apple.source == .apple)
        #expect(apple.productID == PlusStore.yearly && apple.willRenew == false && apple.environment == "Sandbox")
        let until = try #require(apple.expiration)
        #expect(until.timeIntervalSince1970 == 2_000_000_000)
        #expect(apple.active(at: until.addingTimeInterval(-1)))
        #expect(!apple.active(at: until))

        let owner = try JSONDecoder().decode(PlusStatus.self, from: Data(#"{"plus":true,"source":"owner","expires_at":null}"#.utf8))
        #expect(owner.source == .owner && owner.active(at: .distantFuture))
        let grant = try JSONDecoder().decode(PlusStatus.self, from: Data(#"{"plus":true,"source":"grant","expires_at":2000000000}"#.utf8))
        #expect(grant.source == .grant && !grant.active(at: until))
        let free = try JSONDecoder().decode(PlusStatus.self, from: PlusTransport.free)
        #expect(!free.plus && free.source == nil && free.expiration == nil)
    }

    @Test func gatesOnlyFreePublicAccounts() {
        for server in [true, false] {
            for local in [true, false] {
                #expect(PlusStore.allowsAccess(publicBuild: false, serverPlus: server, localEntitlement: local))
                #expect(PlusStore.allowsAccess(publicBuild: true, serverPlus: server, localEntitlement: local) == (server || local))
            }
        }
    }

    @Test func postingUsesAuthenticatedSessionAndCachesOnlyForThatPerson() async throws {
        let person = UUID()
        let transport = PlusTransport()
        let suite = "plus-tests-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let live = liveStore(person: person, transport: transport)
        let plus = PlusStore(live: live, defaults: defaults, publicBuild: true)
        try await plus.syncStatus(for: person)
        #expect(!plus.isPlus)
        let jws = "header.verified-payload.signature"
        await transport.rejectPosts(true)
        await #expect(throws: ServiceFailure.self) {
            try await plus.syncStatus(for: person, signedTransaction: jws)
        }
        #expect(!plus.isPlus)
        await transport.rejectPosts(false)
        try await plus.syncStatus(for: person, signedTransaction: jws)
        let requests = await transport.requests
        #expect(requests.map { $0.url?.path } == ["/api/me/plus", "/api/me/plus/transactions", "/api/me/plus/transactions"])
        #expect(requests.map(\.httpMethod) == ["GET", "POST", "POST"])
        let posted = try #require(requests.last)
        let body = try JSONDecoder().decode([String: String].self, from: try #require(posted.httpBody))
        #expect(body == ["signed_transaction": jws])
        #expect(posted.value(forHTTPHeaderField: "Cookie") == "nutrition_session=plus-test")
        #expect(posted.value(forHTTPHeaderField: "x-csrf-token") == "csrf")
        #expect(plus.isPlus)
        #expect(PlusStore(live: live, defaults: defaults, publicBuild: true).isPlus)
        let different = liveStore(person: UUID(), transport: transport)
        #expect(!PlusStore(live: different, defaults: defaults, publicBuild: true).isPlus)
        await live.signOut()
        #expect(!plus.isPlus)
        #expect(PlusStore(live: live, defaults: nil, publicBuild: false).isPlus)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["EDEN_STOREKIT_TESTS"] == "1"))
    func purchasePostsVerifiedJWSWithEdenAccountTokenAndFinishes() async throws {
        let url = try #require(Bundle(for: PlusTestBundle.self).url(forResource: "Eden", withExtension: "storekit"))
        let session = try SKTestSession(contentsOf: url)
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true
        defer { session.clearTransactions() }

        let person = UUID()
        let transport = PlusTransport()
        let plus = PlusStore(live: liveStore(person: person, transport: transport), defaults: nil, publicBuild: true)
        await plus.loadProducts()
        #expect(Set(plus.products.map(\.id)) == PlusStore.productIDs)
        let yearly = try #require(plus.products.first { $0.id == PlusStore.yearly })
        await transport.rejectPosts(true)
        await plus.purchase(yearly)
        let entitlement = await Transaction.latest(for: yearly.id)
        guard case .verified(let transaction) = entitlement else {
            Issue.record("Missing verified yearly purchase")
            return
        }
        #expect(transaction.appAccountToken == person)
        let posted = try #require(await transport.requests.last?.httpBody)
        let payload = try JSONDecoder().decode([String: String].self, from: posted)
        #expect(payload["signed_transaction"] == entitlement?.jwsRepresentation)
        #expect(plus.isPlus) // Verified local entitlement during the server outage.
        var pending: [UInt64] = []
        for await item in Transaction.unfinished { pending.append(item.unsafePayloadValue.id) }
        #expect(pending.contains(transaction.id))

        await transport.rejectPosts(false)
        await plus.refresh()
        let retried = await transport.requests.filter { $0.httpMethod == "POST" }
        #expect(retried.count == 2 && retried.first?.httpBody == retried.last?.httpBody)
        for await item in Transaction.unfinished {
            #expect(item.unsafePayloadValue.id != transaction.id)
        }
    }

    private func liveStore(person: UUID, transport: PlusTransport) -> LiveStore {
        LiveStore(transport: transport, vault: PlusVault(person: person), connectivity: nil,
                  cacheDirectory: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString),
                  legacyCacheFile: nil, observeLifecycle: false)
    }
}

private final class PlusTestBundle: NSObject {}

private actor PlusTransport: HTTPTransport {
    static let active = Data(#"{"plus":true,"source":"apple","product_id":"com.milan.eden.plus.yearly","expires_at":2000000000,"will_renew":false,"environment":"Sandbox"}"#.utf8)
    static let free = Data(#"{"plus":false,"source":null,"product_id":null,"expires_at":null,"will_renew":null,"environment":null}"#.utf8)
    var requests: [URLRequest] = []
    private var unavailable = false
    private var status = free

    func rejectPosts(_ reject: Bool) { unavailable = reject }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        var code = 200
        if request.url?.path == "/api/me/plus/transactions" {
            if unavailable { code = 503 } else { status = Self.active }
        }
        return (status, HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!)
    }
}

private nonisolated struct PlusVault: SessionStoring {
    let person: UUID

    func load() -> Data? {
        try? JSONEncoder().encode(ServiceSession(cookie: "plus-test", csrf: "csrf", account: "tester", personID: person))
    }
    func save(_ data: Data) throws {}
    func clear() {}
}
