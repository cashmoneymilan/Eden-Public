import Foundation
import Observation

struct MemoryTombstone: Codable, Equatable {
    var id: UUID
    var deletedAt: Date
}

extension Notification.Name {
    static let docTrainingChanged = Notification.Name("eden.docTrainingChanged")
}

/// Pure document merges. Times are Unix seconds, including on disk and on the wire.
enum DocMerge {
    static let keys = ["memory", "usuals", "training", "preferences"]

    static func merge(_ key: String, _ local: JSONValue, _ remote: JSONValue, now: Date = Date()) -> JSONValue {
        if local == .null { return merge(key, .object([:]), remote, now: now) }
        if remote == .null { return merge(key, local, .object([:]), now: now) }
        switch key {
        case "memory":
            let cutoff = now.timeIntervalSince1970 - 90 * 86_400
            let tombstones = union(local["tombstones"].array, remote["tombstones"].array, time: "deletedAt")
            let items = union(local["items"].array, remote["items"].array, time: "edited", fallback: "added").filter { item in
                !tombstones.contains { $0["id"] == item["id"] && time($0, "deletedAt") >= time(item, "edited", "added") }
            }
            return .object(["items": .array(items), "tombstones": .array(tombstones.filter { time($0, "deletedAt") >= cutoff })])
        case "usuals":
            var trust = local["trust"].object
            for (key, value) in remote["trust"].object { trust[key] = .number(max(trust[key]?.number ?? 0, value.number ?? 0)) }
            return .object(["meals": .array(union(local["meals"].array, remote["meals"].array, time: "updatedAt")), "trust": .object(trust)])
        case "training":
            var result = local.object
            for (key, value) in remote.object {
                if time(value, "updatedAt") >= time(result[key] ?? .null, "updatedAt") { result[key] = value }
            }
            return .object(result)
        default:
            return time(remote, "updatedAt") >= time(local, "updatedAt") ? remote : local
        }
    }

    private static func time(_ value: JSONValue, _ key: String, _ fallback: String = "") -> Double {
        value[key].number ?? value[fallback].number ?? 0
    }
    private static func union(_ a: [JSONValue], _ b: [JSONValue], time key: String, fallback: String = "") -> [JSONValue] {
        var result: [String: JSONValue] = [:]
        for item in a + b {
            let id = item["id"].string
            if result[id] == nil || time(item, key, fallback) >= time(result[id]!, key, fallback) { result[id] = item }
        }
        return result.keys.sorted().compactMap { result[$0] }
    }
}

/// Local stores remain usable offline. Only acknowledged revisions are advanced; dirty bodies survive relaunch.
@MainActor final class DocSync {
    nonisolated struct State: Codable {
        var owner: String? = nil
        var bodies: [String: JSONValue] = [:]
        var revisions: [String: Int] = [:]
        var dirty: Set<String> = []
    }
    private unowned let store: AppStore
    private let url: URL?
    private var state = State()
    private var pushing: Task<Void, Never>?
    private var observer: NSObjectProtocol?
    private let writer = SnapshotWriter()
    private let refreshPass = RefreshCoalescer()
    private var changesPending = false
    private var applying = false

    init(store: AppStore, persists: Bool) {
        self.store = store
        url = persists ? EdenMemory.defaultURL?.deletingLastPathComponent().appendingPathComponent("eden-doc-sync.json") : nil
        if let url, let data = try? Data(contentsOf: url), let saved = try? JSONDecoder().decode(State.self, from: data) { state = saved }
        capture()
        observe()
        observer = NotificationCenter.default.addObserver(forName: .docTrainingChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.changed() }
        }
    }

    private var eligible: Bool {
        guard store.usesLiveData, let live = store.live, live.signedIn, !live.needsSignIn, !live.visualAudit,
              let id = live.me?.id, !id.isEmpty else { return false }
        // Existing local stores aren't account-partitioned. Never upload one person's local data to another account.
        return state.owner == nil || state.owner == id
    }

    private func observe() {
        withObservationTracking {
            _ = store.memory.items; _ = store.memory.tombstones
            _ = store.food.savedMeals; _ = store.food.trust
            _ = preferences()
        } onChange: { [weak self] in
            Task { @MainActor in self?.changed(); self?.observe() }
        }
    }

    private func changed() {
        guard !applying else { return }
        guard capture() else { return }
        pushing?.cancel()
        pushing = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            self?.changesPending = true
            await self?.refresh()
        }
    }

    private func persist() {
        guard let url else { return }
        writer.schedule { [state] in
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(state).write(to: url, options: [.atomic, .completeFileProtection])
        }
    }

    private func encoded<T: Encodable>(_ value: T) -> JSONValue {
        guard let data = try? JSONEncoder.proto.encode(value), let json = try? JSONDecoder().decode(JSONValue.self, from: data) else { return .null }
        return json
    }
    private func decoded<T: Decodable>(_ value: JSONValue, as type: T.Type) -> T? {
        guard let data = try? JSONEncoder().encode(value) else { return nil }
        return try? JSONDecoder.proto.decode(type, from: data)
    }

    private func preferences() -> JSONValue {
        let s = store.settings
        return .object(["timing": encoded(s.checkInTiming), "careReminders": .bool(s.careReminders),
            "coachCheckIns": .bool(s.coachCheckIns), "nudges": .array(s.nudges.map(\.rawValue).sorted().map(JSONValue.string)), "autoSave": .bool(s.autoSave),
            "countdown": .number(Double(s.countdown)), "coachEngine": .string(s.coachEngine.rawValue),
            "coachVoiceID": s.coachVoiceID.map(JSONValue.string) ?? .null])
    }

    @discardableResult private func capture() -> Bool {
        let before = state.bodies
        let now = Date().timeIntervalSince1970
        var bodies: [String: JSONValue] = [:]
        let retained = store.memory.tombstones.filter { $0.deletedAt.timeIntervalSince1970 >= now - 90 * 86_400 }
        if retained != store.memory.tombstones { store.memory.receive(items: store.memory.items, tombstones: retained) }
        bodies["memory"] = .object(["items": encoded(store.memory.items), "tombstones": encoded(retained)])
        let previous = state.bodies["usuals"]?["meals"].array ?? []
        let meals = store.food.savedMeals.map { meal -> JSONValue in
            let value = encoded(meal)
            let old = previous.first { $0["id"].string == meal.id.uuidString }
            return .object(["id": .string(meal.id.uuidString), "value": value,
                "updatedAt": old?["value"] == value ? old!["updatedAt"] : .number(now)])
        }
        bodies["usuals"] = .object(["meals": .array(meals), "trust": encoded(store.food.trust)])
        var training: [String: JSONValue] = [:]
        for (key, value) in RestSettings.all { training["rest:" + key] = .number(value) }
        for (key, value) in OBPrefs.routineNames { training["routine:" + key] = .string(value) }
        let oldTraining = state.bodies["training"]?.object ?? [:]
        for key in Set(training.keys).union(oldTraining.keys) {
            let value = training[key] ?? .null
            training[key] = .object(["value": value, "updatedAt": oldTraining[key]?["value"] == value ? oldTraining[key]!["updatedAt"] : .number(now)])
        }
        bodies["training"] = .object(training)
        let prefs = preferences(), oldPrefs = state.bodies["preferences"]
        bodies["preferences"] = .object(["value": prefs, "updatedAt": oldPrefs?["value"] == prefs ? oldPrefs!["updatedAt"] : .number(oldPrefs == nil ? 0 : now)])
        for (key, body) in bodies where state.bodies[key] != body {
            state.bodies[key] = body; state.dirty.insert(key)
        }
        persist()
        return before != state.bodies
    }

    private func apply(_ key: String, body: JSONValue) {
        applying = true; defer { applying = false }
        switch key {
        case "memory":
            guard let items = decoded(body["items"], as: [MemoryItem].self),
                  let tombstones = decoded(body["tombstones"], as: [MemoryTombstone].self) else { return }
            store.memory.receive(items: items, tombstones: tombstones)
        case "usuals":
            guard let meals = decoded(.array(body["meals"].array.map { $0["value"] }), as: [SavedMeal].self),
                  let trust = decoded(body["trust"], as: [String: Int].self) else { return }
            store.food.savedMeals = meals; store.food.trust = trust
        case "training":
            var rests: [String: Double] = [:], names: [String: String] = [:]
            for (key, entry) in body.object {
                if key.hasPrefix("rest:"), let n = entry["value"].number { rests[String(key.dropFirst(5))] = n }
                if key.hasPrefix("routine:"), entry["value"] != .null { names[String(key.dropFirst(8))] = entry["value"].string }
            }
            RestSettings.all = rests; OBPrefs.routineNames = names
            OBPrefs.applyRoutineNames(store); OBCenter.shared.revision += 1
        case "preferences":
            let p = body["value"], s = store.settings
            guard let timing = decoded(p["timing"], as: CheckInTiming.self),
                  let engine = CoachEngine(rawValue: p["coachEngine"].string) else { return }
            s.checkInTiming = timing; s.careReminders = p["careReminders"].bool; s.coachCheckIns = p["coachCheckIns"].bool
            s.nudges = Set(p["nudges"].array.compactMap { NudgeKind(rawValue: $0.string) }); s.autoSave = p["autoSave"].bool
            s.countdown = Int(p["countdown"].number ?? 5); s.coachEngine = engine
            s.coachVoiceID = p["coachVoiceID"] == .null ? nil : p["coachVoiceID"].string
        default: break
        }
        store.save()
    }

    func refresh() async {
        await refreshPass.run {
            repeat {
                self.changesPending = false
                await self.performRefresh()
                try? await self.writer.flush()
            } while self.changesPending
        }
    }

    private func performRefresh() async {
        guard eligible, let live = store.live else { return }
        state.owner = live.me?.id; capture()
        do {
            let index = try await live.docIndex()
            guard eligible, !Task.isCancelled else { return }
            for key in DocMerge.keys {
                if let revision = index[key]["revision"].number, state.revisions[key] != Int(revision) {
                    let remote = try await live.getDoc(key)
                    guard eligible, !Task.isCancelled else { return }
                    receive(key, remote)
                }
                guard state.dirty.contains(key) else { continue }
                for attempt in 0..<2 {
                    capture()
                    let body = state.bodies[key] ?? .object([:])
                    do {
                        let result = try await live.putDoc(key, body: body, baseRevision: state.revisions[key])
                        guard eligible else { return }
                        capture()
                        state.revisions[key] = result["revision"].number.map(Int.init)
                        if state.bodies[key] == body { state.dirty.remove(key) }
                        persist(); break
                    } catch let error as ServiceFailure where error.status == 409 {
                        guard eligible, let current = error.document else { return }
                        receive(key, current["detail"]["revision"] != .null ? current["detail"] : current)
                        if attempt == 1 { break }
                    }
                }
            }
        } catch { /* Keep dirty documents for the next refresh. Never log personal content. */ }
    }

    private func receive(_ key: String, _ remote: JSONValue) {
        capture()
        let merged = DocMerge.merge(key, state.bodies[key] ?? .null, remote["body"])
        state.bodies[key] = merged; state.revisions[key] = remote["revision"].number.map(Int.init)
        if merged != remote["body"] { state.dirty.insert(key) } else { state.dirty.remove(key) }
        apply(key, body: merged); persist()
    }
}
