import Foundation
import Observation
#if canImport(UIKit)
import UIKit
#endif

nonisolated struct ServiceFailure: LocalizedError {
    let status: Int
    let message: String
    var document: JSONValue? = nil
    var errorDescription: String? { message }
}

/// Server-of-record store for Life. Ported unchanged in behaviour from the production app
/// (life-rebuild HealthPanelNative/HealthPanel/LiveStore.swift); keep the two in step.
///
/// Writes go through a durable, ordered queue keyed by stable request IDs. A write is acknowledged
/// as saved only after the server returns it and a readback matches; until then it stays queued on
/// disk and is resent (the server dedupes by request_id). The queue drains on launch, on reconnect,
/// on foreground, after any successful request, and on a backoff timer.
@MainActor @Observable final class LiveStore {
    nonisolated static let base: URL = {
        #if DEBUG && targetEnvironment(simulator)
        // DEBUG simulator only: `--life-server http://127.0.0.1:PORT` talks to a local fake backend
        // (nutrition-tool/tests/food_sim_server.py) for end-to-end runs. Loopback hosts only.
        if let value = LaunchArgs.value("--life-server"),
           let url = URL(string: value), ["127.0.0.1", "localhost"].contains(url.host ?? "") {
            return url
        }
        #endif
        return serverURL(info: Bundle.main.infoDictionary ?? [:])
    }()

    nonisolated static func serverURL(info: [String: Any]) -> URL {
        if let value = info["LifeServerURL"] as? String, !value.isEmpty, let url = URL(string: value) {
            return url
        }
        return URL(string: "https://example.invalid")!
    }
    nonisolated static let workbook = "local-preview"

    var cache = ServiceCache()
    var groceriesIssue: String?
    var account = ""
    var busy = false
    var issue: String?
    var healthIssue: String?
    var trainingIssue: String?
    var trendsIssue: String?
    var bodyIssue: String?
    var message: String?

    /// The server rejected the session (401) or Apple revoked it. Queued saves are kept and resume
    /// after the next successful sign-in.
    private(set) var needsSignIn = false
    /// `nil` until the first network path update arrives.
    private(set) var isOnline: Bool?
    private(set) var isDraining = false
    /// Recently settled writes (saved / needs answer), newest last, capped at 50.
    private(set) var receipts: [SaveReceipt] = []
    /// Last production workbook identity this device verified with the server (persisted).
    private(set) var verified: VerifiedWorkspace?
    /// The on-disk queue could not be read; it was moved aside and writes stay locked until
    /// `resetLocalCache(includingQueue: true)`.
    private(set) var queueUnreadable = false
    private(set) var storageFailed = false

    var signedIn: Bool { session != nil }
    var visualAudit: Bool {
        #if DEBUG && targetEnvironment(simulator)
        return LaunchArgs.has("--visual-audit")
        #else
        return false
        #endif
    }
    var workspace: JSONValue { cache.workspace }
    var summary: JSONValue { workspace["summary"] }
    var currentDay: Bool { summary["date"].string == JSONValue.personDay() }
    /// True when a save can be accepted into the durable queue (it may still be sent later).
    var writesEnabled: Bool {
        !visualAudit && !storageFailed && (session != nil || needsSignIn) && workbookVerified
    }
    var whoop: JSONValue { cache.health["sources"]["whoop"]["records"].array.first ?? .null }
    var weight: JSONValue { cache.health["sources"]["scale"]["records"].array.first ?? .null }

    var queueItems: [PendingCommand] { cache.outbox }
    /// Writes not yet acknowledged and not rejected (queued or sending).
    var pendingCount: Int { cache.outbox.filter { !$0.blocked }.count }
    /// Writes the server rejected; they need Discard or Edit & resend.
    var blockedCount: Int { cache.outbox.filter(\.blocked).count }

    func requestState(for id: String) -> RequestState? {
        if let item = cache.outbox.first(where: { $0.id == id }) { return item.state }
        return receipts.last(where: { $0.requestID == id })?.state
    }

    private var session: ServiceSession?
    private let transport: HTTPTransport
    private let vault: SessionStoring
    private let credentials: AppleCredentialChecking
    private let connectivity: ConnectivityMonitoring?
    private let backoff: BackoffPolicy
    private let files: LocalCacheStore?
    private let settleTimeout: Duration
    private var restoringSnapshots: Task<Void, Never>?
    @ObservationIgnored private var drainTask: Task<Void, Never>?
    @ObservationIgnored private var retryTimer: Task<Void, Never>?
    @ObservationIgnored private var lifecycleObservers: [NSObjectProtocol] = []
    @ObservationIgnored lazy var cartesiaVoice = CartesiaVoice(server: self)

    private var workbookVerified: Bool {
        guard let v = verified, v.workbook == Self.workbook else { return false }
        let env = workspace["environment"]
        if env == .null { return restoringSnapshots == nil && v.writesEnabled }
        return env["workbook"].string == Self.workbook && env["writesEnabled"].bool
    }
    private var canSend: Bool {
        session != nil && !needsSignIn && !storageFailed && !visualAudit && workbookVerified && isOnline != false
    }

    init(transport: HTTPTransport = URLSessionTransport(),
         vault: SessionStoring = KeychainSessionVault(),
         credentials: AppleCredentialChecking = AppleIDCredentialChecker(),
         connectivity: ConnectivityMonitoring? = PathConnectivityMonitor(),
         cacheDirectory: URL = URL.documentsDirectory.appending(path: "life-cache"),
         legacyCacheFile: URL? = URL.documentsDirectory.appending(path: "production-cache-v1.json"),
         backoff: BackoffPolicy = .standard,
         persistenceDebounce: Duration = .milliseconds(600),
         settleTimeout: Duration = .seconds(10),
         observeLifecycle: Bool = true) {
        self.transport = transport
        self.vault = vault
        self.credentials = credentials
        self.backoff = backoff
        self.settleTimeout = settleTimeout
        var auditMode = false
        #if DEBUG && targetEnvironment(simulator)
        auditMode = LaunchArgs.has("--visual-audit")
        #endif
        // Visual-audit snapshot screens are read-only: never persist, never send.
        let store = auditMode ? nil : LocalCacheStore(directory: cacheDirectory, legacyFile: legacyCacheFile,
                                                      debounce: persistenceDebounce)
        self.files = store
        self.connectivity = auditMode ? nil : connectivity
        if let data = vault.load(), let saved = try? JSONDecoder().decode(ServiceSession.self, from: data) {
            session = saved; account = saved.account
        }
        guard let store else {
            let url = URL.documentsDirectory.appending(path: "visual-audit.json")
            restoringSnapshots = Task {
                if let snapshot = await Task.detached(operation: {
                    try? JSONDecoder().decode(ServiceCache.self, from: Data(contentsOf: url))
                }).value { cache = snapshot }
                restoringSnapshots = nil
            }
            return
        }
        let fm = FileManager.default
        let migrate = legacyCacheFile.map { fm.fileExists(atPath: $0.path) } == true
            && !fm.fileExists(atPath: cacheDirectory.appending(path: CacheFiles.queue).path)
        if migrate {
            // The legacy file combines the queue with all server snapshots. Keep writes
            // locked until migration has restored its verification and pending commands.
            restoringSnapshots = Task {
                let loaded = await Task.detached {
                    CacheFiles.load(directory: cacheDirectory, legacyFile: legacyCacheFile)
                }.value
                installCache(loaded)
                restoringSnapshots = nil
            }
        } else {
            installCache(store.loadQueueAndMeta())
            if CacheDomain.allCases.contains(where: { FileManager.default.fileExists(atPath: cacheDirectory.appending(path: $0.fileName).path) }) {
                restoringSnapshots = Task {
                    var restored = await Task.detached {
                        var loaded = LoadedCache()
                        CacheFiles.loadSnapshots(cacheDirectory, into: &loaded)
                        return loaded
                    }.value
                    // The queue is usable during restoration and has independent durability.
                    restored.cache.outbox = cache.outbox
                    cache = restored.cache
                    if issue == nil, let note = restored.notes.first { message = note }
                    restoringSnapshots = nil
                }
            }
        }
        connectivity?.start { [weak self] online in self?.connectivityChanged(online) }
        if observeLifecycle { observeAppLifecycle() }
    }

    private func installCache(_ loaded: LoadedCache) {
        cache = loaded.cache
        receipts = loaded.receipts
        verified = loaded.verified
        queueUnreadable = loaded.queueUnreadable
        if queueUnreadable {
            storageFailed = true
            issue = Self.unreadableQueueMessage
        } else if let note = loaded.notes.first {
            message = note
        }
    }

    func awaitCachedSnapshots() async { await restoringSnapshots?.value }

    @MainActor private final class DrainPass { var finished = false }

    static let unreadableQueueMessage =
        "Saved sync state could not be read. It was kept aside and saving is paused. Reset the local cache to continue."

    func records(_ kind: String) -> [JSONValue] { workspace["records"][kind].array }

    // MARK: Sign-in

    func appleChallenge() async throws -> JSONValue {
        let (data, response) = try await request("/api/auth/apple/challenge", method: "POST", authenticated: false)
        let result = (try? JSONDecoder().decode(JSONValue.self, from: data)) ?? .null
        guard response.statusCode == 200, !result["nonce"].string.isEmpty else {
            let detail = result["detail"].string
            throw EntryError.invalid(detail.isEmpty ? "Sign-in is temporarily unavailable. Please try again." : detail)
        }
        return result
    }

    func signInApple(token: String, challenge: String) async {
        guard !busy else { return }
        busy = true; defer { busy = false }
        issue = nil
        var saved = false
        do {
            let body = try JSONEncoder().encode(["identity_token": token, "challenge": challenge])
            let (data, response) = try await request("/api/auth/apple", method: "POST", body: body, authenticated: false)
            let result = (try? JSONDecoder().decode(JSONValue.self, from: data)) ?? .null
            guard response.statusCode == 200, !result["csrf"].string.isEmpty, !result["appleSubject"].string.isEmpty,
                  let cookie = Self.sessionCookie(response) else {
                let detail = result["detail"].string
                throw EntryError.invalid(detail.isEmpty ? "Sign-in could not be verified. Please try again." : detail)
            }
            let s = ServiceSession(cookie: cookie, csrf: result["csrf"].string,
                                   account: result["agent"].string, appleSubject: result["appleSubject"].string)
            try vault.save(JSONEncoder().encode(s))
            adopt(s); saved = true
            try await loadWorkspace()
            await drainQueue(force: true)
            await loadSources()
        } catch {
            if !saved { session = nil; account = ""; vault.clear() }
            issue = error.localizedDescription
        }
    }

    func signIn(name: String, password: String) async {
        guard !busy else { return }
        busy = true; defer { busy = false }
        issue = nil
        var authenticatedSessionSaved = false
        do {
            var q = URLComponents()
            q.queryItems = [.init(name: "account", value: name), .init(name: "password", value: password)]
            let body = (q.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
            let (_, response) = try await request("/login", method: "POST", body: body,
                                                  type: "application/x-www-form-urlencoded", authenticated: false)
            guard response.statusCode == 303, let cookie = Self.sessionCookie(response) else {
                throw EntryError.invalid("Sign-in failed. Check your existing Health Panel account and password.")
            }
            me = nil
            session = ServiceSession(cookie: cookie, csrf: "", account: name)
            let info = try await json("/api/session")
            let s = ServiceSession(cookie: cookie, csrf: info["csrf"].string, account: info["agent"].string)
            guard !s.csrf.isEmpty else { throw EntryError.invalid("Sign-in did not return a protected session.") }
            try vault.save(JSONEncoder().encode(s))
            adopt(s); authenticatedSessionSaved = true
            try await loadWorkspace()
            await drainQueue(force: true)
            await loadSources()
        } catch {
            if !authenticatedSessionSaved { session = nil; account = ""; vault.clear() }
            issue = error.localizedDescription
        }
    }

    private func adopt(_ s: ServiceSession) {
        me = nil
        session = s; account = s.account; needsSignIn = false
        if issue == Self.sessionExpiredMessage { issue = nil }
    }

    private static func sessionCookie(_ response: HTTPURLResponse) -> String? {
        guard let header = response.value(forHTTPHeaderField: "Set-Cookie") else { return nil }
        return HTTPCookie.cookies(withResponseHeaderFields: ["Set-Cookie": header], for: base)
            .first { $0.name == "nutrition_session" }?.value
    }

    /// Ends the session on this device. Queued saves are kept and send after the next sign-in.
    func signOut() async {
        guard !busy else { return }
        busy = true; defer { busy = false }
        do { _ = try await json("/logout", method: "POST") } catch {
            issue = "Local sign-out completed. Server session expires automatically if revocation was unavailable."
        }
        session = nil; account = ""; needsSignIn = false; vault.clear(); me = nil
        verified = nil
        await persistMeta()
    }

    static let sessionExpiredMessage = "Your Life session ended. Sign in again; queued saves are kept and will send afterwards."

    /// 401 or revoked Apple ID: drop the dead cookie, keep the queue and all form data in it.
    private func handleUnauthorized() {
        me = nil
        session = nil
        vault.clear()
        needsSignIn = true
        retryTimer?.cancel()
        for i in cache.outbox.indices where cache.outbox[i].state == .sending { cache.outbox[i].state = .queued }
        issue = Self.sessionExpiredMessage
    }

    // MARK: Refresh

    @ObservationIgnored private let refreshPass = RefreshCoalescer()

    func refresh() async {
        await refreshPass.run { await self.performRefresh() }
    }

    private func performRefresh() async {
        guard session != nil, !busy else { return }
        busy = true; defer { busy = false }
        issue = storageFailed ? Self.unreadableQueueMessage : nil
        if let subject = session?.appleSubject, !subject.isEmpty {
            // Only an explicit revocation ends the session. .notFound / .transferred / errors are
            // "unknown" (the simulator reports .notFound for valid sessions); the server's 401 decides.
            if await credentials.state(forUserID: subject) == .revoked {
                handleUnauthorized()
                issue = "Apple no longer authorizes Life for this Apple ID. Please sign in again with Apple."
                return
            }
        }
        do { try await loadWorkspace() } catch { issue = Self.describe(error) }
        guard session != nil else { return }
        await syncAccount()
        await drainQueue()
        await loadSources()
    }

    private static func describe(_ error: Error) -> String {
        if error is URLError { return "Offline · showing last-synced data. Saves are queued and send when you reconnect." }
        return error.localizedDescription
    }

    private func loadWorkspace() async throws {
        await awaitCachedSnapshots()
        let snapshot = try await json("/api/workspace?day=\(JSONValue.personDay())")
        let env = snapshot["environment"]
        guard env["name"].string == "PRODUCTION", env["workbook"].string == Self.workbook else {
            verified = nil
            await persistMeta()
            throw EntryError.invalid("Unexpected workbook. Production reads and writes are locked.")
        }
        cache.workspace = snapshot
        files?.schedule(.workspace, snapshot)
        verified = VerifiedWorkspace(workbook: Self.workbook, environment: env["name"].string, account: account,
                                     checkedAt: .now, writesEnabled: env["writesEnabled"].bool)
        await persistMeta()
    }

    private func loadSources() async {
        await loadTraining()
        await loadTrends()
        await loadBody()
        await loadGroceries()
        do {
            cache.health = try await json("/api/native/health"); healthIssue = nil
            files?.schedule(.health, cache.health)
        } catch {
            healthIssue = "Health refresh failed. Any visible measurements are last-synced, not current. " + error.localizedDescription
        }
        do {
            cache.context = try await json("/api/context")
            files?.schedule(.context, cache.context)
        } catch {
            if session != nil { issue = "Product context unavailable: " + error.localizedDescription }
        }
    }

    func loadTraining() async {
        await awaitCachedSnapshots()
        do {
            let result = try await json("/api/native/training")
            guard result["environment"]["workbook"].string == Self.workbook else {
                throw EntryError.invalid("Unexpected training workbook.")
            }
            cache.training = result; trainingIssue = nil
            files?.schedule(.training, result)
        } catch {
            trainingIssue = "Training refresh failed. Any visible history is last-synced. " + error.localizedDescription
        }
    }

    // MARK: Trends & body

    /// Compact WHOOP days and completed nutrition days for Trends (falls back to the health snapshot).
    func loadTrends() async {
        await awaitCachedSnapshots()
        do {
            let result = try await json("/api/native/trends")
            cache.trends = result; trendsIssue = nil
            files?.schedule(.trends, result)
        } catch {
            trendsIssue = "Trends history could not refresh. Charts show last-synced data. " + error.localizedDescription
        }
    }

    /// Tape measurements, scale body composition, Daily Log weights and the owner's projection plan.
    func loadBody() async {
        await awaitCachedSnapshots()
        do {
            let result = try await json("/api/native/body")
            cache.body = result; bodyIssue = nil
            files?.schedule(.body, result)
        } catch {
            bodyIssue = "Body data could not refresh. Showing last-synced measurements. " + error.localizedDescription
        }
    }

    func loadGroceries() async {
        await awaitCachedSnapshots()
        do {
            let result = try await json("/api/native/groceries")
            cache.groceries = result; groceriesIssue = nil
            files?.schedule(.groceries, result)
        } catch {
            groceriesIssue = "Groceries could not refresh. Showing last-synced items. " + error.localizedDescription
        }
    }

    // MARK: Food capture

    func barcode(_ code: String) async throws -> BarcodeResult {
        let digits = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !digits.isEmpty, digits.count <= 20, digits.allSatisfy({ $0 >= "0" && $0 <= "9" }) else {
            throw EntryError.invalid("Type a product barcode using digits only.")
        }
        let (data, response) = try await request("/api/foods/barcode/" + digits)
        return try BarcodeResult(foodCaptureResponse(data, response))
    }

    private func foodCaptureResponse(_ data: Data, _ response: HTTPURLResponse) throws -> JSONValue {
        let json = (try? JSONDecoder().decode(JSONValue.self, from: data)) ?? .null
        guard (200..<300).contains(response.statusCode) else {
            if response.statusCode == 401, session != nil { handleUnauthorized() }
            let reason = CommandResponse.errorMessage(json)
            let plain = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw ServiceFailure(status: response.statusCode,
                message: !reason.isEmpty ? reason : (!plain.isEmpty ? plain : "Food capture is unavailable. Try again."))
        }
        networkSucceeded()
        return json
    }

    func docIndex() async throws -> JSONValue { try await json("/api/me/docs") }
    func getDoc(_ key: String) async throws -> JSONValue { try await json("/api/me/docs/" + key) }
    func putDoc(_ key: String, body: JSONValue, baseRevision: Int?) async throws -> JSONValue {
        let payload = JSONValue.object(["body": body, "base_revision": baseRevision.map { .number(Double($0)) } ?? .null])
        return try await json("/api/me/docs/" + key, method: "PUT", body: JSONEncoder().encode(payload))
    }

    // MARK: Account

    /// From GET /api/me. nil until the server answers (older servers have no /api/me).
    private(set) var me: PersonAccount?

    var plusPersonID: UUID? { session?.personID }

    func plusStatus(for person: UUID, signedTransaction: String? = nil) async throws -> PlusStatus {
        guard let current = session, current.personID == person else { throw PlusError.account }
        let path = "/api/me/plus"
        let payload = try signedTransaction.map { try JSONEncoder().encode(["signed_transaction": $0]) }
        let (data, http) = try await request(payload == nil ? path : path + "/transactions",
                                             method: payload == nil ? "GET" : "POST", body: payload)
        guard current == session else { throw PlusError.account }
        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode == 401 { handleUnauthorized() }
            let response = try? JSONDecoder().decode(JSONValue.self, from: data)
            let reason = response.map(CommandResponse.errorMessage) ?? ""
            throw ServiceFailure(status: http.statusCode, message: reason.isEmpty ? "Couldn’t sync Eden Plus. Try again." : reason)
        }
        return try JSONDecoder().decode(PlusStatus.self, from: data)
    }

    /// Keep account-scoped background requests on the same authenticated session across suspension.
    func personalRequest(_ path: String, method: String = "GET", body: Data? = nil, owner: String,
                         accepting: Set<Int> = []) async throws -> (data: Data, status: Int) {
        guard let current = session, me?.id == owner, !needsSignIn, !visualAudit else {
            throw ServiceFailure(status: 401, message: "Sign in to Life first.")
        }
        let (data, http) = try await request(path, method: method, body: body)
        guard current == session, me?.id == owner else {
            throw ServiceFailure(status: 401, message: "The Life session changed.")
        }
        let status = http.statusCode
        if status == 401 { handleUnauthorized() }
        guard (200..<300).contains(status) || accepting.contains(status) else {
            throw ServiceFailure(status: status, message: "Service request failed (\(status)).")
        }
        return (data, status)
    }

    /// Reads who you are; if the server's time zone differs from this iPhone's, the iPhone wins and the server
    /// is told, so both count days the same way. Failures are quiet: day boundaries keep the last known zone.
    func syncAccount() async {
        guard var current = session, let result = try? await json("/api/me"), session == current else { return }
        var account = PersonAccount(result)
        let device = TimeZone.current.identifier
        if account.timeZone != device, account.canEdit,
           let body = try? JSONSerialization.data(withJSONObject: ["time_zone": device]),
           let updated = try? await json("/api/me", method: "PATCH", body: body) {
            account = PersonAccount(updated)
        }
        guard session == current else { return }
        if AppIdentity.isPublic, let id = UUID(uuidString: account.id), current.personID != id {
            current.personID = id
            session = current
            try? vault.save(JSONEncoder().encode(current))
        }
        PersonZone.adopt(account.timeZone ?? device)
        me = account
    }

    /// Account units affect presentation only; all recorded weights stay in pounds.
    func updateUnits(_ unit: WeightUnit) async throws {
        guard signedIn, me?.canEdit != false else { return }
        let body = try JSONSerialization.data(withJSONObject: ["units": unit.rawValue])
        let updated = try await json("/api/me", method: "PATCH", body: body)
        me = PersonAccount(updated)
    }

    /// Changes the name Eden uses; blank clears it.
    func updateName(_ name: String) async {
        guard let body = try? JSONSerialization.data(withJSONObject: ["name": name.trimmingCharacters(in: .whitespaces)]),
              let updated = try? await json("/api/me", method: "PATCH", body: body) else { return }
        me = PersonAccount(updated)
    }

    /// Everything of yours from the server, as a zip in a temporary file for the share sheet.
    func exportAccount() async throws -> URL {
        let (data, http) = try await request("/api/me/export")
        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode == 401 { handleUnauthorized() }
            throw ServiceFailure(status: http.statusCode, message: "Couldn't prepare your data. Try again in a moment.")
        }
        let day = JSONValue.personDay()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(AppIdentity.name)-data-\(day).zip")
        try data.write(to: url, options: .atomic)
        return url
    }

    /// Deletes the account and everything in it on the server, then clears this iPhone. Not undoable.
    func deleteAccount() async throws {
        let legacy = me?.legacyOwner ?? false
        let body = try JSONSerialization.data(withJSONObject: ["confirm": "delete", "legacy": legacy])
        _ = try await json("/api/me", method: "DELETE", body: body)
        await resetLocalCache(includingQueue: true)
        session = nil; account = ""; needsSignIn = true; vault.clear(); verified = nil; me = nil
        UserDefaults.standard.removeObject(forKey: PersonZone.key)
        message = "Your account and everything in it were deleted."
        await persistMeta()
    }

    // MARK: WHOOP connection (whoop_oauth.py)

    /// This person's WHOOP sign-in on the server. nil until asked, or on servers without it.
    private(set) var whoopConnection: WhoopConnection?

    func refreshWhoop() async {
        guard let result = try? await json("/api/whoop") else { return }
        whoopConnection = WhoopConnection(result)
    }

    /// WHOOP's sign-in page for this person (a one-use, ten-minute link).
    func whoopConnectURL() async throws -> URL {
        let result = try await json("/api/whoop/connect", method: "POST", body: Data("{}".utf8))
        guard let url = URL(string: result["url"].string), url.scheme == "https" else {
            throw ServiceFailure(status: 502, message: "WHOOP's sign-in page didn't come back. Try again in a moment.")
        }
        return url
    }

    func disconnectWhoop() async throws {
        _ = try await json("/api/whoop", method: "DELETE")
        await refreshWhoop()
    }

    // MARK: Networking

    /// Voice passes are ephemeral: use the native owner cookie/CSRF helper, never the durable write queue.
    func voiceRequest(_ resource: String) async throws -> (Data, HTTPURLResponse) {
        guard ["config", "voices", "token"].contains(resource), !visualAudit else {
            throw ServiceFailure(status: 403, message: "Voice is unavailable here.")
        }
        let token = resource == "token"
        let result = try await request("/api/voice/" + resource, method: token ? "POST" : "GET",
                                       body: token ? Data("{}".utf8) : nil)
        if result.1.statusCode == 401 { handleUnauthorized() }
        return result
    }

    private func request(_ path: String, method: String = "GET", body: Data? = nil, type: String = "application/json",
                         authenticated: Bool = true) async throws -> (Data, HTTPURLResponse) {
        var r = URLRequest(url: Self.base.appendingPathComponent(path.split(separator: "?")[0].description))
        if path.contains("?"), let url = URL(string: Self.base.absoluteString + path) { r.url = url }
        r.httpMethod = method; r.httpBody = body; r.setValue(type, forHTTPHeaderField: "Content-Type")
        if authenticated {
            guard let session else { throw ServiceFailure(status: 401, message: "Sign in to Life first.") }
            r.setValue("nutrition_session=\(session.cookie)", forHTTPHeaderField: "Cookie")
            r.setValue(session.csrf, forHTTPHeaderField: "x-csrf-token")
        }
        return try await transport.send(r)
    }

    /// Authenticated request for Coach (`/api/coach/…`, or an undo path the server returned).
    /// Carries the owner session cookie and CSRF token so Coach never holds the session itself.
    /// Snapshot review (`--visual-audit`) allows reads only.
    func coachRequest(_ path: String, _ method: String, _ body: Data?) throws -> URLRequest {
        guard path.hasPrefix("/api/"), let url = URL(string: path, relativeTo: Self.base)?.absoluteURL,
              url.host == Self.base.host else {
            throw ServiceFailure(status: 400, message: "Eden asked for an unexpected address. Nothing was sent.")
        }
        if visualAudit && method != "GET" {
            throw ServiceFailure(status: 403, message: "Snapshot review is read-only. Nothing was sent.")
        }
        guard let session else { throw ServiceFailure(status: 401, message: "Sign in to Life first.") }
        var r = URLRequest(url: url)
        r.httpMethod = method
        r.httpBody = body
        if body != nil { r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        r.setValue("nutrition_session=\(session.cookie)", forHTTPHeaderField: "Cookie")
        r.setValue(session.csrf, forHTTPHeaderField: "x-csrf-token")
        return r
    }

    private func json(_ path: String, method: String = "GET", body: Data? = nil) async throws -> JSONValue {
        let (data, http) = try await request(path, method: method, body: body)
        let result = await Task.detached { (try? JSONDecoder().decode(JSONValue.self, from: data)) ?? .null }.value
        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode == 401, session != nil { handleUnauthorized() }
            let reason = CommandResponse.errorMessage(result)
            let fallback = "Service request failed (\(http.statusCode)). Nothing is acknowledged as saved."
            throw ServiceFailure(status: http.statusCode, message: reason.isEmpty ? fallback : reason, document: http.statusCode == 409 ? result : nil)
        }
        networkSucceeded()
        return result
    }

    // MARK: Writes

    /// Accepts a write into the durable queue and tries to send it now.
    ///
    /// Returns `true` when the write is saved and read back, needs an answer (stored as pending on the
    /// server), or is durably queued for later (offline, signed out by a 401, server busy, or still
    /// sending after `settleTimeout`). Check `requestState(for: command.id)` for which.
    /// Returns `false` (with `issue` set) when it was refused: writes locked, a conflicting earlier
    /// save with the same ID, or the server rejected it.
    func submit(_ command: ServiceCommand, sendNow send: Bool = true) async -> Bool {
        await awaitCachedSnapshots()
        guard writesEnabled else {
            issue = storageFailed ? Self.unreadableQueueMessage : "Sign in and refresh the production workbook before saving."
            return false
        }
        if let receipt = receipts.last(where: { $0.requestID == command.id }) {
            guard receipt.payload == command.payload else {
                issue = "This entry was already saved. Open the saved record to correct it."
                return false
            }
            return true
        }
        if let waiting = cache.outbox.first(where: { $0.id == command.id }) {
            let unchanged = waiting.command.payload == command.payload && waiting.command.correction == command.correction
            if !unchanged {
                if waiting.blocked {
                    return await resendEdited(id: waiting.id, payload: command.payload, correction: command.correction) != nil
                }
                issue = "Your earlier save is still waiting. Let it finish before changing this entry, so nothing is saved twice."
                return false
            }
            if waiting.blocked { issue = waiting.message; return false }
        } else {
            var item = PendingCommand(command: command)
            item.message = "Queued"
            cache.outbox.append(item)
            do { try await persistQueue() } catch {
                cache.outbox.removeAll { $0.id == command.id }
                issue = "The save could not be stored on this device: " + error.localizedDescription
                return false
            }
        }
        if send { await sendNow(command.id) }
        return outcome(for: command.id)
    }

    // MARK: food

    /// Queues dependent writes in order (a new catalog food, then the intake that uses it) so they
    /// all show as Queued at once, then starts sending. Stops at the first refusal.
    func submitInOrder(_ commands: [ServiceCommand]) async -> Bool {
        guard let last = commands.last else { return true }
        for command in commands.dropLast() {
            guard await submit(command, sendNow: false) else { return false }
        }
        return await submit(last)
    }

    /// Read-only Coach search: OFF first, then USDA; preserve source payloads for approval.
    /// One search across every free source on the server (Open Food Facts, USDA, Canadian Nutrient File), ranked,
    /// with Jev's pick first when it made one. `lastFoodSearchBest` keeps that pick's confidence for Coach.
    /// The server's pick metadata from the latest food search (`{source, confidence, probability, none}`).
    var lastFoodSearchBest: JSONValue = .null

    func searchFoods(_ q: String) async throws -> [JSONValue] {
        var query = URLComponents()
        query.queryItems = [URLQueryItem(name: "q", value: q), URLQueryItem(name: "provider", value: "all")]
        let response = try await json("/api/foods/search?" + (query.percentEncodedQuery ?? ""))
        lastFoodSearchBest = response["best"]
        return response["candidates"].array
    }

    /// Authenticated read used by the Add Food sheet (barcode and database lookups).
    func foodRead(_ path: String) async throws -> JSONValue { try await json(path) }

    /// Keeps a label photo as private evidence on the Life server (owner chose to keep it).
    /// Returns the `/api/evidence/…` reference a catalog food can cite.
    func retainEvidence(jpeg: Data) async throws -> String {
        guard writesEnabled else { throw EntryError.invalid("Sign in and refresh before saving a label.") }
        guard !jpeg.isEmpty, jpeg.count <= 5_000_000 else {
            throw EntryError.invalid("The label photo must be no larger than 5 MB.")
        }
        let boundary = "life-\(UUID().uuidString)"
        var body = Data()
        func text(_ s: String) { body.append(Data(s.utf8)) }
        text("--\(boundary)\r\nContent-Disposition: form-data; name=\"retain\"\r\n\r\ntrue\r\n")
        text("--\(boundary)\r\nContent-Disposition: form-data; name=\"image\"; filename=\"label.jpg\"\r\n")
        text("Content-Type: image/jpeg\r\n\r\n")
        body.append(jpeg)
        text("\r\n--\(boundary)--\r\n")
        let (data, http) = try await request("/api/evidence", method: "POST", body: body,
                                             type: "multipart/form-data; boundary=\(boundary)")
        let result = try foodCaptureResponse(data, http)
        let reference = result["reference"].string
        guard reference.range(of: #"^/api/evidence/[0-9a-f]{64}\.(jpg|png|webp)$"#, options: .regularExpression) != nil else {
            throw EntryError.invalid("The photo upload returned an unreadable reference.")
        }
        return reference
    }

    /// Sends due items but stops waiting for `id` after `settleTimeout`; sending continues in the background.
    private func sendNow(_ id: String) async {
        guard canSend else { return }
        let deadline = ContinuousClock.now.advanced(by: settleTimeout)
        let pass = DrainPass()
        Task { await self.drainQueue(force: true); pass.finished = true }
        while ContinuousClock.now < deadline, !pass.finished {
            if requestState(for: id)?.isSettled == true || isBlocked(id) { break }
            try? await Task.sleep(for: .milliseconds(25))
        }
    }

    private func isBlocked(_ id: String) -> Bool { cache.outbox.first { $0.id == id }?.blocked ?? false }

    private func outcome(for id: String) -> Bool {
        guard let item = cache.outbox.first(where: { $0.id == id }) else {
            if let receipt = receipts.last(where: { $0.requestID == id }) {
                switch receipt.state {
                case .saved(let record): message = "Saved and read back · \(record)"
                case .needsAnswer(let record, _): message = "Pending decision · \(record)"
                default: break
                }
            }
            return true
        }
        if case .failed(let reason, _) = item.state { issue = reason; return false }
        message = needsSignIn ? "Queued · sign in to send" : (isOnline == false ? "Queued · will send when online" : "Queued · \(item.message)")
        return true
    }

    /// Unsent and rejected items can be discarded. Returns false while the item is being sent.
    @discardableResult func discardQueued(id: String) async -> Bool {
        guard removeQueued(id: id, onlyUnsent: false) else { return false }
        do { try await persistQueue() } catch { issue = error.localizedDescription }
        return true
    }

    /// The food-retirement Undo must cancel synchronously: a submit can be suspended persisting the
    /// queued command and would otherwise send it before LiveWriter's worker reaches its Undo pass.
    @discardableResult func cancelUnsentQueued(id: String) -> Bool {
        if cache.outbox.allSatisfy({ $0.id != id }) { return requestState(for: id) == nil }
        guard removeQueued(id: id, onlyUnsent: true) else { return false }
        Task { do { try await persistQueue() } catch { issue = error.localizedDescription } }
        return true
    }

    private func removeQueued(id: String, onlyUnsent: Bool) -> Bool {
        guard let item = cache.outbox.first(where: { $0.id == id }), item.state != .sending,
              !onlyUnsent || (item.state == .queued && item.attempts == 0) else { return false }
        cache.outbox.removeAll { $0.id == id }
        return true
    }

    /// Clears backoff for one item (and un-blocks a rejected one) and tries again now.
    func retryQueued(id: String) async {
        guard let i = cache.outbox.firstIndex(where: { $0.id == id }), cache.outbox[i].state != .sending else { return }
        cache.outbox[i].state = .queued
        cache.outbox[i].blocked = false
        cache.outbox[i].nextAttemptAt = nil
        cache.outbox[i].message = "Queued"
        try? await persistQueue()
        await drainQueue(force: true)
    }

    /// Replaces a queued or rejected write with edited content under a new request ID (the server
    /// refuses reuse of an ID with different content). Returns the new request ID, or nil if refused.
    func resendEdited(id: String, payload: JSONValue, correction: JSONValue? = nil) async -> String? {
        guard writesEnabled, let i = cache.outbox.firstIndex(where: { $0.id == id }), cache.outbox[i].state != .sending else {
            return nil
        }
        var command = cache.outbox[i].command
        let root = command.request_id.components(separatedBy: "~edit-").first ?? command.request_id
        command.request_id = "\(root.prefix(120))~edit-\(UUID().uuidString.prefix(8).lowercased())"
        command.payload = payload
        command.correction = correction
        var item = PendingCommand(command: command)
        item.message = "Queued"
        cache.outbox[i] = item
        do { try await persistQueue() } catch { issue = error.localizedDescription; return nil }
        await sendNow(command.id)
        return command.request_id
    }

    /// Source-compatible "Retry" button: resend every unblocked item now, ignoring backoff.
    func retry() async {
        guard canSend else {
            issue = needsSignIn || session == nil ? "Sign in to send queued saves."
                : isOnline == false ? "Offline. Queued saves send when you reconnect."
                : "Refresh and verify the production workbook before retrying."
            return
        }
        for i in cache.outbox.indices where !cache.outbox[i].blocked { cache.outbox[i].nextAttemptAt = nil }
        await drainQueue(force: true)
    }

    /// Call when the app returns to the foreground (also wired automatically on iOS).
    func resumeSync() async {
        await drainQueue(force: true)
    }

    // MARK: Queue drain

    func drainQueue(force: Bool = false) async {
        await awaitCachedSnapshots()
        while let running = drainTask { await running.value }
        guard canSend, hasDueItems(force: force) else { scheduleRetryTimer(); return }
        // The task clears its own slot so waiters never spin on a finished task.
        let task = Task {
            await self.performDrain(force: force)
            self.drainTask = nil
            self.scheduleRetryTimer()
        }
        drainTask = task
        await task.value
    }

    private func hasDueItems(force: Bool) -> Bool {
        let now = Date.now
        return cache.outbox.contains { $0.state == .queued && (force || ($0.nextAttemptAt ?? .distantPast) <= now) }
    }

    private enum SendResult {
        case settled(RequestState)
        case retryLater(String, Int?)
        case rejected(String, Int)
        case unauthorized
    }

    private func performDrain(force: Bool) async {
        isDraining = true; defer { isDraining = false }
        var savedResources = Set<String>()
        for id in cache.outbox.map(\.id) {
            guard canSend, let i = cache.outbox.firstIndex(where: { $0.id == id }), cache.outbox[i].state == .queued else { continue }
            // Keep order: an earlier item still backing off holds back later ones.
            if !force, let next = cache.outbox[i].nextAttemptAt, next > .now { break }
            let command = cache.outbox[i].command
            cache.outbox[i].state = .sending
            cache.outbox[i].message = "Saving…"
            let result = await send(command)
            guard let j = cache.outbox.firstIndex(where: { $0.id == id }) else { continue }
            var stop = false
            switch result {
            case .settled(let state):
                cache.outbox.remove(at: j)
                receipts.removeAll { $0.requestID == id }
                receipts.append(SaveReceipt(requestID: id, resource: command.resource, state: state, payload: command.payload))
                if receipts.count > 50 { receipts.removeFirst(receipts.count - 50) }
                savedResources.insert(command.resource)
                switch state {
                case .saved(let record): message = "Saved and read back · \(record)"
                case .needsAnswer(let record, _): message = "Pending decision · \(record)"
                default: break
                }
            case .retryLater(let reason, let status):
                cache.outbox[j].attempts += 1
                cache.outbox[j].lastStatus = status
                cache.outbox[j].nextAttemptAt = Date.now.addingTimeInterval(backoff.delay(afterAttempt: cache.outbox[j].attempts))
                cache.outbox[j].state = .queued
                cache.outbox[j].message = reason
                stop = true
            case .rejected(let reason, let status):
                cache.outbox[j].state = .failed(message: reason, status: status)
                cache.outbox[j].blocked = true
                cache.outbox[j].lastStatus = status
                cache.outbox[j].message = reason
            case .unauthorized:
                cache.outbox[j].state = .queued
                cache.outbox[j].message = "Waiting for sign-in"
                stop = true
            }
            do { try await persistQueue() } catch { issue = error.localizedDescription }
            if stop { break }
        }
        if !savedResources.isEmpty, session != nil {
            do { try await loadWorkspace() } catch { issue = Self.describe(error) }
            if savedResources.contains("workouts") { await loadTraining() }
            if savedResources.contains("measurements") || savedResources.contains("weigh-ins") { await loadBody() }
            if savedResources.contains("shopping") { await loadGroceries() }
        }
    }

    private func send(_ command: ServiceCommand) async -> SendResult {
        let data: Data, http: HTTPURLResponse
        do {
            (data, http) = try await request("/api/commands", method: "POST", body: JSONEncoder().encode(command))
        } catch let failure as ServiceFailure where failure.status == 401 {
            return .unauthorized
        } catch {
            return .retryLater(Self.describe(error), nil)
        }
        let body = (try? JSONDecoder().decode(JSONValue.self, from: data)) ?? .null
        switch CommandResponse.classify(status: http.statusCode, body: body) {
        case .unauthorized:
            handleUnauthorized()
            return .unauthorized
        case .rejected(let reason, let status):
            return .rejected(reason, status)
        case .transient(let reason, let status):
            return .retryLater(reason, status)
        case .syncPending(let reason):
            return .retryLater(reason, http.statusCode)
        case .accepted(let entry, let needsAnswer, let questions):
            do {
                try await readBack(command, entry: entry, ack: body)
            } catch let failure as ServiceFailure where failure.status == 401 {
                return .unauthorized
            } catch {
                return .retryLater(error.localizedDescription, nil)
            }
            networkSucceeded(drain: false)
            return .settled(needsAnswer ? .needsAnswer(recordID: entry, questions: questions) : .saved(recordID: entry))
        }
    }

    private func readBack(_ command: ServiceCommand, entry: String, ack: JSONValue) async throws {
        if command.resource != "complete-day" {
            let record = try await json("/api/records/\(command.resource)/\(entry)")
            guard record["record"]["id"].string == entry,
                  record["record"]["revision"].number ?? 0 >= ack["revision"].number ?? 0 else {
                throw EntryError.invalid("Saved record readback did not match. Request retained.")
            }
        } else {
            let day = try await json("/api/daily/\(entry)")
            guard day["date"].string == entry, day["revision"] == ack["summary"]["revision"],
                  ack["status"].string != "saved" || day["status"].string == "Complete" else {
                throw EntryError.invalid("Day completion has not been read back. Your request is retained.")
            }
        }
    }

    /// Any 2xx proves the network works: give network-failed items a fresh chance and drain.
    private func networkSucceeded(drain: Bool = true) {
        if isOnline == nil { isOnline = true }
        guard drain, drainTask == nil, !isDraining else { return }
        var changed = false
        for i in cache.outbox.indices where cache.outbox[i].state == .queued && cache.outbox[i].lastStatus == nil
            && cache.outbox[i].nextAttemptAt != nil {
            cache.outbox[i].nextAttemptAt = nil; changed = true
        }
        if changed || hasDueItems(force: false) { Task { await self.drainQueue() } }
    }

    private func scheduleRetryTimer() {
        retryTimer?.cancel(); retryTimer = nil
        guard canSend, let next = cache.outbox.filter({ $0.state == .queued }).compactMap(\.nextAttemptAt).min() else { return }
        let wait = max(0.05, next.timeIntervalSinceNow)
        retryTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { return }
            await self?.drainQueue()
        }
    }

    private func connectivityChanged(_ online: Bool) {
        let wasOnline = isOnline
        isOnline = online
        guard online, wasOnline != true else { if !online { retryTimer?.cancel() }; return }
        for i in cache.outbox.indices where cache.outbox[i].state == .queued { cache.outbox[i].nextAttemptAt = nil }
        Task { await self.drainQueue() }
    }

    private func observeAppLifecycle() {
        #if canImport(UIKit)
        let center = NotificationCenter.default
        lifecycleObservers.append(center.addObserver(forName: UIApplication.willEnterForegroundNotification,
                                                     object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in await self?.resumeSync() }
        })
        lifecycleObservers.append(center.addObserver(forName: UIApplication.didEnterBackgroundNotification,
                                                     object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in await self?.flushPersistence() }
        })
        #endif
    }

    // MARK: Persistence

    private func persistQueue() async throws {
        guard let files else { return }
        guard !queueUnreadable else { throw EntryError.invalid(Self.unreadableQueueMessage) }
        try await files.writeQueue(QueueFile(items: cache.outbox, receipts: receipts))
    }

    private func persistMeta() async {
        guard let files else { return }
        do { try await files.writeMeta(MetaFile(verified: verified)) } catch { /* re-verified on next refresh */ }
    }

    /// Writes any debounced snapshots now (called automatically when the app goes to the background).
    func flushPersistence() async { await files?.flush() }

    /// Clears cached server snapshots on this device only (server data is untouched) and refreshes.
    /// The unsent queue is kept unless `includingQueue` is true, which the UI must confirm separately;
    /// that also discards an unreadable queue file and unlocks saving.
    func resetLocalCache(includingQueue: Bool = false) async {
        await awaitCachedSnapshots()
        guard let files else { return }
        await files.removeSnapshots()
        cache.workspace = .null; cache.health = .null; cache.context = .null; cache.training = nil
        cache.trends = nil; cache.body = nil
        if includingQueue {
            await files.discardUnreadableQueue()
            queueUnreadable = false
            storageFailed = false
            cache.outbox.removeAll { $0.state != .sending }
            receipts = []
            do { try await persistQueue() } catch { issue = error.localizedDescription }
        }
        issue = storageFailed ? Self.unreadableQueueMessage : nil
        message = "Local cache cleared. Server data was not changed."
        if session != nil { await refresh() }
    }
}
