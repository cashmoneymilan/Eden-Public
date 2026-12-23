import Foundation
import Testing
@testable import RelayMockups

@MainActor struct ChatSyncTests {
    @Test func conflictRetriesWithServerRevisionAndMergesMessagesInTimeOrder() async throws {
        let fixture = try Fixture()
        let earlier = Self.message("Earlier reply", at: 1)
        let question = Self.message("Question", at: 2)
        let localReply = Self.message("Local reply", at: 3)
        let remoteReply = Self.message("Other device reply", at: 4)
        var local = Self.thread([question])
        #expect(await fixture.chat.applySyncedThread(local))
        await fixture.live.syncAccount()
        await fixture.sync.refresh()

        local.messages.append(localReply)
        #expect(await fixture.chat.applySyncedThread(local))
        var remote = local
        remote.messages = [remoteReply, question, earlier]
        await fixture.transport.setConflict(try Self.row(remote, revision: 2))
        await fixture.sync.refresh()

        let puts = await fixture.transport.requests.filter { $0.httpMethod == "PUT" }
        #expect(puts.map { $0.url?.lastPathComponent } == Array(repeating: local.serverID, count: 3))
        let bodies = try puts.map { try Self.json(#require($0.httpBody)) }
        #expect(bodies.map { $0["base_revision"] } == [.null, .number(1), .number(2)])
        let expected = [earlier, question, localReply, remoteReply]
        #expect(bodies.last?["body"]["messages"].array.map { $0["id"].string } == expected.map { $0.id.uuidString })
        #expect(fixture.chat.history.first?.messages == expected)
        #expect(puts.last?.value(forHTTPHeaderField: "Cookie") == "nutrition_session=chat-test")
        #expect(puts.last?.value(forHTTPHeaderField: "x-csrf-token") == "test-token")
        #expect(ChatSync.validID(local.serverID))

        await fixture.sync.refresh()
        #expect(await fixture.transport.requests.filter { $0.httpMethod == "PUT" }.count == 3)
    }

    @Test func reloadUsesServerCursorAndRevisionThenAppliesTombstoneWithoutEcho() async throws {
        let fixture = try Fixture()
        var thread = Self.thread([Self.message("Saved on another device", at: 1)])
        thread.syncID = "another-device-45"
        await fixture.transport.setPage(try [Self.row(thread, revision: 7)], now: 1234.75)
        await fixture.live.syncAccount()
        await fixture.sync.refresh()
        #expect(fixture.chat.history.first?.serverID == thread.serverID)
        #expect(fixture.chat.history.first?.historyDay == "2026-10-18")

        let chat = ChatEngine(store: fixture.store, fileURL: fixture.chatURL)
        let restarted = ChatSync(chat: chat, live: fixture.live, url: fixture.stateURL)
        let restored = try #require(chat.history.first)
        var changed = restored
        changed.messages.append(Self.message("Local edit after relaunch", at: 2))
        #expect(await chat.applySyncedThread(changed))

        // Ignore a stale tombstone, then send the edit with the persisted revision.
        await fixture.transport.setPage(try [Self.row(thread, revision: 6, deleted: true)], now: 1235)
        await restarted.refresh()
        let requests = await fixture.transport.requests
        let pulls = requests.filter { $0.httpMethod == "GET" && $0.url?.path == "/api/me/chats" }
        #expect(pulls.map { $0.url?.query } == [nil, "since=1234.75"])
        let put = try #require(requests.last { $0.httpMethod == "PUT" })
        #expect(try Self.json(#require(put.httpBody))["base_revision"] == .number(7))

        await fixture.transport.setPage(try [Self.row(thread, revision: 9, deleted: true)], now: 1236)
        await restarted.refresh()
        #expect(chat.history.isEmpty)
        #expect(ChatEngine(store: fixture.store, fileURL: fixture.chatURL).history.isEmpty)
        #expect(await fixture.transport.requests.filter { $0.httpMethod == "DELETE" }.isEmpty)
    }

    @Test func deletesOneThreadAndThenDeletesAllThroughTheCollectionEndpoint() async throws {
        let fixture = try Fixture()
        let thread = Self.thread([Self.message("Local thread", at: 1)])
        #expect(await fixture.chat.applySyncedThread(thread))
        await fixture.live.syncAccount()
        await fixture.sync.refresh()

        fixture.chat.sync = fixture.sync
        fixture.chat.delete(thread.id)
        await fixture.sync.refresh()
        fixture.chat.deleteAll()
        await fixture.sync.refresh()

        let deletes = await fixture.transport.requests.filter { $0.httpMethod == "DELETE" }
        #expect(deletes.map { $0.url?.path } == ["/api/me/chats/" + thread.serverID, "/api/me/chats"])
        #expect(fixture.chat.history.isEmpty)
    }

    @Test func idsFollowTheServerPathContract() {
        #expect(ChatSync.validID("az-AZ-09"))
        #expect(ChatSync.validID(String(repeating: "x", count: 64)))
        for invalid in ["", String(repeating: "x", count: 65), "a/b", "a?b", "a_b", "a%20b", "café"] {
            #expect(!ChatSync.validID(invalid))
        }
    }

    @Test func temporaryThreadLeavesNoSavedOrUploadedContent() async throws {
        let fixture = try Fixture()
        let message = Self.message("Temporary request", at: 1)
        var thread = Self.thread([message])
        thread.title = message.text
        fixture.chat.temporarySince = message.date
        #expect(await fixture.chat.applySyncedThread(thread))
        await fixture.live.syncAccount()
        await fixture.sync.refresh()
        #expect(ChatEngine(store: fixture.store, fileURL: fixture.chatURL).history.isEmpty)

        fixture.chat.endTemporary()
        await fixture.sync.refresh()
        #expect(fixture.chat.threads.isEmpty)
        #expect(await fixture.transport.requests.filter { $0.httpMethod == "PUT" }.isEmpty)
    }

    @Test func diagnosticsEncodeNestedJSONAndRetryFromDisk() async throws {
        let fixture = try Fixture()
        await fixture.live.syncAccount()
        let url = fixture.stateURL.deletingLastPathComponent().appending(path: "diagnostics.json")
        let original = DiagnosticQueue(url: url, live: fixture.live)
        let payload = Data(#"{"callStack":{"threads":[{"crashed":true,"frames":[1,2]}]},"exception":null}"#.utf8)
        let report = try DiagnosticReport(kind: .crash, appVersion: String(repeating: "a", count: 40),
                                          osVersion: String(repeating: "b", count: 70), json: payload)
        await fixture.transport.setOffline(true)
        await original.enqueue([report])
        await fixture.transport.setOffline(false)
        let restarted = DiagnosticQueue(url: url, live: fixture.live)
        await restarted.retry()
        await DiagnosticQueue(url: url, live: fixture.live).retry()

        let posts = await fixture.transport.requests.filter { $0.url?.path == "/api/me/diagnostics" }
        #expect(posts.count == 2) // First attempt was offline, then one successful retry.
        let body = try Self.json(#require(posts.last?.httpBody))
        #expect(body["kind"] == .string("crash"))
        #expect(body["app_version"].string.count == 32)
        #expect(body["os_version"].string.count == 64)
        #expect(body["payload"] == (try Self.json(payload)))
    }

    private static func message(_ text: String, at second: Double) -> ChatMessage {
        ChatMessage(role: .assistant, text: text, date: Date(timeIntervalSince1970: 1_792_324_800 + second))
    }

    private static func thread(_ messages: [ChatMessage]) -> ChatThread {
        ChatThread(title: "Conversation", created: messages[0].date, updated: messages.last!.date,
                   messages: messages, day: "2026-10-18")
    }

    private static func row(_ thread: ChatThread, revision: Int, deleted: Bool = false) throws -> JSONValue {
        .object(["id": .string(thread.serverID), "day": .string(thread.historyDay),
                 "revision": .number(Double(revision)), "updated_at": .number(1234), "deleted": .bool(deleted),
                 "body": deleted ? .null : try json(JSONEncoder.proto.encode(thread))])
    }

    private static func json(_ data: Data) throws -> JSONValue {
        try JSONDecoder().decode(JSONValue.self, from: data)
    }

    private final class Fixture {
        let transport = ChatTransportMock()
        let directory = FileManager.default.temporaryDirectory.appending(path: "chat-sync-" + UUID().uuidString)
        let chatURL: URL
        let stateURL: URL
        let live: LiveStore
        let store: AppStore
        let chat: ChatEngine
        let sync: ChatSync

        init() throws {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            chatURL = directory.appending(path: "chats.json")
            stateURL = directory.appending(path: "state.json")
            live = LiveStore(transport: transport, vault: ChatTestVault(), credentials: ChatTestCredentials(), connectivity: nil,
                             cacheDirectory: directory, legacyCacheFile: nil, observeLifecycle: false)
            store = AppStore(usesLiveData: false, persists: false)
            chat = ChatEngine(store: store, fileURL: chatURL)
            sync = ChatSync(chat: chat, live: live, url: stateURL)
        }

        deinit { try? FileManager.default.removeItem(at: directory) }
    }
}

private actor ChatTransportMock: HTTPTransport {
    var requests: [URLRequest] = []
    private var page: [JSONValue] = []
    private var now: Double = 1000
    private var rows: [String: JSONValue] = [:]
    private var conflict: JSONValue?
    private var offline = false

    func setPage(_ rows: [JSONValue], now: Double) {
        page = rows
        self.now = now
        for row in rows where row["revision"].number ?? 0 > self.rows[row["id"].string]?["revision"].number ?? 0 {
            self.rows[row["id"].string] = row
        }
    }
    func setConflict(_ row: JSONValue) { conflict = row }
    func setOffline(_ offline: Bool) { self.offline = offline }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        guard !offline else { throw URLError(.notConnectedToInternet) }
        let url = try #require(request.url)
        let id = url.lastPathComponent
        var status = 200
        var result = JSONValue.object([:])
        switch (request.httpMethod, url.path) {
        case (_, "/api/me"):
            result = .object(["id": .string("chat-user"), "time_zone": .string(TimeZone.current.identifier)])
        case ("GET", "/api/me/chats"):
            result = .object(["threads": .array(page), "now": .number(now)])
        case ("DELETE", "/api/me/chats"):
            result = .object(["deleted": .number(Double(rows.count))])
            rows.removeAll()
        case ("PUT", _) where url.path.hasPrefix("/api/me/chats/"):
            if let conflict {
                status = 409
                rows[id] = conflict
                result = .object(["detail": conflict])
                self.conflict = nil
            } else {
                let payload = try JSONDecoder().decode(JSONValue.self, from: #require(request.httpBody))
                result = .object(["id": .string(id), "day": payload["day"], "body": payload["body"],
                                  "deleted": .bool(false), "revision": .number((rows[id]?["revision"].number ?? 0) + 1)])
                rows[id] = result
            }
        case ("DELETE", _) where url.path.hasPrefix("/api/me/chats/"):
            result = .object(["id": .string(id), "day": rows[id]?["day"] ?? .string("2026-10-18"), "body": .null,
                              "deleted": .bool(true), "revision": .number((rows[id]?["revision"].number ?? 0) + 1)])
            rows[id] = result
        default: break
        }
        return (try JSONEncoder().encode(result), HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}

private nonisolated struct ChatTestVault: SessionStoring {
    func load() -> Data? { try? JSONEncoder().encode(ServiceSession(cookie: "chat-test", csrf: "test-token", account: "chat-user")) }
    func save(_ data: Data) throws {}
    func clear() {}
}

private nonisolated struct ChatTestCredentials: AppleCredentialChecking {
    func state(forUserID subject: String) async -> AppleCredentialState { .authorized }
}
