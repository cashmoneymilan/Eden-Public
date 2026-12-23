import Foundation

// Pure, platform-neutral pieces of the Life sync layer: injectable seams for the network,
// session storage, Apple credential checks and connectivity, the response classifier used by
// the write queue, retry backoff, and per-domain cache persistence. Compiled by both the app
// target and the SwiftPM test package.

// MARK: - Injectable seams

nonisolated protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

nonisolated protocol SessionStoring: Sendable {
    func load() -> Data?
    func save(_ data: Data) throws
    func clear()
}

nonisolated enum AppleCredentialState: Sendable, Equatable {
    case authorized, revoked, notFound, transferred
    /// The check itself failed (offline, simulator quirks). Treated as "keep the session".
    case unknown
}

nonisolated protocol AppleCredentialChecking: Sendable {
    /// Never throws: failures are reported as `.unknown`.
    func state(forUserID subject: String) async -> AppleCredentialState
}

@MainActor protocol ConnectivityMonitoring: AnyObject {
    /// Calls `onChange` with `true` when a usable network path exists. May call immediately.
    func start(_ onChange: @escaping @MainActor (Bool) -> Void)
    func stop()
}

nonisolated struct ServiceSession: Codable, Sendable, Equatable {
    let cookie: String
    let csrf: String
    let account: String
    var appleSubject: String? = nil
    var personID: UUID? = nil // From /api/me, retained with this session for offline Plus access.
}

// MARK: - Response classification for POST /api/commands

nonisolated enum CommandResponse: Equatable, Sendable {
    /// Server stored the write. Readback must still confirm it before the queue item is removed.
    case accepted(entryID: String, needsAnswer: Bool, questions: [String])
    /// Server queued the sheet write itself; resend the same request later.
    case syncPending(message: String)
    case unauthorized
    /// The server refused this exact request. Resending it unchanged will not help.
    case rejected(message: String, status: Int)
    /// Temporary problem (5xx, rate limit, malformed acknowledgement). Retry with backoff.
    case transient(message: String, status: Int?)

    static func classify(status: Int, body: JSONValue) -> CommandResponse {
        switch status {
        case 200..<300:
            let state = body["status"].string
            if state == "syncPending" {
                return .syncPending(message: "Server sync pending; unchanged request retained.")
            }
            let entry = body["entryId"].string
            guard ["saved", "needsClarification"].contains(state), !entry.isEmpty else {
                return .transient(message: "Unexpected save acknowledgement. Request retained.", status: status)
            }
            let questions = body["questions"].array.map(\.string).filter { !$0.isEmpty }
            return .accepted(entryID: entry, needsAnswer: state == "needsClarification", questions: questions)
        case 401:
            return .unauthorized
        case 503 where body["error"]["code"].string == "NEEDS_DATABASE":
            // MARK: care — the service has no database for care records yet; retrying cannot help.
            return .rejected(message: errorMessage(body), status: status)
        case 408, 425, 429, 500...599:
            let reason = errorMessage(body)
            let text = reason.isEmpty ? "Service unavailable (\(status)). Request retained." : reason
            return .transient(message: text, status: status)
        default:
            let reason = errorMessage(body)
            let text = reason.isEmpty ? "The service refused this request (\(status))." : reason
            return .rejected(message: text, status: status)
        }
    }

    static func errorMessage(_ body: JSONValue) -> String {
        let message = body["error"]["message"].string
        if !message.isEmpty { return message }
        let detail = body["detail"]
        if !detail.string.isEmpty { return detail.string }
        // FastAPI validation errors: [{"loc": [...], "msg": "..."}]
        return detail.array.map { $0["msg"].string }.filter { !$0.isEmpty }.joined(separator: "; ")
    }
}

// MARK: - Backoff

nonisolated struct BackoffPolicy: Sendable {
    var base: TimeInterval = 2
    var cap: TimeInterval = 300

    /// Delay after the `attempt`-th consecutive failure (1-based): 2, 4, 8 … capped at 5 minutes.
    func delay(afterAttempt attempt: Int) -> TimeInterval {
        let exponent = Double(max(0, attempt - 1))
        return min(cap, base * pow(2, min(exponent, 30)))
    }
    static let standard = BackoffPolicy()
}

// MARK: - Per-domain cache persistence

nonisolated enum CacheDomain: String, CaseIterable, Sendable {
    case workspace, health, context, training, groceries
    case trends, body   // MARK: Trends & body
    var fileName: String { rawValue + ".json" }
}

nonisolated struct QueueFile: Codable, Sendable {
    var version = 1
    var items: [PendingCommand] = []
    var receipts: [SaveReceipt] = []
}

nonisolated struct MetaFile: Codable, Sendable {
    var verified: VerifiedWorkspace?
}

nonisolated struct LoadedCache: Sendable {
    var cache = ServiceCache()
    var receipts: [SaveReceipt] = []
    var verified: VerifiedWorkspace?
    /// The unsent queue could not be decoded. It was moved aside, not deleted, and writes stay
    /// locked until the owner explicitly discards it.
    var queueUnreadable = false
    var notes: [String] = []
}

nonisolated enum CacheFiles {
    static let queue = "queue.json"
    static let meta = "meta.json"
    static let unreadableQueue = "queue.unreadable.json"

    static func writeAtomically(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
        #else
        try data.write(to: url, options: [.atomic])
        #endif
    }

    static func quarantine(_ url: URL, as name: String? = nil) {
        let stamp = Int(Date().timeIntervalSince1970)
        let target = url.deletingLastPathComponent()
            .appending(path: name ?? "\(url.deletingPathExtension().lastPathComponent).corrupt-\(stamp).json")
        try? FileManager.default.removeItem(at: target)
        try? FileManager.default.moveItem(at: url, to: target)
    }

    /// True when a queue file is JSON whose unsent list is empty (its receipts are for saves the server already has).
    static func hasNoUnsentItems(_ url: URL) -> Bool {
        guard let data = try? Data(contentsOf: url),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return (object["items"] as? [Any])?.isEmpty == true
    }

    /// Synchronous load used once at launch. Migrates the legacy single-file cache if present.
    static func load(directory: URL, legacyFile: URL?, includeSnapshots: Bool = true) -> LoadedCache {
        var loaded = LoadedCache()
        let fm = FileManager.default
        let queueURL = directory.appending(path: queue)
        if let legacyFile, fm.fileExists(atPath: legacyFile.path), !fm.fileExists(atPath: queueURL.path) {
            migrateLegacy(legacyFile, into: directory, notes: &loaded.notes)
        }
        let unreadableURL = directory.appending(path: unreadableQueue)
        if fm.fileExists(atPath: unreadableURL.path) {
            // A set-aside queue with nothing unsent can't lose anything: keep it for reference and save again.
            // (Oct 2026: saving stayed paused for two days over a set-aside queue holding 0 unsent items.)
            if hasNoUnsentItems(unreadableURL) {
                quarantine(unreadableURL, as: "queue.recovered-\(Int(Date().timeIntervalSince1970)).json")
                loaded.notes.append("Saving resumed. An old sync file with nothing unsent was set aside.")
            } else {
                loaded.queueUnreadable = true
            }
        }
        if fm.fileExists(atPath: queueURL.path) {
            do {
                let file = try JSONDecoder().decode(QueueFile.self, from: Data(contentsOf: queueURL))
                loaded.cache.outbox = file.items
                loaded.receipts = file.receipts
            } catch {
                if hasNoUnsentItems(queueURL) {
                    quarantine(queueURL, as: "queue.recovered-\(Int(Date().timeIntervalSince1970)).json")
                } else {
                    quarantine(queueURL, as: unreadableQueue)
                    loaded.queueUnreadable = true
                }
            }
        }
        let metaURL = directory.appending(path: meta)
        if fm.fileExists(atPath: metaURL.path) {
            do { loaded.verified = try JSONDecoder().decode(MetaFile.self, from: Data(contentsOf: metaURL)).verified }
            catch { quarantine(metaURL); loaded.notes.append("Workbook verification will be repeated.") }
        }
        if includeSnapshots { loadSnapshots(directory, into: &loaded) }
        return loaded
    }

    static func loadSnapshots(_ directory: URL, into loaded: inout LoadedCache) {
        let fm = FileManager.default
        for domain in CacheDomain.allCases {
            let url = directory.appending(path: domain.fileName)
            guard fm.fileExists(atPath: url.path) else { continue }
            do {
                let value = try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: url))
                switch domain {
                case .workspace: loaded.cache.workspace = value
                case .health: loaded.cache.health = value
                case .context: loaded.cache.context = value
                case .training: loaded.cache.training = value == .null ? nil : value
                case .trends: loaded.cache.trends = value == .null ? nil : value
                case .groceries: loaded.cache.groceries = value == .null ? nil : value
                case .body: loaded.cache.body = value == .null ? nil : value
                }
            } catch {
                quarantine(url)
                loaded.notes.append("Cached \(domain.rawValue) could not be read and will be refreshed.")
            }
        }
    }

    private static func migrateLegacy(_ legacy: URL, into directory: URL, notes: inout [String]) {
        do {
            let old = try JSONDecoder().decode(ServiceCache.self, from: Data(contentsOf: legacy))
            let encoder = JSONEncoder()
            try writeAtomically(encoder.encode(old.workspace), to: directory.appending(path: CacheDomain.workspace.fileName))
            try writeAtomically(encoder.encode(old.health), to: directory.appending(path: CacheDomain.health.fileName))
            try writeAtomically(encoder.encode(old.context), to: directory.appending(path: CacheDomain.context.fileName))
            try writeAtomically(encoder.encode(old.training ?? .null), to: directory.appending(path: CacheDomain.training.fileName))
            try writeAtomically(encoder.encode(QueueFile(items: old.outbox)), to: directory.appending(path: queue))
            let done = legacy.deletingLastPathComponent().appending(path: "production-cache-v1.migrated.json")
            try? FileManager.default.removeItem(at: done)
            try FileManager.default.moveItem(at: legacy, to: done)
        } catch {
            // The legacy file holds the old queue; keep it aside and lock writes until the owner decides.
            let target = directory.appending(path: unreadableQueue)
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: target)
            if (try? FileManager.default.moveItem(at: legacy, to: target)) == nil {
                try? writeAtomically(Data("unreadable".utf8), to: target)
            }
            notes.append("Saved sync state could not be read.")
        }
    }
}

/// Serial, off-main-thread writer. Each write carries a sequence number so an older snapshot can
/// never overwrite a newer one, and snapshot writes are debounced.
actor CacheFileWriter {
    private let directory: URL
    private var written: [String: Int] = [:]
    private var pending: [String: (seq: Int, value: any Encodable & Sendable)] = [:]
    private var flushTask: Task<Void, Never>?

    init(directory: URL) { self.directory = directory }

    func write(_ name: String, seq: Int, value: any Encodable & Sendable) throws {
        if let p = pending[name], p.seq <= seq { pending[name] = nil }
        guard seq > (written[name] ?? -1) else { return }
        let data = try JSONEncoder().encode(value)
        try CacheFiles.writeAtomically(data, to: directory.appending(path: name))
        written[name] = seq
    }

    func schedule(_ name: String, seq: Int, value: any Encodable & Sendable, delay: Duration) {
        if let existing = pending[name], existing.seq > seq { return }
        pending[name] = (seq, value)
        guard flushTask == nil else { return }
        flushTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            await self?.flush()
        }
    }

    func flush() {
        flushTask = nil
        let items = pending
        pending = [:]
        for (name, item) in items.sorted(by: { $0.key < $1.key }) {
            try? write(name, seq: item.seq, value: item.value)
        }
    }

    func remove(_ names: [String], seq: Int) {
        for name in names {
            pending[name] = nil
            written[name] = seq
            try? FileManager.default.removeItem(at: directory.appending(path: name))
        }
    }

    func discardUnreadableQueue() {
        let url = directory.appending(path: CacheFiles.unreadableQueue)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let stamp = Int(Date().timeIntervalSince1970)
        let target = directory.appending(path: "queue.discarded-\(stamp).json")
        try? FileManager.default.moveItem(at: url, to: target)
    }
}

@MainActor final class LocalCacheStore {
    let directory: URL
    let legacyFile: URL?
    let debounce: Duration
    private let writer: CacheFileWriter
    private var sequence = 0
    private var lastHandoff: Task<Void, Never>?

    init(directory: URL, legacyFile: URL?, debounce: Duration = .milliseconds(600)) {
        self.directory = directory
        self.legacyFile = legacyFile
        self.debounce = debounce
        self.writer = CacheFileWriter(directory: directory)
    }

    func loadQueueAndMeta() -> LoadedCache {
        CacheFiles.load(directory: directory, legacyFile: legacyFile, includeSnapshots: false)
    }

    private func nextSeq() -> Int { sequence += 1; return sequence }

    /// Debounced, best-effort: server snapshots can always be fetched again.
    func schedule(_ domain: CacheDomain, _ value: JSONValue) {
        let seq = nextSeq()
        let writer = self.writer, delay = debounce, previous = lastHandoff
        // Chain hand-offs so the writer sees them in call order and `flush()` can wait for them.
        lastHandoff = Task {
            await previous?.value
            await writer.schedule(domain.fileName, seq: seq, value: value, delay: delay)
        }
    }

    /// Durable: returns only after the queue is on disk.
    func writeQueue(_ file: QueueFile) async throws {
        try await writer.write(CacheFiles.queue, seq: nextSeq(), value: file)
    }

    func writeMeta(_ meta: MetaFile) async throws {
        try await writer.write(CacheFiles.meta, seq: nextSeq(), value: meta)
    }

    func flush() async {
        await lastHandoff?.value
        await writer.flush()
    }

    func removeSnapshots() async {
        await lastHandoff?.value
        await writer.remove(CacheDomain.allCases.map(\.fileName), seq: nextSeq())
    }

    func discardUnreadableQueue() async { await writer.discardUnreadableQueue() }
}
