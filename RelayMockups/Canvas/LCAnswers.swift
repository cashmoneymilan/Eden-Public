import SwiftUI
import Observation

// Life Canvas · asking inserts blocks, no transcript. Questions run on one ChatEngine thread per day; the canvas
// reads that thread and turns each question + reply into an inserted group of named blocks. A newer block with the
// same name (same metric and range) replaces the older one instead of stacking. Pins and removals are kept on this
// iPhone only, per day.

/// One block an answer put on the canvas.
struct LCAnswerBlock: Identifiable, Equatable {
    /// Stable for the day: "answer:strain-30d", "workout", "proposal:<id>", "answer:text-<question id>".
    var name: String
    /// nil for a text-only answer.
    var spec: BlockSpec?
    /// "<question id>:<name>", what Remove records.
    var key: String
    var id: String { key }
}

/// A question and what it put on the canvas.
struct LCAnswerGroup: Identifiable, Equatable {
    var id: UUID
    var question: String
    /// The answer's text as one short line (or the reason there's no answer).
    var line: String?
    var blocks: [LCAnswerBlock]
    var pinned: Bool
    /// Coach is still working on it: the canvas shows a placeholder here.
    var working: Bool
    /// The question was said, not asked (a log, a change): "From what you said".
    var said: Bool
    var origin: String { said ? "From what you said" : "From your question" }
}

/// A line in "Asked today".
struct LCAskedItem: Identifiable, Equatable {
    enum Status: Equatable {
        case working
        /// On the canvas, in this group (its own, or the newer answer that replaced it).
        case shown(UUID)
        case removed
    }
    var id: UUID
    var question: String
    var date: Date
    var status: Status
}

struct LCAnswers: Equatable {
    var groups: [LCAnswerGroup]
    var asked: [LCAskedItem]

    /// Names on the canvas right now (composed blocks with the same name step aside).
    var names: Set<String> { Set(groups.flatMap { $0.blocks.map(\.name) }) }

    /// The stable name of a block an answer shows.
    static func name(_ b: BlockSpec) -> String {
        switch b {
        case .chart(let c): return "answer:\(c.metric.rawValue)-\(c.days)d"
        case .metricRow(let r): return "answer:tiles-\(r.metrics.map(\.rawValue).joined(separator: ","))\(r.day.map { "@\($0)" } ?? "")"
        case .table(let t): return "answer:table-\(t.metrics.map(\.rawValue).joined(separator: ","))-\(t.days)d"
        case .workout: return LCBlock.workout.name
        case .goals: return "answer:goals"
        case .page(let p): return "page:\(p.id)"
        case .proposal(let p): return "proposal:\(p.id.uuidString)"
        }
    }

    /// Pure: the thread's messages plus this phone's pins and removals → what the canvas shows.
    /// Order: pinned groups first (in the order they were asked), then the one Coach is working on, then the rest
    /// newest first.
    static func derive(messages: [ChatMessage], pinned: Set<String>, removed: Set<String>) -> LCAnswers {
        struct Pair { var user: ChatMessage; var reply: ChatMessage?; var blocks: [LCAnswerBlock]; var working: Bool }
        var pairs: [Pair] = []
        for (i, m) in messages.enumerated() where m.role == .user && !m.hidden {
            let next = messages.indices.contains(i + 1) ? messages[i + 1] : nil
            let reply = next?.role == .assistant ? next : nil
            let working = reply == nil || reply?.status == .streaming
            var blocks: [LCAnswerBlock] = []
            if let reply, !working {
                blocks = reply.blocks.map { b in
                    let n = name(b)
                    return LCAnswerBlock(name: n, spec: b, key: "\(m.id.uuidString):\(n)")
                }
                if blocks.isEmpty {
                    let n = "answer:text-\(m.id.uuidString)"
                    blocks = [LCAnswerBlock(name: n, spec: nil, key: "\(m.id.uuidString):\(n)")]
                }
            }
            pairs.append(Pair(user: m, reply: reply, blocks: blocks, working: working))
        }
        // Who owns each name: the newest answer that showed it (removing the newest never brings an older one back).
        var owner: [String: Int] = [:]
        for (i, p) in pairs.enumerated() { for b in p.blocks { owner[b.name] = i } }

        var groups: [(index: Int, group: LCAnswerGroup)] = []
        var groupOf: [Int: UUID] = [:]
        var visibleNames: [Int: Set<String>] = [:]
        for (i, p) in pairs.enumerated() {
            let visible = p.blocks.filter { owner[$0.name] == i && !removed.contains($0.key) }
            guard p.working || !visible.isEmpty else { continue }
            let g = LCAnswerGroup(id: p.user.id, question: p.user.text, line: line(p.reply), blocks: visible,
                                  pinned: visible.contains { pinned.contains($0.name) }, working: p.working,
                                  said: p.user.mode == .local || p.blocks.contains { $0.spec?.proposal != nil })
            groups.append((i, g))
            groupOf[i] = p.user.id
            visibleNames[i] = Set(visible.map(\.name))
        }
        let pinnedGroups = groups.filter { $0.group.pinned }.sorted { $0.index < $1.index }
        let working = groups.filter { !$0.group.pinned && $0.group.working }
        let rest = groups.filter { !$0.group.pinned && !$0.group.working }.sorted { $0.index > $1.index }

        let asked = pairs.enumerated().map { i, p -> LCAskedItem in
            let status: LCAskedItem.Status
            if p.working { status = .working }
            else if let g = groupOf[i] { status = .shown(g) }
            else if let replacedBy = p.blocks.compactMap({ b -> UUID? in
                guard let o = owner[b.name], o != i, visibleNames[o]?.contains(b.name) == true else { return nil }
                return groupOf[o]
            }).first { status = .shown(replacedBy) }
            else { status = .removed }
            return LCAskedItem(id: p.user.id, question: p.user.text, date: p.user.date, status: status)
        }
        return LCAnswers(groups: (pinnedGroups + working + rest).map(\.group), asked: asked)
    }

    /// The reply as one short line: its first sentence, or why there's no answer.
    static func line(_ reply: ChatMessage?) -> String? {
        guard let reply else { return nil }
        if reply.status == .error || reply.status == .interrupted, let e = reply.error { return e }
        let t = reply.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        let firstPara = t.components(separatedBy: "\n").first ?? t
        if let r = firstPara.range(of: #"[.!?](\s|$)"#, options: .regularExpression) {
            return String(firstPara[..<r.upperBound]).trimmingCharacters(in: .whitespaces)
        }
        return firstPara
    }
}

// MARK: Device-only state (per day)

/// Which thread holds today's questions, and the pins and removals made on this phone. Saved per day in
/// UserDefaults; older days are dropped. Under the Debug demo transport nothing is saved.
@MainActor @Observable
final class LCCanvasState {
    struct Day: Codable, Equatable {
        var day: DayKey
        var threadID: UUID?
        var pinned: [String] = []
        var removed: [String] = []
    }

    private(set) var current: Day
    @ObservationIgnored private let persists: Bool
    @ObservationIgnored private let key: String
    static let defaultsKey = "lc.canvas.day"

    /// Loads what was saved; call `roll(to:)` with today's key before use (a different day starts empty).
    /// `key`: Life Next keeps its pinned answers under its own key.
    init(persists: Bool = !LaunchArgs.has("--engine-demo"), key: String = LCCanvasState.defaultsKey) {
        self.persists = persists
        self.key = key
        if persists, let data = UserDefaults.standard.data(forKey: key),
           let d = try? JSONDecoder().decode(Day.self, from: data) {
            current = d
        } else {
            current = Day(day: "")
        }
    }

    var pinned: Set<String> { Set(current.pinned) }
    var removed: Set<String> { Set(current.removed) }

    /// A new day starts empty.
    func roll(to day: DayKey) {
        guard current.day != day else { return }
        current = Day(day: day)
        save()
    }

    func setThread(_ id: UUID?) { current.threadID = id; save() }

    func pin(_ g: LCAnswerGroup, _ on: Bool) {
        let names = g.blocks.map(\.name)
        current.pinned.removeAll { names.contains($0) }
        if on { current.pinned += names }
        save()
    }

    func remove(_ g: LCAnswerGroup) {
        current.removed += g.blocks.map(\.key)
        current.pinned.removeAll { n in g.blocks.contains { $0.name == n } }
        save()
    }

    func restore(_ keys: [String], pinned names: [String]) {
        current.removed.removeAll { keys.contains($0) }
        current.pinned += names.filter { !current.pinned.contains($0) }
        save()
    }

    private func save() {
        guard persists, let data = try? JSONEncoder().encode(current) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}

// MARK: Chat engine helpers

extension ChatEngine {
    /// Today's canvas thread, if it still exists.
    func lcThread(_ id: UUID?) -> ChatThread? {
        guard let id else { return nil }
        return threads.first { $0.id == id }
    }

    /// Makes the day's thread current so proposal cards on the canvas approve against it. No-op while busy.
    func lcFocus(_ id: UUID?) {
        guard let id, currentID != id, lcThread(id) != nil, !busy else { return }
        open(id)
    }

    /// Asks on the day's thread (starting it if needed) with Today's context. Returns the thread id, or nil when
    /// Coach is still busy with the previous question.
    @discardableResult
    func lcAsk(_ question: String, thread id: UUID?, context: AskContext?) -> UUID? {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !busy else { return nil }
        if let id, lcThread(id) != nil { open(id) } else { newThread() }
        pendingContext = context
        guard send(q) else { return nil }
        return currentID
    }
}
