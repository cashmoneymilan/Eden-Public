import Foundation
import Observation

struct ExerciseTemplate: Codable, Hashable {
    var name: String
    var note: String?            // "Barbell", "Dumbbell · per hand"
    var sets: Int
    var reps: Int
    var weight: Double?          // nil = bodyweight
    var warmup = false           // adds one warm-up set at ~70%
}

struct Routine: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var exercises: [ExerciseTemplate]
    var totalSets: Int { exercises.reduce(0) { $0 + $1.sets } }
    var minutes: Int { 10 + totalSets * 3 }
}

struct WorkoutSet: Codable, Identifiable, Hashable {
    var id = UUID()
    var weight: Double?          // nil = bodyweight
    var reps: Int
    var done = false
    var warmup = false
    var loggedAt: Date?
    var logOrder: Int?           // Records the order even when a batch shares a timestamp.
    func text(unit: WeightUnit) -> String { "\(weight.map { unit.show($0) } ?? "Bodyweight") × \(reps)" }
    var text: String { "\(weight.map { FoodDef.fmt($0) } ?? "Bodyweight") × \(reps)" }
}

struct WorkoutExercise: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var note: String?
    var sets: [WorkoutSet]
    nonisolated var workingSets: [WorkoutSet] { sets.filter { !$0.warmup } }
    var doneCount: Int { sets.filter { $0.done && !$0.warmup }.count }
    /// All working sets done. An undone warm-up doesn't hold the workout on this exercise.
    var isComplete: Bool { currentSetIndex == nil }
    /// The next set to do: the first undone set, skipping a warm-up once a working set is done.
    var currentSetIndex: Int? {
        let workingStarted = sets.contains { $0.done && !$0.warmup }
        return sets.firstIndex { !$0.done && !(workingStarted && $0.warmup) }
    }
    /// Heaviest done working set.
    var topSet: WorkoutSet? { sets.filter { $0.done && !$0.warmup }.max { ($0.weight ?? 0, $0.reps) < ($1.weight ?? 0, $1.reps) } }
}

struct Workout: Codable, Identifiable, Hashable {
    var id = UUID()
    var serverID: String? = nil
    var revision: Int? = nil
    var requestID: String? = nil
    var name: String
    var start: Date
    var end: Date?
    var exercises: [WorkoutExercise]
    var doneSets: Int { exercises.reduce(0) { $0 + $1.doneCount } }
    var totalSets: Int { exercises.reduce(0) { $0 + $1.workingSets.count } }
    var volume: Double { exercises.flatMap(\.sets).filter { $0.done && !$0.warmup }.reduce(0) { $0 + ($1.weight ?? 0) * Double($1.reps) } }
    /// Continue where the last set was logged, then look forward and wrap.
    var currentExerciseIndex: Int? {
        var latest: (index: Int, order: Int, time: Date)?
        for (index, exercise) in exercises.enumerated() {
            for set in exercise.sets where set.done {
                guard let time = set.loggedAt else { continue }
                let order = set.logOrder ?? 0
                if let latest, (order, time) <= (latest.order, latest.time) { continue }
                latest = (index, order, time)
            }
        }
        let start = latest?.index ?? 0
        return exercises.indices.dropFirst(start).first { !exercises[$0].isComplete }
            ?? exercises.indices.prefix(start).first { !exercises[$0].isComplete }
    }

    fileprivate var nextLogOrder: Int {
        (exercises.lazy.flatMap(\.sets).compactMap(\.logOrder).max() ?? 0) + 1
    }
    var minutes: Int { Int(((end ?? Date()).timeIntervalSince(start)) / 60) }
}

/// Routines, the running workout and history.
@Observable
final class TrainingModel {
    struct PlannedLightening: Codable, Equatable {
        var day: DayKey
        var routine: String
        var percent: Int
    }
    var routines: [Routine] = []
    var active: Workout? {
        didSet {
            if oldValue?.id != active?.id { setInputs = [:] }
            let previous = Dictionary(uniqueKeysWithValues: (oldValue?.exercises.flatMap(\.sets) ?? []).map { ($0.id, $0) })
            for set in active?.exercises.flatMap(\.sets) ?? [] {
                if previous[set.id]?.done != set.done && set.done {
                    let unit = setInputs[set.id]?.unit ?? .lb
                    setInputs[set.id] = SetInput(weight: set.weight.map { unit.load($0) } ?? "", reps: "\(set.reps)", unit: unit)
                } else if let old = previous[set.id], var input = setInputs[set.id] {
                    // External corrections and undo must also update visible drafts.
                    if old.weight != set.weight, input.unit.parse(input.weight) != set.weight {
                        input.weight = set.weight.map { input.unit.load($0) } ?? ""
                    }
                    if old.reps != set.reps, Int(input.reps) != set.reps { input.reps = "\(set.reps)" }
                    setInputs[set.id] = input
                }
            }
            refreshSetRecords()
        }
    }
    /// UI-only state; records are derived from the pre-workout history, never persisted.
    var setRecords: [UUID: [SetRecord]] = [:]
    var setInputs: [UUID: SetInput] = [:]
    var plannedLightening: PlannedLightening?
    var history: [Workout] = [] { didSet { refreshSetRecords() } }
    /// Real wall-clock deadline; Pretend only affects calendar/demo presentation.
    var restEndsAt: Date?
    var restDuration: TimeInterval = 120
    @ObservationIgnored private let restBell: RestBell?

    init(restBell: RestBell? = nil) {
        self.restBell = restBell
    }

    // MARK: Reading

    /// Next routine in the rotation (the one after the last finished workout).
    var nextRoutine: Routine? {
        guard !routines.isEmpty else { return nil }
        guard let last = history.filter({ $0.end != nil }).max(by: { $0.start < $1.start }),
              let i = routines.firstIndex(where: { $0.name == last.name }) else { return routines.first }
        return routines[(i + 1) % routines.count]
    }

    @ObservationIgnored let sessionsByExercise = DerivedValue<[String: [ExerciseSession]]>()
    @ObservationIgnored let finishedHistory = DerivedValue<[Workout]>()
    private struct HistoryIndex {
        var workouts: [DayKey: [Workout]] = [:]
        var trainingDays: Set<DayKey> = []
    }
    @ObservationIgnored private let daysIndex = DerivedValue<HistoryIndex>()
    @ObservationIgnored private var indexZone = TimeZone.current
    private var indexedHistory: HistoryIndex {
        let zone = TimeZone.current
        if indexZone != zone {
            indexZone = zone
            daysIndex.invalidate()
        }
        return daysIndex.read {
            var result = HistoryIndex()
            for workout in history {
                let day = Clock.key(workout.start)
                result.workouts[day, default: []].append(workout)
                if workout.end != nil, workout.name != Self.looseName { result.trainingDays.insert(day) }
            }
            return result
        }
    }
    func workouts(on day: DayKey) -> [Workout] { indexedHistory.workouts[day] ?? [] }
    func historicalTrainingDay(_ day: DayKey) -> Bool { indexedHistory.trainingDays.contains(day) }

    /// Most recent finished sets for an exercise (newest workout first).
    func lastPerformance(of exercise: String) -> (Workout, WorkoutExercise)? {
        for w in history.sorted(by: { $0.start > $1.start }) {
            if let e = w.exercises.first(where: { $0.name == exercise && $0.doneCount > 0 }) { return (w, e) }
        }
        return nil
    }

    /// Workouts in the 7 days ending on `day`.
    func sessions(inWeekEnding day: Date) -> Int {
        let from = Calendar.current.date(byAdding: .day, value: -6, to: Calendar.current.startOfDay(for: day))!
        return history.filter { $0.start >= from && $0.end != nil && $0.name != Self.looseName }.count
    }

    static let looseName = "Single sets"

    // MARK: Writing

    /// Starts a workout from a routine, prefilled from last time.
    func start(_ routine: Routine, at now: Date) {
        if plannedLightening?.day != Clock.key(now) { plannedLightening = nil }
        let adjustment = plannedLightening
        let lighter = adjustment?.day == Clock.key(now) && adjustment?.routine == routine.name ? adjustment?.percent : nil
        let exercises = routine.exercises.map { t -> WorkoutExercise in
            let last = lastPerformance(of: t.name)?.1.topSet
            let w = last?.weight ?? t.weight
            let working = w.map { base in lighter.map { ToolRunner.lighter(base, $0) } ?? base }
            var sets: [WorkoutSet] = []
            if t.warmup, let working { sets.append(WorkoutSet(weight: (working * 0.7 / 5).rounded() * 5, reps: 10, warmup: true)) }
            for _ in 0..<t.sets { sets.append(WorkoutSet(weight: working, reps: t.reps)) }
            return WorkoutExercise(name: t.name, note: t.note, sets: sets)
        }
        active = Workout(name: routine.name, start: now, exercises: exercises)
        if lighter != nil { plannedLightening = nil }
    }

    struct SetUndo {
        var workoutID: UUID
        var exerciseID: UUID
        var setID: UUID
        var previous: WorkoutSet?
        var createdExercise: Bool
        var restDeadline: Date?
    }

    /// Logs a set into the running workout. Picks the named exercise if given, otherwise the current one.
    /// Returns where it went, or nil if no workout is running.
    @discardableResult
    func logSet(weight: Double?, reps: Int, exercise: String? = nil, at now: Date) -> (exercise: String, setNumber: Int, undo: SetUndo)? {
        guard var w = active else { return nil }
        let originalExerciseIDs = Set(w.exercises.map(\.id))
        var ei = w.currentExerciseIndex ?? max(0, w.exercises.count - 1)
        if let name = exercise {
            if let i = w.exercises.firstIndex(where: { $0.name == name }) { ei = i }
            else { w.exercises.append(WorkoutExercise(name: name, note: nil, sets: [])); ei = w.exercises.count - 1 }
        }
        guard w.exercises.indices.contains(ei) else { return nil }
        var ex = w.exercises[ei]
        let filled = WorkoutSet(weight: weight, reps: reps, done: true, loggedAt: now, logOrder: w.nextLogOrder)
        var target = ex.currentSetIndex
        // A said set that's as heavy as the working weight skips an undone warm-up.
        if let t = target, ex.sets[t].warmup, let firstWorking = ex.sets.firstIndex(where: { !$0.done && !$0.warmup }) {
            let working = ex.sets[firstWorking].weight ?? 0
            if (weight ?? 0) >= working * 0.9 { target = firstWorking }
        }
        let previous = target.map { ex.sets[$0] }
        if let si = target {
            var s = filled; s.id = ex.sets[si].id; s.warmup = ex.sets[si].warmup
            ex.sets[si] = s
        } else {
            ex.sets.append(filled)
        }
        w.exercises[ei] = ex
        active = w
        restBell?.playSetChime()
        startRest(for: ex.name)
        let undo = SetUndo(workoutID: w.id, exerciseID: ex.id, setID: previous?.id ?? filled.id,
                           previous: previous, createdExercise: !originalExerciseIDs.contains(ex.id), restDeadline: restEndsAt)
        return (ex.name, ex.doneCount, undo)
    }

    /// Logs a set with no workout running: adds it to today's "Single sets".
    func logLooseSet(weight: Double?, reps: Int, exercise: String?, at now: Date) {
        let name = exercise ?? "Set"
        let set = WorkoutSet(weight: weight, reps: reps, done: true, loggedAt: now)
        if let i = history.firstIndex(where: { $0.name == Self.looseName && Calendar.current.isDate($0.start, inSameDayAs: now) }) {
            if let e = history[i].exercises.firstIndex(where: { $0.name == name }) { history[i].exercises[e].sets.append(set) }
            else { history[i].exercises.append(WorkoutExercise(name: name, note: nil, sets: [set])) }
            history[i].end = now
        } else {
            history.append(Workout(name: Self.looseName, start: now, end: now, exercises: [WorkoutExercise(name: name, note: nil, sets: [set])]))
        }
    }

    func toggleSet(exercise: UUID, set: UUID, at now: Date) {
        guard var w = active, let ei = w.exercises.firstIndex(where: { $0.id == exercise }),
              let si = w.exercises[ei].sets.firstIndex(where: { $0.id == set }) else { return }
        let order = w.nextLogOrder
        w.exercises[ei].sets[si].done.toggle()
        let done = w.exercises[ei].sets[si].done
        w.exercises[ei].sets[si].loggedAt = done ? now : nil
        w.exercises[ei].sets[si].logOrder = done ? order : nil
        active = w
        if done {
            restBell?.playSetChime()
            startRest(for: w.exercises[ei].name)
        }
    }

    /// Edits a set's load or reps (nil weight = bodyweight).
    func updateSet(exercise: UUID, set: UUID, weight: Double??, reps: Int?) {
        guard var w = active, let ei = w.exercises.firstIndex(where: { $0.id == exercise }),
              let si = w.exercises[ei].sets.firstIndex(where: { $0.id == set }) else { return }
        if let weight { w.exercises[ei].sets[si].weight = weight }
        if let reps { w.exercises[ei].sets[si].reps = reps }
        active = w
    }

    /// Adds a set to an exercise, copying the last set's load and reps.
    func addSet(exercise: UUID) {
        guard var w = active, let ei = w.exercises.firstIndex(where: { $0.id == exercise }) else { return }
        let last = w.exercises[ei].sets.last { !$0.warmup } ?? w.exercises[ei].sets.last
        w.exercises[ei].sets.append(WorkoutSet(weight: last?.weight, reps: last?.reps ?? 10))
        active = w
    }

    /// Adds an exercise to the running workout, prefilled from last time (3 sets).
    func addExercise(name: String, note: String?) {
        guard var w = active else { return }
        let last = lastPerformance(of: name)?.1
        let top = last?.topSet
        let count = max(1, last?.workingSets.count ?? 3)
        let template = Self.seedRoutines.flatMap(\.exercises).first { $0.name == name }
        let weight = top?.weight ?? template?.weight
        let reps = top?.reps ?? template?.reps ?? 10
        w.exercises.append(WorkoutExercise(name: name, note: note ?? last.flatMap(\.note) ?? template?.note,
                                           sets: (0..<count).map { _ in WorkoutSet(weight: weight, reps: reps) }))
        active = w
    }

    func removeSet(exercise: UUID, set: UUID) {
        guard var w = active, let ei = w.exercises.firstIndex(where: { $0.id == exercise }) else { return }
        w.exercises[ei].sets.removeAll { $0.id == set }
        if w.exercises[ei].sets.isEmpty { w.exercises.remove(at: ei) }
        active = w
    }

    // MARK: Rest timer

    /// Starts (or restarts) the rest after a set, using the exercise's default rest.
    func startRest(for exercise: String, at now: Date = Date()) {
        let seconds = Self.rest(for: exercise)
        restoreRest(now.addingTimeInterval(seconds), duration: seconds, exercise: exercise)
    }

    /// The rest set for this exercise (Strong-style, per exercise), else the default for its kind.
    static func rest(for exercise: String) -> TimeInterval {
        RestSettings.seconds(for: exercise) ?? defaultRest(for: exercise)
    }

    /// Each adjustment is 15 seconds. Preserve the one-second floor on shortening.
    func adjustRest(_ adjustment: WorkoutRestAdjustment, at now: Date = Date()) {
        guard let end = restEndsAt, end > now else { return }
        let shifted = end.addingTimeInterval(adjustment.seconds)
        let newEnd = adjustment == .shorten ? min(end, max(now.addingTimeInterval(1), shifted)) : shifted
        guard newEnd != end else { return }
        restoreRest(newEnd, duration: max(1, restDuration + newEnd.timeIntervalSince(end)))
    }

    func restoreRest(_ end: Date?, duration: TimeInterval, exercise: String? = nil) {
        restDuration = duration
        restEndsAt = end
        if let end { restBell?.schedule(at: end, exercise: exercise) }
        else { restBell?.cancel() }
    }

    func skipRest() {
        restEndsAt = nil
        restBell?.cancel()
    }

    /// Default rest in seconds: heavy compound lifts 3 min, other compounds 2 min, isolation 90 s.
    static func defaultRest(for exercise: String) -> TimeInterval {
        let heavy = ["Bench Press", "Back Squat", "Deadlift", "Overhead Press", "Front Squat"]
        let isolation = ["Lateral Raise", "Triceps Pushdown", "Dumbbell Curl", "Overhead Triceps Extension", "Leg Curl",
                         "Leg Extension", "Calf Raise"]
        if heavy.contains(exercise) { return 180 }
        if isolation.contains(exercise) { return 90 }
        return 120
    }

    func undoSet(_ undo: SetUndo) {
        let historyIndex = history.firstIndex { $0.id == undo.workoutID }
        guard var w = active?.id == undo.workoutID ? active : historyIndex.map({ history[$0] }),
              let ei = w.exercises.firstIndex(where: { $0.id == undo.exerciseID }),
              let si = w.exercises[ei].sets.firstIndex(where: { $0.id == undo.setID }) else { return }
        if let previous = undo.previous { w.exercises[ei].sets[si] = previous }
        else { w.exercises[ei].sets.remove(at: si) }
        if undo.createdExercise && w.exercises[ei].sets.isEmpty { w.exercises.remove(at: ei) }
        if active?.id == undo.workoutID {
            active = w
            if restEndsAt == undo.restDeadline { skipRest() }
        } else if let historyIndex { history[historyIndex] = w }
    }

    func finish(at now: Date) {
        guard var w = active else { return }
        w.end = now
        w.exercises = w.exercises.compactMap { e in
            var e = e; e.sets = e.sets.filter(\.done); return e.sets.isEmpty ? nil : e
        }
        if w.doneSets > 0 { history.append(w) }
        active = nil
        skipRest()
    }

    func discard() { active = nil; skipRest() }

    // MARK: Persistence

    struct Data: Codable {
        var routines: [Routine]
        var active: Workout?
        var history: [Workout]
        var restEndsAt: Date?
        var restDuration: TimeInterval
        var restUsesRealTime: Bool? = true
        var plannedLightening: PlannedLightening? = nil
    }
    var data: Data { Data(routines: routines, active: active, history: history, restEndsAt: restEndsAt, restDuration: restDuration, plannedLightening: plannedLightening) }
    func load(_ d: Data) {
        routines = d.routines; active = d.active; history = d.history; plannedLightening = d.plannedLightening
        restoreRest(d.restUsesRealTime == true ? d.restEndsAt : nil, duration: d.restDuration)
    }
}

// MARK: Seed

extension TrainingModel {
    static let seedRoutines: [Routine] = [
        Routine(name: "Upper A", exercises: [
            ExerciseTemplate(name: "Bench Press", note: "Barbell", sets: 3, reps: 6, weight: 190, warmup: true),
            ExerciseTemplate(name: "Chest-Supported Row", note: "Machine", sets: 3, reps: 10, weight: 145),
            ExerciseTemplate(name: "Incline Dumbbell Press", note: "Dumbbell · per hand", sets: 3, reps: 10, weight: 65),
            ExerciseTemplate(name: "Lat Pulldown", note: "Cable", sets: 3, reps: 10, weight: 150),
            ExerciseTemplate(name: "Lateral Raise", note: "Dumbbell · per hand", sets: 3, reps: 15, weight: 25),
            ExerciseTemplate(name: "Triceps Pushdown", note: "Cable", sets: 3, reps: 12, weight: 60),
        ]),
        Routine(name: "Lower A", exercises: [
            ExerciseTemplate(name: "Back Squat", note: "Barbell", sets: 3, reps: 5, weight: 245, warmup: true),
            ExerciseTemplate(name: "Romanian Deadlift", note: "Barbell", sets: 3, reps: 8, weight: 205),
            ExerciseTemplate(name: "Leg Press", note: "Machine", sets: 3, reps: 10, weight: 360),
            ExerciseTemplate(name: "Leg Curl", note: "Machine", sets: 3, reps: 12, weight: 110),
            ExerciseTemplate(name: "Calf Raise", note: "Machine", sets: 4, reps: 12, weight: 180),
        ]),
        Routine(name: "Upper B", exercises: [
            ExerciseTemplate(name: "Overhead Press", note: "Barbell", sets: 3, reps: 6, weight: 115, warmup: true),
            ExerciseTemplate(name: "Pull-up", note: "Bodyweight", sets: 3, reps: 8, weight: nil),
            ExerciseTemplate(name: "Incline Bench Press", note: "Barbell", sets: 3, reps: 8, weight: 155),
            ExerciseTemplate(name: "Seated Cable Row", note: "Cable", sets: 3, reps: 10, weight: 150),
            ExerciseTemplate(name: "Dumbbell Curl", note: "Dumbbell · per hand", sets: 3, reps: 12, weight: 35),
            ExerciseTemplate(name: "Overhead Triceps Extension", note: "Cable", sets: 2, reps: 12, weight: 50),
        ]),
        Routine(name: "Lower B", exercises: [
            ExerciseTemplate(name: "Deadlift", note: "Barbell", sets: 3, reps: 4, weight: 315, warmup: true),
            ExerciseTemplate(name: "Front Squat", note: "Barbell", sets: 3, reps: 6, weight: 185),
            ExerciseTemplate(name: "Walking Lunge", note: "Dumbbell · per hand", sets: 3, reps: 10, weight: 50),
            ExerciseTemplate(name: "Leg Extension", note: "Machine", sets: 3, reps: 12, weight: 130),
            ExerciseTemplate(name: "Calf Raise", note: "Machine", sets: 3, reps: 15, weight: 160),
        ]),
    ]

    /// Four weeks of Upper/Lower, four sessions a week, with slow progress. Today has no workout yet.
    func seed(clock: Clock) {
        routines = Self.seedRoutines
        active = nil
        plannedLightening = nil
        skipRest()
        var out: [Workout] = []
        // 30-day pattern, oldest → newest (same shape as the mockups). x = trained.
        let pattern = Array("x.x.x..x.xx..x.x.x..xx.x..x.x.")
        var r = 0
        for (i, c) in pattern.enumerated() where c == "x" {
            let offset = i - pattern.count   // -30 ... -1
            let d = clock.day(offset)
            let routine = Self.seedRoutines[r % 4]; r += 1
            let weeksAgo = Double(-offset) / 7
            let startMin = 17 * 60 + 25 + Int(Noise.rand(Noise.dayIndex(d), 7.7) * 20)
            let start = Calendar.current.date(byAdding: .minute, value: startMin, to: d)!
            var exercises: [WorkoutExercise] = []
            var t = start
            for (ti, tmpl) in routine.exercises.enumerated() {
                // ~5 lb less per two weeks back on the main lifts, 2.5 on the rest.
                let step = ti == 0 ? 5.0 : 2.5
                let w = tmpl.weight.map { max(5, ($0 - (weeksAgo / 2).rounded(.down) * step)) }
                var sets: [WorkoutSet] = []
                for s in 0..<tmpl.sets {
                    t = t.addingTimeInterval(170)
                    let missed = (s == tmpl.sets - 1 && Noise.rand(Noise.dayIndex(d) + ti, 3.1) > 0.4) ? 1 : 0
                    sets.append(WorkoutSet(weight: w, reps: tmpl.reps - missed, done: true, loggedAt: t))
                }
                exercises.append(WorkoutExercise(name: tmpl.name, note: tmpl.note, sets: sets))
            }
            out.append(Workout(name: routine.name, start: start, end: t.addingTimeInterval(240), exercises: exercises))
        }
        history = out
    }
}


/// Per-exercise rest times the person chose (UserDefaults; small and device-local like Strong's).
enum RestSettings {
    private static let key = "rest.perExercise"
    static let choices: [TimeInterval] = [30, 45, 60, 75, 90, 105, 120, 150, 180, 210, 240, 300]

    static var all: [String: Double] {
        get { UserDefaults.standard.dictionary(forKey: key) as? [String: Double] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: key); NotificationCenter.default.post(name: .docTrainingChanged, object: nil) }
    }

    static func seconds(for exercise: String) -> TimeInterval? {
        (UserDefaults.standard.dictionary(forKey: key) as? [String: Double])?[exercise]
    }

    static func set(_ seconds: TimeInterval?, for exercise: String) {
        var all = (UserDefaults.standard.dictionary(forKey: key) as? [String: Double]) ?? [:]
        all[exercise] = seconds
        Self.all = all
    }
}
