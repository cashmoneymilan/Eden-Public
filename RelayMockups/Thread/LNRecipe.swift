import Foundation
import Observation

/// Native sections and answer specs are recipes; their values are always read by the existing live views.
enum LNRecipeSpec: Codable, Equatable {
    case answer(BlockSpec)
    case text(String)
    case brief, bodyPair, plan, checkIn, tonight, freshStart
}

struct LNRecipeBlock: Codable, Equatable, Identifiable {
    enum Source: String, Codable { case pinned, coach, time }
    var revision = UUID()
    var name: String
    var spec: LNRecipeSpec
    var label: String
    var source: Source
    var pinnedAt: Date?
    var id: String { name }
}

enum LNRecipeDelta {
    case add(LNRecipeBlock, at: Int? = nil)
    case replace(LNRecipeBlock)
    case remove(String)
}

struct LNRecipeChange: Codable, Equatable, Identifiable {
    enum Kind: String, Codable { case add, replace, remove }
    var id = UUID()
    var batch: UUID
    var time: Date
    var kind: Kind
    var name: String
    var why: String
    var before: LNRecipeBlock?
    var after: LNRecipeBlock?
    var beforeIndex: Int?
    var undoOf: UUID?
    var label: String { (after ?? before)?.label ?? name }
    var summary: String {
        let verb = kind == .add ? "Added" : kind == .replace ? "Replaced" : "Removed"
        return "\(undoOf == nil ? "" : "Undo · ")\(verb) \(label)"
    }
}

struct LNRecipe: Codable, Equatable {
    private(set) var blocks: [LNRecipeBlock] = []
    private(set) var history: [LNRecipeChange] = []
    var moment: LCMoment?
    /// Life's own cards he hid today (Hide), so the time-of-day arrangement doesn't put them back.
    /// Optional so recipes saved before this field still decode.
    var hiddenNames: Set<String>? = nil
    var seenReplies: Set<UUID> = []
    var eveningNote: String?
    var eveningBatch: UUID?

    /// The only writer of blocks and history, including inverse operations. Duplicate adds become replacements.
    @discardableResult
    mutating func merge(_ delta: LNRecipeDelta, time: Date, why: String,
                        batch: UUID = UUID(), undoOf: UUID? = nil) -> LNRecipeChange? {
        let name: String
        switch delta {
        case .add(let b, _), .replace(let b): name = b.name
        case .remove(let n): name = n
        }
        let index = blocks.firstIndex { $0.name == name }
        let before = index.map { blocks[$0] }
        let after: LNRecipeBlock?
        let kind: LNRecipeChange.Kind
        switch delta {
        case .add(let b, let position):
            after = b
            if let index { blocks[index] = b; kind = .replace }
            else { blocks.insert(b, at: max(0, min(position ?? blocks.count, blocks.count))); kind = .add }
        case .replace(let b):
            guard let index else { return nil }
            after = b; blocks[index] = b; kind = .replace
        case .remove:
            guard let index else { return nil }
            after = nil; blocks.remove(at: index); kind = .remove
        }
        let change = LNRecipeChange(batch: batch, time: time, kind: kind, name: name, why: why,
                                    before: before, after: after, beforeIndex: index, undoOf: undoOf)
        history.append(change)
        return change
    }

    func canUndo(_ change: LNRecipeChange) -> Bool {
        history.contains { $0.id == change.id }
            && !history.contains { $0.undoOf == change.id }
            && blocks.first(where: { $0.name == change.name }) == change.after
    }

    var canUndoEvening: Bool {
        guard let batch = eveningBatch else { return false }
        let changes = history.filter { $0.batch == batch }
        return changes.contains(where: canUndo) && changes.allSatisfy { change in
            canUndo(change) || history.contains { $0.undoOf == change.id }
        }
    }

    @discardableResult
    mutating func undo(_ id: UUID, time: Date) -> Bool {
        guard let change = history.first(where: { $0.id == id }), canUndo(change) else { return false }
        let inverse: LNRecipeDelta
        if let before = change.before {
            inverse = change.after == nil ? .add(before, at: change.beforeIndex) : .replace(before)
        } else { inverse = .remove(change.name) }
        return merge(inverse, time: time, why: "Undo: \(change.why)", undoOf: id) != nil
    }
}

@MainActor @Observable
final class LNRecipeStore {
    struct File: Codable, Equatable { var days: [DayKey: LNRecipe] = [:] }
    private(set) var file: File
    private(set) var day: DayKey = ""
    @ObservationIgnored private let defaults: UserDefaults?
    static let key = "ln.recipes.v1"

    init(defaults: UserDefaults? = LaunchArgs.has("--engine-demo") ? nil : .standard) {
        self.defaults = defaults
        file = defaults?.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(File.self, from: $0) } ?? File()
    }

    var current: LNRecipe { file.days[day] ?? LNRecipe() }
    var pinned: Set<String> { Set(current.blocks.filter { $0.source == .pinned }.map(\.name)) }
    /// Pins stay until he unpins them (the user, 2026-10-12): a new day starts with the latest earlier day's pins.
    func roll(to day: DayKey, time: Date = Date()) {
        self.day = day
        guard file.days[day] == nil, let previous = file.days.keys.filter({ $0 < day }).max(),
              let old = file.days[previous] else { return }
        let pins = old.blocks.filter { $0.source == .pinned }
        guard !pins.isEmpty else { return }
        var recipe = LNRecipe()
        let batch = UUID()
        for p in pins { recipe.merge(.add(p), time: time, why: "Kept from \(previous)", batch: batch) }
        file.days = file.days.filter { $0.key >= previous }
        save(recipe)
    }
    var pinnedBlocks: [LNRecipeBlock] { current.blocks.filter { $0.source == .pinned } }

    private func save(_ recipe: LNRecipe) {
        file.days[day] = recipe
        if let data = try? JSONEncoder().encode(file) { defaults?.set(data, forKey: Self.key) }
    }

    func apply(_ delta: LNRecipeDelta, time: Date, why: String) {
        var recipe = current
        recipe.merge(delta, time: time, why: why)
        save(recipe)
    }

    func undo(_ id: UUID, time: Date) {
        var recipe = current
        if recipe.undo(id, time: time) { save(recipe) }
    }

    func undoEvening(time: Date) {
        var recipe = current
        guard recipe.canUndoEvening, let batch = recipe.eveningBatch else { return }
        let changes = recipe.history.filter { $0.batch == batch }
        // Each inverse goes through merge; reverse order restores the original positions.
        for change in changes.reversed() { _ = recipe.undo(change.id, time: time) }
        recipe.eveningNote = nil
        recipe.eveningBatch = nil
        save(recipe)
    }

    /// Hide one of Life's own cards for the rest of the day (it stays hidden when morning turns to evening).
    func hide(_ name: String, label: String, time: Date) {
        var recipe = current
        recipe.hiddenNames = (recipe.hiddenNames ?? []).union([name])
        recipe.merge(.remove(name), time: time, why: "Hidden: \(label)")
        save(recipe)
    }

    /// Bring hidden cards back: they return through the normal arrangement for this time of day.
    func showHidden(time: Date) {
        var recipe = current
        let evening = recipe.moment == .evening
        recipe.hiddenNames = nil
        recipe.moment = nil
        save(recipe)
        arrange(evening: evening, time: time)
    }

    var hiddenLabels: [String] {
        let labels = ["fresh-start": "Fresh start", "brief": "Brief", "body-pair": "Recovery and strain", "plan": "Plan", "check-in": "Check-in", "tonight": "Tonight"]
        return (current.hiddenNames ?? []).sorted().map { labels[$0] ?? $0 }
    }

    func freshStart(show: Bool, time: Date) {
        let exists = current.blocks.contains { $0.name == "fresh-start" }
        if show && !(current.hiddenNames ?? []).contains("fresh-start") && !exists {
            apply(.add(.init(name: "fresh-start", spec: .freshStart, label: "Fresh start", source: .coach), at: 0), time: time, why: "Fresh start")
        } else if !show && exists {
            apply(.remove("fresh-start"), time: time, why: "Fresh start finished")
        }
    }

    /// Is something with this name already in the top section because Life put it there (not a pin)?
    func shownByLife(_ names: [String]) -> Bool {
        current.blocks.contains { $0.source != .pinned && names.contains($0.name) }
    }

    func pin(_ group: LCAnswerGroup, _ on: Bool, time: Date) {
        var recipe = current
        let batch = UUID()
        for block in group.blocks {
            if on {
                let b = LNRecipeBlock(name: block.name, spec: block.spec.map(LNRecipeSpec.answer) ?? .text(group.line ?? group.question),
                                      label: block.spec.map(Self.label) ?? group.question, source: .pinned, pinnedAt: time)
                recipe.merge(.add(b), time: time, why: group.question, batch: batch)
            } else {
                recipe.merge(.remove(block.name), time: time, why: group.question, batch: batch)
            }
        }
        save(recipe)
    }

    /// Each completed reply is consumed once, even across relaunch. Undo must not reapply the same reply.
    func synchronize(messages: [ChatMessage], time: Date) {
        var recipe = current
        for (index, reply) in messages.enumerated() where reply.role == .assistant && reply.status == .complete {
            guard !recipe.seenReplies.contains(reply.id), index > 0, messages[index - 1].role == .user else { continue }
            recipe.seenReplies.insert(reply.id)
            guard reply.mode != .local else { continue }
            let question = messages[index - 1].text
            let batch = UUID()
            for spec in reply.blocks where spec.proposal == nil {
                let name = LCAnswers.name(spec)
                guard let old = recipe.blocks.first(where: { $0.name == name && $0.source == .pinned }) else { continue }
                let block = LNRecipeBlock(name: name, spec: .answer(spec), label: Self.label(spec), source: .pinned, pinnedAt: old.pinnedAt)
                recipe.merge(.replace(block), time: time, why: question, batch: batch)
            }
        }
        if recipe != current { save(recipe) }
    }

    /// Import the old name-only pins once without deleting their original storage.
    func migrateLegacy(messages: [ChatMessage], time: Date) {
        guard file.days[day] == nil, let data = defaults?.data(forKey: LCCanvasState.lnKey),
              let legacy = try? JSONDecoder().decode(LCCanvasState.Day.self, from: data), legacy.day == day else { return }
        let groups = LCAnswers.derive(messages: messages, pinned: Set(legacy.pinned), removed: []).groups
        for group in groups where group.pinned { pin(group, true, time: time) }
    }

    /// Morning → evening replaces only time-owned sections; explicit pins and removals survive refreshes.
    func arrange(evening: Bool, time: Date) {
        var recipe = current
        let moment: LCMoment = evening ? .evening : .morning
        guard recipe.moment != moment else { return }
        let previous = recipe.blocks
        let desired: [(String, LNRecipeSpec, String)] = evening
            ? [("check-in", .checkIn, "Check-in"), ("plan", .plan, "Plan"), ("tonight", .tonight, "Tonight")]
            : [("brief", .brief, "Brief"), ("body-pair", .bodyPair, "Recovery and strain"), ("plan", .plan, "Plan")]
        let names = desired.map { $0.0 }
        let batch = UUID()
        for block in previous where block.source == .time && !names.contains(block.name) {
            recipe.merge(.remove(block.name), time: time, why: moment.phrase, batch: batch)
        }
        for (index, item) in desired.enumerated() where !recipe.blocks.contains(where: { $0.name == item.0 })
            && !(recipe.hiddenNames ?? []).contains(item.0) {
            recipe.merge(.add(.init(name: item.0, spec: item.1, label: item.2, source: .time), at: index),
                         time: time, why: moment.phrase, batch: batch)
        }
        if evening {
            let oldNames = Set(previous.map(\.name)), newNames = Set(recipe.blocks.map(\.name))
            func labels(_ blocks: [LNRecipeBlock]) -> String { blocks.map(\.label).joined(separator: ", ") }
            let incoming = labels(recipe.blocks.filter { !oldNames.contains($0.name) })
            let outgoing = labels(previous.filter { !newNames.contains($0.name) })
            let stayed = labels(previous.filter { newNames.contains($0.name) })
            recipe.eveningBatch = batch
            recipe.eveningNote = "Came in: \(incoming.isEmpty ? "none" : incoming). Went out: \(outgoing.isEmpty ? "none" : outgoing). Stayed: \(stayed.isEmpty ? "none" : stayed)."
        } else { recipe.eveningNote = nil; recipe.eveningBatch = nil }
        recipe.moment = moment
        save(recipe)
    }

    static func label(_ spec: BlockSpec) -> String {
        switch spec {
        case .chart(let s): return "\(s.metric.title), last \(s.days) days"
        case .metricRow(let s): return s.metrics.map(\.title).joined(separator: ", ")
        case .table(let s): return "\(s.metrics.map(\.title).joined(separator: ", ")), last \(s.days) days"
        case .workout(let s): return s.routine
        case .goals: return "Your goals"
        case .page(let s): return DrillTitle.title(s)
        case .proposal(let s): return s.title
        }
    }
}
