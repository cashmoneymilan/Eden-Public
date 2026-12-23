import CryptoKit
import Foundation

/// Chat bodies use the existing chat file format, with identity and day supplied by the server row.
private actor ChatWire {
    struct Snapshot: Sendable {
        let body: JSONValue
        let digest: String
        let size: Int
    }

    func snapshot(_ thread: ChatThread) throws -> Snapshot {
        try snapshot(JSONDecoder().decode(JSONValue.self, from: JSONEncoder.proto.encode(thread)))
    }

    func snapshot(_ body: JSONValue) throws -> Snapshot {
        var fields = body.object
        guard case .array(let messages) = body["messages"] else { throw ChatSyncError.invalidRow }
        // UUID-keyed dictionaries encode as alternating key/value arrays in Swift.
        fields["messages"] = .array(messages.map { message in
            var fields = message.object
            if case .array(let pairs) = message["chartControls"], pairs.count.isMultiple(of: 2) {
                let indices = stride(from: 0, to: pairs.count, by: 2)
                fields["chartControls"] = .array(indices.sorted { pairs[$0].string < pairs[$1].string }
                    .flatMap { [pairs[$0], pairs[$0 + 1]] })
            }
            return .object(fields)
        })
        fields["id"] = nil
        fields["syncID"] = nil
        fields["day"] = nil
        let body = JSONValue.object(fields)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(body)
        return Snapshot(body: body, digest: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined(), size: data.count)
    }

    func merge(local: Snapshot, remote: JSONValue) throws -> Snapshot {
        guard case .array(let remoteMessages) = remote["messages"] else { throw ChatSyncError.invalidRow }
        var fields = local.body.object
        var messages: [String: JSONValue] = [:]
        // For a shared ID, keep the local version (e.g. an approval or edited chart controls).
        for message in remoteMessages + local.body["messages"].array {
            let id = message["id"].string.lowercased()
            guard !id.isEmpty else { throw ChatSyncError.invalidRow }
            messages[id] = message
        }
        fields["messages"] = .array(messages.sorted { a, b in
            let left = a.value["date"].number ?? 0, right = b.value["date"].number ?? 0
            return left == right ? a.key < b.key : left < right
        }.map(\.value))
        fields["updated"] = .number(max(local.body["updated"].number ?? 0, remote["updated"].number ?? 0))
        return try snapshot(.object(fields))
    }

    func decodePage(_ data: Data) throws -> ChatPage {
        try JSONDecoder().decode(ChatPage.self, from: data)
    }

    func decodeRow(_ data: Data) throws -> ChatRow {
        // FastAPI can wrap a conflict row in "detail".
        if let row = try? JSONDecoder().decode(ChatRow.self, from: data) { return row }
        return try JSONDecoder().decode(Conflict.self, from: data).detail
    }

    func encodePut(day: String, snapshot: Snapshot, revision: Int?) throws -> Data {
        guard snapshot.size <= 512 * 1024 else { throw ChatSyncError.tooLarge }
        return try JSONEncoder().encode(JSONValue.object([
            "day": .string(day), "body": snapshot.body,
            "base_revision": revision.map { .number(Double($0)) } ?? .null
        ]))
    }

    func localThread(_ snapshot: Snapshot, id: UUID, serverID: String, day: String) throws -> ChatThread {
        var fields = snapshot.body.object
        fields["id"] = .string(id.uuidString)
        fields["syncID"] = .string(serverID)
        fields["day"] = .string(day)
        return try JSONDecoder.proto.decode(ChatThread.self, from: JSONEncoder().encode(JSONValue.object(fields)))
    }

    private nonisolated struct Conflict: Decodable { let detail: ChatRow }
}

private nonisolated enum ChatSyncError: Error { case invalidRow, tooLarge }
private nonisolated struct ChatRow: Decodable, Sendable {
    let id: String
    let day: String
    let revision: Int
    let deleted: Bool
    let body: JSONValue?
}
private nonisolated struct ChatPage: Decodable, Sendable {
    let threads: [ChatRow]
    let now: Double
}

@MainActor final class ChatSync {
    private nonisolated struct Acknowledgement: Codable {
        let revision: Int
        let digest: String? // nil for a tombstone
    }
    private nonisolated struct State: Codable {
        var owner: String?
        var cursor: Double?
        var rows: [String: Acknowledgement] = [:]
        var deletes: Set<String> = []
        var deleteAll = false
    }

    private weak var chat: ChatEngine?
    private let live: LiveStore
    private let url: URL?
    private let wire = ChatWire()
    private var state = State()
    private var debounce: Task<Void, Never>?
    private let refreshPass = RefreshCoalescer()
    private var refreshPending = false
    private var deleteAllGeneration = 0
    private static let path = "/api/me/chats"

    init(chat: ChatEngine, live: LiveStore, url: URL?) {
        self.chat = chat
        self.live = live
        self.url = url
        if let url, let data = try? Data(contentsOf: url),
           let saved = try? JSONDecoder().decode(State.self, from: data) { state = saved }
    }

    nonisolated static func validID(_ id: String) -> Bool {
        (1...64).contains(id.utf8.count) && id.utf8.allSatisfy {
            (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 45
        }
    }

    private var activeOwner: String? {
        guard !live.visualAudit, live.signedIn, !live.needsSignIn, let id = live.me?.id, !id.isEmpty,
              state.owner == nil || state.owner == id else { return nil }
        return id
    }

    private let journal = SnapshotWriter()

    private func scheduleJournal() {
        if let url { journal.schedule { [state] in try CacheFiles.writeAtomically(JSONEncoder().encode(state), to: url) } }
    }

    private func persist() async throws {
        scheduleJournal()
        try await journal.flush()
    }

    func changed() {
        debounce?.cancel()
        debounce = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            self?.debounce = nil
            self?.refreshPending = true
            await self?.refresh()
        }
    }

    func deleted(_ id: String) {
        guard !live.visualAudit, Self.validID(id) else { return }
        state.owner = state.owner ?? activeOwner
        state.deletes.insert(id)
        scheduleJournal()
        refreshPending = true
        Task { await refresh() }
    }

    var canDeleteAll: Bool {
        !live.visualAudit && (activeOwner != nil || (live.me == nil && state.owner != nil))
    }

    func deleteAll() {
        guard canDeleteAll, let chat else { return }
        state.owner = state.owner ?? activeOwner
        state.deletes.formUnion(chat.threads.map(\.serverID))
        state.deleteAll = true
        deleteAllGeneration += 1
        scheduleJournal()
        chat.removeAllChats()
        refreshPending = true
        Task { await refresh() }
    }

    func refresh() async {
        await refreshPass.run {
            repeat {
                self.refreshPending = false
                await self.performRefresh()
            } while self.refreshPending
        }
    }

    private func performRefresh() async {
        guard let chat, let owner = activeOwner else { return }
        do {
            state.owner = owner
            try await persist()

            // A deletion journal also covers an interruption between recording the intent and saving the chat file.
            for id in state.deletes {
                guard activeOwner == owner, await chat.applySyncedDeletion(id, ifCurrent: { self.activeOwner == owner }) else { return }
            }
            if state.deleteAll {
                let generation = deleteAllGeneration
                let deleted = state.deletes
                _ = try await live.personalRequest(Self.path, method: "DELETE", owner: owner)
                guard activeOwner == owner, generation == deleteAllGeneration else { return }
                state.deleteAll = false
                state.deletes.subtract(deleted)
                state.rows.removeAll()
                try await persist()
            }
            for id in state.deletes.sorted() where Self.validID(id) {
                let response = try await live.personalRequest(Self.path + "/" + id, method: "DELETE", owner: owner,
                                                              accepting: [404])
                guard activeOwner == owner, !state.deleteAll else { return }
                if response.status != 404 {
                    let row = try await wire.decodeRow(response.data)
                    guard activeOwner == owner, !state.deleteAll, row.id == id, row.deleted else { return }
                    state.rows[id] = Acknowledgement(revision: row.revision, digest: nil)
                } else {
                    state.rows[id] = nil
                }
                state.deletes.remove(id)
                try await persist()
            }

            guard chat.temporarySince == nil else { return }
            try await chat.flushPersistence()
            try await pull(owner: owner)
            for id in chat.history.map(\.serverID) {
                guard activeOwner == owner, !state.deleteAll, chat.temporarySince == nil, debounce == nil else { return }
                guard !state.deletes.contains(id), Self.validID(id),
                      let local = chat.syncableThread(id) else { continue }
                do { try await push(local, owner: owner) }
                catch ChatSyncError.tooLarge { continue } // Keep the full thread locally.
            }
        } catch { /* Keep pending work for the next refresh. */ }
    }

    private func pull(owner: String) async throws {
        guard let chat else { return }
        let path = Self.path + (state.cursor.map { "?since=\($0)" } ?? "")
        let response = try await live.personalRequest(path, owner: owner)
        let page = try await wire.decodePage(response.data)
        var applied = true
        for row in page.threads {
            guard activeOwner == owner, !state.deleteAll, chat.temporarySince == nil else { return }
            guard Self.validID(row.id) else { continue }
            if let known = state.rows[row.id], known.revision >= row.revision { continue }
            if state.deletes.contains(row.id) { continue }
            if row.deleted {
                guard await chat.applySyncedDeletion(row.id, ifCurrent: { self.activeOwner == owner }), activeOwner == owner, !state.deleteAll else { applied = false; continue }
                state.rows[row.id] = Acknowledgement(revision: row.revision, digest: nil)
                continue
            }
            guard let body = row.body else { continue }
            if chat.isSyncingBlocked(row.id) { applied = false; continue }
            let local = chat.syncableThread(row.id)
            if let local {
                let snapshot = try await wire.snapshot(local)
                guard canApply(row.id, owner: owner, expected: local) else { applied = false; continue }
                // Dirty local changes will use their previous revision, so the server returns a CAS conflict.
                if snapshot.digest != state.rows[row.id]?.digest { continue }
            }
            guard let snapshot = try? await wire.snapshot(body) else { continue }
            if try await apply(snapshot, row: row, expected: local, owner: owner) == false { applied = false }
        }
        guard activeOwner == owner, !state.deleteAll else { return }
        let previous = state.cursor
        if applied { state.cursor = max(previous ?? page.now, page.now) }
        do { try await persist() } catch { state.cursor = previous; throw error }
    }

    private func push(_ local: ChatThread, owner: String) async throws {
        let id = local.serverID
        let snapshot = try await wire.snapshot(local)
        guard canApply(id, owner: owner, expected: local), snapshot.digest != state.rows[id]?.digest else { return }
        var candidate = snapshot
        var revision = state.rows[id]?.revision
        var day = local.historyDay
        for attempt in 0..<2 {
            let data = try await wire.encodePut(day: day, snapshot: candidate, revision: revision)
            guard canApply(id, owner: owner, expected: local) else { return }
            let response = try await live.personalRequest(Self.path + "/" + id, method: "PUT", body: data,
                                                          owner: owner, accepting: [409])
            let row = try await wire.decodeRow(response.data)
            guard activeOwner == owner, !state.deleteAll, !state.deletes.contains(id), row.id == id else { return }
            if row.deleted {
                guard await chat?.applySyncedDeletion(id, ifCurrent: { self.activeOwner == owner }) == true, activeOwner == owner else { return }
                state.rows[id] = Acknowledgement(revision: row.revision, digest: nil)
                try await persist()
                return
            }
            if response.status == 409 {
                guard attempt == 0, let body = row.body else { return }
                candidate = try await wire.merge(local: snapshot, remote: body)
                revision = row.revision
                day = row.day
            } else {
                if attempt == 0 {
                    // If the user edited during the request, the acknowledged digest still describes the sent body.
                    state.rows[id] = Acknowledgement(revision: row.revision, digest: snapshot.digest)
                } else {
                    // If another local edit landed, keep the old base so the next pass reconciles the union.
                    guard try await apply(candidate, row: row, expected: local, owner: owner) else { return }
                }
                try await persist()
                return
            }
        }
    }

    private func canApply(_ id: String, owner: String, expected: ChatThread?) -> Bool {
        guard let chat else { return false }
        return activeOwner == owner && !state.deleteAll && !state.deletes.contains(id) && chat.temporarySince == nil
            && !chat.isSyncingBlocked(id) && chat.syncableThread(id) == expected
    }

    private func apply(_ snapshot: ChatWire.Snapshot, row: ChatRow, expected: ChatThread?, owner: String) async throws -> Bool {
        guard let chat else { return false }
        let proposed = UUID(uuidString: row.id) ?? UUID()
        let id = expected?.id ?? (chat.threads.contains { $0.id == proposed } ? UUID() : proposed)
        guard let thread = try? await wire.localThread(snapshot, id: id, serverID: row.id, day: row.day) else { return false }
        let local = try await wire.snapshot(thread)
        guard await chat.applySyncedThread(thread, ifCurrent: {
            self.canApply(row.id, owner: owner, expected: expected)
        }) else { return false }
        state.rows[row.id] = Acknowledgement(revision: row.revision, digest: local.digest)
        return true
    }
}
