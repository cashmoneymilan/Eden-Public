import Foundation

/// Readers computed from training history. Everything here comes from logged sets; nothing is invented.
extension WorkoutSet {
    /// Epley estimate for sets of 12 reps or fewer with a load. nil otherwise.
    var e1RM: Double? {
        guard let w = weight, reps > 0, reps <= 12, !warmup else { return nil }
        return reps == 1 ? w : w * (1 + Double(reps) / 30)
    }
    var shortText: String { "\(weight.map { FoodDef.fmt($0) } ?? "BW")×\(reps)" }
}

extension WorkoutExercise {
    var doneWorking: [WorkoutSet] { sets.filter { $0.done && !$0.warmup } }
    var volume: Double { doneWorking.reduce(0) { $0 + ($1.weight ?? 0) * Double($1.reps) } }
    var bestE1RM: Double? { doneWorking.compactMap(\.e1RM).max() }
}

extension Workout {
    /// Duration in minutes, for finished workouts.
    var durationMinutes: Int? { end.map { max(1, Int($0.timeIntervalSince(start) / 60)) } }
}

/// One session's numbers for an exercise.
struct ExerciseSession: Identifiable {
    var id: UUID { workout.id }
    var workout: Workout
    var exercise: WorkoutExercise
    var date: Date { workout.start }
}

/// Records for an exercise, each with the set and day it came from.
struct ExerciseRecords {
    var heaviest: (set: WorkoutSet, date: Date)?
    var bestE1RM: (value: Double, set: WorkoutSet, date: Date)?
    var bestVolume: (value: Double, date: Date)?
    var mostReps: (set: WorkoutSet, date: Date)?
    var repsByWeight: [Double: Int] = [:]
    var bodyweightReps: Int?
}

extension TrainingModel {
    var finished: [Workout] { finishedHistory.read { history.filter { $0.end != nil }.sorted { $0.start > $1.start } } }

    /// Last finished workout of a routine.
    func lastDone(_ routine: String) -> Workout? { finished.first { $0.name == routine } }

    func workout(_ id: UUID) -> Workout? { history.first { $0.id == id } }

    /// Sessions of an exercise, newest first.
    func sessions(of exercise: String) -> [ExerciseSession] {
        sessionsByExercise.read {
            var index: [String: [ExerciseSession]] = [:]
            for workout in finished {
                var seen = Set<String>()
                for exercise in workout.exercises where exercise.doneCount > 0 && seen.insert(exercise.name).inserted {
                    index[exercise.name, default: []].append(ExerciseSession(workout: workout, exercise: exercise))
                }
            }
            return index
        }[exercise] ?? []
    }

    static func sessions(of exercise: String, history: [Workout]) -> [ExerciseSession] {
        history.filter { $0.end != nil }.sorted { $0.start > $1.start }.compactMap { w in
            w.exercises.first { $0.name == exercise && $0.doneCount > 0 }.map { ExerciseSession(workout: w, exercise: $0) }
        }
    }

    func records(of exercise: String, before: Date? = nil) -> ExerciseRecords {
        var r = ExerciseRecords()
        for s in sessions(of: exercise) where before.map({ s.date < $0 }) ?? true {
            for set in s.exercise.doneWorking {
                if let weight = set.weight {
                    r.repsByWeight[weight] = max(r.repsByWeight[weight] ?? 0, set.reps)
                } else {
                    r.bodyweightReps = max(r.bodyweightReps ?? 0, set.reps)
                }
                if let w = set.weight, w > (r.heaviest?.set.weight ?? -1) || (w == r.heaviest?.set.weight && set.reps > r.heaviest!.set.reps) {
                    r.heaviest = (set, s.date)
                }
                if let e = set.e1RM, e > (r.bestE1RM?.value ?? 0) { r.bestE1RM = (e, set, s.date) }
                if set.reps > (r.mostReps?.set.reps ?? 0) { r.mostReps = (set, s.date) }
            }
            let v = s.exercise.volume
            if v > (r.bestVolume?.value ?? 0) { r.bestVolume = (v, s.date) }
        }
        return r
    }

    /// Exercises in history, most frequent first.
    var loggedExercises: [(name: String, note: String?, count: Int)] {
        var counts: [String: (String?, Int)] = [:]
        for w in finished where w.name != Self.looseName {
            for e in w.exercises where e.doneCount > 0 { counts[e.name] = (e.note, (counts[e.name]?.1 ?? 0) + 1) }
        }
        return counts.map { ($0.key, $0.value.0, $0.value.1) }.sorted { $0.count != $1.count ? $0.count > $1.count : $0.name < $1.name }
    }

    /// Every exercise the prototype knows: routines first, then anything else logged.
    var exerciseLibrary: [(name: String, note: String?)] {
        var seen = Set<String>()
        var out: [(String, String?)] = []
        for e in routines.flatMap(\.exercises) where !seen.contains(e.name) { seen.insert(e.name); out.append((e.name, e.note)) }
        for e in loggedExercises where !seen.contains(e.name) { seen.insert(e.name); out.append((e.name, e.note)) }
        for extra in [("Dip", "Bodyweight"), ("Hip Thrust", "Barbell"), ("Face Pull", "Cable"), ("Hammer Curl", "Dumbbell · per hand"),
                      ("Bulgarian Split Squat", "Dumbbell · per hand"), ("Hanging Leg Raise", "Bodyweight")] where !seen.contains(extra.0) {
            seen.insert(extra.0); out.append(extra)
        }
        return out
    }

    /// Previous performance of set `n` (0-based among working sets, or the warm-up) from the last session.
    func previous(_ exercise: String, setIndex: Int, warmup: Bool) -> WorkoutSet? {
        guard let last = lastPerformance(of: exercise)?.1 else { return nil }
        if warmup { return last.sets.first { $0.warmup } }
        let w = last.doneWorking
        return w.indices.contains(setIndex) ? w[setIndex] : nil
    }

    /// 30 day-marks, oldest → newest, ending today: hit = trained that day.
    func trainingMarks(clock: Clock, days: Int = 30) -> [DayMark] {
        let trained = Set(finished.filter { $0.name != Self.looseName }.map { Clock.key($0.start) })
        return (0..<days).map { i in
            let key = clock.key(i - days + 1)
            if trained.contains(key) { return .hit }
            return i == days - 1 ? .none : .miss
        }
    }
}

extension Fmt {
    /// "14,820"
    static func int(_ v: Double) -> String {
        let f = NumberFormatter(); f.numberStyle = .decimal; f.maximumFractionDigits = 0
        return f.string(from: NSNumber(value: v.rounded())) ?? "\(Int(v))"
    }
    static func load(_ w: Double?) -> String { w.map { FoodDef.fmt($0) } ?? "BW" }
}
