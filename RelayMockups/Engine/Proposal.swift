import Foundation

/// A change Coach suggests. It never applies itself: the card shows what would change, and only Approve applies it
/// (through `ProposalApplier`), with Undo afterwards.
struct Proposal: Codable, Hashable, Identifiable {
    enum Kind: String, Codable { case log, supplement, plan, target, workout, pin, journal, checkIn, remove, replaceFood }
    enum Status: String, Codable { case pending, applied, declined, undone, failed }

    struct Row: Codable, Hashable {
        var label: String
        var old: String
        var new: String
    }

    /// A line in a log proposal (food, set, supplement, weigh-in).
    struct LogLine: Codable, Hashable {
        var name: String
        var amount: String
        var kcal: Int?
        var protein: Int?
        var trailing: String?
        var trailingDetail: String?
        var badge: String?   // "Sample library", "Estimate"
    }

    var id = UUID()
    /// The suggested button that created this card; persisted for attribution and repeat-tap protection.
    var blockActionID: UUID? = nil
    var kind: Kind
    var title: String
    var rows: [Row] = []
    var lines: [LogLine] = []
    /// Pantry decisions are indices into the original payload; absent on older saved cards.
    var skipped: [Int]? = nil
    /// Retained across edits and persistence so scaling always uses Eden’s original values.
    var originalFoods: [FoodItem]? = nil
    var adjustedFoodIndices: [Int]? = nil
    var note: String?
    var payload: Payload
    var status: Status = .pending
    /// Shown after apply / decline / failure ("Saved to Lunch", "Couldn't apply: …").
    var result: String?

    var reviewsPantryItems: Bool {
        if case .addPantry = payload { return lines.count >= 2 }
        return false
    }
    var keptPantryCount: Int {
        guard case .addPantry(let inputs) = payload else { return 0 }
        let excluded = Set(skipped ?? [])
        return inputs.indices.filter { !excluded.contains($0) }.count
    }
    var reviewedPayload: AppAction {
        guard case .addPantry(let inputs) = payload else { return payload }
        let excluded = Set(skipped ?? [])
        return .addPantry(inputs.enumerated().filter { !excluded.contains($0.offset) }.map(\.element))
    }

    var isConsequential: Bool { kind != .log && kind != .pin && kind != .journal }
    /// Trusted simple logs count down and save themselves (like the capture card); Stop turns it into Approve.
    var autoSave = false

    /// What Approve runs: always one registered `AppAction`.
    typealias Payload = AppAction
}

struct LogPayload: Codable, Hashable {
    struct SetLine: Codable, Hashable { var exercise: String?; var weight: Double?; var reps: Int }
    struct Dose: Codable, Hashable { var supplementID: String; var dose: String? }
    var heard: String
    var meal: Meal
    var foods: [FoodItem] = []
    var usualName: String?
    var sets: [SetLine] = []
    var supplements: [Dose] = []
    var weight: Double?
    /// Feelings for tonight's check-in ("slept badly").
    var feelings: [CheckScore] = []
    var leftovers: [String] = []
    /// Photo/search retain their existing trust policy; older proposal payloads default to approval.
    var recordApproval: Bool? = nil
    var isEmpty: Bool { foods.isEmpty && sets.isEmpty && supplements.isEmpty && weight == nil && feelings.isEmpty }
}

struct SupplementChange: Codable, Hashable {
    enum Action: String, Codable, CaseIterable { case add, change_dose, change_time, remove }
    var action: Action
    /// Existing supplement id (nil when adding).
    var supplementID: String?
    var name: String
    var dose: String
    var timing: String
}

/// Where a plan item gets its tick from. `manual` = tap to tick; the rest tick themselves from data.
enum PlanBacking: String, Codable, CaseIterable {
    case manual, sleep, steps, protein, training, weigh_in

    var title: String {
        switch self {
        case .manual: return "Tap to tick"
        case .sleep: return "Ticks itself from sleep"
        case .steps: return "Ticks itself from steps"
        case .protein: return "Ticks itself from the food diary"
        case .training: return "Ticks itself from workouts"
        case .weigh_in: return "Ticks itself from weigh-ins"
        }
    }

    /// Best guess for the commandments that already exist.
    nonisolated static func infer(_ text: String) -> PlanBacking {
        let t = text.lowercased()
        if t.contains("protein") { return .protein }
        if t.contains("sleep") { return .sleep }
        if t.contains("step") || t.contains("walk") { return .steps }
        if t.contains("lift") || t.contains("train") || t.contains("workout") { return .training }
        if t.contains("weigh") { return .weigh_in }
        return .manual
    }
}

struct PlanChange: Codable, Hashable {
    enum Action: String, Codable, CaseIterable { case add, edit, remove }
    var action: Action
    var index: Int?
    var oldText: String?
    var newText: String?
    var backing: PlanBacking
}

struct TargetsChange: Codable, Hashable {
    var old: FoodModel.Targets
    var new: FoodModel.Targets
}

struct WorkoutChange: Codable, Hashable {
    enum Action: String, Codable, CaseIterable { case start, move_to_tomorrow, lighter, finish, discard }
    var action: Action
    var routine: String
    /// For `lighter`: percent to take off working weights (5–30).
    var percent: Int
    /// Launch fixtures can preserve an already-running workout's elapsed time.
    var startTime: Date? = nil
    /// A lock-screen nudge stores today's lighter weights for the next start without opening a workout.
    var deferStart: Bool? = nil
}
