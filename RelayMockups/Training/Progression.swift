import Foundation

struct SetSuggestion {
    var weight: Double?
    var reps: Int
    var reason: String
    var kind: Kind

    enum Kind { case increase, `repeat`, firstTime }
}

enum Progression {
    private static let lowerBodyKeywords = ["squat", "deadlift", "leg press", "lunge", "hip thrust", "rdl", "calf"]

    static func isLowerBody(_ exercise: String) -> Bool {
        lowerBodyKeywords.contains { exercise.localizedCaseInsensitiveContains($0) }
    }


    /// setIndex is zero-based among working sets. Only completed, finished sessions are evidence.
    static func suggest(exercise: String, setIndex: Int, template: ExerciseTemplate?, history: [Workout],
                        recovery: Double?, isLower: Bool, weightUnit: WeightUnit = .lb) -> SetSuggestion? {
        guard setIndex >= 0,
              let last = TrainingModel.sessions(of: exercise, history: history).first?.exercise else { return nil }
        let sets = last.doneWorking
        guard sets.indices.contains(setIndex), let lowest = sets.map(\.reps).min() else { return nil }
        let previous = sets[setIndex]
        // The routine's reps are the top of the range (a 5-rep squat program progresses at 5, not at 10); the floor is
        // two below. Without a template, infer a narrow range from the last session.
        let top: Int
        let floor: Int
        if let reps = template?.reps, reps > 0 {
            top = reps; floor = max(1, reps - 2)
        } else {
            floor = max(1, lowest); top = floor + 2
        }
        guard floor <= 998, previous.reps > 0, previous.reps <= 1000,
              previous.weight.map({ $0.isFinite && $0 >= 0 }) ?? true else { return nil }
        if let recovery, recovery.isFinite, recovery < 34 {
            return SetSuggestion(weight: previous.weight, reps: previous.reps,
                                 reason: "Recovery is low (\(Fmt.n(max(0, recovery)))%), so hold last time's weight.", kind: .repeat)
        }
        if sets.allSatisfy({ $0.reps >= top }), let weight = previous.weight, weight > 0 {
            let increment = weightUnit.toPounds(weightUnit.plateStep(isLower: isLower))
            return SetSuggestion(weight: weightUnit.round(forBarbell: weight + increment), reps: floor,
                                 reason: "All sets hit \(top) last time, so add \(weightUnit.load(increment)) \(weightUnit.symbol).", kind: .increase)
        }
        // With tied lowest sets, progress just the first one. Never lower anyone's rep target.
        let target = sets.firstIndex(where: { $0.reps == lowest }) == setIndex ? min(1000, previous.reps + 1) : previous.reps
        let reason = target > previous.reps ? "Aim for \(target) on this set; last time \(previous.reps)."
                                           : "Repeat last time's weight and \(target) reps."
        return SetSuggestion(weight: previous.weight, reps: target, reason: reason, kind: .repeat)
    }
}

/// Text remains a draft until valid; an empty field accepts its suggestion independently of the other field.
struct SetInput {
    var weight = ""
    var reps = ""
    var unit: WeightUnit = .lb

    func values(for set: WorkoutSet, suggestion: SetSuggestion?, weightUnit: WeightUnit? = nil) -> (weight: Double?, reps: Int)? {
        let load: Double?
        if weight.isEmpty { load = suggestion.map(\.weight) ?? set.weight }
        else {
            guard let value = (weightUnit ?? unit).parse(weight), value.isFinite, value >= 0 else { return nil }
            load = value
        }
        let count: Int
        if reps.isEmpty { count = suggestion?.reps ?? set.reps }
        else {
            guard let value = Int(reps) else { return nil }
            count = value
        }
        guard (1...1000).contains(count) else { return nil }
        return (load, count)
    }
}

enum SetRecord: Equatable {
    case heaviest
    case reps(weight: Double?, count: Int)
    case estimatedOneRM(Double)

    var label: String { label(unit: .lb) }

    func label(unit: WeightUnit) -> String {
        switch self {
        case .heaviest: return "heaviest"
        case .reps(let weight, _): return "reps at \(unit.load(weight))\(unit == .kg ? " kg" : "")"
        case .estimatedOneRM(let value): return "est. 1RM \(unit.load(value))\(unit == .kg ? " kg" : "")"
        }
    }

    /// No baseline means a first performance, not a new record. Ties never count.
    static func detect(_ set: WorkoutSet, before: ExerciseRecords) -> [SetRecord] {
        guard set.done, !set.warmup, set.reps > 0,
              set.weight.map({ $0.isFinite && $0 >= 0 }) ?? true else { return [] }
        var records: [SetRecord] = []
        if let weight = set.weight, let was = before.heaviest?.set.weight, weight > was { records.append(.heaviest) }
        let previousReps = set.weight.map { before.repsByWeight[$0] } ?? before.bodyweightReps
        if let was = previousReps, set.reps > was { records.append(.reps(weight: set.weight, count: set.reps)) }
        if let estimate = set.e1RM, let was = before.bestE1RM?.value, estimate > was { records.append(.estimatedOneRM(estimate)) }
        return records
    }
}

extension TrainingModel {
    /// Recomputed after edits/undo too, so an unchecked or corrected set cannot keep a stale badge.
    func refreshSetRecords() {
        guard let workout = active else { setRecords = [:]; return }
        var flags: [UUID: [SetRecord]] = [:]
        for exercise in workout.exercises {
            let before = records(of: exercise.name, before: workout.start)
            for set in exercise.doneWorking {
                let records = SetRecord.detect(set, before: before)
                if !records.isEmpty { flags[set.id] = records }
            }
        }
        setRecords = flags
    }
}
