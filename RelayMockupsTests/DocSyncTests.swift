import Foundation
import Testing
@testable import RelayMockups

@MainActor struct DocSyncTests {
    private func json<T: Encodable>(_ value: T) throws -> JSONValue {
        try JSONDecoder().decode(JSONValue.self, from: JSONEncoder.proto.encode(value))
    }
    private func memory(_ items: [MemoryItem], _ tombstones: [MemoryTombstone] = []) throws -> JSONValue {
        .object(["items": try json(items), "tombstones": try json(tombstones)])
    }

    @Test func memoryUnionNewerEditAndDeletion() throws {
        let now = Date(), before = now.addingTimeInterval(-100)
        let old = MemoryItem(text: "Old", kind: .goal, added: before)
        var edited = old; edited.text = "Edited"; edited.edited = now
        let other = MemoryItem(text: "Other", kind: .schedule, added: before)
        let a = try memory([old]), b = try memory([edited, other])
        let union = DocMerge.merge("memory", a, b, now: now)
        #expect(union["items"].array.count == 2)
        #expect(union["items"].array.first { $0["id"].string == old.id.uuidString }?["text"].string == "Edited")
        let deleted = try memory([], [.init(id: old.id, deletedAt: now.addingTimeInterval(1))])
        let result = DocMerge.merge("memory", union, deleted, now: now)
        #expect(result["items"].array.count == 1)
        #expect(result["items"].array[0]["id"].string == other.id.uuidString)
        #expect(DocMerge.merge("memory", deleted, union, now: now) == result)
    }

    @Test func oldTombstonesExpireAndLegacyMemoryStillLoads() throws {
        let now = Date()
        // Whole seconds: the stored JSON keeps dates to the second.
        let item = MemoryItem(text: "Legacy", kind: .other, added: Date(timeIntervalSince1970: (now.timeIntervalSince1970 - 100 * 86_400).rounded(.down)))
        let deleted = try memory([], [.init(id: item.id, deletedAt: now.addingTimeInterval(-91 * 86_400))])
        #expect(DocMerge.merge("memory", deleted, try memory([]), now: now)["tombstones"].array.isEmpty)
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try JSONEncoder.proto.encode([item]).write(to: url)
        let store = EdenMemory(url: url)
        #expect(store.items == [item])
        store.apply(.remove(item.id))
        let reloaded = EdenMemory(url: url)
        #expect(reloaded.items.isEmpty && reloaded.tombstones.first?.id == item.id)
        reloaded.restore([item])
        #expect(reloaded.tombstones.isEmpty && reloaded.items.first?.edited != nil)
    }

    @Test func usualsUnionAndTrustMaximum() {
        func meal(_ id: String, _ time: Double, _ name: String) -> JSONValue {
            .object(["id": .string(id), "updatedAt": .number(time), "value": .string(name)])
        }
        let a = JSONValue.object(["meals": .array([meal("a", 1, "Old")]), "trust": .object(["oats": .number(6)])])
        let b = JSONValue.object(["meals": .array([meal("a", 2, "New"), meal("b", 1, "Other")]),
                                  "trust": .object(["oats": .number(3), "eggs": .number(5)])])
        let result = DocMerge.merge("usuals", a, b)
        #expect(result["trust"]["oats"] == .number(6) && result["trust"]["eggs"] == .number(5))
        #expect(result["meals"].array.map { $0["value"] } == [.string("New"), .string("Other")])
    }

    @Test func trainingMergesEachKeyIncludingRemovedOverrides() {
        func entry(_ value: JSONValue, _ time: Double) -> JSONValue { .object(["value": value, "updatedAt": .number(time)]) }
        let a = JSONValue.object(["rest:Squat": entry(.number(90), 5), "routine:Upper": entry(.string("Push"), 1)])
        let b = JSONValue.object(["rest:Squat": entry(.number(30), 2), "routine:Upper": entry(.string("Upper A"), 3),
                                  "rest:Row": entry(.number(60), 1)])
        let result = DocMerge.merge("training", a, b)
        #expect(result["rest:Squat"]["value"] == .number(90))
        #expect(result["routine:Upper"]["value"] == .string("Upper A"))
        #expect(result["rest:Row"]["value"] == .number(60))
        #expect(DocMerge.merge("training", result, .object(["rest:Row": entry(.null, 10)]))["rest:Row"]["value"] == .null)
    }

    @Test func preferencesChooseNewerWholeDocument() {
        let a = JSONValue.object(["value": .object(["countdown": .number(5)]), "updatedAt": .number(10)])
        let b = JSONValue.object(["value": .object(["countdown": .number(0)]), "updatedAt": .number(11)])
        #expect(DocMerge.merge("preferences", a, b) == b)
    }

    @Test func sendsBaseRevisionMergesConflictRetriesOnceAndSkipsUnchangedRead() async throws {
        let old = Date(timeIntervalSince1970: 1_700_000_000)
        let local = MemoryItem(text: "Local", kind: .goal, added: old)
        let remote = MemoryItem(text: "Remote", kind: .goal, added: old)
        let concurrent = MemoryItem(text: "Concurrent", kind: .goal, added: old)
        let transport = DocsTransport(initial: try memory([remote]), conflict: try memory([remote, concurrent]))
        let dir = FileManager.default.temporaryDirectory.appending(path: "docs-test-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let live = LiveStore(transport: transport, vault: DocsVault(), credentials: DocsCredentials(), connectivity: nil,
                             cacheDirectory: dir, legacyCacheFile: nil, observeLifecycle: false)
        let store = AppStore(usesLiveData: true, persists: false, liveStore: live)
        store.memory.apply(.add(local))
        await live.syncAccount()
        await store.docSync?.refresh()
        let requests = await transport.requests
        let puts = requests.filter { $0.url?.path == "/api/me/docs/memory" && $0.httpMethod == "PUT" }
        #expect(puts.count == 2)
        let bodies = try puts.map { try JSONDecoder().decode(JSONValue.self, from: $0.httpBody!) }
        #expect(bodies.map { $0["base_revision"] } == [.number(3), .number(4)])
        #expect(bodies.last?["body"]["items"].array.count == 3)
        #expect(Set(store.memory.items.map(\.id)) == Set([local.id, remote.id, concurrent.id]))
        let creates = requests.filter { $0.url?.path == "/api/me/docs/usuals" && $0.httpMethod == "PUT" }
        #expect(try JSONDecoder().decode(JSONValue.self, from: #require(creates.first?.httpBody))["base_revision"] == .null)
        await store.docSync?.refresh()
        let reads = await transport.requests.filter { $0.url?.path == "/api/me/docs/memory" && $0.httpMethod == "GET" }
        #expect(reads.count == 1)
        await live.signOut()
        let count = await transport.requests.count
        await store.docSync?.refresh()
        #expect(await transport.requests.count == count)
    }
}

private actor DocsTransport: HTTPTransport {
    var requests: [URLRequest] = []
    var documents: [String: JSONValue]
    var conflict: JSONValue?
    init(initial: JSONValue, conflict: JSONValue) {
        documents = ["memory": .object(["key": .string("memory"), "body": initial, "revision": .number(3), "updated_at": .number(1)])]
        self.conflict = conflict
    }
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        let path = request.url!.path
        var result: JSONValue = .object([:]), status = 200
        if path == "/api/me" {
            result = .object(["id": .string("test-person"), "agent": .string("owner"), "time_zone": .string(TimeZone.current.identifier)])
        } else if path == "/api/me/docs" {
            result = .object(documents.mapValues { .object(["revision": $0["revision"], "updated_at": $0["updated_at"]]) })
        } else if path.hasPrefix("/api/me/docs/") {
            let key = request.url!.lastPathComponent
            if request.httpMethod == "PUT" {
                if key == "memory", let conflict {
                    documents[key] = .object(["key": .string(key), "body": conflict, "revision": .number(4), "updated_at": .number(2)])
                    self.conflict = nil; status = 409
                } else {
                    let payload = try JSONDecoder().decode(JSONValue.self, from: request.httpBody!)
                    documents[key] = .object(["key": .string(key), "body": payload["body"],
                        "revision": .number((documents[key]?["revision"].number ?? 0) + 1), "updated_at": .number(3)])
                }
            }
            result = documents[key] ?? .null
        }
        return (try JSONEncoder().encode(result), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}
private nonisolated struct DocsVault: SessionStoring {
    func load() -> Data? { try? JSONEncoder().encode(ServiceSession(cookie: "docs-test", csrf: "csrf", account: "test")) }
    func save(_ data: Data) throws {}
    func clear() {}
}
private nonisolated struct DocsCredentials: AppleCredentialChecking {
    func state(forUserID subject: String) async -> AppleCredentialState { .authorized }
}
